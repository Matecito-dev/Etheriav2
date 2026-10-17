@tool
extends Node3D

const DEFAULT_LAYOUT_PATH := "res://assets/layout/default_layout.json"
const DEFAULT_SAMPLE_PATH := "res://assets/layout/authoring_samples/orc_village.json"
const VISUAL_SCRIPT_PATHS := [
	"res://features/buildings/voxel_asset_registry.gd",
	"res://features/buildings/village_building_renderer.gd",
	"res://features/village/terrain/village_terrain.gd",
	"res://features/village/environment/village_landscape.gd",
	"res://features/village/environment/village_lighting.gd",
	"res://features/village/walls/village_walls.gd",
	"res://features/village/decoration/village_decorations.gd",
	"res://features/village/npcs/village_npc_system.gd",
	"res://features/village/npcs/village_npc_route_planner.gd",
	"res://features/village/camera/village_camera_rig.gd",
	"res://shared/materials/etheria_surface_materials.gd",
	"res://shared/shaders/village_ground.gdshader",
	"res://shared/shaders/village_road.gdshader"
]
const PREVIEW_RENDERER_REVISION := 15
const BUILDING_SPECS := [
	["TOWN_HALL", 10, 10], ["BARRACKS", 2, 10], ["FARM", 10, 2], ["QUARRY", 2, 2],
	["GOLD_MINE", 18, 2], ["STABLE", 16, 10], ["ALLIANCE_CENTER", 2, 18], ["LIBRARY", 10, 18],
	["STORAGE", 18, 18], ["LUMBER_MILL", 2, 6], ["MARKET", 16, 14], ["TOWER", 22, 10]
]

@export_file("*.json") var layout_path := DEFAULT_LAYOUT_PATH
@export_file("*.json") var sample_path := DEFAULT_SAMPLE_PATH
@export var authored_scene_initialized := false

var _layout: Dictionary = {}
var _city: Dictionary = {}
var _view: Node3D
var _baseline_hash := ""
var _layout_modified_time := 0
var _visual_scripts_stamp := ""
var _active_tool := "select"
var _decoration_asset := "tree"
var _building_type := "TOWN_HALL"
var _npc_type := "guard"
var _effect_type := "fireflies"
var _brush_radius := 3.0
var _brush_strength := 0.12
var _terrain_material := 0

func _enter_tree() -> void:
	if Engine.is_editor_hint():
		set_process(true)

func _ready() -> void:
	if not Engine.is_editor_hint():
		return
	_load_initial_layout()
	# A saved authoring scene is the visual source of truth. The JSON is only the
	# initial import/compatibility document; never rebuild a saved scene from it
	# during editor startup because that erases hand-edited Godot transforms.
	_view = _find_view()
	if is_instance_valid(_view):
		_view.call("attach_authored_scene_context", _city.duplicate(true), _layout.duplicate(true))
		if not authored_scene_initialized:
			_view.call("initialize_authored_scene_from_layout")
			authored_scene_initialized = true
			_assign_scene_owners(self, get_tree().edited_scene_root)
		_layout = get_layout_data(true)
		_baseline_hash = VillageLayoutCodec.hash(_layout)
		set_meta("etheria_preview_renderer_revision", PREVIEW_RENDERER_REVISION)
	else:
		build_authoring_preview(get_tree().edited_scene_root)

func _notification(what: int) -> void:
	if what != NOTIFICATION_EDITOR_PRE_SAVE or not Engine.is_editor_hint():
		return
	# Ctrl+S / Save Scene also updates the compatibility layout consumed by
	# web, Android and the API. Godot only sends this notification in the editor.
	if not is_instance_valid(_view):
		return
	var result := save_local_layout()
	if result.has("error"):
		push_warning("Etheria Studio: escena guardada, pero el JSON derivado no se actualizó: %s" % str(result.get("error", "error desconocido")))

func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	if _view == null or not is_instance_valid(_view):
		_view = _find_view()

