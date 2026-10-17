extends RefCounted

const CHUNK_CELLS := 64
const HEIGHT_SCALE := 12.0
const VOXEL_HEIGHT_BYTE_STEP := 2
const BASE_FLOOR_HEIGHT := -48.0
const TERRAIN_COLORS := [
	Color(0.32, 0.47, 0.22), Color(0.16, 0.34, 0.18), Color(0.42, 0.43, 0.40),
	Color(0.10, 0.31, 0.37), Color(0.48, 0.36, 0.20), Color(0.50, 0.52, 0.33),
	Color(0.65, 0.52, 0.29), Color(0.28, 0.34, 0.20), Color(0.56, 0.60, 0.55),
	Color(0.42, 0.45, 0.24), Color(0.10, 0.27, 0.13), Color(0.56, 0.52, 0.25), Color(0.18, 0.31, 0.25)
]

## Builds flat-topped voxel columns. A cell's height is sampled from the
## authoritative terrain grid and quantized identically at every LOD.
static func build_chunk_arrays(terrain_data: Dictionary, cx: int, cy: int, requested_step: int) -> Dictionary:
	var cols := int(terrain_data.get("cols", 0))
	var rows := int(terrain_data.get("rows", 0))
	if cols < 2 or rows < 2:
		return {}
	var heights: PackedByteArray = terrain_data.get("heights", PackedByteArray())
	var cells: PackedByteArray = terrain_data.get("cells", PackedByteArray())
	var moisture: PackedByteArray = terrain_data.get("moisture", PackedByteArray())
	var flows: PackedByteArray = terrain_data.get("river_flow", PackedByteArray())
	var lakes: PackedByteArray = terrain_data.get("lake_mask", PackedByteArray())
	var sample_count := cols * rows
	if heights.size() < sample_count or cells.size() < sample_count or moisture.size() < sample_count:
		return {}
	var chunk_local := bool(terrain_data.get("chunk_local", false))
	var global_cols := int(terrain_data.get("global_cols", cols))
	var global_rows := int(terrain_data.get("global_rows", rows))
	var origin_col := int(terrain_data.get("origin_col", 0))
	var origin_row := int(terrain_data.get("origin_row", 0))
	var data_step := maxi(int(terrain_data.get("sample_step", terrain_data.get("lod_hint", 1))) if chunk_local else 1, 1)
	var sample_stride := maxi(1, ceili(float(requested_step) / float(data_step)))
	var start_col := int(terrain_data.get("local_chunk_col", 0)) if chunk_local else maxi(cx * CHUNK_CELLS, 0)
	var start_row := int(terrain_data.get("local_chunk_row", 0)) if chunk_local else maxi(cy * CHUNK_CELLS, 0)
	var chunk_width := mini(CHUNK_CELLS, global_cols - 1 - cx * CHUNK_CELLS)
	var chunk_height := mini(CHUNK_CELLS, global_rows - 1 - cy * CHUNK_CELLS)
	var sample_chunk_width := ceili(float(chunk_width) / float(data_step))
	var sample_chunk_height := ceili(float(chunk_height) / float(data_step))
	var end_col := mini(cols - 1, start_col + sample_chunk_width) if chunk_local else mini(cols - 1, start_col + CHUNK_CELLS)
	var end_row := mini(rows - 1, start_row + sample_chunk_height) if chunk_local else mini(rows - 1, start_row + CHUNK_CELLS)
	if chunk_width <= 0 or chunk_height <= 0 or start_col >= cols - 1 or start_row >= rows - 1:
		return {}

	var width := float(terrain_data.get("width", 0.0))
	var depth := float(terrain_data.get("height", 0.0))
	if width <= 0.0 or depth <= 0.0:
		return {}
	var seed_value := int(terrain_data.get("seed", 0))

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uvs_2 := PackedVector2Array()
	var indices := PackedInt32Array()
	var water_vertices := PackedVector3Array()
	var water_indices := PackedInt32Array()

	for row_start in range(start_row, end_row, sample_stride):
		var row_end := mini(row_start + sample_stride, end_row)
		var sample_row := row_start + int((row_end - row_start) / 2)
		var global_row_start := _global_sample_position(origin_row, row_start, data_step, global_rows) if chunk_local else row_start
		var global_row_end := _global_sample_position(origin_row, row_end, data_step, global_rows) if chunk_local else row_end
		var global_sample_row := _global_sample_position(origin_row, sample_row, data_step, global_rows) if chunk_local else sample_row
		var z0 := _world_z(global_row_start, global_rows, depth)
		var z1 := _world_z(global_row_end, global_rows, depth)
		for col_start in range(start_col, end_col, sample_stride):
			var col_end := mini(col_start + sample_stride, end_col)
			var sample_col := col_start + int((col_end - col_start) / 2)
			var sample_index := sample_row * cols + sample_col
			var height_byte := int(heights[sample_index])
			var top_y := quantize_height(height_byte)
			var global_col_start := _global_sample_position(origin_col, col_start, data_step, global_cols) if chunk_local else col_start
			var global_col_end := _global_sample_position(origin_col, col_end, data_step, global_cols) if chunk_local else col_end
			var global_sample_col := _global_sample_position(origin_col, sample_col, data_step, global_cols) if chunk_local else sample_col
			var global_sample_index := global_sample_row * global_cols + global_sample_col
			var biome_code := int(cells[sample_index])
			var moisture_byte := int(moisture[sample_index])
			var surface_data := Vector2(float(clampi(biome_code, 0, 12)) / 12.0, float(moisture_byte) / 255.0)
			var water_proximity := _water_proximity(flows, lakes, cols, rows, sample_col, sample_row)
			var top_color := terrain_color(biome_code, height_byte, moisture_byte, global_sample_index, seed_value)
			var side_color := top_color.darkened(0.20)
			var x0 := _world_x(global_col_start, global_cols, width)
			var x1 := _world_x(global_col_end, global_cols, width)

			_append_quad(
				vertices, normals, colors, uvs, uvs_2, indices,
				Vector3(x0, top_y, z0), Vector3(x0, top_y, z1),
				Vector3(x1, top_y, z0), Vector3(x1, top_y, z1),
				Vector3.UP, top_color, surface_data, water_proximity
			)

			var left_height := _neighbor_height(heights, cols, rows, sample_col - sample_stride, sample_row)
			if global_col_start == 0:
				left_height = BASE_FLOOR_HEIGHT
			if top_y > left_height:
				_append_quad(
					vertices, normals, colors, uvs, uvs_2, indices,
					Vector3(x0, top_y, z0), Vector3(x0, left_height, z0),
					Vector3(x0, top_y, z1), Vector3(x0, left_height, z1),
					Vector3(-1, 0, 0), side_color, surface_data, water_proximity
				)

			var right_height := _neighbor_height(heights, cols, rows, sample_col + sample_stride, sample_row)
			if global_col_end == global_cols - 1:
				right_height = BASE_FLOOR_HEIGHT
			if top_y > right_height:
				_append_quad(
					vertices, normals, colors, uvs, uvs_2, indices,
					Vector3(x1, top_y, z0), Vector3(x1, top_y, z1),
					Vector3(x1, right_height, z0), Vector3(x1, right_height, z1),
					Vector3(1, 0, 0), side_color, surface_data, water_proximity
				)

			var north_height := _neighbor_height(heights, cols, rows, sample_col, sample_row - sample_stride)
			if global_row_start == 0:
				north_height = BASE_FLOOR_HEIGHT
			if top_y > north_height:
				_append_quad(
					vertices, normals, colors, uvs, uvs_2, indices,
					Vector3(x0, top_y, z0), Vector3(x1, top_y, z0),
					Vector3(x0, north_height, z0), Vector3(x1, north_height, z0),
					Vector3(0, 0, -1), side_color, surface_data, water_proximity
				)

			var south_height := _neighbor_height(heights, cols, rows, sample_col, sample_row + sample_stride)
			if global_row_end == global_rows - 1:
				south_height = BASE_FLOOR_HEIGHT
			if top_y > south_height:
				_append_quad(
					vertices, normals, colors, uvs, uvs_2, indices,
					Vector3(x0, top_y, z1), Vector3(x0, south_height, z1),
					Vector3(x1, top_y, z1), Vector3(x1, south_height, z1),
					Vector3(0, 0, 1), side_color, surface_data, water_proximity
				)

			if flows.size() < sample_count or lakes.size() < sample_count:
				continue
			var is_lake := lakes[sample_index] == 1
			var flow := int(flows[sample_index])
			if not is_lake and flow < 72:
				continue
			var center_x := (x0 + x1) * 0.5
			var center_z := (z0 + z1) * 0.5
			var water_y := top_y + (5.0 if is_lake else 3.5)
			var gx := int(heights[sample_row * cols + mini(cols - 1, sample_col + sample_stride)]) - int(heights[sample_row * cols + maxi(0, sample_col - sample_stride)])
			var gz := int(heights[mini(rows - 1, sample_row + sample_stride) * cols + sample_col]) - int(heights[maxi(0, sample_row - sample_stride) * cols + sample_col])
			var angle := 0.0 if is_lake else atan2(-float(gx), float(gz))
			var tile_width := x1 - x0
			var tile_depth := z1 - z0
			var half_width := tile_width * (0.50 if is_lake else 0.20 + float(flow) / 255.0 * 0.18)
			var half_length := tile_depth * (0.50 if is_lake else 0.58)
			var tangent := Vector2(cos(angle), sin(angle))
			var normal_2d := Vector2(-tangent.y, tangent.x)
			var along := tangent * half_length
			var across := normal_2d * half_width
			var base := water_vertices.size()
			water_vertices.append(Vector3(center_x - along.x - across.x, water_y, center_z - along.y - across.y))
			water_vertices.append(Vector3(center_x + along.x - across.x, water_y, center_z + along.y - across.y))
			water_vertices.append(Vector3(center_x - along.x + across.x, water_y, center_z - along.y + across.y))
			water_vertices.append(Vector3(center_x + along.x + across.x, water_y, center_z + along.y + across.y))
			water_indices.append(base)
			water_indices.append(base + 2)
			water_indices.append(base + 1)
			water_indices.append(base + 1)
			water_indices.append(base + 2)
			water_indices.append(base + 3)

	return {
		"vertices": vertices,
		"normals": normals,
		"colors": colors,
		"uvs": uvs,
		"uvs_2": uvs_2,
		"indices": indices,
		"water_vertices": water_vertices,
		"water_indices": water_indices,
		"cx": cx,
		"cy": cy
	}

