@tool
extends Node3D

## Builds the real city buildings and editor-only planning buildings from the
## authoritative city snapshot plus the shared village layout.
##
## The renderer owns model selection, race/tier variants, visual scale, labels,
## selection colliders and building-specific presentation details. It receives
## terrain/model helpers from VillageView so it does not depend on the app or
## API layer.

const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")
const SURFACE_MATERIALS := preload("res://shared/materials/etheria_surface_materials.gd")
const TIER_RESOLVER := preload("res://features/buildings/building_tier_resolver.gd")
const BUILDING_VISUAL_SCENE := preload("res://features/buildings/common/building_visual.tscn")
const BUILDING_VISUAL_SCENES := {
	"TOWN_HALL": preload("res://features/buildings/town_hall/town_hall_visual.tscn"),
	"BARRACKS": preload("res://features/buildings/barracks/barracks_visual.tscn"),
	"FARM": preload("res://features/buildings/farm/farm_visual.tscn"),
	"GOLD_MINE": preload("res://features/buildings/gold_mine/gold_mine_visual.tscn"),
	"LUMBER_MILL": preload("res://features/buildings/lumber_mill/lumber_mill_visual.tscn"),
	"QUARRY": preload("res://features/buildings/quarry/quarry_visual.tscn"),
	"STABLE": preload("res://features/buildings/stable/stable_visual.tscn"),
	"ALLIANCE_CENTER": preload("res://features/buildings/alliance_center/alliance_center_visual.tscn"),
	"LIBRARY": preload("res://features/buildings/library/library_visual.tscn"),
	"STORAGE": preload("res://features/buildings/storage/storage_visual.tscn"),
	"TOWER": preload("res://features/buildings/tower/tower_visual.tscn"),
	"MARKET": preload("res://features/buildings/market/market_visual.tscn"),
}
const TYPE_NAMES := {
	"TOWN_HALL": "Ayuntamiento", "GOLD_MINE": "Mina de oro", "LUMBER_MILL": "Aserradero",
	"QUARRY": "Cantera", "FARM": "Granja", "BARRACKS": "Cuartel", "STABLE": "Establo",
	"ALLIANCE_CENTER": "Centro de alianzas", "LIBRARY": "Biblioteca", "STORAGE": "Almacén",
	"TOWER": "Torre", "MARKET": "Mercado"
}
const LEGACY_BUILDING_SLOTS := {
	"TOWN_HALL": "10:10", "BARRACKS": "2:10", "FARM": "10:2", "QUARRY": "2:2",
	"GOLD_MINE": "18:2", "STABLE": "16:10", "ALLIANCE_CENTER": "2:18", "LIBRARY": "10:18",
	"STORAGE": "18:18", "LUMBER_MILL": "2:6", "MARKET": "16:14", "TOWER": "22:10"
}
var _city: Dictionary = {}
var _layout: Dictionary = {}
var _world_width := 42.64
var _world_depth := 26.9
var _ground_at: Callable
var _instantiate_model: Callable
var _collect_bounds: Callable
var _add_editor_pick_shape: Callable
var _authored_anchor_resolver: Callable
var _environment_component: Node3D
var _editor_mode := false
var _server_clock_offset_seconds := 0.0
var _construction_progress: Array[Dictionary] = []


func configure(
	city: Dictionary,
	layout: Dictionary,
	world_width: float,
	world_depth: float,
	ground_at: Callable,
	instantiate_model: Callable,
	collect_bounds: Callable,
	add_editor_pick_shape: Callable,
	environment_component: Node3D,
	editor_mode: bool = false,
	authored_anchor_resolver: Callable = Callable()
) -> void:
	_city = city
	_layout = layout
	_world_width = world_width
	_world_depth = world_depth
	_ground_at = ground_at
	_instantiate_model = instantiate_model
	_collect_bounds = collect_bounds
	_add_editor_pick_shape = add_editor_pick_shape
	_authored_anchor_resolver = authored_anchor_resolver
	_environment_component = environment_component
	_editor_mode = editor_mode
	_construction_progress.clear()
	var server_time := str(city.get("serverTime", ""))
	if not server_time.is_empty():
		var server_unix := float(Time.get_unix_time_from_datetime_string(server_time))
		if server_unix > 0.0:
			_server_clock_offset_seconds = server_unix - float(Time.get_unix_time_from_system())


func set_editor_mode(enabled: bool) -> void:
	_editor_mode = enabled
	for child in get_children():
		if child is Node3D and child.has_meta("visual_building_state"):
			(child as Node3D).visible = not enabled


func _process(_delta: float) -> void:
	if _construction_progress.is_empty():
		return
	var now := float(Time.get_unix_time_from_system()) + _server_clock_offset_seconds
	for state in _construction_progress:
		var fill := state.get("fill") as MeshInstance3D
		var label := state.get("label") as Label3D
		if not is_instance_valid(fill) or not is_instance_valid(label):
			continue
		var started_at := float(state.get("startedAt", 0.0))
		var completes_at := float(state.get("completesAt", 0.0))
		var fraction := clampf((now - started_at) / maxf(completes_at - started_at, 1.0), 0.0, 1.0) if completes_at > started_at else 0.0
		var width := float(state.get("width", 1.0))
		var center_x := float(state.get("centerX", 0.0))
		fill.scale.x = maxf(fraction, 0.005)
		fill.position.x = center_x - width * 0.5 + width * fraction * 0.5
		var progress_verb := "EN CONSTRUCCIÓN" if str(state.get("visualState", "")) == "UNDER_CONSTRUCTION" else "EN MEJORA"
		label.text = "%s · Nv %d · %d%%" % [progress_verb, int(state.get("targetLevel", 1)), roundi(fraction * 100.0)]