func _load_initial_layout() -> void:
	var result := VillageLayoutCodec.load_file(layout_path)
	if result.has("layout"):
		_layout = result.layout.duplicate(true)
	else:
		var fallback := VillageLayoutCodec.load_file(DEFAULT_LAYOUT_PATH)
		_layout = fallback.get("layout", {}).duplicate(true)
	_baseline_hash = VillageLayoutCodec.hash(_layout)
	_layout_modified_time = FileAccess.get_modified_time(layout_path) if FileAccess.file_exists(layout_path) else 0
	_visual_scripts_stamp = _get_visual_scripts_stamp()
	_load_sample(sample_path)

func _load_sample(path: String) -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var sample: Dictionary = parsed if parsed is Dictionary else {"race": "ORC", "buildingLevel": 1}
	var race := str(sample.get("race", "ORC")).to_upper()
	var level := clampi(int(sample.get("buildingLevel", 1)), 1, 25)
	var buildings: Array = []
	var types: Array = sample.get("buildingTypes", []) if sample.get("buildingTypes", []) is Array else []
	for index in range(BUILDING_SPECS.size()):
		var spec: Array = BUILDING_SPECS[index]
		var type := str(types[index]) if index < types.size() else str(spec[0])
		buildings.append({"id": "preview-%s-%d" % [type.to_lower(), index], "type": type, "positionX": int(spec[1]), "positionY": int(spec[2]), "level": level})
	_city = {"id": "authoring-preview", "name": str(sample.get("name", "Aldea de muestra")), "race": race, "buildings": buildings, "resources": {}, "production": {}}

func _find_view() -> Node3D:
	for child in get_children():
		if child is Node3D and child.has_meta("etheria_authoring_view"):
			return child as Node3D
	return null

func build_authoring_preview(scene_owner: Node) -> void:
	for child in get_children():
		if child.has_meta("etheria_authoring_view"):
			remove_child(child)
			child.queue_free()
	_view = VillageSceneBuilder.instantiate_view(self, _city, _layout)
	_assign_scene_owners(self, scene_owner)
	if _view != null:
		_view.set_meta("etheria_authoring_view", true)
		_view.call("set_editor_mode", true)
		_apply_tool()
		set_meta("etheria_preview_renderer_revision", PREVIEW_RENDERER_REVISION)
	_visual_scripts_stamp = _get_visual_scripts_stamp()
	if scene_owner != null:
		scene_owner.set_meta("etheria_authoring_layout_path", layout_path)

func set_layout_data(layout: Dictionary, source_path: String = "") -> void:
	_layout = layout.duplicate(true)
	if not source_path.is_empty():
		layout_path = source_path
	_baseline_hash = VillageLayoutCodec.hash(_layout)
	_layout_modified_time = FileAccess.get_modified_time(layout_path) if FileAccess.file_exists(layout_path) else 0
	_visual_scripts_stamp = _get_visual_scripts_stamp()
	if Engine.is_editor_hint():
		build_authoring_preview(get_tree().edited_scene_root)


func save_local_layout() -> Dictionary:
	var layout := get_layout_data(true)
	var issues := VillageLayoutCodec.validate(layout)
	if not issues.is_empty():
		return {"error": "El diseño no se guardó porque tiene errores.", "issues": issues}
	var result := VillageLayoutCodec.save_atomic(layout_path, layout)
	if not result.has("error"):
		_layout = layout.duplicate(true)
		_baseline_hash = VillageLayoutCodec.hash(layout)
		_layout_modified_time = FileAccess.get_modified_time(layout_path)
	return result

func get_layout_data(export_scene_transforms: bool = true) -> Dictionary:
	var output := _layout.duplicate(true)
	if export_scene_transforms and is_instance_valid(_view):
		_export_object_transforms(output)
		_export_road_points(output)
	return output

func validate_preview_building_spacing() -> PackedStringArray:
	if not is_instance_valid(_view) or not _view.has_method("editor_validate_building_spacing"):
		return PackedStringArray(["No se pudo comprobar la separación de edificios en la vista previa."])
	return _view.call("editor_validate_building_spacing")

func validate_preview_spawn_points() -> PackedStringArray:
	if not is_instance_valid(_view) or not _view.has_method("editor_validate_npc_spawn_points"):
		return PackedStringArray(["No se pudieron validar los puntos de guardia en la vista previa."])
	return _view.call("editor_validate_npc_spawn_points")

