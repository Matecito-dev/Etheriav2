extends Node3D

signal weather_status_changed(message: String, is_error: bool)

const WEATHER_REGION_SIZE := 12000.0
const WEATHER_BUCKET_SECONDS := 900
const WEATHER_TRANSITION_SECONDS := 40.0
const TERRAIN_BUILDER := preload("res://features/worldmap/terrain/world_map_chunk_builder.gd")
const TERRAIN_KINDS := ["PLAINS", "FOREST", "MOUNTAIN", "WATER", "ROAD", "COAST", "DESERT", "SWAMP", "TUNDRA", "HILLS", "JUNGLE", "SAVANNA", "TAIGA"]
const CLOUD_SHADER := preload("res://features/worldmap/weather/world_clouds.gdshader")

var _world_id := ""
var _terrain: Dictionary = {}
var _terrain_sampler := Callable()
var _season := "SPRING"
var _camera_target := Vector3.ZERO
var _camera_basis := Basis.IDENTITY
var _zoom := 0.16
var _camera_size := 4500.0
var _graphics_quality := "medium"
var _environment: Environment
var _sky_rig: Node
var _sun: DirectionalLight3D
var _design_ambient_energy_factor := 1.0
var _terrain_cloud_shadow_materials: Dictionary = {}
var _last_cloud_shadow_cover := -1.0
var _last_cloud_shadow_wind := Vector2.INF
var _chunk_nodes: Dictionary = {}
var _cloud_root: Node3D
var _precipitation_root: Node3D
var _rain_instance: MultiMeshInstance3D
var _snow_instance: MultiMeshInstance3D
var _dust_instance: MultiMeshInstance3D
var _rain_particles: Array[Dictionary] = []
var _snow_particles: Array[Dictionary] = []
var _dust_particles: Array[Dictionary] = []
var _cloud_entries: Array[Dictionary] = []
var _cloud_center_x: float = INF
var _cloud_center_z: float = INF
var _weather_key := ""
var _weather_from: Dictionary = {}
var _weather_target: Dictionary = {}
var _weather_transition_start := 0.0
var _weather_visual: Dictionary = {}
var _cloud_models_loaded := false
var _weather_elapsed := 0.0
var _weather_compact := false
var _precipitation_center := Vector3.ZERO
var _precipitation_initialized := false

func configure(world_id: String, season: String, quality: String) -> void:
	_world_id = world_id
	_season = season
	_cloud_root = Node3D.new()
	_cloud_root.name = "Nubes dinamicas del clima regional"
	add_child(_cloud_root)
	_precipitation_root = Node3D.new()
	_precipitation_root.name = "Lluvia, nieve y polvo regional"
	add_child(_precipitation_root)
	set_graphics_quality(quality)

func set_context(context: Dictionary) -> void:
	_world_id = str(context.get("world_id", _world_id))
	_season = str(context.get("season", _season))
	var terrain: Variant = context.get("terrain", _terrain)
	_terrain = terrain if terrain is Dictionary else {}
	var terrain_sampler: Variant = context.get("terrain_sampler", Callable())
	_terrain_sampler = terrain_sampler if terrain_sampler is Callable else Callable()
	if not _terrain.is_empty() and _rain_instance == null:
		_rebuild_weather_particles()
	var camera_target: Variant = context.get("camera_target", _camera_target)
	if camera_target is Vector3:
		_camera_target = camera_target
	var camera_basis: Variant = context.get("camera_basis", _camera_basis)
	if camera_basis is Basis:
		_camera_basis = camera_basis
	_zoom = float(context.get("zoom", _zoom))
	_camera_size = float(context.get("camera_size", _camera_size))
	_graphics_quality = str(context.get("graphics_quality", _graphics_quality))
	_environment = context.get("environment") as Environment
	_sky_rig = context.get("sky_rig") as Node
	_sun = context.get("sun") as DirectionalLight3D
	var shadows: Variant = context.get("terrain_cloud_shadow_materials", _terrain_cloud_shadow_materials)
	_terrain_cloud_shadow_materials = shadows if shadows is Dictionary else {}
	var chunks: Variant = context.get("chunk_nodes", _chunk_nodes)
	_chunk_nodes = chunks if chunks is Dictionary else {}

func create_clouds() -> void:
	_create_clouds()

