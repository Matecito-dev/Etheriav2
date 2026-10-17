@tool
class_name WorldMapAuthoringRoot
extends Node3D

signal document_changed(document: Dictionary)
signal editor_status(message: String, is_error: bool)

const DATA_SOURCE := preload("res://features/worldmap/shared/world_map_data_source.gd")
const DRAFT_STORE := preload("res://addons/etheria_world_designer/world_map_draft_store.gd")
const CHUNK_SCENE := preload("res://features/worldmap/terrain/world_map_chunk_manager.tscn")
const ROADS_SCENE := preload("res://features/worldmap/roads/world_map_roads.tscn")
const POINTS_SCENE := preload("res://features/worldmap/points/world_map_points.tscn")
const VEGETATION_SCENE := preload("res://features/worldmap/vegetation/world_map_vegetation.tscn")
const CHUNK_CELLS := 64
const TERRAIN_TYPES := ["PLAINS", "FOREST", "MOUNTAIN", "WATER", "ROAD", "COAST", "DESERT", "SWAMP", "TUNDRA", "HILLS", "JUNGLE", "SAVANNA", "TAIGA"]

var world_id := ""
var world_name := ""
var base_hash := ""
var active_hash := ""
var terrain: Dictionary = {}
var base_terrain: Dictionary = {}
var document: Dictionary = {}
var references: Dictionary = {"cities": [], "camps": []}
var tool_id := "select"
var brush_radius_cells := 5
var brush_strength := 2.0
var active_biome := 0
var active_region_id := 1
var active_region_name := "Nueva región"
var active_poi_type := "RUINS"
var active_decoration_kind := "pine"
var road_kind := "TRAIL"
var strategic_road := false
var snap_enabled := true
var snap_cells := 1
var active_prefab: Dictionary = {}
var selected_id := ""
var selected_ids: Array[String] = []
var _camera: Camera3D
var _chunk_manager: Node3D
var _roads: Node3D
var _movement_roads: Node3D
var _points: Node3D
var _region_points: Node3D
var _vegetation: Node3D
var _selection_ghost: MeshInstance3D
var _city_root: Node3D
var _camp_root: Node3D
var _camp_markers_root: Node3D
var _camp_labels_root: Node3D
var _camp_reference_data: Array = []
var _camp_label_refresh_seconds := 0.0
var _camp_label_focus := Vector3(1.0e20, 0.0, 1.0e20)
var _camp_label_camera_size := -1.0
var _environment: Environment
var _sun: DirectionalLight3D
var _road_in_progress: Array[Vector2] = []
var _active_road_id := ""
var _stroke_anchor_height := -1
var _placed_counter := 0
var _last_cursor_cell := Vector2i(-999999, -999999)

func _ready() -> void:
	set_process(true)
	_setup_view()

func _exit_tree() -> void:
	if is_instance_valid(_chunk_manager):
		_chunk_manager.call("stop_worker")
	if is_instance_valid(_vegetation):
		_vegetation.call("clear")

func _process(_delta: float) -> void:
	if _camera == null or terrain.is_empty():
		return
	var camera_target := Vector3(_camera.global_position.x, 0.0, _camera.global_position.z)
	var zoom := 0.16
	if _camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		zoom = clampf(1280.0 / maxf(_camera.size, 1.0), 0.015, 1.0)
	if is_instance_valid(_chunk_manager):
		_chunk_manager.call("update_visible", camera_target, zoom)
	if is_instance_valid(_region_points) and not terrain.is_empty():
		_region_points.call("set_region_borders", _region_ids(), _region_map(), terrain, Vector2(camera_target.x, camera_target.z), _camera.size if _camera.projection == Camera3D.PROJECTION_ORTHOGONAL else 9000.0, Vector2(1280, 720), zoom, Callable(self, "height_at_world"))
	if is_instance_valid(_vegetation):
		_vegetation.call("update", terrain, document.get("decorations", []), Vector2(camera_target.x, camera_target.z), zoom, "high", 1800, Callable(self, "height_at_world"), Callable(self, "_instantiate_asset"))
	_camp_label_refresh_seconds -= _delta
	if _camp_label_refresh_seconds <= 0.0:
		_camp_label_refresh_seconds = 0.35
		_update_camp_labels()

func bind_editor_camera(camera: Camera3D) -> void:
	_camera = camera
	if _camera == null:
		return
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = maxf(float(terrain.get("width", 50000.0)) * 0.54, 9000.0)
	_camera.near = 0.1
	_camera.far = 180000.0
	var center := Vector3.ZERO
	if not references.get("cities", []).is_empty():
		var city: Dictionary = references.cities[0]
		center = Vector3(float(city.get("posX", 0)), 0, float(city.get("posY", 0)))
	_camera.global_position = center + Vector3(0, 18000, 18000)
	_camera.look_at(center, Vector3.UP)
	if is_instance_valid(_chunk_manager):
		_chunk_manager.call("configure", _camera, _terrain_root(), _water_root(), null, "high", terrain)
		_chunk_manager.call("start_worker")
		_chunk_manager.call("update_visible", center, 0.03, true)

func configure_world(snapshot: Dictionary, base_binary: PackedByteArray, layer_data: Dictionary, editor_camera: Camera3D) -> void:
	world_id = str(snapshot.get("world", {}).get("id", ""))
	world_name = str(snapshot.get("world", {}).get("name", world_id))
	base_hash = str(snapshot.get("baseHash", ""))
	active_hash = str(snapshot.get("activeHash", ""))
	references = snapshot.get("references", {"cities": [], "camps": [], "movements": []})
	var decoded := DATA_SOURCE.decode_ewm3(base_binary)
	if decoded.is_empty():
		emit_status("No se pudo decodificar la base EWM3 recibida.", true)
		return
	base_terrain = decoded
	document = snapshot.get("design", {}).duplicate(true)
	if document.is_empty():
		document = _new_document(snapshot)
	_apply_layers(layer_data)
	_sync_terrain_from_document()
	_setup_view()
	bind_editor_camera(editor_camera)
	_render_all_layers()
	_emit_document()
	emit_status("World Designer listo · %s · %d × %d celdas" % [world_name, terrain.cols, terrain.rows], false)

