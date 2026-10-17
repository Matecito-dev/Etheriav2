extends Node3D

signal entity_selected(entity: Dictionary)
signal selection_cleared

const RACE_COLORS := {"HUMAN": "blue", "ELF": "green", "ORC": "yellow", "DWARF": "red"}
const BUILDINGS_ROOT := "res://assets/3d/kaykit-medieval-hex/gltf/buildings/"
const ADVENTURER_ROOT := "res://assets/3d/kaykit-adventurers/"
const BARBARIAN_TENT := "res://assets/3d/kaykit-medieval-hex/gltf/decoration/props/tent.gltf"
const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")
const CITY_ICON := preload("res://assets/ui/etheria/icons/game-icons/delapouite/castle.svg")
const CAMP_ICON := preload("res://assets/ui/etheria/icons/game-icons/lorc/campfire.svg")

var _city_id := ""
var _camera: Camera3D
var _height_provider: Callable
var _roads_component: Node3D
var _city_nodes: Array[Node3D] = []
var _camp_nodes: Array[Node3D] = []
var _cluster_nodes: Array[Node3D] = []
var _city_visuals: Array[Dictionary] = []
var _camp_visuals: Array[Dictionary] = []
var _movement_nodes: Array[Dictionary] = []
var _alliance_nodes: Array[Node3D] = []
var _labels: Array[Label3D] = []
var _layer_visibility := {"cities": true, "camps": true, "movements": true, "alliances": true, "own_movements": true, "visible_movements": true}
var _detailed_markers := true
var _current_zoom := 0.16

func configure(city_id: String, camera: Camera3D, height_provider: Callable, roads_component: Node3D) -> void:
	_city_id = city_id
	_camera = camera
	_height_provider = height_provider
	_roads_component = roads_component

func build_cities(cities: Array) -> void:
	for node in _city_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_city_nodes.clear()
	_city_visuals.clear()
	_alliance_nodes.clear()
	var ordered_cities := cities.duplicate()
	var focus := _camera_focus()
	ordered_cities.sort_custom(func(a: Variant, b: Variant) -> bool:
		if not a is Dictionary: return false
		if not b is Dictionary: return true
		var own_a := str(a.get("id", "")) == _city_id
		var own_b := str(b.get("id", "")) == _city_id
		if own_a != own_b: return own_a
		var distance_a := Vector2(float(a.get("posX", 0.0)) - focus.x, float(a.get("posY", 0.0)) - focus.y).length_squared()
		var distance_b := Vector2(float(b.get("posX", 0.0)) - focus.x, float(b.get("posY", 0.0)) - focus.y).length_squared()
		return distance_a < distance_b
	)
	var model_budget := _city_model_budget()
	for city_variant in ordered_cities:
		if not city_variant is Dictionary:
			continue
		var city: Dictionary = city_variant
		var x := float(city.get("posX", 0.0))
		var z := float(city.get("posY", 0.0))
		var root := Node3D.new()
		root.name = "Ciudad " + str(city.get("name", ""))
		root.position = Vector3(x, _height_at_world(x, z), z)
		root.set_meta("entity", {"kind": "city", "id": city.get("id", ""), "name": city.get("name", "Ciudad"), "race": city.get("race", "HUMAN"), "power": city.get("power", 0), "allianceId": city.get("allianceId"), "allianceName": city.get("allianceName"), "allianceTag": city.get("allianceTag"), "worldId": city.get("worldId"), "posX": x, "posY": z, "isOwn": str(city.get("id", "")) == _city_id, "heraldry": city.get("heraldry", {})})
		root.add_to_group("worldmap_cities")
		add_child(root)
		_add_marker_ring(root, Color("#e9c66d") if str(city.get("id", "")) == _city_id else Color("#dae5c6"), 235.0)
		var alliance_id := str(city.get("allianceId", ""))
		if not alliance_id.is_empty():
			var alliance_label := _make_label("⚑ " + str(city.get("allianceTag", "")), _alliance_color(alliance_id), 30)
			alliance_label.name = "Insignia de alianza"
			alliance_label.position = Vector3(0, 185, 0)
			alliance_label.set_meta("entity", {"kind": "alliance", "id": alliance_id, "name": str(city.get("allianceName", "Alianza")), "tag": str(city.get("allianceTag", "")), "posX": x, "posY": z, "worldId": city.get("worldId")})
			alliance_label.add_to_group("worldmap_alliances")
			alliance_label.visible = bool(_layer_visibility.alliances)
			root.add_child(alliance_label)
			_alliance_nodes.append(alliance_label)
		var race_color := str(RACE_COLORS.get(str(city.get("race", "HUMAN")), "blue"))
		var model: Node3D = _instantiate_asset(BUILDINGS_ROOT + race_color + "/building_castle_" + race_color + ".gltf") if model_budget > 0 else null
		if model != null:
			model_budget -= 1
			model.scale = Vector3.ONE * 72.0
			root.add_child(model)
		var proxy := _make_lod_marker(Color("#d6bd75") if race_color != "yellow" else Color("#dfbd4c"), 92.0)
		proxy.visible = model == null or not _detailed_markers
		root.add_child(proxy)
		if model != null: model.visible = _detailed_markers
		var icon := _make_screen_marker(CITY_ICON, Color("#ffe08a") if str(city.get("id", "")) == _city_id else Color("#f5e7c7"), 54.0)
		icon.name = "Icono estratégico de ciudad"
		icon.position = Vector3(0, 470, 0)
		# Keep a clear strategic marker over 3D models too. Models can blend into
		# terrain at regional zoom and were making cities appear to have no icon.
		icon.visible = true
		root.add_child(icon)
		var banner := Sprite3D.new()
		banner.name = "Estandarte de ciudad"
		banner.position = Vector3(0, 270, 0)
		banner.pixel_size = 0.55
		banner.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		banner.no_depth_test = true
		banner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		banner.texture = EtheriaHeraldry.emblem_texture(city.get("heraldry"), str(city.get("userId", city.get("id", "etheria"))), "city-banner", 128)
		root.add_child(banner)
		var label := _make_label(str(city.get("name", "Ciudad")), Color("#f5e7c7"), 40)
		label.position = Vector3(0, 650, 0)
		root.add_child(label)
		_city_visuals.append({"model": model, "proxy": proxy, "icon": icon, "banner": banner, "label": label})
		_city_nodes.append(root)
	update_visibility()

