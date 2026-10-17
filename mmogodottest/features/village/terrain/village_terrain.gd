@tool
extends Node3D

const SURFACE_MATERIALS := preload("res://shared/materials/etheria_surface_materials.gd")
const VILLAGE_COORDINATES := preload("res://features/village/data/village_coordinates.gd")
const VOXEL_CELL_SIZE := 1.15
const VOXEL_HEIGHT_STEP := 0.45
const VOXEL_BASE_Y := -2.25

var terrain_material: ShaderMaterial
var _layout: Dictionary = {}
var _world_width := 42.64
var _world_depth := 26.9
var _extent_multiplier := 4
var _quality := "medium"


func configure(layout: Dictionary, world_width: float, world_depth: float, extent_multiplier: int, quality: String) -> void:
	_layout = layout.duplicate(true)
	_world_width = maxf(world_width, 1.0)
	_world_depth = maxf(world_depth, 1.0)
	_extent_multiplier = clampi(extent_multiplier, 1, 8)
	_quality = quality
	_rebuild()


func set_quality(quality: String) -> void:
	if _quality == quality:
		return
	_quality = quality
	_rebuild()


func _rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var terrain := _layout.get("terrain", {}) as Dictionary
	var resolution := maxi(2, int(terrain.get("resolution", 33)))
	var heights: Array = terrain.get("heights", []) if terrain.get("heights", []) is Array else []
	var source_materials: Array = terrain.get("materials", []) if terrain.get("materials", []) is Array else []
	var extent_width := _world_width * float(_extent_multiplier)
	var extent_depth := _world_depth * float(_extent_multiplier)
	var columns_x := maxi(1, ceili(extent_width / VOXEL_CELL_SIZE))
	var columns_z := maxi(1, ceili(extent_depth / VOXEL_CELL_SIZE))
	var cell_width := extent_width / float(columns_x)
	var cell_depth := extent_depth / float(columns_z)
	var start_x := -extent_width * 0.5
	var start_z := -extent_depth * 0.5
	var cell_heights := PackedFloat32Array()
	var cell_materials := PackedInt32Array()
	cell_heights.resize(columns_x * columns_z)
	cell_materials.resize(columns_x * columns_z)

	for row in range(columns_z):
		for column in range(columns_x):
			var center_x := start_x + (float(column) + 0.5) * cell_width
			var center_z := start_z + (float(row) + 0.5) * cell_depth
			var normalized_x := center_x / _world_width + 0.5
			var normalized_z := center_z / _world_depth + 0.5
			var cell_index := row * columns_x + column
			cell_heights[cell_index] = VILLAGE_COORDINATES.voxel_height_grid(
				_layout, normalized_x, normalized_z, _world_width, _world_depth, _extent_multiplier, VOXEL_CELL_SIZE, VOXEL_HEIGHT_STEP
			)
			cell_materials[cell_index] = _sample_material_index(source_materials, resolution, normalized_x, normalized_z)

	var top_surface := SurfaceTool.new()
	top_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side_surface := SurfaceTool.new()
	side_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_greedy_top_surface(top_surface, cell_heights, cell_materials, columns_x, columns_z, cell_width, cell_depth, start_x, start_z)
	for row in range(columns_z):
		for column in range(columns_x):
			var cell_index := row * columns_x + column
			var height := float(cell_heights[cell_index])
			var x0 := start_x + float(column) * cell_width
			var x1 := x0 + cell_width
			var z0 := start_z + float(row) * cell_depth
			var z1 := z0 + cell_depth
			var material_index := int(cell_materials[cell_index])
			_add_voxel_side(side_surface, x0, x1, z0, z1, height, _neighbor_height(cell_heights, columns_x, columns_z, column + 1, row), Vector3.RIGHT, material_index, column == columns_x - 1)
			_add_voxel_side(side_surface, x0, x1, z0, z1, height, _neighbor_height(cell_heights, columns_x, columns_z, column - 1, row), Vector3.LEFT, material_index, column == 0)
			_add_voxel_side(side_surface, x0, x1, z0, z1, height, _neighbor_height(cell_heights, columns_x, columns_z, column, row + 1), Vector3.BACK, material_index, row == columns_z - 1)
			_add_voxel_side(side_surface, x0, x1, z0, z1, height, _neighbor_height(cell_heights, columns_x, columns_z, column, row - 1), Vector3.FORWARD, material_index, row == 0)

	var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
	var layers: Dictionary = editor.get("layers", {}) if editor.get("layers", {}) is Dictionary else {}
	var terrain_visible := bool(layers.get("terrain", true))
	var top_instance := MeshInstance3D.new()
	top_instance.name = "Superficie voxel · césped"
	top_instance.mesh = top_surface.commit()
	terrain_material = SURFACE_MATERIALS.make_village_ground_material(_quality)
	terrain_material.set_shader_parameter("voxel_grid_origin", Vector2(start_x, start_z))
	terrain_material.set_shader_parameter("voxel_cell_size", Vector2(cell_width, cell_depth))
	terrain_material.set_shader_parameter("voxel_grout_strength", 0.12)
	top_instance.material_override = terrain_material
	top_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_instance.visible = terrain_visible
	add_child(top_instance)

	var side_instance := MeshInstance3D.new()
	side_instance.name = "Bloques voxel · caras y estratos"
	side_instance.mesh = side_surface.commit()
	var side_material := StandardMaterial3D.new()
	side_material.vertex_color_use_as_albedo = true
	side_material.roughness = 1.0
	side_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	side_instance.material_override = side_material
	side_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	side_instance.visible = terrain_visible
	add_child(side_instance)

	var subsoil := MeshInstance3D.new()
	subsoil.name = "Base subterránea"
	var soil_mesh := BoxMesh.new()
	soil_mesh.size = Vector3(extent_width, 4.0, extent_depth)
	subsoil.mesh = soil_mesh
	subsoil.position.y = VOXEL_BASE_Y - 2.0
	var soil_material := StandardMaterial3D.new()
	soil_material.albedo_color = Color("#51422d")
	soil_material.roughness = 1.0
	subsoil.visible = terrain_visible
	subsoil.material_override = soil_material
	add_child(subsoil)