func apply_day_night(hour: float, cloud_cover: float, lightning: float) -> void:
	_apply_day_night(hour, cloud_cover, lightning)

func set_design_ambient_energy(energy: float) -> void:
	_design_ambient_energy_factor = clampf(energy / 1.2, 0.25, 2.5)
	_apply_day_night(EtheriaWorldTime.get_hour(), float(_weather_visual.get("cloud_cover", 0.0)), 0.0)

func set_graphics_quality(quality: String) -> void:
	_graphics_quality = quality
	_rebuild_weather_particles()

func get_cloud_cover() -> float:
	return float(_weather_visual.get("cloud_cover", 0.0))

func get_visual_state() -> Dictionary:
	return _weather_visual.duplicate(true)

func update_water_materials(chunk_nodes: Dictionary) -> void:
	_chunk_nodes = chunk_nodes
	var state: Dictionary = _weather_visual
	var wind_speed := Vector2(float(state.get("wind_x", 0.0)), float(state.get("wind_z", 0.0))).length()
	var rain := float(state.get("rain", 0.0))
	var storm := str(state.get("type", "")) == "STORM"
	var flow := (0.52 if _graphics_quality == "low" else 0.68 if _graphics_quality == "medium" else 0.78) + clampf(wind_speed * 0.035, 0.0, 0.45) + rain * 0.16
	var foam := 0.0 if _graphics_quality == "low" else clampf(0.05 + rain * 0.07 + (0.08 if storm else 0.0), 0.0, 0.26)
	for nodes_variant in _chunk_nodes.values():
		for node in nodes_variant:
			if node is MeshInstance3D and str(node.name).begins_with("Agua") and node.material_override is ShaderMaterial:
				var material := node.material_override as ShaderMaterial
				material.set_shader_parameter("flow_speed", flow)
				material.set_shader_parameter("foam_strength", foam)

func rebuild_weather_particles() -> void:
	_rebuild_weather_particles()

func _rebuild_weather_particles() -> void:
	if _precipitation_root == null or _terrain.is_empty():
		return
	for instance in [_rain_instance, _snow_instance, _dust_instance]:
		if is_instance_valid(instance):
			instance.queue_free()
	_rain_instance = null
	_snow_instance = null
	_dust_instance = null
	_rain_particles.clear()
	_snow_particles.clear()
	_dust_particles.clear()
	_precipitation_initialized = false
	_weather_compact = OS.has_feature("mobile") or OS.has_feature("web") or OS.has_feature("web_android") or _graphics_quality == "low"
	var particle_count := EtheriaGraphics.get_budget("weather_particles", 300) if is_instance_valid(EtheriaGraphics) else 300
	if _weather_compact:
		particle_count = mini(particle_count, 180)
	_rain_instance = _create_weather_multimesh("Lluvia", particle_count, Vector2(6, 64), Color("#cbe8f5", 0.56))
	_snow_instance = _create_weather_multimesh("Nieve", roundi(particle_count * 0.78), Vector2(13, 13), Color("#f4fbff", 0.82))
	_dust_instance = _create_weather_multimesh("Polvo", roundi(particle_count * 0.55), Vector2(10, 10), Color("#d0ad77", 0.55))

func _create_clouds() -> void:
	if _cloud_models_loaded or _terrain.is_empty(): return
	_cloud_models_loaded = true
	var count := EtheriaGraphics.get_budget("clouds", 10) if is_instance_valid(EtheriaGraphics) else 10
	if OS.has_feature("mobile") or OS.has_feature("web") or OS.has_feature("web_android"):
		count = mini(count, 10)
	var seed_value := int(_terrain.get("seed", 1337))
	for index in range(count):
		var plane := PlaneMesh.new()
		var shape := 0.74 + _weather_rand("%s:%d:cloud:%d:shape" % [_world_id, seed_value, index]) * 0.64
		plane.size = Vector2(2700.0 * shape, 1900.0 * shape)
		var material := ShaderMaterial.new()
		material.shader = CLOUD_SHADER
		material.set_shader_parameter("seed", float(seed_value % 997) * 0.01 + float(index) * 7.13)
		var mesh := MeshInstance3D.new()
		mesh.mesh = plane
		mesh.material_override = material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var root := Node3D.new()
		root.name = "Nube %02d" % index
		root.rotation.y = _weather_rand("%s:%d:cloud:%d:rotation" % [_world_id, seed_value, index]) * TAU
		root.add_child(mesh)
		_cloud_root.add_child(root)
		var unit_x := _weather_rand("%s:%d:cloud:%d:x" % [_world_id, seed_value, index]) * 2.0 - 1.0
		var unit_z := _weather_rand("%s:%d:cloud:%d:z" % [_world_id, seed_value, index]) * 2.0 - 1.0
		var altitude := _weather_rand("%s:%d:cloud:%d:y" % [_world_id, seed_value, index]) * 260.0
		_cloud_entries.append({"node": root, "material": material, "unit_x": unit_x, "unit_z": unit_z, "altitude": altitude, "density": 0.74 + 0.26 * shape})

