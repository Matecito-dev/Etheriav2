@tool
extends Node3D

signal building_selected(building: Dictionary)
signal selection_cleared
signal editor_object_selected(object_data: Dictionary)
signal editor_selection_changed(selected_ids: Array)
signal editor_layout_changed(layout: Dictionary)
signal editor_drag_started
signal editor_drag_finished

const WORLD_WIDTH := 42.64
const WORLD_DEPTH := 26.9
const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")
const SURFACE_MATERIALS := preload("res://shared/materials/etheria_surface_materials.gd")
const VILLAGE_TERRAIN_SCENE := preload("res://features/village/terrain/village_terrain.tscn")
const VILLAGE_ROADS_SCENE := preload("res://features/village/roads/village_roads.tscn")
const VILLAGE_WALLS_SCENE := preload("res://features/village/walls/village_walls.tscn")
const VILLAGE_CAMERA_SCENE := preload("res://features/village/camera/village_camera.tscn")
const VILLAGE_LANDSCAPE_SCENE := preload("res://features/village/environment/village_landscape.tscn")
const VILLAGE_ENVIRONMENT_SCENE := preload("res://features/village/environment/village_environment.tscn")
const VILLAGE_NPC_SYSTEM_SCENE := preload("res://features/village/npcs/village_npc_system.tscn")
const VILLAGE_DECORATIONS_SCENE := preload("res://features/village/decoration/village_decorations.tscn")
const VILLAGE_LAMPS_SCENE := preload("res://features/village/lamps/village_lamps.tscn")
const BUILDING_RENDERER_SCRIPT := preload("res://features/buildings/village_building_renderer.gd")
const BUILDING_RENDERER_SCENE := preload("res://features/buildings/village_building_renderer.tscn")
const TYPE_NAMES := {
	"TOWN_HALL": "Ayuntamiento", "GOLD_MINE": "Mina de oro", "LUMBER_MILL": "Aserradero",
	"QUARRY": "Cantera", "FARM": "Granja", "BARRACKS": "Cuartel", "STABLE": "Establo",
	"ALLIANCE_CENTER": "Centro de alianzas", "LIBRARY": "Biblioteca", "STORAGE": "Almacén",
	"TOWER": "Torre", "MARKET": "Mercado"
}
var _city: Dictionary = {}
var _layout: Dictionary = {}
var _decoration_component: Node3D
var _lamp_component: Node3D
var _environment_component: Node3D
var _npc_component: Node3D
var _terrain_material: ShaderMaterial
var _terrain_component: Node3D
var _building_component: Node3D
var _building_selection_indicator: MeshInstance3D
var _selected_building_identity: Dictionary = {}
var _camera: Camera3D
var _terrain_extent_value := 4
var _mouse_dragging := false
var _last_pointer := Vector2.ZERO
var _touch_points: Dictionary = {}
var _last_pinch_distance := 0.0
var _touch_gesture_pinching := false
var _mouse_press_position := Vector2.ZERO
var _mouse_drag_distance := 0.0
var _touch_press_positions: Dictionary = {}
var _touch_drag_distance: Dictionary = {}
var _editor_mode := false
var _editor_dragging := false
var _editor_camera_dragging := false
var _editor_drag_node: Node3D
var _editor_drag_nodes: Array[Node3D] = []
var _editor_drag_offsets: Array[Vector3] = []
var _editor_drag_offset := Vector3.ZERO
var _editor_selected_id := ""
var _editor_selected_ids: Array[String] = []
var _editor_tool := "select"
var _editor_decoration_asset := "tree"
var _editor_npc_type := "guard"
var _editor_effect_type := "fireflies"
var _editor_virtual_building_type := "TOWN_HALL"
var _editor_snap_to_grid := false
var _editor_prefab: Dictionary = {}
var _editor_road_start: Vector3
var _editor_road_width := 1.1
var _editor_road_kind := "secondary"
var _editor_road_material := "cobble"
var _editor_preview_hour := -1.0
var _editor_terrain_radius := 3.0
var _editor_terrain_strength := 0.12
var _editor_terrain_material := 0
var _editor_painting := false
var _editor_last_brush_ms := 0
var _editor_flatten_height := 0.0
var _editor_flatten_initialized := false
var _construction_audio_elapsed := 0.0
var _construction_sound_phases: Dictionary = {}

@export var authoring_static_preview := false

func setup(city: Dictionary, layout: Dictionary) -> void:
	_city = city
	_layout = layout


## Reconnects an already-authored scene instance to its runtime/editor data
## without rebuilding or repositioning its saved nodes.
func attach_authored_scene_context(city: Dictionary, layout: Dictionary) -> void:
	_city = city.duplicate(true)
	_layout = layout.duplicate(true)
	authoring_static_preview = true
	_editor_mode = true
	_environment_component = get_node_or_null("EnvironmentRoot/EnvironmentComponent") as Node3D
	_camera = _find_camera(self)
	_terrain_component = get_node_or_null("TerrainRoot/TerrainComponent") as Node3D
	_building_component = get_node_or_null("BuildingsRoot/BuildingRenderer") as Node3D
	_decoration_component = get_node_or_null("DecorationsRoot/DecorationsComponent") as Node3D
	_lamp_component = get_node_or_null("LampsRoot/LampsComponent") as Node3D
	_npc_component = get_node_or_null("NPCRoot/NPCComponent") as Node3D
	_terrain_material = _terrain_component.get("terrain_material") as ShaderMaterial if is_instance_valid(_terrain_component) else null
	_bind_authored_component_context()
	if is_instance_valid(_environment_component):
		if _environment_component.has_method("set_terrain_material") and is_instance_valid(_terrain_material):
			_environment_component.call("set_terrain_material", _terrain_material)
		if _environment_component.has_method("set_lamp_component") and is_instance_valid(_lamp_component):
			_environment_component.call("set_lamp_component", _lamp_component)
	if is_instance_valid(_building_component):
		_building_component.call("set_editor_mode", true)
	for marker_value in find_children("Marcador de autoría", "Node3D", true, false):
		(marker_value as Node3D).visible = true
	set_meta("etheria_authoring_view", true)


func _find_camera(root: Node) -> Camera3D:
	if root is Camera3D:
		return root as Camera3D
	for child in root.get_children():
		var found := _find_camera(child)
		if found != null:
			return found
	return null


func _bind_authored_component_context() -> void:
	var graphics := get_node_or_null("/root/EtheriaGraphics")
	var quality := str(graphics.call("get_quality")) if is_instance_valid(graphics) else "medium"
	var ground := Callable(self, "_ground_at")
	var model := Callable(self, "_instantiate_model")
	var pick := Callable(self, "_add_editor_pick_shape")
	var bounds := Callable(self, "_collect_visual_bounds")
	if is_instance_valid(_decoration_component):
		_decoration_component.set("_world_width", WORLD_WIDTH)
		_decoration_component.set("_world_depth", WORLD_DEPTH)
		_decoration_component.set("_race", str(_city.get("race", "HUMAN")).to_upper())
		_decoration_component.set("_quality", quality)
		_decoration_component.set("_ground_sampler", ground)
		_decoration_component.set("_model_loader", model)
		_decoration_component.set("_pick_shape", pick)
		_decoration_component.set("_town_hall_level", _town_hall_level(_city))
		_decoration_component.set("_editor_preview", true)
	if is_instance_valid(_lamp_component):
		_lamp_component.set("_world_width", WORLD_WIDTH)
		_lamp_component.set("_world_depth", WORLD_DEPTH)
		_lamp_component.set("_ground_sampler", ground)
		_lamp_component.set("_model_loader", model)
		_lamp_component.set("_bounds_provider", bounds)
		_lamp_component.set("_pick_shape", pick)
	if is_instance_valid(_npc_component):
		_npc_component.set("_layout", _layout.duplicate(true))
		_npc_component.set("_city", _city.duplicate(true))
		_npc_component.set("_world_width", WORLD_WIDTH)
		_npc_component.set("_world_depth", WORLD_DEPTH)
		_npc_component.set("_ground_sampler", ground)
		if _npc_component.has_method("bind_authored_walkers"):
			_npc_component.call("bind_authored_walkers", _layout.duplicate(true), _city.duplicate(true), WORLD_WIDTH, WORLD_DEPTH, ground)


## One-time migration of the old JSON layout into editable scene nodes. The
## parent scene stores an initialized flag; later opens never reconstruct nodes
## from JSON, so removing an object in Godot remains a real edit.
func initialize_authored_scene_from_layout() -> void:
	_editor_mode = true
	if not is_instance_valid(_decoration_component):
		_decoration_component = get_node_or_null("DecorationsRoot/DecorationsComponent") as Node3D
	if is_instance_valid(_decoration_component) and _decoration_component.get_child_count() == 0:
		var scene_objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
		var legacy: Array = _layout.get("decorations", []) if _layout.get("decorations", []) is Array else []
		var represented: Dictionary = {}
		for value in scene_objects:
			if value is Dictionary and str(value.get("kind", "")) == "decoration":
				represented[str(value.get("id", ""))] = true
				if _decoration_component.has_method("add_decoration"):
					_decoration_component.call("add_decoration", value)
		for value in legacy:
			if not value is Dictionary or represented.has(str(value.get("id", ""))):
				continue
			var normalized := {"id": value.get("id", "legacy-decoration"), "kind": "decoration", "asset": value.get("asset", "tree"), "x": value.get("x", 0.5), "z": value.get("z", value.get("y", 0.5)), "scale": value.get("scale", 1.0), "rotation": value.get("rotation", 0.0), "locked": value.get("locked", false), "source": value.get("source", "manual"), "requiredTownHallLevel": value.get("requiredTownHallLevel", 1)}
			if _decoration_component.has_method("add_decoration"):
				_decoration_component.call("add_decoration", normalized)
	var roads := get_node_or_null("RoadsRoot/RoadsComponent")
	var road_items: Array = _layout.get("roads", []) if _layout.get("roads", []) is Array else []
	if is_instance_valid(roads) and roads.get_child_count() == 0 and not road_items.is_empty():
		var quality := _authored_quality()
		roads.call("configure", _layout, WORLD_WIDTH, WORLD_DEPTH, Callable(self, "_ground_at"), quality, true)
	var walls := get_node_or_null("WallsRoot/WallsComponent")
	var wall: Dictionary = _layout.get("wall", {}) if _layout.get("wall", {}) is Dictionary else {}
	if is_instance_valid(walls) and walls.get_child_count() == 0 and bool(wall.get("enabled", false)):
		walls.call("configure", wall, WORLD_WIDTH, WORLD_DEPTH, Callable(self, "_instantiate_model"), Callable(self, "_collect_visual_bounds"), _authored_quality(), true)
	var plaza_root := get_node_or_null("PlazaRoot")
	var plaza: Dictionary = _layout.get("plaza", {}) if _layout.get("plaza", {}) is Dictionary else {}
	if is_instance_valid(plaza_root) and plaza_root.get_child_count() == 0 and bool(plaza.get("enabled", false)):
		_add_plaza()
	var lamps := get_node_or_null("LampsRoot/LampsComponent")
	if is_instance_valid(lamps) and lamps.get_child_count() == 0:
		var lamp_objects: Array = []
		for value in _layout.get("sceneObjects", []):
			if value is Dictionary and str(value.get("kind", "")) == "lamp":
				lamp_objects.append(value)
		for value in lamp_objects:
			lamps.call("add_lamp", value)
	var known_ids: Dictionary = {}
	for node in find_children("*", "Node3D", true, false):
		if node.has_meta("editor_object"):
			known_ids[str(node.get_meta("editor_object", {}).get("id", ""))] = true
	for value in _layout.get("sceneObjects", []):
		if not value is Dictionary:
			continue
		var kind := str(value.get("kind", ""))
		var object_id := str(value.get("id", ""))
		if kind in ["npc_spawn", "ambient_effect"] and not known_ids.has(object_id):
			_add_scene_layout_object(value)
			known_ids[object_id] = true
	_bind_authored_component_context()
	if is_instance_valid(_environment_component) and is_instance_valid(_lamp_component) and _environment_component.has_method("set_lamp_component"):
		_environment_component.call("set_lamp_component", _lamp_component)
	if is_instance_valid(_lamp_component) and _lamp_component.has_method("bind_authored_lights"):
		_lamp_component.call("bind_authored_lights")
	var authored_object_ids: Array[String] = []
	var authored_road_ids: Array[String] = []
	for node in find_children("*", "Node3D", true, false):
		if not node.has_meta("editor_object"):
			continue
		var data: Dictionary = node.get_meta("editor_object", {})
		var object_id := str(data.get("id", ""))
		if object_id.is_empty():
			continue
		if str(data.get("kind", "")) in ["decoration", "lamp", "npc_spawn", "ambient_effect"] and not authored_object_ids.has(object_id):
			authored_object_ids.append(object_id)
		elif str(data.get("kind", "")) == "road" and not authored_road_ids.has(object_id):
			authored_road_ids.append(object_id)
	set_meta("etheria_managed_layout_object_ids", authored_object_ids)
	set_meta("etheria_managed_road_ids", authored_road_ids)
	set_meta("etheria_layout_imported", true)

func _authored_quality() -> String:
	var graphics := get_node_or_null("/root/EtheriaGraphics")
	return str(graphics.call("get_quality")) if is_instance_valid(graphics) else "medium"

func refresh_city_snapshot(city: Dictionary) -> void:
	if city.is_empty():
		return
	var previous_town_hall_level := _town_hall_level(_city)
	_city = city.duplicate(true)
	if previous_town_hall_level != _town_hall_level(_city) and is_instance_valid(_decoration_component):
		_configure_decoration_component()
	if is_instance_valid(_npc_component):
		_npc_component.call("refresh_city_snapshot", _city.duplicate(true))
	if not is_instance_valid(_building_component):
		return
	var previous_selection := _selected_building_identity.duplicate(true)
	# Rebuild only the city buildings when their authoritative levels or queues
	# change. Keep terrain, NPCs, lighting, HUD, and camera intact.
	_building_component.free()
	_building_component = null
	_add_buildings()
	_sync_construction_audio()
	if not previous_selection.is_empty():
		set_selected_building(previous_selection)

