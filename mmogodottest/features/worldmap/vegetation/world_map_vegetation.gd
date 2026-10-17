@tool
extends Node3D

const NATURE_ROOT := "res://assets/3d/quaternius-stylized-nature/glTF/"
const VOXEL_NATURE_ROOT := "res://assets/3d/etheria-village-voxel/vox/dhil/Nature/"
const OPTIMIZED_VOXEL_NATURE_ROOT := "res://assets/optimized/gltfpack-v1.3/etheria-village-voxel/vox/dhil/Nature/"
const VOXEL_NATURE_HEIGHTS := [0.60, 0.60, 0.60, 0.60, 0.72, 0.96, 0.84, 0.96]
const SURFACE_MATERIALS := preload("res://shared/materials/etheria_surface_materials.gd")
const TERRAIN_CHUNK_CELLS := 64
const CULLING_SECTOR_CHUNKS := 4

var _batches: Dictionary = {}
var _last_signature := ""
var _last_center := Vector2.INF
var _last_update_msec := 0

func update(
	terrain: Dictionary,
	decorations: Array,
	camera_center: Vector2,
	zoom: float,
	graphics_quality: String,
	nature_limit: int,
	height_provider: Callable,
	asset_loader: Callable,
	force: bool = false
) -> void:
	if terrain.is_empty():
		return
	var now := Time.get_ticks_msec()
	if not force and now - _last_update_msec < 650:
		return
	if not force and _last_center != Vector2.INF and _last_center.distance_to(camera_center) < 950.0:
		return
	_last_update_msec = now
	_last_center = camera_center
	if decorations.is_empty():
		_clear_batches()
		_last_signature = ""
		return
	var sorted := decorations.duplicate()
	sorted.sort_custom(func(a: Variant, b: Variant) -> bool:
		if not a is Dictionary:
			return false
		if not b is Dictionary:
			return true
		var ax := float(a.get("x", 0)) - camera_center.x
		var az := float(a.get("y", 0)) - camera_center.y
		var bx := float(b.get("x", 0)) - camera_center.x
		var bz := float(b.get("y", 0)) - camera_center.y
		return ax * ax + az * az < bx * bx + bz * bz
	)
	var limit := mini(sorted.size(), nature_limit)
	if OS.has_feature("mobile") or OS.has_feature("web_android"):
		limit = mini(limit, 96)
	if zoom < 0.055:
		limit = mini(limit, 36)
	elif zoom < 0.12:
		limit = mini(limit, 88)
	var groups: Dictionary = {}
	var signature_parts := PackedStringArray()
	for index in range(limit):
		var item: Variant = sorted[index]
		if not item is Dictionary:
			continue
		var decoration: Dictionary = item
		var decoration_id := str(decoration.get("id", index))
		var kind := str(decoration.get("kind", "pine"))
		var asset := _voxel_nature_asset(kind, decoration_id)
		var path := str(asset.get("path", ""))
		var scale := float(asset.get("scale", 1.0)) * clampf(float(decoration.get("scale", 1.0)), 0.1, 10.0)
		if not ResourceLoader.exists(path):
			path = NATURE_ROOT + ("Rock_Medium_1.gltf" if kind == "rock" else "CommonTree_1.gltf" if kind == "broadleaf" else "Bush_Common.gltf" if kind in ["bush", "grass"] else "CommonTree_3.gltf")
			scale = 9.0 if kind == "rock" else 27.0 if kind == "broadleaf" else 11.0 if kind == "bush" else 7.0 if kind == "grass" else 31.0
		var x := float(decoration.get("x", 0))
		var z := float(decoration.get("y", 0))
		var rotation := deg_to_rad(float(decoration.get("rotation", float(hash(decoration_id) & 1023) / 1023.0 * 360.0)))
		scale *= 0.84 + float(hash(decoration_id + "scale") & 255) / 255.0 * 0.32
		var height := float(height_provider.call(x, z))
		var placement := Transform3D(Basis(Vector3.UP, rotation).scaled(Vector3.ONE * scale), Vector3(x, height, z))
		var sector := _sector_key(terrain, x, z)
		var batch_key := path + "|" + sector
		var group: Dictionary = groups.get(batch_key, {"path": path, "sector": sector, "transforms": []})
		var transforms: Array = group.get("transforms", [])
		transforms.append(placement)
		group["transforms"] = transforms
		groups[batch_key] = group
		signature_parts.append("%s:%s:%s:%.1f:%.1f:%.2f" % [decoration_id, path, sector, x, z, scale])
	var signature := "|".join(signature_parts)
	if signature == _last_signature:
		return
	_clear_batches()
	_last_signature = signature
	var models_by_path: Dictionary = {}
	var failed_paths: Dictionary = {}
	for batch_key_variant in groups.keys():
		var batch_key := str(batch_key_variant)
		var group: Dictionary = groups[batch_key]
		var path := str(group.get("path", ""))
		if failed_paths.has(path):
			continue
		var model := models_by_path.get(path) as Node3D
		if model == null:
			model = asset_loader.call(path) as Node3D
			if model == null:
				failed_paths[path] = true
				continue
			models_by_path[path] = model
		var transforms: Array = group.get("transforms", [])
		var batch := Node3D.new()
		batch.name = "Vegetación instanciada · %s · %s" % [path.get_file().get_basename(), str(group.get("sector", "0:0"))]
		batch.set_meta("world_sector_key", str(group.get("sector", "0:0")))
		add_child(batch)
		var mesh_nodes: Array[MeshInstance3D] = []
		if model is MeshInstance3D:
			mesh_nodes.append(model as MeshInstance3D)
		for candidate in model.find_children("*", "MeshInstance3D", true, false):
			mesh_nodes.append(candidate as MeshInstance3D)
		for mesh_node in mesh_nodes:
			_add_mesh_batch(batch, model, mesh_node, transforms, graphics_quality)
		if batch.get_child_count() == 0:
			batch.queue_free()
		else:
			_batches[batch_key] = batch
	for model in models_by_path.values():
		if is_instance_valid(model):
			model.free()

