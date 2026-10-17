extends Node

signal quality_changed(quality: String)
signal render_scale_changed(scale: float)

const QUALITIES := ["low", "medium", "high"]
const QUALITY_LABELS := {"low": "Baja", "medium": "Media", "high": "Alta"}
const QUALITY_DESCRIPTIONS := {
	"low": "Rendimiento: hasta 30 FPS · escala 3D 50% · sombras desactivadas",
	"medium": "Equilibrada: hasta 60 FPS · escala 3D completa · sombras controladas",
	"high": "Calidad: hasta 120 FPS · escala 3D completa · sombras y color sutil"
}
const NATURE_LIMITS := {"low": 60, "medium": 120, "high": 180}
const QUALITY_BUDGETS := {
	"low": {"city_models": 180, "camp_models": 80, "map_routes": 600, "map_units": 36, "weather_particles": 180, "clouds": 6, "ambient_npcs": 3, "chunks_per_frame": 2, "stream_cache": 80},
	"medium": {"city_models": 420, "camp_models": 180, "map_routes": 1200, "map_units": 96, "weather_particles": 300, "clouds": 10, "ambient_npcs": 6, "chunks_per_frame": 3, "stream_cache": 128},
	"high": {"city_models": 800, "camp_models": 360, "map_routes": 1800, "map_units": 220, "weather_particles": 420, "clouds": 14, "ambient_npcs": 12, "chunks_per_frame": 4, "stream_cache": 128}
}
const RENDER_SCALES := {"low": 0.5, "medium": 1.0, "high": 1.0}
const MIN_RENDER_SCALES := {"low": 0.5, "medium": 0.5, "high": 0.5}
const ADAPTIVE_WINDOW_SECONDS := 5.0
const ADAPTIVE_SCALE_STEP := 0.05
const SLOW_WINDOWS_TO_SCALE_DOWN := 3
const STABLE_WINDOWS_TO_SCALE_UP := 6

var _quality := "medium"
var _config_path := "user://etheria_graphics.cfg"
var _pending_node_quality_ids: Dictionary = {}
var _quality_apply_queued := false
var _adaptive_resolution_active := false
var _adaptive_resolution_enabled := false
var _adaptive_sample_elapsed := 0.0
var _adaptive_sample_frames := 0
var _adaptive_slow_windows := 0
var _adaptive_stable_windows := 0
var _effective_render_scale := 1.0

func _ready() -> void:
	_quality = _recommended_quality()
	_effective_render_scale = float(RENDER_SCALES.get(_quality, RENDER_SCALES.medium))
	_load_preferences()
	_effective_render_scale = float(RENDER_SCALES.get(_quality, RENDER_SCALES.medium))
	if not get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.connect(_on_node_added)
	_apply_to_tree()

func _exit_tree() -> void:
	if is_instance_valid(get_tree()) and get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)

func get_quality() -> String:
	return _quality

func get_quality_label(quality: String = "") -> String:
	return str(QUALITY_LABELS.get(quality if not quality.is_empty() else _quality, "Media"))

func get_quality_description(quality: String = "") -> String:
	return str(QUALITY_DESCRIPTIONS.get(quality if not quality.is_empty() else _quality, QUALITY_DESCRIPTIONS.medium))

func get_nature_limit() -> int:
	return get_budget("nature", int(NATURE_LIMITS.get(_quality, NATURE_LIMITS.medium)))

func get_quality_budget() -> Dictionary:
	var budget: Dictionary = QUALITY_BUDGETS.get(_quality, QUALITY_BUDGETS.medium).duplicate(true)
	budget["nature"] = int(NATURE_LIMITS.get(_quality, NATURE_LIMITS.medium))
	budget["render_scale"] = _effective_render_scale
	budget["fps_cap"] = Engine.max_fps
	return budget

func get_budget(name: String, fallback: int = 0) -> int:
	var budget: Dictionary = QUALITY_BUDGETS.get(_quality, QUALITY_BUDGETS.medium)
	if name == "nature":
		return int(NATURE_LIMITS.get(_quality, fallback))
	return int(budget.get(name, fallback))

func get_render_scale() -> float:
	return _effective_render_scale

func begin_adaptive_resolution() -> void:
	_adaptive_resolution_active = true
	_reset_adaptive_samples()
	_update_effective_render_scale(float(RENDER_SCALES.get(_quality, RENDER_SCALES.medium)))

func is_adaptive_resolution_enabled() -> bool:
	return _adaptive_resolution_enabled