func set_selected_building(building: Dictionary) -> void:
	_selected_building_identity = building.duplicate(true)
	if not is_instance_valid(_building_selection_indicator):
		_create_building_selection_indicator()
	if not is_instance_valid(_building_component) or not is_instance_valid(_building_selection_indicator):
		return
	var selected_id := str(building.get("id", ""))
	var selected_type := str(building.get("type", "")).to_upper()
	var selected_x := int(building.get("positionX", building.get("x", -1)))
	var selected_y := int(building.get("positionY", building.get("y", -1)))
	for holder_value in _building_component.get_children():
		var holder := holder_value as Node3D
		if holder == null or not holder.visible:
			continue
		var body := holder.get_node_or_null("SelectionArea") as StaticBody3D
		if body == null:
			continue
		var building_data: Dictionary = body.get_meta("building_data", {})
		var matches_id := not selected_id.is_empty() and str(building_data.get("id", "")) == selected_id
		var matches_position := selected_id.is_empty() and str(building_data.get("type", "")).to_upper() == selected_type and int(building_data.get("positionX", building_data.get("x", -2))) == selected_x and int(building_data.get("positionY", building_data.get("y", -2))) == selected_y
		if matches_id or matches_position:
			_show_building_selection_indicator(holder)
			return
	_building_selection_indicator.visible = false

func clear_building_selection() -> void:
	_selected_building_identity.clear()
	if is_instance_valid(_building_selection_indicator):
		_building_selection_indicator.visible = false

func _create_building_selection_indicator() -> void:
	if is_instance_valid(_building_selection_indicator):
		return
	var torus := TorusMesh.new()
	torus.inner_radius = 0.91
	torus.outer_radius = 1.0
	torus.rings = 4
	torus.ring_segments = 32
	_building_selection_indicator = MeshInstance3D.new()
	_building_selection_indicator.name = "Indicador de selección de edificio"
	_building_selection_indicator.mesh = torus
	_building_selection_indicator.rotation.x = PI * 0.5
	_building_selection_indicator.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_building_selection_indicator.visible = false
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#ffd36b")
	material.emission_enabled = true
	material.emission = Color("#e1a82e")
	material.emission_energy_multiplier = 0.55
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_building_selection_indicator.material_override = material
	add_child(_building_selection_indicator)

func _show_building_selection_indicator(holder: Node3D) -> void:
	_create_building_selection_indicator()
	if not is_instance_valid(_building_selection_indicator):
		return
	var visual_root := holder.get_node_or_null("VisualRoot") as Node3D
	var bounds := _collect_visual_bounds(visual_root, holder.global_transform) if visual_root != null else AABB()
	if bounds.size == Vector3.ZERO:
		_building_selection_indicator.visible = false
		return
	var radius := clampf(maxf(bounds.size.x, bounds.size.z) * 0.46, 1.7, 4.8)
	_building_selection_indicator.scale = Vector3(radius, radius, 1.0)
	_building_selection_indicator.global_position = Vector3(holder.global_position.x, bounds.position.y + 0.08, holder.global_position.z)
	_building_selection_indicator.visible = true

func _ready() -> void:
	if Engine.is_editor_hint() and authoring_static_preview:
		return
	_build_scene()
	var graphics := get_node_or_null("/root/EtheriaGraphics")
	var quality_callback := Callable(self, "_on_graphics_quality_changed")
	if graphics != null and not graphics.is_connected("quality_changed", quality_callback):
		graphics.connect("quality_changed", quality_callback)

func _exit_tree() -> void:
	if not Engine.is_editor_hint() and is_instance_valid(EtheriaAudio):
		EtheriaAudio.set_construction_ambience(self, false)
	_construction_sound_phases.clear()
	var graphics := get_node_or_null("/root/EtheriaGraphics")
	var quality_callback := Callable(self, "_on_graphics_quality_changed")
	if graphics != null and graphics.is_connected("quality_changed", quality_callback):
		graphics.disconnect("quality_changed", quality_callback)

func _on_graphics_quality_changed(quality: String) -> void:
	if is_instance_valid(_terrain_component) and _terrain_component.has_method("set_quality"):
		_terrain_component.call("set_quality", quality)
		_terrain_material = _terrain_component.get("terrain_material") as ShaderMaterial
		if is_instance_valid(_environment_component):
			_environment_component.call("set_terrain_material", _terrain_material)
	var roads := get_node_or_null("RoadsRoot/RoadsComponent")
	if is_instance_valid(roads) and roads.has_method("set_quality"):
		roads.call("set_quality", quality)

func build_authoring_preview(scene_owner: Node) -> void:
	authoring_static_preview = true
	_build_scene()
	set_editor_mode(true)
	set_meta("etheria_authoring_view", true)
	_assign_authoring_owners(self, scene_owner)

func _assign_authoring_owners(node: Node, scene_owner: Node) -> void:
	if node != scene_owner:
		node.owner = scene_owner
	if node.has_meta("etheria_asset_instance"):
		return
	for child in node.get_children():
		_assign_authoring_owners(child, scene_owner)

func _process(delta: float) -> void:
	if Engine.is_editor_hint() and authoring_static_preview:
		return
	_fit_camera()
	_update_construction_audio(delta)

func _update_construction_audio(delta: float) -> void:
	if Engine.is_editor_hint() or not is_instance_valid(EtheriaAudio) or not is_instance_valid(_building_component):
		return
	_construction_audio_elapsed += delta
	if _construction_audio_elapsed < 1.0:
		return
	_construction_audio_elapsed = 0.0
	var sites: Array[Dictionary] = _building_component.call("get_active_construction_sites")
	_sync_construction_audio()
	var active_ids: Dictionary = {}
	var now := float(EtheriaWorldTime.get_unix_time()) if is_instance_valid(EtheriaWorldTime) else 0.0
	if now > 0.0:
		for site in sites:
			var queue: Dictionary = site.get("queue", {}) if site.get("queue", {}) is Dictionary else {}
			var started_at := str(queue.get("startedAt", ""))
			var completes_at := str(queue.get("completesAt", ""))
			if started_at.is_empty() or completes_at.is_empty():
				continue
			var start := float(Time.get_unix_time_from_datetime_string(started_at))
			var finish := float(Time.get_unix_time_from_datetime_string(completes_at))
			if not is_finite(start) or not is_finite(finish) or finish <= start:
				continue
			var site_id := str(site.get("id", ""))
			if site_id.is_empty():
				continue
			active_ids[site_id] = true
			var progress := clampf((now - start) / (finish - start), 0.0, 1.0)
			var phase := "finishing"
			if progress < 0.15:
				phase = "foundation"
			elif progress < 0.45:
				phase = "frame"
			elif progress < 0.75:
				phase = "structure"
			elif progress < 0.95:
				phase = "roof"
			if str(_construction_sound_phases.get(site_id, "")) != phase:
				_construction_sound_phases[site_id] = phase
				var position: Variant = site.get("position", Vector3.ZERO)
				if position is Vector3:
					EtheriaAudio.play_construction_step(phase, self, position)
	for site_id in _construction_sound_phases.keys():
		if not active_ids.has(site_id):
			_construction_sound_phases.erase(site_id)

func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() and authoring_static_preview:
		return
	if _editor_mode:
		_handle_editor_input(event)
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_mouse_dragging = event.pressed
			_last_pointer = event.position
			if event.pressed:
				_mouse_press_position = event.position
				_mouse_drag_distance = 0.0
			elif _mouse_drag_distance < 7.0:
				_select_building_at(event.position)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(_camera_zoom() * 0.88)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(_camera_zoom() * 1.14)
	elif event is InputEventMouseMotion and _mouse_dragging:
		_mouse_drag_distance += event.relative.length()
		_pan_camera(event.position - _last_pointer)
		_last_pointer = event.position
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touch_points[event.index] = event.position
			_touch_press_positions[event.index] = event.position
			_touch_drag_distance[event.index] = 0.0
			if _touch_points.size() == 2:
				_touch_gesture_pinching = true
				var values: Array = _touch_points.values()
				_last_pinch_distance = values[0].distance_to(values[1])
		else:
			if not _touch_gesture_pinching and _touch_points.size() == 1 and _touch_drag_distance.has(event.index) and float(_touch_drag_distance[event.index]) < 14.0:
				_select_building_at(event.position)
			_touch_points.erase(event.index)
			_touch_press_positions.erase(event.index)
			_touch_drag_distance.erase(event.index)
			_last_pinch_distance = 0.0
			if _touch_points.is_empty():
				_touch_gesture_pinching = false
	elif event is InputEventScreenDrag:
		if not _touch_points.has(event.index):
			return
		var old_values: Array = _touch_points.values()
		var old_distance: float = old_values[0].distance_to(old_values[1]) if old_values.size() >= 2 else 0.0
		_touch_points[event.index] = event.position
		var new_values: Array = _touch_points.values()
		if new_values.size() >= 2:
			_touch_gesture_pinching = true
			var new_distance: float = new_values[0].distance_to(new_values[1])
			if old_distance > 1.0 and new_distance > 1.0:
				_set_zoom(_camera_zoom() * old_distance / new_distance)
			_last_pinch_distance = new_distance
		elif not _touch_gesture_pinching:
			_touch_drag_distance[event.index] = float(_touch_drag_distance.get(event.index, 0.0)) + event.relative.length()
			_pan_camera(event.relative)

func set_editor_mode(enabled: bool) -> void:
	_editor_mode = enabled
	if is_instance_valid(_decoration_component):
		_configure_decoration_component()
	if is_instance_valid(_building_component):
		_building_component.call("set_editor_mode", enabled)
	for marker_value in find_children("Marcador de autoría", "Node3D", true, false):
		var marker := marker_value as Node3D
		marker.visible = enabled
		var object_root := marker.get_parent() as Node3D
		var selector := object_root.get_node_or_null("Selector de editor") as StaticBody3D if object_root != null else null
		if selector != null:
			selector.collision_layer = 2 if enabled else 0
	var editor_settings: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
	var editor_layers: Dictionary = editor_settings.get("layers", {}) if editor_settings.get("layers", {}) is Dictionary else {}
	var layer_roots := {
		"npcSpawns": ["NPCSpawnRoot", "NPCRoot"],
		"effects": ["AmbientEffectsRoot"],
	}
	for layer_name in layer_roots:
		for root_name in layer_roots[layer_name]:
			_scene_root(str(root_name)).visible = not enabled or bool(editor_layers.get(layer_name, true))
	_editor_snap_to_grid = bool(editor_settings.get("snapToGrid", false))
	_editor_preview_hour = float(editor_settings.get("lightingPreviewHour", 12.0)) if enabled else -1.0
	_editor_dragging = false
	_editor_camera_dragging = false
	_editor_drag_node = null
	_editor_drag_nodes.clear()
	_editor_drag_offsets.clear()
	_editor_selected_id = ""
	_editor_selected_ids.clear()
	_editor_road_start = Vector3.INF
	if enabled:
		for candidate in find_children("*", "Node3D", true, false):
			var node := candidate as Node3D
			var data := _editor_object_data(node)
			if str(data.get("kind", "")) == "building":
				var editor_buildings: Dictionary = _layout.get("editor", {}).get("buildings", {}) if _layout.get("editor", {}) is Dictionary else {}
				var building_meta: Dictionary = editor_buildings.get(str(data.get("key", "")), {}) if editor_buildings.get(str(data.get("key", "")), {}) is Dictionary else {}
				if bool(building_meta.get("hidden", false)): node.visible = true
		_add_virtual_buildings()
	else:
		for candidate in find_children("*", "Node3D", true, false):
			var node := candidate as Node3D
			var data := _editor_object_data(node)
			if str(data.get("kind", "")) == "building":
				var editor_buildings: Dictionary = _layout.get("editor", {}).get("buildings", {}) if _layout.get("editor", {}) is Dictionary else {}
				var building_meta: Dictionary = editor_buildings.get(str(data.get("key", "")), {}) if editor_buildings.get(str(data.get("key", "")), {}) is Dictionary else {}
				node.visible = not bool(building_meta.get("hidden", false))

	if is_instance_valid(_environment_component):
		_environment_component.call("set_preview_hour", _editor_preview_hour)

func editor_get_layout() -> Dictionary:
	return _layout.duplicate(true)

func editor_set_decoration_required_level(object_id: String, level: int) -> bool:
	var node := _find_editor_object(object_id)
	if node == null:
		return false
	var data := _editor_object_data(node)
	if str(data.get("kind", "")) != "decoration" or bool(data.get("locked", false)):
		return false
	var required_level := clampi(level, 1, 25)
	data["requiredTownHallLevel"] = required_level
	node.set_meta("editor_object", data)
	var scene_objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
	for index in range(scene_objects.size()):
		if scene_objects[index] is Dictionary and str(scene_objects[index].get("id", "")) == object_id:
			var item: Dictionary = scene_objects[index].duplicate(true)
			item["requiredTownHallLevel"] = required_level
			scene_objects[index] = item
	_layout["sceneObjects"] = scene_objects
	var legacy: Array = _layout.get("decorations", []) if _layout.get("decorations", []) is Array else []
	for index in range(legacy.size()):
		if legacy[index] is Dictionary and str(legacy[index].get("id", "")) == object_id:
			var item: Dictionary = legacy[index].duplicate(true)
			item["requiredTownHallLevel"] = required_level
			legacy[index] = item
	_layout["decorations"] = legacy
	return true

func editor_get_city() -> Dictionary:
	return _city.duplicate(true)

func editor_get_selected_ids() -> Array:
	return _editor_selected_ids.duplicate()

func set_editor_selection(object_ids: Array) -> void:
	_editor_selected_ids.clear()
	for value in object_ids:
		var object_id := str(value)
		if not object_id.is_empty() and _find_editor_object(object_id) != null and not _editor_selected_ids.has(object_id):
			_editor_selected_ids.append(object_id)
	_editor_selected_id = _editor_selected_ids.back() if not _editor_selected_ids.is_empty() else ""
	if _editor_selected_ids.is_empty():
		selection_cleared.emit()
	else:
		var selected := _find_editor_object(_editor_selected_id)
		if selected != null: editor_object_selected.emit(_editor_object_data(selected))
	editor_selection_changed.emit(_editor_selected_ids.duplicate())

func set_editor_tool(tool: String, decoration_asset: String = "tree") -> void:
	var valid_tools := ["select", "road", "decoration", "lamp", "npc_spawn", "ambient_effect", "virtual_building", "prefab", "terrain_raise", "terrain_lower", "terrain_flatten", "terrain_smooth", "terrain_paint"]
	_editor_tool = tool if tool in valid_tools else "select"
	var decoration_assets := ["tree", "bush", "garden", "barrel", "crate", "cart", "well", "house", "market_stall", "stall_red", "stall_green", "fountain", "tree_round", "hedge", "banner", "banner_red", "banner_green"]
	_editor_decoration_asset = decoration_asset if decoration_asset in decoration_assets else "tree"
	_editor_painting = false
	if _editor_tool == "terrain_flatten":
		_editor_flatten_height = 0.0
		_editor_flatten_initialized = false

