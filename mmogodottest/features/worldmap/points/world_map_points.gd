@tool
extends Node3D

signal entity_selected(entity: Dictionary)

var _height_provider: Callable
var _labels: Array[Label3D] = []
var _last_border_center := Vector2.INF
var _last_border_zoom := -1.0
var _layer_visibility := {"regions": true, "pois": true}

func set_regions(regions: Array, height_provider: Callable) -> void:
	_height_provider = height_provider
	for child in get_children():
		if str(child.name).begins_with("Región "):
			child.queue_free()
	for region_variant in regions:
		if not region_variant is Dictionary:
			continue
		var region: Dictionary = region_variant
		var x := float(region.get("centroidX", 0))
		var z := float(region.get("centroidY", 0))
		var label := _make_label(str(region.get("name", "Región")).to_upper(), Color(0.91, 0.84, 0.68, 0.72), 54)
		label.name = "Región " + str(region.get("id", ""))
		label.visible = bool(_layer_visibility.regions)
		label.position = Vector3(x, _height_at_world(x, z) + 28.0, z)
		add_child(label)

func set_points(points: Array, height_provider: Callable) -> void:
	_height_provider = height_provider
	for child in get_children():
		if str(child.name).begins_with("POI "):
			child.queue_free()
	for point_variant in points:
		if not point_variant is Dictionary:
			continue
		var point: Dictionary = point_variant
		var x := float(point.get("x", 0))
		var z := float(point.get("y", 0))
		var kind := str(point.get("type", ""))
		var root := Node3D.new()
		root.name = "POI " + str(point.get("name", ""))
		root.visible = bool(_layer_visibility.pois)
		root.position = Vector3(x, _height_at_world(x, z), z)
		root.set_meta("entity", {"kind": "poi", "id": str(point.get("id", "")), "name": str(point.get("name", "Punto de interés")), "type": kind, "posX": x, "posY": z})
		root.scale = Vector3.ONE * clampf(float(point.get("scale", 1.0)), 0.1, 10.0)
		root.rotation.y = deg_to_rad(float(point.get("rotation", 0.0)))
		add_child(root)
		var marker := MeshInstance3D.new()
		var mesh := PrismMesh.new()
		mesh.size = Vector3(48, 65, 48)
		marker.mesh = mesh
		var material := StandardMaterial3D.new()
		material.albedo_color = _poi_color(kind)
		material.roughness = 0.72
		marker.material_override = material
		marker.position.y = 34
		root.add_child(marker)
		var label := _make_label(_poi_icon(kind) + " " + str(point.get("name", "Punto de interés")), Color("#dbe6d2"), 30)
		label.position.y = 92
		root.add_child(label)

func select_at(screen_position: Vector2, camera: Camera3D, max_distance: float = 64.0) -> bool:
	if not is_instance_valid(camera) or not is_visible_in_tree() or not bool(_layer_visibility.pois):
		return false
	var nearest: Node3D = null
	var nearest_distance := max_distance
	for child in get_children():
		if not child is Node3D or not str(child.name).begins_with("POI ") or not child.is_visible_in_tree():
			continue
		var point := child as Node3D
		var screen := camera.unproject_position(point.global_position + Vector3.UP * 65.0)
		var distance := screen.distance_to(screen_position)
		if distance < nearest_distance:
			nearest = point
			nearest_distance = distance
	if nearest == null:
		return false
	var entity: Variant = nearest.get_meta("entity", {})
	if not entity is Dictionary:
		return false
	entity_selected.emit(entity.duplicate(true))
	return true