func build_city() -> void:
	var buildings: Array = _city.get("buildings", []) if _city.get("buildings", []) is Array else []
	var rendered_types: Dictionary = {}
	for building in buildings:
		if not building is Dictionary:
			continue
		var type := str(building.get("type", "")).to_upper()
		if type.is_empty():
			push_warning("La ciudad contiene un edificio sin tipo; se omitió su modelo.")
			continue
		rendered_types[type] = true
		var position_x := int(building.get("positionX", building.get("x", 0)))
		var position_y := int(building.get("positionY", building.get("y", 0)))
		var key := str(position_x) + ":" + str(position_y)
		# Legacy cities used 0:0 for every building. Resolve those records to the
		# shared type anchors so the models do not stack at one point.
		if key == "0:0" and LEGACY_BUILDING_SLOTS.has(type):
			key = str(LEGACY_BUILDING_SLOTS[type])
		var anchors: Dictionary = _layout.get("anchors", {}) if _layout.get("anchors", {}) is Dictionary else {}
		var anchor: Dictionary = anchors.get(key, {}) if anchors.get(key, {}) is Dictionary else {}
		if anchor.is_empty():
			anchor = _fallback_anchor(type)
		var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
		var editor_buildings: Dictionary = editor.get("buildings", {}) if editor.get("buildings", {}) is Dictionary else {}
		var editor_data: Dictionary = editor_buildings.get(key, {}) if editor_buildings.get(key, {}) is Dictionary else {}
		var race := str(_city.get("race", "HUMAN")).to_upper()
		var level := maxi(1, int(building.get("level", 1)))
		var build_queue := _build_queue_for(building)
		var tier := TIER_RESOLVER.resolve_level(level)
		var building_state := TIER_RESOLVER.resolve_state(level, build_queue)
		var model_path := resolve_building_path(type, race, tier, key)
		var model := _create_model(model_path)
		var x := float(anchor.get("x", 0.5))
		var z := float(anchor.get("y", 0.5))
		var at := Vector3((x - 0.5) * _world_width, _ground_height(x, z), (z - 0.5) * _world_depth)
		# Scene markers are an authoring convenience. In play the published layout
		# is authoritative, so stale marker transforms must never override it.
		if Engine.is_editor_hint() and _authored_anchor_resolver.is_valid():
			var authored_position: Variant = _authored_anchor_resolver.call(key)
			if authored_position is Vector3:
				at = authored_position
		if model == null:
			push_warning("Falta el modelo %s para %s; se usó el edificio de respaldo." % [model_path, type])
			model = _fallback_building(race)
		var model_bounds := _visual_bounds(model)
		var stored_scale := clampf(float(anchor.get("scale", 1.0)), 0.1, 3.0)
		var tier_scale := tier_visual_scale(tier)
		var visual_base_scale := _normalized_building_scale(type, model_bounds, tier_scale)
		var building_scene: PackedScene = BUILDING_VISUAL_SCENES.get(type, BUILDING_VISUAL_SCENE) as PackedScene
		var holder := building_scene.instantiate() as Node3D
		holder.position = at
		holder.scale = Vector3.ONE * visual_base_scale * effective_building_scale(stored_scale)
		holder.rotation.y = float(anchor.get("rotation", 0.0))
		holder.visible = _editor_mode or not bool(editor_data.get("hidden", false))
		holder.name = "Edificio · " + str(TYPE_NAMES.get(type, type.capitalize()))
		var locked := bool(editor_data.get("locked", false))
		holder.set_meta("editor_object", {
			"id": key, "kind": "building", "key": key, "type": type, "race": race,
			"tier": tier, "level": level, "state": building_state, "name": str(TYPE_NAMES.get(type, type.capitalize())),
			"x": x, "z": z, "scale": stored_scale,
			"rotation": float(anchor.get("rotation", 0.0)), "baseScale": visual_base_scale, "tierScale": tier_scale, "locked": locked
		})
		holder.set_meta("building_anchor_id", "city.%s" % type.to_lower().replace("_", "-"))
		add_child(holder)
		if bool(editor_data.get("hidden", false)) and not _editor_mode:
			push_warning("El %s está marcado como 'Ocultar edificio en juego' en el diseño publicado (%s)." % [str(TYPE_NAMES.get(type, type)), key])
			holder.visible = false
		_position_model_at_local_origin(model, model_bounds)
		SURFACE_MATERIALS.apply_building_surface_finish(model, type)
		if race != "ORC" or not VOXEL_ASSETS.is_orc_yellow_model(model_path):
			_apply_race_visual_accent(model, race)
		var visual_root := holder.get_node_or_null("VisualRoot") as Node3D
		if visual_root == null:
			push_error("La escena visual de %s no tiene VisualRoot." % type)
			holder.queue_free()
			continue
		visual_root.add_child(model)
		if type == "TOWN_HALL" and not VOXEL_ASSETS.is_kaykit_building_model(model_path):
			_add_town_hall_castle(visual_root, model_bounds, race, tier)
		if type in ["GOLD_MINE", "QUARRY"]:
			_add_quarry_details(visual_root, type, holder.scale.x)
		if type == "FARM":
			_add_farm_details(visual_root, holder.scale.x)
		if type in ["STORAGE", "LUMBER_MILL", "BARRACKS"]:
			_add_workyard_details(visual_root, type, race, holder.scale.x)
		if type == "STABLE":
			_add_stable_details(visual_root, holder.scale.x)
		_collect_window_materials(visual_root)
		var building_interaction_data: Dictionary = building.duplicate(true)
		building_interaction_data["visualState"] = building_state
		building_interaction_data["visualTier"] = tier
		if not build_queue.is_empty():
			building_interaction_data["buildQueue"] = build_queue.duplicate(true)
		_add_building_collider(holder, building_interaction_data, model)
		_add_building_label(holder, visual_root, str(TYPE_NAMES.get(type, type.replace("_", " ").capitalize())) + " · Nv " + str(level))
		if not build_queue.is_empty():
			_add_construction_state(holder, _visual_bounds(visual_root), build_queue, building_state)
	var availability_types: Dictionary = {}
	var availability: Array = _city.get("buildingAvailability", []) if _city.get("buildingAvailability", []) is Array else []
	for availability_value in availability:
		if not availability_value is Dictionary:
			continue
		var item: Dictionary = availability_value
		var type := str(item.get("type", "")).to_upper()
		if type.is_empty():
			continue
		availability_types[type] = true
		if rendered_types.has(type):
			continue
		var state := TIER_RESOLVER.resolve_state(0, {}, item)
		if state in ["AVAILABLE", "BLOCKED"]:
			_add_unbuilt_state_marker(item, state)
	var missing_types: Array[String] = []
	for expected_type in TYPE_NAMES.keys():
		if not rendered_types.has(str(expected_type)) and not availability_types.has(str(expected_type)):
			missing_types.append(str(TYPE_NAMES[expected_type]))
	if not missing_types.is_empty():
		var received_types := PackedStringArray()
		for received_type in rendered_types.keys():
			received_types.append(str(received_type))
		received_types.sort()
		push_warning("Snapshot de ciudad %s (%s): faltan %s; el servidor envió %s. El editor usa un catálogo de muestra, no agrega edificios a la ciudad." % [str(_city.get("id", "sin-id")), str(_city.get("race", "sin-raza")), ", ".join(missing_types), ", ".join(received_types)])
	add_virtual_buildings()