func update_weather(delta: float) -> void:
	if _terrain.is_empty(): return
	_weather_elapsed += maxf(delta, 0.0)
	var now := EtheriaWorldTime.get_unix_time()
	var desired := _sample_weather(now)
	if str(desired.get("key", "")) != _weather_key:
		_weather_from = _weather_visual if not _weather_visual.is_empty() else desired
		_weather_target = desired
		_weather_transition_start = now
		_weather_key = str(desired.get("key", ""))
		weather_status_changed.emit("Clima regional · " + _weather_label(str(desired.get("type", "CLEAR"))) + " · " + str(roundi(float(desired.get("temperature", 0.0)))) + " °C", false)
	var transition := clampf((now - _weather_transition_start) / WEATHER_TRANSITION_SECONDS, 0.0, 1.0)
	transition = transition * transition * (3.0 - 2.0 * transition)
	var from := _weather_from if not _weather_from.is_empty() else desired
	var target := _weather_target if not _weather_target.is_empty() else desired
	_weather_visual = {
		"type": target.get("type", "CLEAR"),
		"intensity": lerpf(float(from.get("intensity", target.get("intensity", 0.0))), float(target.get("intensity", 0.0)), transition),
		"cloud_cover": lerpf(float(from.get("cloud_cover", target.get("cloud_cover", 0.3))), float(target.get("cloud_cover", 0.3)), transition),
		"wind_x": lerpf(float(from.get("wind_x", target.get("wind_x", 0.0))), float(target.get("wind_x", 0.0)), transition),
		"wind_z": lerpf(float(from.get("wind_z", target.get("wind_z", 0.0))), float(target.get("wind_z", 0.0)), transition),
		"temperature": lerpf(float(from.get("temperature", target.get("temperature", 15.0))), float(target.get("temperature", 15.0)), transition),
		"fog": lerpf(float(from.get("fog", target.get("fog", 0.0))), float(target.get("fog", 0.0)), transition),
		"rain": lerpf(float(from.get("rain", target.get("rain", 0.0))), float(target.get("rain", 0.0)), transition),
		"snow": lerpf(float(from.get("snow", target.get("snow", 0.0))), float(target.get("snow", 0.0)), transition),
		"dust": lerpf(float(from.get("dust", target.get("dust", 0.0))), float(target.get("dust", 0.0)), transition),
		"region_x": target.get("region_x", 0), "region_z": target.get("region_z", 0), "valid_until": target.get("valid_until", now + WEATHER_BUCKET_SECONDS)
	}
	if transition >= 1.0: _weather_from = target
	var state: Dictionary = _weather_visual
	var center_shift_x := 0.0 if is_inf(_cloud_center_x) else _camera_target.x - _cloud_center_x
	var center_shift_z := 0.0 if is_inf(_cloud_center_z) else _camera_target.z - _cloud_center_z
	_cloud_center_x = _camera_target.x; _cloud_center_z = _camera_target.z
	_cloud_root.position = Vector3(_camera_target.x, _camera_target.y + 1900.0, _camera_target.z)
	var viewport := get_viewport().get_visible_rect().size
	var half_x := minf(float(_terrain["width"]) * 0.5, _camera_size * viewport.x / maxf(viewport.y, 1.0) * 0.5)
	var half_z := minf(float(_terrain["height"]) * 0.5, _camera_size * 0.72)
	_update_precipitation(state, delta, half_x, half_z)
	var visible_scale := lerpf(0.68, 1.0, _smoothstep_range(0.04, 0.09, _zoom))
	# Keep cloud layers soft over the voxel surface; the previous opacity made
	# each procedural plane read as a dark patch rather than distant cloud cover.
	var opacity := clampf((0.08 + float(state.get("cloud_cover", 0.3)) * 0.34) * visible_scale, 0.06, 0.40)
	var wind_x := float(state.get("wind_x", 0.0)); var wind_z := float(state.get("wind_z", 0.0))
	var cloud_velocity := Vector2(wind_x, wind_z)
	if cloud_velocity.length() < 0.16:
		cloud_velocity = Vector2(0.13, 0.09)
	_update_terrain_cloud_shadows(float(state.get("cloud_cover", 0.0)), Vector2(wind_x, wind_z))
	var daylight := _daylight_at_hour(_local_hour_now())
	for entry in _cloud_entries:
		var root: Node3D = entry["node"]
		if not is_instance_valid(root): continue
		if not root.has_meta("positioned"):
			root.position = Vector3(float(entry["unit_x"]) * half_x, float(entry["altitude"]), float(entry["unit_z"]) * half_z)
			root.set_meta("positioned", true)
		else:
			root.position.x -= center_shift_x
			root.position.z -= center_shift_z
		var cloud_speed := 42.0 if OS.has_feature("mobile") or OS.has_feature("web_android") else 72.0
		root.position.x += cloud_velocity.x * delta * cloud_speed
		root.position.z += cloud_velocity.y * delta * cloud_speed
		root.position.x = _wrap_float(root.position.x, -half_x - 1000.0, half_x + 1000.0)
		root.position.z = _wrap_float(root.position.z, -half_z - 1000.0, half_z + 1000.0)
		var cloud_material: ShaderMaterial = entry["material"]
		cloud_material.set_shader_parameter("opacity", opacity * float(entry["density"]))
		cloud_material.set_shader_parameter("cloud_tint", Color("#465269").lerp(Color("#edf3f0"), daylight))
		cloud_material.set_shader_parameter("drift", _weather_elapsed * cloud_velocity.length() * 24.0)
	if _environment != null:
		var cloud_cover := float(state.get("cloud_cover", 0.0))
		var fog_intensity := float(state.get("fog", 0.0))
		_environment.fog_enabled = fog_intensity > 0.01
		_environment.fog_mode = Environment.FOG_MODE_DEPTH
		_environment.fog_light_color = Color("#27354a").lerp(Color("#b8c3c0") if str(state.get("type", "")) == "FOG" else Color("#a5b3bd"), daylight)
		_environment.fog_density = lerpf(0.000002, 0.000018, fog_intensity)
		_environment.fog_depth_begin = 1800.0
		_environment.fog_depth_end = 24000.0
		_environment.fog_depth_curve = 1.2
	var lightning := 0.0
	if str(state.get("type", "")) == "STORM":
		var flash_window := floori(now / 115.0)
		var flash_seed := _weather_rand("%s:%d:%d:%d:flash:%d" % [_world_id, int(_terrain.get("seed", 1337)), int(state.get("region_x", 0)), int(state.get("region_z", 0)), flash_window])
		var flash_phase := fposmod(now, 115.0) / 115.0
		if flash_seed > 0.52 and flash_phase < 0.025:
			lightning = (1.0 - flash_phase / 0.025) * float(state.get("intensity", 0.0))
	_weather_visual["lightning"] = lightning
	_apply_day_night(_local_hour_now(), float(state.get("cloud_cover", 0.0)), lightning)

