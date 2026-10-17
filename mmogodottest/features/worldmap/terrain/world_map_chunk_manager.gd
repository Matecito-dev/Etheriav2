@tool
extends Node3D

signal chunk_requested(cx: int, cy: int, lod: int)
signal terrain_chunk_ready(cx: int, cy: int)

const CHUNK_CELLS := 64
const BUILDER := preload("res://features/worldmap/terrain/world_map_chunk_builder.gd")
const MATERIALS := preload("res://features/worldmap/terrain/world_map_materials.gd")

var _camera: Camera3D
var _terrain_root: Node3D
var _water_root: Node3D
var _weather_component: Node
var _terrain: Dictionary = {}
var _fallback_ground: MeshInstance3D
var _quality := "medium"
var _cloud_shadow_template: ShaderMaterial
var _terrain_cloud_shadow_materials: Dictionary = {}
var _chunk_nodes: Dictionary = {}
var _chunk_lods: Dictionary = {}
var _completed_chunk_results: Array[Dictionary] = []
var _visible_chunk_keys: Dictionary = {}
var _queued_chunk_keys: Dictionary = {}
var _last_chunk_update_msec := 0
var _camera_target := Vector3.ZERO
var _previous_camera_target := Vector3.ZERO
var _camera_motion := Vector2.ZERO
var _zoom := 0.16
var _active_lod_step := 0
var _pending_refresh_keys: Dictionary = {}
var _last_patch_refresh_msec := 0

var _chunk_mutex := Mutex.new()
var _chunk_semaphore := Semaphore.new()
var _chunk_worker := Thread.new()
var _chunk_worker_stop := false
var _chunk_queue: Array[Dictionary] = []
var _worker_terrain: Dictionary = {}
var _terrain_revision := 0
var _streaming_enabled := false
var _stream_chunks: Dictionary = {}
var _stream_requests: Dictionary = {}
var _stream_cache_limit := 80
var _performance_sample_elapsed := 0.0

func configure(camera: Camera3D, terrain_root: Node3D, water_root: Node3D, weather_component: Node, quality: String, terrain: Dictionary) -> void:
	_camera = camera
	_terrain_root = terrain_root
	_water_root = water_root
	_weather_component = weather_component
	_quality = quality
	_cloud_shadow_template = MATERIALS.make_terrain_material(_quality)
	set_terrain(terrain)

func set_terrain(terrain: Dictionary) -> void:
	_streaming_enabled = false
	_stream_chunks.clear()
	_stream_requests.clear()
	_completed_chunk_results.clear()
	_active_lod_step = 0
	_terrain = terrain
	_chunk_mutex.lock()
	_terrain_revision += 1
	_worker_terrain = terrain.duplicate(true)
	_chunk_queue.clear()
	_chunk_mutex.unlock()
	_queued_chunk_keys.clear()
	_stream_requests.clear()
	_visible_chunk_keys.clear()
	_clear_chunks()
	_ensure_fallback_ground()
	_pending_refresh_keys.clear()

func set_stream_manifest(manifest: Dictionary) -> void:
	var metadata := {
		"cols": int(manifest.get("cols", 0)),
		"rows": int(manifest.get("rows", 0)),
		"width": float(manifest.get("width", 0.0)),
		"height": float(manifest.get("height", 0.0)),
		"seed": int(manifest.get("seed", 0)),
		"version": str(manifest.get("terrainVersion", "")),
		"streaming": true,
	}
	set_terrain(metadata)
	_streaming_enabled = true
	_stream_cache_limit = 80 if _quality == "low" else 128
	update_visible(_camera_target, _zoom, true)