func configure_preview(base_binary: PackedByteArray) -> void:
	var decoded := DATA_SOURCE.decode_ewm3(base_binary)
	if decoded.is_empty():
		emit_status("La preview no devolvió un EWM3 válido.", true)
		return
	base_terrain = decoded
	_sync_terrain_from_document()
	if is_instance_valid(_chunk_manager):
		_chunk_manager.call("set_terrain", terrain)
		_chunk_manager.call("update_visible", _camera.global_position if is_instance_valid(_camera) else Vector3.ZERO, 0.03, true)
	_render_all_layers()
	_emit_document()
	emit_status("Preview V3 regenerada; el mundo activo no se modificó.", false)

func set_initial_layer_data(layer_data: Dictionary) -> void:
	_apply_layers(layer_data)
	_render_all_layers()

func _apply_layers(layer_data: Dictionary) -> void:
	if document.is_empty() or not active_hash.is_empty():
		return
	var draft_roads: Dictionary = document.get("roads", {})
	if (draft_roads.get("visual", []) as Array).is_empty() and (draft_roads.get("strategic", []) as Array).is_empty():
		draft_roads.visual = layer_data.get("roads", [])
		document.roads = draft_roads
	var regions: Dictionary = document.get("regions", {})
	if (regions.get("items", []) as Array).is_empty():
		regions.items = layer_data.get("regions", [])
		var region_map: Dictionary = layer_data.get("regionMap", {})
		regions.cols = int(region_map.get("cols", 0))
		regions.rows = int(region_map.get("rows", 0))
		regions.cellIds = str(region_map.get("ids", ""))
		document.regions = regions
	if (document.get("pois", []) as Array).is_empty():
		document.pois = layer_data.get("pois", [])
	if (document.get("decorations", []) as Array).is_empty():
		document.decorations = layer_data.get("decorations", [])

func _new_document(snapshot: Dictionary) -> Dictionary:
	var map: Dictionary = snapshot.get("config", {}).get("map", {})
	var generator: Dictionary = snapshot.get("design", {}).get("generator", {"seed": int(map.get("terrainSeed", 1337)), "preset": str(map.get("terrainPreset", "CLASSIC")), "version": "world-terrain-v3", "hash": ""})
	return {"schemaVersion": 1, "worldId": world_id, "baseHash": base_hash, "generator": generator.duplicate(true), "terrainPatches": {}, "visual": {}, "decorations": [], "roads": {"visual": [], "strategic": []}, "regions": {"items": [], "cols": 0, "rows": 0, "cellIds": ""}, "pois": []}

func _setup_view() -> void:
	if get_node_or_null("WorldDesignerEnvironment") != null:
		return
	var environment_node := WorldEnvironment.new()
	environment_node.name = "WorldDesignerEnvironment"
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("#6d9cb6")
	sky_material.sky_horizon_color = Color("#d2c29b")
	sky_material.ground_bottom_color = Color("#26352c")
	sky_material.ground_horizon_color = Color("#a6a079")
	sky.sky_material = sky_material
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = Color("#fff0d2")
	_environment.ambient_light_energy = 1.2
	environment_node.environment = _environment
	add_child(environment_node)
	var sun := DirectionalLight3D.new()
	sun.name = "Luz de día del diseñador"
	sun.rotation_degrees = Vector3(-47, -28, 0)
	sun.light_color = Color("#fff0d4")
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)
	_sun = sun
	for root_name in ["TerrainRoot", "WaterRoot", "RoadsRoot", "MovementRoot", "RegionRoot", "POIRoot", "DecorationRoot", "CityReferences", "CampReferences"]:
		var root := Node3D.new()
		root.name = root_name
		add_child(root)
	var chunks := CHUNK_SCENE.instantiate() as Node3D
	chunks.name = "WorldTerrain V3 · chunks 64"
	_terrain_root().add_child(chunks)
	_chunk_manager = chunks
	_roads = ROADS_SCENE.instantiate() as Node3D
	_roads.name = "Rutas del mundo"
	get_node("RoadsRoot").add_child(_roads)
	_movement_roads = ROADS_SCENE.instantiate() as Node3D
	_movement_roads.name = "Marchas reales · solo lectura"
	get_node("MovementRoot").add_child(_movement_roads)
	_points = POINTS_SCENE.instantiate() as Node3D
	_points.name = "Regiones y POI"
	get_node("POIRoot").add_child(_points)
	_region_points = POINTS_SCENE.instantiate() as Node3D
	_region_points.name = "Etiquetas y bordes de regiones"
	get_node("RegionRoot").add_child(_region_points)
	_vegetation = VEGETATION_SCENE.instantiate() as Node3D
	_vegetation.name = "Vegetación por sector"
	get_node("DecorationRoot").add_child(_vegetation)
	_city_root = get_node("CityReferences")
	_camp_root = get_node("CampReferences")
	_camp_markers_root = _camp_root.get_node_or_null("Campamentos por chunk") as Node3D
	if _camp_markers_root == null:
		_camp_markers_root = Node3D.new()
		_camp_markers_root.name = "Campamentos por chunk"
		_camp_root.add_child(_camp_markers_root)
	_camp_labels_root = _camp_root.get_node_or_null("Etiquetas visibles") as Node3D
	if _camp_labels_root == null:
		_camp_labels_root = Node3D.new()
		_camp_labels_root.name = "Etiquetas visibles"
		_camp_root.add_child(_camp_labels_root)
	_selection_ghost = MeshInstance3D.new()
	_selection_ghost.name = "Indicador de destino de selección"
	var ghost_mesh := TorusMesh.new()
	ghost_mesh.inner_radius = 0.82
	ghost_mesh.outer_radius = 1.0
	ghost_mesh.rings = 8
	ghost_mesh.ring_segments = 24
	_selection_ghost.mesh = ghost_mesh
	var ghost_material := StandardMaterial3D.new()
	ghost_material.albedo_color = Color("#ffe096")
	ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_material.no_depth_test = true
	_selection_ghost.material_override = ghost_material
	_selection_ghost.scale = Vector3(300.0, 1.0, 300.0)
	_selection_ghost.visible = false
	add_child(_selection_ghost)

