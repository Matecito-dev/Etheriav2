@tool
extends Node3D

const VOXEL_GUARD := preload("res://features/village/npcs/village_voxel_guard.gd")
const ROUTE_PLANNER := preload("res://features/village/npcs/village_npc_route_planner.gd")
const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")
const WORLD_WIDTH := 42.64
const WORLD_DEPTH := 26.9
const WALK_SPEED := 2.4
const WALKER_COUNT := 5
const MAX_AUTHORED_WALKERS := 12
const MAX_SPAWN_ROUTE_DISTANCE := 1.4

var _walkers: Array[Node3D] = []
var _walk_route: Array[Vector3] = []
var _walk_segment_lengths: PackedFloat32Array = PackedFloat32Array()
var _walk_route_length := 0.0
var _walker_phases := PackedFloat32Array()
var _walk_clock := 0.0
var _world_width := WORLD_WIDTH
var _world_depth := WORLD_DEPTH
var _ground_sampler: Callable
var _layout_snapshot: Dictionary = {}
var _city_snapshot: Dictionary = {}
var _city_signature := ""
var _spawn_signature := ""
var _walker_spawn_positions: Array[Vector2] = []

func configure(layout: Dictionary, world_width: float, world_depth: float, ground_sampler: Callable, city: Dictionary = {}) -> void:
	_world_width = maxf(world_width, 1.0)
	_world_depth = maxf(world_depth, 1.0)
	_ground_sampler = ground_sampler
	_layout_snapshot = layout.duplicate(true)
	_city_snapshot = city.duplicate(true)
	_city_signature = _building_signature(city)
	_spawn_signature = _spawn_points_signature(layout)
	_build_walkers(_layout_snapshot, _city_snapshot)

func bind_authored_walkers(layout: Dictionary, city: Dictionary, world_width: float, world_depth: float, ground_sampler: Callable) -> void:
	_world_width = maxf(world_width, 1.0)
	_world_depth = maxf(world_depth, 1.0)
	_ground_sampler = ground_sampler
	_layout_snapshot = layout.duplicate(true)
	_city_snapshot = city.duplicate(true)
	_city_signature = _building_signature(city)
	_spawn_signature = _spawn_points_signature(layout)
	_walker_spawn_positions = _authored_spawn_positions(layout)
	_walkers.clear()
	for child in get_children():
		if child is Node3D and str(child.name).begins_with("Guardia"):
			_walkers.append(child as Node3D)
	if _walkers.is_empty():
		_build_walkers(_layout_snapshot, _city_snapshot)
		return
	_walker_phases.resize(_walkers.size())
	_rebuild_walker_route(true)

func refresh_city_snapshot(city: Dictionary) -> void:
	var next_signature := _building_signature(city)
	_city_snapshot = city.duplicate(true)
	if next_signature == _city_signature:
		return
	_city_signature = next_signature
	_rebuild_walker_route(true)

func refresh_layout_snapshot(layout: Dictionary) -> void:
	var previous_spawn_signature := _spawn_signature
	_layout_snapshot = layout.duplicate(true)
	_spawn_signature = _spawn_points_signature(layout)
	_walker_spawn_positions = _authored_spawn_positions(layout)
	var desired_count := _desired_walker_count(_walker_spawn_positions)
	if desired_count != _walkers.size():
		_build_walkers(_layout_snapshot, _city_snapshot)
		return
	_rebuild_walker_route(previous_spawn_signature == _spawn_signature)

func _building_signature(city: Dictionary) -> String:
	var parts := PackedStringArray()
	var buildings: Array = city.get("buildings", []) if city.get("buildings", []) is Array else []
	for value in buildings:
		if not value is Dictionary:
			continue
		var building: Dictionary = value
		parts.append("%s:%s:%s" % [str(building.get("type", "")).to_upper(), str(building.get("positionX", building.get("x", 0))), str(building.get("positionY", building.get("y", 0)))])
	parts.sort()
	return "|".join(parts)

func _process(delta: float) -> void:
	_walk_clock += delta
	_update_walkers()

