extends RefCounted

## Routes patrols over authored roads or a generated circuit, keeping them
## inside the village bounds and outside existing building/prop footprints.
const CELL_SIZE := 0.55
const WALKER_CLEARANCE := 0.72
const SLOT_BY_BUILDING_TYPE := {
	"TOWN_HALL": "10:10", "BARRACKS": "2:10", "FARM": "10:2", "QUARRY": "2:2",
	"GOLD_MINE": "18:2", "STABLE": "16:10", "ALLIANCE_CENTER": "2:18", "LIBRARY": "10:18",
	"STORAGE": "18:18", "LUMBER_MILL": "2:6", "MARKET": "16:14", "TOWER": "22:10"
}
const FALLBACK_POSITION_BY_TYPE := {
	"TOWN_HALL": Vector2(0.50, 0.50), "BARRACKS": Vector2(0.18, 0.50), "FARM": Vector2(0.38, 0.80),
	"QUARRY": Vector2(0.86, 0.20), "GOLD_MINE": Vector2(0.38, 0.20), "STABLE": Vector2(0.86, 0.80),
	"ALLIANCE_CENTER": Vector2(0.86, 0.50), "LIBRARY": Vector2(0.62, 0.20), "STORAGE": Vector2(0.68, 0.50),
	"LUMBER_MILL": Vector2(0.14, 0.80), "MARKET": Vector2(0.62, 0.80), "TOWER": Vector2(0.14, 0.20)
}
const LEGACY_RADIUS_BY_TYPE := {
	"TOWN_HALL": 4.8, "GOLD_MINE": 3.05, "QUARRY": 3.05, "MARKET": 2.45,
	"LUMBER_MILL": 2.35, "TOWER": 2.25, "BARRACKS": 2.35, "ALLIANCE_CENTER": 2.3,
	"STORAGE": 2.15, "LIBRARY": 2.15, "STABLE": 2.15, "FARM": 2.05
}

static func plan(layout: Dictionary, city: Dictionary, world_width: float, world_depth: float, raw_points: Array) -> PackedVector2Array:
	if raw_points.size() < 2:
		return PackedVector2Array()
	var width := maxf(world_width, 2.0)
	var depth := maxf(world_depth, 2.0)
	var blockers := _collect_blockers(layout, city, width, depth)
	var wall := _wall_bounds(layout, width, depth)
	var points := PackedVector2Array()
	for raw_point in raw_points:
		if raw_point is Vector2:
			points.append(_clamp_to_play_area(raw_point, wall, width, depth))
	if points.size() < 2:
		return PackedVector2Array()
	var unobstructed := true
	for index in range(points.size()):
		if not _segment_is_clear(points[index], points[(index + 1) % points.size()], blockers, wall):
			unobstructed = false
			break
	if unobstructed:
		return points
	var grid := _build_grid(width, depth, blockers, wall)
	var result := PackedVector2Array()
	for index in range(points.size()):
		var start := points[index]
		var finish := points[(index + 1) % points.size()]
		var start_id := _nearest_walkable_id(start, grid)
		var finish_id := _nearest_walkable_id(finish, grid)
		if start_id == Vector2i(-1, -1) or finish_id == Vector2i(-1, -1):
			return PackedVector2Array()
		var safe_start := grid.get_point_position(start_id)
		var safe_finish := grid.get_point_position(finish_id)
		if _segment_is_clear(safe_start, safe_finish, blockers, wall):
			_append_unique(result, safe_start)
			_append_unique(result, safe_finish)
			continue
		var path := grid.get_point_path(start_id, finish_id, false)
		if path.is_empty():
			return PackedVector2Array()
		for path_point in path:
			_append_unique(result, path_point)
	if result.size() > 2 and result[0].distance_to(result[result.size() - 1]) < 0.08:
		result.remove_at(result.size() - 1)
	if result.size() < 2 or not route_is_clear(result, blockers, wall):
		return PackedVector2Array()
	return result


static func city_route_is_clear(route: PackedVector2Array, layout: Dictionary, city: Dictionary, world_width: float, world_depth: float) -> bool:
	var width := maxf(world_width, 2.0)
	var depth := maxf(world_depth, 2.0)
	return route_is_clear(route, _collect_blockers(layout, city, width, depth), _wall_bounds(layout, width, depth))