func _terrain_root() -> Node3D: return get_node_or_null("TerrainRoot") as Node3D
func _water_root() -> Node3D: return get_node_or_null("WaterRoot") as Node3D

func _sync_terrain_from_document() -> void:
	terrain = DATA_SOURCE.apply_design(base_terrain, document)
	if terrain.is_empty():
		return
	if is_instance_valid(_chunk_manager):
		_chunk_manager.call("configure", _camera, _terrain_root(), _water_root(), null, "high", terrain)
		if is_instance_valid(_camera):
			_chunk_manager.call("start_worker")

func _render_all_layers() -> void:
	if terrain.is_empty():
		return
	if is_instance_valid(_roads):
		var roads_data: Dictionary = document.get("roads", {})
		_roads.call("set_roads", (roads_data.get("strategic", []) as Array) + (roads_data.get("visual", []) as Array), Callable(self, "height_at_world"))
	if is_instance_valid(_movement_roads): _render_movement_routes()
	if is_instance_valid(_points):
		var region_data: Dictionary = document.get("regions", {})
		_points.call("set_points", document.get("pois", []), Callable(self, "height_at_world"))
	if is_instance_valid(_region_points):
		var region_data: Dictionary = document.get("regions", {})
		_region_points.call("set_regions", region_data.get("items", []), Callable(self, "height_at_world"))
		_region_points.call("set_region_borders", _region_ids(), _region_map(), terrain, Vector2.ZERO, 30000.0, Vector2(1280, 720), 0.04, Callable(self, "height_at_world"), true)
	if is_instance_valid(_vegetation):
		_vegetation.call("clear")
		_vegetation.call("update", terrain, document.get("decorations", []), Vector2.ZERO, 0.2, "high", 1800, Callable(self, "height_at_world"), Callable(self, "_instantiate_asset"), true)
	_render_reference_layers()
	_apply_visibility_layers()

func _render_reference_layers() -> void:
	if terrain.is_empty() or not is_instance_valid(_city_root) or not is_instance_valid(_camp_root):
		return
	for child in _city_root.get_children(): child.queue_free()
	for child in _camp_markers_root.get_children(): child.queue_free()
	for child in _camp_labels_root.get_children(): child.queue_free()
	_camp_reference_data = references.get("camps", []) if references.get("camps", []) is Array else []
	for city_variant in references.get("cities", []):
		if not city_variant is Dictionary: continue
		var city: Dictionary = city_variant
		var x := float(city.get("posX", 0)); var z := float(city.get("posY", 0))
		var marker := _reference_marker(str(city.get("name", "Ciudad")), Color("#e7c66d"), Vector3(x, height_at_world(x, z), z), false)
		_city_root.add_child(marker)
	_render_camp_multimeshes()
	_camp_label_focus = Vector3(1.0e20, 0.0, 1.0e20)
	_update_camp_labels(true)
	_render_movement_routes()
	_apply_visibility_layers()

func _render_camp_multimeshes() -> void:
	if not is_instance_valid(_camp_markers_root): return
	var batches: Dictionary = {}
	for camp_variant in _camp_reference_data:
		if not camp_variant is Dictionary: continue
		var camp: Dictionary = camp_variant
		var x := float(camp.get("posX", 0.0)); var z := float(camp.get("posY", 0.0))
		var cell := WorldMapCoordinateMapper.world_to_cell(Vector3(x, 0.0, z), terrain)
		var chunk := WorldMapCoordinateMapper.cell_to_chunk(cell)
		var key := WorldMapCoordinateMapper.chunk_key(chunk)
		if not batches.has(key): batches[key] = []
		(batches[key] as Array).append({"position": Vector3(x, height_at_world(x, z) + 180.0, z)})
	var marker_mesh := PrismMesh.new()
	marker_mesh.size = Vector3(320.0, 360.0, 320.0)
	var marker_material := StandardMaterial3D.new()
	marker_material.albedo_color = Color("#df7758")
	marker_material.roughness = 0.92
	for key in batches:
		var entries: Array = batches[key]
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.mesh = marker_mesh
		instances.instance_count = entries.size()
		for index in range(entries.size()):
			instances.set_instance_transform(index, Transform3D(Basis(), entries[index].position))
		var marker_batch := MultiMeshInstance3D.new()
		marker_batch.name = "Marcadores chunk " + str(key)
		marker_batch.multimesh = instances
		marker_batch.material_override = marker_material
		_camp_markers_root.add_child(marker_batch)