func get_active_construction_sites() -> Array[Dictionary]:
	var sites: Array[Dictionary] = []
	for child in get_children():
		var holder := child as Node3D
		if holder == null:
			continue
		var selection_area := holder.get_node_or_null("SelectionArea") as StaticBody3D
		if selection_area == null:
			continue
		var building: Dictionary = selection_area.get_meta("building_data", {})
		var queue: Dictionary = building.get("buildQueue", {}) if building.get("buildQueue", {}) is Dictionary else {}
		if not queue.is_empty():
			var site_id := str(queue.get("id", queue.get("queueId", building.get("id", holder.name))))
			sites.append({"id": site_id, "position": holder.global_position, "queue": queue.duplicate(true)})
	return sites


func get_active_construction_position() -> Variant:
	var sites := get_active_construction_sites()
	return sites[0].get("position") if not sites.is_empty() else null


func _add_unbuilt_state_marker(availability: Dictionary, state: String) -> void:
	var type := str(availability.get("type", "")).to_upper()
	if not TYPE_NAMES.has(type):
		return
	var race := str(_city.get("race", "HUMAN")).to_upper()
	var key := str(LEGACY_BUILDING_SLOTS.get(type, ""))
	var anchors: Dictionary = _layout.get("anchors", {}) if _layout.get("anchors", {}) is Dictionary else {}
	var anchor: Dictionary = anchors.get(key, {}) if anchors.get(key, {}) is Dictionary else {}
	if anchor.is_empty():
		anchor = _fallback_anchor(type)
	var x := clampf(float(anchor.get("x", 0.5)), 0.0, 1.0)
	var z := clampf(float(anchor.get("y", 0.5)), 0.0, 1.0)
	var level := 1
	var model_path := resolve_building_path(type, race, 1, key)
	var model := _create_model(model_path)
	if model == null:
		model = _fallback_building(race)
	var model_bounds := _visual_bounds(model)
	var base_scale := _normalized_building_scale(type, model_bounds)
	var stored_scale := clampf(float(anchor.get("scale", 1.0)), 0.1, 3.0)
	var visual_scene: PackedScene = BUILDING_VISUAL_SCENES.get(type, BUILDING_VISUAL_SCENE) as PackedScene
	var holder := visual_scene.instantiate() as Node3D
	holder.name = "Edificio · " + str(TYPE_NAMES[type]) + " · " + state
	holder.visible = not _editor_mode
	holder.position = Vector3((x - 0.5) * _world_width, _ground_height(x, z), (z - 0.5) * _world_depth)
	holder.scale = Vector3.ONE * base_scale * effective_building_scale(stored_scale)
	holder.rotation.y = float(anchor.get("rotation", 0.0))
	holder.set_meta("visual_building_state", state)
	add_child(holder)
	var visual_root := holder.get_node_or_null("VisualRoot") as Node3D
	if visual_root == null:
		push_error("La escena visual de %s no tiene VisualRoot." % type)
		holder.queue_free()
		return
	_position_model_at_local_origin(model, model_bounds)
	if race != "ORC" or not VOXEL_ASSETS.is_orc_yellow_model(model_path):
		_apply_race_visual_accent(model, race)
	_set_ghost_appearance(model, state)
	visual_root.add_child(model)
	_collect_window_materials(model)
	_add_unbuilt_foundation(visual_root, model_bounds, state)
	var suggested: Dictionary = availability.get("suggestedPosition", {}) if availability.get("suggestedPosition", {}) is Dictionary else {}
	var building_data := availability.duplicate(true)
	building_data["id"] = "unbuilt:%s" % type
	building_data["type"] = type
	building_data["level"] = 0
	building_data["positionX"] = int(suggested.get("x", -1))
	building_data["positionY"] = int(suggested.get("y", -1))
	building_data["isUnbuilt"] = true
	building_data["visualState"] = "UNBUILT"
	building_data["availabilityStatus"] = state
	building_data["worldPosition"] = holder.global_position
	_add_building_collider(holder, building_data, model)
	var state_label := "Disponible" if state == "AVAILABLE" else "Bloqueado"
	_add_building_label(holder, model, str(TYPE_NAMES[type]) + " · " + state_label)


func _set_ghost_appearance(model: Node3D, state: String) -> void:
	var tint := Color("#a8d18e") if state == "AVAILABLE" else Color("#b4b0a5")
	for node_value in model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node_value as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for surface_index in range(mesh_instance.mesh.get_surface_count()):
			var source := mesh_instance.get_active_material(surface_index)
			if not source is StandardMaterial3D:
				continue
			var ghost := (source as StandardMaterial3D).duplicate() as StandardMaterial3D
			ghost.resource_local_to_scene = true
			ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ghost.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
			ghost.albedo_color = ghost.albedo_color.lerp(tint, 0.26)
			ghost.albedo_color.a = 0.42
			mesh_instance.set_surface_override_material(surface_index, ghost)


func _add_unbuilt_foundation(visual_root: Node3D, bounds: AABB, state: String) -> void:
	var ring := MeshInstance3D.new()
	ring.name = "Cimiento · estado de construcción"
	var torus := TorusMesh.new()
	var radius := clampf(maxf(bounds.size.x, bounds.size.z) * 0.43, 1.25, 3.4)
	torus.inner_radius = radius * 0.88
	torus.outer_radius = radius
	torus.rings = 4
	torus.ring_segments = 32
	ring.mesh = torus
	ring.rotation.x = PI * 0.5
	ring.position = Vector3(bounds.get_center().x, bounds.position.y + 0.12, bounds.get_center().z)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("#a8d18e") if state == "AVAILABLE" else Color("#99958a")
	material.emission_enabled = true
	material.emission = material.albedo_color
	material.emission_energy_multiplier = 0.32
	ring.material_override = material
	visual_root.add_child(ring)