static func route_is_clear(route: PackedVector2Array, blockers: Array = [], wall: Dictionary = {}) -> bool:
	if route.size() < 2:
		return false
	for index in range(route.size()):
		if not _segment_is_clear(route[index], route[(index + 1) % route.size()], blockers, wall):
			return false
	return true


static func _collect_blockers(layout: Dictionary, city: Dictionary, width: float, depth: float) -> Array:
	var blockers: Array = []
	var anchors: Dictionary = layout.get("anchors", {}) if layout.get("anchors", {}) is Dictionary else {}
	var editor: Dictionary = layout.get("editor", {}) if layout.get("editor", {}) is Dictionary else {}
	var editor_buildings: Dictionary = editor.get("buildings", {}) if editor.get("buildings", {}) is Dictionary else {}
	var rendered_types: Dictionary = {}
	var buildings: Array = city.get("buildings", []) if city.get("buildings", []) is Array else []
	for building_value in buildings:
		if not building_value is Dictionary:
			continue
		var building: Dictionary = building_value
		var type := str(building.get("type", "")).to_upper()
		if type.is_empty():
			continue
		rendered_types[type] = true
		var key := "%d:%d" % [int(building.get("positionX", building.get("x", 0))), int(building.get("positionY", building.get("y", 0)))]
		if key == "0:0":
			key = str(SLOT_BY_BUILDING_TYPE.get(type, ""))
		if key.is_empty():
			continue
		var anchor: Dictionary = anchors.get(key, {}) if anchors.get(key, {}) is Dictionary else {}
		if anchor.is_empty():
			var fallback: Vector2 = FALLBACK_POSITION_BY_TYPE.get(type, Vector2(0.5, 0.5))
			anchor = {"x": fallback.x, "y": fallback.y, "scale": 1.0}
		var editor_data: Dictionary = editor_buildings.get(key, {}) if editor_buildings.get(key, {}) is Dictionary else {}
		if bool(editor_data.get("hidden", false)):
			continue
		_append_building_blocker(blockers, type, key, anchor, width, depth)

	# Missing buildings are still rendered as selectable ghost models when the server
	# marks them AVAILABLE or BLOCKED. Include those visible footprints so guards do
	# not walk through a construction site just because it is not built yet.
	var availability: Array = city.get("buildingAvailability", []) if city.get("buildingAvailability", []) is Array else []
	for availability_value in availability:
		if not availability_value is Dictionary:
			continue
		var item: Dictionary = availability_value
		var type := str(item.get("type", "")).to_upper()
		if type.is_empty() or rendered_types.has(type):
			continue
		var status := str(item.get("status", item.get("state", ""))).to_upper()
		if status not in ["AVAILABLE", "BLOCKED"]:
			continue
		var key := str(SLOT_BY_BUILDING_TYPE.get(type, ""))
		if key.is_empty():
			continue
		var anchor: Dictionary = anchors.get(key, {}) if anchors.get(key, {}) is Dictionary else {}
		if anchor.is_empty():
			var fallback: Vector2 = FALLBACK_POSITION_BY_TYPE.get(type, Vector2(0.5, 0.5))
			anchor = {"x": fallback.x, "y": fallback.y, "scale": 1.0}
		_append_building_blocker(blockers, type, "unbuilt:%s" % key, anchor, width, depth)

	var virtual_buildings: Array = editor.get("virtualBuildings", []) if editor.get("virtualBuildings", []) is Array else []
	for virtual_value in virtual_buildings:
		if not virtual_value is Dictionary:
			continue
		var virtual_building: Dictionary = virtual_value
		var virtual_anchor: Dictionary = virtual_building.get("anchor", {}) if virtual_building.get("anchor", {}) is Dictionary else {}
		if virtual_anchor.is_empty():
			continue
		var virtual_x := float(virtual_anchor.get("x", 0.5))
		var virtual_z := float(virtual_anchor.get("y", virtual_anchor.get("z", 0.5)))
		var virtual_center := Vector2((virtual_x - 0.5) * width, (virtual_z - 0.5) * depth)
		var virtual_type := str(virtual_building.get("type", "")).to_upper()
		var virtual_scale := clampf(float(virtual_anchor.get("scale", 1.0)), 0.1, 3.0)
		var virtual_radius := float(LEGACY_RADIUS_BY_TYPE.get(virtual_type, 1.8)) * sqrt(virtual_scale) + WALKER_CLEARANCE
		blockers.append({"center": virtual_center, "radius": virtual_radius, "id": str(virtual_building.get("id", "virtual-building"))})
	_add_prop_blockers(blockers, layout, width, depth)
	return blockers