func _build_walkers(layout: Dictionary, city: Dictionary) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_walkers.clear()
	_walk_route.clear()
	_walk_segment_lengths.clear()
	_walker_phases.clear()
	_walk_route_length = 0.0
	var editor: Dictionary = layout.get("editor", {}) if layout.get("editor", {}) is Dictionary else {}
	var walker_scale := clampf(float(editor.get("walkerScale", 0.68)), 0.2, 2.5)
	var race := str(city.get("race", city.get("faction", city.get("raceId", "human"))))
	_walker_spawn_positions = _authored_spawn_positions(layout)
	var walker_count := _desired_walker_count(_walker_spawn_positions)
	for walker_index in range(walker_count):
		var guard := _instantiate_guard(race, walker_index)
		if guard == null:
			continue
		guard.name = "Guardia %02d · caminando" % (walker_index + 1)
		guard.scale = Vector3.ONE * walker_scale
		add_child(guard)
		_walkers.append(guard)
		_walker_phases.append(float(walker_index) / float(WALKER_COUNT))
	_rebuild_walker_route(false)

func _instantiate_guard(race: String, guard_index: int) -> Node3D:
	var asset_path := VOXEL_ASSETS.patrol_character_model(race)
	var runtime_path := VOXEL_ASSETS.optimized_runtime_model(asset_path)
	var packed := load(runtime_path) as PackedScene if ResourceLoader.exists(runtime_path) else null
	if packed != null:
		var guard := packed.instantiate() as Node3D
		if guard != null:
			var animation_players := guard.find_children("*", "AnimationPlayer", true, false)
			for value in animation_players:
				var animation_player := value as AnimationPlayer
				if animation_player == null:
					continue
				var movement_animation := ""
				for animation_name in ["Walking_A", "Walking_B", "Running_A", "Running_B", "Running_S"]:
					if animation_player.has_animation(animation_name):
						movement_animation = animation_name
						break
				if not movement_animation.is_empty():
					animation_player.play(movement_animation)
					guard.set_meta("guard_asset_path", asset_path)
					guard.set_meta("walk_animation", movement_animation)
					return guard
			guard.free()
	# Preserve a visible fallback if an imported character or its walk clip is
	# missing; normal gameplay uses the race-specific CC0 rigged model above.
	var fallback := VOXEL_GUARD.new() as Node3D
	if fallback != null:
		fallback.call("configure_guard", race, guard_index)
		fallback.set_meta("guard_asset_path", "procedural:voxel-guard")
	return fallback

func _desired_walker_count(spawn_positions: Array[Vector2]) -> int:
	var requested := clampi(spawn_positions.size(), 1, MAX_AUTHORED_WALKERS) if not spawn_positions.is_empty() else WALKER_COUNT
	if Engine.is_editor_hint():
		return requested
	var graphics := get_node_or_null("/root/EtheriaGraphics")
	var profile_limit := int(graphics.call("get_budget", "ambient_npcs", MAX_AUTHORED_WALKERS)) if graphics != null else MAX_AUTHORED_WALKERS
	return mini(requested, maxi(1, profile_limit))

func _authored_spawn_positions(layout: Dictionary) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var objects: Array = layout.get("sceneObjects", []) if layout.get("sceneObjects", []) is Array else []
	for item in objects:
		if not item is Dictionary or str(item.get("kind", "")) != "npc_spawn":
			continue
		var x := clampf(float(item.get("x", 0.5)), 0.0, 1.0)
		var z := clampf(float(item.get("z", 0.5)), 0.0, 1.0)
		result.append(Vector2((x - 0.5) * _world_width, (z - 0.5) * _world_depth))
		if result.size() >= MAX_AUTHORED_WALKERS:
			break
	return result

func _spawn_points_signature(layout: Dictionary) -> String:
	var values := PackedStringArray()
	var objects: Array = layout.get("sceneObjects", []) if layout.get("sceneObjects", []) is Array else []
	for item in objects:
		if item is Dictionary and str(item.get("kind", "")) == "npc_spawn":
			values.append("%s:%0.5f:%0.5f" % [str(item.get("id", "")), float(item.get("x", 0.5)), float(item.get("z", 0.5))])
	values.sort()
	return "|".join(values)