func receive_stream_chunk(cx: int, cy: int, terrain_chunk: Dictionary) -> void:
	var key := "%d:%d" % [cx, cy]
	var lod := maxi(1, int(terrain_chunk.get("lod_hint", 1)))
	var cache_key := "%s:%d" % [key, lod]
	_stream_requests.erase(cache_key)
	if not _streaming_enabled or terrain_chunk.is_empty(): return
	if int(terrain_chunk.get("chunk_cx", -1)) != cx or int(terrain_chunk.get("chunk_cy", -1)) != cy:
		return
	if str(terrain_chunk.get("version", "")) != str(_terrain.get("version", "")):
		return
	_stream_chunks.erase(cache_key)
	_stream_chunks[cache_key] = terrain_chunk
	_trim_stream_cache()
	if _visible_chunk_keys.has(key):
		_enqueue_chunk(cx, cy, _update_lod_step(_zoom))

func fail_stream_chunk(cx: int, cy: int, lod: int = 0) -> void:
	var key := "%d:%d" % [cx, cy]
	if lod > 0:
		_stream_requests.erase("%s:%d" % [key, lod])
		return
	for request_key in _stream_requests.keys():
		if str(request_key).begins_with(key + ":"):
			_stream_requests.erase(request_key)

func height_at_world(x: float, z: float) -> float:
	if _terrain.is_empty(): return 0.0
	if not _streaming_enabled:
		var cols := int(_terrain.get("cols", 0)); var rows := int(_terrain.get("rows", 0))
		var full_heights: PackedByteArray = _terrain.get("heights", PackedByteArray())
		if cols < 2 or rows < 2 or full_heights.is_empty(): return 0.0
		var full_col := clampi(roundi((x / float(_terrain["width"]) + 0.5) * float(cols - 1)), 0, cols - 1)
		var full_row := clampi(roundi((z / float(_terrain["height"]) + 0.5) * float(rows - 1)), 0, rows - 1)
		return BUILDER.quantize_height(int(full_heights[full_row * cols + full_col]))
	var global_cols := int(_terrain.get("cols", 0)); var global_rows := int(_terrain.get("rows", 0))
	if global_cols < 2 or global_rows < 2: return 0.0
	var col := clampi(roundi((x / float(_terrain["width"]) + 0.5) * float(global_cols - 1)), 0, global_cols - 1)
	var row := clampi(roundi((z / float(_terrain["height"]) + 0.5) * float(global_rows - 1)), 0, global_rows - 1)
	var key := "%d:%d" % [floori(float(col) / CHUNK_CELLS), floori(float(row) / CHUNK_CELLS)]
	var chunk: Dictionary = {}
	for lod in [1, 2, 4]:
		chunk = _stream_chunks.get("%s:%d" % [key, lod], {})
		if not chunk.is_empty(): break
	if chunk.is_empty(): return 0.0
	var data_step := maxi(1, int(chunk.get("sample_step", chunk.get("lod_hint", 1))))
	var local_col := roundi(float(col - int(chunk.get("origin_col", 0))) / float(data_step))
	var local_row := roundi(float(row - int(chunk.get("origin_row", 0))) / float(data_step))
	var chunk_cols := int(chunk.get("cols", 0)); var chunk_heights: PackedByteArray = chunk.get("heights", PackedByteArray())
	if local_col < 0 or local_row < 0 or local_col >= chunk_cols or local_row >= int(chunk.get("rows", 0)): return 0.0
	var index := local_row * chunk_cols + local_col
	if index < 0 or index >= chunk_heights.size(): return 0.0
	return BUILDER.quantize_height(int(chunk_heights[index]))

