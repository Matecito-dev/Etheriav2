extends Node

const FRAME_LIMIT := 900
const API_LIMIT := 1200
const TIMING_LIMIT := 600
const REPORT_DIR := "user://performance"

var _frames: Array[float] = []
var _api: Array[Dictionary] = []
var _timings: Dictionary = {}
var _counters: Dictionary = {}
var _gauges: Dictionary = {}
var _spans: Dictionary = {}
var _next_span := 1
var _session_started := 0
var _collection_enabled := false
var _scene_path := ""
var _scene_started := 0
var _first_frame_pending := false
var _overlay: CanvasLayer
var _panel: PanelContainer
var _label: Label
var _shown := false
var _overlay_elapsed := 0.0

func _ready() -> void:
	_session_started = Time.get_ticks_usec()
	_collection_enabled = OS.is_debug_build() or bool(ProjectSettings.get_setting("etheria/performance_diagnostics_enabled", false))
	_scene_path = _current_scene_path()
	if OS.is_debug_build():
		_build_overlay()
		set_process_input(true)

func _process(delta: float) -> void:
	if not _collection_enabled:
		return
	if delta > 0.0 and is_finite(delta):
		_record_frame_sample(delta * 1000.0)
	var current := _current_scene_path()
	if current != _scene_path:
		_scene_path = current
		_scene_started = Time.get_ticks_usec()
		_first_frame_pending = true
	elif _first_frame_pending:
		record_timing("scene.first_frame", float(Time.get_ticks_usec() - _scene_started) / 1000.0, {"scene": _scene_path})
		_first_frame_pending = false
	_overlay_elapsed += maxf(delta, 0.0)
	if _shown and _overlay_elapsed >= 0.35:
		_overlay_elapsed = 0.0
		_refresh_overlay()

func _input(event: InputEvent) -> void:
	if not OS.is_debug_build() or not event is InputEventKey:
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_F9:
		set_overlay_visible(not _shown)
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_F10:
		print("Etheria performance report: ", export_report())
		get_viewport().set_input_as_handled()

func set_overlay_visible(value: bool) -> void:
	if not OS.is_debug_build():
		return
	_shown = value
	if is_instance_valid(_panel):
		_panel.visible = value
	_refresh_overlay()

func set_collection_enabled(value: bool) -> void:
	_collection_enabled = value
	if value:
		_session_started = Time.get_ticks_usec()
		set_process(true)

func _record_frame_sample(duration_ms: float) -> void:
	if not _collection_enabled or not is_finite(duration_ms) or duration_ms <= 0.0:
		return
	_append_bounded(_frames, duration_ms, FRAME_LIMIT)

func begin_span(name: String, tags: Dictionary = {}) -> int:
	var id := _next_span
	_next_span += 1
	_spans[id] = {"name": name.substr(0, 96), "started": Time.get_ticks_usec(), "tags": tags.duplicate(true)}
	return id

func end_span(id: int, extra_tags: Dictionary = {}) -> float:
	if not _spans.has(id):
		return 0.0
	var span: Dictionary = _spans[id]
	_spans.erase(id)
	var tags: Dictionary = span.get("tags", {}).duplicate(true)
	for key in extra_tags:
		tags[key] = extra_tags[key]
	var elapsed := float(Time.get_ticks_usec() - int(span.get("started", 0))) / 1000.0
	record_timing(str(span.get("name", "span")), elapsed, tags)
	return elapsed

func record_timing(name: String, duration_ms: float, tags: Dictionary = {}) -> void:
	if not _collection_enabled or not is_finite(duration_ms) or duration_ms < 0.0:
		return
	var values: Array = _timings.get(name, [])
	values.append({"ms": duration_ms, "tags": _safe_tags(tags), "at_msec": Time.get_ticks_msec()})
	if values.size() > TIMING_LIMIT:
		values = values.slice(values.size() - TIMING_LIMIT)
	_timings[name.substr(0, 96)] = values

func record_counter(name: String, amount: int = 1) -> void:
	if not _collection_enabled:
		return
	_counters[name.substr(0, 96)] = int(_counters.get(name, 0)) + amount

func set_gauge(name: String, value: float) -> void:
	if not _collection_enabled:
		return
	if is_finite(value):
		_gauges[name.substr(0, 96)] = value

