extends Node

const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")

var _finished := false

func _ready() -> void:
	call_deferred("_run")
	get_tree().create_timer(18.0).timeout.connect(_on_timeout)

func _run() -> void:
	var result := VillageLayoutCodec.load_file("res://assets/layout/default_layout.json")
	if not result.has("layout"):
		_fail("The shared layout JSON did not load: %s" % str(result.get("error", "unknown error")))
		return
	var layout: Dictionary = result.layout
	var precision_probe := layout.duplicate(true)
	precision_probe.anchors["10:10"].x += 0.0000001
	if VillageLayoutCodec.hash(precision_probe) == VillageLayoutCodec.hash(layout):
		_fail("The authoring change detector must preserve sub-micro-unit transform edits.")
		return
	var issues := VillageLayoutCodec.validate(layout)
	if not issues.is_empty():
		_fail("The default layout failed editor validation: %s" % " | ".join(issues))
		return
	var sample_heights: Array = [0, 1, 2, 0, 1, 2, 0, 1, 2]
	var interpolated_height := VillageCoordinates.sample_height_grid(sample_heights, 3, 0.25, 0.5)
	if not is_equal_approx(interpolated_height, 0.7):
		_fail("Building and path height sampling should bilinearly match the terrain surface.")
		return
	var flat_height := func(_x: float, _z: float) -> float: return 2.0
	var projected_hit: Variant = VillageCoordinates.ray_intersect_terrain(Vector3(0, 10, 0), Vector3.DOWN, flat_height)
	if not projected_hit is Vector3 or not is_equal_approx(projected_hit.y, 2.0):
		_fail("The authoring ray did not project onto the sampled terrain height.")
		return
	var outside_hit: Variant = VillageCoordinates.ray_intersect_terrain(Vector3(100, 10, 0), Vector3.DOWN, flat_height)
	if outside_hit is Vector3:
		_fail("The authoring ray accepted an object placement outside the village bounds.")
		return
	var invalid_wall := layout.duplicate(true)
	invalid_wall.wall.gateSide = "diagonal"
	if VillageLayoutCodec.validate(invalid_wall).is_empty():
		_fail("The authoring validator accepted an invalid wall gate orientation.")
		return
	var invalid_terrain := layout.duplicate(true)
	invalid_terrain.terrain.heights.pop_back()
	if VillageLayoutCodec.validate(invalid_terrain).is_empty():
		_fail("The authoring validator accepted a truncated terrain grid.")
		return
	var authored_scene_probe := layout.duplicate(true)
	var probe_scene_objects: Array = authored_scene_probe.get("sceneObjects", []).duplicate(true)
	probe_scene_objects.append_array([
		{"id":"smoke-guard-point", "kind":"npc_spawn", "npcType":"guard", "x":0.45, "z":0.55, "scale":1.0, "rotation":0.0, "source":"manual"},
		{"id":"smoke-fireflies", "kind":"ambient_effect", "effectType":"fireflies", "intensity":1.2, "x":0.55, "z":0.45, "scale":1.0, "rotation":0.0, "source":"manual"},
	])
	authored_scene_probe["sceneObjects"] = probe_scene_objects
	if not VillageLayoutCodec.validate(authored_scene_probe).is_empty():
		_fail("The shared layout codec rejected the supported guard-spawn or ambient-effect objects.")
		return
	var too_many_guard_points := authored_scene_probe.duplicate(true)
	var overflow_scene_objects: Array = too_many_guard_points.sceneObjects.duplicate(true)
	for index in range(12):
		overflow_scene_objects.append({"id":"overflow-guard-%02d" % index, "kind":"npc_spawn", "npcType":"guard", "x":0.4, "z":0.4, "scale":1.0, "rotation":0.0, "source":"manual"})
	too_many_guard_points["sceneObjects"] = overflow_scene_objects
	if VillageLayoutCodec.validate(too_many_guard_points).is_empty():
		_fail("The shared layout codec accepted more than twelve guard spawn points.")
		return
	var draft_path := "user://etheria-authoring-codec-smoke.json"
	var saved := VillageLayoutCodec.save_atomic(draft_path, layout)
	if saved.has("error"):
		_fail("Atomic JSON save failed: %s" % str(saved.error))
		return
	var round_trip := VillageLayoutCodec.load_file(draft_path)
	if not round_trip.has("layout") or VillageLayoutCodec.hash(round_trip.layout) != VillageLayoutCodec.hash(layout):
		_fail("Atomic JSON import/export did not preserve the layout.")
		return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(draft_path))
	if FileAccess.file_exists(ProjectSettings.globalize_path(draft_path + ".bak")):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(draft_path + ".bak"))
	var authoring_scene := load("res://features/village/authoring/village_authoring.tscn") as PackedScene
	if authoring_scene == null:
		_fail("The editable authoring scene did not load.")
		return
	var authoring := authoring_scene.instantiate()
	if not authoring.has_method("set_layout_data") or not authoring.has_method("get_layout_data"):
		_fail("The authoring root script did not compile.")
		return
	if authoring.get_child_count() != 0:
		_fail("Authoring scene should not embed a baked village preview; it must rebuild from the current layout.")
		return
	add_child(authoring)
	authoring.call("set_layout_data", layout, "res://assets/layout/default_layout.json")
	var dock_scene := load("res://features/village/authoring/village_editor_dock.tscn") as PackedScene
	if dock_scene == null:
		_fail("The native editor dock scene did not compile.")
		return
	var dock := dock_scene.instantiate() as Control
	if not dock.has_method("configure") or not dock.has_method("set_active_root"):
		_fail("The editor dock script did not compile.")
		return
	add_child(dock)
	dock.call("configure", null)
	dock.call("set_active_root", authoring)
	await get_tree().process_frame
	if VillageLayoutCodec.hash(authoring.call("get_layout_data", false)) != VillageLayoutCodec.hash(layout):
		_fail("The native authoring root did not retain the imported layout.")
		return
	if dock.find_children("*", "TabContainer", true, false).size() != 1:
		_fail("The native dock did not build its tool tabs.")
		return
	if dock.find_children("*", "Button", true, false).size() < 12:
		_fail("The native dock is missing its editing, file, or publication controls.")
		return
	var model_preview := dock.get("_model_preview") as SubViewportContainer
	if model_preview == null or model_preview.get_node_or_null("AssetPreviewViewport/PreviewWorld") == null:
		_fail("The Godot asset selector should provide a live 3D preview inside its dock.")
		return
	var castle_path: String = VOXEL_ASSETS.FELIX_ROOT + "Towers/Tower_Complex.glb"
	model_preview.call("set_asset", VOXEL_ASSETS.selection_for_path(castle_path))
	await get_tree().process_frame
	var preview_world := model_preview.get_node("AssetPreviewViewport/PreviewWorld") as Node3D
	var preview_models: Array[Node] = preview_world.find_children("*", "MeshInstance3D", true, false)
	if preview_models.size() < 2:
		_fail("The live asset preview did not instantiate the selected castle mesh above its studio floor.")
		return
	print("Village authoring smoke OK: shared scene-object validation, guard limit, atomic JSON round-trip, authoring scene and native dock construction.")
	_finished = true
	dock.call("set_active_root", null)
	dock.free()
	authoring.free()
	await get_tree().process_frame
	get_tree().quit()

func _fail(message: String) -> void:
	_finished = true
	push_error(message)
	get_tree().quit(1)

func _on_timeout() -> void:
	if not _finished:
		_fail("The authoring smoke test timed out before finishing.")