## Returns the climate-relevant terrain values at a world coordinate.
## Streamed worlds sample the resident chunk cache; full EWM3 worlds sample their arrays.
func sample_terrain_at_world(x: float, z: float) -> Dictionary:
	if _terrain.is_empty():
		return {}
	var global_cols := int(_terrain.get("cols", 0))
	var global_rows := int(_terrain.get("rows", 0))
	var world_width := float(_terrain.get("width", 0.0))
	var world_height := float(_terrain.get("height", 0.0))
	if global_cols < 2 or global_rows < 2 or world_width <= 0.0 or world_height <= 0.0:
		return {}
	var global_col := clampi(roundi((x / world_width + 0.5) * float(global_cols - 1)), 0, global_cols - 1)
	var global_row := clampi(roundi((z / world_height + 0.5) * float(global_rows - 1)), 0, global_rows - 1)
	var source: Dictionary = _terrain
	var sample_col := global_col
	var sample_row := global_row
	if _streaming_enabled:
		var chunk_key := "%d:%d" % [floori(float(global_col) / CHUNK_CELLS), floori(float(global_row) / CHUNK_CELLS)]
		source = {}
		for lod_variant in [_active_lod_step, 1, 2, 4]:
			var lod := int(lod_variant)
			if lod <= 0:
				continue
			var candidate: Dictionary = _stream_chunks.get("%s:%d" % [chunk_key, lod], {})
			if not candidate.is_empty():
				source = candidate
				break
		if source.is_empty():
			return {}
		var data_step := maxi(1, int(source.get("sample_step", source.get("lod_hint", 1))))
		sample_col = roundi(float(global_col - int(source.get("origin_col", 0))) / float(data_step))
		sample_row = roundi(float(global_row - int(source.get("origin_row", 0))) / float(data_step))
	var cols := int(source.get("cols", 0))
	var rows := int(source.get("rows", 0))
	if sample_col < 0 or sample_row < 0 or sample_col >= cols or sample_row >= rows:
		return {}
	var index := sample_row * cols + sample_col
	var cells: PackedByteArray = source.get("cells", PackedByteArray())
	var heights: PackedByteArray = source.get("heights", PackedByteArray())
	var moisture: PackedByteArray = source.get("moisture", PackedByteArray())
	if index < 0 or index >= cells.size() or index >= heights.size() or index >= moisture.size():
		return {}
	return {"biome_code": int(cells[index]), "height_byte": int(heights[index]), "moisture": int(moisture[index])}

## Rebuild a brush area plus neighbour chunks so shared edges and LOD seams stay connected.
func refresh_cells(cells: Array[Vector2i]) -> void:
	if _terrain.is_empty() or cells.is_empty():
		return
	for cell in cells:
		var cx := floori(float(cell.x) / CHUNK_CELLS)
		var cy := floori(float(cell.y) / CHUNK_CELLS)
		for oy in range(-1, 2):
			for ox in range(-1, 2):
				var key := "%d:%d" % [cx + ox, cy + oy]
				if _visible_chunk_keys.has(key):
					_pending_refresh_keys[key] = true
	if Time.get_ticks_msec() - _last_patch_refresh_msec >= 120:
		_flush_patch_refresh()

func _flush_patch_refresh() -> void:
	if _pending_refresh_keys.is_empty(): return
	_last_patch_refresh_msec = Time.get_ticks_msec()
	_chunk_mutex.lock()
	_terrain_revision += 1
	_worker_terrain = _terrain.duplicate(true)
	_chunk_queue.clear()
	_chunk_mutex.unlock()
	_queued_chunk_keys.clear()
	var dirty := _pending_refresh_keys.keys()
	_pending_refresh_keys.clear()
	for key in dirty:
		_release_chunk(str(key))
		var coords: PackedStringArray = str(key).split(":")
		_enqueue_chunk(int(coords[0]), int(coords[1]), _update_lod_step(_zoom))

func _exit_tree() -> void:
	stop_worker()

func _ready() -> void:
	set_process(true)

func _process(delta: float) -> void:
	_performance_sample_elapsed += delta
	if _performance_sample_elapsed >= 0.5:
		_performance_sample_elapsed = 0.0
		_update_performance_metrics()
	if not _pending_refresh_keys.is_empty() and Time.get_ticks_msec() - _last_patch_refresh_msec >= 120:
		_flush_patch_refresh()
	var graphics := get_node_or_null("/root/EtheriaGraphics")
	var frame_budget := int(graphics.call("get_budget", "chunks_per_frame", 3 if _quality == "medium" else 2)) if graphics != null else (2 if _quality == "low" else 4)
	while frame_budget > 0 and not _completed_chunk_results.is_empty():
		_chunk_mutex.lock()
		var result: Dictionary = _completed_chunk_results.pop_front() if not _completed_chunk_results.is_empty() else {}
		var wake_worker := not _chunk_queue.is_empty() and _completed_chunk_results.size() < (8 if _quality == "low" else 12)
		_chunk_mutex.unlock()
		if wake_worker: _chunk_semaphore.post()
		_accept_chunk(result)
		frame_budget -= 1