func set_editor_scene_object_options(npc_type: String, effect_type: String) -> void:
	_editor_npc_type = npc_type if npc_type == "guard" else "guard"
	_editor_effect_type = effect_type if effect_type in ["smoke", "fireflies", "embers", "leaves", "mist"] else "fireflies"

func editor_set_ambient_effect_options(object_id: String, effect_type: String, intensity: float) -> bool:
	if effect_type not in ["smoke", "fireflies", "embers", "leaves", "mist"]:
		return false
	var node := _find_editor_object(object_id)
	if node == null:
		return false
	var data := _editor_object_data(node)
	if str(data.get("kind", "")) != "ambient_effect" or bool(data.get("locked", false)):
		return false
	data["effectType"] = effect_type
	data["intensity"] = clampf(intensity, 0.25, 2.0)
	data["name"] = "Efecto · " + effect_type
	node.set_meta("editor_object", data)
	_configure_ambient_effect_particles(node, data)
	var label := node.get_node_or_null("Marcador de autoría/Etiqueta") as Label3D
	if label != null:
		label.text = effect_type.to_upper()
	var objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
	for index in range(objects.size()):
		if objects[index] is Dictionary and str(objects[index].get("id", "")) == object_id:
			var item: Dictionary = objects[index].duplicate(true)
			item["effectType"] = effect_type
			item["intensity"] = data["intensity"]
			objects[index] = item
			break
	_layout["sceneObjects"] = objects
	editor_layout_changed.emit(_layout.duplicate(true))
	return true

func set_editor_virtual_building_type(building_type: String) -> void:
	if TYPE_NAMES.has(building_type):
		_editor_virtual_building_type = building_type

func set_editor_snap_to_grid(enabled: bool) -> void:
	_editor_snap_to_grid = enabled
	var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
	editor["snapToGrid"] = enabled
	_layout["editor"] = editor
	editor_layout_changed.emit(_layout.duplicate(true))

func set_editor_prefab(prefab: Dictionary) -> void:
	_editor_prefab = prefab.duplicate(true)

func set_editor_terrain_brush(mode: String, radius: float, strength: float, material_index: int) -> void:
	if mode not in ["raise", "lower", "flatten", "smooth", "paint"]:
		return
	_editor_terrain_radius = clampf(radius, 0.5, 12.0)
	_editor_terrain_strength = clampf(strength, 0.01, 1.0)
	_editor_terrain_material = clampi(material_index, 0, 4)
	if mode == "flatten" and _editor_tool != "terrain_flatten":
		_editor_flatten_initialized = false

func set_editor_transform(object_id: String, scale_value: float, rotation_degrees: float) -> void:
	var node := _find_editor_object(object_id)
	if node == null:
		return
	var data := _editor_object_data(node)
	if bool(data.get("locked", false)):
		return
	var scale := clampf(scale_value, 0.1, 3.0)
	var rotation := deg_to_rad(rotation_degrees)
	var base_scale := float(data.get("baseScale", 1.0))
	var rendered_scale := _effective_building_scale(scale) if str(data.get("kind", "")) in ["building", "virtual_building"] else scale
	node.scale = Vector3.ONE * base_scale * rendered_scale
	node.rotation.y = rotation
	data["scale"] = scale
	data["rotation"] = rotation
	node.set_meta("editor_object", data)
	_write_editor_object_transform(data)

func _handle_editor_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_set_zoom(_camera_zoom() * 0.9)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_set_zoom(_camera_zoom() * 1.11)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_MIDDLE or event.button_index == MOUSE_BUTTON_RIGHT:
			_editor_camera_dragging = event.pressed
			_last_pointer = event.position
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if _editor_tool != "select":
					if _editor_tool == "virtual_building" and _begin_move_existing_building(event.position, event.shift_pressed):
						get_viewport().set_input_as_handled()
						return
					_editor_painting = _editor_tool.begins_with("terrain_")
					if _editor_painting: editor_drag_started.emit()
					var placement_ground: Variant = _editor_ground_point(event.position)
					if placement_ground != null: _editor_place_at(placement_ground)
					get_viewport().set_input_as_handled()
					return
				_editor_drag_node = _pick_editor_object(event.position)
				if _editor_drag_node != null:
					_begin_editor_object_drag(_editor_drag_node, event.shift_pressed, event.position)
				else:
					var ground: Variant = _editor_ground_point(event.position)
					if ground != null: _editor_place_at(ground)
					if not event.shift_pressed: _clear_editor_selection()
				get_viewport().set_input_as_handled()
			else:
				_finish_editor_gesture()
				_editor_drag_node = null
				_editor_drag_nodes.clear()
				_editor_drag_offsets.clear()
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if _editor_painting:
			var brush_ground: Variant = _editor_ground_point(event.position)
			if brush_ground != null: _editor_place_at(brush_ground)
			get_viewport().set_input_as_handled()
		elif _editor_dragging:
			var ground: Variant = _editor_ground_point(event.position)
			if ground != null: _move_editor_selection(ground)
			get_viewport().set_input_as_handled()
		elif _editor_camera_dragging:
			_pan_camera(event.position - _last_pointer)
			_last_pointer = event.position
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		if event.pressed:
			if _editor_tool != "select":
				if _editor_tool == "virtual_building" and _begin_move_existing_building(event.position, false):
					get_viewport().set_input_as_handled()
					return
				_editor_painting = _editor_tool.begins_with("terrain_")
				if _editor_painting: editor_drag_started.emit()
				var placement_ground: Variant = _editor_ground_point(event.position)
				if placement_ground != null: _editor_place_at(placement_ground)
				get_viewport().set_input_as_handled()
				return
			_editor_drag_node = _pick_editor_object(event.position)
			if _editor_drag_node != null:
				_begin_editor_object_drag(_editor_drag_node, false, event.position)
			else:
				var ground: Variant = _editor_ground_point(event.position)
				if ground != null: _editor_place_at(ground)
				_clear_editor_selection()
		else:
			_finish_editor_gesture()
			_editor_drag_node = null
			_editor_drag_nodes.clear()
			_editor_drag_offsets.clear()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if _editor_painting:
			var brush_ground: Variant = _editor_ground_point(event.position)
			if brush_ground != null: _editor_place_at(brush_ground)
			get_viewport().set_input_as_handled()
		elif _editor_dragging:
			var ground: Variant = _editor_ground_point(event.position)
			if ground != null: _move_editor_selection(ground)
			get_viewport().set_input_as_handled()

func _begin_editor_object_drag(node: Node3D, additive: bool, screen_position: Vector2) -> void:
	var object_data := _editor_object_data(node)
	var object_id := str(object_data.get("id", ""))
	if object_id.is_empty(): return
	if additive:
		if _editor_selected_ids.has(object_id): _editor_selected_ids.erase(object_id)
		else: _editor_selected_ids.append(object_id)
	else:
		_editor_selected_ids = [object_id]
	_editor_selected_id = object_id if _editor_selected_ids.has(object_id) else (_editor_selected_ids.back() if not _editor_selected_ids.is_empty() else "")
	if _editor_selected_ids.is_empty():
		_editor_drag_nodes.clear()
		_editor_drag_offsets.clear()
		_editor_dragging = false
		selection_cleared.emit()
		editor_selection_changed.emit([])
		return
	var primary := _find_editor_object(_editor_selected_id)
	if primary != null: editor_object_selected.emit(_editor_object_data(primary))
	editor_selection_changed.emit(_editor_selected_ids.duplicate())
	if not _editor_selected_ids.has(object_id): return
	var ground: Variant = _editor_ground_point(screen_position)
	if ground == null: return
	_editor_drag_nodes.clear()
	_editor_drag_offsets.clear()
	for selected_id in _editor_selected_ids:
		var selected_node := _find_editor_object(selected_id)
		if selected_node == null or bool(_editor_object_data(selected_node).get("locked", false)): continue
		_editor_drag_nodes.append(selected_node)
		_editor_drag_offsets.append(selected_node.global_position - ground)
	if not _editor_drag_nodes.is_empty():
		_editor_dragging = true
		editor_drag_started.emit()

func _move_editor_selection(ground: Vector3) -> void:
	for index in range(_editor_drag_nodes.size()):
		if is_instance_valid(_editor_drag_nodes[index]):
			_move_editor_object(_editor_drag_nodes[index], ground + _editor_drag_offsets[index])

func _begin_move_existing_building(screen_position: Vector2, additive: bool) -> bool:
	var node := _pick_editor_object(screen_position)
	if node == null:
		return false
	var data := _editor_object_data(node)
	if str(data.get("kind", "")) not in ["building", "virtual_building"]:
		return false
	# A placement tool must not silently create a second building when the user
	# starts the gesture on an existing one. Preserve the active tool so the dock
	# continues to reflect whether the next empty-ground click places an object.
	_editor_drag_node = node
	_begin_editor_object_drag(node, additive, screen_position)
	return true

func editor_move_selected_by(delta: Vector3) -> void:
	if _editor_selected_ids.is_empty(): return
	editor_drag_started.emit()
	for object_id in _editor_selected_ids:
		var node := _find_editor_object(object_id)
		if node != null and not bool(_editor_object_data(node).get("locked", false)):
			_move_editor_object(node, node.global_position + delta)
	editor_layout_changed.emit(_layout.duplicate(true))
	var primary := _find_editor_object(_editor_selected_id)
	if primary != null: editor_object_selected.emit(_editor_object_data(primary))
	editor_drag_finished.emit()

func _finish_editor_gesture() -> void:
	if _editor_painting:
		_editor_painting = false
		editor_layout_changed.emit(_layout.duplicate(true))
		editor_drag_finished.emit()
	if _editor_dragging:
		_editor_dragging = false
		editor_layout_changed.emit(_layout.duplicate(true))
		var primary := _find_editor_object(_editor_selected_id)
		if primary != null: editor_object_selected.emit(_editor_object_data(primary))
		editor_drag_finished.emit()

func _clear_editor_selection() -> void:
	_editor_selected_id = ""
	_editor_selected_ids.clear()
	selection_cleared.emit()
	editor_selection_changed.emit([])
func _editor_place_at(point: Vector3) -> void:
	var x := clampf(point.x / WORLD_WIDTH + 0.5, 0.0, 1.0)
	var z := clampf(point.z / WORLD_DEPTH + 0.5, 0.0, 1.0)
	if _editor_tool in ["virtual_building", "decoration", "lamp", "npc_spawn", "ambient_effect", "road", "prefab"]:
		x = _snap_normalized(x, WORLD_WIDTH)
		z = _snap_normalized(z, WORLD_DEPTH)
	if _editor_tool == "prefab":
		_place_editor_prefab(x, z)
	elif _editor_tool == "virtual_building":
		var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
		var virtual_buildings: Array = editor.get("virtualBuildings", []) if editor.get("virtualBuildings", []) is Array else []
		var object_id := "planning-%s" % str(Time.get_ticks_usec())
		var position_x := -90000 - virtual_buildings.size() * 2 - 1
		var position_y := -90000 - virtual_buildings.size() * 2 - 2
		var anchor := {"x": x, "y": z, "scale": 1.0, "rotation": 0.0}
		var item := {"id": object_id, "type": _editor_virtual_building_type, "level": 1, "positionX": position_x, "positionY": position_y, "anchor": anchor}
		virtual_buildings.append(item)
		editor["virtualBuildings"] = virtual_buildings
		_layout["editor"] = editor
		var anchors: Dictionary = _layout.get("anchors", {}) if _layout.get("anchors", {}) is Dictionary else {}
		anchors["%d:%d" % [position_x, position_y]] = anchor.duplicate(true)
		_layout["anchors"] = anchors
		_add_virtual_buildings()
		_editor_selected_id = object_id
		_editor_selected_ids = [object_id]
		editor_drag_started.emit()
		var created := _find_editor_object(object_id)
		if created != null: editor_object_selected.emit(_editor_object_data(created))
		editor_selection_changed.emit(_editor_selected_ids.duplicate())
		editor_layout_changed.emit(_layout.duplicate(true))
		editor_drag_finished.emit()
	elif _editor_tool in ["decoration", "lamp", "npc_spawn", "ambient_effect"]:
		var object_id := "scene-%s-%s" % [_editor_tool, str(Time.get_ticks_usec())]
		var item := {"id": object_id, "kind": _editor_tool, "x": x, "z": z, "scale": 1.0, "rotation": 0.0, "source": "manual", "locked": false}
		if _editor_tool == "decoration": item["asset"] = _editor_decoration_asset
		if _editor_tool == "lamp": item["asset"] = "lamp"
		if _editor_tool == "lamp":
			item["light"] = {"color": "#ffc978", "intensity": 1.7, "distance": 8.0}
		elif _editor_tool == "npc_spawn":
			item["npcType"] = _editor_npc_type
			if is_instance_valid(_npc_component) and _npc_component.has_method("nearest_safe_route_point"):
				var nearest: Vector2 = _npc_component.call("nearest_safe_route_point", Vector2(point.x, point.z))
				item["x"] = clampf(nearest.x / WORLD_WIDTH + 0.5, 0.0, 1.0)
				item["z"] = clampf(nearest.y / WORLD_DEPTH + 0.5, 0.0, 1.0)
		elif _editor_tool == "ambient_effect":
			item["effectType"] = _editor_effect_type
			item["intensity"] = 1.0
		var scene_objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
		scene_objects.append(item)
		_layout["sceneObjects"] = scene_objects
		_add_scene_layout_object(item)
		_editor_selected_id = object_id
		_editor_selected_ids = [object_id]
		editor_drag_started.emit()
		var created := _find_editor_object(object_id)
		if created != null:
			editor_object_selected.emit(_editor_object_data(created))
		editor_selection_changed.emit(_editor_selected_ids.duplicate())
		editor_layout_changed.emit(_layout.duplicate(true))
		editor_drag_finished.emit()
	elif _editor_tool == "road":
		point.y = _ground_at(x, z)
		if _editor_road_start == Vector3.INF:
			_editor_road_start = point
		else:
			editor_drag_started.emit()
			var start_x := clampf(_editor_road_start.x / WORLD_WIDTH + 0.5, 0.0, 1.0)
			var start_z := clampf(_editor_road_start.z / WORLD_DEPTH + 0.5, 0.0, 1.0)
			var roads: Array = _layout.get("roads", []) if _layout.get("roads", []) is Array else []
			var road := {"id": "road-%s" % str(Time.get_ticks_usec()), "kind": _editor_road_kind, "material": _editor_road_material, "width": _editor_road_width, "source": "manual", "points": [{"x": start_x, "z": start_z}, {"x": x, "z": z}]}
			roads.append(road)
			_layout["roads"] = roads
			_refresh_road_geometry()
			_editor_selected_id = str(road["id"])
			_editor_selected_ids = [_editor_selected_id]
			var created := _find_editor_object(_editor_selected_id)
			if created != null: editor_object_selected.emit(_editor_object_data(created))
			editor_selection_changed.emit(_editor_selected_ids.duplicate())
			_editor_road_start = Vector3.INF
			editor_layout_changed.emit(_layout.duplicate(true))
			editor_drag_finished.emit()
	elif _editor_tool.begins_with("terrain_"):
		if _apply_terrain_brush(x, z):
			editor_layout_changed.emit(_layout.duplicate(true))