func set_region_borders(region_ids: PackedByteArray, region_map: Dictionary, terrain: Dictionary, center: Vector2, camera_size: float, viewport_size: Vector2, zoom: float, height_provider: Callable, force: bool = false) -> void:
	_height_provider = height_provider
	if region_ids.is_empty() or terrain.is_empty() or region_map.is_empty():
		return
	if not force and _last_border_center != Vector2.INF and _last_border_center.distance_to(center) < 360.0 and absf(_last_border_zoom - zoom) < 0.012:
		return
	var cols := int(region_map.get("cols", 0))
	var rows := int(region_map.get("rows", 0))
	if cols < 2 or rows < 2 or region_ids.size() < cols * rows:
		return
	_last_border_center = center
	_last_border_zoom = zoom
	var half_x := camera_size * viewport_size.x / maxf(viewport_size.y, 1.0) * 0.62
	var half_z := camera_size * 0.72
	var width := float(terrain["width"])
	var height := float(terrain["height"])
	var global_cols := int(region_map.get("globalCols", cols))
	var global_rows := int(region_map.get("globalRows", rows))
	var origin_col := int(region_map.get("originCol", 0))
	var origin_row := int(region_map.get("originRow", 0))
	var min_col := clampi(floori(((center.x - half_x) / width + 0.5) * (global_cols - 1)) - origin_col - 2, 0, cols - 1)
	var max_col := clampi(ceili(((center.x + half_x) / width + 0.5) * (global_cols - 1)) - origin_col + 2, 0, cols - 1)
	var min_row := clampi(floori(((center.y - half_z) / height + 0.5) * (global_rows - 1)) - origin_row - 2, 0, rows - 1)
	var max_row := clampi(ceili(((center.y + half_z) / height + 0.5) * (global_rows - 1)) - origin_row + 2, 0, rows - 1)
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for row in range(min_row, max_row):
		for col in range(min_col, max_col):
			var index := row * cols + col
			var region_id := region_ids[index]
			if region_id == 255:
				continue
			var global_col := origin_col + col
			var global_row := origin_row + row
			var x0 := float(global_col) / float(global_cols - 1) * width - width * 0.5
			var x1 := float(global_col + 1) / float(global_cols - 1) * width - width * 0.5
			var z0 := float(global_row) / float(global_rows - 1) * height - height * 0.5
			var z1 := float(global_row + 1) / float(global_rows - 1) * height - height * 0.5
			if col + 1 < cols and region_ids[index + 1] != region_id and region_ids[index + 1] != 255:
				var base_x := vertices.size()
				vertices.append(Vector3(x1, _height_at_world(x1, z0) + 24.0, z0))
				vertices.append(Vector3(x1, _height_at_world(x1, z1) + 24.0, z1))
				indices.append(base_x)
				indices.append(base_x + 1)
			if row + 1 < rows and region_ids[index + cols] != region_id and region_ids[index + cols] != 255:
				var base_y := vertices.size()
				vertices.append(Vector3(x0, _height_at_world(x0, z1) + 24.0, z1))
				vertices.append(Vector3(x1, _height_at_world(x1, z1) + 24.0, z1))
				indices.append(base_y)
				indices.append(base_y + 1)
	for child in get_children():
		if child.name == "Fronteras de regiones":
			child.queue_free()
	if vertices.is_empty():
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#efddb4", 0.52)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	var border := MeshInstance3D.new()
	border.name = "Fronteras de regiones"
	border.visible = bool(_layer_visibility.regions)
	border.mesh = mesh
	border.material_override = material
	add_child(border)

func rescale_labels(zoom: float) -> void:
	for label in _labels:
		if is_instance_valid(label):
			label.pixel_size = 12.0 / (float(label.font_size) * maxf(zoom, 0.001))

func _height_at_world(x: float, z: float) -> float:
	return float(_height_provider.call(x, z)) if _height_provider.is_valid() else 0.0

func _make_label(text_value: String, color: Color, font_size: int) -> Label3D:
	var label := Label3D.new()
	label.text = text_value
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = font_size
	label.pixel_size = 0.01
	label.outline_size = 10
	label.modulate = color
	label.outline_modulate = Color("#17211b")
	label.no_depth_test = true
	_labels.append(label)
	return label

func _poi_color(kind: String) -> Color:
	if kind in ["PEAK", "RANGE", "MOUNTAIN_PASS"]:
		return Color("#d8d5c2")
	if kind in ["HARBOR", "NATURAL_HARBOR", "RIVER_CROSSING", "LAKE", "BAY"]:
		return Color("#79b8c6")
	if kind in ["RESOURCE", "RESOURCE_DEPOSIT", "FERTILE_VALLEY"]:
		return Color("#d4b85f")
	return Color("#b2a0d4")

func _poi_icon(kind: String) -> String:
	if kind in ["PEAK", "RANGE", "MOUNTAIN_PASS"]:
		return "▲"
	if kind in ["HARBOR", "NATURAL_HARBOR"]:
		return "⚓"
	if kind == "RUINS":
		return "⌂"
	if kind in ["RESOURCE", "RESOURCE_DEPOSIT"]:
		return "◆"
	if kind == "RIVER_CROSSING":
		return "≈"
	return "✦"

func set_layer_visible(layer: String, is_visible: bool) -> void:
	if _layer_visibility.has(layer): _layer_visibility[layer] = is_visible
	for child in get_children():
		if layer == "pois" and str(child.name).begins_with("POI "): child.visible = is_visible
		elif layer == "regions" and (str(child.name).begins_with("Región ") or child.name == "Fronteras de regiones"): child.visible = is_visible