func start_worker() -> void:
	if not _chunk_worker.is_started():
		_chunk_worker_stop = false
		_chunk_worker.start(_chunk_worker_loop)

func stop_worker() -> void:
	if _chunk_worker.is_started():
		_chunk_mutex.lock()
		_chunk_worker_stop = true
		_chunk_mutex.unlock()
		_chunk_semaphore.post()
		_chunk_worker.wait_to_finish()
	_chunk_mutex.lock()
	_chunk_queue.clear()
	_chunk_mutex.unlock()
	_queued_chunk_keys.clear()
	_completed_chunk_results.clear()
	_stream_chunks.clear()
	_stream_requests.clear()
	_visible_chunk_keys.clear()
	_clear_chunks()

func set_graphics_quality(quality: String) -> void:
	_quality = quality
	_cloud_shadow_template = MATERIALS.make_terrain_material(_quality)
	_clear_chunks()
	update_visible(_camera_target, _zoom, true)

func update_visible(camera_target: Vector3, zoom: float, force: bool = false) -> void:
	if _terrain.is_empty() or _camera == null or not is_instance_valid(_camera):
		return
	_previous_camera_target = _camera_target
	_camera_motion = Vector2(camera_target.x - _previous_camera_target.x, camera_target.z - _previous_camera_target.z)
	_camera_target = camera_target
	_zoom = zoom
	var now := Time.get_ticks_msec()
	# Refresh the visible window often enough that a fast pan does not outrun
	# streamed terrain. The old 180 ms throttle left the camera several frames
	# ahead of the chunk requests, exposing the fallback plane at the screen edge.
	if not force and now - _last_chunk_update_msec < 80:
		return
	_last_chunk_update_msec = now
	var viewport_size := get_viewport().get_visible_rect().size
	var points: Array[Vector2] = []
	var visible_ground_y := camera_target.y
	for screen in [Vector2.ZERO, Vector2(viewport_size.x, 0), Vector2(0, viewport_size.y), viewport_size]:
		var origin := _camera.project_ray_origin(screen)
		var direction := _camera.project_ray_normal(screen)
		if absf(direction.y) > 0.001:
			# Intersect at the camera target's local terrain height. Using world Y=0
			# shifts the requested rectangle away from the actual view on raised land.
			var distance := (visible_ground_y - origin.y) / direction.y
			if distance >= 0:
				points.append(Vector2(origin.x + direction.x * distance, origin.z + direction.z * distance))
	if points.is_empty():
		return
	var min_x := points[0].x
	var max_x := points[0].x
	var min_z := points[0].y
	var max_z := points[0].y
	for point in points:
		min_x = minf(min_x, point.x)
		max_x = maxf(max_x, point.x)
		min_z = minf(min_z, point.y)
		max_z = maxf(max_z, point.y)
	var cols := int(_terrain["cols"])
	var rows := int(_terrain["rows"])
	var width := float(_terrain["width"])
	var height := float(_terrain["height"])
	var chunk_cols := ceili(float(cols - 1) / CHUNK_CELLS)
	var chunk_rows := ceili(float(rows - 1) / CHUNK_CELLS)
	var min_col := clampi(floori(((min_x / width + 0.5) * (cols - 1)) / CHUNK_CELLS) - 1, 0, chunk_cols - 1)
	var max_col := clampi(floori(((max_x / width + 0.5) * (cols - 1)) / CHUNK_CELLS) + 1, 0, chunk_cols - 1)
	var min_row := clampi(floori(((min_z / height + 0.5) * (rows - 1)) / CHUNK_CELLS) - 1, 0, chunk_rows - 1)
	var max_row := clampi(floori(((max_z / height + 0.5) * (rows - 1)) / CHUNK_CELLS) + 1, 0, chunk_rows - 1)
	var step := _update_lod_step(zoom)
	_visible_chunk_keys.clear()
	for cy in range(min_row, max_row + 1):
		for cx in range(min_col, max_col + 1):
			_visible_chunk_keys["%d:%d" % [cx, cy]] = true
	_prune_queued_jobs(step)
	var center_col := floori((camera_target.x / width + 0.5) * (cols - 1) / CHUNK_CELLS)
	var center_row := floori((camera_target.z / height + 0.5) * (rows - 1) / CHUNK_CELLS)
	var pending_coords: Array[Vector2i] = []
	for cy in range(min_row, max_row + 1):
		for cx in range(min_col, max_col + 1):
			pending_coords.append(Vector2i(cx, cy))
	var motion_x := signf(_camera_motion.x)
	var motion_y := signf(_camera_motion.y)
	if absf(_camera_motion.x) + absf(_camera_motion.y) > 0.25:
		var lead_x := max_col + 2 if motion_x > 0 else min_col - 2 if motion_x < 0 else -1
		var lead_y := max_row + 2 if motion_y > 0 else min_row - 2 if motion_y < 0 else -1
		if lead_x >= 0 and lead_x < chunk_cols:
			for cy in range(min_row, max_row + 1):
				pending_coords.append(Vector2i(lead_x, cy))
				_visible_chunk_keys["%d:%d" % [lead_x, cy]] = true
		if lead_y >= 0 and lead_y < chunk_rows:
			for cx in range(min_col, max_col + 1):
				pending_coords.append(Vector2i(cx, lead_y))
				_visible_chunk_keys["%d:%d" % [cx, lead_y]] = true
		# Include the leading corner so diagonal pans do not reveal a one-chunk
		# hole between the independently prefetched rows and columns.
		if lead_x >= 0 and lead_x < chunk_cols and lead_y >= 0 and lead_y < chunk_rows:
			pending_coords.append(Vector2i(lead_x, lead_y))
			_visible_chunk_keys["%d:%d" % [lead_x, lead_y]] = true
	pending_coords.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var distance_a := absi(a.x - center_col) + absi(a.y - center_row)
		var distance_b := absi(b.x - center_col) + absi(b.y - center_row)
		return distance_a < distance_b
	)
	for coordinate in pending_coords:
		_enqueue_chunk(coordinate.x, coordinate.y, step)
	for key in _chunk_nodes.keys():
		var coords: PackedStringArray = str(key).split(":")
		var cx := int(coords[0])
		var cy := int(coords[1])
		# The fixed-radius cache is only an eviction hint. Never evict a chunk
		# that the projected camera frustum still needs (wide screens and tilted
		# views can extend beyond six chunks on one axis).
		if not _visible_chunk_keys.has(str(key)) and (abs(cx - center_col) > 6 or abs(cy - center_row) > 6):
			_release_chunk(str(key))