func _build_queue_for(building: Dictionary) -> Dictionary:
	var queues: Array = _city.get("buildQueues", []) if _city.get("buildQueues", []) is Array else []
	var building_id := str(building.get("id", ""))
	var building_type := str(building.get("type", "")).to_upper()
	for queue_value in queues:
		if not queue_value is Dictionary or bool(queue_value.get("isComplete", false)):
			continue
		var queue: Dictionary = queue_value
		if not building_id.is_empty() and str(queue.get("buildingId", "")) == building_id:
			return queue
	# Old snapshots did not always include buildingId. The game has one actual
	# building of each type, so retain a type-based fallback for those responses.
	if building_id.is_empty():
		for queue_value in queues:
			if queue_value is Dictionary and not bool(queue_value.get("isComplete", false)) and str(queue_value.get("buildingType", "")).to_upper() == building_type:
				return queue_value
	return {}


func _add_construction_state(holder: Node3D, model_bounds: AABB, queue: Dictionary, visual_state: String) -> void:
	var is_construction := visual_state == "UNDER_CONSTRUCTION"
	_add_voxel_scaffolding(holder, model_bounds, "Andamios · construcción en curso" if is_construction else "Andamios · mejora en curso")

	var target_level := maxi(1, int(queue.get("targetLevel", 1)))
	var status := Label3D.new()
	status.name = "Estado de construcción" if is_construction else "Estado de mejora"
	var progress_verb := "EN CONSTRUCCIÓN" if is_construction else "EN MEJORA"
	status.text = progress_verb + " · Nv " + str(target_level) + " · 0%"
	status.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	status.font_size = 27
	status.pixel_size = 0.009
	status.outline_size = 6
	status.modulate = Color("#ffe09a")
	status.outline_modulate = Color("#24170e")
	status.no_depth_test = true
	status.position = Vector3(model_bounds.get_center().x, model_bounds.end.y + 0.95, model_bounds.get_center().z)
	status.scale = Vector3.ONE / maxf(holder.scale.x, 0.001)
	holder.add_child(status)

	var bar_width := clampf(model_bounds.size.x * 0.58, 0.7, 3.2)
	var bar_y := model_bounds.end.y + 0.58
	var bar_center_x := model_bounds.get_center().x
	var background := MeshInstance3D.new()
	background.name = "Fondo de progreso de mejora"
	var background_mesh := BoxMesh.new()
	background_mesh.size = Vector3(bar_width, 0.11, 0.075)
	background.mesh = background_mesh
	background.position = Vector3(bar_center_x, bar_y, model_bounds.get_center().z)
	var background_material := StandardMaterial3D.new()
	background_material.albedo_color = Color("#30271d")
	background_material.roughness = 0.9
	background.material_override = background_material
	holder.add_child(background)

	var fill := MeshInstance3D.new()
	fill.name = "Progreso de mejora"
	var fill_mesh := BoxMesh.new()
	fill_mesh.size = Vector3(bar_width, 0.075, 0.09)
	fill.mesh = fill_mesh
	fill.position = Vector3(bar_center_x - bar_width * 0.5, bar_y, model_bounds.get_center().z)
	fill.scale.x = 0.005
	var fill_material := StandardMaterial3D.new()
	fill_material.albedo_color = Color("#e2b85f")
	fill_material.emission_enabled = true
	fill_material.emission = Color("#9f6e25")
	fill_material.emission_energy_multiplier = 0.25
	fill.material_override = fill_material
	holder.add_child(fill)
	_construction_progress.append({
		"fill": fill,
		"label": status,
		"width": bar_width,
		"centerX": bar_center_x,
		"startedAt": float(Time.get_unix_time_from_datetime_string(str(queue.get("startedAt", "")))),
		"completesAt": float(Time.get_unix_time_from_datetime_string(str(queue.get("completesAt", "")))),
		"targetLevel": target_level,
		"visualState": visual_state
	})


func add_virtual_buildings() -> void:
	if not _editor_mode:
		return
	var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
	var virtual_buildings: Array = editor.get("virtualBuildings", []) if editor.get("virtualBuildings", []) is Array else []
	var race := str(_city.get("race", "HUMAN")).to_upper()
	for item in virtual_buildings:
		if not item is Dictionary:
			continue
		var object_id := str(item.get("id", ""))
		if object_id.is_empty() or _find_object(object_id) != null:
			continue
		var type := str(item.get("type", "TOWN_HALL")).to_upper()
		var level := clampi(int(item.get("level", 1)), 1, 25)
		var tier := TIER_RESOLVER.resolve_level(level)
		var anchor: Dictionary = item.get("anchor", {}) if item.get("anchor", {}) is Dictionary else {}
		var x := clampf(float(anchor.get("x", 0.5)), 0.0, 1.0)
		var z := clampf(float(anchor.get("y", 0.5)), 0.0, 1.0)
		var scale_value := clampf(float(anchor.get("scale", 1.0)), 0.35, 3.0)
		var rotation := float(anchor.get("rotation", 0.0))
		var position_key := "%d:%d" % [int(item.get("positionX", -90000)), int(item.get("positionY", -90000))]
		var editor_buildings: Dictionary = editor.get("buildings", {}) if editor.get("buildings", {}) is Dictionary else {}
		var building_meta: Dictionary = editor_buildings.get(position_key, {}) if editor_buildings.get(position_key, {}) is Dictionary else {}
		var model_path := resolve_building_path(type, race, tier, position_key)
		var model_selection: Dictionary = item.get("modelSelection", {}) if item.get("modelSelection", {}) is Dictionary else {}
		if not model_selection.is_empty():
			var selected_path := VOXEL_ASSETS.resolve_selection(model_selection)
			if not selected_path.is_empty():
				model_path = selected_path
		var model := _create_model(model_path)
		if model == null:
			model = _fallback_building(race)
		var model_bounds := _visual_bounds(model)
		var tier_scale := tier_visual_scale(tier)
		var visual_base_scale := _normalized_building_scale(type, model_bounds, tier_scale)
		var building_scene: PackedScene = BUILDING_VISUAL_SCENES.get(type, BUILDING_VISUAL_SCENE) as PackedScene
		var holder := building_scene.instantiate() as Node3D
		holder.name = "Vista de planificación · " + str(TYPE_NAMES.get(type, type.capitalize()))
		holder.position = Vector3((x - 0.5) * _world_width, _ground_height(x, z), (z - 0.5) * _world_depth)
		holder.scale = Vector3.ONE * visual_base_scale * effective_building_scale(scale_value)
		holder.rotation.y = rotation
		holder.set_meta("editor_object", {
			"id": object_id, "kind": "virtual_building", "key": position_key, "type": type,
			"race": race, "tier": tier, "level": level,
			"name": str(TYPE_NAMES.get(type, type.capitalize())) + " · planificación",
			"x": x, "z": z, "scale": scale_value, "rotation": rotation, "baseScale": visual_base_scale, "tierScale": tier_scale,
			"locked": bool(building_meta.get("locked", false)), "source": "planning"
		})
		add_child(holder)
		_position_model_at_local_origin(model, model_bounds)
		SURFACE_MATERIALS.apply_building_surface_finish(model, type)
		if race != "ORC" or not VOXEL_ASSETS.is_orc_yellow_model(model_path):
			_apply_race_visual_accent(model, race)
		var visual_root := holder.get_node_or_null("VisualRoot") as Node3D
		if visual_root == null:
			push_error("La escena visual de planificación para %s no tiene VisualRoot." % type)
			holder.queue_free()
			continue
		visual_root.add_child(model)
		if type == "TOWN_HALL" and not VOXEL_ASSETS.is_kaykit_building_model(model_path):
			_add_town_hall_castle(visual_root, model_bounds, race, tier)
		_add_building_label(holder, visual_root, str(TYPE_NAMES.get(type, type.replace("_", " ").capitalize())) + " · planificación · Nv " + str(level))
		if _add_editor_pick_shape.is_valid():
			_add_editor_pick_shape.call(holder, Vector3.UP * 1.5, 1.1)