func _local_hour_now() -> float:
	return EtheriaWorldTime.get_hour()

func _update_terrain_cloud_shadows(cloud_cover: float, wind: Vector2) -> void:
	var cover := clampf(cloud_cover, 0.0, 1.0)
	var direction := wind.normalized() if wind.length_squared() > 0.0001 else Vector2(0.7, 0.3)
	if absf(cover - _last_cloud_shadow_cover) < 0.006 and direction.distance_to(_last_cloud_shadow_wind) < 0.025:
		return
	_last_cloud_shadow_cover = cover
	_last_cloud_shadow_wind = direction
	for material_variant in _terrain_cloud_shadow_materials.values():
		var material := material_variant as ShaderMaterial
		if not is_instance_valid(material):
			continue
		material.set_shader_parameter("cloud_cover", cover)
		material.set_shader_parameter("wind_direction", direction)

func _smoothstep_range(edge_start: float, edge_end: float, value: float) -> float:
	var amount := clampf((value - edge_start) / maxf(edge_end - edge_start, 0.001), 0.0, 1.0)
	return amount * amount * (3.0 - 2.0 * amount)

func _daylight_at_hour(hour: float) -> float:
	return EtheriaWorldTime.daylight_at(hour)

func _apply_day_night(hour: float, cloud_cover: float, lightning: float) -> void:
	var daylight := _daylight_at_hour(hour)
	var cloud_amount := clampf(cloud_cover, 0.0, 1.0)
	EtheriaWorldTime.apply_hour_to_rig(_sky_rig, hour)
	if _environment != null:
		# Keep voxel surfaces readable in daylight while retaining a visible night tint.
		_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_environment.ambient_light_energy = lerpf(0.72, 1.62, daylight) * (1.0 - cloud_amount * 0.045) * _design_ambient_energy_factor
		_environment.tonemap_exposure = lerpf(0.92, 1.30, daylight)
		var night_tint := Color("#a4afc5")
		var day_tint := Color("#fff6df")
		var twilight := maxf(1.0 - absf(hour - 6.25) / 1.25, 1.0 - absf(hour - 18.25) / 1.25)
		_environment.ambient_light_color = night_tint.lerp(day_tint, daylight).lerp(Color("#efb97d"), clampf(twilight, 0.0, 1.0))
	if _sun != null:
		if _sky_rig != null:
			_sky_rig.set("sun_energy", 1.82 * (1.0 - cloud_amount * 0.12))
		_sun.light_energy = lerpf(0.04, 1.82, daylight) * (1.0 - cloud_amount * 0.12)
		if lightning > 0.0:
			_sun.light_energy += lightning * 1.1