func get_baseline_hash() -> String:
	return _baseline_hash

func set_baseline_hash(value: String) -> void:
	_baseline_hash = value

func get_layout_path() -> String:
	return layout_path

func _get_visual_scripts_stamp() -> String:
	var times := PackedStringArray()
	for path_value in VISUAL_SCRIPT_PATHS:
		var path := str(path_value)
		times.append("%s:%d" % [path, FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0])
	return ";".join(times)

func set_sample(path: String) -> void:
	if is_instance_valid(_view):
		_layout = get_layout_data(true)
	_load_sample(path)
	if Engine.is_editor_hint():
		build_authoring_preview(get_tree().edited_scene_root)

func set_preview_race(race: String) -> void:
	_city["race"] = race.to_upper()
	_refresh_view()

func set_preview_level(level: int) -> void:
	var bounded := clampi(level, 1, 25)
	var buildings: Array = _city.get("buildings", []) if _city.get("buildings", []) is Array else []
	for building in buildings:
		if building is Dictionary:
			building["level"] = bounded
	_city["buildings"] = buildings
	_refresh_view()

func get_preview_race() -> String:
	return str(_city.get("race", "ORC")).to_upper()

func get_preview_level() -> int:
	var buildings: Array = _city.get("buildings", []) if _city.get("buildings", []) is Array else []
	if not buildings.is_empty() and buildings[0] is Dictionary:
		return clampi(int(buildings[0].get("level", 1)), 1, 25)
	return 1

func set_tool(tool: String, asset: String = "tree") -> void:
	_active_tool = tool
	_decoration_asset = asset
	_apply_tool()

func set_scene_object_options(npc_type: String, effect_type: String) -> void:
	_npc_type = npc_type if npc_type == "guard" else "guard"
	_effect_type = effect_type if effect_type in ["smoke", "fireflies", "embers", "leaves", "mist"] else "fireflies"
	if is_instance_valid(_view):
		_view.call("set_editor_scene_object_options", _npc_type, _effect_type)

func set_terrain_brush(radius: float, strength: float, material_index: int) -> void:
	_brush_radius = clampf(radius, 0.5, 12.0)
	_brush_strength = clampf(strength, 0.01, 1.0)
	_terrain_material = clampi(material_index, 0, 4)
	if is_instance_valid(_view):
		_view.call("set_editor_terrain_brush", _active_tool.trim_prefix("terrain_"), _brush_radius, _brush_strength, _terrain_material)

func set_preview_hour(hour: float) -> void:
	var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
	editor["lightingPreviewHour"] = -1.0 if hour < 0.0 else clampf(hour, 0.0, 24.0)
	_layout["editor"] = editor
	if is_instance_valid(_view):
		_view.call("set_editor_preview_hour", hour)
	mark_scene_unsaved()

func set_layer_visible(layer: String, visible: bool) -> void:
	if is_instance_valid(_view):
		_view.call("set_editor_layer_visible", layer, visible)
		_layout = _view.call("editor_get_layout")

func set_wall_options(options: Dictionary) -> void:
	if is_instance_valid(_view):
		_layout = get_layout_data(true)
	var wall: Dictionary = _layout.get("wall", {}) if _layout.get("wall", {}) is Dictionary else {}
	for key in options:
		wall[key] = options[key]
	_layout["wall"] = wall
	if Engine.is_editor_hint():
		build_authoring_preview(get_tree().edited_scene_root)
	mark_scene_unsaved()

func set_plaza_options(options: Dictionary) -> void:
	if is_instance_valid(_view):
		_layout = get_layout_data(true)
	var plaza: Dictionary = _layout.get("plaza", {}) if _layout.get("plaza", {}) is Dictionary else {}
	for key in options:
		plaza[key] = options[key]
	_layout["plaza"] = plaza
	if Engine.is_editor_hint():
		build_authoring_preview(get_tree().edited_scene_root)
	mark_scene_unsaved()