func current_lod_step(zoom: float) -> int:
	return 1 if zoom >= 0.12 else (2 if zoom >= 0.055 else 4)

func _update_lod_step(zoom: float) -> int:
	if _active_lod_step == 0:
		_active_lod_step = current_lod_step(zoom)
	elif _active_lod_step == 1 and zoom < 0.105:
		_active_lod_step = 2 if zoom >= 0.048 else 4
	elif _active_lod_step == 2:
		if zoom >= 0.135:
			_active_lod_step = 1
		elif zoom < 0.048:
			_active_lod_step = 4
	elif _active_lod_step == 4 and zoom >= 0.062:
		_active_lod_step = 1 if zoom >= 0.135 else 2
	return _active_lod_step

func get_chunk_nodes() -> Dictionary:
	return _chunk_nodes

func get_chunk_lods() -> Dictionary:
	return _chunk_lods

func get_visible_chunk_keys() -> Dictionary:
	return _visible_chunk_keys

func get_active_lod_step() -> int:
	return _active_lod_step

func get_cloud_shadow_materials() -> Dictionary:
	return _terrain_cloud_shadow_materials

func _chunk_worker_loop() -> void:
	while true:
		_chunk_semaphore.wait()
		_chunk_mutex.lock()
		if _chunk_worker_stop:
			_chunk_mutex.unlock()
			return
		if _completed_chunk_results.size() >= (8 if _quality == "low" else 12):
			_chunk_mutex.unlock()
			continue
		if _chunk_queue.is_empty():
			_chunk_mutex.unlock()
			continue
		var job: Dictionary = _chunk_queue.pop_front()
		var terrain_snapshot: Dictionary = job.get("terrain", _worker_terrain)
		var terrain_revision := int(job.get("terrain_revision", -1))
		_chunk_mutex.unlock()
		var build_started_usec := Time.get_ticks_usec()
		var result := BUILDER.build_chunk_arrays(terrain_snapshot, int(job["cx"]), int(job["cy"]), int(job["step"]))
		result["build_duration_ms"] = float(Time.get_ticks_usec() - build_started_usec) / 1000.0
		result["key"] = str(job["key"])
		result["lod"] = int(job["step"])
		result["terrain_revision"] = terrain_revision
		call_deferred("_queue_completed_chunk", result)