func build_camps(camps: Array) -> void:
	for node in _camp_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_camp_nodes.clear()
	_camp_visuals.clear()
	var ordered_camps := camps.duplicate()
	var focus := _camera_focus()
	ordered_camps.sort_custom(func(a: Variant, b: Variant) -> bool:
		if not a is Dictionary: return false
		if not b is Dictionary: return true
		var distance_a := Vector2(float(a.get("posX", 0.0)) - focus.x, float(a.get("posY", 0.0)) - focus.y).length_squared()
		var distance_b := Vector2(float(b.get("posX", 0.0)) - focus.x, float(b.get("posY", 0.0)) - focus.y).length_squared()
		return distance_a < distance_b
	)
	var model_budget := _camp_model_budget()
	for camp_variant in ordered_camps:
		if not camp_variant is Dictionary:
			continue
		var camp: Dictionary = camp_variant
		if str(camp.get("status", "ACTIVE")) != "ACTIVE":
			continue
		var x := float(camp.get("posX", 0))
		var z := float(camp.get("posY", 0))
		var root := Node3D.new()
		root.name = "Campamento " + str(camp.get("name", "Bárbaro"))
		root.position = Vector3(x, _height_at_world(x, z), z)
		root.set_meta("entity", {"kind": "camp", "id": camp.get("id", ""), "name": camp.get("name", "Campamento bárbaro"), "level": camp.get("level", 1), "archetype": camp.get("archetype", ""), "estimatedPower": camp.get("estimatedPower", 0), "posX": x, "posY": z, "status": camp.get("status", "ACTIVE")})
		root.add_to_group("worldmap_camps")
		add_child(root)
		_add_marker_ring(root, Color("#d77449"), 210.0)
		var tent: Node3D = _instantiate_asset(BARBARIAN_TENT) if model_budget > 0 else null
		if tent != null:
			model_budget -= 1
			tent.scale = Vector3.ONE * 100.0
			root.add_child(tent)
		var barbarian: Node3D = _instantiate_asset(ADVENTURER_ROOT + "Barbarian.glb") if tent != null else null
		if barbarian != null:
			barbarian.position = Vector3(95, 0, 45)
			barbarian.scale = Vector3.ONE * 70.0
			root.add_child(barbarian)
			_play_first_animation(barbarian, "Idle")
		var proxy := _make_lod_marker(Color("#c77b4c"), 88.0)
		proxy.visible = tent == null or not _detailed_markers
		root.add_child(proxy)
		var icon := _make_screen_marker(CAMP_ICON, Color("#ffd0a0"), 50.0)
		icon.name = "Icono estratégico de campamento"
		icon.position = Vector3(0, 560, 0)
		icon.visible = true
		root.add_child(icon)
		if tent != null: tent.visible = _detailed_markers
		if barbarian != null: barbarian.visible = _detailed_markers
		var label := _make_label(str(camp.get("name", "Bárbaros")) + " · Nv " + str(camp.get("level", 1)), Color("#ffd7be"), 34)
		label.position = Vector3(0, 720, 0)
		root.add_child(label)
		_camp_visuals.append({"tent": tent, "barbarian": barbarian, "proxy": proxy, "icon": icon, "label": label})
		_camp_nodes.append(root)
	update_visibility()