static func _append_building_blocker(blockers: Array, type: String, key: String, anchor: Dictionary, width: float, depth: float) -> void:
	var x := clampf(float(anchor.get("x", 0.5)), 0.0, 1.0)
	var z := clampf(float(anchor.get("y", 0.5)), 0.0, 1.0)
	var center := Vector2((x - 0.5) * width, (z - 0.5) * depth)
	var scale := clampf(float(anchor.get("scale", 1.0)), 0.1, 3.0)
	var radius := float(LEGACY_RADIUS_BY_TYPE.get(type, 1.8)) * sqrt(scale) + WALKER_CLEARANCE
	blockers.append({"center": center, "radius": radius, "id": "building:%s" % key})
static func _add_prop_blockers(blockers: Array, layout: Dictionary, width: float, depth: float) -> void:
	var scene_objects: Array = layout.get("sceneObjects", []).duplicate(true) if layout.get("sceneObjects", []) is Array else []
	var seen_ids: Dictionary = {}
	for existing_value in scene_objects:
		if existing_value is Dictionary:
			seen_ids[str(existing_value.get("id", ""))] = true
	var legacy_decorations: Array = layout.get("decorations", []) if layout.get("decorations", []) is Array else []
	for legacy_value in legacy_decorations:
		if legacy_value is Dictionary and not seen_ids.has(str(legacy_value.get("id", ""))):
			scene_objects.append(legacy_value)
	var suppressed: Array = []
	var editor: Dictionary = layout.get("editor", {}) if layout.get("editor", {}) is Dictionary else {}
	if editor.get("suppressedGeneratedObjectIds", []) is Array:
		suppressed = editor.get("suppressedGeneratedObjectIds", [])
	for object_value in scene_objects:
		if not object_value is Dictionary:
			continue
		var item: Dictionary = object_value
		var kind := str(item.get("kind", "decoration"))
		if kind not in ["decoration", "lamp"] or bool(item.get("hidden", false)):
			continue
		if str(item.get("id", "")) in suppressed:
			continue
		var x := float(item.get("x", 0.5))
		var z := float(item.get("z", item.get("y", 0.5)))
		var center := Vector2((x - 0.5) * width, (z - 0.5) * depth)
		var asset := str(item.get("asset", "")).to_lower()
		var scale := clampf(float(item.get("scale", 1.0)), 0.05, 5.0)
		var radius := 0.45 if kind == "lamp" else 0.72 if asset.contains("tree") else 0.48
		blockers.append({"center": center, "radius": radius * sqrt(scale) + WALKER_CLEARANCE * 0.5, "id": str(item.get("id", kind))})


static func _wall_bounds(layout: Dictionary, width: float, depth: float) -> Dictionary:
	var wall: Dictionary = layout.get("wall", {}) if layout.get("wall", {}) is Dictionary else {}
	if not bool(wall.get("enabled", false)):
		return {"enabled": false, "halfX": width * 0.5 - 0.7, "halfZ": depth * 0.5 - 0.7, "center": Vector2.ZERO, "rotation": 0.0}
	var clearance_x := clampf(float(wall.get("clearanceX", 1.4)), 0.5, width * 0.35)
	var clearance_z := clampf(float(wall.get("clearanceZ", 1.3)), 0.5, depth * 0.35)
	var wall_width := clampf(float(wall.get("width", width * 0.78)), 8.0, width - clearance_x * 2.0)
	var wall_depth := clampf(float(wall.get("depth", depth * 0.78)), 6.0, depth - clearance_z * 2.0)
	var thickness := clampf(float(wall.get("thickness", 0.72)), 0.2, 1.6)
	var wall_margin := thickness * 0.5 + WALKER_CLEARANCE
	return {
		"enabled": true,
		"halfX": maxf(wall_width * 0.5 - wall_margin, 0.5),
		"halfZ": maxf(wall_depth * 0.5 - wall_margin, 0.5),
		"center": Vector2((float(wall.get("x", 0.5)) - 0.5) * width, (float(wall.get("z", 0.5)) - 0.5) * depth),
		"rotation": float(wall.get("rotation", 0.0))
	}