func _queue_completed_chunk(data: Dictionary) -> void:
	if data.is_empty(): return
	var diagnostics := get_node_or_null("/root/EtheriaPerformance")
	if diagnostics != null:
		diagnostics.call("record_timing", "worldmap.chunk_worker_build", float(data.get("build_duration_ms", 0.0)), {"lod": int(data.get("lod", 0))})
	var key := str(data.get("key", ""))
	var lod := int(data.get("lod", 1))
	if key.is_empty() or int(data.get("terrain_revision", -1)) != _terrain_revision or not _visible_chunk_keys.has(key) or lod != _active_lod_step:
		_chunk_mutex.lock()
		if int(_queued_chunk_keys.get(key, -1)) == lod:
			_queued_chunk_keys.erase(key)
		_chunk_mutex.unlock()
		return
	_chunk_mutex.lock()
	_completed_chunk_results.append(data)
	_chunk_mutex.unlock()

func _trim_stream_cache() -> void:
	while _stream_chunks.size() > _stream_cache_limit:
		var candidate := ""
		for key_variant in _stream_chunks.keys():
			var key := str(key_variant)
			var parts := key.split(":")
			var coordinate_key := "%s:%s" % [parts[0], parts[1]] if parts.size() == 3 else key
			var lod := int(parts[2]) if parts.size() == 3 else 1
			if not _visible_chunk_keys.has(coordinate_key) or lod != _active_lod_step:
				candidate = key
				break
		if candidate.is_empty():
			break
		_stream_chunks.erase(candidate)
		var diagnostics := get_node_or_null("/root/EtheriaPerformance")
		if diagnostics != null:
			diagnostics.call("record_counter", "worldmap.stream_cache_evictions")

func _enqueue_chunk(cx: int, cy: int, step: int) -> void:
	var key := "%d:%d" % [cx, cy]
	var stream_key := "%s:%d" % [key, step]
	if not _visible_chunk_keys.has(key):
		return
	if _chunk_nodes.has(key):
		if int(_chunk_lods.get(key, step)) == step:
			return
		# Keep the last complete LOD on screen while the replacement is requested
		# or built. Releasing it here creates a visible hole during zoom transitions.
	if _streaming_enabled and not _stream_chunks.has(stream_key):
		if not _stream_requests.has(stream_key):
			_stream_requests[stream_key] = true
			chunk_requested.emit(cx, cy, step)
		return
	if _queued_chunk_keys.has(key) and int(_queued_chunk_keys[key]) == step:
		return
	_queued_chunk_keys[key] = step
	_chunk_mutex.lock()
	var job := {"cx": cx, "cy": cy, "step": step, "key": key, "terrain_revision": _terrain_revision}
	if _streaming_enabled:
		if not _stream_chunks.has(stream_key):
			if not _stream_requests.has(stream_key):
				_stream_requests[stream_key] = true
				chunk_requested.emit(cx, cy, step)
			return
		var stream_data: Dictionary = _stream_chunks[stream_key]
		_stream_chunks.erase(stream_key)
		_stream_chunks[stream_key] = stream_data
		job["terrain"] = stream_data
	_chunk_queue.append(job)
	_chunk_mutex.unlock()
	_chunk_semaphore.post()