func build_clusters(clusters: Array) -> void:
	for node in _cluster_nodes:
		if is_instance_valid(node): node.queue_free()
	_cluster_nodes.clear()
	for item_variant in clusters:
		if not item_variant is Dictionary: continue
		var item: Dictionary = item_variant
		var city_count := int(item.get("cityCount", 0))
		var camp_count := int(item.get("campCount", 0))
		var root := Node3D.new()
		root.name = "Grupo de ciudades %d,%d" % [int(item.get("posX", 0)), int(item.get("posY", 0))]
		var x := float(item.get("posX", 0)); var z := float(item.get("posY", 0))
		root.position = Vector3(x, _height_at_world(x, z), z)
		root.set_meta("entity", {"kind": "cluster", "id": item.get("id", ""), "name": "Zona estratégica", "cityCount": city_count, "campCount": camp_count, "posX": x, "posY": z})
		root.add_to_group("worldmap_clusters")
		add_child(root)
		_add_marker_ring(root, Color("#e9c66d"), 260.0 + minf(float(city_count + camp_count), 16.0) * 12.0)
		var marker := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = 132.0 + minf(float(city_count), 16.0) * 12.0
		mesh.height = mesh.radius * 2.0
		marker.mesh = mesh
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("#d6a64d")
		material.metallic = 0.28
		marker.material_override = material
		root.add_child(marker)
		var label := _make_label("%d ciudades · %d campamentos" % [city_count, camp_count], Color("#f4dfaa"), 36)
		label.position.y = 760.0
		root.add_child(label)
		var show_city := city_count > 0
		var show_camp := camp_count > 0
		var icon_offset := 22.0 / maxf(_current_zoom, 0.001) if show_city and show_camp else 0.0
		if show_city:
			var city_icon := _make_screen_marker(CITY_ICON, Color("#ffe08a"), 28.0)
			city_icon.name = "Icono de ciudades agrupadas"
			city_icon.position = Vector3(-icon_offset, 320.0, 0.0)
			root.add_child(city_icon)
		if show_camp:
			var camp_icon := _make_screen_marker(CAMP_ICON, Color("#ffd0a0"), 28.0)
			camp_icon.name = "Icono de campamentos agrupados"
			camp_icon.position = Vector3(icon_offset, 320.0, 0.0)
			root.add_child(camp_icon)
		_cluster_nodes.append(root)
	update_visibility()