func nearest_safe_route_point(world_position: Vector2) -> Vector2:
	if _walk_route.size() < 2:
		return world_position
	var nearest := _walk_route[0]
	var best_distance_squared := INF
	for index in range(_walk_route.size()):
		var from := Vector2(_walk_route[index].x, _walk_route[index].z)
		var to := Vector2(_walk_route[(index + 1) % _walk_route.size()].x, _walk_route[(index + 1) % _walk_route.size()].z)
		var segment := to - from
		var fraction := clampf((world_position - from).dot(segment) / maxf(segment.length_squared(), 0.001), 0.0, 1.0)
		var closest := from.lerp(to, fraction)
		var distance_squared := world_position.distance_squared_to(closest)
		if distance_squared < best_distance_squared:
			best_distance_squared = distance_squared
			nearest = Vector3(closest.x, 0.0, closest.y)
	return Vector2(nearest.x, nearest.z)

func validate_spawn_points() -> PackedStringArray:
	var issues := PackedStringArray()
	var objects: Array = _layout_snapshot.get("sceneObjects", []) if _layout_snapshot.get("sceneObjects", []) is Array else []
	var spawn_count := 0
	for item in objects:
		if not item is Dictionary or str(item.get("kind", "")) != "npc_spawn":
			continue
		spawn_count += 1
		if _walk_route.size() < 2:
			issues.append("El punto de guardia %s no tiene una ruta segura disponible." % str(item.get("id", "sin nombre")))
			continue
		var point := Vector2((float(item.get("x", 0.5)) - 0.5) * _world_width, (float(item.get("z", 0.5)) - 0.5) * _world_depth)
		var route_point := nearest_safe_route_point(point)
		if point.distance_to(route_point) > MAX_SPAWN_ROUTE_DISTANCE:
			issues.append("El punto de guardia %s está a %.1f m de la ruta segura (máximo %.1f m)." % [str(item.get("id", "sin nombre")), point.distance_to(route_point), MAX_SPAWN_ROUTE_DISTANCE])
	if spawn_count > MAX_AUTHORED_WALKERS:
		issues.append("Hay %d puntos de guardia; el máximo de la aldea es %d." % [spawn_count, MAX_AUTHORED_WALKERS])
	return issues
func _rebuild_walker_route(preserve_position: bool) -> void:
	var previous_positions: Array[Vector2] = []
	if preserve_position:
		for walker in _walkers:
			if is_instance_valid(walker):
				previous_positions.append(Vector2(walker.position.x, walker.position.z))
	var route_points := _authored_route(_layout_snapshot)
	if route_points.size() < 2:
		# Patrol a broad circuit through the open village. The planner detours
		# around actual building and prop footprints, so the guards stay visible
		# without clipping through the larger new models.
		route_points = [Vector2(-15.0, -10.6), Vector2(15.0, -10.6), Vector2(15.0, 10.6), Vector2(-15.0, 10.6)]
	var safe_route := ROUTE_PLANNER.plan(_layout_snapshot, _city_snapshot, _world_width, _world_depth, route_points)
	_walk_route.clear()
	if safe_route.size() < 2:
		push_warning("No se encontró un circuito seguro para la patrulla; se oculta el grupo antes que atraviese edificios o murallas.")
		for walker in _walkers:
			if is_instance_valid(walker):
				walker.visible = false
		return
	for point in safe_route:
		_walk_route.append(Vector3(point.x, _ground_height(point.x / _world_width + 0.5, point.y / _world_depth + 0.5), point.y))
	_rebuild_route_lengths()
	if _walk_route_length <= 0.001:
		for walker in _walkers:
			if is_instance_valid(walker):
				walker.visible = false
		return
	if _walker_phases.size() != _walkers.size():
		_walker_phases.resize(_walkers.size())
	if preserve_position and previous_positions.size() == _walkers.size():
		var base_distance := fposmod(_walk_clock * WALK_SPEED, _walk_route_length)
		for index in range(_walkers.size()):
			var route_distance := _nearest_route_distance(previous_positions[index])
			_walker_phases[index] = fposmod((route_distance - base_distance) / _walk_route_length, 1.0)
	else:
		_walk_clock = 0.0
		for index in range(_walkers.size()):
			if index < _walker_spawn_positions.size():
				var spawn_route_distance := _nearest_route_distance(_walker_spawn_positions[index])
				_walker_phases[index] = fposmod(spawn_route_distance / _walk_route_length, 1.0)
			else:
				_walker_phases[index] = float(index) / float(maxi(1, _walkers.size()))
	for walker in _walkers:
		if is_instance_valid(walker):
			walker.visible = true
	_update_walkers()