func _update_camp_labels(force: bool = false) -> void:
	if not is_instance_valid(_camera) or not is_instance_valid(_camp_labels_root) or _camp_reference_data.is_empty(): return
	var viewport_size := _camera.get_viewport().get_visible_rect().size
	var center_hit: Variant = WorldMapCoordinateMapper.screen_to_world(_camera, viewport_size * 0.5, terrain, Callable(self, "height_at_world"))
	var focus := center_hit as Vector3 if center_hit is Vector3 else Vector3(_camera.global_position.x, 0.0, _camera.global_position.z)
	var camera_size := _camera.size if _camera.projection == Camera3D.PROJECTION_ORTHOGONAL else 9000.0
	if not force and focus.distance_to(_camp_label_focus) < maxf(camera_size * 0.16, 500.0) and absf(camera_size - _camp_label_camera_size) < maxf(_camp_label_camera_size * 0.16, 500.0): return
	_camp_label_focus = focus
	_camp_label_camera_size = camera_size
	var half_width := camera_size * maxf(viewport_size.x / maxf(viewport_size.y, 1.0), 1.0) * 0.42
	var half_depth := camera_size * 0.42
	var nearby: Array[Dictionary] = []
	const MAX_LABELS := 96
	for camp_variant in _camp_reference_data:
		if not camp_variant is Dictionary: continue
		var camp: Dictionary = camp_variant
		var x := float(camp.get("posX", 0.0)); var z := float(camp.get("posY", 0.0))
		var dx := x - focus.x; var dz := z - focus.z
		if absf(dx) > half_width or absf(dz) > half_depth: continue
		var distance_sq := dx * dx + dz * dz
		var candidate := {"camp": camp, "distance": distance_sq}
		if nearby.size() < MAX_LABELS:
			nearby.append(candidate)
			continue
		var farthest_index := 0
		for index in range(1, nearby.size()):
			if float(nearby[index].distance) > float(nearby[farthest_index].distance): farthest_index = index
		if distance_sq < float(nearby[farthest_index].distance): nearby[farthest_index] = candidate
	for child in _camp_labels_root.get_children():
		_camp_labels_root.remove_child(child)
		child.queue_free()
	for entry in nearby:
		var camp: Dictionary = entry.camp
		var x := float(camp.get("posX", 0.0)); var z := float(camp.get("posY", 0.0))
		var label := Label3D.new()
		label.name = "Camp · " + str(camp.get("id", ""))
		label.text = "%s · Nv. %d" % [str(camp.get("name", "Campamento")), int(camp.get("level", 1))]
		label.position = Vector3(x, height_at_world(x, z) + 620.0, z)
		label.font_size = 48
		label.pixel_size = 0.008
		label.outline_size = 10
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_camp_labels_root.add_child(label)

func _render_movement_routes() -> void:
	if not is_instance_valid(_movement_roads): return
	_movement_roads.call("set_movement_routes", references.get("movements", []), Callable(self, "height_at_world"))