func _sample_terrain_cell(x: float, z: float) -> Dictionary:
	if _terrain_sampler.is_valid():
		var streamed_sample: Variant = _terrain_sampler.call(x, z)
		if streamed_sample is Dictionary and not streamed_sample.is_empty():
			return streamed_sample
	var cols := int(_terrain.get("cols", 0))
	var rows := int(_terrain.get("rows", 0))
	var width := float(_terrain.get("width", 0.0))
	var height := float(_terrain.get("height", 0.0))
	if cols < 2 or rows < 2 or width <= 0.0 or height <= 0.0:
		return {}
	var col := clampi(roundi((x / width + 0.5) * float(cols - 1)), 0, cols - 1)
	var row := clampi(roundi((z / height + 0.5) * float(rows - 1)), 0, rows - 1)
	var index := row * cols + col
	var cells: PackedByteArray = _terrain.get("cells", PackedByteArray())
	var heights: PackedByteArray = _terrain.get("heights", PackedByteArray())
	var moisture: PackedByteArray = _terrain.get("moisture", PackedByteArray())
	if index < 0 or index >= cells.size() or index >= heights.size() or index >= moisture.size():
		return {}
	return {"biome_code": int(cells[index]), "height_byte": int(heights[index]), "moisture": int(moisture[index])}