static func _water_proximity(flows: PackedByteArray, lakes: PackedByteArray, cols: int, rows: int, col: int, row: int) -> float:
	var best := 0.0
	for offset_y in range(-2, 3):
		for offset_x in range(-2, 3):
			var sample_col := col + offset_x
			var sample_row := row + offset_y
			if sample_col < 0 or sample_col >= cols or sample_row < 0 or sample_row >= rows:
				continue
			var index := sample_row * cols + sample_col
			var falloff := 1.0 - float(absi(offset_x) + absi(offset_y)) * 0.17
			if index < lakes.size() and lakes[index] == 1:
				best = maxf(best, maxf(falloff, 0.0))
			if index < flows.size():
				var flow_weight := clampf(float(flows[index]) / 255.0, 0.0, 1.0)
				best = maxf(best, flow_weight * maxf(falloff, 0.0) * 0.72)
	return clampf(best, 0.0, 1.0)

static func quantize_height(height_byte: int) -> float:
	var stepped_byte := roundi(float(height_byte) / float(VOXEL_HEIGHT_BYTE_STEP)) * VOXEL_HEIGHT_BYTE_STEP
	return float(stepped_byte) * HEIGHT_SCALE

static func _neighbor_height(heights: PackedByteArray, cols: int, rows: int, col: int, row: int) -> float:
	var safe_col := clampi(col, 0, cols - 1)
	var safe_row := clampi(row, 0, rows - 1)
	return quantize_height(int(heights[safe_row * cols + safe_col]))