func record_api_request(method: String, url_or_path: String, status: int, duration_ms: float, response_bytes: int = 0, cancelled: bool = false) -> void:
	if not _collection_enabled or not is_finite(duration_ms) or duration_ms < 0.0:
		return
	_api.append({
		"method": method.to_upper(), "path": _route_key(url_or_path), "status": status,
		"duration_ms": duration_ms, "response_bytes": maxi(0, response_bytes),
		"cancelled": cancelled, "at_msec": Time.get_ticks_msec()
	})
	if _api.size() > API_LIMIT:
		_api.pop_front()

func get_snapshot() -> Dictionary:
	var process_ms := float(Performance.get_monitor(Performance.TIME_PROCESS))
	var physics_ms := float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
	var static_bytes := float(Performance.get_monitor(Performance.MEMORY_STATIC))
	var video_bytes := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	var routes: Dictionary = {}
	for sample in _api:
		var key := "%s %s" % [sample.method, sample.path]
		var bucket: Array = routes.get(key, [])
		bucket.append(sample)
		routes[key] = bucket
	var api_summary: Array[Dictionary] = []
	for route in routes:
		var durations: Array[float] = []
		var failures := 0
		var bytes := 0
		var cancelled := 0
		for row in routes[route]:
			durations.append(float(row.duration_ms))
			if int(row.status) >= 500: failures += 1
			bytes += int(row.response_bytes)
			if bool(row.cancelled): cancelled += 1
		var summary := _summary(durations)
		api_summary.append({
			"route": route, "count": durations.size(), "errors": failures, "cancelled": cancelled,
			"response_bytes": bytes, "p50_ms": summary.p50_ms, "p95_ms": summary.p95_ms,
			"p99_ms": summary.p99_ms, "max_ms": summary.max_ms
		})
	api_summary.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.p95_ms) > float(b.p95_ms))
	var frame := _summary(_frames)
	return {
		"schema": "etheria-performance-v1",
		"captured_at": Time.get_datetime_string_from_system(true),
		"runtime_seconds": float(Time.get_ticks_usec() - _session_started) / 1000000.0,
		"platform": {
			"os": OS.get_name(), "features": _platform_features(), "processor": OS.get_processor_name(),
			"renderer": RenderingServer.get_video_adapter_name(), "debug_build": OS.is_debug_build(),
			"viewport": get_viewport().get_visible_rect().size,
			"quality": EtheriaGraphics.get_quality() if is_instance_valid(EtheriaGraphics) else "unknown",
			"render_scale": EtheriaGraphics.get_render_scale() if is_instance_valid(EtheriaGraphics) else 1.0
		},
		"scene": _scene_path,
		"frame": {
			"fps": Engine.get_frames_per_second(), "count": frame.count, "avg_ms": frame.avg_ms,
			"p50_ms": frame.p50_ms, "p95_ms": frame.p95_ms, "p99_ms": frame.p99_ms,
			"max_ms": frame.max_ms, "over_16_7_ms": _count_over(_frames, 16.7),
			"over_33_3_ms": _count_over(_frames, 33.3), "script_process_ms": process_ms,
			"physics_process_ms": physics_ms, "gpu_time_ms": null,
			"gpu_note": "Godot Compatibility no expone un tiempo GPU fiable por frame."
		},
		"memory": {
			"static_mb": static_bytes / 1048576.0,
			"static_peak_mb": float(Performance.get_monitor(Performance.MEMORY_STATIC_MAX)) / 1048576.0,
			"render_video_mb": video_bytes / 1048576.0,
			"render_objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
			"render_primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		},
		"api": {"count": _api.size(), "by_route": api_summary},
		"timings": _timing_summary(), "counters": _counters.duplicate(true), "gauges": _gauges.duplicate(true)
	}

func export_report() -> String:
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(REPORT_DIR))
	if error != OK and error != ERR_ALREADY_EXISTS:
		push_error("Cannot create performance report directory: " + error_string(error))
		return ""
	var stamp := Time.get_datetime_string_from_system(true).replace(":", "-")
	var path := REPORT_DIR.path_join("etheria-perf-%s.json" % stamp)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write performance report: " + error_string(FileAccess.get_open_error()))
		return ""
	file.store_string(JSON.stringify(get_snapshot(), "\t") + "\n")
	file.close()
	return path