func _sample_weather(now: float) -> Dictionary:
	var bucket := floori(now / WEATHER_BUCKET_SECONDS)
	var width := maxf(float(_terrain.get("width", 0.0)), 1.0)
	var height := maxf(float(_terrain.get("height", 0.0)), 1.0)
	var region_x := floori((_camera_target.x + width * 0.5) / WEATHER_REGION_SIZE)
	var region_z := floori((_camera_target.z + height * 0.5) / WEATHER_REGION_SIZE)
	var region_key := "%s:%d:%d:%d:%d" % [_world_id, int(_terrain.get("seed", 1337)), region_x, region_z, bucket]
	var center_x := -width * 0.5 + (float(region_x) + 0.5) * WEATHER_REGION_SIZE
	var center_z := -height * 0.5 + (float(region_z) + 0.5) * WEATHER_REGION_SIZE
	var climate_sample := _sample_terrain_cell(center_x, center_z)
	if climate_sample.is_empty():
		climate_sample = _sample_terrain_cell(_camera_target.x, _camera_target.z)
	var climate_pending := climate_sample.is_empty()
	var biome_code := int(climate_sample.get("biome_code", 0))
	var biome := str(TERRAIN_KINDS[clampi(biome_code, 0, TERRAIN_KINDS.size() - 1)])
	var moisture_byte := int(climate_sample.get("moisture", 128))
	var moisture := float(moisture_byte) / 255.0
	var height_byte := int(climate_sample.get("height_byte", 0))
	var elevation := TERRAIN_BUILDER.quantize_height(height_byte)
	var season_temperature := -5.0 if _season == "WINTER" else 25.0 if _season == "SUMMER" else 9.0 if _season == "AUTUMN" else 15.0
	var temperature := season_temperature - elevation / 190.0
	var wet_biome := biome in ["FOREST", "SWAMP", "JUNGLE", "TAIGA"]
	var dry_biome := biome in ["DESERT", "SAVANNA"]
	var humidity := clampf(moisture * 0.76 + (0.18 if wet_biome else 0.0) + (0.2 if biome == "WATER" else 0.0), 0.0, 1.0)
	var roll := _weather_rand(region_key + ":weather")
	var wind_angle := _weather_rand("%s:%d:wind:%d" % [_world_id, int(_terrain.get("seed", 1337)), bucket]) * TAU
	var wind_speed := 0.3 + _weather_rand(region_key + ":wind-speed") * 0.7
	var wind_x := cos(wind_angle) * wind_speed; var wind_z := sin(wind_angle) * wind_speed
	var rain_chance := clampf(0.07 + humidity * 0.56 + (0.08 if wet_biome else 0.0), 0.06, 0.76)
	var weather_type := "CLEAR"
	if dry_biome and humidity < 0.42 and roll < 0.12: weather_type = "SANDSTORM"
	elif temperature <= 1.0 and roll < rain_chance * 0.75: weather_type = "SNOW"
	elif roll < rain_chance * 0.13: weather_type = "STORM"
	elif roll < rain_chance * 0.7: weather_type = "RAIN"
	elif wet_biome and roll < rain_chance + 0.2: weather_type = "FOG"
	elif roll < 0.67 or humidity > 0.68: weather_type = "CLOUDY"
	var cloud_roll := _weather_rand(region_key + ":clouds")
	var cloud_cover := 0.16 + roll * 0.13 if weather_type == "CLEAR" else 0.5 + roll * 0.28 if weather_type == "CLOUDY" else 0.44 + roll * 0.3 if weather_type == "FOG" else 0.72 + roll * 0.22 if weather_type == "RAIN" else 0.9 + roll * 0.1 if weather_type == "STORM" else 0.68 + roll * 0.25 if weather_type == "SNOW" else 0.84 + roll * 0.15
	cloud_cover = clampf(cloud_cover, 0.0, 1.0)
	var intensity := clampf(0.42 + roll * 0.55, 0.2, 1.0) if weather_type != "CLEAR" else 0.0
	var fog_intensity := clampf(0.28 + humidity * 0.58, 0.2, 0.9) if weather_type == "FOG" else 0.0
	var rain_intensity := intensity if weather_type in ["RAIN", "STORM"] else 0.0
	var snow_intensity := intensity if weather_type == "SNOW" else 0.0
	var dust_intensity := intensity if weather_type == "SANDSTORM" else 0.0
	var climate_key := "pending" if climate_pending else "%d:%d:%d" % [biome_code, moisture_byte, height_byte]
	return {"key": "%d:%d:%d:%s:%s:%s" % [region_x, region_z, bucket, weather_type, _season, climate_key], "region_x": region_x, "region_z": region_z, "type": weather_type, "intensity": intensity, "cloud_cover": cloud_cover, "wind_x": wind_x, "wind_z": wind_z, "temperature": temperature, "humidity": humidity, "fog": fog_intensity, "rain": rain_intensity, "snow": snow_intensity, "dust": dust_intensity, "lightning": 0.0, "valid_until": float((bucket + 1) * WEATHER_BUCKET_SECONDS)}

func _weather_label(weather_type: String) -> String:
	match weather_type:
		"CLOUDY": return "Nublado"
		"RAIN": return "Lluvia"
		"STORM": return "Tormenta"
		"SNOW": return "Nieve"
		"FOG": return "Niebla"
		"SANDSTORM": return "Tormenta de arena"
		_: return "Despejado"

func _weather_hash(value: String) -> int:
	var result := 2166136261
	for index in range(value.length()):
		result = ((result ^ value.unicode_at(index)) * 16777619) & 0xffffffff
	return result