static func _world_x(col: int, cols: int, width: float) -> float:
	return float(col) / float(cols - 1) * width - width * 0.5

static func _world_z(row: int, rows: int, depth: float) -> float:
	return float(row) / float(rows - 1) * depth - depth * 0.5

static func _global_sample_position(origin: int, sample_index: int, sample_step: int, total_samples: int) -> int:
	return mini(origin + sample_index * sample_step, total_samples - 1)

static func _append_quad(
	vertices: PackedVector3Array,
	normals: PackedVector3Array,
	colors: PackedColorArray,
	uvs: PackedVector2Array,
	uvs_2: PackedVector2Array,
	indices: PackedInt32Array,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	normal: Vector3,
	color: Color,
	surface_data: Vector2,
	water_proximity: float
) -> void:
	var base := vertices.size()
	vertices.append(p0)
	vertices.append(p1)
	vertices.append(p2)
	vertices.append(p3)
	normals.append(normal)
	normals.append(normal)
	normals.append(normal)
	normals.append(normal)
	var vertex_color := Color(color.r, color.g, color.b, clampf(water_proximity, 0.0, 1.0))
	colors.append(vertex_color)
	colors.append(vertex_color)
	colors.append(vertex_color)
	colors.append(vertex_color)
	uvs.append(Vector2(0, 0))
	uvs.append(Vector2(0, 1))
	uvs.append(Vector2(1, 0))
	uvs.append(Vector2(1, 1))
	uvs_2.append(surface_data)
	uvs_2.append(surface_data)
	uvs_2.append(surface_data)
	uvs_2.append(surface_data)
	indices.append(base)
	indices.append(base + 1)
	indices.append(base + 2)
	indices.append(base + 2)
	indices.append(base + 1)
	indices.append(base + 3)

static func terrain_color(code: int, height_byte: int, wet_byte: int, index: int, seed_value: int) -> Color:
	var base: Color = TERRAIN_COLORS[clampi(code, 0, TERRAIN_COLORS.size() - 1)]
	var hashed := (((index + 1) ^ seed_value) * 0x45d9f3b) & 0xffffffff
	var variation := 0.92 + float(hashed & 255) / 255.0 * 0.14
	var color := Color(base.r * variation, base.g * variation, base.b * variation, 1.0)
	if code == 2 and height_byte >= 83:
		color = Color(0.72, 0.73, 0.69)
	elif code == 2 and height_byte > 68:
		color = Color(color.r * 1.13, color.g * 1.13, color.b * 1.13)
	if code == 1 or code == 7 or code == 10:
		color.g *= 0.90 + float(wet_byte) / 255.0 * 0.16
	if code == 3:
		color = Color(0.10, 0.31, 0.37)
	return Color(clampf(color.r, 0, 1), clampf(color.g, 0, 1), clampf(color.b, 0, 1), 1)