func _place_editor_prefab(center_x: float, center_z: float) -> void:
	var items: Array = _editor_prefab.get("items", []) if _editor_prefab.get("items", []) is Array else []
	if items.is_empty(): return
	editor_drag_started.emit()
	var roads: Array = _layout.get("roads", []) if _layout.get("roads", []) is Array else []
	var scene_objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
	var selected_ids: Array[String] = []
	for descriptor in items:
		if not descriptor is Dictionary: continue
		if str(descriptor.get("kind", "")) == "road":
			var points: Array = []
			for point in descriptor.get("points", []):
				if not point is Dictionary: continue
				points.append({"x": clampf(center_x + float(point.get("dx", 0.0)) / WORLD_WIDTH, 0.0, 1.0), "z": clampf(center_z + float(point.get("dz", 0.0)) / WORLD_DEPTH, 0.0, 1.0)})
			if points.size() < 2: continue
			var road_id := "road-prefab-%s" % str(Time.get_ticks_usec())
			var road := {"id": road_id, "kind": str(descriptor.get("roadKind", "secondary")), "material": str(descriptor.get("material", "cobble")), "width": clampf(float(descriptor.get("width", 1.1)), 0.35, 3.0), "source": "manual", "points": points}
			roads.append(road)
			selected_ids.append(road_id)
		else:
			var object_kind := str(descriptor.get("kind", "decoration"))
			if object_kind not in ["decoration", "lamp"]: continue
			var object_id := "scene-prefab-%s" % str(Time.get_ticks_usec())
			var item := {"id": object_id, "kind": object_kind, "asset": str(descriptor.get("asset", "tree")), "x": clampf(center_x + float(descriptor.get("dx", 0.0)) / WORLD_WIDTH, 0.0, 1.0), "z": clampf(center_z + float(descriptor.get("dz", 0.0)) / WORLD_DEPTH, 0.0, 1.0), "scale": clampf(float(descriptor.get("scale", 1.0)), 0.1, 3.0), "rotation": float(descriptor.get("rotation", 0.0)), "source": "manual", "locked": false}
			if object_kind == "lamp": item["light"] = descriptor.get("light", {"color":"#ffc978","intensity":1.7,"distance":8.0}).duplicate(true)
			scene_objects.append(item)
			if object_kind == "lamp": _add_lamp_object(item)
			else: _add_decoration_object(item)
			selected_ids.append(object_id)
	_layout["roads"] = roads
	_layout["sceneObjects"] = scene_objects
	if not selected_ids.is_empty():
		_refresh_road_geometry()
	if selected_ids.is_empty():
		editor_drag_finished.emit()
		return
	_editor_selected_ids = selected_ids
	_editor_selected_id = selected_ids.back()
	var primary := _find_editor_object(_editor_selected_id)
	if primary != null: editor_object_selected.emit(_editor_object_data(primary))
	editor_selection_changed.emit(_editor_selected_ids.duplicate())
	editor_layout_changed.emit(_layout.duplicate(true))
	editor_drag_finished.emit()

func set_editor_road_width(value: float) -> void:
	_editor_road_width = clampf(value, 0.35, 3.0)

func set_editor_road_style(kind: String, material: String, width: float) -> void:
	_editor_road_kind = kind if kind in ["main", "secondary", "trail"] else "secondary"
	_editor_road_material = material if material in ["dirt", "stone", "cobble"] else "cobble"
	set_editor_road_width(width)

func set_editor_road_properties(object_id: String, kind: String, material: String, width: float) -> void:
	var roads: Array = _layout.get("roads", []) if _layout.get("roads", []) is Array else []
	for index in range(roads.size()):
		if roads[index] is Dictionary and str(roads[index].get("id", "")) == object_id:
			var road: Dictionary = roads[index].duplicate(true)
			road["kind"] = kind if kind in ["main", "secondary", "trail"] else "secondary"
			road["material"] = material if material in ["dirt", "stone", "cobble"] else "cobble"
			road["width"] = clampf(width, 0.35, 3.0)
			roads[index] = road
			break
	_layout["roads"] = roads
	_refresh_road_geometry()
	editor_layout_changed.emit(_layout.duplicate(true))

func cancel_editor_road() -> void:
	_editor_road_start = Vector3.INF

func set_editor_preview_hour(hour: float) -> void:
	_editor_preview_hour = -1.0 if hour < 0.0 else clampf(hour, 0.0, 23.99)
	if is_instance_valid(_environment_component):
		_environment_component.call("set_preview_hour", _editor_preview_hour)

func set_editor_lighting(lighting: Dictionary) -> void:
	_layout["lighting"] = lighting.duplicate(true)
	if is_instance_valid(_environment_component):
		_environment_component.call("set_lighting", lighting)

func set_editor_layer_visible(layer: String, visible: bool) -> void:
	var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
	var layers: Dictionary = editor.get("layers", {}) if editor.get("layers", {}) is Dictionary else {}
	layers[layer] = visible
	editor["layers"] = layers
	_layout["editor"] = editor
	match layer:
		"buildings": _scene_root("BuildingsRoot").visible = visible
		"decorations": _scene_root("DecorationsRoot").visible = visible
		"lighting": _scene_root("LampsRoot").visible = visible
		"roads": _scene_root("RoadsRoot").visible = visible
		"npcSpawns":
			_scene_root("NPCSpawnRoot").visible = visible
			_scene_root("NPCRoot").visible = visible
		"effects": _scene_root("AmbientEffectsRoot").visible = visible
		"terrain":
			_scene_root("TerrainRoot").visible = visible
			_scene_root("BackgroundRoot").visible = visible
	editor_layout_changed.emit(_layout.duplicate(true))

func editor_set_building_model(object_id: String, selection_value: Variant) -> bool:
	var node := _find_editor_object(object_id)
	if node == null:
		return false
	var data := _editor_object_data(node)
	if str(data.get("kind", "")) not in ["building", "virtual_building"]:
		return false
	var selection: Dictionary = selection_value.duplicate(true) if selection_value is Dictionary else VOXEL_ASSETS.selection_for_path(str(selection_value))
	var model_path := VOXEL_ASSETS.resolve_selection(selection)
	if model_path.is_empty():
		return false
	var key := str(data.get("key", ""))
	var tier := str(data.get("tier", 1))
	if str(data.get("kind", "")) == "virtual_building":
		var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
		var virtual_buildings: Array = editor.get("virtualBuildings", []) if editor.get("virtualBuildings", []) is Array else []
		for index in range(virtual_buildings.size()):
			if virtual_buildings[index] is Dictionary and str(virtual_buildings[index].get("id", "")) == object_id:
				var item: Dictionary = virtual_buildings[index].duplicate(true)
				item["modelSelection"] = selection.duplicate(true)
				virtual_buildings[index] = item
				break
		editor["virtualBuildings"] = virtual_buildings
		_layout["editor"] = editor
		return true
	var selections: Dictionary = _layout.get("modelSelectionsByRaceAndLevel", {}) if _layout.get("modelSelectionsByRaceAndLevel", {}) is Dictionary else {}
	var race := str(data.get("race", _city.get("race", "HUMAN"))).to_upper()
	var race_selections: Dictionary = selections.get(race, {}) if selections.get(race, {}) is Dictionary else {}
	var building_selections: Dictionary = race_selections.get(key, {}) if race_selections.get(key, {}) is Dictionary else {}
	building_selections[tier] = selection
	race_selections[key] = building_selections
	selections[race] = race_selections
	_layout["modelSelectionsByRaceAndLevel"] = selections
	return true

func set_editor_lamp_light(object_id: String, color: String, intensity: float, distance: float) -> void:
	var node := _find_editor_object(object_id)
	if node == null:
		return
	var data := _editor_object_data(node)
	if str(data.get("kind", "")) != "lamp":
		return
	var light_data: Dictionary = data.get("light", {}) if data.get("light", {}) is Dictionary else {}
	light_data["color"] = color if Color.html_is_valid(color) else "#ffc978"
	light_data["intensity"] = clampf(intensity, 0.1, 8.0)
	light_data["distance"] = clampf(distance, 1.0, 40.0)
	data["light"] = light_data
	node.set_meta("editor_object", data)
	for child in node.find_children("*", "OmniLight3D", true, false):
		var lamp := child as OmniLight3D
		lamp.light_color = Color(str(light_data["color"]))
		lamp.omni_range = float(light_data["distance"])
		lamp.set_meta("night_intensity", float(light_data["intensity"]))
	_write_editor_object_light(data)
	editor_object_selected.emit(data)
	editor_layout_changed.emit(_layout.duplicate(true))

func set_editor_object_position(object_id: String, x: float, z: float) -> void:
	var node := _find_editor_object(object_id)
	if node == null:
		return
	var data := _editor_object_data(node)
	if bool(data.get("locked", false)):
		return
	data["x"] = _snap_normalized(x, WORLD_WIDTH)
	data["z"] = _snap_normalized(z, WORLD_DEPTH)
	var ground_y := 0.0 if str(data.get("kind", "")) == "road" else _ground_at(float(data["x"]), float(data["z"]))
	node.global_position = Vector3((float(data["x"]) - 0.5) * WORLD_WIDTH, ground_y, (float(data["z"]) - 0.5) * WORLD_DEPTH)
	node.set_meta("editor_object", data)
	_write_editor_object_transform(data)
	editor_layout_changed.emit(_layout.duplicate(true))

func _apply_terrain_brush(center_x: float, center_z: float) -> bool:
	var now := Time.get_ticks_msec()
	if now - _editor_last_brush_ms < 35:
		return false
	_editor_last_brush_ms = now
	var terrain: Dictionary = _layout.get("terrain", {}) if _layout.get("terrain", {}) is Dictionary else {}
	var resolution := maxi(2, int(terrain.get("resolution", 33)))
	var heights: Array = terrain.get("heights", []) if terrain.get("heights", []) is Array else []
	var materials: Array = terrain.get("materials", []) if terrain.get("materials", []) is Array else []
	var expected_size := resolution * resolution
	if heights.size() < expected_size:
		heights.resize(expected_size)
	if materials.size() < expected_size:
		materials.resize(expected_size)
	var brush_row := clampi(roundi(center_z * float(resolution - 1)), 0, resolution - 1)
	var brush_column := clampi(roundi(center_x * float(resolution - 1)), 0, resolution - 1)
	if _editor_tool == "terrain_flatten" and not _editor_flatten_initialized:
		_editor_flatten_height = float(heights[brush_row * resolution + brush_column])
		_editor_flatten_initialized = true
	var old_heights := heights.duplicate()
	var changed := false
	for row in range(resolution):
		for column in range(resolution):
			var world_x := (float(column) / float(resolution - 1) - center_x) * WORLD_WIDTH
			var world_z := (float(row) / float(resolution - 1) - center_z) * WORLD_DEPTH
			var distance := Vector2(world_x, world_z).length()
			if distance > _editor_terrain_radius: continue
			var influence := pow(1.0 - distance / _editor_terrain_radius, 2.0)
			var index := row * resolution + column
			match _editor_tool:
				"terrain_raise": heights[index] = clampf(float(heights[index]) + _editor_terrain_strength * influence, -1.1, 1.5)
				"terrain_lower": heights[index] = clampf(float(heights[index]) - _editor_terrain_strength * influence, -1.1, 1.5)
				"terrain_flatten": heights[index] = lerpf(float(heights[index]), _editor_flatten_height, clampf(_editor_terrain_strength * influence, 0.0, 1.0))
				"terrain_smooth":
					var total := 0.0
					var count := 0
					for neighbor_z in range(maxi(0, row - 1), mini(resolution, row + 2)):
						for neighbor_x in range(maxi(0, column - 1), mini(resolution, column + 2)):
							total += float(old_heights[neighbor_z * resolution + neighbor_x])
							count += 1
					heights[index] = lerpf(float(old_heights[index]), total / maxf(1.0, float(count)), clampf(_editor_terrain_strength * influence, 0.0, 1.0))
				"terrain_paint": materials[index] = _editor_terrain_material
			changed = true
	if not changed: return false
	terrain["heights"] = heights
	terrain["materials"] = materials
	_layout["terrain"] = terrain
	_refresh_terrain()
	_refresh_object_ground_heights()
	return true

func _refresh_terrain() -> void:
	var terrain_root := _scene_root("TerrainRoot")
	var existing := terrain_root.get_node_or_null("TerrainComponent")
	if existing != null:
		terrain_root.remove_child(existing)
		existing.queue_free()
	_add_terrain()
	_refresh_road_geometry()

func _refresh_object_ground_heights() -> void:
	for candidate in find_children("*", "Node3D", true, false):
		var node := candidate as Node3D
		if not node.has_meta("editor_object"): continue
		var data := _editor_object_data(node)
		if str(data.get("kind", "")) == "road": continue
		var x := float(data.get("x", 0.5))
		var z := float(data.get("z", 0.5))
		node.position.y = _ground_at(x, z)

func _refresh_road_geometry() -> void:
	var roads_root := _scene_root("RoadsRoot")
	for child in roads_root.get_children():
		if child is Node3D and str(child.name) == "RoadsComponent":
			roads_root.remove_child(child)
			child.queue_free()
	_add_roads()

func set_editor_object_locked(object_id: String, locked: bool) -> void:
	var node := _find_editor_object(object_id)
	if node == null:
		return
	var data := _editor_object_data(node)
	data["locked"] = locked
	node.set_meta("editor_object", data)
	_write_editor_object_lock(data)
	editor_object_selected.emit(data)
	editor_layout_changed.emit(_layout.duplicate(true))

