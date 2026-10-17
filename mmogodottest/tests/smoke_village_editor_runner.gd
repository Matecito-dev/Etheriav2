extends Node

const VILLAGE_DECORATIONS_SCENE := preload("res://features/village/decoration/village_decorations.tscn")
const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var voxel_catalog := VOXEL_ASSETS.building_catalog()
	if voxel_catalog.size() < 250:
		_fail("The village selector should expose the complete imported voxel model library.")
		return
	for selection in voxel_catalog:
		var asset_path := str(selection.get("assetPath", ""))
		if not VOXEL_ASSETS.is_building_model(asset_path):
			_fail("The village model selector contains a path that is not loadable from a bundled 3D pack.")
			return
	for character_name in ["Knight", "Barbarian", "Rogue", "Mage"]:
		var character_path: String = str(VOXEL_ASSETS.KAYKIT_ADVENTURERS_ROOT) + character_name + ".glb"
		var character_selection := VOXEL_ASSETS.selection_for_path(character_path)
		if not VOXEL_ASSETS.is_building_model(character_path) or VOXEL_ASSETS.resolve_selection(character_selection) != character_path:
			_fail("KayKit Adventurers models should be browseable and resolve through the village asset selector: " + character_name)
			return
		if str(character_selection.get("license", "")) != "CC0-1.0" or not str(character_selection.get("assetId", "")).begins_with("runtime:etheria-village/kaykit-adventurers/"):
			_fail("A KayKit Adventurers catalog entry should keep its character category, CC0 license and stable runtime ID.")
			return
		var catalog_entry_found := false
		for catalog_entry in voxel_catalog:
			if str(catalog_entry.get("assetPath", "")) == character_path and str(catalog_entry.get("category", "")) == "Personajes":
				if str(catalog_entry.get("license", "")) != "CC0-1.0" or not str(catalog_entry.get("assetId", "")).begins_with("runtime:etheria-village/kaykit-adventurers/"):
					_fail("A KayKit Adventurers selector entry lost its license or runtime identity.")
					return
				catalog_entry_found = true
				break
		if not catalog_entry_found:
			_fail("The village asset selector is missing the KayKit Adventurers character: " + character_name)
			return
	for decoration_type in ["tree", "tree_round", "bush", "garden"]:
		var decoration_path: String = VOXEL_ASSETS.decoration_path(decoration_type, "smoke-" + decoration_type, "ORC")
		if not decoration_path.begins_with(VOXEL_ASSETS.QUATERNIUS_NATURE_ROOT) or not ResourceLoader.exists(decoration_path):
			_fail("Default village vegetation should use the textured, bundled Quaternius nature models: " + decoration_type)
			return
	var unknown_decoration_fallback: String = VOXEL_ASSETS.decoration_path("legacy-unknown-vegetation", "smoke-legacy", "ORC")
	if not unknown_decoration_fallback.begins_with(VOXEL_ASSETS.QUATERNIUS_NATURE_ROOT) or not ResourceLoader.exists(unknown_decoration_fallback):
		_fail("An unrecognized old decoration should fall back to the textured Quaternius tree, not the gray Dhil voxel foliage.")
		return
	var building_types := ["TOWN_HALL", "GOLD_MINE", "LUMBER_MILL", "QUARRY", "FARM", "BARRACKS", "STABLE", "ALLIANCE_CENTER", "LIBRARY", "STORAGE", "TOWER", "MARKET"]
	for race in ["HUMAN", "ELF", "DWARF", "ORC"]:
		for building_type in building_types:
			var model_path := VOXEL_ASSETS.building_model(building_type, race, 1)
			if not ResourceLoader.exists(model_path):
				_fail("Missing default %s model for %s: %s" % [race, building_type, model_path])
				return
			if race == "ORC" and model_path.begins_with(VOXEL_ASSETS.KAYKIT_BUILDINGS_ROOT) and "/yellow/" not in model_path:
				_fail("Orc buildings must resolve to KayKit's yellow faction palette: " + model_path)
	var gold_mine_model := VOXEL_ASSETS.building_model("GOLD_MINE", "ORC", 1)
	var quarry_model := VOXEL_ASSETS.building_model("QUARRY", "ORC", 1)
	var farm_model := VOXEL_ASSETS.building_model("FARM", "ORC", 1)
	var stable_model := VOXEL_ASSETS.building_model("STABLE", "ORC", 1)
	if not gold_mine_model.get_file().contains("building_mine_yellow") or not quarry_model.get_file().contains("building_blacksmith_yellow") or farm_model.get_file() != "building_windmill_yellow.gltf" or not stable_model.get_file().contains("building_home_A_yellow"):
		_fail("Mine, quarry workshop, windmill farm and race-colored stable must use their role-matched imported models.")
		return
	if farm_model == gold_mine_model or quarry_model == gold_mine_model:
		_fail("Gold mine, quarry and farm should have distinct imported building silhouettes.")
		return
	var orc_castle := VOXEL_ASSETS.building_model("TOWN_HALL", "ORC", 1)
	if not orc_castle.begins_with(VOXEL_ASSETS.KAYKIT_BUILDINGS_ROOT) or not VOXEL_ASSETS.is_orc_yellow_model(orc_castle) or not ResourceLoader.exists(orc_castle):
		_fail("The Orc Town Hall should use the requested yellow castle model.")
		return
	for tier_pair in [
		{"type": "BARRACKS", "lower": 1, "upper": 4},
		{"type": "STORAGE", "lower": 1, "upper": 3},
		{"type": "TOWER", "lower": 1, "upper": 5}
	]:
		var lower_path := VOXEL_ASSETS.building_model(str(tier_pair.type), "ORC", int(tier_pair.lower))
		var upper_path := VOXEL_ASSETS.building_model(str(tier_pair.type), "ORC", int(tier_pair.upper))
		if lower_path == upper_path or not ResourceLoader.exists(lower_path) or not ResourceLoader.exists(upper_path):
			_fail("%s must change to a valid imported model as its visual tier improves." % str(tier_pair.type))
			return
	if VOXEL_ASSETS.building_model("TOWN_HALL", "ORC", 1) != VOXEL_ASSETS.building_model("TOWN_HALL", "ORC", 5):
		_fail("The Town Hall must preserve the user's castle model at every tier.")
		return
	var selected_castle := VOXEL_ASSETS.selection_for_path(orc_castle)
	if selected_castle.is_empty() or VOXEL_ASSETS.resolve_selection(selected_castle) != orc_castle:
		_fail("A local voxel asset selection should round-trip to the Godot model.")
		return
	if not str(selected_castle.get("assetId", "")).begins_with("runtime:etheria-village/kaykit-medieval-hex/") or str(selected_castle.get("license", "")) != "CC0-1.0" or str(selected_castle.get("origin", "")) != "En juego":
		_fail("The selected castle should retain its stable runtime identity and CC0 license metadata.")
		return
	for asset_path in [
		VOXEL_ASSETS.plaza_floor("stone"),
		VOXEL_ASSETS.quarry_rock(0),
		VOXEL_ASSETS.quarry_rock(1),
	]:
		if not VOXEL_ASSETS.is_building_model(asset_path):
			_fail("A Quaternius plaza/quarry model is missing or not selectable: " + asset_path)
			return
		var quaternius_selection: Dictionary = VOXEL_ASSETS.selection_for_path(asset_path)
		if not str(quaternius_selection.get("assetId", "")).begins_with("source:quaternius-freemodels/") or VOXEL_ASSETS.resolve_selection(quaternius_selection) != asset_path:
			_fail("Quaternius model selection did not preserve its source identity and local runtime path.")
			return
	var kaykit_castle := VOXEL_ASSETS.KAYKIT_BUILDINGS_ROOT + "yellow/building_castle_yellow.gltf"
	var kaykit_selection: Dictionary = VOXEL_ASSETS.selection_for_path(kaykit_castle)
	if kaykit_selection.is_empty() or VOXEL_ASSETS.resolve_selection(kaykit_selection) != kaykit_castle or not str(kaykit_selection.get("assetId", "")).begins_with("runtime:etheria-village/kaykit-medieval-hex/"):
		_fail("A KayKit model selection should round-trip through its published runtime identity.")
		return
	var kenney_stall_path: String = VOXEL_ASSETS.KENNEY_FANTASY_ROOT + "stall-red.glb"
	var kenney_stall_selection: Dictionary = VOXEL_ASSETS.selection_for_path(kenney_stall_path)
	if kenney_stall_selection.is_empty() or VOXEL_ASSETS.resolve_selection(kenney_stall_selection) != kenney_stall_path:
		_fail("Kenney Fantasy Town props should be selectable and resolve to their local models.")
		return
	if not str(kenney_stall_selection.get("assetId", "")).begins_with("source:kenney-fantasy-town/Models/GLB format/") or str(kenney_stall_selection.get("license", "")) != "CC0-1.0":
		_fail("Kenney assets should preserve their CC0 license and source-pack identity.")
		return
	var kenney_catalogued := false
	var kenney_tree_catalogued := false
	var kenney_tree_path: String = VOXEL_ASSETS.KENNEY_FANTASY_ROOT + "tree-high-round.glb"
	for catalog_entry in voxel_catalog:
		var catalog_path := str(catalog_entry.get("assetPath", ""))
		if catalog_path == kenney_stall_path and str(catalog_entry.get("category", "")) == "Edificios":
			kenney_catalogued = true
		if catalog_path == kenney_tree_path and str(catalog_entry.get("category", "")) == "Naturaleza":
			kenney_tree_catalogued = true
			if VOXEL_ASSETS.resolve_selection(catalog_entry) != kenney_tree_path:
				_fail("Kenney vegetation should resolve from the same selector entry shown in the catalog.")
				return
	if not kenney_catalogued or not kenney_tree_catalogued:
		_fail("The model selector is missing the imported Kenney street-stall or vegetation asset.")
		return
	var quaternius_wall_path: String = VOXEL_ASSETS.QUATERNIUS_VILLAGE_ROOT + "Wall_UnevenBrick_Straight.gltf"
	var quaternius_wall_selection: Dictionary = VOXEL_ASSETS.selection_for_path(quaternius_wall_path)
	var source_only_wall_selection := quaternius_wall_selection.duplicate(true)
	source_only_wall_selection.erase("assetPath")
	var resolved_wall_without_local_path := VOXEL_ASSETS.resolve_selection(source_only_wall_selection)
	if quaternius_wall_selection.is_empty() or not str(quaternius_wall_selection.get("assetId", "")).begins_with("source:quaternius-freemodels/Medieval Village MegaKit[Standard]/glTF/") or resolved_wall_without_local_path != quaternius_wall_path:
		_fail("Quaternius modular walls should remain selectable and resolve from their stable source ID.")
		return
	var imported_asset_paths: Array[String] = [
		VOXEL_ASSETS.FELIX_ROOT + "Walls/Wall_Simple.glb",
		VOXEL_ASSETS.FELIX_ROOT + "Walls/Wall_Entrance.glb",
		VOXEL_ASSETS.FELIX_ROOT + "Walls/Wall_L_Ext.glb",
		kenney_stall_path,
		kenney_tree_path,
		VOXEL_ASSETS.KENNEY_FANTASY_ROOT + "banner-green.glb",
		VOXEL_ASSETS.KENNEY_FANTASY_ROOT + "banner-red.glb",
		VOXEL_ASSETS.KENNEY_FANTASY_ROOT + "cart.glb",
		VOXEL_ASSETS.KENNEY_FANTASY_ROOT + "fountain-center.glb",
		VOXEL_ASSETS.KENNEY_FANTASY_ROOT + "fountain-square.glb",
		VOXEL_ASSETS.KENNEY_FANTASY_ROOT + "hedge-large.glb",
		VOXEL_ASSETS.KENNEY_FANTASY_ROOT + "lantern.glb",
		VOXEL_ASSETS.KENNEY_FANTASY_ROOT + "stall-green.glb",
		quaternius_wall_path,
		VOXEL_ASSETS.QUATERNIUS_VILLAGE_ROOT + "Wall_UnevenBrick_Door_Round.gltf",
		VOXEL_ASSETS.QUATERNIUS_VILLAGE_ROOT + "Wall_UnevenBrick_Door_Round.gltf"
	]
	for model_path in imported_asset_paths:
		var imported_scene := ResourceLoader.load(model_path) as PackedScene
		if imported_scene == null:
			_fail("The newly selectable village model failed to import as a scene: " + model_path)
			return
		var imported_model := imported_scene.instantiate()
		var mesh_nodes := imported_model.find_children("*", "MeshInstance3D", true, false)
		if imported_model is MeshInstance3D:
			mesh_nodes.append(imported_model)
		if mesh_nodes.is_empty():
			_fail("The newly selectable village model has no renderable mesh: " + model_path)
			return
		if model_path.begins_with(VOXEL_ASSETS.QUATERNIUS_VILLAGE_ROOT):
			var has_albedo_texture := false
			for mesh_value in mesh_nodes:
				var mesh_instance := mesh_value as MeshInstance3D
				if mesh_instance.mesh == null:
					continue
				for surface_index in range(mesh_instance.mesh.get_surface_count()):
					var material := mesh_instance.get_active_material(surface_index) as BaseMaterial3D
					if material != null and material.albedo_texture != null:
						has_albedo_texture = true
						break
			if not has_albedo_texture:
				_fail("The Quaternius wall import lost its authored base-color texture: " + model_path)
				return
		imported_model.free()
	var layout: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/layout/default_layout.json"))
	if not layout is Dictionary:
		_fail("Default layout did not parse.")
		return
	var packed := load("res://features/village/village_view.tscn") as PackedScene
	if packed == null:
		_fail("Village view did not load.")
		return
	var buildings := [
		{"type":"TOWN_HALL","positionX":10,"positionY":10,"level":1},
		{"type":"BARRACKS","positionX":2,"positionY":10,"level":2},
	]
	var view := packed.instantiate() as Node3D
	view.call("setup", {"id":"editor-smoke-city","race":"ORC","buildings":buildings}, layout)
	add_child(view)
	await get_tree().process_frame
	await get_tree().physics_frame
	var initial_quality := EtheriaGraphics.get_quality()
	view.call("_on_graphics_quality_changed", "low")
	var terrain_component := view.get_node_or_null("TerrainRoot/TerrainComponent")
	var terrain_material := terrain_component.get("terrain_material") as ShaderMaterial if terrain_component != null else null
	if terrain_material == null or terrain_material.shader.resource_path != "res://shared/shaders/village_ground_lite.gdshader":
		_fail("Switching to Low did not replace the live village terrain material.")
		return
	view.call("_on_graphics_quality_changed", "high")
	terrain_material = terrain_component.get("terrain_material") as ShaderMaterial
	if terrain_material.shader.resource_path != "res://shared/shaders/village_ground.gdshader":
		_fail("Switching to High did not restore PBR on the live village terrain.")
		return
	view.call("_on_graphics_quality_changed", initial_quality)
	var plaza := view.get_node_or_null("PlazaRoot/Plaza") as Node3D
	if plaza != null:
		_fail("The default layout should leave the town hall floor clear until the player places a plaza.")
		return
	view.call("set_editor_mode", true)
	var default_roads := view.find_children("Camino ·*", "Node3D", true, false)
	if default_roads.size() != 0:
		_fail("The default layout should start without automatic paths; roads are placed manually by the player.")
		return
	if view.get_node_or_null("RoadsRoot/RoadsComponent") == null:
		_fail("The village road component did not mount under RoadsRoot.")
		return
	var initial: Dictionary = view.call("editor_get_layout")
	view.call("set_editor_transform", "10:10", 1.25, 45.0)
	view.call("set_editor_object_position", "10:10", 0.58, 0.55)
	var transformed: Dictionary = view.call("editor_get_layout")
	if absf(float(transformed.anchors["10:10"].x) - 0.58) > 0.001 or absf(float(transformed.anchors["10:10"].scale) - 1.25) > 0.001:
		_fail("Building transform was not persisted into the draft layout.")
		return
	view.call("set_editor_object_locked", "10:10", true)
	view.call("set_editor_object_position", "10:10", 0.7, 0.7)
	var locked_layout: Dictionary = view.call("editor_get_layout")
	if absf(float(locked_layout.anchors["10:10"].x) - 0.58) > 0.001:
		_fail("A locked building moved.")
		return
	view.call("set_editor_object_locked", "10:10", false)
	var town_hall_selection := VOXEL_ASSETS.selection_for_path("res://assets/3d/etheria-village-voxel/felix-medieval/Towers/Tower_Complex.glb")
	if not bool(view.call("editor_set_building_model", "10:10", town_hall_selection)):
		_fail("Voxel model replacement failed.")
		return
	var selected_model: String = str(view.call("_resolve_building_path", "TOWN_HALL", "ORC", 1, "10:10"))
	if not selected_model.ends_with("/Towers/Tower_Complex.glb"):
		_fail("Orc model replacement did not preserve its selected voxel asset.")
		return
	view.call("set_editor_tool", "lamp")
	view.call("_editor_place_at", Vector3(0.0, 0.0, 0.0))
	var after_lamp: Dictionary = view.call("editor_get_layout")
	var objects: Array = after_lamp.get("sceneObjects", [])
	var added_lamp_id := ""
	for item in objects:
		if item is Dictionary and str(item.get("kind", "")) == "lamp" and str(item.get("id", "")).begins_with("scene-lamp-"):
			added_lamp_id = str(item.id)
	if added_lamp_id.is_empty():
		_fail("New lamp was not added to the draft.")
		return
	view.call("set_editor_object_position", added_lamp_id, 0.61, 0.63)
	var copy_id: String = str(view.call("editor_duplicate_object", added_lamp_id))
	if copy_id.is_empty() or not bool(view.call("editor_delete_object", copy_id)):
		_fail("Decoration/lamp duplicate and delete did not complete.")
		return
	view.call("set_editor_tool", "decoration", "tree")
	view.call("_editor_place_at", Vector3(3.0, 0.0, 3.0))
	var decoration_layout: Dictionary = view.call("editor_get_layout")
	var milestone_decoration_id := ""
	for item in decoration_layout.get("sceneObjects", []):
		if item is Dictionary and str(item.get("kind", "")) == "decoration" and str(item.get("id", "")).begins_with("scene-decoration-"):
			milestone_decoration_id = str(item.id)
	if milestone_decoration_id.is_empty() or not bool(view.call("editor_set_decoration_required_level", milestone_decoration_id, 4)):
		_fail("Decoration milestone could not be saved on an authored object.")
		return
	var authored_milestone_layout: Dictionary = view.call("editor_get_layout")
	var authored_decoration: Dictionary = authored_milestone_layout.sceneObjects.filter(func(item: Variant) -> bool: return item is Dictionary and str(item.get("id", "")) == milestone_decoration_id).front()
	if int(authored_decoration.get("requiredTownHallLevel", 0)) != 4:
		_fail("Decoration milestone was not persisted into the scene layout.")
		return
	view.call("set_editor_tool", "npc_spawn")
	view.call("_editor_place_at", Vector3.ZERO)
	var spawn_layout: Dictionary = view.call("editor_get_layout")
	var spawn_items: Array = spawn_layout.get("sceneObjects", []).filter(func(item: Variant) -> bool: return item is Dictionary and str(item.get("kind", "")) == "npc_spawn")
	if spawn_items.size() != 1:
		_fail("Guard spawn tool did not save one stable spawn object.")
		return
	var spawn_id := str(spawn_items[0].id)
	var npc_component := view.get_node_or_null("NPCRoot/NPCComponent")
	if npc_component == null or npc_component.get_child_count() != 1:
		_fail("One authored spawn point should create one guard that walks the safe route.")
		return
	if not (view.call("editor_validate_npc_spawn_points") as PackedStringArray).is_empty():
		_fail("A guard spawn point snapped onto the safe route but failed the route validation.")
		return
	var spawn_copy_id := str(view.call("editor_duplicate_object", spawn_id))
	if spawn_copy_id.is_empty() or npc_component.get_child_count() != 2:
		_fail("Duplicating a guard spawn should preserve its kind and add one route walker.")
		return
	if not bool(view.call("editor_delete_object", spawn_copy_id)) or npc_component.get_child_count() != 1:
		_fail("Deleting a guard spawn should remove its paired route walker.")
		return
	view.call("set_editor_layer_visible", "npcSpawns", false)
	if view.get_node("NPCSpawnRoot").visible or view.get_node("NPCRoot").visible:
		_fail("The guard-spawn layer should hide both markers and their walkers.")
		return
	view.call("set_editor_layer_visible", "npcSpawns", true)
	view.call("set_editor_tool", "ambient_effect")
	view.call("_editor_place_at", Vector3(2.0, 0.0, 1.0))
	var effect_layout: Dictionary = view.call("editor_get_layout")
	var effect_items: Array = effect_layout.get("sceneObjects", []).filter(func(item: Variant) -> bool: return item is Dictionary and str(item.get("kind", "")) == "ambient_effect")
	if effect_items.size() != 1:
		_fail("Ambient effect tool did not save a local effect object.")
		return
	var effect_id := str(effect_items[0].id)
	if not bool(view.call("editor_set_ambient_effect_options", effect_id, "smoke", 1.5)):
		_fail("The effect inspector could not update type and particle density.")
		return
	var configured_effect: Dictionary = (view.call("editor_get_layout") as Dictionary).sceneObjects.filter(func(item: Variant) -> bool: return item is Dictionary and str(item.get("id", "")) == effect_id).front()
	if str(configured_effect.get("effectType", "")) != "smoke" or absf(float(configured_effect.get("intensity", 0.0)) - 1.5) > 0.001:
		_fail("Ambient effect type and intensity were not persisted.")
		return
	var effect_copy_id := str(view.call("editor_duplicate_object", effect_id))
	if effect_copy_id.is_empty() or not bool(view.call("editor_delete_object", effect_copy_id)):
		_fail("Ambient effect duplication and deletion did not complete.")
		return
	view.call("set_editor_layer_visible", "effects", false)
	if view.get_node("AmbientEffectsRoot").visible:
		_fail("The ambient-effect visibility layer did not hide its authored objects.")
		return
	view.call("set_editor_layer_visible", "effects", true)
	var milestone_preview := VILLAGE_DECORATIONS_SCENE.instantiate() as Node3D
	add_child(milestone_preview)
	var milestone_layout := {"sceneObjects": [{"id": "milestone-tree", "kind": "decoration", "asset": "tree", "x": 0.5, "z": 0.5, "requiredTownHallLevel": 3}]}
	milestone_preview.call("configure", milestone_layout, "HUMAN", 42.64, 26.9, "low", Callable(), Callable(self, "_fake_model_loader"), Callable(self, "_fake_pick_shape"), 2, false)
	if milestone_preview.get_child_count() != 0:
		_fail("A milestone decoration appeared before its town hall requirement.")
		return
	milestone_preview.call("configure", milestone_layout, "HUMAN", 42.64, 26.9, "low", Callable(), Callable(self, "_fake_model_loader"), Callable(self, "_fake_pick_shape"), 3, false)
	if milestone_preview.get_child_count() != 1:
		_fail("A milestone decoration did not appear at its required town hall level.")
		return
	milestone_preview.call("configure", milestone_layout, "HUMAN", 42.64, 26.9, "low", Callable(), Callable(self, "_fake_model_loader"), Callable(self, "_fake_pick_shape"), 1, true)
	if milestone_preview.get_child_count() != 1 or int(milestone_preview.get_child(0).get_meta("editor_object", {}).get("requiredTownHallLevel", 0)) != 3:
		_fail("The editor preview must keep locked milestone decoration visible and editable.")
		return
	milestone_preview.queue_free()
	var road_count_before: int = (view.call("editor_get_layout") as Dictionary).get("roads", []).size()
	view.call("set_editor_tool", "road")
	view.call("_editor_place_at", Vector3(-5.0, 0.0, 2.0))
	view.call("_editor_place_at", Vector3(5.0, 0.0, 2.0))
	var final_layout: Dictionary = view.call("editor_get_layout")
	if final_layout.get("roads", []).size() != road_count_before + 1:
		_fail("Manually drawn path was not saved as a road segment.")
		return
	var road_id := str(final_layout.roads.back().id)
	var first_road_x := float(final_layout.roads.back().points[0].x)
	view.call("set_editor_object_position", road_id, 0.61, 0.62)
	var moved_road: Dictionary = view.call("editor_get_layout")
	if absf(float(moved_road.roads.back().points[0].x) - first_road_x) < 0.01:
		_fail("Moving a road did not update its saved points.")
		return
	view.call("set_editor_road_properties", road_id, "main", "stone", 1.7)
	var styled_road: Dictionary = view.call("editor_get_layout")
	if str(styled_road.roads.back().kind) != "main" or str(styled_road.roads.back().material) != "stone" or absf(float(styled_road.roads.back().width) - 1.7) > 0.01:
		_fail("Road style was not persisted into the layout.")
		return
	var duplicate_road_id: String = str(view.call("editor_duplicate_object", road_id))
	if duplicate_road_id.is_empty() or not bool(view.call("editor_delete_object", duplicate_road_id)):
		_fail("Road duplication and deletion did not work.")
		return
	var roads_before_prefab: int = (view.call("editor_get_layout") as Dictionary).get("roads", []).size()
	var objects_before_prefab: int = (view.call("editor_get_layout") as Dictionary).get("sceneObjects", []).size()
	var prefab := {"name":"Smoke path","items":[{"kind":"road","roadKind":"trail","material":"stone","width":0.8,"points":[{"dx":-1.0,"dz":0.0},{"dx":1.0,"dz":0.0}]},{"kind":"decoration","asset":"barrel","dx":0.0,"dz":1.0,"scale":0.8,"rotation":0.0}]}
	view.call("set_editor_prefab", prefab)
	view.call("set_editor_tool", "prefab")
	view.call("_editor_place_at", Vector3.ZERO)
	var prefab_layout: Dictionary = view.call("editor_get_layout")
	if prefab_layout.roads.size() != roads_before_prefab + 1 or prefab_layout.sceneObjects.size() != objects_before_prefab + 1:
		_fail("Placing a road and decoration prefab did not create all its objects.")
		return
	var road_center_x := (float(moved_road.roads.back().points[0].x) + float(moved_road.roads.back().points[1].x)) * 0.5
	var road_center_z := (float(moved_road.roads.back().points[0].z) + float(moved_road.roads.back().points[1].z)) * 0.5
	var road_world_position := Vector3((road_center_x - 0.5) * 42.64, 0.0, (road_center_z - 0.5) * 26.9)
	view.call("set_editor_terrain_brush", "raise", 3.0, 0.8, 0)
	view.call("set_editor_tool", "terrain_raise")
	view.set("_editor_last_brush_ms", 0)
	view.call("_editor_place_at", road_world_position)
	var raised_layout: Dictionary = view.call("editor_get_layout")
	var road_grid_column := roundi(road_center_x * 32.0)
	var road_grid_row := roundi(road_center_z * 32.0)
	var road_grid_index := road_grid_row * 33 + road_grid_column
	if float(raised_layout.terrain.heights[road_grid_index]) <= 0.0:
		_fail("Terrain raise brush did not update the saved height grid.")
		return
	await get_tree().process_frame
	var refreshed_road: Node3D = view.call("_find_editor_object", road_id)
	var terrain_following_height := 0.0
	if refreshed_road != null:
		for segment_variant in refreshed_road.find_children("*", "MeshInstance3D", true, false):
			var segment := segment_variant as MeshInstance3D
			if segment.mesh is ArrayMesh and (segment.mesh as ArrayMesh).get_surface_count() > 0:
				var arrays: Array = (segment.mesh as ArrayMesh).surface_get_arrays(0)
				var vertices := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
				for vertex in vertices:
					terrain_following_height = maxf(terrain_following_height, vertex.y)
	if refreshed_road == null or terrain_following_height <= 0.08:
		_fail("Manual road geometry did not rebuild to follow the sculpted terrain (max vertex height=%s)." % str(terrain_following_height))
		return
	view.call("set_editor_terrain_brush", "paint", 3.0, 0.5, 2)
	view.call("set_editor_tool", "terrain_paint")
	view.set("_editor_last_brush_ms", 0)
	view.call("_editor_place_at", road_world_position)
	var painted_layout: Dictionary = view.call("editor_get_layout")
	if int(painted_layout.terrain.materials[road_grid_index]) != 2:
		_fail("Terrain paint brush did not persist the selected material.")
		return
	await get_tree().process_frame
	var terrain_surface := view.get_node_or_null("TerrainRoot/TerrainComponent/Superficie voxel · césped") as MeshInstance3D
	var surface_colors := PackedColorArray()
	if terrain_surface != null and terrain_surface.mesh is ArrayMesh:
		surface_colors = (terrain_surface.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var has_encoded_stone_material := false
	var alpha_min := 1.0
	var alpha_max := 0.0
	for surface_color in surface_colors:
		alpha_min = minf(alpha_min, surface_color.a)
		alpha_max = maxf(alpha_max, surface_color.a)
		if absf(surface_color.a - 0.5) < 0.01:
			has_encoded_stone_material = true
			break
	if not has_encoded_stone_material:
		_fail("Painted terrain material IDs were not passed to the PBR shader (saved=%d, alpha range=%s..%s)." % [int(painted_layout.terrain.materials[road_grid_index]), str(alpha_min), str(alpha_max)])
		return
	view.call("set_editor_virtual_building_type", "QUARRY")
	view.call("set_editor_tool", "virtual_building")
	var virtual_before: int = (view.call("editor_get_layout") as Dictionary).get("editor", {}).get("virtualBuildings", []).size()
	view.call("_editor_place_at", Vector3.ZERO)
	var placed_layout: Dictionary = view.call("editor_get_layout")
	var virtuals: Array = placed_layout.get("editor", {}).get("virtualBuildings", [])
	if virtuals.size() != virtual_before + 1:
		_fail("Planning building tool did not add a visual-only building.")
		return
	var virtual_id := str(virtuals.back().id)
	if view.call("_find_editor_object", virtual_id) == null:
		_fail("Planning building was persisted but not rendered in the editor.")
		return
	view.call("set_editor_transform", virtual_id, 1.35, 25.0)
	view.call("set_editor_object_position", virtual_id, 0.62, 0.62)
	view.call("set_editor_object_locked", virtual_id, true)
	view.call("set_editor_object_position", virtual_id, 0.8, 0.8)
	var locked_virtual: Dictionary = view.call("editor_get_layout")
	var locked_item: Dictionary = locked_virtual.editor.virtualBuildings.back()
	var virtual_key := "%d:%d" % [int(locked_item.positionX), int(locked_item.positionY)]
	if absf(float(locked_item.anchor.x) - 0.62) > 0.001 or not bool(locked_virtual.editor.buildings[virtual_key].locked):
		_fail("Planning building transform or lock was not saved persistently.")
		return
	view.call("set_editor_object_locked", virtual_id, false)
	var planning_model_selection := VOXEL_ASSETS.selection_for_path("res://assets/3d/etheria-village-voxel/vox/dhil/Farm/Farm-1.glb")
	if not bool(view.call("editor_set_building_model", virtual_id, planning_model_selection)):
		_fail("Voxel model replacement for a planning building failed.")
		return
	var modeled_virtual: Dictionary = view.call("editor_get_layout")
	if not str(modeled_virtual.editor.virtualBuildings.back().modelSelection.assetPath).ends_with("/Farm-1.glb"):
		_fail("Planning building model selection did not preserve the voxel asset.")
		return
	var lamp_node: Node3D = view.call("_find_editor_object", added_lamp_id)
	var virtual_node: Node3D = view.call("_find_editor_object", virtual_id)
	view.call("set_editor_selection", [added_lamp_id, virtual_id])
	if (view.call("editor_get_selected_ids") as Array).size() != 2:
		_fail("Editor could not retain a multi-object selection.")
		return
	view.call("editor_move_selected_by", Vector3(1.0, 0.0, 1.0))
	var grouped_layout: Dictionary = view.call("editor_get_layout")
	var grouped_virtual: Dictionary = grouped_layout.editor.virtualBuildings.back()
	var grouped_lamp: Dictionary = grouped_layout.sceneObjects.filter(func(item: Variant) -> bool: return item is Dictionary and str(item.get("id", "")) == added_lamp_id).front()
	if float(grouped_virtual.anchor.x) <= 0.62 or float(grouped_lamp.x) <= 0.61:
		_fail("Moving a multi-object selection did not preserve and save its members.")
		return
	view.call("set_editor_snap_to_grid", true)
	view.call("set_editor_object_position", virtual_id, 0.618, 0.618)
	var snapped_layout: Dictionary = view.call("editor_get_layout")
	var snapped_anchor: Dictionary = snapped_layout.editor.virtualBuildings.back().anchor
	var snapped_world_x := (float(snapped_anchor.x) - 0.5) * 42.64
	if absf(snapped_world_x / 0.5 - roundf(snapped_world_x / 0.5)) > 0.001 or not bool(snapped_layout.editor.snapToGrid):
		_fail("Optional object grid snapping did not use 0.5 m increments or save its state.")
		return
	view.call("set_editor_snap_to_grid", false)
	var real_building_count: int = view.call("editor_get_city").get("buildings", []).size()
	var planning_copy_id: String = str(view.call("editor_duplicate_object", "10:10"))
	var copied_layout: Dictionary = view.call("editor_get_layout")
	if planning_copy_id.is_empty() or copied_layout.editor.virtualBuildings.size() != virtual_before + 2 or view.call("editor_get_city").get("buildings", []).size() != real_building_count:
		_fail("Duplicating a real building did not create a visual planning copy only.")
		return
	if not bool(view.call("editor_delete_object", planning_copy_id)) or not bool(view.call("editor_delete_object", virtual_id)):
		_fail("Planning building removal did not update the saved draft.")
		return
	view.call("set_editor_layer_visible", "buildings", false)
	var townhall: Node3D = view.call("_find_editor_object", "10:10")
	var building_layer := view.get_node_or_null("BuildingsRoot") as Node3D
	if townhall == null or building_layer == null or building_layer.visible or townhall.is_visible_in_tree():
		_fail("The building layer toggle did not hide the city models.")
		return
	var edited_layout: Dictionary = view.call("editor_get_layout")
	var edited_layout_path := "user://etheria-editor-transform-smoke.json"
	var save_result: Dictionary = VillageLayoutCodec.save_atomic(edited_layout_path, edited_layout)
	if save_result.has("error"):
		_fail("Saving the moved village editor draft failed: %s" % str(save_result.error))
		return
	var reloaded_result: Dictionary = VillageLayoutCodec.load_file(edited_layout_path)
	if not reloaded_result.has("layout"):
		_fail("Reopening the saved editor draft did not return a valid layout.")
		return
	var reloaded_layout: Dictionary = reloaded_result.layout
	if _canonical_layout(reloaded_layout) != _canonical_layout(edited_layout):
		var changed_keys := PackedStringArray()
		for key in edited_layout:
			if _canonical_layout(reloaded_layout.get(key)) != _canonical_layout(edited_layout[key]):
				changed_keys.append(str(key))
		_fail("Reopening the saved editor draft changed layout data beyond JSON number types or key order: %s · %s." % [", ".join(changed_keys), _first_layout_difference(edited_layout, reloaded_layout, "layout")])
		return
	var reopened_scene := load("res://features/village/authoring/village_authoring.tscn") as PackedScene
	if reopened_scene == null:
		_fail("The authoring scene could not be reopened from the saved edited layout.")
		return
	var reopened_authoring: Node = reopened_scene.instantiate()
	add_child(reopened_authoring)
	reopened_authoring.call("set_layout_data", reloaded_layout, edited_layout_path)
	if _canonical_layout(reopened_authoring.call("get_layout_data", false)) != _canonical_layout(edited_layout):
		_fail("The authored design did not reappear when loaded into a fresh village scene.")
		return
	var edited_anchor: Dictionary = reloaded_result.layout.get("anchors", {}).get("10:10", {})
	if absf(float(edited_anchor.get("x", 0.0)) - 0.58) > 0.001 or absf(float(edited_anchor.get("scale", 0.0)) - 1.25) > 0.001:
		_fail("The saved/reloaded town hall transform changed from the edited position or scale.")
		return
	reopened_authoring.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(edited_layout_path))
	if FileAccess.file_exists(ProjectSettings.globalize_path(edited_layout_path + ".bak")):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(edited_layout_path + ".bak"))
	view.queue_free()
	await get_tree().process_frame
	var editor_scene := load("res://features/village/authoring/village_design_editor.tscn") as PackedScene
	if editor_scene == null:
		_fail("Village design editor scene did not compile.")
		return
	print("Village editor smoke OK: transforms, multi-select movement, saved layouts, planning buildings, Orc assets, guard spawns and routing, ambient effects, locks, roads/prefabs and terrain tools.")
	get_tree().quit()

