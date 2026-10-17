extends Control

signal destination_requested(destination_id: String)
signal queue_manager_requested
signal building_selected(building: Dictionary)
signal selection_cleared
signal map_entity_selected(entity: Dictionary)
signal map_status_changed(message: String, is_error: bool)

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")
const VILLAGE_HUD_SCENE := preload("res://features/village/ui/village_hud.tscn")
const DISPLAY_SAFE_AREA := preload("res://shared/ui/display_safe_area.gd")

@onready var _world_layer: Control = $WorldLayer
@onready var _hud_layer: Control = $HudLayer
@onready var _viewport_host: SubViewportContainer = $WorldLayer/ViewportHost
@onready var _game_viewport: SubViewport = $WorldLayer/ViewportHost/GameViewport
@onready var _game_scene_slot: Node3D = $WorldLayer/ViewportHost/GameViewport/SceneSlot
@onready var _game_hud: Control = $HudLayer/VillageHUD

var _snapshot: Dictionary = {}
var _layout: Dictionary = {}
var _player: Dictionary = {}
var _active_world_id := ""
var _active_city_id := ""
var _view_mode := "village"
var _village_view: Node3D
var _world_movements: Array = []


func _ready() -> void:
	theme = UI_THEME.make_theme()
	resized.connect(_resize_game_viewport)
	if is_instance_valid(EtheriaGraphics) and not EtheriaGraphics.is_connected("quality_changed", _on_graphics_quality_changed):
		EtheriaGraphics.quality_changed.connect(_on_graphics_quality_changed)
	if is_instance_valid(EtheriaGraphics) and not EtheriaGraphics.is_connected("render_scale_changed", _on_render_scale_changed):
		EtheriaGraphics.render_scale_changed.connect(_on_render_scale_changed)
	_viewport_host.stretch = true
	if is_instance_valid(EtheriaGraphics):
		EtheriaGraphics.call("begin_adaptive_resolution")


func _exit_tree() -> void:
	if is_instance_valid(EtheriaGraphics) and EtheriaGraphics.quality_changed.is_connected(_on_graphics_quality_changed):
		EtheriaGraphics.quality_changed.disconnect(_on_graphics_quality_changed)
	if is_instance_valid(EtheriaGraphics) and EtheriaGraphics.render_scale_changed.is_connected(_on_render_scale_changed):
		EtheriaGraphics.render_scale_changed.disconnect(_on_render_scale_changed)
	if is_instance_valid(EtheriaGraphics):
		EtheriaGraphics.call("end_adaptive_resolution")


func configure(
	snapshot: Dictionary,
	layout: Dictionary,
	player: Dictionary,
	active_world_id: String,
	active_city_id: String,
	initial_view_mode: String = "village"
) -> void:
	_snapshot = snapshot
	_layout = layout
	_player = player
	_active_world_id = active_world_id
	_active_city_id = active_city_id
	_view_mode = initial_view_mode if initial_view_mode in ["village", "world_map"] else "village"
	var city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	_game_hud.call("configure", city, _player, _active_world_id, _snapshot)
	_game_hud.destination_requested.connect(_on_destination_requested)
	_game_hud.queue_manager_requested.connect(_on_queue_manager_requested)
	_game_hud.connect("camera_recenter_requested", _on_camera_recenter_requested)
	_game_hud.call("set_active_view", _view_mode)
	_mount_game_view()
	_resize_game_viewport()


func get_game_hud() -> Control:
	return _game_hud


func get_game_viewport() -> SubViewport:
	return _game_viewport


func get_scene_slot() -> Node3D:
	return _game_scene_slot


func get_modal_layer() -> Control:
	return $ModalLayer


func get_village_view() -> Node3D:
	return _village_view


func get_view_mode() -> String:
	return _view_mode

func update_snapshot(snapshot: Dictionary) -> bool:
	var old_city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	var new_city: Dictionary = snapshot.get("city", {}) if snapshot.get("city", {}) is Dictionary else {}
	var city_visuals_changed: bool = old_city.get("buildings", []) != new_city.get("buildings", []) or old_city.get("buildQueues", []) != new_city.get("buildQueues", [])
	_snapshot = snapshot.duplicate(true)
	if is_instance_valid(_game_hud):
		_game_hud.call("update_resources", new_city)
		_game_hud.call("update_activity", _snapshot, _world_movements)
		_game_hud.call("update_world_status_snapshot", _snapshot)
	if city_visuals_changed and _view_mode == "village" and is_instance_valid(_village_view) and _village_view.has_method("refresh_city_snapshot"):
		_village_view.call("refresh_city_snapshot", new_city)
	return city_visuals_changed