func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.name = "EtheriaPerformanceOverlay"
	_overlay.layer = 120
	add_child(_overlay)
	_panel = PanelContainer.new()
	_panel.position = Vector2(12, 12)
	_panel.custom_minimum_size = Vector2(390, 150)
	_panel.visible = false
	_overlay.add_child(_panel)
	_label = Label.new()
	_label.add_theme_color_override("font_color", Color("#f2e8cf"))
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel.add_child(_label)

func _refresh_overlay() -> void:
	if not is_instance_valid(_label):
		return
	var data := get_snapshot()
	var frame: Dictionary = data.frame
	var memory: Dictionary = data.memory
	_label.text = "ETHERIA PERF | F9 ocultar | F10 guardar\n%s\nFPS %d | frame P50/P95/P99 %.1f / %.1f / %.1f ms\nCPU scripts %.2f ms | GPU n/d (Compatibility)\nRAM %.0f MB | video %.0f MB\n%d objetos | %d primitivas | %d draw calls\n%s" % [
		str(data.scene), int(frame.fps), float(frame.p50_ms), float(frame.p95_ms), float(frame.p99_ms),
		float(frame.script_process_ms), float(memory.static_mb), float(memory.render_video_mb),
		int(memory.render_objects), int(memory.render_primitives), int(memory.draw_calls), _worldmap_gauges()
	]

func _summary(source: Array) -> Dictionary:
	var values: Array[float] = []
	var total := 0.0
	for value in source:
		var sample := float(value)
		if is_finite(sample) and sample >= 0.0:
			values.append(sample)
			total += sample
	values.sort()
	if values.is_empty():
		return {"count": 0, "avg_ms": 0.0, "p50_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "max_ms": 0.0}
	return {
		"count": values.size(), "avg_ms": total / values.size(),
		"p50_ms": _percentile(values, 0.5), "p95_ms": _percentile(values, 0.95),
		"p99_ms": _percentile(values, 0.99), "max_ms": values.back()
	}

func _percentile(sorted_values: Array[float], fraction: float) -> float:
	return sorted_values[clampi(ceili(sorted_values.size() * fraction) - 1, 0, sorted_values.size() - 1)]

func _append_bounded(values: Array, value: Variant, maximum: int) -> void:
	values.append(value)
	if values.size() > maximum:
		values.pop_front()

func _count_over(values: Array[float], threshold: float) -> int:
	var count := 0
	for value in values:
		if value > threshold: count += 1
	return count

func _timing_summary() -> Dictionary:
	var result := {}
	for name in _timings:
		var values: Array[float] = []
		for item in _timings[name]:
			values.append(float(item.ms))
		result[name] = _summary(values)
	return result

func _safe_tags(tags: Dictionary) -> Dictionary:
	var result := {}
	for key in tags:
		var value: Variant = tags[key]
		if value is String or value is int or value is float or value is bool:
			result[str(key).substr(0, 40)] = str(value).substr(0, 100) if value is String else value
	return result

func _route_key(raw: String) -> String:
	var path := raw.split("?", false)[0].strip_edges()
	var scheme := path.find("://")
	if scheme >= 0:
		var slash := path.find("/", scheme + 3)
		path = "/" if slash < 0 else path.substr(slash)
	var parts := PackedStringArray()
	for part in path.split("/", false):
		if part.is_empty(): continue
		var identifier := part.is_valid_int() or part.length() >= 24
		parts.append(":id" if identifier else part.substr(0, 64))
	return "/" + "/".join(parts)

func _worldmap_gauges() -> String:
	var keys := PackedStringArray()
	for key in _gauges:
		if str(key).begins_with("worldmap."):
			keys.append("%s=%s" % [str(key).trim_prefix("worldmap."), String.num(float(_gauges[key]), 0)])
	keys.sort()
	return "Chunks: " + (", ".join(keys) if not keys.is_empty() else "sin datos")

func _current_scene_path() -> String:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return ""
	return tree.current_scene.scene_file_path

func _platform_features() -> PackedStringArray:
	var features := PackedStringArray()
	for feature in ["mobile", "web", "web_android", "android", "windows", "linux", "macos"]:
		if OS.has_feature(feature):
			features.append(feature)
	return features