func set_lighting_options(options: Dictionary) -> void:
	var lighting: Dictionary = _layout.get("lighting", {}) if _layout.get("lighting", {}) is Dictionary else {}
	for key in options:
		lighting[key] = options[key]
	_layout["lighting"] = lighting
	if is_instance_valid(_view):
		_view.call("set_editor_lighting", lighting)
	mark_scene_unsaved()

func set_road_options(kind: String, material: String, width: float) -> void:
	if is_instance_valid(_view):
		_view.call("set_editor_road_style", kind, material, width)

func set_snap_to_grid(enabled: bool) -> void:
	if is_instance_valid(_view):
		_view.call("set_editor_snap_to_grid", enabled)
		_layout = _view.call("editor_get_layout")
	mark_scene_unsaved()

func set_building_type(building_type: String) -> void:
	_building_type = building_type
	_apply_tool()

func _refresh_view() -> void:
	if Engine.is_editor_hint():
		if is_instance_valid(_view):
			_layout = get_layout_data(true)
		build_authoring_preview(get_tree().edited_scene_root)

func _apply_tool() -> void:
	if is_instance_valid(_view):
		_view.call("set_editor_tool", _active_tool, _decoration_asset)
		_view.call("set_editor_scene_object_options", _npc_type, _effect_type)
		_view.call("set_editor_virtual_building_type", _building_type)
		_view.call("set_editor_terrain_brush", _active_tool.trim_prefix("terrain_"), _brush_radius, _brush_strength, _terrain_material)

func authoring_world_point(camera: Camera3D, screen_point: Vector2) -> Variant:
	var origin := camera.project_ray_origin(screen_point)
	var direction := camera.project_ray_normal(screen_point)
	if not is_instance_valid(_view):
		return Plane(Vector3.UP, 0.0).intersects_ray(origin, direction)
	return VillageCoordinates.ray_intersect_terrain(
		origin,
		direction,
		Callable(_view, "_ground_at"),
		VillageCoordinates.WORLD_WIDTH,
		VillageCoordinates.WORLD_DEPTH
	)

func authoring_place_at(world_point: Vector3) -> void:
	if not is_instance_valid(_view):
		return
	_apply_tool()
	_view.call("_editor_place_at", world_point)
	_layout = _view.call("editor_get_layout")
	_assign_scene_owners(_view, get_tree().edited_scene_root)
	mark_scene_unsaved()

func get_active_tool() -> String:
	return _active_tool

func set_selected_model(selection: Variant) -> bool:
	if not is_instance_valid(_view):
		return false
	var selected_nodes: Array[Node] = EditorInterface.get_selection().get_selected_nodes()
	for selected in selected_nodes:
		var node: Node = selected
		while node != null and node != _view:
			if node is Node3D and node.has_meta("editor_object"):
				var data: Dictionary = node.get_meta("editor_object")
				if _view.call("editor_set_building_model", str(data.get("id", "")), selection):
					_layout = _view.call("editor_get_layout")
					_refresh_view()
					mark_scene_unsaved()
					return true
			node = node.get_parent()
	return false

func get_selected_object_data() -> Dictionary:
	if not is_instance_valid(_view):
		return {}
	for selected in EditorInterface.get_selection().get_selected_nodes():
		var node: Node = selected
		while node != null and node != _view:
			if node is Node3D and node.has_meta("editor_object"):
				var data: Variant = node.get_meta("editor_object")
				return data.duplicate(true) if data is Dictionary else {}
			node = node.get_parent()
	return {}

func set_selected_transform(scale_value: float, rotation_degrees: float) -> bool:
	var data := get_selected_object_data()
	if data.is_empty() or not is_instance_valid(_view):
		return false
	_view.call("set_editor_transform", str(data.get("id", "")), scale_value, rotation_degrees)
	_layout = _view.call("editor_get_layout")
	mark_scene_unsaved()
	return true

func set_selected_decoration_milestone(level: int) -> bool:
	var data := get_selected_object_data()
	if data.is_empty() or str(data.get("kind", "")) != "decoration" or not is_instance_valid(_view):
		return false
	if not bool(_view.call("editor_set_decoration_required_level", str(data.get("id", "")), level)):
		return false
	_layout = _view.call("editor_get_layout")
	mark_scene_unsaved()
	return true