func update_movements(movements: Array) -> void:
	_world_movements = movements.duplicate(true)
	if is_instance_valid(_game_hud):
		_game_hud.call("update_activity", _snapshot, _world_movements)

func update_world_status_source(source: String, data: Variant) -> void:
	if is_instance_valid(_game_hud):
		_game_hud.call("update_world_status_source", source, data)


func mount_game_view() -> void:
	_mount_game_view()


func set_view_mode(mode: String) -> void:
	if mode == _view_mode or mode not in ["village", "world_map"]:
		return
	_view_mode = mode
	_mount_game_view()
	_game_hud.call("set_active_view", _view_mode)


func refresh_hud_active_view() -> void:
	if is_instance_valid(_game_hud):
		_game_hud.call("set_active_view", _view_mode)


func layout_game_hud() -> void:
	if is_instance_valid(_game_hud):
		_game_hud.call("layout_hud")
	_sync_camera_safe_frame()


func toggle_hud_more() -> void:
	if is_instance_valid(_game_hud):
		_game_hud.call("toggle_more")


func _on_destination_requested(destination_id: String) -> void:
	destination_requested.emit(destination_id)


func _on_queue_manager_requested() -> void:
	queue_manager_requested.emit()


func _on_camera_recenter_requested() -> void:
	if is_instance_valid(_village_view) and _village_view.has_method("recenter_camera"):
		_village_view.call("recenter_camera")


func _mount_game_view() -> void:
	if not is_instance_valid(_game_viewport) or not is_instance_valid(_game_scene_slot):
		return
	for child in _game_scene_slot.get_children():
		child.queue_free()
	_village_view = null
	var city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	if _view_mode == "world_map":
		var map_scene := load("res://features/worldmap/world_map_view.tscn") as PackedScene
		if map_scene == null:
			map_status_changed.emit("No se encontró la escena 3D del WorldMap.", true)
			return
		var world_map := map_scene.instantiate() as Node3D
		var season_state: Dictionary = _snapshot.get("seasonState", {}) if _snapshot.get("seasonState", {}) is Dictionary else {}
		world_map.call("setup", _active_world_id, _active_city_id, city, season_state)
		world_map.connect("entity_selected", _on_map_entity_selected)
		world_map.connect("selection_cleared", _on_selection_cleared)
		world_map.connect("map_status_changed", _on_map_status_changed)
		_game_scene_slot.add_child(world_map)
		return
	var layout_data := _layout if not _layout.is_empty() else _load_fallback_layout()
	_village_view = VillageSceneBuilder.instantiate_view(_game_scene_slot, city, layout_data)
	if _village_view == null:
		map_status_changed.emit("No se pudo construir la escena de aldea 3D.", true)
		return
	_village_view.connect("building_selected", _on_building_selected)
	_village_view.connect("selection_cleared", _on_selection_cleared)


func _on_map_entity_selected(entity: Dictionary) -> void:
	map_entity_selected.emit(entity)


func _on_building_selected(building: Dictionary) -> void:
	building_selected.emit(building)


func _on_selection_cleared() -> void:
	selection_cleared.emit()


func _on_map_status_changed(message: String, is_error: bool) -> void:
	map_status_changed.emit(message, is_error)


func _resize_game_viewport() -> void:
	if not is_instance_valid(_game_viewport):
		return
	var dimensions := size
	if dimensions.x > 0.0 and dimensions.y > 0.0:
		var render_scale := float(EtheriaGraphics.call("get_render_scale")) if is_instance_valid(EtheriaGraphics) else 1.0
		# With stretch enabled Godot owns SubViewport.size. `stretch_shrink` applies
		# the Compatibility-safe integer render scale while preserving the full-size
		# game canvas. The HUD remains outside this viewport at full logical res.
		_viewport_host.stretch_shrink = 2 if render_scale < 0.75 else 1
	layout_game_hud()


func _on_graphics_quality_changed(_quality: String) -> void:
	_resize_game_viewport()


func _on_render_scale_changed(_scale: float) -> void:
	_resize_game_viewport()


func _sync_camera_safe_frame() -> void:
	if not is_instance_valid(_game_hud) or not is_instance_valid(_village_view):
		return
	if not _game_hud.has_method("get_camera_safe_frame") or not _village_view.has_method("set_camera_safe_frame"):
		return
	var safe_frame: Vector2 = _game_hud.call("get_camera_safe_frame")
	_village_view.call("set_camera_safe_frame", safe_frame.x, safe_frame.y)


func _load_fallback_layout() -> Dictionary:
	var path := "res://assets/layout/default_layout.json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}
