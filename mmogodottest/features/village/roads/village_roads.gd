@tool
extends Node3D

const SURFACE_MATERIALS := preload("res://shared/materials/etheria_surface_materials.gd")

var _layout: Dictionary = {}
var _world_width := 42.64
var _world_depth := 26.9
var _ground_sampler: Callable
var _quality := "medium"
var _authoring_preview := false

func configure(layout: Dictionary, world_width: float, world_depth: float, ground_sampler: Callable, quality: String, authoring_preview: bool) -> void:
	_layout = layout.duplicate(true)
	_world_width = maxf(world_width, 1.0)
	_world_depth = maxf(world_depth, 1.0)
	_ground_sampler = ground_sampler
	_quality = quality
	_authoring_preview = authoring_preview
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
	var roads: Array = _layout.get("roads", []) if _layout.get("roads", []) is Array else []
	for road_variant in roads:
		if not road_variant is Dictionary:
			continue
		var road_data: Dictionary = road_variant
		var points: Array = road_data.get("points", []) if road_data.get("points", []) is Array else []
		if points.size() >= 2:
			_add_road_object(road_data)

func _add_road_object(road_data: Dictionary) -> void:
	var points: Array = road_data.get("points", []) if road_data.get("points", []) is Array else []
	var road_id := str(road_data.get("id", "road"))
	var width := clampf(float(road_data.get("width", 1.1)), 0.35, 3.0)
	var material_kind := str(road_data.get("material", "cobble"))
	var root := Node3D.new()
	root.name = "Camino · " + road_id
	var editor: Dictionary = _layout.get("editor", {}) if _layout.get("editor", {}) is Dictionary else {}
	var layers: Dictionary = editor.get("layers", {}) if editor.get("layers", {}) is Dictionary else {}
	root.visible = bool(layers.get("roads", true))
	root.set_meta("editor_object", {"id": road_id, "kind": "road", "name": "Camino", "x": 0.5, "z": 0.5, "scale": 1.0, "rotation": 0.0, "baseScale": 1.0, "basePoints": points.duplicate(true), "width": width, "roadKind": str(road_data.get("kind", "secondary")), "material": material_kind, "source": str(road_data.get("source", "manual")), "locked": bool(road_data.get("locked", false))})
	add_child(root)
	var curve := _road_curve_samples(points)
	if curve.size() < 2:
		root.queue_free()
		return
	var bed := MeshInstance3D.new()
	bed.name = "Borde de tierra"
	bed.mesh = _make_road_ribbon(curve, width * 1.24, 0.025)
	bed.material_override = SURFACE_MATERIALS.make_road_material("dirt", _quality)
	root.add_child(bed)
	var surface := MeshInstance3D.new()
	surface.name = "Empedrado continuo"
	surface.mesh = _make_road_ribbon(curve, width * 0.92, 0.060)
	surface.material_override = SURFACE_MATERIALS.make_road_pattern_material(material_kind, _quality)
	root.add_child(surface)
	if _authoring_preview:
		var collision_spacing := 0.0
		for index in range(curve.size() - 1):
			var from: Vector3 = curve[index]
			var to: Vector3 = curve[index + 1]
			collision_spacing += Vector2(to.x - from.x, to.z - from.z).length()
			if collision_spacing < 3.2 and index < curve.size() - 2:
				continue
			collision_spacing = 0.0
			var direction := to - from
			var body := StaticBody3D.new()
			body.name = "Selector de camino"
			body.collision_layer = 2
			body.collision_mask = 0
			body.position = (from + to) * 0.5
			body.basis = Basis.looking_at(-direction.normalized(), Vector3.UP)
			var collision := CollisionShape3D.new()
			var capsule := CapsuleShape3D.new()
			capsule.radius = maxf(0.25, width * 0.55)
			capsule.height = maxf(direction.length() + width, capsule.radius * 2.0)
			collision.shape = capsule
			collision.rotation.x = PI * 0.5
			body.add_child(collision)
			root.add_child(body)
		_add_road_point_handles(root, road_data, points)

func _normalized_point(point: Dictionary) -> Vector3:
	var x := clampf(float(point.get("x", 0.5)), 0.0, 1.0)
	var z := clampf(float(point.get("z", point.get("y", 0.5))), 0.0, 1.0)
	return Vector3((x - 0.5) * _world_width, _ground_at(x, z) + 0.04, (z - 0.5) * _world_depth)