func resolve_building_path(type: String, race: String, tier: int, key: String) -> String:
	return resolve_for_layout(_layout, type, race, tier, key)


static func resolve_for_layout(layout: Dictionary, type: String, race: String, tier: int, key: String) -> String:
	var race_tiers: Dictionary = layout.get("modelSelectionsByRaceAndLevel", {}) if layout.get("modelSelectionsByRaceAndLevel", {}) is Dictionary else {}
	var selected_race_buildings: Dictionary = race_tiers.get(race, {}) if race_tiers.get(race, {}) is Dictionary else {}
	var selected_race_levels: Dictionary = selected_race_buildings.get(key, {}) if selected_race_buildings.get(key, {}) is Dictionary else {}
	var selected_race: Dictionary = selected_race_levels.get(str(tier), {}) if selected_race_levels.get(str(tier), {}) is Dictionary else {}
	if selected_race.is_empty():
		var race_models: Dictionary = layout.get("modelSelectionsByRace", {}) if layout.get("modelSelectionsByRace", {}) is Dictionary else {}
		var race_models_for_city: Dictionary = race_models.get(race, {}) if race_models.get(race, {}) is Dictionary else {}
		selected_race = race_models_for_city.get(key, {}) if race_models_for_city.get(key, {}) is Dictionary else {}
	if not selected_race.is_empty():
		var race_path := VOXEL_ASSETS.resolve_selection(selected_race)
		if not race_path.is_empty() and ResourceLoader.exists(race_path):
			return race_path
	var selections: Dictionary = layout.get("modelSelectionsByLevel", {}) if layout.get("modelSelectionsByLevel", {}) is Dictionary else {}
	var levels: Dictionary = selections.get(key, {}) if selections.get(key, {}) is Dictionary else {}
	var selected: Dictionary = levels.get(str(tier), {}) if levels.get(str(tier), {}) is Dictionary else {}
	if selected.is_empty() and layout.get("modelSelections", {}) is Dictionary:
		selected = layout.get("modelSelections", {}).get(key, {})
	if selected is Dictionary:
		var selected_path := VOXEL_ASSETS.resolve_selection(selected)
		if not selected_path.is_empty():
			return selected_path
	return VOXEL_ASSETS.building_model(type, race, tier)


func effective_building_scale(value: float) -> float:
	var safe_scale := clampf(value, 0.1, 3.0)
	# Compress legacy multipliers above 1x while keeping editor scale control.
	return 1.0 + (safe_scale - 1.0) * 0.35 if safe_scale > 1.0 else safe_scale


func _normalized_building_scale(type: String, model_bounds: AABB, tier_scale: float = 1.0) -> float:
	# Normalize different pack units into one readable village scale. Keep
	# proportions intact and share this calculation with real, planning and
	# not-yet-built buildings so the editor preview matches play.
	var target_height := 8.0 if type == "TOWN_HALL" else 6.9
	var max_footprint := 9.8 if type == "TOWN_HALL" else (8.0 if type in ["GOLD_MINE", "QUARRY"] else 7.8)
	var safe_tier_scale := maxf(tier_scale, 0.001)
	var base_scale := clampf(target_height / maxf(model_bounds.size.y, 0.001), 0.55, 4.0)
	var footprint := maxf(model_bounds.size.x, model_bounds.size.z)
	if footprint > 0.001:
		base_scale = minf(base_scale, max_footprint / (safe_tier_scale * footprint))
	return base_scale * safe_tier_scale


static func tier_visual_scale(tier: int) -> float:
	# The imported packs have distinct silhouettes for only a few building roles.
	# A restrained increase keeps high tiers visibly more developed without
	# changing game coordinates, footprints or construction rules.
	return 1.0 + 0.04 * float(clampi(tier, 1, 5) - 1)


static func race_color(race: String) -> String:
	match race.to_upper():
		"ELF": return "green"
		"ORC": return "yellow"
		"DWARF": return "red"
		_: return "blue"


func _place_fitted_asset(parent: Node3D, path: String, center: Vector3, target_size: Vector3, yaw: float, part_name: String = "") -> int:
	var instance := _create_model(path)
	if instance == null:
		return 0
	var source_bounds := _visual_bounds(instance)
	if source_bounds.size.x <= 0.001 or source_bounds.size.y <= 0.001 or source_bounds.size.z <= 0.001:
		instance.free()
		return 0
	instance.name = part_name if not part_name.is_empty() else path.get_file().get_basename()
	instance.scale = Vector3(target_size.x / source_bounds.size.x, target_size.y / source_bounds.size.y, target_size.z / source_bounds.size.z)
	instance.rotation.y = yaw
	parent.add_child(instance)
	var fitted_bounds := _visual_bounds(instance)
	instance.position += center - fitted_bounds.get_center()
	return 1