func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)

func _fake_model_loader(_path: String) -> Node3D:
	return Node3D.new()

func _fake_pick_shape(_parent: Node3D, _local_position: Vector3, _radius: float) -> void:
	pass

func _canonical_layout(value: Variant) -> Variant:
	if value is Dictionary:
		var keys: Array = value.keys()
		keys.sort()
		var normalized := {}
		for key in keys:
			normalized[str(key)] = _canonical_layout(value[key])
		return normalized
	if value is Array:
		var normalized: Array = []
		for item in value:
			normalized.append(_canonical_layout(item))
		return normalized
	if typeof(value) in [TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY]:
		var normalized: Array = []
		for item in value:
			normalized.append(_canonical_layout(item))
		return normalized
	if typeof(value) == TYPE_INT:
		return float(value)
	if typeof(value) == TYPE_FLOAT:
		return snappedf(float(value), 0.000001)
	return value

func _first_layout_difference(expected: Variant, actual: Variant, path: String) -> String:
	if expected is Dictionary and actual is Dictionary:
		for key in expected:
			var actual_key: Variant = key if actual.has(key) else str(key)
			if not actual.has(actual_key):
				return "%s.%s missing after reload" % [path, str(key)]
			var nested := _first_layout_difference(expected[key], actual[actual_key], "%s.%s" % [path, str(key)])
			if not nested.is_empty():
				return nested
		for key in actual:
			if not expected.has(key) and not expected.has(str(key)):
				return "%s.%s was added after reload" % [path, str(key)]
		return ""
	if expected is Array and actual is Array:
		if expected.size() != actual.size():
			return "%s size %d != %d" % [path, expected.size(), actual.size()]
		for index in range(expected.size()):
			var nested := _first_layout_difference(expected[index], actual[index], "%s[%d]" % [path, index])
			if not nested.is_empty():
				return nested
		return ""
	if typeof(expected) in [TYPE_INT, TYPE_FLOAT] and typeof(actual) in [TYPE_INT, TYPE_FLOAT]:
		return "" if is_equal_approx(float(expected), float(actual)) else "%s %s != %s" % [path, str(expected), str(actual)]
	return "" if expected == actual else "%s %s != %s" % [path, str(expected), str(actual)]