func build_movements(movements: Array) -> void:
	if is_instance_valid(_roads_component):
		_roads_component.call("clear_movement_routes")
	for entry in _movement_nodes:
		var node: Node3D = entry.get("node")
		if is_instance_valid(node):
			node.queue_free()
	_movement_nodes.clear()
	var ordered_movements := movements.duplicate()
	var focus := _camera_focus()
	ordered_movements.sort_custom(func(a: Variant, b: Variant) -> bool:
		if not a is Dictionary: return false
		if not b is Dictionary: return true
		var a_from: Dictionary = a.get("from", {}) if a.get("from", {}) is Dictionary else {}
		var a_to: Dictionary = a.get("to", {}) if a.get("to", {}) is Dictionary else {}
		var b_from: Dictionary = b.get("from", {}) if b.get("from", {}) is Dictionary else {}
		var b_to: Dictionary = b.get("to", {}) if b.get("to", {}) is Dictionary else {}
		var a_mid := Vector2((float(a_from.get("x", 0)) + float(a_to.get("x", 0))) * 0.5, (float(a_from.get("y", 0)) + float(a_to.get("y", 0))) * 0.5)
		var b_mid := Vector2((float(b_from.get("x", 0)) + float(b_to.get("x", 0))) * 0.5, (float(b_from.get("y", 0)) + float(b_to.get("y", 0))) * 0.5)
		return a_mid.distance_squared_to(focus) < b_mid.distance_squared_to(focus)
	)
	var route_budget := EtheriaGraphics.get_budget("map_routes", 1200) if is_instance_valid(EtheriaGraphics) else 1200
	var unit_budget := EtheriaGraphics.get_budget("map_units", 96) if is_instance_valid(EtheriaGraphics) else 96
	if _current_zoom < 0.105: unit_budget = mini(unit_budget, 24)
	var rendered_routes := 0
	var rendered_units := 0
	for movement_variant in ordered_movements:
		if not movement_variant is Dictionary:
			continue
		var movement: Dictionary = movement_variant
		var from: Dictionary = movement.get("from", {})
		var to: Dictionary = movement.get("to", {})
		var path: Array = movement.get("path", []) if movement.get("path", []) is Array else []
		var points: Array[Vector2] = []
		for point in path:
			if point is Dictionary:
				points.append(Vector2(float(point.get("x", 0)), float(point.get("y", 0))))
		if points.is_empty():
			points = [Vector2(float(from.get("x", 0)), float(from.get("y", 0))), Vector2(float(to.get("x", 0)), float(to.get("y", 0)))]
		if str(movement.get("status", "MARCHING")) == "RETURNING":
			points.reverse()
		if points.size() < 2:
			continue
		if rendered_routes >= route_budget: continue
		var own_movement := bool(movement.get("isOwn", false))
		if is_instance_valid(_roads_component):
			_roads_component.call("add_movement_route", points, str(movement.get("id", "")), _height_provider, own_movement)
		rendered_routes += 1
		if rendered_units >= unit_budget: continue
		var unit := Node3D.new()
		unit.name = "Unidad en marcha"
		var movement_id := str(movement.get("id", ""))
		var movement_type := str(movement.get("type", "MARCH"))
		var movement_status := str(movement.get("status", "MARCHING"))
		unit.set_meta("entity", {
			"kind": "movement", "id": movement_id, "name": "Marcha visible",
			"movementType": movement_type, "status": movement_status, "isOwn": own_movement,
			"arrivesAt": str(movement.get("arrivesAt", "")), "returnsAt": str(movement.get("returnsAt", "")),
			"posX": float(from.get("x", 0.0)), "posY": float(from.get("y", 0.0)),
		})
		unit.add_to_group("worldmap_movements")
		unit.add_to_group("worldmap_own_movements" if own_movement else "worldmap_visible_movements")
		add_child(unit)
		var is_barbarian := str(movement.get("type", "")).begins_with("BARBARIAN")
		var model := _instantiate_asset(ADVENTURER_ROOT + ("Barbarian.glb" if is_barbarian else "Knight.glb"))
		if model != null:
			model.scale = Vector3.ONE * (42.0 if is_barbarian else 48.0)
			unit.add_child(model)
			_play_first_animation(model, "Running_A")
		else:
			_add_fallback_unit(unit, is_barbarian)
		_movement_nodes.append({"node": unit, "movement": movement, "points": points, "is_own": own_movement})
		rendered_units += 1
	update_moving_units()
	update_visibility()