func _nearest_route_distance(position: Vector2) -> float:
	var accumulated := 0.0
	var best_distance_squared := INF
	var best_route_distance := 0.0
	for index in range(_walk_route.size()):
		var from: Vector2 = Vector2(_walk_route[index].x, _walk_route[index].z)
		var to: Vector2 = Vector2(_walk_route[(index + 1) % _walk_route.size()].x, _walk_route[(index + 1) % _walk_route.size()].z)
		var segment := to - from
		var length_squared := segment.length_squared()
		var fraction := clampf((position - from).dot(segment) / maxf(length_squared, 0.001), 0.0, 1.0)
		var closest := from + segment * fraction
		var distance_squared := position.distance_squared_to(closest)
		var length := sqrt(length_squared)
		if distance_squared < best_distance_squared:
			best_distance_squared = distance_squared
			best_route_distance = accumulated + length * fraction
		accumulated += length
	return best_route_distance

func _authored_route(layout: Dictionary) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var editor: Dictionary = layout.get("editor", {}) if layout.get("editor", {}) is Dictionary else {}
	var route: Array = editor.get("walkerRoute", []) if editor.get("walkerRoute", []) is Array else []
	if route.size() < 2:
		var roads: Array = layout.get("roads", []) if layout.get("roads", []) is Array else []
		var chosen_road: Dictionary = {}
		for road in roads:
			if road is Dictionary and str(road.get("kind", "")) == "main":
				chosen_road = road
				break
		if chosen_road.is_empty() and not roads.is_empty() and roads[0] is Dictionary:
			chosen_road = roads[0]
		if not chosen_road.is_empty():
			route = chosen_road.get("points", []) if chosen_road.get("points", []) is Array else []
	for route_point in route:
		if not route_point is Dictionary:
			continue
		var x := clampf(float(route_point.get("x", 0.5)), 0.0, 1.0)
		var z := clampf(float(route_point.get("z", route_point.get("y", 0.5))), 0.0, 1.0)
		result.append(Vector2((x - 0.5) * _world_width, (z - 0.5) * _world_depth))
	return result

func _rebuild_route_lengths() -> void:
	_walk_segment_lengths.clear()
	_walk_route_length = 0.0
	for index in range(_walk_route.size()):
		var from: Vector3 = _walk_route[index]
		var to: Vector3 = _walk_route[(index + 1) % _walk_route.size()]
		var length := Vector2(to.x - from.x, to.z - from.z).length()
		_walk_segment_lengths.append(length)
		_walk_route_length += length

func _update_walkers() -> void:
	if _walkers.is_empty() or _walk_route.size() < 2 or _walk_route_length <= 0.001:
		return
	for walker_index in range(_walkers.size()):
		var walker := _walkers[walker_index]
		if not is_instance_valid(walker):
			continue
		var phase := float(_walker_phases[walker_index]) if walker_index < _walker_phases.size() else float(walker_index) / float(maxi(1, _walkers.size()))
		var distance := fposmod(_walk_clock * WALK_SPEED + phase * _walk_route_length, _walk_route_length)
		var segment := 0
		while segment < _walk_segment_lengths.size() - 1 and distance > _walk_segment_lengths[segment]:
			distance -= _walk_segment_lengths[segment]
			segment += 1
		var from: Vector3 = _walk_route[segment]
		var to: Vector3 = _walk_route[(segment + 1) % _walk_route.size()]
		var segment_length := maxf(_walk_segment_lengths[segment], 0.001)
		var position := from.lerp(to, clampf(distance / segment_length, 0.0, 1.0))
		position.y = _ground_height(position.x / _world_width + 0.5, position.z / _world_depth + 0.5)
		walker.position = position
		var direction := Vector2(to.x - from.x, to.z - from.z)
		if direction.length() > 0.01:
			walker.rotation.y = atan2(direction.x, direction.y)
func _ground_height(x: float, z: float) -> float:
	return float(_ground_sampler.call(x, z)) if _ground_sampler.is_valid() else 0.0
