@tool
class_name VillageCoordinates
extends RefCounted

const WORLD_WIDTH := 42.64
const WORLD_DEPTH := 26.9
const VOXEL_CELL_SIZE := 1.15
const VOXEL_HEIGHT_STEP := 0.45

static func normalized_to_world(uv: Vector2, height: float = 0.0) -> Vector3:
	return Vector3((uv.x - 0.5) * WORLD_WIDTH, height, (uv.y - 0.5) * WORLD_DEPTH)

static func world_to_normalized(position: Vector3) -> Vector2:
	return Vector2(clampf(position.x / WORLD_WIDTH + 0.5, 0.0, 1.0), clampf(position.z / WORLD_DEPTH + 0.5, 0.0, 1.0))

static func grid_height(layout: Dictionary, x: float, z: float) -> float:
	var terrain: Dictionary = layout.get("terrain", {}) if layout.get("terrain", {}) is Dictionary else {}
	var resolution := maxi(2, int(terrain.get("resolution", 33)))
	var heights: Array = terrain.get("heights", []) if terrain.get("heights", []) is Array else []
	return sample_height_grid(heights, resolution, x, z)


## Samples the same terraced voxel column used by VillageTerrain. The city
## entities and roads call this instead of the smooth authored height so they
## rest exactly on the block surface.
static func voxel_height_grid(
	layout: Dictionary,
	x: float,
	z: float,
	world_width: float = WORLD_WIDTH,
	world_depth: float = WORLD_DEPTH,
	extent_multiplier: int = 4,
	voxel_size: float = VOXEL_CELL_SIZE,
	height_step: float = VOXEL_HEIGHT_STEP
) -> float:
	var terrain: Dictionary = layout.get("terrain", {}) if layout.get("terrain", {}) is Dictionary else {}
	var resolution := maxi(2, int(terrain.get("resolution", 33)))
	var heights: Array = terrain.get("heights", []) if terrain.get("heights", []) is Array else []
	var width := maxf(world_width, 1.0)
	var depth := maxf(world_depth, 1.0)
	var extent := clampi(extent_multiplier, 1, 8)
	var total_width := width * float(extent)
	var total_depth := depth * float(extent)
	var columns_x := maxi(1, ceili(total_width / maxf(voxel_size, 0.1)))
	var columns_z := maxi(1, ceili(total_depth / maxf(voxel_size, 0.1)))
	var cell_width := total_width / float(columns_x)
	var cell_depth := total_depth / float(columns_z)
	var cell_x := clampf(x, -float(extent - 1) * 0.5, 1.0 + float(extent - 1) * 0.5)
	var cell_z := clampf(z, -float(extent - 1) * 0.5, 1.0 + float(extent - 1) * 0.5)
	var world_x := (cell_x - 0.5) * width
	var world_z := (cell_z - 0.5) * depth
	var column := clampi(floori((world_x + total_width * 0.5) / cell_width), 0, columns_x - 1)
	var row := clampi(floori((world_z + total_depth * 0.5) / cell_depth), 0, columns_z - 1)
	var center_world_x := -total_width * 0.5 + (float(column) + 0.5) * cell_width
	var center_world_z := -total_depth * 0.5 + (float(row) + 0.5) * cell_depth
	var center_x := center_world_x / width + 0.5
	var center_z := center_world_z / depth + 0.5
	var height := sample_height_grid(heights, resolution, center_x, center_z)
	var outside_x := maxf(maxf(0.0, -center_x), center_x - 1.0)
	var outside_z := maxf(maxf(0.0, -center_z), center_z - 1.0)
	var outside_distance_meters := maxf(outside_x, outside_z) * minf(width, depth)
	var relief_weight := smoothstep(0.35, 9.0, outside_distance_meters)
	if relief_weight > 0.0:
		height += _voxel_backdrop_relief(center_world_x, center_world_z) * relief_weight
	var safe_step := maxf(height_step, 0.05)
	return roundf(clampf(height, -2.0, 4.0) / safe_step) * safe_step


static func _voxel_backdrop_relief(world_x: float, world_z: float) -> float:
	# Deterministic low hills live outside the playable yard.
	# They give the block terrain depth without changing saved height samples.
	var broad := sin(world_x * 0.071 + cos(world_z * 0.043)) * cos(world_z * 0.064 - world_x * 0.027)
	var ridge := sin((world_x + world_z * 0.58) * 0.19) * 0.22
	return broad * 1.25 + ridge


static func sample_height_grid(heights: Array, resolution: int, x: float, z: float) -> float:
	resolution = maxi(2, resolution)
	if heights.size() != resolution * resolution:
		return 0.0
	var grid_x := clampf(x, 0.0, 1.0) * float(resolution - 1)
	var grid_z := clampf(z, 0.0, 1.0) * float(resolution - 1)
	var x0 := clampi(floori(grid_x), 0, resolution - 1)
	var z0 := clampi(floori(grid_z), 0, resolution - 1)
	var x1 := mini(x0 + 1, resolution - 1)
	var z1 := mini(z0 + 1, resolution - 1)
	var top := lerpf(_height_sample(heights, resolution, x0, z0), _height_sample(heights, resolution, x1, z0), grid_x - float(x0))
	var bottom := lerpf(_height_sample(heights, resolution, x0, z1), _height_sample(heights, resolution, x1, z1), grid_x - float(x0))
	return lerpf(top, bottom, grid_z - float(z0))


## Projects an editor viewport ray onto the same stepped height field used by
## the rendered terrain. Returns null when the ray misses the playable map.
static func ray_intersect_terrain(
	ray_origin: Vector3,
	ray_direction: Vector3,
	ground_sampler: Callable,
	world_width: float = WORLD_WIDTH,
	world_depth: float = WORLD_DEPTH,
	max_iterations: int = 8
) -> Variant:
	if not ground_sampler.is_valid() or absf(ray_direction.y) < 0.0001:
		return null
	var width := maxf(world_width, 0.001)
	var depth := maxf(world_depth, 0.001)
	var sampled_height := 0.0
	var iterations := clampi(max_iterations, 1, 16)
	for _iteration in range(iterations):
		var hit: Variant = Plane(Vector3.UP, sampled_height).intersects_ray(ray_origin, ray_direction)
		if not hit is Vector3:
			return null
		var terrain_hit := hit as Vector3
		var normalized_x: float = terrain_hit.x / width + 0.5
		var normalized_z: float = terrain_hit.z / depth + 0.5
		if normalized_x < 0.0 or normalized_x > 1.0 or normalized_z < 0.0 or normalized_z > 1.0:
			return null
		var next_height := float(ground_sampler.call(normalized_x, normalized_z))
		if not is_finite(next_height):
			return null
		if absf(next_height - sampled_height) <= 0.002:
			return Vector3(hit.x, next_height, hit.z)
		sampled_height = next_height
	var final_hit: Variant = Plane(Vector3.UP, sampled_height).intersects_ray(ray_origin, ray_direction)
	if not final_hit is Vector3:
		return null
	var terrain_final_hit := final_hit as Vector3
	var final_x: float = terrain_final_hit.x / width + 0.5
	var final_z: float = terrain_final_hit.z / depth + 0.5
	if final_x < 0.0 or final_x > 1.0 or final_z < 0.0 or final_z > 1.0:
		return null
	return Vector3(terrain_final_hit.x, float(ground_sampler.call(final_x, final_z)), terrain_final_hit.z)


static func _height_sample(heights: Array, resolution: int, x: int, z: int) -> float:
	var index := z * resolution + x
	return clampf(float(heights[index]) * 1.4, -1.5, 2.2)

static func finite_number(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	return is_finite(float(value))