func _road_curve_samples(points: Array) -> Array[Vector3]:
	var control: Array[Vector3] = []
	for point_variant in points:
		if point_variant is Dictionary:
			control.append(_normalized_point(point_variant))
	if control.size() < 2:
		return []
	var samples: Array[Vector3] = []
	for index in range(control.size() - 1):
		var p0: Vector3 = control[maxi(0, index - 1)]
		var p1: Vector3 = control[index]
		var p2: Vector3 = control[index + 1]
		var p3: Vector3 = control[mini(control.size() - 1, index + 2)]
		var segment_length := Vector2(p2.x - p1.x, p2.z - p1.z).length()
		var subdivisions := clampi(ceili(segment_length / 0.48), 8, 128)
		for step in range(subdivisions):
			var t := float(step) / float(subdivisions)
			var t2 := t * t
			var t3 := t2 * t
			var point := (p1 * 2.0 + (p2 - p0) * t + (p0 * 2.0 - p1 * 5.0 + p2 * 4.0 - p3) * t2 + (-p0 + p1 * 3.0 - p2 * 3.0 + p3) * t3) * 0.5
			point.x = clampf(point.x, -_world_width * 0.5, _world_width * 0.5)
			point.z = clampf(point.z, -_world_depth * 0.5, _world_depth * 0.5)
			point.y = _ground_at(point.x / _world_width + 0.5, point.z / _world_depth + 0.5)
			samples.append(point)
	var final_point: Vector3 = control.back()
	final_point.y = _ground_at(final_point.x / _world_width + 0.5, final_point.z / _world_depth + 0.5)
	samples.append(final_point)
	return samples

func _make_road_ribbon(points: Array[Vector3], width: float, height_offset: float) -> ArrayMesh:
	var surface_tool := SurfaceTool.new()
	surface_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var travelled := 0.0
	for index in range(points.size() - 1):
		var from: Vector3 = points[index]
		var to: Vector3 = points[index + 1]
		var delta := Vector2(to.x - from.x, to.z - from.z)
		if delta.length_squared() < 0.0001:
			continue
		var lateral := Vector3(-delta.y, 0.0, delta.x).normalized()
		var next_travelled := travelled + delta.length()
		var half_width := width * 0.5
		var from_left := _road_ground_point(from, lateral, half_width, height_offset)
		var from_right := _road_ground_point(from, lateral, -half_width, height_offset)
		var to_left := _road_ground_point(to, lateral, half_width, height_offset)
		var to_right := _road_ground_point(to, lateral, -half_width, height_offset)
		_add_road_vertex(surface_tool, from_left, Vector2(travelled / 2.6, 0.0))
		_add_road_vertex(surface_tool, to_left, Vector2(next_travelled / 2.6, 0.0))
		_add_road_vertex(surface_tool, from_right, Vector2(travelled / 2.6, width / 2.6))
		_add_road_vertex(surface_tool, from_right, Vector2(travelled / 2.6, width / 2.6))
		_add_road_vertex(surface_tool, to_left, Vector2(next_travelled / 2.6, 0.0))
		_add_road_vertex(surface_tool, to_right, Vector2(next_travelled / 2.6, width / 2.6))
		travelled = next_travelled
	surface_tool.index()
	surface_tool.generate_normals()
	return surface_tool.commit() as ArrayMesh

func _add_road_vertex(surface_tool: SurfaceTool, point: Vector3, uv: Vector2) -> void:
	surface_tool.set_uv(uv)
	surface_tool.add_vertex(point)

func _road_ground_point(center: Vector3, lateral: Vector3, offset: float, height_offset: float) -> Vector3:
	var point := center + lateral * offset
	point.x = clampf(point.x, -_world_width * 0.5, _world_width * 0.5)
	point.z = clampf(point.z, -_world_depth * 0.5, _world_depth * 0.5)
	point.y = _ground_at(point.x / _world_width + 0.5, point.z / _world_depth + 0.5) + height_offset
	return point

func _ground_at(x: float, z: float) -> float:
	if _ground_sampler.is_valid():
		return float(_ground_sampler.call(x, z))
	return 0.0

func _add_road_point_handles(road_root: Node3D, road_data: Dictionary, points: Array) -> void:
	var marker_material := StandardMaterial3D.new()
	marker_material.albedo_color = Color("#6fe2d0")
	marker_material.emission_enabled = true
	marker_material.emission = Color("#1b655e")
	for index in range(points.size()):
		if not points[index] is Dictionary:
			continue
		var point_data: Dictionary = points[index]
		var point := Node3D.new()
		point.name = "Punto %02d" % index
		point.position = _normalized_point(point_data)
		point.set_meta("editor_object", {"id": str(road_data.get("id", "road")) + ":point:" + str(index), "kind": "road_point", "roadId": str(road_data.get("id", "road")), "pointIndex": index, "name": "Punto de camino %d" % (index + 1)})
		road_root.add_child(point)
		var marker := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = 0.22
		mesh.height = 0.44
		marker.mesh = mesh
		marker.material_override = marker_material
		point.add_child(marker)