func set_editor_object_hidden(object_id: String, hidden: bool) -> void:
	var node := _find_editor_object(object_id)
	if node == null:
		return
	var data := _editor_object_data(node)
	if str(data.get("kind", "")) != "building":
		return
	var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
	var buildings: Dictionary = editor.get("buildings", {}) if editor.get("buildings", {}) is Dictionary else {}
	var key := str(data.get("key", ""))
	var building_data: Dictionary = buildings.get(key, {}).duplicate(true)
	building_data["hidden"] = hidden
	buildings[key] = building_data
	editor["buildings"] = buildings
	_layout["editor"] = editor
	node.visible = not hidden
	editor_layout_changed.emit(_layout.duplicate(true))

func editor_duplicate_object(object_id: String) -> String:
	var source := _find_editor_object(object_id)
	if source == null:
		return ""
	var data := _editor_object_data(source)
	if str(data.get("kind", "")) in ["building", "virtual_building"]:
		var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
		var virtual_buildings: Array = editor.get("virtualBuildings", []) if editor.get("virtualBuildings", []) is Array else []
		var position_x := -90000 - virtual_buildings.size() * 2 - 1
		var position_y := -90000 - virtual_buildings.size() * 2 - 2
		var source_anchor := {"x": float(data.get("x", 0.5)), "y": float(data.get("z", 0.5)), "scale": float(data.get("scale", 1.0)), "rotation": float(data.get("rotation", 0.0))}
		var source_item: Dictionary = {}
		if str(data.get("kind", "")) == "virtual_building":
			for item in virtual_buildings:
				if item is Dictionary and str(item.get("id", "")) == object_id:
					source_item = item.duplicate(true)
					source_anchor = source_item.get("anchor", source_anchor).duplicate(true)
					break
		else:
			var race := str(data.get("race", "HUMAN"))
			var key := str(data.get("key", ""))
			var tier := str(data.get("tier", 1))
			var race_selections: Dictionary = _layout.get("modelSelectionsByRaceAndLevel", {}).get(race, {}) if _layout.get("modelSelectionsByRaceAndLevel", {}) is Dictionary else {}
			var building_selections: Dictionary = race_selections.get(key, {}) if race_selections.get(key, {}) is Dictionary else {}
			var selection: Dictionary = building_selections.get(tier, {}) if building_selections.get(tier, {}) is Dictionary else {}
			if selection.is_empty():
				var tier_selections: Dictionary = _layout.get("modelSelectionsByLevel", {}).get(key, {}) if _layout.get("modelSelectionsByLevel", {}) is Dictionary else {}
				selection = tier_selections.get(tier, {}) if tier_selections.get(tier, {}) is Dictionary else {}
			if not selection.is_empty(): source_item["modelSelection"] = selection.duplicate(true)
		var anchor := source_anchor.duplicate(true)
		anchor["x"] = clampf(float(anchor.get("x", 0.5)) + 0.025, 0.0, 1.0)
		anchor["y"] = clampf(float(anchor.get("y", 0.5)) + 0.025, 0.0, 1.0)
		var clone := {"id": "planning-%s" % str(Time.get_ticks_usec()), "type": str(data.get("type", "TOWN_HALL")), "level": int(data.get("level", data.get("tier", 1))), "positionX": position_x, "positionY": position_y, "anchor": anchor, "locked": false}
		if source_item.has("modelSelection"): clone["modelSelection"] = source_item["modelSelection"].duplicate(true)
		virtual_buildings.append(clone)
		editor["virtualBuildings"] = virtual_buildings
		_layout["editor"] = editor
		var anchors: Dictionary = _layout.get("anchors", {}) if _layout.get("anchors", {}) is Dictionary else {}
		anchors["%d:%d" % [position_x, position_y]] = anchor.duplicate(true)
		_layout["anchors"] = anchors
		_add_virtual_buildings()
		_editor_selected_id = str(clone["id"])
		_editor_selected_ids = [_editor_selected_id]
		var created := _find_editor_object(_editor_selected_id)
		if created != null: editor_object_selected.emit(_editor_object_data(created))
		editor_selection_changed.emit(_editor_selected_ids.duplicate())
		editor_layout_changed.emit(_layout.duplicate(true))
		return _editor_selected_id
	if str(data.get("kind", "")) == "road":
		var source_road: Dictionary = {}
		for candidate in _layout.get("roads", []):
			if candidate is Dictionary and str(candidate.get("id", "")) == object_id:
				source_road = candidate.duplicate(true)
				break
		if source_road.is_empty(): return ""
		source_road["id"] = "road-copy-%s" % str(Time.get_ticks_usec())
		var copied_points: Array = source_road.get("points", []).duplicate(true)
		for point in copied_points:
			point["x"] = clampf(float(point.get("x", 0.5)) + 0.025, 0.0, 1.0)
			point["z"] = clampf(float(point.get("z", 0.5)) + 0.025, 0.0, 1.0)
		source_road["points"] = copied_points
		source_road["locked"] = false
		var roads: Array = _layout.get("roads", [])
		roads.append(source_road)
		_layout["roads"] = roads
		_refresh_road_geometry()
		editor_layout_changed.emit(_layout.duplicate(true))
		return str(source_road["id"])
	var item := {}
	for scene_item in _layout.get("sceneObjects", []):
		if scene_item is Dictionary and str(scene_item.get("id", "")) == object_id:
			item = scene_item.duplicate(true)
			break
	if item.is_empty() and str(data.get("kind", "")) in ["lamp", "decoration", "npc_spawn", "ambient_effect"]:
		item = data.duplicate(true)
		item["id"] = object_id
		item["x"] = float(data.get("x", 0.5))
		item["z"] = float(data.get("z", 0.5))
		item["scale"] = float(data.get("scale", 1.0))
		item["rotation"] = float(data.get("rotation", 0.0))
		item["source"] = str(data.get("source", "generated"))
		item["locked"] = false
	if item.is_empty():
		return ""
	item["id"] = "scene-copy-%s" % str(Time.get_ticks_usec())
	item["x"] = clampf(float(item.get("x", 0.5)) + 0.025, 0.0, 1.0)
	item["z"] = clampf(float(item.get("z", 0.5)) + 0.025, 0.0, 1.0)
	item["locked"] = false
	var objects: Array = _layout.get("sceneObjects", [])
	objects.append(item)
	_layout["sceneObjects"] = objects
	_add_scene_layout_object(item)
	_editor_selected_id = str(item["id"])
	_editor_selected_ids = [_editor_selected_id]
	var created := _find_editor_object(_editor_selected_id)
	if created != null: editor_object_selected.emit(_editor_object_data(created))
	editor_selection_changed.emit(_editor_selected_ids.duplicate())
	editor_layout_changed.emit(_layout.duplicate(true))
	return str(item["id"])

func editor_delete_object(object_id: String) -> bool:
	var node := _find_editor_object(object_id)
	if node == null:
		return false
	var data := _editor_object_data(node)
	if bool(data.get("locked", false)):
		return false
	var kind := str(data.get("kind", ""))
	if kind == "lamp" and str(data.get("source", "")) == "generated" and str(data.get("id", "")).begins_with("night-lamp-"):
		return false
	if kind == "building":
		var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
		var building_meta: Dictionary = editor.get("buildings", {}) if editor.get("buildings", {}) is Dictionary else {}
		var key := str(data.get("key", ""))
		var item: Dictionary = building_meta.get(key, {}).duplicate(true)
		item["hidden"] = true
		building_meta[key] = item
		editor["buildings"] = building_meta
		_layout["editor"] = editor
	elif kind == "virtual_building":
		var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
		var virtual_buildings: Array = editor.get("virtualBuildings", []) if editor.get("virtualBuildings", []) is Array else []
		var keep: Array = []
		var position_key := ""
		for item in virtual_buildings:
			if item is Dictionary and str(item.get("id", "")) == str(data.get("id", "")):
				position_key = "%d:%d" % [int(item.get("positionX", -90000)), int(item.get("positionY", -90000))]
			else:
				keep.append(item)
		editor["virtualBuildings"] = keep
		var building_meta: Dictionary = editor.get("buildings", {}) if editor.get("buildings", {}) is Dictionary else {}
		building_meta.erase(position_key)
		editor["buildings"] = building_meta
		_layout["editor"] = editor
		var anchors: Dictionary = _layout.get("anchors", {}) if _layout.get("anchors", {}) is Dictionary else {}
		anchors.erase(position_key)
		_layout["anchors"] = anchors
	elif kind == "road":
		var roads: Array = _layout.get("roads", []) if _layout.get("roads", []) is Array else []
		_layout["roads"] = roads.filter(func(item: Variant) -> bool: return not item is Dictionary or str(item.get("id", "")) != str(data.get("id", "")))
	else:
		_remove_scene_object_from_layout(data)
	var object_parent := node.get_parent()
	if object_parent != null:
		object_parent.remove_child(node)
	node.queue_free()
	if kind == "npc_spawn" and is_instance_valid(_npc_component):
		_npc_component.call("refresh_layout_snapshot", _layout.duplicate(true))
	editor_layout_changed.emit(_layout.duplicate(true))
	return true

func _remove_scene_object_from_layout(data: Dictionary) -> void:
	var object_id := str(data.get("id", ""))
	var scene_objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
	var kept: Array = []
	for item in scene_objects:
		if not item is Dictionary or str(item.get("id", "")) != object_id:
			kept.append(item)
	_layout["sceneObjects"] = kept
	var decorations: Array = _layout.get("decorations", []) if _layout.get("decorations", []) is Array else []
	_layout["decorations"] = decorations.filter(func(item: Variant) -> bool: return not item is Dictionary or str(item.get("id", "")) != object_id)
	var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
	var lamp_positions: Dictionary = editor.get("lampPositions", {}) if editor.get("lampPositions", {}) is Dictionary else {}
	lamp_positions.erase(object_id)
	editor["lampPositions"] = lamp_positions
	var lamp_transforms: Dictionary = editor.get("lampTransforms", {}) if editor.get("lampTransforms", {}) is Dictionary else {}
	lamp_transforms.erase(object_id)
	editor["lampTransforms"] = lamp_transforms
	if object_id.begins_with("generated-"):
		var suppressed: Array = editor.get("suppressedGeneratedObjectIds", []) if editor.get("suppressedGeneratedObjectIds", []) is Array else []
		if not suppressed.has(object_id):
			suppressed.append(object_id)
		editor["suppressedGeneratedObjectIds"] = suppressed
	_layout["editor"] = editor

func _write_editor_object_lock(data: Dictionary) -> void:
	var kind := str(data.get("kind", ""))
	var object_id := str(data.get("id", ""))
	if kind == "building":
		var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
		var buildings: Dictionary = editor.get("buildings", {}) if editor.get("buildings", {}) is Dictionary else {}
		var key := str(data.get("key", ""))
		var meta: Dictionary = buildings.get(key, {}).duplicate(true)
		meta["locked"] = bool(data.get("locked", false))
		buildings[key] = meta
		editor["buildings"] = buildings
		_layout["editor"] = editor
		return
	if kind == "virtual_building":
		var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
		var virtual_buildings: Array = editor.get("virtualBuildings", []) if editor.get("virtualBuildings", []) is Array else []
		var position_key := ""
		for item in virtual_buildings:
			if item is Dictionary and str(item.get("id", "")) == object_id:
				position_key = "%d:%d" % [int(item.get("positionX", -90000)), int(item.get("positionY", -90000))]
				break
		var buildings: Dictionary = editor.get("buildings", {}) if editor.get("buildings", {}) is Dictionary else {}
		var building_meta: Dictionary = buildings.get(position_key, {}).duplicate(true)
		building_meta["locked"] = bool(data.get("locked", false))
		buildings[position_key] = building_meta
		editor["buildings"] = buildings
		_layout["editor"] = editor
		return
	if kind == "road":
		var roads: Array = _layout.get("roads", []) if _layout.get("roads", []) is Array else []
		for index in range(roads.size()):
			if roads[index] is Dictionary and str(roads[index].get("id", "")) == object_id:
				var road: Dictionary = roads[index].duplicate(true)
				road["locked"] = bool(data.get("locked", false))
				roads[index] = road
		_layout["roads"] = roads
		return
	var objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
	var found := false
	for index in range(objects.size()):
		if objects[index] is Dictionary and str(objects[index].get("id", "")) == object_id:
			var item: Dictionary = objects[index].duplicate(true)
			item["locked"] = bool(data.get("locked", false))
			objects[index] = item
			found = true
	if kind == "lamp" and not found:
		var light_data: Dictionary = data.get("light", {}) if data.get("light", {}) is Dictionary else {}
		objects.append({"id": object_id, "kind": "lamp", "x": float(data.get("x", 0.5)), "z": float(data.get("z", 0.5)), "scale": float(data.get("scale", 1.0)), "rotation": float(data.get("rotation", 0.0)), "source": str(data.get("source", "generated")), "locked": bool(data.get("locked", false)), "light": light_data.duplicate(true)})
	_layout["sceneObjects"] = objects
	var decorations: Array = _layout.get("decorations", []) if _layout.get("decorations", []) is Array else []
	for index in range(decorations.size()):
		if decorations[index] is Dictionary and str(decorations[index].get("id", "")) == object_id:
			var item: Dictionary = decorations[index].duplicate(true)
			item["locked"] = bool(data.get("locked", false))
			decorations[index] = item
	_layout["decorations"] = decorations

func _write_editor_object_light(data: Dictionary) -> void:
	var object_id := str(data.get("id", ""))
	var light_data: Dictionary = data.get("light", {}) if data.get("light", {}) is Dictionary else {}
	var objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
	var found := false
	for index in range(objects.size()):
		if objects[index] is Dictionary and str(objects[index].get("id", "")) == object_id:
			var item: Dictionary = objects[index].duplicate(true)
			item["light"] = light_data.duplicate(true)
			objects[index] = item
			found = true
			break
	if found:
		_layout["sceneObjects"] = objects
	else:
		objects.append({"id": object_id, "kind": "lamp", "x": float(data.get("x", 0.5)), "z": float(data.get("z", 0.5)), "scale": float(data.get("scale", 1.0)), "rotation": float(data.get("rotation", 0.0)), "source": str(data.get("source", "generated")), "locked": bool(data.get("locked", false)), "light": light_data.duplicate(true)})
		_layout["sceneObjects"] = objects