func _add_farm_details(parent: Node3D, world_scale: float = 1.0) -> void:
	var path := VOXEL_ASSETS.ROOT + "vox/dhil/Farm/Farm-0.glb"
	var inverse_scale := 1.0 / maxf(world_scale, 0.001)
	# Keep the accessory measured in world units. The imported building's
	# normalization scale must not multiply its footprint a second time.
	_place_fitted_asset(parent, path, Vector3(2.5, 0.10, 0.55) * inverse_scale, Vector3(2.8, 0.45, 1.1) * inverse_scale, 0.0)


func _add_workyard_details(parent: Node3D, type: String, race: String, world_scale: float = 1.0) -> void:
	var inverse_scale := 1.0 / maxf(world_scale, 0.001)
	var path := ""
	var center := Vector3.ZERO
	var size := Vector3.ONE
	match type:
		"STORAGE":
			path = VOXEL_ASSETS.DUNGEON_ROOT + "Barrels And Boxes/Boxes/Box_Big.glb"
			center = Vector3(1.35, 0.55, 1.1)
			size = Vector3(1.1, 1.1, 1.1)
		"LUMBER_MILL":
			path = VOXEL_ASSETS.FELIX_ROOT + "Others/Cart_Straight.glb"
			center = Vector3(-1.15, 0.25, 1.15)
			size = Vector3(1.45, 0.85, 1.1)
		"BARRACKS":
			var banner_color := "Blue"
			match race.to_upper():
				"ELF": banner_color = "Green"
				"ORC": path = VOXEL_ASSETS.KAYKIT_ROOT + "gltf/decoration/props/flag_yellow.gltf"
			if path.is_empty():
				path = VOXEL_ASSETS.FELIX_ROOT + "Flags And Banners/Banners/Simple_Banner_%s.glb" % banner_color
			center = Vector3(2.1, 0.85, 1.55)
			size = Vector3(0.8, 1.6, 0.6)
	if not path.is_empty():
		var added := _place_fitted_asset(parent, path, center * inverse_scale, size * inverse_scale, 0.0)
		if added > 0 and race.to_upper() == "ORC" and not path.ends_with("flag_yellow.gltf"):
			_apply_race_visual_accent(parent.get_child(parent.get_child_count() - 1), race)
		if type == "STORAGE":
			var barrel_added := _place_fitted_asset(parent, VOXEL_ASSETS.DUNGEON_ROOT + "Barrels And Boxes/Barrels/Barrel_Empty.glb", Vector3(-1.25, 0.42, 1.15) * inverse_scale, Vector3(0.8, 0.85, 0.8) * inverse_scale, 0.0)
			if barrel_added > 0 and race.to_upper() == "ORC":
				_apply_race_visual_accent(parent.get_child(parent.get_child_count() - 1), race)


func _add_stable_details(parent: Node3D, world_scale: float = 1.0) -> void:
	# The stable uses a real KayKit house silhouette; a compact imported timber
	# paddock makes its purpose readable without pretending farm tools are a
	# building or extending into the neighboring building footprints.
	var inverse_scale := 1.0 / maxf(world_scale, 0.001)
	var fence_path := VOXEL_ASSETS.KAYKIT_BUILDINGS_ROOT + "neutral/fence_wood_straight.gltf"
	var fence_specs := [
		{"position": Vector3(-2.05, 0.38, 2.05), "size": Vector3(1.85, 0.76, 0.24), "yaw": PI * 0.5},
		{"position": Vector3(2.05, 0.38, 2.05), "size": Vector3(1.85, 0.76, 0.24), "yaw": PI * 0.5},
		{"position": Vector3(0.0, 0.38, 2.95), "size": Vector3(4.34, 0.76, 0.24), "yaw": 0.0},
	]
	for spec in fence_specs:
		_place_fitted_asset(
			parent,
			fence_path,
			spec.position * inverse_scale,
			spec.size * inverse_scale,
			float(spec.yaw),
			"Corral del establo · KayKit"
		)


func _add_quarry_details(holder: Node3D, type: String, world_scale: float = 1.0) -> void:
	# Quaternius' CC0 rocks are a separate, reusable part of the village kit.
	var inverse_scale := 1.0 / maxf(world_scale, 0.001)
	var details := [
		{"position": Vector3(-0.72, 0.0, 0.68), "size": 0.54},
		{"position": Vector3(0.76, 0.0, 0.58), "size": 0.46},
	]
	var placed := 0
	for detail_index in range(details.size()):
		var detail: Dictionary = details[detail_index]
		var path := VOXEL_ASSETS.quarry_rock(detail_index)
		var stone := _create_model(path)
		if stone == null:
			continue
		var bounds := _visual_bounds(stone)
		var max_dimension := maxf(bounds.size.x, bounds.size.z)
		if max_dimension <= 0.001:
			stone.queue_free()
			continue
		var uniform_scale := float(detail.size) / max_dimension
		stone.name = "Piedra de cantera · Quaternius"
		stone.scale = Vector3.ONE * uniform_scale * inverse_scale
		stone.position = detail.position * inverse_scale - Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z) * uniform_scale * inverse_scale
		stone.rotation.y = float(detail_index) * 0.83
		holder.add_child(stone)
		placed += 1
	if placed > 0:
		if type == "GOLD_MINE":
			_place_fitted_asset(holder, VOXEL_ASSETS.FELIX_ROOT + "Others/Cart_Inclined.glb", Vector3(-1.7, 0.35, 1.25) * inverse_scale, Vector3(1.2, 0.75, 1.0) * inverse_scale, 0.0)
			_place_fitted_asset(holder, VOXEL_ASSETS.DUNGEON_ROOT + "Coins/Gold/Coins_1_Gold.glb", Vector3(1.15, 0.08, 1.3) * inverse_scale, Vector3(0.62, 0.38, 0.62) * inverse_scale, 0.2, "Mineral de oro")
		return
	# Keep a tiny built-in fallback for incomplete asset imports.
	var rock_material := StandardMaterial3D.new()
	rock_material.albedo_color = Color("#77776c")
	rock_material.roughness = 1.0
	for detail in [
		{"position": Vector3(-1.05, 0.16, 0.65), "scale": Vector3(0.52, 0.36, 0.46)},
		{"position": Vector3(1.0, 0.13, 0.35), "scale": Vector3(0.43, 0.30, 0.38)},
	]:
		var stone := MeshInstance3D.new()
		stone.name = "Piedra de cantera · voxel"
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE
		stone.mesh = mesh
		stone.position = detail.position * inverse_scale
		stone.scale = detail.scale * inverse_scale
		stone.rotation.y = float(abs(hash(detail.position)) % 100) / 100.0 * TAU
		stone.material_override = rock_material
		holder.add_child(stone)


