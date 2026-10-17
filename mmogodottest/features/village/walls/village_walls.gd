@tool
extends Node3D

const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")
const SURFACE_MATERIALS := preload("res://shared/materials/etheria_surface_materials.gd")

var _model_loader: Callable
var _bounds_provider: Callable
var _quality := "medium"

func configure(wall_data: Dictionary, world_width: float, world_depth: float, model_loader: Callable, bounds_provider: Callable, quality: String, editor_preview: bool) -> void:
	_model_loader = model_loader
	_bounds_provider = bounds_provider
	_quality = quality
	_build(wall_data, world_width, world_depth, editor_preview)

func _build(data: Dictionary, world_width: float, world_depth: float, editor_preview: bool) -> void:
	if not bool(data.get("enabled", false)):
		return
	var clearance_x := clampf(float(data.get("clearanceX", 1.4)), 0.5, world_width * 0.35)
	var clearance_z := clampf(float(data.get("clearanceZ", 1.3)), 0.5, world_depth * 0.35)
	var wall_width := clampf(float(data.get("width", world_width * 0.78)), 8.0, world_width - clearance_x * 2.0)
	var wall_depth := clampf(float(data.get("depth", world_depth * 0.78)), 6.0, world_depth - clearance_z * 2.0)
	var wall_height := clampf(float(data.get("height", 1.8)), 0.8, 5.0)
	var thickness := clampf(float(data.get("thickness", 0.72)), 0.2, 1.6)
	var center_x := clampf(float(data.get("x", 0.5)), 0.0, 1.0)
	var center_z := clampf(float(data.get("z", 0.5)), 0.0, 1.0)
	var gate_side := str(data.get("gateSide", "south")).to_lower()
	var gate_offset := clampf(float(data.get("gateOffset", 0.0)), -0.75, 0.75)
	var wall := Node3D.new()
	wall.name = "Muralla"
	wall.position = Vector3((center_x - 0.5) * world_width, 0.0, (center_z - 0.5) * world_depth)
	wall.rotation.y = float(data.get("rotation", 0.0))
	wall.set_meta("editor_object", {"id": "wall-main", "kind": "wall", "name": "Muralla", "x": center_x, "z": center_z, "width": wall_width, "depth": wall_depth, "height": wall_height, "thickness": thickness, "rotation": wall.rotation.y, "baseWidth": wall_width, "baseDepth": wall_depth, "scale": 1.0})
	add_child(wall)
	for side in ["north", "east", "south", "west"]:
		_add_wall_side(wall, str(side), wall_width, wall_depth, wall_height, thickness, gate_side, gate_offset)
	# The Quaternius modules are full-width wall segments. Perpendicular side
	# segments meet at their endpoints and overlap by their own thickness, so
	# separate corner props would create oversized duplicate geometry.
	if editor_preview:
		_add_editor_pick_shape(wall, Vector3.UP * wall_height, maxf(wall_width, wall_depth) * 0.5)

func _add_wall_side(wall: Node3D, side: String, wall_width: float, wall_depth: float, wall_height: float, thickness: float, gate_side: String, gate_offset: float) -> void:
	var horizontal := side == "north" or side == "south"
	var span := wall_width if horizontal else wall_depth
	var fixed := -wall_depth * 0.5 if side == "north" else wall_depth * 0.5 if side == "south" else -wall_width * 0.5 if side == "west" else wall_width * 0.5
	var segment_count := maxi(1, ceili(span / 2.0))
	var segment_length := span / float(segment_count)
	var gate_position := gate_offset * span * 0.5
	var gate_index := clampi(roundi((gate_position + span * 0.5) / segment_length - 0.5), 0, segment_count - 1)
	var rotation := 0.0 if horizontal else PI * 0.5
	for index in range(segment_count):
		var along := -span * 0.5 + (float(index) + 0.5) * segment_length
		var center := Vector3(along, wall_height * 0.5, fixed) if horizontal else Vector3(fixed, wall_height * 0.5, along)
		var is_gate := side == gate_side and index == gate_index
		var path := VOXEL_ASSETS.wall_gate() if is_gate else VOXEL_ASSETS.wall_straight()
		var prototype := _load_model(path)
		if prototype == null:
			continue
		var bounds: AABB = _bounds_provider.call(prototype, Transform3D.IDENTITY)
		prototype.free()
		var scale := Vector3(segment_length / maxf(bounds.size.x, 0.001), wall_height / maxf(bounds.size.y, 0.001), thickness / maxf(bounds.size.z, 0.001))
		_add_centered_asset(wall, path, "Portón de muralla" if is_gate else "Tramo de muralla", center, scale, rotation)

func _add_centered_asset(parent: Node3D, path: String, node_name: String, center: Vector3, model_scale: Vector3, rotation: float) -> void:
	var model := _load_model(path)
	if model == null:
		return
	model.name = node_name
	model.scale = model_scale
	model.rotation.y = rotation
	parent.add_child(model)
	var bounds: AABB = _bounds_provider.call(model, Transform3D.IDENTITY)
	if bounds.size == Vector3.ZERO:
		return
	model.position += center - bounds.get_center()
	if node_name == "Tramo de muralla":
		var footing := MeshInstance3D.new()
		footing.name = "Zócalo de piedra PBR"
		var box := BoxMesh.new()
		box.size = Vector3(maxf(bounds.size.x * 0.96, 0.55), 0.13, maxf(bounds.size.z * 1.32, 0.48))
		footing.mesh = box
		footing.position = Vector3(center.x, center.y - bounds.size.y * 0.5 + 0.065, center.z)
		footing.material_override = SURFACE_MATERIALS.make_wall_footing_material(_quality)
		parent.add_child(footing)

func _load_model(path: String) -> Node3D:
	if not _model_loader.is_valid():
		return null
	var model: Variant = _model_loader.call(path)
	return model as Node3D if model is Node3D else null

func _add_editor_pick_shape(parent: Node3D, local_position: Vector3, radius: float) -> void:
	var body := StaticBody3D.new()
	body.name = "Selector de editor"
	body.collision_layer = 2
	body.collision_mask = 0
	var collision := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	collision.shape = sphere
	collision.position = local_position
	body.add_child(collision)
	parent.add_child(body)