func _accept_chunk(data: Dictionary) -> void:
	var integration_started_usec := Time.get_ticks_usec()
	var key := str(data.get("key", ""))
	var step := int(data.get("lod", 1))
	if int(_queued_chunk_keys.get(key, -1)) == step:
		_queued_chunk_keys.erase(key)
	if data.is_empty() or key.is_empty() or int(data.get("terrain_revision", -1)) != _terrain_revision or not _visible_chunk_keys.has(key) or step != _active_lod_step:
		return
	if _chunk_nodes.has(key) and int(_chunk_lods.get(key, step)) == step:
		return
	var previous_nodes: Array = (_chunk_nodes.get(key, []) as Array).duplicate()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = data["normals"]
	arrays[Mesh.ARRAY_COLOR] = data["colors"]
	arrays[Mesh.ARRAY_TEX_UV] = data["uvs"]
	arrays[Mesh.ARRAY_TEX_UV2] = data["uvs_2"]
	arrays[Mesh.ARRAY_INDEX] = data["indices"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var terrain_material := StandardMaterial3D.new()
	var chunk_material := _cloud_shadow_template.duplicate() as ShaderMaterial if _cloud_shadow_template != null else null
	if chunk_material != null:
		var terrain_width := float(_terrain.get("width", 1.0))
		var terrain_depth := float(_terrain.get("height", 1.0))
		var terrain_cols := maxi(int(_terrain.get("cols", 2)), 2)
		var terrain_rows := maxi(int(_terrain.get("rows", 2)), 2)
		chunk_material.set_shader_parameter("voxel_grid_origin", Vector2(-terrain_width * 0.5, -terrain_depth * 0.5))
		chunk_material.set_shader_parameter("voxel_cell_size", Vector2(terrain_width / float(terrain_cols - 1) * step, terrain_depth / float(terrain_rows - 1) * step))
		if is_instance_valid(_weather_component):
			chunk_material.set_shader_parameter("cloud_cover", _weather_component.call("get_cloud_cover"))
	var terrain_instance := MeshInstance3D.new()
	terrain_instance.name = "Terreno " + key
	terrain_instance.mesh = mesh
	if chunk_material == null:
		terrain_material.vertex_color_use_as_albedo = true
		terrain_material.roughness = 0.98
		terrain_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	terrain_instance.material_override = chunk_material if chunk_material != null else terrain_material
	if chunk_material != null:
		_terrain_cloud_shadow_materials[key] = chunk_material
	_terrain_root.add_child(terrain_instance)
	var chunk_nodes: Array[Node] = [terrain_instance]
	var water_vertices: PackedVector3Array = data["water_vertices"]
	if not water_vertices.is_empty():
		var water_arrays: Array = []
		water_arrays.resize(Mesh.ARRAY_MAX)
		water_arrays[Mesh.ARRAY_VERTEX] = water_vertices
		water_arrays[Mesh.ARRAY_INDEX] = data["water_indices"]
		var water_mesh := ArrayMesh.new()
		water_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, water_arrays)
		var water_instance := MeshInstance3D.new()
		water_instance.name = "Agua " + key
		water_instance.mesh = water_mesh
		water_instance.material_override = MATERIALS.make_water_material(_quality)
		_water_root.add_child(water_instance)
		chunk_nodes.append(water_instance)
	_chunk_nodes[key] = chunk_nodes
	_chunk_lods[key] = step
	# Swap only after the new mesh is complete, so zooming never leaves an empty
	# chunk. Free immediately before rendering to avoid a one-frame z-fight.
	for previous_node in previous_nodes:
		if is_instance_valid(previous_node):
			previous_node.free()
	var diagnostics := get_node_or_null("/root/EtheriaPerformance")
	if diagnostics != null:
		diagnostics.call("record_counter", "worldmap.chunks_integrated")
		diagnostics.call("record_timing", "worldmap.chunk_mesh_integration", float(Time.get_ticks_usec() - integration_started_usec) / 1000.0, {"lod": step})
	if _streaming_enabled:
		terrain_chunk_ready.emit(int(data.get("cx", -1)), int(data.get("cy", -1)))