static func _build_grid(width: float, depth: float, blockers: Array, wall: Dictionary) -> AStarGrid2D:
	var columns := maxi(2, ceili(width / CELL_SIZE))
	var rows := maxi(2, ceili(depth / CELL_SIZE))
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, columns, rows)
	grid.cell_size = Vector2.ONE * CELL_SIZE
	grid.offset = Vector2(-width * 0.5 + CELL_SIZE * 0.5, -depth * 0.5 + CELL_SIZE * 0.5)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	var cell_margin := CELL_SIZE * 0.72
	for row in range(rows):
		for column in range(columns):
			var id := Vector2i(column, row)
			var point := grid.get_point_position(id)
			if not _inside_play_area(point, wall) or _hits_blocker(point, blockers, cell_margin):
				grid.set_point_solid(id, true)
	return grid


static func _nearest_walkable_id(point: Vector2, grid: AStarGrid2D) -> Vector2i:
	var requested := Vector2i(roundi((point.x - grid.offset.x) / CELL_SIZE), roundi((point.y - grid.offset.y) / CELL_SIZE))
	var max_radius := maxi(grid.region.size.x, grid.region.size.y)
	for radius in range(max_radius):
		var best_id := Vector2i(-1, -1)
		var best_distance := INF
		for y in range(requested.y - radius, requested.y + radius + 1):
			for x in range(requested.x - radius, requested.x + radius + 1):
				if radius > 0 and maxi(absi(x - requested.x), absi(y - requested.y)) != radius:
					continue
				var candidate := Vector2i(x, y)
				if not grid.region.has_point(candidate) or grid.is_point_solid(candidate):
					continue
				var distance := grid.get_point_position(candidate).distance_squared_to(point)
				if distance < best_distance:
					best_distance = distance
					best_id = candidate
		if best_id != Vector2i(-1, -1):
			return best_id
	return Vector2i(-1, -1)


static func _clamp_to_play_area(point: Vector2, wall: Dictionary, width: float, depth: float) -> Vector2:
	if bool(wall.get("enabled", false)):
		var center: Vector2 = wall.get("center", Vector2.ZERO)
		var rotation := float(wall.get("rotation", 0.0))
		var local := (point - center).rotated(-rotation)
		local.x = clampf(local.x, -float(wall.get("halfX", 1.0)), float(wall.get("halfX", 1.0)))
		local.y = clampf(local.y, -float(wall.get("halfZ", 1.0)), float(wall.get("halfZ", 1.0)))
		return center + local.rotated(rotation)
	return Vector2(clampf(point.x, -width * 0.5 + 0.7, width * 0.5 - 0.7), clampf(point.y, -depth * 0.5 + 0.7, depth * 0.5 - 0.7))


static func _inside_play_area(point: Vector2, wall: Dictionary) -> bool:
	if not bool(wall.get("enabled", false)):
		return absf(point.x) <= float(wall.get("halfX", 1.0)) and absf(point.y) <= float(wall.get("halfZ", 1.0))
	var local := (point - Vector2(wall.get("center", Vector2.ZERO))).rotated(-float(wall.get("rotation", 0.0)))
	return absf(local.x) <= float(wall.get("halfX", 1.0)) and absf(local.y) <= float(wall.get("halfZ", 1.0))


static func _segment_is_clear(from: Vector2, to: Vector2, blockers: Array, wall: Dictionary) -> bool:
	var distance := from.distance_to(to)
	var steps := maxi(1, ceili(distance / 0.22))
	for step in range(steps + 1):
		var point := from.lerp(to, float(step) / float(steps))
		if not _inside_play_area(point, wall) or _hits_blocker(point, blockers, 0.0):
			return false
	return true


static func _hits_blocker(point: Vector2, blockers: Array, extra_margin: float) -> bool:
	for blocker_value in blockers:
		if not blocker_value is Dictionary:
			continue
		var blocker: Dictionary = blocker_value
		var center: Vector2 = blocker.get("center", Vector2.ZERO)
		if point.distance_squared_to(center) < pow(float(blocker.get("radius", 0.0)) + extra_margin, 2.0):
			return true
	return false


static func _append_unique(points: PackedVector2Array, point: Vector2) -> void:
	if points.is_empty() or points[points.size() - 1].distance_to(point) > 0.05:
		points.append(point)
