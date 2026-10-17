extends Node

const CHUNK_BUILDER := preload("res://features/worldmap/terrain/world_map_chunk_builder.gd")
const DATA_SOURCE := preload("res://features/worldmap/shared/world_map_data_source.gd")
const VEGETATION_SCRIPT := preload("res://features/worldmap/vegetation/world_map_vegetation.gd")
const TERRAIN_MATERIALS := preload("res://features/worldmap/terrain/world_map_materials.gd")

class SelectionProbe extends Node3D:
	var positions: Array[Vector2] = []

	func select_at(screen_position: Vector2) -> void:
		positions.append(screen_position)

	func rescale_labels(_zoom: float) -> void:
		pass

	func update_visibility() -> void:
		pass

	func update_moving_units(_delta: float) -> void:
		pass

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var terrain_low: ShaderMaterial = TERRAIN_MATERIALS.make_terrain_material("low")
	var terrain_medium: ShaderMaterial = TERRAIN_MATERIALS.make_terrain_material("medium")
	var terrain_high: ShaderMaterial = TERRAIN_MATERIALS.make_terrain_material("high")
	if terrain_low.shader.resource_path != "res://features/worldmap/terrain/world_terrain_lite.gdshader":
		_fail("The low WorldMap profile did not select the lightweight shader.")
		return
	if terrain_medium.shader.resource_path != "res://features/worldmap/terrain/world_terrain.gdshader" or terrain_high.shader.resource_path != terrain_medium.shader.resource_path:
		_fail("Medium/high WorldMap profiles did not select the PBR terrain shader.")
		return
	if terrain_high.get_shader_parameter("snow_albedo") == null or terrain_high.get_shader_parameter("earth_normal") == null:
		_fail("The WorldMap PBR material did not load snow/earth maps.")
		return
	var packed := load("res://features/worldmap/world_map_view.tscn") as PackedScene
	if packed == null:
		_fail("WorldMap3D scene could not be loaded.")
		return
	var map := packed.instantiate()
	var packet := _make_fixture()
	if not bool(map.call("_decode_terrain", packet)):
		_fail("Raw EWM3 fixture was rejected.")
		return
	map.set("_terrain", {})
	if not bool(map.call("_decode_terrain", packet.compress(FileAccess.COMPRESSION_GZIP))):
		_fail("Gzip-compressed EWM3 fixture was rejected.")
		return
	var terrain: Dictionary = map.get("_terrain")
	if int(terrain.get("cols", 0)) != 2 or int(terrain.get("rows", 0)) != 2:
		_fail("EWM3 dimensions were decoded incorrectly.")
		return
	var invalid_packet := packet.duplicate()
	invalid_packet[0] = 0
	if bool(map.call("_decode_terrain", invalid_packet)):
		_fail("Invalid terrain magic was accepted.")
		return
	map.call("_decode_terrain", packet)
	var full_resolution_terrain: Dictionary = DATA_SOURCE.decode_ewm3(packet)
	var chunk_packet := _make_ewc1_fixture(full_resolution_terrain)
	var streamed_terrain: Dictionary = DATA_SOURCE.decode_ewc1(chunk_packet, "smoke-version")
	if streamed_terrain.is_empty() or int(streamed_terrain.get("sample_step", 0)) != 4:
		_fail("LOD 4 EWC1 chunk was rejected or lost its sample spacing.")
		return
	var full_lod_arrays: Dictionary = CHUNK_BUILDER.build_chunk_arrays(full_resolution_terrain, 0, 0, 4)
	var streamed_lod_arrays: Dictionary = CHUNK_BUILDER.build_chunk_arrays(streamed_terrain, 0, 0, 4)
	for key in ["vertices", "normals", "colors", "uvs", "uvs_2", "indices", "water_vertices", "water_indices"]:
		if full_lod_arrays.get(key) != streamed_lod_arrays.get(key):
			_fail("EWC1 LOD 4 reconstruction differs from the legacy EWM3 renderer (%s)." % key)
			return
	var invalid_lod_packet := chunk_packet.duplicate()
	invalid_lod_packet[6] = 3
	if not DATA_SOURCE.decode_ewc1(invalid_lod_packet).is_empty():
		_fail("Unsupported EWC1 LOD was accepted.")
		return

	var queued_jobs: Array[Dictionary] = [
		{"key": "1:1", "step": 1},
		{"key": "2:2", "step": 1},
		{"key": "1:1", "step": 2}
	]
	var queued_keys := {"1:1": 1, "2:2": 1}
	map.call("setup", "smoke-world", "smoke-city", {"id": "smoke-city", "name": "Prueba", "posX": 0.0, "posY": 0.0})
	map.set("_map_config", {"width": 20000.0, "height": 20000.0, "cameraMinZoom": 0.04, "cameraMaxZoom": 2.2, "cameraInitialZoom": 0.16})
	get_tree().root.add_child(map)
	map.call("_update_camera")
	var chunk_manager: Node = map.get("_chunk_manager")
	var weather: Node = map.get("_weather_component")
	var entities: Node = map.get("_entities_component")
	var vegetation: Node = map.get("_vegetation_component")
	var roads: Node = map.get("_roads_component")
	var points: Node = map.get("_points_component")
	if not is_instance_valid(chunk_manager) or not is_instance_valid(weather) or not is_instance_valid(entities) or not is_instance_valid(vegetation) or not is_instance_valid(roads) or not is_instance_valid(points):
		_fail("WorldMap scene did not compose all separated rendering components.")
		return
	var selection_probe := SelectionProbe.new()
	map.add_child(selection_probe)
	map.set("_entities_component", selection_probe)
	var target_after_initial_camera: Vector3 = map.get("_camera_target")
	var tap_down := InputEventScreenTouch.new()
	tap_down.index = 0
	tap_down.pressed = true
	tap_down.position = Vector2(40, 60)
	map.call("_unhandled_input", tap_down)
	var tap_up := InputEventScreenTouch.new()
	tap_up.index = 0
	tap_up.pressed = false
	tap_up.position = tap_down.position
	map.call("_unhandled_input", tap_up)
	if selection_probe.positions.size() != 1 or (map.get("_camera_target") as Vector3).distance_to(target_after_initial_camera) > 0.001:
		_fail("A single touch tap should select exactly once; got %d." % selection_probe.positions.size())
		return
	var small_drag_down := InputEventScreenTouch.new()
	small_drag_down.index = 3
	small_drag_down.pressed = true
	small_drag_down.position = Vector2(20, 20)
	map.call("_unhandled_input", small_drag_down)
	var small_drag := InputEventScreenDrag.new()
	small_drag.index = 3
	small_drag.position = Vector2(25, 20)
	small_drag.relative = Vector2(5, 0)
	map.call("_unhandled_input", small_drag)
	var small_drag_up := InputEventScreenTouch.new()
	small_drag_up.index = 3
	small_drag_up.pressed = false
	small_drag_up.position = small_drag.position
	map.call("_unhandled_input", small_drag_up)
	if selection_probe.positions.size() != 2 or (map.get("_camera_target") as Vector3).distance_to(target_after_initial_camera) > 0.001:
		_fail("A sub-threshold touch movement should remain a tap instead of nudging the map camera.")
		return
	var pan_down := InputEventScreenTouch.new()
	pan_down.index = 4
	pan_down.pressed = true
	pan_down.position = Vector2(20, 20)
	map.call("_unhandled_input", pan_down)
	var pan_drag := InputEventScreenDrag.new()
	pan_drag.index = 4
	pan_drag.position = Vector2(45, 20)
	pan_drag.relative = Vector2(25, 0)
	map.call("_unhandled_input", pan_drag)
	var pan_up := InputEventScreenTouch.new()
	pan_up.index = 4
	pan_up.pressed = false
	pan_up.position = pan_drag.position
	map.call("_unhandled_input", pan_up)
	var target_after_pan: Vector3 = map.get("_camera_target")
	if selection_probe.positions.size() != 2 or target_after_pan.distance_to(target_after_initial_camera) < 0.001:
		_fail("A deliberate single-finger drag should pan without selecting an entity.")
		return
	var zoom_before_pinch := float(map.get("_zoom"))
	var first_pinch_down := InputEventScreenTouch.new()
	first_pinch_down.index = 1
	first_pinch_down.pressed = true
	first_pinch_down.position = Vector2(100, 100)
	map.call("_unhandled_input", first_pinch_down)
	var second_pinch_down := InputEventScreenTouch.new()
	second_pinch_down.index = 2
	second_pinch_down.pressed = true
	second_pinch_down.position = Vector2(200, 100)
	map.call("_unhandled_input", second_pinch_down)
	var pinch_drag := InputEventScreenDrag.new()
	pinch_drag.index = 2
	pinch_drag.position = Vector2(240, 100)
	pinch_drag.relative = Vector2(40, 0)
	map.call("_unhandled_input", pinch_drag)
	var first_pinch_up := InputEventScreenTouch.new()
	first_pinch_up.index = 1
	first_pinch_up.pressed = false
	first_pinch_up.position = first_pinch_down.position
	map.call("_unhandled_input", first_pinch_up)
	var second_pinch_up := InputEventScreenTouch.new()
	second_pinch_up.index = 2
	second_pinch_up.pressed = false
	second_pinch_up.position = pinch_drag.position
	map.call("_unhandled_input", second_pinch_up)
	if float(map.get("_zoom")) <= zoom_before_pinch or selection_probe.positions.size() != 2:
		_fail("A pinch should zoom the map without selecting an entity when the fingers lift.")
		return
	map.set("_entities_component", entities)
	selection_probe.queue_free()

	chunk_manager.set("_chunk_queue", queued_jobs)
	chunk_manager.set("_visible_chunk_keys", {"1:1": true})
	chunk_manager.set("_queued_chunk_keys", queued_keys)
	chunk_manager.call("_prune_queued_jobs", 1)
	var retained_jobs: Array = chunk_manager.get("_chunk_queue")
	var retained_keys: Dictionary = chunk_manager.get("_queued_chunk_keys")
	if retained_jobs.size() != 1 or str(retained_jobs[0].get("key", "")) != "1:1" or not retained_keys.has("1:1") or retained_keys.has("2:2"):
		_fail("The chunk worker queue did not discard jobs outside the camera/LOD request.")
		return
	chunk_manager.set("_chunk_queue", [])
	chunk_manager.set("_visible_chunk_keys", {})
	chunk_manager.set("_queued_chunk_keys", {})
	var chunk: Dictionary = CHUNK_BUILDER.build_chunk_arrays(terrain, 0, 0, 1)
	var vertices: PackedVector3Array = chunk.get("vertices", PackedVector3Array())
	var indices: PackedInt32Array = chunk.get("indices", PackedInt32Array())
	var water_vertices: PackedVector3Array = chunk.get("water_vertices", PackedVector3Array())
	var surface_data: PackedVector2Array = chunk.get("uvs_2", PackedVector2Array())
	var vertex_colors: PackedColorArray = chunk.get("colors", PackedColorArray())
	if chunk.is_empty() or vertices.size() < 4 or indices.size() < 6 or vertices.size() % 4 != 0:
		_fail("The terrain builder should produce quad terrain and edge faces for the fixture.")
		return
	if water_vertices.is_empty():
		_fail("River/lake bytes should produce water geometry.")
		return
	if surface_data.size() != vertices.size() or vertex_colors.size() != vertices.size():
		_fail("The terrain worker did not provide matching biome/moisture shader attributes.")
		return
	var found_water_influence := false
	for index in range(vertex_colors.size()):
		if vertex_colors[index].a > 0.0:
			found_water_influence = true
			break
	if not found_water_influence:
		_fail("River/lake proximity was not encoded on the terrain vertices.")
		return
	var known_time := Time.get_unix_time_from_datetime_string("2026-10-09T01:00:00Z")
	var parsed_date := float(map.call("_parse_http_date", "Fri, 09 Oct 2026 01:00:00 GMT"))
	if absf(parsed_date - known_time) > 1.0:
		_fail("Server HTTP Date header was not parsed correctly.")
		return

	weather.call("set_context", map.call("_weather_context"))
	var weather_a: Dictionary = weather.call("_sample_weather", 1791507600.0)
	var weather_b: Dictionary = weather.call("_sample_weather", 1791507600.0)
	if weather_a.get("key") != weather_b.get("key") or not is_equal_approx(float(weather_a.get("wind_x", -1)), float(weather_b.get("wind_x", -2))):
		_fail("Weather for the same world, seed, region and time was not deterministic.")
		return
	map.set("_zoom", 0.16)
	if int(map.call("_current_lod_step")) != 1:
		_fail("Close zoom should use full terrain detail.")
		return
	map.set("_zoom", 0.08)
	if int(map.call("_current_lod_step")) != 2:
		_fail("Medium zoom should use half-resolution terrain.")
		return
	map.set("_zoom", 0.04)
	if int(map.call("_current_lod_step")) != 4:
		_fail("Far zoom should use quarter-resolution terrain.")
		return
	map.set("_zoom", 0.16)
	map.call("_update_camera")

	var overnight := float(weather.call("_daylight_at_hour", 2.0))
	var dawn := float(weather.call("_daylight_at_hour", 6.25))
	var midday := float(weather.call("_daylight_at_hour", 12.0))
	var sunset := float(weather.call("_daylight_at_hour", 18.25))
	if overnight > 0.001 or not is_equal_approx(dawn, 0.5) or midday < 0.999 or not is_equal_approx(sunset, 0.5):
		_fail("WorldMap day/night timing differs from the shared village clock.")
		return
	weather.call("apply_day_night", 2.0, 0.0, 0.0)
	var night_sun_energy := float(weather.get("_sun").light_energy)
	var night_ambient_energy := float(weather.get("_environment").ambient_light_energy)
	weather.call("apply_day_night", 12.0, 0.0, 0.0)
	var day_sun_energy := float(weather.get("_sun").light_energy)
	if day_sun_energy <= night_sun_energy or float(weather.get("_environment").ambient_light_energy) <= night_ambient_energy:
		_fail("The authoritative day/night cycle did not change WorldMap lighting.")
		return
	weather.call("apply_day_night", 12.0, 1.0, 0.0)
	if float(weather.get("_sun").light_energy) >= day_sun_energy:
		_fail("Cloud cover did not reduce direct WorldMap sunlight.")
		return
	weather.call("apply_day_night", 2.0, 0.0, 0.5)
	if float(weather.get("_sun").light_energy) <= night_sun_energy:
		_fail("A storm lightning flash did not brighten the night scene.")
		return
	var camera_target: Vector3 = map.get("_camera_target")
	if not bool(entities.call("_is_world_point_visible", camera_target)):
		_fail("Entity culling hid a point at the camera target.")
		return
	if bool(entities.call("_is_world_point_visible", camera_target + Vector3(1000000, 0, 0))):
		_fail("Entity culling kept a far off-screen point visible.")
		return

	map.call("_update_visible_chunks", true)
	var chunk_nodes: Dictionary = chunk_manager.call("get_chunk_nodes")
	for _frame in range(120):
		if not chunk_nodes.is_empty():
			break
		await get_tree().process_frame
		chunk_nodes = chunk_manager.call("get_chunk_nodes")
	if chunk_nodes.is_empty():
		_fail("The worker did not build a visible terrain chunk.")
		return
	map.set("_zoom", 0.08)
	map.call("_update_camera")
	map.call("_update_visible_chunks", true)
	for _lod_frame in range(120):
		var lods_now: Dictionary = chunk_manager.call("get_chunk_lods")
		if lods_now.has("0:0") and int(lods_now["0:0"]) == 2:
			break
		await get_tree().process_frame
	var final_lods: Dictionary = chunk_manager.call("get_chunk_lods")
	if int(final_lods.get("0:0", 0)) != 2:
		_fail("Zoom change did not rebuild the chunk at medium LOD.")
		return
	map.set("_zoom", 0.16)
	map.call("_update_camera")
	map.call("_update_visible_chunks", true)

	weather.call("create_clouds")
	var clouds: Array = weather.get("_cloud_entries")
	if clouds.is_empty():
		_fail("Dynamic weather did not create its cloud layer.")
		return
	var first_cloud: Node3D = clouds[0]["node"]
	var elapsed_before := float(weather.get("_weather_elapsed"))
	weather.call("update_weather", 1.0)
	var cloud_position_before := first_cloud.position
	weather.call("update_weather", 1.0)
	if float(weather.get("_weather_elapsed")) < elapsed_before + 1.99:
		_fail("Weather simulation clock did not advance.")
		return
	if first_cloud.position.distance_to(cloud_position_before) < 0.01:
		_fail("Wind did not move the cloud model.")
		return

	var pine_ids: Array[String] = []
	var pine_asset_path := ""
	for candidate_index in range(64):
		var candidate_id := "smoke-pine-%d" % candidate_index
		var candidate_asset: Dictionary = VEGETATION_SCRIPT._voxel_nature_asset("pine", candidate_id)
		var candidate_path := str(candidate_asset.get("path", ""))
		if pine_asset_path.is_empty():
			pine_asset_path = candidate_path
		if candidate_path == pine_asset_path:
			pine_ids.append(candidate_id)
		if pine_ids.size() >= 2:
			break
	if pine_ids.size() < 2:
		_fail("Could not find two pines that share an instanced model.")
		return
	if not ResourceLoader.exists(pine_asset_path):
		pine_asset_path = "res://assets/3d/quaternius-stylized-nature/glTF/CommonTree_3.gltf"
	map.set("_decorations", [
		{"id": pine_ids[0], "kind": "pine", "x": -30.0, "y": -25.0},
		{"id": pine_ids[1], "kind": "pine", "x": 25.0, "y": 35.0},
		{"id": "broadleaf-1", "kind": "broadleaf", "x": -12.0, "y": 28.0},
		{"id": "rock-1", "kind": "rock", "x": 20.0, "y": -15.0},
		{"id": "bush-1", "kind": "bush", "x": 38.0, "y": 12.0}
	])
	map.call("_build_decorations", true)
	var decoration_batches: Dictionary = vegetation.get("_batches")
	if decoration_batches.is_empty():
		_fail("World nature should be grouped into repeated-asset batches.")
		return
	var pine_batch: Node3D
	for batch_key_variant in decoration_batches.keys():
		if str(batch_key_variant).begins_with(pine_asset_path + "|"):
			pine_batch = decoration_batches[batch_key_variant] as Node3D
			break
	if pine_batch == null:
		_fail("Pine vegetation batch was not found (expected %s, found %s)." % [pine_asset_path, str(decoration_batches.keys())])
		return
	var pine_multimeshes := pine_batch.find_children("*", "MultiMeshInstance3D", true, false)
	if pine_multimeshes.is_empty():
		_fail("Vegetation batch is not using MultiMeshInstance3D.")
		return
	for multimesh_node in pine_multimeshes:
		var multimesh_instance := multimesh_node as MultiMeshInstance3D
		if multimesh_instance.multimesh == null or multimesh_instance.multimesh.instance_count < 2:
			_fail("Repeated pines were not combined into the same instanced mesh (count %d)." % (multimesh_instance.multimesh.instance_count if multimesh_instance.multimesh != null else -1))
			return

	var knight_scene := load("res://assets/3d/kaykit-adventurers/Knight.glb") as PackedScene
	if knight_scene == null:
		_fail("WorldMap Knight model could not be loaded.")
		return
	var knight := knight_scene.instantiate()
	entities.call("_play_first_animation", knight, "Running_A")
	var animation_players := knight.find_children("*", "AnimationPlayer", true, false)
	if animation_players.is_empty() or str((animation_players[0] as AnimationPlayer).current_animation) != "Running_A":
		_fail("The map unit did not start the Running_A animation.")
		knight.free()
		return
	knight.free()

	print("WorldMap smoke OK: EWM3 decoding, chunk worker/LOD, touch tap/pan/pinch separation, culling, authoritative day/night, deterministic moving clouds, instanced vegetation and Knight animation.")
	chunk_manager.call("stop_worker")
	map.queue_free()
	await get_tree().process_frame
	get_tree().quit()