func _add_town_hall_castle(parent: Node3D, keep_bounds: AABB, race: String, tier: int) -> void:
	# Felix's voxel pack has no assembled castle, but it does include a keep,
	# modular wall segments, a gate, and corner towers. Assemble those licensed
	# pieces around the chosen Town Hall model so the central building reads as
	# the castle requested for the village, without importing the retired set.
	if keep_bounds.size.y <= 0.001:
		return
	var footprint_x := maxf(keep_bounds.size.x, keep_bounds.size.y * 0.82)
	var footprint_z := maxf(keep_bounds.size.z, keep_bounds.size.y * 0.82)
	var offset_x := footprint_x * 0.39
	var offset_z := footprint_z * 0.39
	var tower_height := keep_bounds.size.y * (0.39 + 0.015 * float(clampi(tier, 1, 5)))
	var tower_points := [
		Vector3(-offset_x, 0.0, -offset_z), Vector3(offset_x, 0.0, -offset_z),
		Vector3(-offset_x, 0.0, offset_z), Vector3(offset_x, 0.0, offset_z)
	]
	for index in range(tower_points.size()):
		_add_castle_tower(parent, tower_points[index], tower_height, race, index)

	var wall_height := keep_bounds.size.y * 0.24
	var wall_length_x := footprint_x * 0.60
	var wall_length_z := footprint_z * 0.60
	var thickness := minf(footprint_x, footprint_z) * 0.07
	var wall_y := wall_height * 0.5
	_add_castle_wall(parent, VOXEL_ASSETS.wall_straight(), "Muralla interior norte", Vector3(0.0, wall_y, -offset_z), Vector3(wall_length_x, wall_height, thickness), 0.0, race)
	_add_castle_wall(parent, VOXEL_ASSETS.wall_straight(), "Muralla interior este", Vector3(offset_x, wall_y, 0.0), Vector3(wall_length_z, wall_height, thickness), PI * 0.5, race)
	_add_castle_wall(parent, VOXEL_ASSETS.wall_straight(), "Muralla interior oeste", Vector3(-offset_x, wall_y, 0.0), Vector3(wall_length_z, wall_height, thickness), PI * 0.5, race)
	_add_castle_wall(parent, VOXEL_ASSETS.wall_gate(), "Portón del castillo", Vector3(0.0, wall_y, offset_z), Vector3(wall_length_x, wall_height * 1.2, thickness), 0.0, race)


func _add_castle_tower(parent: Node3D, center: Vector3, height: float, race: String, index: int) -> void:
	var tower := _create_model(VOXEL_ASSETS.castle_tower())
	if tower == null:
		return
	var source_bounds := _visual_bounds(tower)
	if source_bounds.size.y <= 0.001:
		tower.queue_free()
		return
	var uniform_scale := height / source_bounds.size.y
	tower.name = "Torre de castillo %02d" % (index + 1)
	tower.scale = Vector3.ONE * uniform_scale
	tower.rotation.y = float(index % 2) * PI * 0.5
	parent.add_child(tower)
	var bounds := _visual_bounds(tower)
	tower.position += Vector3(center.x, height * 0.5, center.z) - bounds.get_center()
	_apply_race_visual_accent(tower, race)


func _add_castle_wall(parent: Node3D, path: String, part_name: String, center: Vector3, target_size: Vector3, yaw: float, race: String) -> void:
	var part := _create_model(path)
	if part == null:
		return
	var source_bounds := _visual_bounds(part)
	if source_bounds.size.x <= 0.001 or source_bounds.size.y <= 0.001 or source_bounds.size.z <= 0.001:
		part.queue_free()
		return
	part.name = part_name
	part.scale = Vector3(target_size.x / source_bounds.size.x, target_size.y / source_bounds.size.y, target_size.z / source_bounds.size.z)
	part.rotation.y = yaw
	parent.add_child(part)
	var bounds := _visual_bounds(part)
	part.position += center - bounds.get_center()
	_apply_race_visual_accent(part, race)


func _add_voxel_scaffolding(holder: Node3D, model_bounds: AABB, label: String) -> void:
	var frame := Node3D.new()
	frame.name = label
	frame.set_meta("construction_overlay", true)
	holder.add_child(frame)
	var margin := 0.28
	var x0 := model_bounds.position.x - margin
	var x1 := model_bounds.end.x + margin
	var z0 := model_bounds.position.z - margin
	var z1 := model_bounds.end.z + margin
	var y0 := maxf(0.08, model_bounds.position.y)
	var y1 := model_bounds.end.y + 0.28
	var timber := StandardMaterial3D.new()
	timber.albedo_color = Color("#76502f")
	timber.roughness = 0.96
	for x in [x0, x1]:
		for z in [z0, z1]:
			_add_scaffold_beam(frame, Vector3(x, (y0 + y1) * 0.5, z), Vector3(0.18, y1 - y0, 0.18), timber)
	for y in [y0 + (y1 - y0) * 0.38, y0 + (y1 - y0) * 0.76]:
		_add_scaffold_beam(frame, Vector3((x0 + x1) * 0.5, y, z0), Vector3(x1 - x0, 0.16, 0.16), timber)
		_add_scaffold_beam(frame, Vector3((x0 + x1) * 0.5, y, z1), Vector3(x1 - x0, 0.16, 0.16), timber)
		_add_scaffold_beam(frame, Vector3(x0, y, (z0 + z1) * 0.5), Vector3(0.16, 0.16, z1 - z0), timber)
		_add_scaffold_beam(frame, Vector3(x1, y, (z0 + z1) * 0.5), Vector3(0.16, 0.16, z1 - z0), timber)


func _add_scaffold_beam(parent: Node3D, at: Vector3, size: Vector3, material: StandardMaterial3D) -> void:
	var beam := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	beam.mesh = mesh
	beam.position = at
	beam.material_override = material
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(beam)


func _apply_race_visual_accent(model: Node3D, race: String) -> void:
	if race.to_upper() != "ORC":
		return
	for node_value in model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node_value as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var mesh := mesh_instance.mesh.duplicate() as Mesh
		for surface in range(mesh.get_surface_count()):
			var source := mesh.surface_get_material(surface) as StandardMaterial3D
			if source == null:
				continue
			var material := source.duplicate() as StandardMaterial3D
			# The replacement packs do not ship Orc color variants. Keep their
			# textures and shading, but shift the whole facade visibly toward gold.
			material.albedo_color = material.albedo_color.lerp(Color("#f2c33d"), 0.62)
			mesh.surface_set_material(surface, material)
		mesh_instance.mesh = mesh