func set_adaptive_resolution_enabled(value: bool) -> void:
	_adaptive_resolution_enabled = value
	_reset_adaptive_samples()
	if not value:
		_update_effective_render_scale(float(RENDER_SCALES.get(_quality, RENDER_SCALES.medium)))
	_save_preferences()

func end_adaptive_resolution() -> void:
	_adaptive_resolution_active = false
	_reset_adaptive_samples()
	_update_effective_render_scale(float(RENDER_SCALES.get(_quality, RENDER_SCALES.medium)))

func set_quality(quality: String) -> bool:
	var normalized := quality.strip_edges().to_lower()
	if normalized not in QUALITIES:
		return false
	if normalized == _quality:
		_apply_to_tree()
		return true
	_quality = normalized
	_reset_adaptive_samples()
	_update_effective_render_scale(float(RENDER_SCALES.get(_quality, RENDER_SCALES.medium)))
	_apply_to_tree()
	_save_preferences()
	quality_changed.emit(_quality)
	return true

func _process(delta: float) -> void:
	if not _adaptive_resolution_active or not _adaptive_resolution_enabled or delta <= 0.0:
		return
	var window := get_window()
	if window != null and not window.has_focus():
		_reset_adaptive_samples()
		return
	_adaptive_sample_elapsed += delta
	_adaptive_sample_frames += 1
	if _adaptive_sample_elapsed < ADAPTIVE_WINDOW_SECONDS:
		return
	var measured_fps := float(_adaptive_sample_frames) / _adaptive_sample_elapsed
	var measured_script_ms := float(Performance.get_monitor(Performance.TIME_PROCESS))
	var measured_physics_ms := float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
	_adaptive_sample_elapsed = 0.0
	_adaptive_sample_frames = 0
	var target_fps := _target_fps_for_quality()
	var current_scale := _effective_render_scale
	var min_scale := float(MIN_RENDER_SCALES.get(_quality, MIN_RENDER_SCALES.medium))
	var base_scale := float(RENDER_SCALES.get(_quality, RENDER_SCALES.medium))
	var frame_budget_ms := 1000.0 / maxf(target_fps, 1.0)
	var likely_gpu_limited := measured_script_ms + measured_physics_ms < frame_budget_ms * 0.60
	if measured_fps < target_fps * 0.84 and current_scale > min_scale + 0.001 and likely_gpu_limited:
		_adaptive_slow_windows += 1
		_adaptive_stable_windows = 0
		if _adaptive_slow_windows >= SLOW_WINDOWS_TO_SCALE_DOWN:
			_adaptive_slow_windows = 0
			_update_effective_render_scale(maxf(min_scale, current_scale - ADAPTIVE_SCALE_STEP))
	elif measured_fps < target_fps * 0.84 and not likely_gpu_limited:
		_adaptive_slow_windows = 0
		_adaptive_stable_windows = 0
		var diagnostics := get_node_or_null("/root/EtheriaPerformance")
		if diagnostics != null:
			diagnostics.call("record_counter", "graphics.adaptive_skip_cpu_limited")
	elif measured_fps >= target_fps * 0.95:
		_adaptive_stable_windows += 1
		_adaptive_slow_windows = 0
		if _adaptive_stable_windows >= STABLE_WINDOWS_TO_SCALE_UP:
			_adaptive_stable_windows = 0
			_update_effective_render_scale(minf(base_scale, current_scale + ADAPTIVE_SCALE_STEP * 0.5))
	else:
		_adaptive_slow_windows = 0
		_adaptive_stable_windows = 0

func _target_fps_for_quality() -> float:
	var quality_cap := 30.0 if _quality == "low" else (60.0 if _quality == "medium" else 120.0)
	var display_refresh := DisplayServer.screen_get_refresh_rate()
	if display_refresh <= 0.0:
		display_refresh = 60.0
	return minf(quality_cap, display_refresh)

func _update_effective_render_scale(next_scale: float) -> void:
	# Compatibility cannot scale the 3D buffer continuously. The game SubViewport
	# uses SubViewportContainer.stretch_shrink (1x or 2x), so quantize to the
	# supported native/half-resolution steps instead of claiming 75/85% scaling.
	var normalized := 1.0 if clampf(next_scale, 0.5, 1.0) >= 0.75 else 0.5
	if is_equal_approx(_effective_render_scale, normalized):
		return
	_effective_render_scale = normalized
	render_scale_changed.emit(_effective_render_scale)

