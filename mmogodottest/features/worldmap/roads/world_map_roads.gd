@tool
extends Node3D

var _layer_visibility := {"roads": true, "movements": true, "own_movements": true, "visible_movements": true}

func set_roads(roads: Array, height_provider: Callable) -> void:
	for child in get_children():
		if str(child.name).begins_with("Camino "):
			child.queue_free()
	for road_variant in roads:
		if not road_variant is Dictionary:
			continue
		var road: Dictionary = road_variant
		var points: Array[Vector2] = []
		for point in road.get("points", []):
			if point is Dictionary:
				points.append(Vector2(float(point.get("x", 0)), float(point.get("y", 0))))
		if points.size() < 2:
			continue
		var color := Color("#c3a773") if str(road.get("kind", "")) == "KING'S_ROAD" else Color("#86795d")
		var line := _make_route_line(points, color, 14.0 if color.r > 0.7 else 8.0, height_provider)
		line.name = "Camino " + str(road.get("id", ""))
		line.visible = bool(_layer_visibility.roads)
		add_child(line)

func clear_movement_routes() -> void:
	for child in get_children():
		if str(child.name).begins_with("Ruta de unidad "):
			child.queue_free()

func add_movement_route(points: Array[Vector2], movement_id: String, height_provider: Callable, is_own: bool = false) -> void:
	var line := _make_route_line(points, Color("#fff0be"), 20.0, height_provider)
	line.name = "Ruta de unidad " + movement_id
	line.set_meta("map_movement_is_own", is_own)
	line.add_to_group("worldmap_own_movement_routes" if is_own else "worldmap_visible_movement_routes")
	line.visible = _movement_layer_visible(is_own)
	add_child(line)

func set_movement_routes(movements: Array, height_provider: Callable) -> void:
	clear_movement_routes()
	for movement_variant in movements:
		if not movement_variant is Dictionary: continue
		var movement: Dictionary = movement_variant
		var points: Array[Vector2] = []
		for point in movement.get("points", []):
			if point is Dictionary: points.append(Vector2(float(point.get("x", 0)), float(point.get("y", 0))))
		if points.size() < 2: continue
		if str(movement.get("status", "")) == "RETURNING": points.reverse()
		var kind := str(movement.get("kind", ""))
		var color := Color("#d8a0ef") if kind in ["PVP", "BARBARIAN_ATTACK"] else Color("#e58a70") if kind == "PVE" else Color("#84d6c3")
		var line := _make_route_line(points, color, 34.0, height_provider)
		line.name = "Ruta de unidad " + str(movement.get("id", ""))
		line.visible = bool(_layer_visibility.movements)
		line.set_meta("read_only", true)
		line.set_meta("movement_kind", kind)
		add_child(line)

func _make_route_line(points: Array[Vector2], color: Color, width: float, height_provider: Callable) -> MeshInstance3D:
	var vertices := PackedVector3Array()
	for index in range(points.size() - 1):
		var from := points[index]
		var to := points[index + 1]
		var dx := to.x - from.x
		var dz := to.y - from.y
		if Vector2(dx, dz).length() < 1.0:
			continue
		var side := Vector2(-dz, dx).normalized() * width * 0.5
		var y0 := float(height_provider.call(from.x, from.y)) + 12.0
		var y1 := float(height_provider.call(to.x, to.y)) + 12.0
		vertices.append(Vector3(from.x + side.x, y0, from.y + side.y))
		vertices.append(Vector3(from.x - side.x, y0, from.y - side.y))
		vertices.append(Vector3(to.x + side.x, y1, to.y + side.y))
		vertices.append(Vector3(to.x - side.x, y1, to.y - side.y))
	var indices := PackedInt32Array()
	for index in range(0, vertices.size(), 4):
		indices.append_array(PackedInt32Array([index, index + 2, index + 1, index + 1, index + 2, index + 3]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	return instance

func set_layer_visible(layer: String, is_visible: bool) -> void:
	if _layer_visibility.has(layer): _layer_visibility[layer] = is_visible
	for child in get_children():
		var is_movement := str(child.name).begins_with("Ruta de unidad ")
		if is_movement:
			child.visible = _movement_layer_visible(bool(child.get_meta("map_movement_is_own", false)))
		elif layer == "roads" and not is_movement and str(child.name).begins_with("Camino "): child.visible = is_visible

func _movement_layer_visible(is_own: bool) -> bool:
	return bool(_layer_visibility.movements) and (bool(_layer_visibility.own_movements) if is_own else bool(_layer_visibility.visible_movements))