func _prune_queued_jobs(step: int) -> void:
	_chunk_mutex.lock()
	var retained: Array[Dictionary] = []
	var removed: Array[Dictionary] = []
	for job in _chunk_queue:
		var key := str(job.get("key", ""))
		if _visible_chunk_keys.has(key) and int(job.get("step", -1)) == step:
			retained.append(job)
		else:
			removed.append(job)
	_chunk_queue = retained
	_chunk_mutex.unlock()
	for job in removed:
		var key := str(job.get("key", ""))
		if int(_queued_chunk_keys.get(key, -1)) == int(job.get("step", -2)):
			_queued_chunk_keys.erase(key)

func _release_chunk(key: String) -> void:
	if not _chunk_nodes.has(key):
		return
	for node in _chunk_nodes[key]:
		if is_instance_valid(node):
			node.queue_free()
	_chunk_nodes.erase(key)
	_chunk_lods.erase(key)
	_terrain_cloud_shadow_materials.erase(key)
	var diagnostics := get_node_or_null("/root/EtheriaPerformance")
	if diagnostics != null:
		diagnostics.call("record_counter", "worldmap.chunks_released")

func _update_performance_metrics() -> void:
	var diagnostics := get_node_or_null("/root/EtheriaPerformance")
	if diagnostics == null:
		return
	_chunk_mutex.lock()
	var queued_worker_count := _chunk_queue.size()
	var completed_worker_count := _completed_chunk_results.size()
	_chunk_mutex.unlock()
	diagnostics.call("set_gauge", "worldmap.visible_chunks", float(_visible_chunk_keys.size()))
	diagnostics.call("set_gauge", "worldmap.loaded_chunks", float(_chunk_nodes.size()))
	diagnostics.call("set_gauge", "worldmap.worker_queue", float(queued_worker_count))
	diagnostics.call("set_gauge", "worldmap.worker_completed", float(completed_worker_count))
	diagnostics.call("set_gauge", "worldmap.stream_cache", float(_stream_chunks.size()))
	diagnostics.call("set_gauge", "worldmap.stream_requests", float(_stream_requests.size()))
	diagnostics.call("set_gauge", "worldmap.lod_step", float(_active_lod_step))

func _clear_chunks() -> void:
	for key_variant in _chunk_nodes.keys():
		_release_chunk(str(key_variant))
	_chunk_nodes.clear()
	_chunk_lods.clear()
	_terrain_cloud_shadow_materials.clear()

func _ensure_fallback_ground() -> void:
	if not is_instance_valid(_terrain_root):
		return
	var world_width := float(_terrain.get("width", 0.0))
	var world_depth := float(_terrain.get("height", 0.0))
	if world_width <= 0.0 or world_depth <= 0.0:
		return
	if not is_instance_valid(_fallback_ground):
		_fallback_ground = MeshInstance3D.new()
		_fallback_ground.name = "Base visual mientras cargan los chunks"
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("#496d42")
		material.roughness = 1.0
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_fallback_ground.material_override = material
		_fallback_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_terrain_root.add_child(_fallback_ground)
	var plane := PlaneMesh.new()
	plane.size = Vector2(world_width + 4000.0, world_depth + 4000.0)
	_fallback_ground.mesh = plane
	_fallback_ground.position = Vector3(0.0, -96.0, 0.0)