func set_selected_locked(locked: bool) -> bool:
	var data := get_selected_object_data()
	if data.is_empty() or not is_instance_valid(_view):
		return false
	_view.call("set_editor_object_locked", str(data.get("id", "")), locked)
	_layout = _view.call("editor_get_layout")
	mark_scene_unsaved()
	return true

func duplicate_selected() -> bool:
	if not is_instance_valid(_view):
		return false
	var selected_ids := get_selected_object_ids()
	if selected_ids.is_empty():
		var selected := get_selected_object_data()
		if not selected.is_empty(): selected_ids.append(str(selected.get("id", "")))
	var duplicated := false
	for object_id in selected_ids:
		if str(_view.call("editor_duplicate_object", object_id)).is_empty():
			continue
		duplicated = true
	if not duplicated:
		return false
	_layout = _view.call("editor_get_layout")
	mark_scene_unsaved()
	return true

func delete_selected() -> bool:
	if not is_instance_valid(_view):
		return false
	var selected_ids := get_selected_object_ids()
	if selected_ids.is_empty():
		var selected := get_selected_object_data()
		if not selected.is_empty(): selected_ids.append(str(selected.get("id", "")))
	var deleted := false
	for object_id in selected_ids:
		if bool(_view.call("editor_delete_object", object_id)):
			deleted = true
	if not deleted:
		return false
	_layout = _view.call("editor_get_layout")
	mark_scene_unsaved()
	return true

func set_selected_lamp_light(color: String, intensity: float, distance: float) -> bool:
	var data := get_selected_object_data()
	if data.is_empty() or str(data.get("kind", "")) != "lamp" or not is_instance_valid(_view):
		return false
	_view.call("set_editor_lamp_light", str(data.get("id", "")), color, intensity, distance)
	_layout = _view.call("editor_get_layout")
	mark_scene_unsaved()
	return true

func get_selected_object_ids() -> Array[String]:
	var ids: Array[String] = []
	if not is_instance_valid(_view):
		return ids
	for selected in EditorInterface.get_selection().get_selected_nodes():
		var node: Node = selected
		while node != null and node != _view:
			if node is Node3D and node.has_meta("editor_object"):
				var data: Variant = node.get_meta("editor_object")
				if data is Dictionary:
					var object_id := str(data.get("id", ""))
					if not object_id.is_empty() and not ids.has(object_id):
						ids.append(object_id)
					break
			node = node.get_parent()
	return ids