func _pick_editor_object(screen_position: Vector2) -> Node3D:
	if _camera == null:
		return null
	var origin := _camera.project_ray_origin(screen_position)
	var direction := _camera.project_ray_normal(screen_position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 180.0)
	query.collision_mask = 3
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var node := hit.get("collider") as Node
	while is_instance_valid(node):
		if node.has_meta("editor_object"):
			return node as Node3D
		node = node.get_parent()
	return null

func _editor_ground_point(screen_position: Vector2) -> Variant:
	if _camera == null:
		return null
	var origin := _camera.project_ray_origin(screen_position)
	var direction := _camera.project_ray_normal(screen_position)
	return Plane(Vector3.UP, 0.0).intersects_ray(origin, direction)

func _editor_object_data(node: Node3D) -> Dictionary:
	var value: Variant = node.get_meta("editor_object", {})
	return value.duplicate(true) if value is Dictionary else {}

func _find_editor_object(object_id: String) -> Node3D:
	for candidate in find_children("*", "Node3D", true, false):
		var node := candidate as Node3D
		if node.has_meta("editor_object") and str(_editor_object_data(node).get("id", "")) == object_id:
			return node
	return null

func _move_editor_object(node: Node3D, point: Vector3) -> void:
	var x := _snap_normalized(point.x / WORLD_WIDTH + 0.5, WORLD_WIDTH)
	var z := _snap_normalized(point.z / WORLD_DEPTH + 0.5, WORLD_DEPTH)
	var data := _editor_object_data(node)
	if data.is_empty() or bool(data.get("locked", false)):
		return
	point.y = 0.0 if str(data.get("kind", "")) == "road" else _ground_at(x, z)
	node.global_position = point
	data["x"] = x
	data["z"] = z
	node.set_meta("editor_object", data)
	_write_editor_object_transform(data)

func _snap_normalized(value: float, dimension: float) -> float:
	var normalized := clampf(value, 0.0, 1.0)
	if not _editor_snap_to_grid: return normalized
	var world_position := (normalized - 0.5) * dimension
	var snapped_world := roundf(world_position / 0.5) * 0.5
	return clampf(snapped_world / dimension + 0.5, 0.0, 1.0)

func _write_editor_object_transform(data: Dictionary) -> void:
	var x := clampf(float(data.get("x", 0.5)), 0.0, 1.0)
	var z := clampf(float(data.get("z", 0.5)), 0.0, 1.0)
	var kind := str(data.get("kind", ""))
	var object_id := str(data.get("id", ""))
	if kind == "building":
		var anchors: Dictionary = _layout.get("anchors", {})
		var key := str(data.get("key", ""))
		var anchor: Dictionary = anchors.get(key, {}).duplicate(true)
		anchor["x"] = x
		anchor["y"] = z
		anchor["scale"] = float(data.get("scale", 1.0))
		anchor["rotation"] = float(data.get("rotation", 0.0))
		anchors[key] = anchor
		_layout["anchors"] = anchors
	elif kind == "virtual_building":
		var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
		var virtual_buildings: Array = editor.get("virtualBuildings", []) if editor.get("virtualBuildings", []) is Array else []
		for index in range(virtual_buildings.size()):
			if virtual_buildings[index] is Dictionary and str(virtual_buildings[index].get("id", "")) == object_id:
				var item: Dictionary = virtual_buildings[index].duplicate(true)
				var anchor: Dictionary = item.get("anchor", {}).duplicate(true) if item.get("anchor", {}) is Dictionary else {}
				anchor["x"] = x
				anchor["y"] = z
				anchor["scale"] = float(data.get("scale", 1.0))
				anchor["rotation"] = float(data.get("rotation", 0.0))
				item["anchor"] = anchor
				virtual_buildings[index] = item
				var anchors: Dictionary = _layout.get("anchors", {}) if _layout.get("anchors", {}) is Dictionary else {}
				anchors["%d:%d" % [int(item.get("positionX", -90000)), int(item.get("positionY", -90000))]] = anchor.duplicate(true)
				_layout["anchors"] = anchors
				break
		editor["virtualBuildings"] = virtual_buildings
		_layout["editor"] = editor
	elif kind == "road":
		var roads: Array = _layout.get("roads", []) if _layout.get("roads", []) is Array else []
		var base_points: Array = data.get("basePoints", []) if data.get("basePoints", []) is Array else []
		if base_points.is_empty():
			for road in roads:
				if road is Dictionary and str(road.get("id", "")) == object_id:
					base_points = road.get("points", []).duplicate(true)
					data["basePoints"] = base_points.duplicate(true)
					break
		var moved_points: Array = []
		var road_scale := float(data.get("scale", 1.0))
		var road_rotation := float(data.get("rotation", 0.0))
		for base_point in base_points:
			if not base_point is Dictionary: continue
			var px := (float(base_point.get("x", 0.5)) - 0.5) * WORLD_WIDTH
			var pz := (float(base_point.get("z", 0.5)) - 0.5) * WORLD_DEPTH
			var transformed_x := (px * cos(road_rotation) - pz * sin(road_rotation)) * road_scale + (x - 0.5) * WORLD_WIDTH
			var transformed_z := (px * sin(road_rotation) + pz * cos(road_rotation)) * road_scale + (z - 0.5) * WORLD_DEPTH
			moved_points.append({"x": clampf(transformed_x / WORLD_WIDTH + 0.5, 0.0, 1.0), "z": clampf(transformed_z / WORLD_DEPTH + 0.5, 0.0, 1.0)})
		for index in range(roads.size()):
			if roads[index] is Dictionary and str(roads[index].get("id", "")) == object_id:
				var road: Dictionary = roads[index].duplicate(true)
				road["points"] = moved_points
				roads[index] = road
		_layout["roads"] = roads
		var road_node := _find_editor_object(object_id)
		if road_node != null:
			road_node.set_meta("editor_object", data)
	elif kind in ["lamp", "decoration", "npc_spawn", "ambient_effect"]:
		var scene_objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
		var found := false
		for index in range(scene_objects.size()):
			if scene_objects[index] is Dictionary and str(scene_objects[index].get("id", "")) == object_id:
				var item: Dictionary = scene_objects[index].duplicate(true)
				item["x"] = x
				item["z"] = z
				item["scale"] = float(data.get("scale", 1.0))
				item["rotation"] = float(data.get("rotation", 0.0))
				scene_objects[index] = item
				found = true
				break
		if found:
			_layout["sceneObjects"] = scene_objects
		elif kind == "decoration":
			var decorations: Array = _layout.get("decorations", []) if _layout.get("decorations", []) is Array else []
			for index in range(decorations.size()):
				if decorations[index] is Dictionary and str(decorations[index].get("id", "")) == object_id:
					var item: Dictionary = decorations[index].duplicate(true)
					item["x"] = x
					item["z"] = z
					item["scale"] = float(data.get("scale", 1.0))
					item["rotation"] = float(data.get("rotation", 0.0))
					decorations[index] = item
					break
			_layout["decorations"] = decorations
		elif kind == "lamp":
			var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
			var positions: Dictionary = editor.get("lampPositions", {}) if editor.get("lampPositions", {}) is Dictionary else {}
			positions[object_id] = {"x": x, "z": z}
			editor["lampPositions"] = positions
			var transforms: Dictionary = editor.get("lampTransforms", {}) if editor.get("lampTransforms", {}) is Dictionary else {}
			transforms[object_id] = {"scale": float(data.get("scale", 1.0)), "rotation": float(data.get("rotation", 0.0))}
			editor["lampTransforms"] = transforms
			_layout["editor"] = editor

func _select_building_at(screen_position: Vector2) -> void:
	if _camera == null:
		return
	var screen_candidate := _pick_visible_building_at(screen_position)
	if screen_candidate != null:
		var selected_data: Dictionary = screen_candidate.get_meta("building_data").duplicate(true)
		selected_data["worldPosition"] = screen_candidate.global_position
		set_selected_building(selected_data)
		var viewport_size := get_viewport().get_visible_rect().size
		var screen_y := 0.27 if viewport_size.y > viewport_size.x else 0.5
		_camera.call("focus_on", selected_data["worldPosition"], 0.78, screen_y)
		building_selected.emit(selected_data)
		return
	clear_building_selection()
	selection_cleared.emit()


func _pick_visible_building_at(screen_position: Vector2) -> StaticBody3D:
	if not is_instance_valid(_building_component) or not is_instance_valid(_camera):
		return null
	var ray_origin := _camera.project_ray_origin(screen_position)
	var ray_direction := _camera.project_ray_normal(screen_position)
	var best_surface_body: StaticBody3D
	var best_surface_distance := INF
	var best_surface_score := INF
	var ambiguous_surface_hit := false
	var best_bounds_body: StaticBody3D
	var best_bounds_distance := INF
	var best_bounds_score := INF
	var ambiguous_bounds_hit := false
	for holder_candidate in _building_component.get_children():
		var holder := holder_candidate as Node3D
		if holder == null or not holder.visible:
			continue
		var body := holder.get_node_or_null("SelectionArea") as StaticBody3D
		if body == null or not body.has_meta("building_data"):
			continue
		var visual_root := holder.get_node_or_null("VisualRoot") as Node3D
		if visual_root == null:
			continue
		var bounds := _collect_visual_bounds(visual_root, holder.global_transform)
		if bounds.size == Vector3.ZERO:
			continue
		var projected := _project_world_bounds(bounds)
		if projected.size == Vector2.ZERO or not projected.grow(4.0).has_point(screen_position):
			continue
		var center_screen := _camera.unproject_position(bounds.get_center())
		var half_size := Vector2(maxf(projected.size.x * 0.5, 14.0), maxf(projected.size.y * 0.5, 14.0))
		var normalized_offset := (screen_position - center_screen) / half_size
		var score := normalized_offset.length_squared()
		var surface_query := _ray_hit_visible_meshes(visual_root, ray_origin, ray_direction)
		var surface_hit: Variant = surface_query.get("point")
		if surface_hit is Vector3:
			var surface_distance: float = (surface_hit - ray_origin).dot(ray_direction)
			if surface_distance < best_surface_distance - 0.01:
				best_surface_distance = surface_distance
				best_surface_score = score
				best_surface_body = body
				ambiguous_surface_hit = false
			elif absf(surface_distance - best_surface_distance) <= 0.01:
				if score < best_surface_score - 0.08:
					best_surface_distance = surface_distance
					best_surface_score = score
					best_surface_body = body
					ambiguous_surface_hit = false
				elif absf(score - best_surface_score) < 0.08 and body != best_surface_body:
					ambiguous_surface_hit = true
			continue
		if bool(surface_query.get("hasTriangles", false)):
			# The click landed in a real gap in this model. A projected box must not
			# turn that gap into a hit on this or a neighboring building.
			continue
		# Imported meshes with no readable triangle arrays use a conservative
		# bounds fallback. It is considered only when the ray did not hit the
		# building's visible geometry.
		var bounds_hit: Variant = bounds.intersects_ray(ray_origin, ray_direction)
		if not bounds_hit is Vector3:
			continue
		var bounds_distance: float = (bounds_hit - ray_origin).dot(ray_direction)
		if bounds_distance < best_bounds_distance - 0.01:
			best_bounds_distance = bounds_distance
			best_bounds_score = score
			best_bounds_body = body
			ambiguous_bounds_hit = false
		elif absf(bounds_distance - best_bounds_distance) <= 0.01:
			if score < best_bounds_score - 0.08:
				best_bounds_distance = bounds_distance
				best_bounds_score = score
				best_bounds_body = body
				ambiguous_bounds_hit = false
			elif absf(score - best_bounds_score) < 0.08 and body != best_bounds_body:
				ambiguous_bounds_hit = true
	# Triangle hits represent actual rendered surfaces, so a nearer neighbor's
	# empty AABB cannot steal a click on the mine/quarry silhouette.
	if best_surface_body != null:
		return null if ambiguous_surface_hit else best_surface_body
	return null if ambiguous_bounds_hit else best_bounds_body


func _ray_hit_visible_meshes(root: Node3D, ray_origin: Vector3, ray_direction: Vector3) -> Dictionary:
	var nearest_point: Variant = null
	var nearest_distance := INF
	var has_triangles := false
	for candidate in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := candidate as MeshInstance3D
		if mesh_instance == null or not mesh_instance.is_visible_in_tree() or mesh_instance.mesh == null:
			continue
		var mesh := mesh_instance.mesh
		var transform := mesh_instance.global_transform
		var mesh_bounds_hit: Variant = (transform * mesh.get_aabb()).intersects_ray(ray_origin, ray_direction)
		for surface_index in range(mesh.get_surface_count()):
			var arrays := mesh.surface_get_arrays(surface_index)
			if arrays.size() <= Mesh.ARRAY_VERTEX or not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
				continue
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if vertices.size() < 3:
				continue
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array else PackedInt32Array()
			var triangle_count := int(indices.size() / 3) if not indices.is_empty() else int(vertices.size() / 3)
			if triangle_count > 0:
				has_triangles = true
			if triangle_count == 0 or not mesh_bounds_hit is Vector3:
				continue
			for triangle_index in range(triangle_count):
				var offset := triangle_index * 3
				var a_index := int(indices[offset]) if not indices.is_empty() else offset
				var b_index := int(indices[offset + 1]) if not indices.is_empty() else offset + 1
				var c_index := int(indices[offset + 2]) if not indices.is_empty() else offset + 2
				if a_index >= vertices.size() or b_index >= vertices.size() or c_index >= vertices.size():
					continue
				var hit: Variant = Geometry3D.ray_intersects_triangle(ray_origin, ray_direction, transform * vertices[a_index], transform * vertices[b_index], transform * vertices[c_index])
				if not hit is Vector3:
					continue
				var distance: float = (hit - ray_origin).dot(ray_direction)
				if distance >= 0.0 and distance < nearest_distance:
					nearest_distance = distance
					nearest_point = hit
	return {"point": nearest_point, "hasTriangles": has_triangles}


