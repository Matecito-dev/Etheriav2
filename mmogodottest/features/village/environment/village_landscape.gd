@tool
extends Node3D

const QUATERNIUS_ROOT := "res://assets/3d/quaternius-stylized-nature/glTF/"
const LANDSCAPE_ASSETS := [
	QUATERNIUS_ROOT + "CommonTree_1.gltf", QUATERNIUS_ROOT + "CommonTree_2.gltf", QUATERNIUS_ROOT + "CommonTree_3.gltf"
]

var _world_width := 42.64
var _world_depth := 26.9
var _ground_sampler: Callable
var _model_loader: Callable
var _generated_transforms_by_asset: Dictionary = {}

func configure(layout: Dictionary, world_width: float, world_depth: float, ground_sampler: Callable, model_loader: Callable) -> void:
	_world_width = maxf(world_width, 1.0)
	_world_depth = maxf(world_depth, 1.0)
	_ground_sampler = ground_sampler
	_model_loader = model_loader
	_build(layout)

func _build(layout: Dictionary) -> void:
	_generated_transforms_by_asset.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var environment_data: Dictionary = layout.get("environment", {}) if layout.get("environment", {}) is Dictionary else {}
	visible = bool(environment_data.get("enabled", true))
	if not visible:
		return
	var editor: Dictionary = layout.get("editor", {}) if layout.get("editor", {}) is Dictionary else {}
	var layers: Dictionary = editor.get("layers", {}) if editor.get("layers", {}) is Dictionary else {}
	visible = bool(layers.get("terrain", true))
	if not visible:
		return

	var density := clampf(float(environment_data.get("density", 0.92)), 0.35, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(environment_data.get("seed", 481731))
	var transforms_by_asset: Dictionary = {}
	var half_width := _world_width * 0.5
	var half_depth := _world_depth * 0.5
	for side in range(4):
		var base_slots := 6 if side < 2 else 4
		var slot_count := maxi(3, roundi(float(base_slots) * density))
		for index in range(slot_count):
			# Keep the forest outside the wall's silhouette and jitter the regular
			# slots so the settlement does not read as a planted row of trees.
			var t := clampf((float(index) + 0.5) / float(slot_count) * 2.0 - 1.0 + rng.randf_range(-0.11, 0.11), -0.98, 0.98)
			var x := 0.0
			var z := 0.0
			if side < 2:
				x = t * (half_width + 5.4)
				z = (-1.0 if side == 0 else 1.0) * (half_depth + rng.randf_range(8.0, 10.0))
			else:
				x = (-1.0 if side == 2 else 1.0) * (half_width + rng.randf_range(7.2, 9.0))
				z = t * (half_depth + 0.2)
			var asset_path: String = LANDSCAPE_ASSETS[rng.randi_range(0, LANDSCAPE_ASSETS.size() - 1)]
			if not ResourceLoader.exists(asset_path):
				continue
			var scale_value := rng.randf_range(0.95, 1.32)
			# Keep coordinates beyond the playable yard so backdrop trees sample
			# the same deterministic voxel hills as the extended terrain mesh.
			var normalized_x := x / _world_width + 0.5
			var normalized_z := z / _world_depth + 0.5
			var ground_height := _ground_height(normalized_x, normalized_z)
			var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * scale_value)
			var transform := Transform3D(basis, Vector3(x, ground_height - 0.02, z))
			var instances: Array = transforms_by_asset.get(asset_path, [])
			instances.append(transform)
			transforms_by_asset[asset_path] = instances

	for asset_path in transforms_by_asset:
		_generated_transforms_by_asset[str(asset_path)] = transforms_by_asset[asset_path].duplicate()
		_add_landscape_multimesh(str(asset_path), transforms_by_asset[asset_path])

func get_generated_instance_transforms() -> Dictionary:
	return _generated_transforms_by_asset.duplicate(true)

func _add_landscape_multimesh(asset_path: String, transforms: Array) -> void:
	if transforms.is_empty() or not _model_loader.is_valid():
		return
	var prototype := _model_loader.call(asset_path) as Node3D
	if prototype == null:
		return
	var mesh_sources: Array[Dictionary] = []
	_collect_mesh_sources(prototype, Transform3D.IDENTITY, mesh_sources)
	if mesh_sources.is_empty():
		prototype.free()
		return
	var mesh_index := 0
	for source in mesh_sources:
		var source_mesh := source.get("mesh") as Mesh
		if source_mesh == null:
			continue
		var mesh := source_mesh.duplicate() as Mesh
		var override_material := source.get("materialOverride") as Material
		if override_material != null:
			for surface_index in range(mesh.get_surface_count()):
				mesh.surface_set_material(surface_index, override_material)
		else:
			var surface_materials: Array = source.get("surfaceMaterials", [])
			for surface_index in range(mini(mesh.get_surface_count(), surface_materials.size())):
				var surface_material := surface_materials[surface_index] as Material
				if surface_material != null:
					mesh.surface_set_material(surface_index, surface_material)
		var source_transform: Transform3D = source.get("transform", Transform3D.IDENTITY)
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = mesh
		multimesh.instance_count = transforms.size()
		multimesh.visible_instance_count = transforms.size()
		for index in range(transforms.size()):
			var asset_transform: Transform3D = transforms[index]
			multimesh.set_instance_transform(index, asset_transform * source_transform)
		multimesh.custom_aabb = AABB(Vector3(-_world_width * 0.8, -2.0, -_world_depth * 0.8), Vector3(_world_width * 1.6, 18.0, _world_depth * 1.6))
		var landscape := MultiMeshInstance3D.new()
		landscape.name = "Paisaje · %s · %02d" % [asset_path.get_file().get_basename(), mesh_index + 1]
		landscape.multimesh = multimesh
		landscape.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		landscape.lod_bias = 1.5
		landscape.set_meta("sourceAssetPath", asset_path)
		landscape.set_meta("sourceMeshIndex", mesh_index)
		landscape.set_meta("sourceMeshCount", mesh_sources.size())
		add_child(landscape)
		mesh_index += 1
	prototype.free()

func _collect_mesh_sources(node: Node, parent_transform: Transform3D, output: Array[Dictionary]) -> void:
	var node_transform := parent_transform
	if node is Node3D:
		node_transform = parent_transform * (node as Node3D).transform
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.visible and mesh_instance.mesh != null:
			var materials: Array[Material] = []
			for surface_index in range(mesh_instance.mesh.get_surface_count()):
				materials.append(mesh_instance.get_active_material(surface_index))
			output.append({
				"mesh": mesh_instance.mesh,
				"transform": node_transform,
				"materialOverride": mesh_instance.material_override,
				"surfaceMaterials": materials
			})
	for child in node.get_children():
		_collect_mesh_sources(child, node_transform, output)

func _ground_height(x: float, z: float) -> float:
	return float(_ground_sampler.call(x, z)) if _ground_sampler.is_valid() else 0.0