func create_prefab_from_selection(prefab_name: String) -> Dictionary:
	var selected_ids := get_selected_object_ids()
	if selected_ids.is_empty():
		return {"error": "Seleccioná caminos, decoración o farolas para crear un prefab."}
	var layout := get_layout_data(true)
	var roads: Array = layout.get("roads", []) if layout.get("roads", []) is Array else []
	var objects: Array = layout.get("sceneObjects", []) if layout.get("sceneObjects", []) is Array else []
	var centers: Array[Vector2] = []
	for road in roads:
		if not road is Dictionary or not selected_ids.has(str(road.get("id", ""))):
			continue
		var points: Array = road.get("points", []) if road.get("points", []) is Array else []
		for point in points:
			if point is Dictionary:
				centers.append(Vector2((float(point.get("x", 0.5)) - 0.5) * VillageCoordinates.WORLD_WIDTH, (float(point.get("z", point.get("y", 0.5))) - 0.5) * VillageCoordinates.WORLD_DEPTH))
	for item in objects:
		if item is Dictionary and selected_ids.has(str(item.get("id", ""))):
			centers.append(Vector2((float(item.get("x", 0.5)) - 0.5) * VillageCoordinates.WORLD_WIDTH, (float(item.get("z", 0.5)) - 0.5) * VillageCoordinates.WORLD_DEPTH))
	if centers.is_empty():
		return {"error": "Los prefabs aceptan caminos, decoración y farolas seleccionados."}
	var center := Vector2.ZERO
	for point in centers:
		center += point
	center /= float(centers.size())
	var descriptors: Array[Dictionary] = []
	for road in roads:
		if not road is Dictionary or not selected_ids.has(str(road.get("id", ""))):
			continue
		var local_points: Array[Dictionary] = []
		for point in road.get("points", []):
			if not point is Dictionary: continue
			var world_x := (float(point.get("x", 0.5)) - 0.5) * VillageCoordinates.WORLD_WIDTH
			var world_z := (float(point.get("z", point.get("y", 0.5))) - 0.5) * VillageCoordinates.WORLD_DEPTH
			local_points.append({"dx": world_x - center.x, "dz": world_z - center.y})
		if local_points.size() >= 2:
			descriptors.append({"kind": "road", "roadKind": str(road.get("kind", "secondary")), "material": str(road.get("material", "cobble")), "width": float(road.get("width", 1.1)), "points": local_points})
	for item in objects:
		if not item is Dictionary or not selected_ids.has(str(item.get("id", ""))):
			continue
		var kind := str(item.get("kind", "decoration"))
		if kind not in ["decoration", "lamp"]: continue
		var world_x := (float(item.get("x", 0.5)) - 0.5) * VillageCoordinates.WORLD_WIDTH
		var world_z := (float(item.get("z", 0.5)) - 0.5) * VillageCoordinates.WORLD_DEPTH
		var descriptor := {"kind": kind, "asset": str(item.get("asset", "tree")), "dx": world_x - center.x, "dz": world_z - center.y, "scale": float(item.get("scale", 1.0)), "rotation": float(item.get("rotation", 0.0))}
		if kind == "lamp": descriptor["light"] = item.get("light", {}).duplicate(true)
		descriptors.append(descriptor)
	if descriptors.is_empty():
		return {"error": "No hay objetos de camino o decoración que guardar en el prefab."}
	return {"name": prefab_name.strip_edges() if not prefab_name.strip_edges().is_empty() else "Prefab de aldea", "items": descriptors}

func set_active_prefab(prefab: Dictionary) -> void:
	if not is_instance_valid(_view): return
	_view.call("set_editor_prefab", prefab)
	set_tool("prefab")

func move_selected_by(delta: Vector3) -> bool:
	if not is_instance_valid(_view): return false
	var ids := get_selected_object_ids()
	if ids.is_empty(): return false
	for object_id in ids:
		var node: Node3D = _view.call("_find_editor_object", object_id)
		if node == null: continue
		var target := node.global_position + delta
		_view.call("set_editor_object_position", object_id, target.x / VillageCoordinates.WORLD_WIDTH + 0.5, target.z / VillageCoordinates.WORLD_DEPTH + 0.5)
	_layout = _view.call("editor_get_layout")
	mark_scene_unsaved()
	return true

func cancel_road_segment() -> void:
	if is_instance_valid(_view):
		_view.set("_editor_road_start", Vector3.INF)

func authoring_erase_at(world_point: Vector3) -> bool:
	if not is_instance_valid(_view):
		return false
	var nearest: Node3D
	var nearest_distance := INF
	for candidate in _view.find_children("*", "Node3D", true, false):
		var node := candidate as Node3D
		if not node.has_meta("editor_object"):
			continue
		var data: Variant = node.get_meta("editor_object")
		if not data is Dictionary:
			continue
		var kind := str(data.get("kind", ""))
		if kind not in ["decoration", "lamp", "road", "virtual_building", "building"]:
			continue
		if bool(data.get("locked", false)):
			continue
		var distance := Vector2(node.global_position.x - world_point.x, node.global_position.z - world_point.z).length()
		var threshold := 3.0 if kind in ["building", "virtual_building"] else 1.8
		if distance <= threshold and distance < nearest_distance:
			nearest = node
			nearest_distance = distance
	if nearest == null:
		return false
	var picked: Dictionary = nearest.get_meta("editor_object")
	if not bool(_view.call("editor_delete_object", str(picked.get("id", "")))):
		return false
	_layout = _view.call("editor_get_layout")
	mark_scene_unsaved()
	return true

func authoring_apply_transform_to_layout() -> Dictionary:
	return get_layout_data(true)