func _sector_key(terrain: Dictionary, x: float, z: float) -> String:
	var width := maxf(float(terrain.get("width", 1.0)), 1.0)
	var depth := maxf(float(terrain.get("height", 1.0)), 1.0)
	var columns := maxi(int(terrain.get("cols", 2)), 2)
	var rows := maxi(int(terrain.get("rows", 2)), 2)
	var sector_width := maxf(width / float(columns - 1) * TERRAIN_CHUNK_CELLS * CULLING_SECTOR_CHUNKS, 1.0)
	var sector_depth := maxf(depth / float(rows - 1) * TERRAIN_CHUNK_CELLS * CULLING_SECTOR_CHUNKS, 1.0)
	var sector_x := floori((x + width * 0.5) / sector_width)
	var sector_z := floori((z + depth * 0.5) / sector_depth)
	return "%d:%d" % [sector_x, sector_z]

func clear() -> void:
	_clear_batches()
	_last_signature = ""
	_last_center = Vector2.INF
	_last_update_msec = 0

func _clear_batches() -> void:
	for batch_variant in _batches.values():
		var batch := batch_variant as Node3D
		if is_instance_valid(batch):
			if batch.get_parent() != null:
				batch.get_parent().remove_child(batch)
			batch.queue_free()
	_batches.clear()

func _add_mesh_batch(parent: Node3D, model_root: Node3D, source: MeshInstance3D, placements: Array, graphics_quality: String) -> void:
	if source.mesh == null or placements.is_empty():
		return
	var mesh := source.mesh.duplicate() as Mesh
	if mesh == null:
		return
	for surface in range(mesh.get_surface_count()):
		var override_material := source.get_surface_override_material(surface)
		if override_material != null:
			mesh.surface_set_material(surface, override_material)
	if not str(source.name).to_lower().contains("rock"):
		var wind_strength := 0.012 if graphics_quality == "low" else 0.027 if graphics_quality == "medium" else 0.039
		SURFACE_MATERIALS.windify_mesh(mesh, wind_strength)
	var mesh_transform := _local_transform(model_root, source)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = placements.size()
	multimesh.visible_instance_count = placements.size()
	var local_bounds := AABB()
	var has_bounds := false
	var mesh_bounds := mesh.get_aabb()
	for index in range(placements.size()):
		var instance_transform: Transform3D = placements[index] * mesh_transform
		multimesh.set_instance_transform(index, instance_transform)
		var bounds := _transform_aabb(mesh_bounds, instance_transform)
		local_bounds = bounds if not has_bounds else local_bounds.merge(bounds)
		has_bounds = true
	var instance := MultiMeshInstance3D.new()
	instance.name = "Malla " + str(source.name)
	instance.multimesh = multimesh
	instance.material_override = source.material_override
	instance.cast_shadow = source.cast_shadow
	if has_bounds:
		instance.custom_aabb = local_bounds.grow(1.0)
	parent.add_child(instance)

func _transform_aabb(bounds: AABB, transform: Transform3D) -> AABB:
	var result := AABB(transform * bounds.position, Vector3.ZERO)
	for x in range(2):
		for y in range(2):
			for z in range(2):
				var corner := bounds.position + Vector3(bounds.size.x * x, bounds.size.y * y, bounds.size.z * z)
				result = result.expand(transform * corner)
	return result

func _local_transform(model_root: Node3D, node: Node3D) -> Transform3D:
	if node == model_root:
		return Transform3D.IDENTITY
	var transform := node.transform
	var ancestor := node.get_parent()
	while ancestor != null and ancestor != model_root:
		if ancestor is Node3D:
			transform = (ancestor as Node3D).transform * transform
		ancestor = ancestor.get_parent()
	return transform

static func _voxel_nature_asset(kind: String, object_id: String) -> Dictionary:
	var candidates: Array[int]
	var target_height := 210.0
	match kind:
		"broadleaf":
			candidates = [4, 5]
			target_height = 220.0
		"rock":
			candidates = [6, 7]
			target_height = 62.0
		"bush":
			candidates = [0, 1, 2, 3, 4]
			target_height = 58.0
		"grass":
			candidates = [0, 1, 2, 3]
			target_height = 30.0
		_:
			candidates = [0, 1, 2, 3, 5, 7]
	var variant := candidates[absi(hash(object_id)) % candidates.size()]
	var source_height := float(VOXEL_NATURE_HEIGHTS[variant])
	var filename := "Nature-%d" % variant
	var optimized_path := OPTIMIZED_VOXEL_NATURE_ROOT + filename + ".opt.glb"
	var source_path := VOXEL_NATURE_ROOT + filename + ".glb"
	return {
		"path": optimized_path if ResourceLoader.exists(optimized_path) else source_path,
		"scale": target_height / maxf(source_height, 0.01)
	}