func _reference_marker(label_text: String, color: Color, at: Vector3, camp: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Referencia · " + label_text
	root.position = at
	var mesh_instance := MeshInstance3D.new()
	var mesh: PrimitiveMesh = PrismMesh.new() if camp else CylinderMesh.new()
	if mesh is CylinderMesh:
		(mesh as CylinderMesh).top_radius = 150.0
		(mesh as CylinderMesh).bottom_radius = 210.0
		(mesh as CylinderMesh).height = 420.0
	else:
		(mesh as PrismMesh).size = Vector3(320, 360, 320)
	mesh_instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	mesh_instance.material_override = material
	mesh_instance.position.y = 210.0
	root.add_child(mesh_instance)
	var label := Label3D.new()
	label.text = label_text
	label.position.y = 520.0
	label.font_size = 72
	label.pixel_size = 0.008
	label.outline_size = 12
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	root.add_child(label)
	root.set_meta("authoring_kind", "reference")
	root.set_meta("read_only", true)
	return root

func _region_map() -> Dictionary:
	var region_data: Dictionary = document.get("regions", {})
	return {"cols": int(region_data.get("cols", 0)), "rows": int(region_data.get("rows", 0)), "ids": region_data.get("cellIds", "")}

func _region_ids() -> PackedByteArray:
	return Marshalls.base64_to_raw(str(document.get("regions", {}).get("cellIds", "")))

func _apply_visibility_layers() -> void:
	var layers: Dictionary = document.get("visual", {}).get("layers", {})
	var roots := {"terrain": _terrain_root(), "water": _water_root(), "roads": get_node_or_null("RoadsRoot"), "movements": get_node_or_null("MovementRoot"), "regions": get_node_or_null("RegionRoot"), "pois": get_node_or_null("POIRoot"), "decorations": get_node_or_null("DecorationRoot"), "cities": _city_root, "camps": _camp_root}
	for key in roots:
		var node: Node = roots[key]
		if is_instance_valid(node): node.visible = bool(layers.get(key, true))

func set_layer_visible(layer: String, is_visible: bool) -> void:
	var visual: Dictionary = document.get("visual", {})
	var layers: Dictionary = visual.get("layers", {})
	layers[layer] = is_visible
	visual.layers = layers
	document.visual = visual
	_apply_visibility_layers()

func set_day_night(hour: float, ambient_energy: float = 1.2) -> void:
	var visual: Dictionary = document.get("visual", {})
	visual.dayHour = hour
	visual.ambientEnergy = ambient_energy
	document.visual = visual
	var daylight := maxf(0.18, 1.0 - absf(hour - 12.0) / 14.0)
	if _sun != null:
		_sun.rotation_degrees.x = -90.0 + hour / 24.0 * 360.0
		_sun.light_energy = daylight * 1.35
	if _environment != null:
		_environment.ambient_light_energy = ambient_energy * (0.6 + daylight * 0.4)

func height_at_world(x: float, z: float) -> float:
	if terrain.is_empty(): return 0.0
	var cell := WorldMapCoordinateMapper.world_to_cell(Vector3(x, 0, z), terrain)
	var index := cell.y * int(terrain.cols) + cell.x
	var heights: PackedByteArray = terrain.heights
	return float(heights[index]) * 12.0 - 48.0 if index < heights.size() else 0.0

func authoring_world_point(camera: Camera3D, screen_position: Vector2) -> Variant:
	return WorldMapCoordinateMapper.screen_to_world(camera, screen_position, terrain, Callable(self, "height_at_world"))

func authoring_place_at(position: Vector3) -> void:
	if terrain.is_empty(): return
	var cell := WorldMapCoordinateMapper.world_to_cell(position, terrain)
	match tool_id:
		"terrain_raise", "terrain_lower", "terrain_smooth", "terrain_flatten", "terrain_restore", "biome", "river", "lake":
			_paint_terrain(cell)
		"road": _add_road_point(position)
		"region": _paint_region(cell)
		"poi": _place_poi(position)
		"decoration": _place_decoration(position)
		"prefab": _place_prefab(position)
	_emit_document()

func _paint_terrain(center: Vector2i) -> void:
	var cells: Array[Vector2i] = []
	var cols := int(terrain.cols); var rows := int(terrain.rows)
	var heights: PackedByteArray = terrain.heights
	var cells_layer: PackedByteArray = terrain.cells
	var flows: PackedByteArray = terrain.river_flow
	var lakes: PackedByteArray = terrain.lake_mask
	var moisture: PackedByteArray = terrain.moisture
	var original_heights := heights.duplicate()
	var radius := maxi(brush_radius_cells, 1)
	if _stroke_anchor_height < 0:
		_stroke_anchor_height = int(heights[center.y * cols + center.x])
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var distance := sqrt(float(dx * dx + dy * dy))
			if distance > radius: continue
			var col := center.x + dx; var row := center.y + dy
			if col < 0 or row < 0 or col >= cols or row >= rows: continue
			var index := row * cols + col
			var falloff := 1.0 - distance / float(radius + 1)
			match tool_id:
				"terrain_raise": heights[index] = clampi(int(heights[index]) + roundi(brush_strength * falloff), 0, 255)
				"terrain_lower": heights[index] = clampi(int(heights[index]) - roundi(brush_strength * falloff), 0, 255)
				"terrain_flatten": heights[index] = clampi(roundi(lerpf(float(heights[index]), float(_stroke_anchor_height), clampf(brush_strength / 10.0 * falloff, 0.0, 1.0))), 0, 255)
				"terrain_smooth":
					var total := 0.0; var samples := 0
					for sy in range(-1, 2):
						for sx in range(-1, 2):
							var nx := clampi(col + sx, 0, cols - 1); var ny := clampi(row + sy, 0, rows - 1)
							total += float(original_heights[ny * cols + nx]); samples += 1
					heights[index] = roundi(lerpf(float(original_heights[index]), total / float(samples), clampf(brush_strength / 10.0 * falloff, 0.0, 1.0)))
				"terrain_restore": heights[index] = int(base_terrain.heights[index])
				"biome": cells_layer[index] = clampi(active_biome, 0, TERRAIN_TYPES.size() - 1)
				"river": flows[index] = 210; lakes[index] = 0; cells_layer[index] = 3; moisture[index] = 255
				"lake": lakes[index] = 1; flows[index] = 0; cells_layer[index] = 3; moisture[index] = 255
			var edited := Vector2i(col, row)
			cells.append(edited)
			var touched_layers: Array[int] = [1] if tool_id in ["terrain_raise", "terrain_lower", "terrain_smooth", "terrain_flatten", "terrain_restore"] else [0] if tool_id == "biome" else [0, 2, 3, 4] if tool_id in ["river", "lake"] else []
			for layer in touched_layers:
				_store_patch_value(edited, layer, int([terrain.cells, terrain.heights, terrain.river_flow, terrain.lake_mask, terrain.moisture][layer][index]))
	_last_cursor_cell = center
	if is_instance_valid(_chunk_manager):
		_chunk_manager.call("refresh_cells", cells)

func _store_patch_value(cell: Vector2i, layer: int, value: int) -> void:
	var chunk := WorldMapCoordinateMapper.cell_to_chunk(cell)
	var key := WorldMapCoordinateMapper.chunk_key(chunk)
	var patches: Dictionary = document.get("terrainPatches", {})
	var current: Dictionary = _decode_patch_chunk(str(patches.get(key, "")))
	var local_index := (cell.y % CHUNK_CELLS) * CHUNK_CELLS + (cell.x % CHUNK_CELLS)
	var record: Dictionary = current.get(local_index, {"mask": 0, "values": PackedByteArray([0, 0, 0, 0, 0])})
	var base_array: PackedByteArray = [base_terrain.cells, base_terrain.heights, base_terrain.river_flow, base_terrain.lake_mask, base_terrain.moisture][layer]
	var global_index := cell.y * int(terrain.cols) + cell.x
	if global_index < base_array.size() and value == int(base_array[global_index]):
		record.mask = int(record.mask) & ~(1 << layer)
	else:
		record.mask = int(record.mask) | (1 << layer)
	var values: PackedByteArray = record.values
	values[layer] = value
	if int(record.mask) == 0: current.erase(local_index)
	else: current[local_index] = record
	var encoded := _encode_patch_chunk(current)
	if encoded.is_empty(): patches.erase(key)
	else: patches[key] = Marshalls.raw_to_base64(encoded)
	document.terrainPatches = patches

func _decode_patch_chunk(encoded: String) -> Dictionary:
	var bytes := Marshalls.base64_to_raw(encoded)
	var result: Dictionary = {}
	for offset in range(0, bytes.size() - 7, 8):
		var local := int(bytes[offset]) | (int(bytes[offset + 1]) << 8)
		result[local] = {"mask": int(bytes[offset + 2]), "values": bytes.slice(offset + 3, offset + 8)}
	return result

func _encode_patch_chunk(records: Dictionary) -> PackedByteArray:
	var out := PackedByteArray()
	var keys: Array = records.keys(); keys.sort()
	for local in keys:
		var item: Dictionary = records[local]
		out.append(int(local) & 255); out.append((int(local) >> 8) & 255); out.append(int(item.mask))
		var values: PackedByteArray = item.values
		for index in range(5): out.append(values[index] if index < values.size() else 0)
	return out

func _paint_region(center: Vector2i) -> void:
	var regions: Dictionary = document.get("regions", {})
	var cols := int(regions.get("cols", 0)); var rows := int(regions.get("rows", 0))
	if cols < 2 or rows < 2:
		cols = 144; rows = 144
		var empty := PackedByteArray(); empty.resize(cols * rows); empty.fill(255)
		regions.cellIds = Marshalls.raw_to_base64(empty); regions.cols = cols; regions.rows = rows; regions.items = []
	var ids := Marshalls.base64_to_raw(str(regions.cellIds))
	var terrain_cols := int(terrain.cols); var terrain_rows := int(terrain.rows)
	var cell_x := roundi(float(center.x) / float(terrain_cols - 1) * float(cols - 1))
	var cell_y := roundi(float(center.y) / float(terrain_rows - 1) * float(rows - 1))
	var radius := maxi(1, roundi(float(brush_radius_cells) / float(terrain_cols) * float(cols)))
	for y in range(maxi(0, cell_y - radius), mini(rows, cell_y + radius + 1)):
		for x in range(maxi(0, cell_x - radius), mini(cols, cell_x + radius + 1)):
			if Vector2(x - cell_x, y - cell_y).length() <= radius: ids[y * cols + x] = clampi(active_region_id, 0, 254)
	regions.cellIds = Marshalls.raw_to_base64(ids)
	var found := false
	for item in regions.get("items", []):
		if str(item.get("id", "")) == "designer-region-%d" % active_region_id: found = true
	if not found:
		regions.get("items", []).append({"id": "designer-region-%d" % active_region_id, "name": active_region_name, "centroidX": _cell_world_x(center), "centroidY": _cell_world_y(center)})
	document.regions = regions
	if is_instance_valid(_points):
		_points.call("set_region_borders", _region_ids(), _region_map(), terrain, Vector2.ZERO, 30000.0, Vector2(1280, 720), 0.04, Callable(self, "height_at_world"), true)

func _add_road_point(position: Vector3) -> void:
	var point := _snap_position(position)
	if not _road_in_progress.is_empty() and _road_in_progress[-1].distance_to(point) < 100.0: return
	_road_in_progress.append(point)
	if _road_in_progress.size() < 2: return
	var key := "strategic" if strategic_road else "visual"
	var roads: Dictionary = document.get("roads", {"visual": [], "strategic": []})
	var collection: Array = roads.get(key, [])
	var road_id := _active_road_id
	if road_id.is_empty():
		road_id = "designer-road-%d" % (Time.get_ticks_msec())
		_active_road_id = road_id
		collection.append({"id": road_id, "kind": road_kind, "points": [{"x": _road_in_progress[-2].x, "y": _road_in_progress[-2].y}, {"x": point.x, "y": point.y}]})
	else:
		for road in collection:
			if str(road.get("id", "")) == road_id:
				road.points.append({"x": point.x, "y": point.y})
				break
	roads[key] = collection
	document.roads = roads
	_render_all_layers()

func cancel_road_segment() -> void:
	_road_in_progress.clear()
	_active_road_id = ""

func finish_road_segment() -> void:
	_road_in_progress.clear()
	_active_road_id = ""

func _place_poi(position: Vector3) -> void:
	_placed_counter += 1
	var pois: Array = document.get("pois", [])
	var point := _snap_position(position)
	pois.append({"id": "editor-poi-%d-%d" % [Time.get_ticks_msec(), _placed_counter], "name": active_poi_type.capitalize().replace("_", " "), "type": active_poi_type, "x": point.x, "y": point.y, "source": "world-designer"})
	document.pois = pois
	_render_all_layers()

func _place_decoration(position: Vector3) -> void:
	_placed_counter += 1
	var decorations: Array = document.get("decorations", [])
	var point := _snap_position(position)
	decorations.append({"id": "editor-decoration-%d-%d" % [Time.get_ticks_msec(), _placed_counter], "kind": active_decoration_kind, "x": point.x, "y": point.y, "source": "world-designer"})
	document.decorations = decorations
	if is_instance_valid(_vegetation): _vegetation.call("clear")
	_render_all_layers()

func select_object_at(position: Vector3, toggle: bool = false) -> Dictionary:
	var nearest := INF
	var nearest_id := ""
	var nearest_collection := ""
	for collection_name in ["decorations", "pois"]:
		for item in document.get(collection_name, []):
			if not item is Dictionary: continue
			var distance := Vector2(float(item.get("x", 0)) - position.x, float(item.get("y", 0)) - position.z).length()
			if distance < nearest and distance < maxf(900.0, float(brush_radius_cells) * 180.0): nearest = distance; nearest_id = str(item.get("id", "")); nearest_collection = collection_name
	var roads: Dictionary = document.get("roads", {})
	for key in ["visual", "strategic"]:
		for road in roads.get(key, []):
			if not road is Dictionary: continue
			var points: Array = road.get("points", [])
			for index in range(1, points.size()):
				var a := _road_point(points[index - 1]); var b := _road_point(points[index])
				var distance := _distance_to_segment(Vector2(position.x, position.z), a, b)
				if distance < nearest and distance < maxf(420.0, float(brush_radius_cells) * 90.0): nearest = distance; nearest_id = str(road.get("id", "")); nearest_collection = "roads_" + key
	if not toggle: selected_ids.clear()
	if nearest_id.is_empty():
		if not toggle: selected_ids.clear()
		selected_id = selected_ids[-1] if not selected_ids.is_empty() else ""
		return {}
	if toggle and selected_ids.has(nearest_id): selected_ids.erase(nearest_id)
	else: selected_ids.append(nearest_id)
	selected_id = selected_ids[-1] if not selected_ids.is_empty() else ""
	if not selected_id.is_empty(): set_meta("selected_collection", nearest_collection)
	return selected_object()

func selected_object() -> Dictionary:
	for key in ["decorations", "pois"]:
		for item in document.get(key, []):
			if item is Dictionary and str(item.get("id", "")) == selected_id:
				var result: Dictionary = item.duplicate(true); result["collection"] = key; return result
	var roads: Dictionary = document.get("roads", {})
	for key in ["visual", "strategic"]:
		for item in roads.get(key, []):
			if item is Dictionary and str(item.get("id", "")) == selected_id:
				var result: Dictionary = item.duplicate(true); result["collection"] = "roads_" + key; result["x"] = _road_anchor(item).x; result["y"] = _road_anchor(item).y; result["scale"] = float(item.get("scale", 1.0)); result["rotation"] = float(item.get("rotation", 0.0)); return result
	return {}

func move_selected_to(position: Vector3) -> bool:
	var primary := selected_object()
	if primary.is_empty(): return false
	var target := _snap_position(position)
	var delta := target - Vector2(float(primary.get("x", 0)), float(primary.get("y", 0)))
	for key in ["decorations", "pois"]:
		for item in document.get(key, []):
			if item is Dictionary and selected_ids.has(str(item.get("id", ""))):
				item.x = float(item.get("x", 0)) + delta.x; item.y = float(item.get("y", 0)) + delta.y
	var roads: Dictionary = document.get("roads", {})
	for road_key in ["visual", "strategic"]:
		for road in roads.get(road_key, []):
			if road is Dictionary and selected_ids.has(str(road.get("id", ""))):
				for index in range(road.points.size()):
					var point := _road_point(road.points[index]) + delta
					road.points[index] = {"x": point.x, "y": point.y}
	if is_instance_valid(_selection_ghost): _selection_ghost.visible = false
	_render_all_layers(); _emit_document(); return true

func preview_selected_move_to(position: Vector3) -> void:
	if selected_ids.is_empty() or not is_instance_valid(_selection_ghost): return
	var target := _snap_position(position)
	_selection_ghost.position = Vector3(target.x, height_at_world(target.x, target.y) + 60.0, target.y)
	_selection_ghost.visible = true

func delete_selected() -> bool:
	var changed := false
	for key in ["decorations", "pois"]:
		var items: Array = document.get(key, [])
		var retained: Array = []
		for item in items:
			if str(item.get("id", "")) in selected_ids: changed = true
			else: retained.append(item)
		document[key] = retained
	var roads: Dictionary = document.get("roads", {})
	for key in ["visual", "strategic"]:
		var retained_roads: Array = []
		for road in roads.get(key, []):
			if selected_ids.has(str(road.get("id", ""))): changed = true
			else: retained_roads.append(road)
		roads[key] = retained_roads
	document.roads = roads
	selected_ids.clear(); selected_id = ""
	if changed: _render_all_layers(); _emit_document()
	return changed

func duplicate_selected() -> bool:
	if selected_ids.is_empty(): return false
	var new_ids: Array[String] = []
	for key in ["decorations", "pois"]:
		var items: Array = document.get(key, [])
		for item in items.duplicate(true):
			if not selected_ids.has(str(item.get("id", ""))): continue
			var copy: Dictionary = item.duplicate(true)
			copy.id = "editor-copy-%d-%d" % [Time.get_ticks_msec(), new_ids.size()]
			copy.x = float(copy.get("x", 0)) + 350.0; copy.y = float(copy.get("y", 0)) + 350.0
			items.append(copy); new_ids.append(str(copy.id))
		document[key] = items
	var roads: Dictionary = document.get("roads", {})
	for key in ["visual", "strategic"]:
		var items: Array = roads.get(key, [])
		for item in items.duplicate(true):
			if not selected_ids.has(str(item.get("id", ""))): continue
			var copy: Dictionary = item.duplicate(true)
			copy.id = "editor-copy-%d-%d" % [Time.get_ticks_msec(), new_ids.size()]
			for index in range(copy.points.size()):
				var point := _road_point(copy.points[index]) + Vector2(350.0, 350.0)
				copy.points[index] = {"x": point.x, "y": point.y}
			items.append(copy); new_ids.append(str(copy.id))
		roads[key] = items
	document.roads = roads
	selected_ids = new_ids; selected_id = selected_ids[-1] if not selected_ids.is_empty() else ""
	if selected_ids.is_empty(): return false
	_render_all_layers(); _emit_document(); return true

func transform_selected(x: float, y: float, scale_value: float, rotation_degrees: float) -> bool:
	var primary := selected_object()
	if primary.is_empty(): return false
	var origin := Vector2(float(primary.get("x", 0)), float(primary.get("y", 0)))
	var snapped := _snap_position(Vector3(x, 0.0, y))
	var target := snapped
	var primary_rotation := deg_to_rad(float(primary.get("rotation", 0.0)))
	var rotation_delta := deg_to_rad(rotation_degrees) - primary_rotation
	var scale_ratio := clampf(scale_value, 0.1, 10.0) / maxf(float(primary.get("scale", 1.0)), 0.1)
	var changed := false
	for key in ["decorations", "pois"]:
		for item in document.get(key, []):
			if item is Dictionary and selected_ids.has(str(item.get("id", ""))):
				var offset := (Vector2(float(item.get("x", 0)), float(item.get("y", 0))) - origin) * scale_ratio
				offset = offset.rotated(rotation_delta)
				item.x = target.x + offset.x; item.y = target.y + offset.y; item.scale = clampf(float(item.get("scale", 1.0)) * scale_ratio, 0.1, 10.0); item.rotation = rotation_degrees; changed = true
	var roads: Dictionary = document.get("roads", {})
	for key in ["visual", "strategic"]:
		for road in roads.get(key, []):
			if not road is Dictionary or not selected_ids.has(str(road.get("id", ""))): continue
			for index in range(road.points.size()):
				var relative := (_road_point(road.points[index]) - origin) * scale_ratio
				relative = relative.rotated(rotation_delta)
				road.points[index] = {"x": target.x + relative.x, "y": target.y + relative.y}
			road.scale = clampf(scale_value, 0.1, 10.0); road.rotation = rotation_degrees; changed = true
	if changed: _render_all_layers(); _emit_document()
	return changed

func end_stroke() -> void:
	_stroke_anchor_height = -1
	_last_cursor_cell = Vector2i(-999999, -999999)

func set_document(value: Dictionary) -> void:
	var before := document.duplicate(true)
	document = value.duplicate(true)
	_sync_terrain_from_document()
	_render_all_layers()
	_emit_document()

func set_generator(seed_value: int, preset: String) -> void:
	var generator: Dictionary = document.get("generator", {})
	generator.seed = seed_value; generator.preset = preset; document.generator = generator; _emit_document()

func set_snap(enabled: bool, size_in_cells: int) -> void:
	snap_enabled = enabled
	snap_cells = maxi(size_in_cells, 1)

func set_active_prefab(value: Dictionary) -> void:
	active_prefab = value.duplicate(true)
	tool_id = "prefab"

func export_selection_prefab() -> Dictionary:
	if selected_ids.is_empty(): return {}
	var prefab := {"schemaVersion": 1, "anchor": {"x": 0.0, "y": 0.0}, "decorations": [], "pois": [], "roads": {"visual": [], "strategic": []}}
	var anchors: Array[Vector2] = []
	for key in ["decorations", "pois"]:
		for item in document.get(key, []):
			if item is Dictionary and selected_ids.has(str(item.get("id", ""))): prefab[key].append(item.duplicate(true)); anchors.append(Vector2(float(item.get("x", 0)), float(item.get("y", 0))))
	var roads: Dictionary = document.get("roads", {})
	for key in ["visual", "strategic"]:
		for road in roads.get(key, []):
			if road is Dictionary and selected_ids.has(str(road.get("id", ""))):
				prefab.roads[key].append(road.duplicate(true)); anchors.append(_road_anchor(road))
	if anchors.is_empty(): return {}
	var anchor := Vector2.ZERO
	for point in anchors: anchor += point
	anchor /= float(anchors.size())
	prefab.anchor = {"x": anchor.x, "y": anchor.y}
	for key in ["decorations", "pois"]:
		for item in prefab[key]: item.x = float(item.get("x", 0)) - anchor.x; item.y = float(item.get("y", 0)) - anchor.y
	for key in ["visual", "strategic"]:
		for road in prefab.roads[key]:
			for index in range(road.points.size()):
				var point := _road_point(road.points[index]) - anchor
				road.points[index] = {"x": point.x, "y": point.y}
	return prefab

func _place_prefab(position: Vector3) -> void:
	if active_prefab.is_empty(): emit_status("Elige o guarda un prefab primero.", true); return
	var origin := _snap_position(position)
	var roads: Dictionary = document.get("roads", {})
	for key in ["decorations", "pois"]:
		var items: Array = document.get(key, [])
		for source in active_prefab.get(key, []):
			var item: Dictionary = source.duplicate(true); _placed_counter += 1
			item.id = "prefab-%s-%d" % [key.trim_suffix("s"), _placed_counter]
			item.x = origin.x + float(item.get("x", 0)); item.y = origin.y + float(item.get("y", 0)); item.source = "world-designer-prefab"
			items.append(item)
		document[key] = items
	for key in ["visual", "strategic"]:
		var items: Array = roads.get(key, [])
		for source in active_prefab.get("roads", {}).get(key, []):
			var road: Dictionary = source.duplicate(true); _placed_counter += 1
			road.id = "prefab-road-%d" % _placed_counter
			for index in range(road.points.size()):
				var point := _road_point(road.points[index]) + origin
				road.points[index] = {"x": point.x, "y": point.y}
			items.append(road)
		roads[key] = items
	document.roads = roads
	_render_all_layers(); _emit_document()

func _snap_position(position: Vector3) -> Vector2:
	var point := Vector2(position.x, position.z)
	if not snap_enabled or terrain.is_empty(): return point
	var cell := WorldMapCoordinateMapper.world_to_cell(position, terrain)
	cell.x = roundi(float(cell.x) / float(snap_cells)) * snap_cells
	cell.y = roundi(float(cell.y) / float(snap_cells)) * snap_cells
	var snapped := WorldMapCoordinateMapper.cell_to_world(Vector2i(clampi(cell.x, 0, int(terrain.cols) - 1), clampi(cell.y, 0, int(terrain.rows) - 1)), terrain)
	return Vector2(snapped.x, snapped.z)

func _road_point(value: Variant) -> Vector2:
	if value is Dictionary: return Vector2(float(value.get("x", 0)), float(value.get("y", 0)))
	if value is Array and value.size() >= 2: return Vector2(float(value[0]), float(value[1]))
	return Vector2.ZERO

func _road_anchor(road: Dictionary) -> Vector2:
	var total := Vector2.ZERO; var points: Array = road.get("points", [])
	for point in points: total += _road_point(point)
	return total / float(maxi(points.size(), 1))

func _distance_to_segment(point: Vector2, a: Vector2, b: Vector2) -> float:
	var delta := b - a
	var t := clampf((point - a).dot(delta) / maxf(delta.length_squared(), 0.001), 0.0, 1.0)
	return point.distance_to(a + delta * t)

func get_document() -> Dictionary:
	return document.duplicate(true)

func _emit_document() -> void:
	document_changed.emit(document.duplicate(true))

func emit_status(message: String, is_error: bool) -> void:
	editor_status.emit(message, is_error)

func _instantiate_asset(path: String) -> Node3D:
	if not ResourceLoader.exists(path): return null
	var packed := load(path) as PackedScene
	return packed.instantiate() as Node3D if packed != null else null

func _cell_world_x(cell: Vector2i) -> float:
	return WorldMapCoordinateMapper.cell_to_world(cell, terrain).x
func _cell_world_y(cell: Vector2i) -> float:
	return WorldMapCoordinateMapper.cell_to_world(cell, terrain).z