func _export_object_transforms(output: Dictionary) -> void:
	var anchors: Dictionary = output.get("anchors", {}) if output.get("anchors", {}) is Dictionary else {}
	var scenes: Array = output.get("sceneObjects", []) if output.get("sceneObjects", []) is Array else []
	var legacy: Array = output.get("decorations", []) if output.get("decorations", []) is Array else []
	var editor: Dictionary = output.get("editor", {}) if output.get("editor", {}) is Dictionary else {}
	var snap := bool(editor.get("snapToGrid", false))
	var lamp_positions: Dictionary = editor.get("lampPositions", {}) if editor.get("lampPositions", {}) is Dictionary else {}
	var lamp_transforms: Dictionary = editor.get("lampTransforms", {}) if editor.get("lampTransforms", {}) is Dictionary else {}
	var present_layout_ids: Dictionary = {}
	for node in _view.find_children("*", "Node3D", true, false):
		if not node.has_meta("editor_object"):
			continue
		var data: Dictionary = node.get_meta("editor_object")
		var kind := str(data.get("kind", ""))
		var id := str(data.get("id", ""))
		if kind in ["decoration", "lamp", "npc_spawn", "ambient_effect"] and not id.is_empty():
			present_layout_ids[id] = true
		if kind == "road_point":
			continue
		var authored_position: Vector3 = node.global_position
		if snap:
			authored_position.x = roundf(authored_position.x / 0.5) * 0.5
			authored_position.z = roundf(authored_position.z / 0.5) * 0.5
			node.global_position = authored_position
		var uv := VillageCoordinates.world_to_normalized(authored_position)
		var base_scale := maxf(0.001, float(data.get("baseScale", 1.0)))
		var scale: float = node.scale.x / base_scale
		var rotation: float = node.rotation.y
		match kind:
			"building":
				var key := str(data.get("key", ""))
				var anchor: Dictionary = anchors.get(key, {}).duplicate(true)
				anchor.merge({"x": uv.x, "y": uv.y, "scale": scale, "rotation": rotation}, true)
				anchors[key] = anchor
			"decoration":
				_update_object_array(scenes, id, uv, scale, rotation)
				_update_object_array(legacy, id, uv, scale, rotation)
			"npc_spawn", "ambient_effect":
				_update_object_array(scenes, id, uv, scale, rotation)
			"lamp":
				if _update_object_array(scenes, id, uv, scale, rotation):
					continue
				lamp_positions[id] = {"x": uv.x, "z": uv.y}
				lamp_transforms[id] = {"scale": scale, "rotation": rotation}
			"wall":
				var wall: Dictionary = output.get("wall", {}) if output.get("wall", {}) is Dictionary else {}
				wall["x"] = uv.x
				wall["z"] = uv.y
				wall["width"] = maxf(1.0, float(data.get("baseWidth", 1.0)) * node.scale.x)
				wall["depth"] = maxf(1.0, float(data.get("baseDepth", 1.0)) * node.scale.z)
				wall["rotation"] = rotation
				output["wall"] = wall
			"plaza":
				var plaza: Dictionary = output.get("plaza", {}) if output.get("plaza", {}) is Dictionary else {}
				plaza["x"] = uv.x
				plaza["z"] = uv.y
				plaza["width"] = maxf(1.0, float(data.get("width", 10.0)) * node.scale.x)
				plaza["depth"] = maxf(1.0, float(data.get("depth", 7.0)) * node.scale.z)
				plaza["rotation"] = rotation
				output["plaza"] = plaza
	output["anchors"] = anchors
	output["sceneObjects"] = scenes
	output["decorations"] = legacy
	editor["lampPositions"] = lamp_positions
	editor["lampTransforms"] = lamp_transforms
	output["editor"] = editor
	var managed_ids: Array = _view.get_meta("etheria_managed_layout_object_ids", []) if _view.has_meta("etheria_managed_layout_object_ids") else []
	var managed_set: Dictionary = {}
	for object_id in managed_ids:
		managed_set[str(object_id)] = true
	for object_id in present_layout_ids:
		managed_set[str(object_id)] = true
	var removed_ids: Dictionary = {}
	for object_id in managed_set:
		if not present_layout_ids.has(object_id):
			removed_ids[object_id] = true
	for index in range(scenes.size() - 1, -1, -1):
		if scenes[index] is Dictionary and removed_ids.has(str(scenes[index].get("id", ""))):
			scenes.remove_at(index)
	for index in range(legacy.size() - 1, -1, -1):
		if legacy[index] is Dictionary and removed_ids.has(str(legacy[index].get("id", ""))):
			legacy.remove_at(index)
	_view.set_meta("etheria_managed_layout_object_ids", managed_set.keys())
	output["sceneObjects"] = scenes
	output["decorations"] = legacy

