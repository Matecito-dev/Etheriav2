extends Node

const TIER_RESOLVER := preload("res://features/buildings/building_tier_resolver.gd")
const BUILDING_RENDERER := preload("res://features/buildings/village_building_renderer.gd")
const ROUTE_PLANNER := preload("res://features/village/npcs/village_npc_route_planner.gd")
const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	for tier_case in [[1, 1], [5, 1], [6, 2], [10, 2], [11, 3], [16, 4], [21, 5], [99, 5]]:
		if TIER_RESOLVER.resolve_level(int(tier_case[0])) != int(tier_case[1]):
			push_error("Building tier resolution failed at level %d." % int(tier_case[0]))
			get_tree().quit(1)
			return
	if TIER_RESOLVER.resolve_state(1, {"targetLevel": 2}) != "UPGRADING" or TIER_RESOLVER.resolve_state(0, {"targetLevel": 1, "kind": "BUILD"}) != "UNDER_CONSTRUCTION" or TIER_RESOLVER.resolve_state(0) != "UNBUILT" or TIER_RESOLVER.resolve_state(0, {}, {"status": "AVAILABLE"}) != "AVAILABLE" or TIER_RESOLVER.resolve_state(0, {}, {"status": "BLOCKED"}) != "BLOCKED":
		push_error("Building state resolution does not preserve server queue semantics.")
		get_tree().quit(1)
		return
	var layout: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/layout/default_layout.json"))
	if not layout is Dictionary:
		push_error("Default village layout could not be parsed.")
		get_tree().quit(1)
		return
	for wall_asset in [VOXEL_ASSETS.wall_straight(), VOXEL_ASSETS.wall_gate()]:
		if not str(wall_asset).begins_with(VOXEL_ASSETS.QUATERNIUS_VILLAGE_ROOT) or not ResourceLoader.exists(str(wall_asset)):
			push_error("The village perimeter should use the imported textured Quaternius wall and gate: " + str(wall_asset))
			get_tree().quit(1)
			return
	var legacy_published_layout := {
		"modelSelectionsByLevel": {"2:10": {"1": {"assetId": "village-legacy-hash", "url": "/assets/village/kaykit-medieval-hex/gltf/buildings/blue/building_barracks_blue.gltf"}}},
		"modelSelectionsByRaceAndLevel": {"ORC": {"2:10": {"1": {"assetId": "village-legacy-hash", "url": "/assets/village/kaykit-medieval-hex/gltf/buildings/yellow/building_barracks_yellow.gltf"}}}}
	}
	var migrated_legacy_model := BUILDING_RENDERER.resolve_for_layout(legacy_published_layout, "BARRACKS", "ORC", 1, "2:10")
	if migrated_legacy_model != VOXEL_ASSETS.building_model("BARRACKS", "ORC", 1):
		push_error("Unresolvable published KayKit overrides should fall back to the new requested-pack village models.")
		get_tree().quit(1)
		return
	var route_test_city := {"buildings": [{"type": "TOWN_HALL", "positionX": 10, "positionY": 10, "level": 1}]}
	var crossing_route: Array[Vector2] = [Vector2(-14.0, 0.0), Vector2(14.0, 0.0)]
	var planned_route: PackedVector2Array = ROUTE_PLANNER.plan(layout, route_test_city, 42.64, 26.9, crossing_route)
	var detoured := false
	for point in planned_route:
		if absf(point.y) > 4.5:
			detoured = true
	if planned_route.size() < 4 or not detoured or not ROUTE_PLANNER.city_route_is_clear(planned_route, layout, route_test_city, 42.64, 26.9):
		push_error("The NPC route planner must detour around a building and keep the closed patrol loop inside the wall.")
		get_tree().quit(1)
		return
	var availability_quarry_anchor: Dictionary = layout.get("anchors", {}).get("2:2", {})
	var quarry_center := Vector2((float(availability_quarry_anchor.get("x", 0.8)) - 0.5) * 42.64, (float(availability_quarry_anchor.get("y", 0.25)) - 0.5) * 26.9)
	var ghost_city := {
		"buildings": [],
		"buildingAvailability": [
			{"type": "QUARRY", "status": "AVAILABLE"},
			{"type": "LUMBER_MILL", "status": "BLOCKED"}
		]
	}
	var ghost_crossing := PackedVector2Array([Vector2(quarry_center.x - 2.2, quarry_center.y), Vector2(quarry_center.x, quarry_center.y + 2.2)])
	if ROUTE_PLANNER.city_route_is_clear(ghost_crossing, layout, ghost_city, 42.64, 26.9):
		push_error("NPC collision checks must include the visible ghost model for an available, unbuilt building.")
		get_tree().quit(1)
		return
	var ghost_safe_route: PackedVector2Array = ROUTE_PLANNER.plan(layout, ghost_city, 42.64, 26.9, [ghost_crossing[0], ghost_crossing[1]])
	if ghost_safe_route.size() < 4 or not ROUTE_PLANNER.city_route_is_clear(ghost_safe_route, layout, ghost_city, 42.64, 26.9):
		push_error("NPCs must route around available/blocked unbuilt building markers without crossing them. points=%d route=%s" % [ghost_safe_route.size(), str(ghost_safe_route)])
		get_tree().quit(1)
		return
	var scene := load("res://features/village/village_view.tscn") as PackedScene
	if scene == null:
		push_error("Village scene could not be loaded.")
		get_tree().quit(1)
		return
	var specs := [
		["TOWN_HALL", 10, 10], ["BARRACKS", 2, 10], ["FARM", 10, 2], ["QUARRY", 2, 2],
		["GOLD_MINE", 18, 2], ["STABLE", 16, 10], ["ALLIANCE_CENTER", 2, 18], ["LIBRARY", 10, 18],
		["STORAGE", 18, 18], ["LUMBER_MILL", 2, 6], ["MARKET", 16, 14], ["TOWER", 22, 10]
	]
	for race in ["HUMAN", "ELF", "ORC", "DWARF"]:
		for spec in specs:
			for visual_tier in [1, 3, 5]:
				var default_model: String = VOXEL_ASSETS.building_model(str(spec[0]), race, visual_tier)
				var from_supported_pack := default_model.begins_with(VOXEL_ASSETS.KAYKIT_BUILDINGS_ROOT) or default_model.begins_with(VOXEL_ASSETS.FELIX_ROOT) or default_model.begins_with(VOXEL_ASSETS.VOX_ROOT + "dhil/") or default_model.begins_with(VOXEL_ASSETS.VOX_ROOT + "padadu/") or default_model.begins_with(VOXEL_ASSETS.QUATERNIUS_MEDIEVAL_ROOT) or default_model.begins_with(VOXEL_ASSETS.QUATERNIUS_NATURE_ROOT) or default_model.begins_with(VOXEL_ASSETS.QUATERNIUS_VILLAGE_ROOT)
				var has_faction_variant := default_model.begins_with(VOXEL_ASSETS.KAYKIT_BUILDINGS_ROOT) and VOXEL_ASSETS.is_race_painted_model(default_model)
				if not from_supported_pack or (default_model.begins_with(VOXEL_ASSETS.KAYKIT_BUILDINGS_ROOT) and not has_faction_variant) or not ResourceLoader.exists(default_model):
					push_error("The default %s model for %s must resolve from an imported asset pack with the correct race palette: %s" % [str(spec[0]), race, default_model])
					get_tree().quit(1)
					return
		var buildings: Array = []
		for spec in specs:
			buildings.append({"id": "smoke-" + str(spec[0]), "type": spec[0], "positionX": spec[1], "positionY": spec[2], "level": 1})
		var village := scene.instantiate()
		var city_snapshot := {
			"id": "smoke-city-" + race,
			"race": race,
			"buildings": buildings,
			"buildQueues": [{"id": "smoke-build-queue", "buildingId": "smoke-GOLD_MINE", "buildingType": "GOLD_MINE", "targetLevel": 2, "isComplete": false}],
			"resources": {}
		}
		village.call("setup", city_snapshot, layout)
		add_child(village)
		await get_tree().process_frame
		await get_tree().process_frame
		if village.get_node_or_null("TerrainRoot/TerrainComponent/Superficie voxel · césped") == null or village.get_node_or_null("TerrainRoot/TerrainComponent/Bloques voxel · caras y estratos") == null:
			push_error("Voxel village terrain surface or side geometry was not constructed for " + race)
			get_tree().quit(1)
			return
		for component_path in ["CameraRoot/Cámara de aldea", "BackgroundRoot/LandscapeComponent", "DecorationsRoot/DecorationsComponent", "LampsRoot/LampsComponent", "NPCRoot/NPCComponent", "WallsRoot/WallsComponent", "RoadsRoot/RoadsComponent", "BuildingsRoot/BuildingRenderer"]:
			if village.get_node_or_null(component_path) == null:
				push_error("Village scene component did not mount: " + component_path)
				get_tree().quit(1)
				return
		var authored_decorations := village.find_children("Decoración ·*", "Node3D", true, false)
		if authored_decorations.size() < 3:
			push_error("The published village composition should render its saved vegetation and garden assets.")
			get_tree().quit(1)
			return
		for decoration_value in authored_decorations:
			var decoration := decoration_value as Node3D
			if decoration == null or not decoration.visible or decoration.get_child_count() == 0 or not decoration.get_child(0).has_meta("etheria_asset_instance"):
				push_error("Each saved village decoration should render its bundled 3D asset.")
				get_tree().quit(1)
				return
		var camera := village.get_node("CameraRoot/Cámara de aldea") as Camera3D
		if camera == null or not camera.has_method("set_zoom_factor") or not camera.has_method("pan_screen_delta") or not camera.has_method("terrain_extent_multiplier"):
			push_error("The village camera scene does not own its zoom, pan and terrain framing behavior.")
			get_tree().quit(1)
			return
		var initial_zoom := float(camera.call("get_zoom_factor"))
		if initial_zoom < 0.90 or initial_zoom > 1.0:
			push_error("The portrait village should start framed to show the full authored city.")
			get_tree().quit(1)
			return
		var landscape := village.get_node("BackgroundRoot/LandscapeComponent") as Node3D
		var tree_instances := 0
		if landscape == null or landscape.get_child_count() == 0:
			push_error("The outer village landscape should use the bundled standalone 3D tree assets.")
			get_tree().quit(1)
			return
		if not landscape.has_method("get_generated_instance_transforms"):
			push_error("The village landscape should expose its deterministic source placements for diagnostics.")
			get_tree().quit(1)
			return
		var source_transforms: Dictionary = landscape.call("get_generated_instance_transforms")
		var counted_landscape_assets: Dictionary = {}
		for tree_batch in landscape.get_children():
			if not str(tree_batch.name).contains("CommonTree_") or not tree_batch is MultiMeshInstance3D:
				push_error("The outer village landscape should not render floating hill chunks: " + str(tree_batch.name))
				get_tree().quit(1)
				return
			var tree_mesh := (tree_batch as MultiMeshInstance3D).multimesh
			if tree_mesh == null:
				push_error("A village landscape tree batch has no MultiMesh resource.")
				get_tree().quit(1)
				return
			var source_asset_path := str(tree_batch.get_meta("sourceAssetPath", ""))
			var batch_transforms: Array = source_transforms.get(source_asset_path, [])
			if not source_asset_path.begins_with(VOXEL_ASSETS.QUATERNIUS_NATURE_ROOT) or not source_transforms.has(source_asset_path):
				push_error("A landscape batch must use textured Quaternius nature and retain its stable source asset identity: " + str(tree_batch.name))
				get_tree().quit(1)
				return
			if batch_transforms.size() != tree_mesh.instance_count:
				push_error("The landscape source placement count does not match rendered tree mesh part %s." % str(tree_batch.name))
				get_tree().quit(1)
				return
			if not counted_landscape_assets.has(source_asset_path):
				tree_instances += batch_transforms.size()
				counted_landscape_assets[source_asset_path] = true
			var source_mesh_index := int(tree_batch.get_meta("sourceMeshIndex", -1))
			var source_mesh_count := int(tree_batch.get_meta("sourceMeshCount", 0))
			if source_mesh_index < 0 or source_mesh_index >= source_mesh_count or source_mesh_count < 1:
				push_error("A landscape batch must retain valid source mesh part metadata: " + str(tree_batch.name))
				get_tree().quit(1)
				return
			for tree_variant in batch_transforms:
				var tree_transform: Transform3D = tree_variant
				var tree_scale := tree_transform.basis.get_scale()
				if tree_scale.x < 0.9 or tree_scale.x > 1.6:
					push_error("A standalone landscape tree is outside the intended scale range: %s (%s)." % [str(tree_batch.name), str(tree_scale)])
					get_tree().quit(1)
					return
				if absf(tree_transform.origin.x) < 42.64 * 0.5 + 4.0 and absf(tree_transform.origin.z) < 26.9 * 0.5 + 4.0:
					push_error("A standalone landscape tree intrudes into the playable village area: %s (%s)." % [str(tree_batch.name), str(tree_transform.origin)])
					get_tree().quit(1)
					return
		if tree_instances < 12 or tree_instances > 24:
			push_error("The village outskirts should have a sparse, stable tree ring; found %d instances." % tree_instances)
			get_tree().quit(1)
			return
		camera.call("set_zoom_factor", 0.8)
		var camera_before_mouse_pan: Vector3 = camera.position
		var mouse_press := InputEventMouseButton.new()
		mouse_press.button_index = MOUSE_BUTTON_LEFT
		mouse_press.pressed = true
		mouse_press.position = Vector2(90.0, 90.0)
		village.call("_unhandled_input", mouse_press)
		var mouse_motion := InputEventMouseMotion.new()
		mouse_motion.position = Vector2(145.0, 118.0)
		mouse_motion.relative = Vector2(55.0, 28.0)
		village.call("_unhandled_input", mouse_motion)
		var mouse_release := InputEventMouseButton.new()
		mouse_release.button_index = MOUSE_BUTTON_LEFT
		mouse_release.pressed = false
		mouse_release.position = mouse_motion.position
		village.call("_unhandled_input", mouse_release)
		if camera.position.distance_to(camera_before_mouse_pan) < 0.1:
			push_error("Dragging with the mouse must pan the village camera.")
			get_tree().quit(1)
			return
		camera.call("recenter")
		camera.call("set_zoom_factor", 0.8)
		var camera_before_touch_pan: Vector3 = camera.position
		var touch_start := InputEventScreenTouch.new()
		touch_start.index = 0
		touch_start.pressed = true
		touch_start.position = Vector2(80.0, 100.0)
		village.call("_unhandled_input", touch_start)
		var touch_drag := InputEventScreenDrag.new()
		touch_drag.index = 0
		touch_drag.position = Vector2(128.0, 124.0)
		touch_drag.relative = Vector2(48.0, 24.0)
		village.call("_unhandled_input", touch_drag)
		var touch_release := InputEventScreenTouch.new()
		touch_release.index = 0
		touch_release.pressed = false
		touch_release.position = touch_drag.position
		village.call("_unhandled_input", touch_release)
		if camera.position.distance_to(camera_before_touch_pan) < 0.1:
			push_error("Dragging with one finger must pan the village camera.")
			get_tree().quit(1)
			return
		var zoom_before_pinch := float(camera.call("get_zoom_factor"))
		var pinch_first := InputEventScreenTouch.new()
		pinch_first.index = 1
		pinch_first.pressed = true
		pinch_first.position = Vector2(100.0, 100.0)
		village.call("_unhandled_input", pinch_first)
		var pinch_second := InputEventScreenTouch.new()
		pinch_second.index = 2
		pinch_second.pressed = true
		pinch_second.position = Vector2(200.0, 100.0)
		village.call("_unhandled_input", pinch_second)
		var pinch_drag := InputEventScreenDrag.new()
		pinch_drag.index = 2
		pinch_drag.position = Vector2(225.0, 100.0)
		pinch_drag.relative = Vector2(25.0, 0.0)
		village.call("_unhandled_input", pinch_drag)
		if is_equal_approx(float(camera.call("get_zoom_factor")), zoom_before_pinch):
			push_error("A two-finger pinch must update the village camera zoom.")
			get_tree().quit(1)
			return
		var pinch_release_second := InputEventScreenTouch.new()
		pinch_release_second.index = 2
		pinch_release_second.pressed = false
		pinch_release_second.position = pinch_drag.position
		village.call("_unhandled_input", pinch_release_second)
		var pinch_release_first := InputEventScreenTouch.new()
		pinch_release_first.index = 1
		pinch_release_first.pressed = false
		pinch_release_first.position = pinch_first.position
		village.call("_unhandled_input", pinch_release_first)
		if not village.get("_selected_building_identity").is_empty():
			push_error("Ending a pinch must not become an accidental building selection.")
			get_tree().quit(1)
			return
		camera.call("recenter")
		camera.call("set_zoom_factor", 0.1)
		if not is_equal_approx(float(camera.call("get_zoom_factor")), 0.58):
			push_error("The village camera did not clamp zoom to its supported range.")
			get_tree().quit(1)
			return
		camera.call("pan_screen_delta", Vector2(100000.0, -100000.0))
		if absf(camera.position.x) > 21.33:
			push_error("The village camera can pan beyond the playable terrain bounds.")
			get_tree().quit(1)
			return
		var rendered_buildings := village.find_children("Edificio ·*", "Node3D", true, false).size()
		if rendered_buildings != buildings.size():
			push_error("Expected %d buildings for %s, found %d." % [buildings.size(), race, rendered_buildings])
			get_tree().quit(1)
			return
		var gold_mine_holder := village.find_child("Edificio · Mina de oro", true, false) as Node3D
		var quarry_holder := village.find_child("Edificio · Cantera", true, false) as Node3D
		if gold_mine_holder == null or quarry_holder == null or gold_mine_holder.find_child("Mineral de oro", true, false) == null or quarry_holder.find_child("Piedra de cantera · Quaternius", true, false) == null:
			push_error("Mine and quarry should render the accurate shared mine model with their separate gold/stone worksite details.")
			get_tree().quit(1)
			return
		if quarry_holder.find_child("Mineral de oro", true, false) != null:
			push_error("The quarry should not render gold deposits.")
			get_tree().quit(1)
			return
		var layout_overlaps: PackedStringArray = village.call("editor_validate_building_spacing")
		if not layout_overlaps.is_empty():
			push_error("The shared village layout overlaps visible buildings for %s: %s" % [race, "; ".join(layout_overlaps)])
			get_tree().quit(1)
			return
		if race == "ORC":
			var high_city := city_snapshot.duplicate(true)
			var high_buildings: Array = high_city.get("buildings", [])
			for high_building in high_buildings:
				if high_building is Dictionary:
					high_building["level"] = 21
			high_city["buildings"] = high_buildings
			village.call("refresh_city_snapshot", high_city)
			await get_tree().process_frame
			await get_tree().physics_frame
			for holder_value in village.find_children("Edificio ·*", "Node3D", true, false):
				var holder := holder_value as Node3D
				var editor_data: Dictionary = holder.get_meta("editor_object", {})
				if int(editor_data.get("tier", 0)) != 5 or not is_equal_approx(float(editor_data.get("tierScale", 1.0)), BUILDING_RENDERER.tier_visual_scale(5)):
					push_error("Every high-level Orc building should grow with its visual tier: %s" % str(holder.name))
					get_tree().quit(1)
					return
			var high_tier_overlaps: PackedStringArray = village.call("editor_validate_building_spacing")
			if not high_tier_overlaps.is_empty():
				push_error("The shared village layout must keep tier-five Orc buildings apart: %s" % "; ".join(high_tier_overlaps))
				get_tree().quit(1)
				return
			village.call("refresh_city_snapshot", city_snapshot)
			await get_tree().process_frame
			await get_tree().physics_frame
		for holder in village.find_children("Edificio ·*", "Node3D", true, false):
			var visual_root := holder.get_node_or_null("VisualRoot") as Node3D
			var loaded_model := false
			if visual_root != null:
				for child in visual_root.get_children():
					if child.has_meta("etheria_asset_instance"):
						loaded_model = true
						break
			if not loaded_model:
				push_error("A %s building rendered a fallback instead of its imported asset." % race)
				get_tree().quit(1)
				return
		var mine_anchor: Dictionary = layout.get("anchors", {}).get("18:2", {})
		var quarry_anchor: Dictionary = layout.get("anchors", {}).get("2:2", {})
		var ore_building_gap := absf(float(mine_anchor.get("x", 0.0)) - float(quarry_anchor.get("x", 0.0))) * 42.64
		if ore_building_gap < 12.0:
			push_error("The gold mine and quarry are too close together: %.2f world units." % ore_building_gap)
			get_tree().quit(1)
			return
		var wall_data: Dictionary = layout.get("wall", {}) if layout.get("wall", {}) is Dictionary else {}
		var wall_clearance_x := float(wall_data.get("clearanceX", 1.4))
		var wall_clearance_z := float(wall_data.get("clearanceZ", 1.3))
		var wall_width := clampf(float(wall_data.get("width", 42.64 * 0.78)), 8.0, 42.64 - wall_clearance_x * 2.0)
		var wall_depth := clampf(float(wall_data.get("depth", 26.9 * 0.78)), 6.0, 26.9 - wall_clearance_z * 2.0)
		var wall_checked_resources: Array = [["GOLD_MINE", "Edificio · Mina de oro"], ["QUARRY", "Edificio · Cantera"]] if bool(wall_data.get("enabled", true)) else []
		for resource_spec in wall_checked_resources:
			var resource_holder := village.find_child(str(resource_spec[1]), true, false) as Node3D
			var resource_visual := resource_holder.get_node_or_null("VisualRoot") as Node3D if resource_holder != null else null
			var resource_bounds: AABB = village.call("_collect_visual_bounds", resource_visual, resource_holder.global_transform) if resource_visual != null else AABB()
			var wall_center_x := (float(wall_data.get("x", 0.5)) - 0.5) * 42.64
			var wall_center_z := (float(wall_data.get("z", 0.5)) - 0.5) * 26.9
			var wall_rotation := float(wall_data.get("rotation", 0.0))
			if absf(wall_rotation) < 0.001 and (resource_bounds.position.x < wall_center_x - wall_width * 0.5 - 0.05 or resource_bounds.end.x > wall_center_x + wall_width * 0.5 + 0.05 or resource_bounds.position.z < wall_center_z - wall_depth * 0.5 - 0.05 or resource_bounds.end.z > wall_center_z + wall_depth * 0.5 + 0.05):
				push_error("The %s footprint %s crosses wall x=[%.2f,%.2f], z=[%.2f,%.2f] for %s." % [str(resource_spec[0]), str(resource_bounds), wall_center_x - wall_width * 0.5, wall_center_x + wall_width * 0.5, wall_center_z - wall_depth * 0.5, wall_center_z + wall_depth * 0.5, race])
				get_tree().quit(1)
				return
		for holder in village.find_children("Edificio ·*", "Node3D", true, false):
			var body := holder.get_node_or_null("SelectionArea") as StaticBody3D
			var visual_root := holder.get_node_or_null("VisualRoot") as Node3D
			if body == null or visual_root == null:
				continue
			var always_visible_label := holder.get_node_or_null("Nombre siempre visible") as Label3D
			if always_visible_label == null or not always_visible_label.no_depth_test or always_visible_label.font_size < 30 or always_visible_label.pixel_size < 0.013:
				push_error("Every building should keep a readable label above scene geometry: %s label=%s pixel_size=%s no_depth_test=%s." % [str(holder.name), str(always_visible_label), str(always_visible_label.pixel_size if always_visible_label != null else -1.0), str(always_visible_label.no_depth_test if always_visible_label != null else false)])
				get_tree().quit(1)
				return
			var bounds: AABB = village.call("_collect_visual_bounds", visual_root, holder.global_transform)
			var expected: Dictionary = body.get_meta("building_data", {})
			var projected_bounds: Rect2 = village.call("_project_world_bounds", bounds)
			var selected_correct_building := false
			for sample_y in [0.25, 0.5, 0.75]:
				for sample_x in [0.25, 0.5, 0.75]:
					var sample_point := projected_bounds.position + projected_bounds.size * Vector2(sample_x, sample_y)
					var picked := village.call("_pick_visible_building_at", sample_point) as StaticBody3D
					var actual: Dictionary = picked.get_meta("building_data", {}) if picked != null else {}
					if not actual.is_empty() and str(actual.get("type", "")) == str(expected.get("type", "")):
						selected_correct_building = true
						break
				if selected_correct_building:
					break
			if not selected_correct_building:
				push_error("The visible footprint of %s could not be selected without resolving to another building for %s." % [str(expected.get("type", "")), race])
				get_tree().quit(1)
				return
		# Exercise the projected-bounds fallback directly. Disable only gameplay
		# building collision layers, leaving terrain and the visible models intact.
		var saved_collision_layers: Array[Dictionary] = []
		for body_value in village.find_children("*", "StaticBody3D", true, false):
			var building_body := body_value as StaticBody3D
			if building_body == null or not building_body.has_meta("building_data"):
				continue
			saved_collision_layers.append({"body": building_body, "layer": building_body.collision_layer})
			building_body.collision_layer = 0
		for resource_type in ["GOLD_MINE", "QUARRY"]:
			var resource_name := "Edificio · Mina de oro" if resource_type == "GOLD_MINE" else "Edificio · Cantera"
			var resource_holder := village.find_child(resource_name, true, false) as Node3D
			var resource_visual := resource_holder.get_node_or_null("VisualRoot") as Node3D if resource_holder != null else null
			var resource_bounds: AABB = village.call("_collect_visual_bounds", resource_visual, resource_holder.global_transform) if resource_visual != null else AABB()
			var fallback_point := camera.unproject_position(resource_bounds.get_center()) if resource_bounds.size != Vector3.ZERO else Vector2.ZERO
			var fallback_pick := village.call("_pick_visible_building_at", fallback_point) as StaticBody3D
			var fallback_data: Dictionary = fallback_pick.get_meta("building_data", {}) if fallback_pick != null else {}
			if str(fallback_data.get("type", "")) != resource_type:
				for saved in saved_collision_layers:
					(saved.body as StaticBody3D).collision_layer = int(saved.layer)
				push_error("Projected fallback resolved %s to %s for %s." % [resource_type, str(fallback_data.get("type", "none")), race])
				get_tree().quit(1)
				return
		for saved in saved_collision_layers:
			(saved.body as StaticBody3D).collision_layer = int(saved.layer)
		var selection_bodies := village.find_children("*", "StaticBody3D", true, false).filter(func(body: Node) -> bool: return body.has_meta("building_data"))
		if selection_bodies.size() != buildings.size():
			push_error("Expected one gameplay building collider per building for " + race)
			get_tree().quit(1)
			return
		var mine_holder := village.find_child("Edificio · Mina de oro", true, false) as Node3D
		var mine_body := mine_holder.get_node_or_null("SelectionArea") as StaticBody3D if mine_holder != null else null
		var mine_state: Dictionary = mine_body.get_meta("building_data", {}) if mine_body != null else {}
		if mine_holder == null or mine_holder.get_node_or_null("Andamios · mejora en curso") == null or mine_holder.get_node_or_null("Estado de mejora") == null or not mine_state.get("buildQueue", {}) is Dictionary:
			push_error("An active server upgrade must render scaffolding, status, and queue data on the real mine for " + race)
			get_tree().quit(1)
			return
		village.call("set_selected_building", mine_state)
		var selection_indicator := village.find_child("Indicador de selección de edificio", true, false) as MeshInstance3D
		if selection_indicator == null or not selection_indicator.visible:
			push_error("Selecting a building must show its world-space selection indicator for " + race)
			get_tree().quit(1)
			return
		var expected_town_hall := VOXEL_ASSETS.building_model("TOWN_HALL", race, 1)
		if not expected_town_hall.begins_with(VOXEL_ASSETS.KAYKIT_BUILDINGS_ROOT) or not VOXEL_ASSETS.is_race_painted_model(expected_town_hall) or not ResourceLoader.exists(expected_town_hall):
			push_error("The Town Hall must use the selected complete, faction-painted castle for %s: %s" % [race, expected_town_hall])
			get_tree().quit(1)
			return
		var town_hall_holder := village.find_child("Edificio · Ayuntamiento", true, false) as Node3D
		var town_hall_visual := town_hall_holder.get_node_or_null("VisualRoot") as Node3D if town_hall_holder != null else null
		var town_hall_has_asset := false
		if town_hall_visual != null:
			for child in town_hall_visual.get_children():
				if child.has_meta("etheria_asset_instance"):
					town_hall_has_asset = true
					break
		if not town_hall_has_asset:
			push_error("The Town Hall should render its selected complete castle model for " + race)
			get_tree().quit(1)
			return
		var village_roads := village.find_children("Camino ·*", "Node3D", true, false)
		if village_roads.size() != 0:
			push_error("The default village should start without roads so the player can place them manually for " + race)
			get_tree().quit(1)
			return
		if village.get_node_or_null("RoadsRoot/RoadsComponent") == null:
			push_error("The village road scene component was not mounted for " + race)
			get_tree().quit(1)
			return
		if race == "ORC":
			var orc_town_hall := str(village.call("_resolve_building_path", "TOWN_HALL", race, 1, "10:10"))
			if orc_town_hall != expected_town_hall or not VOXEL_ASSETS.is_orc_yellow_model(orc_town_hall):
				push_error("The Orc Town Hall should use the exact yellow castle variant: " + orc_town_hall)
				get_tree().quit(1)
				return
			var orc_barracks := str(village.call("_resolve_building_path", "BARRACKS", race, 2, "2:10"))
			if not VOXEL_ASSETS.is_orc_yellow_model(orc_barracks):
				push_error("The Orc Barracks should use its yellow texture/model variant: " + orc_barracks)
				get_tree().quit(1)
				return
		if village.get_node_or_null("NPCRoot/NPCComponent") == null:
			push_error("The village NPC component was not mounted.")
			get_tree().quit(1)
			return
		var npc_component := village.get_node("NPCRoot/NPCComponent")
		var npc_walkers: Array[Node3D] = []
		for candidate in village.find_children("*", "Node3D", true, false):
			var walker := candidate as Node3D
			if walker != null and walker.name.begins_with("Guardia "):
				npc_walkers.append(walker)
		if npc_walkers.size() != 5:
			push_error("The default village patrol should show five animated guards, found %d." % npc_walkers.size())
			get_tree().quit(1)
			return
		for walker in npc_walkers:
			if not walker.visible:
				push_error("A guard in the patrol was hidden instead of following the safe village route.")
				get_tree().quit(1)
				return
			var guard_asset_path := str(walker.get_meta("guard_asset_path", ""))
			var animation_players := walker.find_children("*", "AnimationPlayer", true, false)
			var expected_guard_asset := VOXEL_ASSETS.patrol_character_model(race)
			if guard_asset_path != expected_guard_asset or not ResourceLoader.exists(expected_guard_asset) or animation_players.size() != 1:
				push_error("The village patrol must load its race-specific CC0 3D character model: " + expected_guard_asset)
				get_tree().quit(1)
				return
			var animation_player := animation_players[0] as AnimationPlayer
			if animation_player == null or not animation_player.has_animation("Walking_A") or animation_player.current_animation != "Walking_A":
				push_error("The race-specific village character must actively play its imported Walking_A animation.")
				get_tree().quit(1)
				return
			var animation_position_before := animation_player.current_animation_position
			animation_player.advance(0.25)
			if animation_player.current_animation_position <= animation_position_before:
				push_error("The imported character walk cycle did not advance.")
				get_tree().quit(1)
				return
		var guard_model := npc_walkers[0]
		var guard_positions_before: Array[Vector3] = []
		for walker in npc_walkers:
			guard_positions_before.append(walker.position)
		npc_component.call("_process", 0.5)
		for walker_index in range(npc_walkers.size()):
			var moved_distance := Vector2(npc_walkers[walker_index].position.x - guard_positions_before[walker_index].x, npc_walkers[walker_index].position.z - guard_positions_before[walker_index].z).length()
			if moved_distance < 0.2:
				push_error("Every guard in the patrol must move along its route.")
				get_tree().quit(1)
				return
		var npc_route_3d: Array = npc_component.get("_walk_route")
		var npc_route_2d := PackedVector2Array()
		for waypoint in npc_route_3d:
			if waypoint is Vector3:
				npc_route_2d.append(Vector2(waypoint.x, waypoint.z))
		if guard_model == null or not guard_model.visible or npc_route_2d.size() < 2 or not ROUTE_PLANNER.city_route_is_clear(npc_route_2d, layout, city_snapshot, 42.64, 26.9):
			push_error("A race-specific 3D guard must follow a safe route that avoids this city's buildings and walls: " + race)
			get_tree().quit(1)
			return
		if race == "HUMAN":
			var edited_route_layout: Dictionary = layout.duplicate(true)
			var edited_route_data: Dictionary = edited_route_layout.get("editor", {}).duplicate(true)
			edited_route_data["walkerRoute"] = [
				{"x": 0.25, "z": 0.16}, {"x": 0.75, "z": 0.16},
				{"x": 0.75, "z": 0.20}, {"x": 0.25, "z": 0.20}
			]
			edited_route_layout["editor"] = edited_route_data
			village.set("_layout", edited_route_layout)
			village.emit_signal("editor_drag_finished")
			var editor_updated_route_3d: Array = npc_component.get("_walk_route")
			var editor_updated_route_2d := PackedVector2Array()
			for waypoint in editor_updated_route_3d:
				if waypoint is Vector3:
					editor_updated_route_2d.append(Vector2(waypoint.x, waypoint.z))
			if editor_updated_route_2d.size() < 2 or editor_updated_route_2d[0].distance_to(Vector2(-15.5, 5.8)) < 1.0 or not ROUTE_PLANNER.city_route_is_clear(editor_updated_route_2d, edited_route_layout, city_snapshot, 42.64, 26.9):
				push_error("Finishing an editor gesture must update the safe patrol route from the edited layout.")
				get_tree().quit(1)
				return
			village.set("_layout", layout.duplicate(true))
			village.emit_signal("editor_drag_finished")
			var moved_building_city: Dictionary = city_snapshot.duplicate(true)
			moved_building_city["buildings"][0]["positionX"] = 18
			moved_building_city["buildings"][0]["positionY"] = 18
			npc_component.call("refresh_city_snapshot", moved_building_city)
			var updated_npc_route_3d: Array = npc_component.get("_walk_route")
			var updated_npc_route_2d := PackedVector2Array()
			for waypoint in updated_npc_route_3d:
				if waypoint is Vector3:
					updated_npc_route_2d.append(Vector2(waypoint.x, waypoint.z))
			if updated_npc_route_2d.size() < 2 or not ROUTE_PLANNER.city_route_is_clear(updated_npc_route_2d, layout, moved_building_city, 42.64, 26.9):
				push_error("The NPC must replan safely when an authoritative building position changes.")
				get_tree().quit(1)
				return
			npc_component.call("refresh_city_snapshot", city_snapshot)
			var camera_before_refresh: Vector3 = camera.position
			var completed_snapshot: Dictionary = city_snapshot.duplicate(true)
			completed_snapshot["buildQueues"] = []
			for building_index in range(completed_snapshot["buildings"].size()):
				if str(completed_snapshot["buildings"][building_index].get("type", "")) == "GOLD_MINE":
					completed_snapshot["buildings"][building_index]["level"] = 2
			village.call("refresh_city_snapshot", completed_snapshot)
			await get_tree().process_frame
			var refreshed_mine := village.find_child("Edificio · Mina de oro", true, false) as Node3D
			if refreshed_mine == null or refreshed_mine.get_node_or_null("Andamios · mejora en curso") != null or not selection_indicator.visible or not is_equal_approx(camera.position.x, camera_before_refresh.x) or not is_equal_approx(camera.position.z, camera_before_refresh.z):
				push_error("Completing a server upgrade must remove scaffolding and preserve selection and the village camera.")
				get_tree().quit(1)
				return
		village.queue_free()
		await get_tree().process_frame
	var partial_city_view := scene.instantiate() as Node3D
	partial_city_view.call("setup", {
		"id": "smoke-partial-city", "race": "HUMAN",
		"buildings": [{"id": "partial-townhall", "type": "TOWN_HALL", "positionX": 10, "positionY": 10, "level": 2}],
		"buildingAvailability": [
			{"type": "TOWN_HALL", "status": "BUILT", "state": "OPERATIONAL"},
			{"type": "QUARRY", "status": "AVAILABLE", "state": "UNBUILT", "cost": {"stone": 25}, "suggestedPosition": {"x": 0, "y": 0}},
			{"type": "LUMBER_MILL", "status": "BLOCKED", "state": "UNBUILT", "reason": "NOT_ENOUGH_RESOURCES", "suggestedPosition": {"x": 1, "y": 0}}
		]
	}, layout)
	add_child(partial_city_view)
	await get_tree().process_frame
	await get_tree().process_frame
	var partial_renderer := partial_city_view.get_node("BuildingsRoot/BuildingRenderer") as Node3D
	var available_marker: Node3D
	var blocked_marker: Node3D
	for child_value in partial_renderer.get_children():
		var child := child_value as Node3D
		if child == null or not child.has_meta("visual_building_state"):
			continue
		if str(child.get_meta("visual_building_state")) == "AVAILABLE": available_marker = child
		if str(child.get_meta("visual_building_state")) == "BLOCKED": blocked_marker = child
	if available_marker == null or blocked_marker == null:
		push_error("Unbuilt available and blocked building states were not rendered as village markers.")
		get_tree().quit(1)
		return
	var available_data: Dictionary = (available_marker.get_node("SelectionArea") as StaticBody3D).get_meta("building_data", {})
	if not bool(available_data.get("isUnbuilt", false)) or str(available_data.get("availabilityStatus", "")) != "AVAILABLE" or available_marker.get_node_or_null("VisualRoot/Cimiento · estado de construcción") == null:
		push_error("The available placeholder does not expose its construction state, selection data and visual foundation.")
		get_tree().quit(1)
		return
	var partial_npc_component := partial_city_view.get_node("NPCRoot/NPCComponent")
	var partial_walkers: Array = partial_npc_component.get("_walkers")
	if partial_walkers.size() != 5:
		push_error("A city with available/blocked building markers should retain its five walking guards.")
		get_tree().quit(1)
		return
	for walker_value in partial_walkers:
		var partial_walker := walker_value as Node3D
		if partial_walker == null or not partial_walker.visible:
			push_error("The guard patrol should find a safe route around partially built city markers.")
			get_tree().quit(1)
			return
	partial_city_view.call("set_editor_mode", true)
	if available_marker.visible or blocked_marker.visible:
		push_error("Unbuilt city state markers must stay out of the design editor preview.")
		get_tree().quit(1)
		return
	partial_city_view.queue_free()
	print("Village smoke OK: six lifecycle/availability states, mouse and touch camera gestures, race-specific animated 3D guards with safe detours around built/unbuilt buildings and replanning, building selection, server upgrades and all four race assets.")
	get_tree().quit()