func _reset_adaptive_samples() -> void:
	_adaptive_sample_elapsed = 0.0
	_adaptive_sample_frames = 0
	_adaptive_slow_windows = 0
	_adaptive_stable_windows = 0

func _recommended_quality() -> String:
	if OS.has_feature("mobile") or OS.has_feature("web_android"):
		return "low"
	if OS.has_feature("web"):
		return "low" if DisplayServer.is_touchscreen_available() else "medium"
	return "medium"

func _load_preferences() -> void:
	var config := ConfigFile.new()
	if config.load(_config_path) != OK:
		return
	var saved := str(config.get_value("graphics", "quality", _quality)).to_lower()
	if saved in QUALITIES:
		_quality = saved
	_adaptive_resolution_enabled = bool(config.get_value("graphics", "adaptive_resolution_enabled", false))

func _save_preferences() -> void:
	var config := ConfigFile.new()
	config.set_value("graphics", "quality", _quality)
	config.set_value("graphics", "adaptive_resolution_enabled", _adaptive_resolution_enabled)
	var error := config.save(_config_path)
	if error != OK:
		push_warning("No se pudo guardar la calidad gráfica: " + error_string(error))

func _on_node_added(node: Node) -> void:
	if not is_instance_valid(node):
		return
	# Scene construction can add hundreds of nodes in one frame. Queue instance
	# IDs instead of Node references: nodes may be freed before the deferred call,
	# and Godot's deferred Object argument conversion can fail during imports.
	_pending_node_quality_ids[node.get_instance_id()] = true
	if _quality_apply_queued:
		return
	_quality_apply_queued = true
	call_deferred("_flush_pending_node_quality")

func _flush_pending_node_quality() -> void:
	_quality_apply_queued = false
	var pending_ids: Array = _pending_node_quality_ids.keys()
	_pending_node_quality_ids.clear()
	for instance_id in pending_ids:
		var node := instance_from_id(int(instance_id)) as Node
		if is_instance_valid(node):
			_apply_node_quality(node)

func _apply_to_tree() -> void:
	Engine.max_fps = 30 if _quality == "low" else (60 if _quality == "medium" else 120)
	var tree := get_tree()
	if tree != null and tree.root != null:
		_apply_subtree_quality(tree.root)

func _apply_subtree_quality(node: Node) -> void:
	_apply_node_quality(node)
	for child in node.get_children():
		_apply_subtree_quality(child)

func _apply_node_quality(node: Node) -> void:
	if not is_instance_valid(node):
		return
	if node is Light3D:
		var light := node as Light3D
		if not light.has_meta("etheria_quality_shadow_base"):
			light.set_meta("etheria_quality_shadow_base", light.shadow_enabled)
		light.shadow_enabled = bool(light.get_meta("etheria_quality_shadow_base")) and _quality != "low"
		if light is DirectionalLight3D:
			var directional := light as DirectionalLight3D
			if not directional.has_meta("etheria_quality_shadow_distance_base"):
				directional.set_meta("etheria_quality_shadow_distance_base", directional.directional_shadow_max_distance)
			var base_distance := float(directional.get_meta("etheria_quality_shadow_distance_base"))
			directional.directional_shadow_max_distance = base_distance * (0.72 if _quality == "medium" else 1.0)
	if node is WorldEnvironment:
		var environment_node := node as WorldEnvironment
		if environment_node.environment != null:
			var environment := environment_node.environment
			if not environment.has_meta("etheria_quality_glow_base"):
				environment.set_meta("etheria_quality_glow_base", environment.glow_enabled)
			environment.glow_enabled = bool(environment.get_meta("etheria_quality_glow_base")) and _quality == "high"
			if not environment.has_meta("etheria_quality_adjustment_base"):
				environment.set_meta("etheria_quality_adjustment_base", environment.adjustment_enabled)
				environment.set_meta("etheria_quality_contrast_base", environment.adjustment_contrast)
				environment.set_meta("etheria_quality_saturation_base", environment.adjustment_saturation)
			var base_adjustment := bool(environment.get_meta("etheria_quality_adjustment_base"))
			var base_contrast := float(environment.get_meta("etheria_quality_contrast_base"))
			var base_saturation := float(environment.get_meta("etheria_quality_saturation_base"))
			environment.adjustment_enabled = base_adjustment or _quality == "high"
			environment.adjustment_contrast = maxf(base_contrast, 1.035) if _quality == "high" else base_contrast
			environment.adjustment_saturation = maxf(base_saturation, 1.055) if _quality == "high" else base_saturation