func _build_greedy_top_surface(surface: SurfaceTool, heights: PackedFloat32Array, materials: PackedInt32Array, columns_x: int, columns_z: int, cell_width: float, cell_depth: float, start_x: float, start_z: float) -> void:
	var visited := PackedByteArray()
	visited.resize(columns_x * columns_z)
	visited.fill(0)
	for row in range(columns_z):
		for column in range(columns_x):
			var first_index := row * columns_x + column
			if visited[first_index] != 0:
				continue
			var height := float(heights[first_index])
			var material_index := int(materials[first_index])
			var rectangle_width := 1
			while column + rectangle_width < columns_x:
				var candidate_index := row * columns_x + column + rectangle_width
				if visited[candidate_index] != 0 or int(materials[candidate_index]) != material_index or not is_equal_approx(float(heights[candidate_index]), height):
					break
				rectangle_width += 1
			var rectangle_depth := 1
			while row + rectangle_depth < columns_z:
				var can_extend := true
				for offset_x in range(rectangle_width):
					var candidate_index := (row + rectangle_depth) * columns_x + column + offset_x
					if visited[candidate_index] != 0 or int(materials[candidate_index]) != material_index or not is_equal_approx(float(heights[candidate_index]), height):
						can_extend = false
						break
				if not can_extend:
					break
				rectangle_depth += 1
			for offset_z in range(rectangle_depth):
				for offset_x in range(rectangle_width):
					var cell_column := column + offset_x
					var cell_row := row + offset_z
					visited[cell_row * columns_x + cell_column] = 1
			var x0 := start_x + float(column) * cell_width
			var x1 := start_x + float(column + rectangle_width) * cell_width
			var z0 := start_z + float(row) * cell_depth
			var z1 := start_z + float(row + rectangle_depth) * cell_depth
			_add_quad(surface, Vector3(x0, height, z0), Vector3(x0, height, z1), Vector3(x1, height, z0), Vector3(x1, height, z1), Vector3.UP, _terrain_material_color(material_index), material_index)