func _weather_rand(value: String) -> float:
	return float(_weather_hash(value)) / 4294967295.0

func _wrap_float(value: float, minimum: float, maximum: float) -> float:
	var range_value := maxf(1.0, maximum - minimum)
	return fposmod(value - minimum, range_value) + minimum

func _create_weather_multimesh(label: String, count: int, size: Vector2, color: Color) -> MultiMeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = quad
	multimesh.instance_count = count
	multimesh.visible_instance_count = count
	var instance := MultiMeshInstance3D.new()
	instance.name = label
	instance.multimesh = multimesh
	instance.visible = false
	_precipitation_root.add_child(instance)
	var particles: Array[Dictionary] = []
	for index in range(count):
		var key := "%s:%d:%s:%d" % [_world_id, int(_terrain.get("seed", 1337)), label, index]
		particles.append({
			"x": _weather_rand(key + ":x") * 2.0 - 1.0,
			"y": _weather_rand(key + ":y"),
			"z": _weather_rand(key + ":z") * 2.0 - 1.0,
			"phase": _weather_rand(key + ":phase"),
			"speed": 0.65 + _weather_rand(key + ":speed") * 0.8
		})
	if label == "Lluvia": _rain_particles = particles
	elif label == "Nieve": _snow_particles = particles
	else: _dust_particles = particles
	return instance

func _update_precipitation(state: Dictionary, delta: float, half_x: float, half_z: float) -> void:
	if _precipitation_root == null: return
	var center := _camera_target
	if not _precipitation_initialized:
		_initialize_particle_positions(_rain_particles, half_x, half_z, 1250.0)
		_initialize_particle_positions(_snow_particles, half_x, half_z, 1500.0)
		_initialize_particle_positions(_dust_particles, half_x, half_z, 1100.0)
		_precipitation_initialized = true
	else:
		# The volume follows the viewport so rain covers what the player sees, but
		# shift local particles by the inverse camera movement to preserve their
		# world positions. This stops the whole rain pattern sticking to the camera.
		var camera_shift := _precipitation_center - center
		if camera_shift.length_squared() > 0.0001:
			_shift_particle_positions(_rain_particles, camera_shift)
			_shift_particle_positions(_snow_particles, camera_shift)
			_shift_particle_positions(_dust_particles, camera_shift)
	_precipitation_center = center
	_precipitation_root.position = center
	# Keep precipitation present at strategic zoom too; the fixed cutoff made
	# storms vanish in a single frame when crossing the world-map LOD threshold.
	var can_show := true
	var rain_amount := float(state.get("rain", 0.0))
	var snow_amount := float(state.get("snow", 0.0))
	var dust_amount := float(state.get("dust", 0.0))
	_rain_instance.visible = can_show and rain_amount > 0.01
	_snow_instance.visible = can_show and snow_amount > 0.01
	_dust_instance.visible = can_show and dust_amount > 0.01
	var wind_x := float(state.get("wind_x", 0.0)); var wind_z := float(state.get("wind_z", 0.0))
	if _rain_instance.visible:
		var fall_speed := 720.0
		var view_normal := _camera_basis.z.normalized()
		for index in range(_rain_particles.size()):
			var particle: Dictionary = _rain_particles[index]
			# Wind drives the diagonal fall. Small, slow gusts keep each streak from
			# looking like an identical vertical line without making rain jitter.
			var phase := float(particle["phase"]) * TAU
			var gust := Vector2(cos(phase), sin(phase)) * sin(_weather_elapsed * 0.8 + phase) * 12.0
			var drop_wind := Vector2(wind_x, wind_z) * 260.0 + gust
			var rain_velocity := Vector3(drop_wind.x, -fall_speed, drop_wind.y)
			var projected_velocity := Vector2(rain_velocity.dot(_camera_basis.x), rain_velocity.dot(_camera_basis.y))
			var rain_angle := atan2(-projected_velocity.x, projected_velocity.y)
			var rain_basis := Basis(view_normal, rain_angle) * _camera_basis
			particle["x"] = float(particle["x"]) + drop_wind.x * delta
			particle["z"] = float(particle["z"]) + drop_wind.y * delta
			particle["y"] = float(particle["y"]) - (fall_speed + float(particle["speed"]) * 150.0) * delta
			if float(particle["y"]) < -24.0 or absf(float(particle["x"])) > half_x + 240.0 or absf(float(particle["z"])) > half_z + 240.0:
				particle = _respawn_particle(particle, index, "rain", half_x, half_z, 1250.0, 80.0)
			_rain_particles[index] = particle
			var streak_scale := 0.82 + float(particle["speed"]) * 0.22
			var transform := Transform3D(rain_basis.scaled(Vector3(1.0, streak_scale, 1.0)), Vector3(float(particle["x"]), float(particle["y"]), float(particle["z"])))
			_rain_instance.multimesh.set_instance_transform(index, transform)
	if _snow_instance.visible:
		for index in range(_snow_particles.size()):
			var particle: Dictionary = _snow_particles[index]
			particle["x"] = float(particle["x"]) + (wind_x * 75.0 + sin(_weather_elapsed + float(particle["phase"]) * 6.0) * 18.0) * delta
			particle["z"] = float(particle["z"]) + wind_z * 75.0 * delta
			particle["y"] = float(particle["y"]) - (100.0 + float(particle["speed"]) * 75.0) * delta
			if float(particle["y"]) < -32.0 or absf(float(particle["x"])) > half_x + 240.0 or absf(float(particle["z"])) > half_z + 240.0:
				particle = _respawn_particle(particle, index, "snow", half_x, half_z, 1500.0, 60.0)
			_snow_particles[index] = particle
			var snow_basis := _camera_basis.scaled(Vector3.ONE * (0.7 + float(particle["speed"]) * 0.5))
			var transform := Transform3D(snow_basis, Vector3(float(particle["x"]), float(particle["y"]), float(particle["z"])))
			_snow_instance.multimesh.set_instance_transform(index, transform)
	if _dust_instance.visible:
		for index in range(_dust_particles.size()):
			var particle: Dictionary = _dust_particles[index]
			particle["x"] = float(particle["x"]) + wind_x * 90.0 * delta
			particle["z"] = float(particle["z"]) + wind_z * 90.0 * delta
			particle["y"] = 100.0 + sin(_weather_elapsed * 0.3 + float(particle["phase"]) * TAU) * 28.0 + float(particle["altitude"])
			if absf(float(particle["x"])) > half_x + 240.0 or absf(float(particle["z"])) > half_z + 240.0:
				particle = _respawn_particle(particle, index, "dust", half_x, half_z, 1100.0, 100.0)
			_dust_particles[index] = particle
			var dust_basis := _camera_basis.scaled(Vector3.ONE * (0.75 + float(particle["speed"]) * 0.5))
			var transform := Transform3D(dust_basis, Vector3(float(particle["x"]), float(particle["y"]), float(particle["z"])))
			_dust_instance.multimesh.set_instance_transform(index, transform)