func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)

func _make_fixture() -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(44)
	bytes[0] = 69; bytes[1] = 87; bytes[2] = 77; bytes[3] = 51
	_write_u32(bytes, 4, 2); _write_u32(bytes, 8, 2)
	_write_u32(bytes, 12, 200); _write_u32(bytes, 16, 200); _write_u32(bytes, 20, 1337)
	# biome, height, river flow, lake mask and moisture arrays (four bytes each).
	bytes[24] = 0; bytes[25] = 0; bytes[26] = 3; bytes[27] = 1
	bytes[28] = 10; bytes[29] = 12; bytes[30] = 8; bytes[31] = 6
	bytes[32] = 0; bytes[33] = 80; bytes[34] = 100; bytes[35] = 0
	bytes[36] = 1; bytes[37] = 0; bytes[38] = 1; bytes[39] = 0
	bytes[40] = 120; bytes[41] = 160; bytes[42] = 200; bytes[43] = 90
	return bytes

func _write_u32(bytes: PackedByteArray, offset: int, value: int) -> void:
	bytes[offset] = value & 255
	bytes[offset + 1] = (value >> 8) & 255
	bytes[offset + 2] = (value >> 16) & 255
	bytes[offset + 3] = (value >> 24) & 255

func _write_u16(bytes: PackedByteArray, offset: int, value: int) -> void:
	bytes[offset] = value & 255
	bytes[offset + 1] = (value >> 8) & 255