func _add_building_collider(holder: Node3D, building: Dictionary, model: Node3D) -> void:
	var body := holder.get_node_or_null("SelectionArea") as StaticBody3D
	if body != null:
		body.set_meta("building_data", building)
		# The old sphere/box covered empty space around a building. In a dense
		# village that broad hit target could overlap a neighbor and open its panel.
		# Replace it with static triangle shapes generated from the visible meshes.
		for child in body.get_children():
			if child is CollisionShape3D:
				body.remove_child(child)
				child.free()
		var visual_root := holder.get_node_or_null("VisualRoot") as Node3D
		var shape_count := _add_mesh_selection_shapes(visual_root, Transform3D.IDENTITY, body) if visual_root != null else 0
		if shape_count == 0:
			# Keep a small fallback only for malformed/missing mesh assets.
			var bounds := _visual_bounds(model)
			if bounds.size != Vector3.ZERO:
				var shape := BoxShape3D.new()
				shape.size = Vector3(maxf(bounds.size.x * 0.45, 0.8), maxf(bounds.size.y * 0.75, 1.4), maxf(bounds.size.z * 0.45, 0.8))
				var collider := CollisionShape3D.new()
				collider.name = "FallbackSelectionShape"
				collider.shape = shape
				collider.position = bounds.get_center()
				body.add_child(collider)


func _add_mesh_selection_shapes(node: Node, parent_transform: Transform3D, body: StaticBody3D) -> int:
	var node_transform := parent_transform
	if node is Node3D:
		node_transform = parent_transform * (node as Node3D).transform
	var added := 0
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		var mesh := mesh_instance.mesh
		if mesh != null and mesh_instance.visible and mesh_instance.is_visible_in_tree():
			var shape := mesh.create_trimesh_shape()
			if shape != null and shape.get_faces().size() >= 3:
				var collider := CollisionShape3D.new()
				collider.name = "MeshSelectionShape · " + str(node.name)
				collider.shape = shape
				collider.transform = node_transform
				body.add_child(collider)
				added += 1
	for child in node.get_children():
		added += _add_mesh_selection_shapes(child, node_transform, body)
	return added


func _add_building_label(holder: Node3D, model: Node3D, text_value: String) -> void:
	var label := Label3D.new()
	label.text = text_value
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 34
	label.pixel_size = 0.015
	label.outline_size = 5
	label.modulate = Color("#fff0cf")
	label.outline_modulate = Color("#211a10")
	var model_bounds := _visual_bounds(model)
	label.position = Vector3(model_bounds.get_center().x, model_bounds.end.y + 0.38, model_bounds.get_center().z)
	label.scale = Vector3.ONE / maxf(holder.scale.x, 0.001)
	label.no_depth_test = true
	label.name = "Nombre siempre visible"
	holder.add_child(label)


func _collect_window_materials(root: Node) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		for surface_index in range(mesh_instance.mesh.get_surface_count()):
			var material: Material = mesh_instance.get_active_material(surface_index)
			if material == null:
				continue
			var material_name := str(material.resource_name).to_lower()
			if "window" not in material_name and "glass" not in material_name and "light" not in material_name:
				continue
			if material is StandardMaterial3D:
				var lit_material := (material as StandardMaterial3D).duplicate() as StandardMaterial3D
				lit_material.emission_enabled = true
				lit_material.emission = Color("#ffd985")
				lit_material.emission_energy_multiplier = 0.0
				mesh_instance.set_surface_override_material(surface_index, lit_material)
				if is_instance_valid(_environment_component):
					_environment_component.call("register_window_material", lit_material)


func _fallback_building(race: String) -> Node3D:
	var building := Node3D.new()
	var base := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(2.0, 2.1, 2.0)
	base.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#c5a15d") if race == "ORC" else Color("#8d7654")
	base.material_override = material
	base.position.y = 1.05
	building.add_child(base)
	var roof := MeshInstance3D.new()
	var roof_mesh := PrismMesh.new()
	roof_mesh.size = Vector3(2.4, 1.1, 2.4)
	roof.mesh = roof_mesh
	roof.material_override = material
	roof.position.y = 2.55
	building.add_child(roof)
	return building


func _fallback_anchor(type: String) -> Dictionary:
	var positions := {
		"TOWN_HALL": Vector2(0.50, 0.50), "BARRACKS": Vector2(0.18, 0.50), "FARM": Vector2(0.38, 0.80),
		"QUARRY": Vector2(0.86, 0.20), "GOLD_MINE": Vector2(0.38, 0.20), "STABLE": Vector2(0.86, 0.80),
		"ALLIANCE_CENTER": Vector2(0.86, 0.50), "LIBRARY": Vector2(0.62, 0.20), "STORAGE": Vector2(0.68, 0.50),
		"LUMBER_MILL": Vector2(0.14, 0.80), "MARKET": Vector2(0.62, 0.80), "TOWER": Vector2(0.14, 0.20)
	}
	var point: Vector2 = positions.get(type, Vector2(0.5, 0.5))
	return {"x": point.x, "y": point.y, "scale": 1.0}


func _create_model(path: String) -> Node3D:
	if not _instantiate_model.is_valid():
		return null
	return _instantiate_model.call(path) as Node3D


func _visual_bounds(node: Node) -> AABB:
	if not _collect_bounds.is_valid():
		return AABB()
	var bounds: AABB = _collect_bounds.call(node, Transform3D.IDENTITY)
	return bounds


func _position_model_at_local_origin(model: Node3D, bounds: AABB) -> void:
	# Source GLBs can retain the author's sample-scene translation. Center their
	# footprint on the city anchor and rest the lowest vertex on the terrain.
	model.position = Vector3(-bounds.get_center().x, -bounds.position.y, -bounds.get_center().z)


func _ground_height(x: float, z: float) -> float:
	if not _ground_at.is_valid():
		return 0.0
	return float(_ground_at.call(x, z))


func _find_object(object_id: String) -> Node3D:
	for candidate in find_children("*", "Node3D", true, false):
		var node := candidate as Node3D
		var data: Variant = node.get_meta("editor_object", {})
		if data is Dictionary and str(data.get("id", "")) == object_id:
			return node
	return null
