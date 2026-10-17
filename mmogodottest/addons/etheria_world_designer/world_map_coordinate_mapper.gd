@tool
class_name WorldMapCoordinateMapper
extends RefCounted

const CHUNK_CELLS := 64

static func world_to_cell(position: Vector3, terrain: Dictionary) -> Vector2i:
	var cols := maxi(int(terrain.get("cols", 0)), 2)
	var rows := maxi(int(terrain.get("rows", 0)), 2)
	var width := maxf(float(terrain.get("width", 1.0)), 1.0)
	var depth := maxf(float(terrain.get("height", 1.0)), 1.0)
	var col := roundi((position.x / width + 0.5) * float(cols - 1))
	var row := roundi((position.z / depth + 0.5) * float(rows - 1))
	return Vector2i(clampi(col, 0, cols - 1), clampi(row, 0, rows - 1))

static func cell_to_world(cell: Vector2i, terrain: Dictionary) -> Vector3:
	var cols := maxi(int(terrain.get("cols", 0)), 2)
	var rows := maxi(int(terrain.get("rows", 0)), 2)
	var width := float(terrain.get("width", 1.0))
	var depth := float(terrain.get("height", 1.0))
	return Vector3(float(cell.x) / float(cols - 1) * width - width * 0.5, 0.0, float(cell.y) / float(rows - 1) * depth - depth * 0.5)

static func cell_to_chunk(cell: Vector2i) -> Vector2i:
	return Vector2i(floori(float(cell.x) / CHUNK_CELLS), floori(float(cell.y) / CHUNK_CELLS))

static func chunk_key(chunk: Vector2i) -> String:
	return "%d,%d" % [chunk.x, chunk.y]

static func screen_to_world(camera: Camera3D, screen_position: Vector2, terrain: Dictionary, height_sampler: Callable) -> Variant:
	if camera == null or terrain.is_empty():
		return null
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	var plane_hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(origin, direction)
	if plane_hit == null:
		return null
	var distance := origin.distance_to(plane_hit as Vector3)
	if absf(direction.y) < 0.0001: return null
	var width := float(terrain.get("width", 1.0))
	var depth := float(terrain.get("height", 1.0))
	var hit := plane_hit as Vector3
	for _iteration in range(12):
		hit = origin + direction * distance
		if hit.x < -width * 0.5 or hit.x > width * 0.5 or hit.z < -depth * 0.5 or hit.z > depth * 0.5: return null
		var surface_height := float(height_sampler.call(hit.x, hit.z))
		var vertical_error := hit.y - surface_height
		distance -= vertical_error / direction.y
		if distance < 0.0: return null
		if absf(vertical_error) < 0.5: break
	var cell := world_to_cell(hit, terrain)
	var world := cell_to_world(cell, terrain)
	world.y = float(height_sampler.call(world.x, world.z))
	return world