func _add_voxel_side(surface: SurfaceTool, x0: float, x1: float, z0: float, z1: float, top_y: float, neighbor_y: float, face: Vector3, material_index: int, is_outer_edge: bool) -> void:
	var lower_y := VOXEL_BASE_Y if is_outer_edge else maxf(neighbor_y, VOXEL_BASE_Y)
	if top_y <= lower_y + 0.001:
		return
	var cursor := top_y
	var lip_bottom := maxf(lower_y, top_y - 0.14)
	_add_side_band(surface, x0, x1, z0, z1, cursor, lip_bottom, face, _grass_edge_color(material_index))
	cursor = lip_bottom
	var layer := 0
	while cursor > lower_y + 0.001:
		var band_bottom := maxf(lower_y, cursor - VOXEL_HEIGHT_STEP)
		_add_side_band(surface, x0, x1, z0, z1, cursor, band_bottom, face, _soil_band_color(material_index, layer))
		cursor = band_bottom
		layer += 1


func _add_side_band(surface: SurfaceTool, x0: float, x1: float, z0: float, z1: float, top_y: float, bottom_y: float, face: Vector3, color: Color) -> void:
	var top_a: Vector3
	var top_b: Vector3
	var bottom_a: Vector3
	var bottom_b: Vector3
	if face == Vector3.RIGHT:
		top_a = Vector3(x1, top_y, z0)
		top_b = Vector3(x1, top_y, z1)
		bottom_a = Vector3(x1, bottom_y, z0)
		bottom_b = Vector3(x1, bottom_y, z1)
	elif face == Vector3.LEFT:
		top_a = Vector3(x0, top_y, z1)
		top_b = Vector3(x0, top_y, z0)
		bottom_a = Vector3(x0, bottom_y, z1)
		bottom_b = Vector3(x0, bottom_y, z0)
	elif face == Vector3.BACK:
		top_a = Vector3(x1, top_y, z1)
		top_b = Vector3(x0, top_y, z1)
		bottom_a = Vector3(x1, bottom_y, z1)
		bottom_b = Vector3(x0, bottom_y, z1)
	else:
		top_a = Vector3(x0, top_y, z0)
		top_b = Vector3(x1, top_y, z0)
		bottom_a = Vector3(x0, bottom_y, z0)
		bottom_b = Vector3(x1, bottom_y, z0)
	_add_quad(surface, top_a, top_b, bottom_a, bottom_b, face, color)


func _add_quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color, surface_index: int = -1) -> void:
	var encoded_color := color
	if surface_index >= 0:
		encoded_color.a = float(clampi(surface_index, 0, 4)) / 4.0
	for vertex in [a, b, c, c, b, d]:
		surface.set_normal(normal)
		surface.set_color(encoded_color)
		surface.add_vertex(vertex)


func _neighbor_height(heights: PackedFloat32Array, columns_x: int, columns_z: int, column: int, row: int) -> float:
	if column < 0 or column >= columns_x or row < 0 or row >= columns_z:
		return VOXEL_BASE_Y
	return float(heights[row * columns_x + column])


func _sample_material_index(materials: Array, resolution: int, normalized_x: float, normalized_z: float) -> int:
	var expected_size := resolution * resolution
	if materials.size() < expected_size:
		return 0
	var column := clampi(roundi(clampf(normalized_x, 0.0, 1.0) * float(resolution - 1)), 0, resolution - 1)
	var row := clampi(roundi(clampf(normalized_z, 0.0, 1.0) * float(resolution - 1)), 0, resolution - 1)
	return int(materials[row * resolution + column])


func _terrain_material_color(index: int) -> Color:
	match index:
		1: return Color("#92724f")
		2: return Color("#999684")
		3: return Color("#715f48")
		4: return Color("#8a795d")
		_: return Color("#71884d")


func _grass_edge_color(material_index: int) -> Color:
	var grass_color := _terrain_material_color(material_index)
	if material_index == 2:
		return grass_color.darkened(0.28)
	return grass_color.darkened(0.2)


func _soil_band_color(material_index: int, layer: int) -> Color:
	var base := Color("#67523a") if material_index != 2 else Color("#66645e")
	var alternate := Color("#735b3c") if material_index != 2 else Color("#77746b")
	return alternate if layer % 2 == 0 else base