func editor_validate_building_spacing() -> PackedStringArray:
	var issues := PackedStringArray()
	if not is_instance_valid(_building_component):
		return issues
	var buildings: Array[Dictionary] = []
	for candidate in _building_component.get_children():
		var holder := candidate as Node3D
		if holder == null or not holder.visible or not holder.name.begins_with("Edificio ·"):
			continue
		var visual_root := holder.get_node_or_null("VisualRoot") as Node3D
		if visual_root == null:
			continue
		var bounds := _collect_visual_bounds(visual_root, holder.global_transform)
		if bounds.size == Vector3.ZERO:
			continue
		var meta := _editor_object_data(holder)
		buildings.append({
			"type": str(meta.get("type", holder.name.trim_prefix("Edificio ·"))).strip_edges(),
			"bounds": bounds
		})
	for first_index in range(buildings.size()):
		var first: Dictionary = buildings[first_index]
		var first_bounds: AABB = first.bounds
		for second_index in range(first_index + 1, buildings.size()):
			var second: Dictionary = buildings[second_index]
			var second_bounds: AABB = second.bounds
			var overlap_x := minf(first_bounds.end.x, second_bounds.end.x) - maxf(first_bounds.position.x, second_bounds.position.x)
			var overlap_z := minf(first_bounds.end.z, second_bounds.end.z) - maxf(first_bounds.position.z, second_bounds.position.z)
			var overlap_y := minf(first_bounds.end.y, second_bounds.end.y) - maxf(first_bounds.position.y, second_bounds.position.y)
			# The source models contain small decorative protrusions. Require a
			# meaningful intersection on both ground axes and vertically before
			# blocking publication, so touching trim does not count as a collision.
			if overlap_x >= 0.35 and overlap_z >= 0.35 and overlap_y >= 0.5:
				issues.append("%s se solapa con %s (X %.1f, Z %.1f, Y %.1f u; huellas %.1f×%.1f y %.1f×%.1f)." % [str(first.type), str(second.type), overlap_x, overlap_z, overlap_y, first_bounds.size.x, first_bounds.size.z, second_bounds.size.x, second_bounds.size.z])
	return issues


func _project_world_bounds(bounds: AABB) -> Rect2:
	var screen_min := Vector2(INF, INF)
	var screen_max := Vector2(-INF, -INF)
	var any_in_front := false
	for x_side in range(2):
		for y_side in range(2):
			for z_side in range(2):
				var corner := Vector3(
					bounds.position.x if x_side == 0 else bounds.end.x,
					bounds.position.y if y_side == 0 else bounds.end.y,
					bounds.position.z if z_side == 0 else bounds.end.z
				)
				if _camera.is_position_behind(corner):
					continue
				var point := _camera.unproject_position(corner)
				screen_min.x = minf(screen_min.x, point.x)
				screen_min.y = minf(screen_min.y, point.y)
				screen_max.x = maxf(screen_max.x, point.x)
				screen_max.y = maxf(screen_max.y, point.y)
				any_in_front = true
	if not any_in_front:
		return Rect2()
	return Rect2(screen_min, screen_max - screen_min)

func _set_zoom(value: float) -> void:
	if is_instance_valid(_camera):
		_camera.call("set_zoom_factor", value)

func set_camera_safe_frame(top_inset: float, bottom_inset: float) -> void:
	if is_instance_valid(_camera):
		_camera.call("set_safe_frame", top_inset, bottom_inset)

func recenter_camera() -> void:
	if is_instance_valid(_camera):
		_camera.call("recenter")

func _pan_camera(delta: Vector2) -> void:
	if is_instance_valid(_camera):
		_camera.call("pan_screen_delta", delta)

func _camera_zoom() -> float:
	return float(_camera.call("get_zoom_factor")) if is_instance_valid(_camera) else 1.0

func _build_scene() -> void:
	var started_usec := Time.get_ticks_usec()
	_build_scene_impl()
	var diagnostics := get_node_or_null("/root/EtheriaPerformance")
	if diagnostics == null:
		return
	var buildings: Array = _city.get("buildings", []) if _city.get("buildings", []) is Array else []
	var scene_objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
	var decorations := 0
	for item in scene_objects:
		if item is Dictionary and str(item.get("kind", "")) == "decoration":
			decorations += 1
	var npc_count := _npc_component.get_child_count() if is_instance_valid(_npc_component) else 0
	diagnostics.call("record_timing", "village.scene_build", float(Time.get_ticks_usec() - started_usec) / 1000.0, {"buildings": buildings.size(), "decorations": decorations, "npcs": npc_count})
	diagnostics.call("set_gauge", "village.buildings", float(buildings.size()))
	diagnostics.call("set_gauge", "village.decorations", float(decorations))
	diagnostics.call("set_gauge", "village.npcs", float(npc_count))

func _build_scene_impl() -> void:
	# Project autoloads are placeholders in the Godot editor, not live runtime
	# instances. Keep the authoring preview self-contained while honoring the
	# configured tier when the actual game is running.
	var quality := "medium"
	var graphics_manager := get_node_or_null("/root/EtheriaGraphics")
	if not Engine.is_editor_hint() and graphics_manager != null:
		quality = str(graphics_manager.call("get_quality"))
	var is_web := OS.has_feature("web") or OS.has_feature("web_android")
	var cloud_profile := "low" if is_web or quality == "low" else "medium" if quality == "medium" else "high"
	var environment_root := _scene_root("EnvironmentRoot")
	var lighting: Dictionary = _layout.get("lighting", {}) if _layout.get("lighting", {}) is Dictionary else {}
	_environment_component = VILLAGE_ENVIRONMENT_SCENE.instantiate() as Node3D
	_environment_component.name = "EnvironmentComponent"
	environment_root.add_child(_environment_component)
	_environment_component.call("configure", cloud_profile, lighting)

	_camera = VILLAGE_CAMERA_SCENE.instantiate() as Camera3D
	_camera.call("configure", WORLD_WIDTH, WORLD_DEPTH)
	_scene_root("CameraRoot").add_child(_camera)
	_camera.current = true
	_camera.call("fit_to_village")

	_add_terrain()
	_add_background_landscape()
	_add_plaza()
	_add_roads()
	_add_walls()
	_sync_authored_building_anchors()
	_add_buildings()
	_sync_construction_audio()
	_add_decorations()
	_add_lamps()
	_add_authored_scene_objects()
	_add_walkers()
	_fit_camera()

func _sync_construction_audio() -> void:
	if Engine.is_editor_hint() or not is_instance_valid(EtheriaAudio):
		return
	if not is_instance_valid(_building_component) or not _building_component.has_method("get_active_construction_position"):
		EtheriaAudio.set_construction_ambience(self, false)
		return
	var position: Variant = _building_component.call("get_active_construction_position")
	if position is Vector3:
		EtheriaAudio.set_construction_ambience(self, true, position)
	else:
		EtheriaAudio.set_construction_ambience(self, false)

func _add_terrain() -> void:
	var graphics := get_node_or_null("/root/EtheriaGraphics")
	var quality := str(graphics.call("get_quality")) if graphics != null else "medium"
	_terrain_extent_value = _terrain_extent_multiplier()
	_terrain_component = VILLAGE_TERRAIN_SCENE.instantiate() as Node3D
	_terrain_component.name = "TerrainComponent"
	_scene_root("TerrainRoot").add_child(_terrain_component)
	_terrain_component.call("configure", _layout.duplicate(true), WORLD_WIDTH, WORLD_DEPTH, _terrain_extent_value, quality)
	_terrain_material = _terrain_component.get("terrain_material") as ShaderMaterial
	if is_instance_valid(_environment_component):
		_environment_component.call("set_terrain_material", _terrain_material)

func _scene_root(root_name: String) -> Node3D:
	var root := get_node_or_null(root_name) as Node3D
	if root == null:
		root = Node3D.new()
		root.name = root_name
		add_child(root)
	return root

func _add_roads() -> void:
	var component := VILLAGE_ROADS_SCENE.instantiate() as Node3D
	component.name = "RoadsComponent"
	_scene_root("RoadsRoot").add_child(component)
	var quality := "medium"
	var graphics := get_node_or_null("/root/EtheriaGraphics")
	if graphics != null:
		quality = str(graphics.call("get_quality"))
	component.call("configure", _layout, WORLD_WIDTH, WORLD_DEPTH, Callable(self, "_ground_at"), quality, Engine.is_editor_hint() and authoring_static_preview)
func _add_background_landscape() -> void:
	var component := VILLAGE_LANDSCAPE_SCENE.instantiate() as Node3D
	component.name = "LandscapeComponent"
	_scene_root("BackgroundRoot").add_child(component)
	component.call("configure", _layout.duplicate(true), WORLD_WIDTH, WORLD_DEPTH, Callable(self, "_ground_at"), Callable(self, "_instantiate_model"))

func _add_walls() -> void:
	var component := VILLAGE_WALLS_SCENE.instantiate() as Node3D
	component.name = "WallsComponent"
	_scene_root("WallsRoot").add_child(component)
	var graphics := get_node_or_null("/root/EtheriaGraphics")
	var quality := str(graphics.call("get_quality")) if graphics != null else "medium"
	var wall_data: Dictionary = _layout.get("wall", {}) if _layout.get("wall", {}) is Dictionary else {}
	component.call("configure", wall_data, WORLD_WIDTH, WORLD_DEPTH, Callable(self, "_instantiate_model"), Callable(self, "_collect_visual_bounds"), quality, Engine.is_editor_hint() and authoring_static_preview)
func _collect_visual_bounds(node: Node, parent_transform: Transform3D) -> AABB:
	var node_transform := parent_transform
	if node is Node3D:
		node_transform = parent_transform * (node as Node3D).transform
	var combined := AABB()
	var has_bounds := false
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		combined = node_transform * (node as MeshInstance3D).get_aabb()
		has_bounds = true
	for child in node.get_children():
		var child_bounds := _collect_visual_bounds(child, node_transform)
		if child_bounds.size == Vector3.ZERO:
			continue
		combined = combined.merge(child_bounds) if has_bounds else child_bounds
		has_bounds = true
	return combined

func _instantiate_model(path: String) -> Node3D:
	var runtime_path := VOXEL_ASSETS.optimized_runtime_model(path)
	if not ResourceLoader.exists(runtime_path):
		return null
	var packed := load(runtime_path) as PackedScene
	if packed == null:
		return null
	var instance := packed.instantiate()
	if instance is Node3D:
		instance.set_meta("etheria_asset_instance", true)
		return instance as Node3D
	return null