func _initialize_particle_positions(particles: Array[Dictionary], half_x: float, half_z: float, height: float) -> void:
	for index in range(particles.size()):
		var particle: Dictionary = particles[index]
		var normalized_y := float(particle["y"])
		particle["x"] = float(particle["x"]) * half_x
		particle["z"] = float(particle["z"]) * half_z
		particle["y"] = 80.0 + normalized_y * height
		particle["altitude"] = normalized_y * 1100.0
		particles[index] = particle

func _shift_particle_positions(particles: Array[Dictionary], delta: Vector3) -> void:
	for index in range(particles.size()):
		var particle: Dictionary = particles[index]
		particle["x"] = float(particle["x"]) + delta.x
		particle["y"] = float(particle["y"]) + delta.y
		particle["z"] = float(particle["z"]) + delta.z
		particles[index] = particle

func _respawn_particle(particle: Dictionary, index: int, kind: String, half_x: float, half_z: float, height: float, base_height: float) -> Dictionary:
	var cycle := int(particle.get("cycle", 0)) + 1
	var key := "%s:%d:%s:%d:%d" % [_world_id, int(_terrain.get("seed", 1337)), kind, index, cycle]
	particle["x"] = (_weather_rand(key + ":x") * 2.0 - 1.0) * half_x
	particle["y"] = base_height + _weather_rand(key + ":y") * height
	particle["z"] = (_weather_rand(key + ":z") * 2.0 - 1.0) * half_z
	particle["altitude"] = _weather_rand(key + ":altitude") * 1100.0
	particle["cycle"] = cycle
	return particle