func _make_ewc1_fixture(terrain: Dictionary) -> PackedByteArray:
	var bytes := PackedByteArray()
	var cols := int(terrain.get("cols", 0))
	var rows := int(terrain.get("rows", 0))
	var count := cols * rows
	bytes.resize(52 + count * 5)
	bytes[0] = 69; bytes[1] = 87; bytes[2] = 67; bytes[3] = 49
	_write_u16(bytes, 4, 1)
	bytes[6] = 4; bytes[7] = 5
	_write_u32(bytes, 8, 0); _write_u32(bytes, 12, 0)
	_write_u32(bytes, 16, cols); _write_u32(bytes, 20, rows)
	_write_u32(bytes, 24, int(terrain.get("width", 0))); _write_u32(bytes, 28, int(terrain.get("height", 0)))
	_write_u32(bytes, 32, int(terrain.get("seed", 0)))
	_write_u32(bytes, 36, 0); _write_u32(bytes, 40, 0)
	_write_u16(bytes, 44, 0); _write_u16(bytes, 46, 0)
	_write_u16(bytes, 48, cols); _write_u16(bytes, 50, rows)
	var offset := 52
	for layer_name in ["cells", "heights", "river_flow", "lake_mask", "moisture"]:
		var layer: PackedByteArray = terrain.get(layer_name, PackedByteArray())
		for value in layer:
			bytes[offset] = value
			offset += 1
	return bytes