func _update_object_array(items: Array, object_id: String, uv: Vector2, scale: float, rotation: float) -> bool:
	for index in range(items.size()):
		if not items[index] is Dictionary or str(items[index].get("id", "")) != object_id:
			continue
		var item: Dictionary = items[index].duplicate(true)
		item["x"] = uv.x
		item["z"] = uv.y
		item["scale"] = scale
		item["rotation"] = rotation
		items[index] = item
		return true
	return false

func _export_road_points(output: Dictionary) -> void:
	var roads: Array = output.get("roads", []) if output.get("roads", []) is Array else []
	var editor: Dictionary = output.get("editor", {}) if output.get("editor", {}) is Dictionary else {}
	var snap := bool(editor.get("snapToGrid", false))
	var present_roads: Dictionary = {}
	for road_index in range(roads.size()):
		if not roads[road_index] is Dictionary:
			continue
		var road: Dictionary = roads[road_index].duplicate(true)
		var road_id := str(road.get("id", ""))
		if _has_authored_road_node(road_id):
			present_roads[road_id] = true
		var points: Array = road.get("points", []) if road.get("points", []) is Array else []
		var handles: Array = []
		for node in _view.find_children("*", "Node3D", true, false):
			if node.has_meta("editor_object"):
				var data: Dictionary = node.get_meta("editor_object")
				if str(data.get("kind", "")) == "road_point" and str(data.get("roadId", "")) == road_id:
					var point_position: Vector3 = node.global_position
					if snap:
						point_position.x = roundf(point_position.x / 0.5) * 0.5
						point_position.z = roundf(point_position.z / 0.5) * 0.5
						node.global_position = point_position
					handles.append({"index": int(data.get("pointIndex", 0)), "point": VillageCoordinates.world_to_normalized(point_position)})
		if not handles.is_empty():
			handles.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.index) < int(b.index))
			var exported_points: Array = []
			for handle in handles:
				var point: Vector2 = handle.point
				exported_points.append({"x": point.x, "z": point.y})
			road["points"] = exported_points
		roads[road_index] = road
	var managed_road_ids: Array = _view.get_meta("etheria_managed_road_ids", []) if _view.has_meta("etheria_managed_road_ids") else []
	var managed_roads: Dictionary = {}
	for road_id in managed_road_ids:
		managed_roads[str(road_id)] = true
	for road_id in present_roads:
		managed_roads[str(road_id)] = true
	for index in range(roads.size() - 1, -1, -1):
		if roads[index] is Dictionary and managed_roads.has(str(roads[index].get("id", ""))) and not present_roads.has(str(roads[index].get("id", ""))):
			roads.remove_at(index)
	_view.set_meta("etheria_managed_road_ids", present_roads.keys())
	output["roads"] = roads

func _has_authored_road_node(road_id: String) -> bool:
	if not is_instance_valid(_view):
		return false
	for node in _view.find_children("*", "Node3D", true, false):
		if node.has_meta("editor_object"):
			var data: Dictionary = node.get_meta("editor_object", {})
			if str(data.get("kind", "")) == "road" and str(data.get("id", "")) == road_id:
				return true
	return false

func _assign_scene_owners(node: Node, scene_owner: Node) -> void:
	if node != scene_owner:
		node.owner = scene_owner
	if node.has_meta("etheria_asset_instance"):
		return
	for child in node.get_children():
		_assign_scene_owners(child, scene_owner)

func mark_scene_unsaved() -> void:
	if Engine.is_editor_hint():
		EditorInterface.mark_scene_as_unsaved()