func update_moving_units() -> void:
	var now := EtheriaWorldTime.get_unix_time()
	for entry in _movement_nodes:
		var node: Node3D = entry["node"]
		if not is_instance_valid(node):
			continue
		var movement: Dictionary = entry["movement"]
		var points: Array = entry["points"]
		var start_text := str(movement.get("startedAt", ""))
		var end_text := str(movement.get("arrivesAt", ""))
		if str(movement.get("status", "")) == "RETURNING":
			start_text = str(movement.get("resolvedAt", start_text))
			end_text = str(movement.get("returnsAt", end_text))
		var start_time := float(Time.get_unix_time_from_datetime_string(start_text)) if not start_text.is_empty() else now
		var end_time := float(Time.get_unix_time_from_datetime_string(end_text)) if not end_text.is_empty() else now + 1.0
		var duration := maxf(end_time - start_time, 1.0)
		var progress := clampf((now - start_time) / duration, 0.0, 1.0)
		var segment_position := progress * float(points.size() - 1)
		var segment := mini(floori(segment_position), points.size() - 2)
		var local_t := segment_position - float(segment)
		var point_a: Vector2 = points[segment]
		var point_b: Vector2 = points[segment + 1]
		var x := lerpf(point_a.x, point_b.x, local_t)
		var z := lerpf(point_a.y, point_b.y, local_t)
		node.position = Vector3(x, _height_at_world(x, z) + 65.0, z)
		var public_entity: Variant = node.get_meta("entity", {})
		if public_entity is Dictionary:
			public_entity["posX"] = x
			public_entity["posY"] = z
			node.set_meta("entity", public_entity)
		var direction := Vector3(point_b.x - point_a.x, 0, point_b.y - point_a.y)
		if direction.length_squared() > 0.01:
			node.rotation.y = atan2(direction.x, direction.z)

func refresh_terrain_heights() -> void:
	for node in _city_nodes + _camp_nodes + _cluster_nodes:
		if not is_instance_valid(node): continue
		var entity: Variant = node.get_meta("entity", {})
		if not entity is Dictionary: continue
		node.position.y = _height_at_world(float(entity.get("posX", 0.0)), float(entity.get("posY", 0.0)))
	update_moving_units()

func update_visibility() -> void:
	for node in _city_nodes + _camp_nodes + _cluster_nodes:
		if is_instance_valid(node):
			var layers_visible := true
			if node.is_in_group("worldmap_clusters"):
				var entity: Dictionary = node.get_meta("entity", {})
				layers_visible = (int(entity.get("cityCount", 0)) > 0 and bool(_layer_visibility.cities)) or (int(entity.get("campCount", 0)) > 0 and bool(_layer_visibility.camps))
			else:
				var layer := "camps" if node.is_in_group("worldmap_camps") else "cities"
				layers_visible = bool(_layer_visibility[layer])
			node.visible = layers_visible and _is_world_point_visible(node.global_position + Vector3.UP * 70.0)
	for entry in _movement_nodes:
		var node: Node3D = entry.get("node")
		if is_instance_valid(node):
			var own_layer := bool(_layer_visibility.own_movements) if bool(entry.get("is_own", false)) else bool(_layer_visibility.visible_movements)
			node.visible = bool(_layer_visibility.movements) and own_layer and _is_world_point_visible(node.global_position)

func set_layer_visible(layer: String, is_visible: bool) -> void:
	if _layer_visibility.has(layer): _layer_visibility[layer] = is_visible
	var group_name := "worldmap_%s" % layer
	for node in get_tree().get_nodes_in_group(group_name):
		if is_ancestor_of(node): node.visible = is_visible
	if layer in ["own_movements", "visible_movements", "movements"]:
		for entry in _movement_nodes:
			var node := entry.get("node") as Node3D
			if not is_instance_valid(node): continue
			var own_layer := bool(_layer_visibility.own_movements) if bool(entry.get("is_own", false)) else bool(_layer_visibility.visible_movements)
			node.visible = bool(_layer_visibility.movements) and own_layer and _is_world_point_visible(node.global_position)
	if layer == "cities":
		update_visibility()
	if layer == "camps":
		update_visibility()

