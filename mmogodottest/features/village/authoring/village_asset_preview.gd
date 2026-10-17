@tool
extends SubViewportContainer

var _viewport: SubViewport
var _scene_root: Node3D
var _camera: Camera3D
var _model: Node3D
var _spin := 0.0

const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")


func _ready() -> void:
	stretch = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(0.0, 172.0)
	_create_preview_world()


func set_asset(selection: Dictionary) -> void:
	if _scene_root == null:
		_create_preview_world()
	if is_instance_valid(_model):
		_model.free()
	_model = null
	_spin = 0.0
	var asset_path := str(selection.get("assetPath", ""))
	asset_path = VOXEL_ASSETS.optimized_runtime_model(asset_path)
	if asset_path.is_empty() or not ResourceLoader.exists(asset_path):
		return
	var packed := ResourceLoader.load(asset_path) as PackedScene
	if packed == null:
		return
	var instance := packed.instantiate() as Node3D
	if instance == null:
		return
	var source_bounds := _measure_bounds(instance, Transform3D.IDENTITY)
	var largest_dimension := maxf(source_bounds.size.x, maxf(source_bounds.size.y, source_bounds.size.z))
	if largest_dimension <= 0.001:
		instance.free()
		return
	instance.scale = Vector3.ONE * (3.6 / largest_dimension)
	var fitted_bounds := _measure_bounds(instance, Transform3D.IDENTITY)
	instance.position = Vector3(-fitted_bounds.get_center().x, -fitted_bounds.position.y, -fitted_bounds.get_center().z)
	_model = Node3D.new()
	_model.name = "AssetPreviewPivot"
	_scene_root.add_child(_model)
	_model.add_child(instance)
	_camera.size = 5.2
	_camera.look_at_from_position(Vector3(5.5, 4.2, 6.0), Vector3(0.0, 0.85, 0.0))


func _process(delta: float) -> void:
	if is_instance_valid(_model):
		_spin += delta * 0.22
		_model.rotation.y = _spin


func _create_preview_world() -> void:
	if _viewport != null:
		return
	_viewport = SubViewport.new()
	_viewport.name = "AssetPreviewViewport"
	_viewport.size = Vector2i(640, 320)
	_viewport.own_world_3d = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_viewport)
	_scene_root = Node3D.new()
	_scene_root.name = "PreviewWorld"
	_viewport.add_child(_scene_root)
	var environment_node := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#17261f")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#f0e5cf")
	environment.ambient_light_energy = 0.75
	environment_node.environment = environment
	_scene_root.add_child(environment_node)
	var floor := MeshInstance3D.new()
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(100.0, 100.0)
	floor.mesh = floor_mesh
	floor.position.y = -0.045
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color("#3a4636")
	floor_material.roughness = 1.0
	floor.material_override = floor_material
	_scene_root.add_child(floor)
	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-46.0, -30.0, 0.0)
	key_light.light_energy = 1.2
	_scene_root.add_child(key_light)
	var fill_light := DirectionalLight3D.new()
	fill_light.rotation_degrees = Vector3(-20.0, 145.0, 0.0)
	fill_light.light_energy = 0.38
	_scene_root.add_child(fill_light)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 5.2
	_camera.look_at_from_position(Vector3(5.5, 4.2, 6.0), Vector3(0.0, 0.85, 0.0))
	_scene_root.add_child(_camera)
	_camera.current = true


func _measure_bounds(node: Node, parent_transform: Transform3D) -> AABB:
	var node_transform := parent_transform
	if node is Node3D:
		node_transform = parent_transform * (node as Node3D).transform
	var result := AABB()
	var has_bounds := false
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh != null:
			result = node_transform * mesh_instance.get_aabb()
			has_bounds = true
	for child in node.get_children():
		var child_bounds := _measure_bounds(child, node_transform)
		if child_bounds.size == Vector3.ZERO:
			continue
		result = result.merge(child_bounds) if has_bounds else child_bounds
		has_bounds = true
	return result if has_bounds else AABB()