func _box_instance(node_name: String, position: Vector3, box_size: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	var box := BoxMesh.new()
	box.size = box_size
	instance.mesh = box
	instance.position = position
	instance.material_override = material
	return instance

func _add_plaza() -> void:
	var data: Dictionary = _layout.get("plaza", {}) if _layout.get("plaza", {}) is Dictionary else {}
	if not bool(data.get("enabled", false)):
		return
	var width := clampf(float(data.get("width", 10.0 * float(data.get("size", 1.0)))), 2.0, WORLD_WIDTH * 0.8)
	var depth := clampf(float(data.get("depth", 7.0 * float(data.get("size", 1.0)))), 2.0, WORLD_DEPTH * 0.8)
	var x := clampf(float(data.get("x", 0.5)), 0.0, 1.0)
	var z := clampf(float(data.get("z", 0.5)), 0.0, 1.0)
	var plaza := Node3D.new()
	plaza.name = "Plaza"
	plaza.position = VillageCoordinates.normalized_to_world(Vector2(x, z), _ground_at(x, z) + 0.08)
	plaza.rotation.y = float(data.get("rotation", 0.0))
	plaza.set_meta("editor_object", {"id": "plaza-main", "kind": "plaza", "name": "Plaza", "x": x, "z": z, "width": width, "depth": depth, "scale": 1.0, "rotation": plaza.rotation.y})
	_scene_root("PlazaRoot").add_child(plaza)
	if not _add_quaternius_plaza_tiles(plaza, width, depth, str(data.get("material", "stone"))):
		var material := StandardMaterial3D.new()
		match str(data.get("material", "stone")):
			"dirt": material.albedo_color = Color("#8b6a45")
			"brick": material.albedo_color = Color("#9a613d")
			_: material.albedo_color = Color("#888579")
		material.roughness = 0.96
		var surface := _box_instance("Pavimento de respaldo", Vector3(0.0, 0.04, 0.0), Vector3(width, 0.12, depth), material)
		plaza.add_child(surface)
	if Engine.is_editor_hint() and authoring_static_preview:
		_add_editor_pick_shape(plaza, Vector3.UP * 0.2, maxf(width, depth) * 0.5)

func _add_quaternius_plaza_tiles(plaza: Node3D, width: float, depth: float, material_kind: String) -> bool:
	var asset_path := VOXEL_ASSETS.plaza_floor(material_kind)
	var prototype := _instantiate_model(asset_path)
	if prototype == null:
		return false
	var mesh_source := _first_mesh_instance(prototype)
	var bounds := _collect_visual_bounds(prototype, Transform3D.IDENTITY)
	if mesh_source == null or mesh_source.mesh == null or bounds.size.x <= 0.001 or bounds.size.z <= 0.001:
		prototype.queue_free()
		return false
	var columns := maxi(1, ceili(width / bounds.size.x))
	var rows := maxi(1, ceili(depth / bounds.size.z))
	var scale_x := width / (float(columns) * bounds.size.x)
	var scale_z := depth / (float(rows) * bounds.size.z)
	var scale_basis := Basis().scaled(Vector3(scale_x, 1.0, scale_z))
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh_source.mesh
	multimesh.instance_count = columns * rows
	multimesh.visible_instance_count = multimesh.instance_count
	var source_transform := _relative_transform_to_ancestor(prototype, mesh_source)
	var index := 0
	for row in range(rows):
		for column in range(columns):
			var center := Vector3(
				-width * 0.5 + (float(column) + 0.5) * width / float(columns),
				bounds.size.y * 0.5 + 0.015,
				-depth * 0.5 + (float(row) + 0.5) * depth / float(rows)
			)
			var instance_transform := Transform3D(scale_basis, center - scale_basis * bounds.get_center()) * source_transform
			multimesh.set_instance_transform(index, instance_transform)
			index += 1
	var tiled_surface := MultiMeshInstance3D.new()
	tiled_surface.name = "Pavimento modular · Quaternius"
	tiled_surface.multimesh = multimesh
	tiled_surface.custom_aabb = AABB(Vector3(-width * 0.5, 0.0, -depth * 0.5), Vector3(width, bounds.size.y + 0.1, depth))
	plaza.add_child(tiled_surface)
	prototype.queue_free()
	return true

func _first_mesh_instance(root: Node) -> MeshInstance3D:
	if root is MeshInstance3D and (root as MeshInstance3D).mesh != null:
		return root as MeshInstance3D
	for child in root.get_children():
		var found := _first_mesh_instance(child)
		if found != null:
			return found
	return null

func _relative_transform_to_ancestor(ancestor: Node, node: Node) -> Transform3D:
	var result := Transform3D.IDENTITY
	var current := node
	while current != null and current != ancestor:
		if current is Node3D:
			result = (current as Node3D).transform * result
		current = current.get_parent()
	return result

func _add_box(node_name: String, position: Vector3, box_size: Vector3, material: Material) -> void:
	var instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = box_size
	instance.mesh = box
	instance.position = position
	instance.material_override = material
	instance.name = node_name
	_scene_root("PlazaRoot").add_child(instance)

func _add_buildings() -> void:
	_building_component = BUILDING_RENDERER_SCENE.instantiate() as Node3D
	_building_component.name = "BuildingRenderer"
	_scene_root("BuildingsRoot").add_child(_building_component)
	_configure_building_renderer()
	_building_component.call("build_city")

func _configure_building_renderer() -> void:
	if not is_instance_valid(_building_component):
		return
	_sync_authored_building_anchors()
	_building_component.call(
		"configure",
		_city,
		_layout,
		WORLD_WIDTH,
		WORLD_DEPTH,
		Callable(self, "_ground_at"),
		Callable(self, "_instantiate_model"),
		Callable(self, "_collect_visual_bounds"),
		Callable(self, "_add_editor_pick_shape"),
		_environment_component,
		_editor_mode,
		Callable(self, "_authored_building_anchor_position")
	)

func _sync_authored_building_anchors() -> void:
	var anchor_root := get_node_or_null("BuildingAnchors") as Node3D
	if anchor_root == null:
		return
	var anchors: Dictionary = _layout.get("anchors", {}) if _layout.get("anchors", {}) is Dictionary else {}
	for node in anchor_root.get_children():
		var key := str(node.get("slot_key"))
		if key.is_empty():
			continue
		var anchor: Dictionary = anchors.get(key, {}) if anchors.get(key, {}) is Dictionary else {}
		if anchor.is_empty():
			continue
		var x := clampf(float(anchor.get("x", 0.5)), 0.0, 1.0)
		var z := clampf(float(anchor.get("y", 0.5)), 0.0, 1.0)
		node.position = Vector3((x - 0.5) * WORLD_WIDTH, _ground_at(x, z), (z - 0.5) * WORLD_DEPTH)
		node.set_meta("etheria_layout_anchor", anchor.duplicate(true))

func _authored_building_anchor_position(slot_key: String) -> Variant:
	var anchor_root := get_node_or_null("BuildingAnchors") as Node3D
	if anchor_root == null:
		return null
	for node in anchor_root.get_children():
		if str(node.get("slot_key")) == slot_key:
			return node.position
	return null

func _add_virtual_buildings() -> void:
	if not is_instance_valid(_building_component):
		return
	_configure_building_renderer()
	_building_component.call("add_virtual_buildings")

func _resolve_building_path(type: String, race: String, tier: int, key: String) -> String:
	if is_instance_valid(_building_component):
		return str(_building_component.call("resolve_building_path", type, race, tier, key))
	return str(BUILDING_RENDERER_SCRIPT.resolve_for_layout(_layout, type, race, tier, key))

func _effective_building_scale(value: float) -> float:
	if is_instance_valid(_building_component):
		return float(_building_component.call("effective_building_scale", value))
	var safe_scale := clampf(value, 0.1, 3.0)
	return 1.0 + (safe_scale - 1.0) * 0.35 if safe_scale > 1.0 else safe_scale

func _race_color(race: String) -> String:
	return str(BUILDING_RENDERER_SCRIPT.race_color(race))

func _anchor_for(key: String, fallback: Vector2) -> Vector3:
	var anchors: Dictionary = _layout.get("anchors", {}) if _layout.get("anchors", {}) is Dictionary else {}
	var anchor: Dictionary = anchors.get(key, {})
	return Vector3((float(anchor.get("x", fallback.x)) - 0.5) * WORLD_WIDTH, 0.04, (float(anchor.get("y", fallback.y)) - 0.5) * WORLD_DEPTH)

func _ground_at(x: float, z: float) -> float:
	return VillageCoordinates.voxel_height_grid(_layout, x, z, WORLD_WIDTH, WORLD_DEPTH, _terrain_extent_value)

func _town_hall_level(city: Dictionary) -> int:
	var buildings: Array = city.get("buildings", []) if city.get("buildings", []) is Array else []
	for building in buildings:
		if building is Dictionary and str(building.get("type", "")).to_upper() == "TOWN_HALL":
			return maxi(1, int(building.get("level", 1)))
	return 1

func _add_decorations() -> void:
	_decoration_component = VILLAGE_DECORATIONS_SCENE.instantiate() as Node3D
	_decoration_component.name = "DecorationsComponent"
	_scene_root("DecorationsRoot").add_child(_decoration_component)
	_configure_decoration_component()

func _configure_decoration_component() -> void:
	if not is_instance_valid(_decoration_component):
		return
	var graphics := get_node_or_null("/root/EtheriaGraphics")
	var quality := str(graphics.call("get_quality")) if graphics != null else "medium"
	_decoration_component.call("configure", _layout.duplicate(true), str(_city.get("race", "HUMAN")), WORLD_WIDTH, WORLD_DEPTH, quality, Callable(self, "_ground_at"), Callable(self, "_instantiate_model"), Callable(self, "_add_editor_pick_shape"), _town_hall_level(_city), _editor_mode)

func _add_decoration_object(item: Dictionary) -> void:
	if is_instance_valid(_decoration_component):
		_decoration_component.call("add_decoration", item)

func _add_editor_pick_shape(parent: Node3D, local_position: Vector3, radius: float) -> void:
	var body := StaticBody3D.new()
	body.name = "Selector de editor"
	body.collision_layer = 2
	body.collision_mask = 0
	var collision := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = radius
	collision.shape = shape
	collision.position = local_position
	body.add_child(collision)
	parent.add_child(body)

func _add_lamps() -> void:
	_lamp_component = VILLAGE_LAMPS_SCENE.instantiate() as Node3D
	_lamp_component.name = "LampsComponent"
	_scene_root("LampsRoot").add_child(_lamp_component)
	if is_instance_valid(_environment_component):
		_environment_component.call("set_lamp_component", _lamp_component)
	_lamp_component.call("configure", _layout.duplicate(true), WORLD_WIDTH, WORLD_DEPTH, Callable(self, "_ground_at"), Callable(self, "_instantiate_model"), Callable(self, "_collect_visual_bounds"), Callable(self, "_add_editor_pick_shape"))

func _add_lamp_object(item: Dictionary) -> void:
	if is_instance_valid(_lamp_component):
		_lamp_component.call("add_lamp", item)

func _add_authored_scene_objects() -> void:
	var objects: Array = _layout.get("sceneObjects", []) if _layout.get("sceneObjects", []) is Array else []
	for item in objects:
		if item is Dictionary and str(item.get("kind", "")) in ["npc_spawn", "ambient_effect"]:
			_add_scene_layout_object(item)

func _add_scene_layout_object(item: Dictionary) -> void:
	var kind := str(item.get("kind", ""))
	if kind == "decoration":
		_add_decoration_object(item)
		return
	if kind == "lamp":
		_add_lamp_object(item)
		return
	if kind not in ["npc_spawn", "ambient_effect"]:
		return
	var x := clampf(float(item.get("x", 0.5)), 0.0, 1.0)
	var z := clampf(float(item.get("z", 0.5)), 0.0, 1.0)
	var position := VillageCoordinates.normalized_to_world(Vector2(x, z), _ground_at(x, z))
	var root := Node3D.new()
	root.name = ("Punto NPC · " if kind == "npc_spawn" else "Efecto · ") + str(item.get("id", "objeto"))
	root.position = position
	root.scale = Vector3.ONE * clampf(float(item.get("scale", 1.0)), 0.25, 3.0)
	root.rotation.y = float(item.get("rotation", 0.0))
	var metadata := item.duplicate(true)
	metadata["name"] = "Punto de guardia" if kind == "npc_spawn" else "Efecto · " + str(item.get("effectType", "fireflies"))
	metadata["baseScale"] = 1.0
	root.set_meta("editor_object", metadata)
	var root_name := "NPCSpawnRoot" if kind == "npc_spawn" else "AmbientEffectsRoot"
	var objects_root := _scene_root(root_name)
	objects_root.add_child(root)
	if kind == "npc_spawn":
		_add_npc_spawn_marker(root, metadata)
	else:
		_add_ambient_effect(root, metadata)
	if kind == "npc_spawn" and is_instance_valid(_npc_component):
		_npc_component.call("refresh_layout_snapshot", _layout.duplicate(true))
	var editor_settings: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
	var layers: Dictionary = editor_settings.get("layers", {}) if editor_settings.get("layers", {}) is Dictionary else {}
	objects_root.visible = bool(layers.get("npcSpawns" if kind == "npc_spawn" else "effects", true)) if _editor_mode else true

func _add_npc_spawn_marker(root: Node3D, data: Dictionary) -> void:
	var marker := Node3D.new()
	marker.name = "Marcador de autoría"
	marker.visible = _editor_mode
	root.add_child(marker)
	var base := MeshInstance3D.new()
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.48
	base_mesh.bottom_radius = 0.58
	base_mesh.height = 0.12
	base.mesh = base_mesh
	base.position.y = 0.08
	base.material_override = _authoring_marker_material(Color("#39c4b0"))
	marker.add_child(base)
	var beacon := MeshInstance3D.new()
	var beacon_mesh := SphereMesh.new()
	beacon_mesh.radius = 0.2
	beacon_mesh.height = 0.4
	beacon.mesh = beacon_mesh
	beacon.position.y = 0.55
	beacon.material_override = _authoring_marker_material(Color("#b5fff0"))
	marker.add_child(beacon)
	var label := Label3D.new()
	label.name = "Etiqueta"
	label.text = "GUARDIA"
	label.position.y = 1.05
	label.font_size = 32
	label.pixel_size = 0.012
	label.no_depth_test = true
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color("#ecfff9")
	marker.add_child(label)
	_add_editor_pick_shape(root, Vector3.UP * 0.65, 0.78)
	var selector := root.get_node_or_null("Selector de editor") as StaticBody3D
	if selector != null:
		selector.collision_layer = 2 if _editor_mode else 0

func _add_ambient_effect(root: Node3D, data: Dictionary) -> void:
	_configure_ambient_effect_particles(root, data)
	var effect_type := str(data.get("effectType", "fireflies"))
	var marker := Node3D.new()
	marker.name = "Marcador de autoría"
	marker.visible = _editor_mode
	root.add_child(marker)
	var icon := MeshInstance3D.new()
	icon.name = "Icono de efecto"
	var icon_mesh := SphereMesh.new()
	icon_mesh.radius = 0.22
	icon_mesh.height = 0.44
	icon.mesh = icon_mesh
	icon.position.y = 0.45
	icon.material_override = _authoring_marker_material(Color("#ffd37c"))
	marker.add_child(icon)
	var label := Label3D.new()
	label.name = "Etiqueta"
	label.text = effect_type.to_upper()
	label.position.y = 0.9
	label.font_size = 28
	label.pixel_size = 0.012
	label.no_depth_test = true
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color("#fff2d0")
	marker.add_child(label)
	_add_editor_pick_shape(root, Vector3.UP * 0.55, 0.8)
	var selector := root.get_node_or_null("Selector de editor") as StaticBody3D
	if selector != null:
		selector.collision_layer = 2 if _editor_mode else 0

func _configure_ambient_effect_particles(root: Node3D, data: Dictionary) -> void:
	for child in root.get_children():
		if child is CPUParticles3D and str(child.name).begins_with("Partículas ·"):
			root.remove_child(child)
			child.queue_free()
	var effect_type := str(data.get("effectType", "fireflies"))
	var intensity := clampf(float(data.get("intensity", 1.0)), 0.25, 2.0)
	var particle_color := Color("#c3c8cb")
	var particle_material := StandardMaterial3D.new()
	particle_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	particle_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	match effect_type:
		"smoke": particle_color = Color(0.63, 0.68, 0.69, 0.34)
		"fireflies": particle_color = Color("#e9d77e")
		"embers": particle_color = Color("#ef7438")
		"leaves": particle_color = Color("#899a48")
		"mist": particle_color = Color(0.58, 0.77, 0.84, 0.38)
	particle_material.albedo_color = particle_color
	var particle_mesh := SphereMesh.new()
	particle_mesh.radius = 0.095 if effect_type in ["fireflies", "embers"] else 0.17
	particle_mesh.height = particle_mesh.radius * 2.0
	particle_mesh.material = particle_material
	var particles := CPUParticles3D.new()
	particles.name = "Partículas · " + effect_type
	particles.mesh = particle_mesh
	particles.amount = clampi(roundi(12.0 * intensity), 6, 24)
	particles.lifetime = 4.0 if effect_type in ["smoke", "mist"] else 3.0
	particles.preprocess = 1.5
	particles.local_coords = true
	particles.direction = Vector3(0.0, 1.0, 0.0)
	particles.spread = 38.0 if effect_type != "leaves" else 70.0
	particles.gravity = Vector3(0.0, -0.08, 0.0) if effect_type == "leaves" else Vector3(0.0, 0.12, 0.0)
	particles.initial_velocity_min = 0.08
	particles.initial_velocity_max = 0.28 if effect_type in ["smoke", "mist"] else 0.45
	particles.scale_amount_min = 0.65
	particles.scale_amount_max = 1.45
	particles.color = particle_color
	particles.emitting = true
	particles.position.y = 0.35
	root.add_child(particles)

func _authoring_marker_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.45
	return material

func _add_walkers() -> void:
	_npc_component = VILLAGE_NPC_SYSTEM_SCENE.instantiate() as Node3D
	_npc_component.name = "NPCComponent"
	_scene_root("NPCRoot").add_child(_npc_component)
	_npc_component.call("configure", _layout.duplicate(true), WORLD_WIDTH, WORLD_DEPTH, Callable(self, "_ground_at"), _city.duplicate(true))
	var drag_callback := Callable(self, "_refresh_npc_route")
	if not editor_drag_finished.is_connected(drag_callback):
		editor_drag_finished.connect(drag_callback)

func _refresh_npc_route() -> void:
	if is_instance_valid(_npc_component):
		_npc_component.call("refresh_layout_snapshot", _layout.duplicate(true))

func editor_validate_npc_spawn_points() -> PackedStringArray:
	if not is_instance_valid(_npc_component) or not _npc_component.has_method("validate_spawn_points"):
		return PackedStringArray()
	return _npc_component.call("validate_spawn_points")

func _terrain_extent_multiplier() -> int:
	if is_instance_valid(_camera):
		return int(_camera.call("terrain_extent_multiplier"))
	return 4

func _fit_camera() -> void:
	if is_instance_valid(_camera):
		_camera.call("fit_to_village")