func select_at(screen_position: Vector2) -> bool:
	if _camera == null:
		return false
	var nearest: Node3D = null
	var nearest_distance := 64.0
	var selectable: Array[Node3D] = []
	selectable.append_array(_city_nodes)
	selectable.append_array(_camp_nodes)
	selectable.append_array(_cluster_nodes)
	selectable.append_array(_alliance_nodes)
	for entry in _movement_nodes:
		var moving_node := entry.get("node") as Node3D
		if is_instance_valid(moving_node): selectable.append(moving_node)
	for node in selectable:
		if not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		var select_height := 30.0
		if node.is_in_group("worldmap_cities"):
			select_height = 470.0
		elif node.is_in_group("worldmap_camps"):
			select_height = 560.0
		elif node.is_in_group("worldmap_clusters"):
			select_height = 320.0
		elif not node.is_in_group("worldmap_alliances") and not node.is_in_group("worldmap_movements"):
			select_height = 135.0
		var screen := _camera.unproject_position(node.global_position + Vector3.UP * select_height)
		var distance := screen.distance_to(screen_position)
		if distance < nearest_distance:
			nearest = node
			nearest_distance = distance
	if nearest == null:
		return false
	var entity: Variant = nearest.get_meta("entity", {})
	if entity is Dictionary:
		entity_selected.emit(entity.duplicate(true))
		return true
	return false

func rescale_labels(zoom: float) -> void:
	var safe_zoom := maxf(zoom, 0.001)
	_current_zoom = safe_zoom
	if _detailed_markers and safe_zoom < 0.082:
		_detailed_markers = false
	elif not _detailed_markers and safe_zoom > 0.105:
		_detailed_markers = true
	var show_labels := safe_zoom >= 0.105
	for visual in _city_visuals:
		var model := visual.get("model") as Node3D
		if is_instance_valid(model): model.visible = _detailed_markers
		var proxy := visual.get("proxy") as Node3D
		if is_instance_valid(proxy): proxy.visible = not is_instance_valid(model) or not _detailed_markers
		var city_icon := visual.get("icon") as Sprite3D
		if is_instance_valid(city_icon):
			city_icon.pixel_size = _screen_marker_pixel_size(city_icon.texture, 54.0, safe_zoom)
			city_icon.visible = true
		var banner := visual.get("banner") as Sprite3D
		if is_instance_valid(banner): banner.visible = show_labels
		var city_label := visual.get("label") as Label3D
		if is_instance_valid(city_label): city_label.visible = show_labels
	for visual in _camp_visuals:
		var tent := visual.get("tent") as Node3D
		if is_instance_valid(tent): tent.visible = _detailed_markers
		var barbarian := visual.get("barbarian") as Node3D
		if is_instance_valid(barbarian): barbarian.visible = _detailed_markers
		var proxy := visual.get("proxy") as Node3D
		if is_instance_valid(proxy): proxy.visible = not is_instance_valid(tent) or not _detailed_markers
		var camp_icon := visual.get("icon") as Sprite3D
		if is_instance_valid(camp_icon):
			camp_icon.pixel_size = _screen_marker_pixel_size(camp_icon.texture, 50.0, safe_zoom)
			camp_icon.visible = true
		var camp_label := visual.get("label") as Label3D
		if is_instance_valid(camp_label): camp_label.visible = show_labels
	for label in _labels:
		if is_instance_valid(label):
			label.pixel_size = 12.0 / (float(label.font_size) * safe_zoom)

func _is_world_point_visible(world_position: Vector3, margin: float = 220.0) -> bool:
	if _camera == null or not is_instance_valid(_camera):
		return false
	if _camera.is_position_behind(world_position):
		return false
	var viewport := _camera.get_viewport().get_visible_rect()
	if viewport.size.x <= 0.0 or viewport.size.y <= 0.0:
		return false
	return viewport.grow(margin).has_point(_camera.unproject_position(world_position))

