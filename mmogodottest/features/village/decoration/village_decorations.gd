@tool
extends Node3D

const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")
const SURFACE_MATERIALS := preload("res://shared/materials/etheria_surface_materials.gd")

var _world_width := 42.64
var _world_depth := 26.9
var _race := "HUMAN"
var _quality := "medium"
var _ground_sampler: Callable
var _model_loader: Callable
var _pick_shape: Callable
var _town_hall_level := 1
var _editor_preview := false
var _wind_clock := 0.0
var _swaying_nodes: Array[Node3D] = []

func _process(delta: float) -> void:
	_wind_clock += delta
	for node in _swaying_nodes:
		if not is_instance_valid(node):
			continue
		var base_rotation := float(node.get_meta("wind_base_rotation", 0.0))
		var phase := float(node.get_meta("wind_phase", 0.0))
		var amplitude := float(node.get_meta("wind_amplitude", 0.0))
		node.rotation.z = base_rotation + sin(_wind_clock * 0.72 + phase) * amplitude

func configure(layout: Dictionary, race: String, world_width: float, world_depth: float, quality: String, ground_sampler: Callable, model_loader: Callable, pick_shape: Callable, town_hall_level: int = 1, editor_preview: bool = false) -> void:
	_world_width = maxf(world_width, 1.0)
	_world_depth = maxf(world_depth, 1.0)
	_race = race.to_upper()
	_quality = quality
	_ground_sampler = ground_sampler
	_model_loader = model_loader
	_pick_shape = pick_shape
	_town_hall_level = maxi(1, town_hall_level)
	_editor_preview = editor_preview
	_build(layout)

static func is_unlocked_for_town_hall(item: Dictionary, level: int) -> bool:
	return maxi(1, level) >= clampi(int(item.get("requiredTownHallLevel", 1)), 1, 25)

func _build(layout: Dictionary) -> void:
	_swaying_nodes.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var editor: Dictionary = layout.get("editor", {}) if layout.get("editor", {}) is Dictionary else {}
	var layers: Dictionary = editor.get("layers", {}) if editor.get("layers", {}) is Dictionary else {}
	visible = bool(layers.get("decorations", true))
	var scene_objects: Array = layout.get("sceneObjects", []) if layout.get("sceneObjects", []) is Array else []
	var scene_ids := {}
	for item in scene_objects:
		if item is Dictionary and str(item.get("kind", "")) == "decoration":
			scene_ids[str(item.get("id", ""))] = true
			if _editor_preview or is_unlocked_for_town_hall(item, _town_hall_level):
				add_decoration(item)
	var legacy: Array = layout.get("decorations", []) if layout.get("decorations", []) is Array else []
	for item in legacy:
		if item is Dictionary and not scene_ids.has(str(item.get("id", ""))):
			var legacy_item := {"id": item.get("id", "legacy-decoration"), "kind": "decoration", "asset": item.get("asset", "tree"), "x": item.get("x", 0.5), "z": item.get("z", item.get("y", 0.5)), "scale": item.get("scale", 1.0), "rotation": item.get("rotation", 0.0), "source": item.get("source", "manual"), "locked": item.get("locked", false), "requiredTownHallLevel": item.get("requiredTownHallLevel", 1)}
			if _editor_preview or is_unlocked_for_town_hall(legacy_item, _town_hall_level):
				add_decoration(legacy_item)

func add_decoration(item: Dictionary) -> Node3D:
	var asset := str(item.get("asset", "tree"))
	var model := _load_model(_model_path(asset, str(item.get("id", ""))))
	if model == null:
		return null
	if asset in ["tree", "garden", "tree_round"]:
		var wind_strength := 0.012 if _quality == "low" else 0.024 if _quality == "medium" else 0.036
		SURFACE_MATERIALS.apply_wind_to_model(model, wind_strength)
	var x := clampf(float(item.get("x", 0.5)), 0.0, 1.0)
	var z := clampf(float(item.get("z", item.get("y", 0.5))), 0.0, 1.0)
	var scale_value := clampf(float(item.get("scale", 1.0)), 0.1, 3.0)
	var holder := Node3D.new()
	holder.name = "Decoración · " + asset
	holder.position = Vector3((x - 0.5) * _world_width, _ground_height(x, z), (z - 0.5) * _world_depth)
	holder.scale = Vector3.ONE * scale_value * 1.5
	holder.rotation.y = float(item.get("rotation", 0.0))
	holder.set_meta("editor_object", {"id": str(item.get("id", "decoration")), "kind": "decoration", "asset": asset, "name": asset.capitalize(), "x": x, "z": z, "scale": scale_value, "rotation": float(item.get("rotation", 0.0)), "baseScale": 1.5, "locked": bool(item.get("locked", false)), "source": str(item.get("source", "manual")), "requiredTownHallLevel": clampi(int(item.get("requiredTownHallLevel", 1)), 1, 25)})
	add_child(holder)
	if asset in ["tree", "tree_round", "garden"]:
		holder.set_meta("wind_base_rotation", holder.rotation.z)
		holder.set_meta("wind_phase", float(abs(hash(item.get("id", asset))) % 628) / 100.0)
		holder.set_meta("wind_amplitude", 0.018 if _quality == "low" else 0.026 if _quality == "medium" else 0.034)
		_swaying_nodes.append(holder)
	if _race == "ORC" and asset.begins_with("banner"):
		_apply_orc_banner_tint(model)
	holder.add_child(model)
	if _pick_shape.is_valid():
		_pick_shape.call(holder, Vector3.UP * 0.65, 0.8)
	return holder

func _model_path(asset: String, object_id: String) -> String:
	return VOXEL_ASSETS.decoration_path(asset, object_id, _race)

func _apply_orc_banner_tint(model: Node3D) -> void:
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
			material.albedo_color = material.albedo_color * Color(1.14, 1.08, 0.56, 1.0)
			mesh.surface_set_material(surface, material)
		mesh_instance.mesh = mesh

func _load_model(path: String) -> Node3D:
	return _model_loader.call(path) as Node3D if _model_loader.is_valid() else null

func _ground_height(x: float, z: float) -> float:
	return float(_ground_sampler.call(x, z)) if _ground_sampler.is_valid() else 0.0