func _height_at_world(x: float, z: float) -> float:
	return float(_height_provider.call(x, z)) if _height_provider.is_valid() else 0.0

func _add_marker_ring(parent: Node3D, color: Color, radius: float) -> void:
	var ring := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = 8
	cylinder.radial_segments = 24
	ring.mesh = cylinder
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color.r, color.g, color.b, 0.32)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.65
	ring.material_override = material
	ring.position.y = 5
	parent.add_child(ring)

func _alliance_color(alliance_id: String) -> Color:
	var palette: Array[Color] = [Color("#8ecbaf"), Color("#83b5dc"), Color("#d39ad7"), Color("#d6a45b"), Color("#dc8880"), Color("#b7bb71")]
	return palette[int(hash(alliance_id) & 0x7fffffff) % palette.size()]

func _make_lod_marker(color: Color, radius: float) -> MeshInstance3D:
	var marker := MeshInstance3D.new()
	marker.name = "Marcador estratégico de bajo detalle"
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	marker.mesh = mesh
	marker.position.y = radius
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.78
	marker.material_override = material
	return marker

func _make_screen_marker(texture: Texture2D, tint: Color, target_pixels: float) -> Sprite3D:
	var marker := Sprite3D.new()
	marker.texture = texture
	marker.modulate = tint
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.shaded = false
	marker.no_depth_test = true
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.pixel_size = _screen_marker_pixel_size(texture, target_pixels, _current_zoom)
	return marker

func _screen_marker_pixel_size(texture: Texture2D, target_pixels: float, zoom: float) -> float:
	var texture_width := float(texture.get_width()) if is_instance_valid(texture) else 512.0
	return target_pixels / (maxf(texture_width, 1.0) * maxf(zoom, 0.001))

func _camera_focus() -> Vector2:
	if is_instance_valid(get_parent()):
		var target: Variant = get_parent().get("_camera_target")
		if target is Vector3: return Vector2(target.x, target.z)
	return Vector2(_camera.global_position.x, _camera.global_position.z) if is_instance_valid(_camera) else Vector2.ZERO

func _city_model_budget() -> int:
	return EtheriaGraphics.get_budget("city_models", 420) if is_instance_valid(EtheriaGraphics) else 420

func _camp_model_budget() -> int:
	return EtheriaGraphics.get_budget("camp_models", 180) if is_instance_valid(EtheriaGraphics) else 180

func _add_fallback_city(parent: Node3D, color_name: String) -> void:
	var color := Color("#b89452") if color_name == "yellow" else Color("#9d5741")
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(85, 90, 75)
	body.mesh = box
	body.position.y = 45
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	body.material_override = material
	parent.add_child(body)
	var roof := MeshInstance3D.new()
	var roof_mesh := PrismMesh.new()
	roof_mesh.size = Vector3(110, 65, 98)
	roof.mesh = roof_mesh
	roof.position.y = 118
	roof.material_override = material
	parent.add_child(roof)

func _add_fallback_camp(parent: Node3D) -> void:
	var tent := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(90, 85, 90)
	tent.mesh = prism
	tent.position.y = 40
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#8f4f32")
	tent.material_override = material
	parent.add_child(tent)

func _add_fallback_unit(parent: Node3D, barbarian: bool) -> void:
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 14
	capsule.height = 62
	body.mesh = capsule
	body.position.y = 31
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#9b503a") if barbarian else Color("#d4bd80")
	body.material_override = material
	parent.add_child(body)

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

func _instantiate_asset(path: String) -> Node3D:
	var runtime_path := VOXEL_ASSETS.optimized_runtime_model(path)
	if not ResourceLoader.exists(runtime_path):
		return null
	var scene := load(runtime_path) as PackedScene
	if scene == null:
		return null
	return scene.instantiate() as Node3D

func _play_first_animation(root: Node, preferred: String) -> void:
	for child in root.find_children("*", "AnimationPlayer", true, false):
		var player := child as AnimationPlayer
		if player.has_animation(preferred):
			player.play(preferred)
			return
		for animation in ["Walking_A", "Running_A", "Idle"]:
			if player.has_animation(animation):
				player.play(animation)
				return
