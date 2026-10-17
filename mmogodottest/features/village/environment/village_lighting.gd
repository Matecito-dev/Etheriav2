@tool
extends Node3D

var _sun: DirectionalLight3D
var _moon: DirectionalLight3D
var _sky_rig: Node
var _time_of_day: Node
var _environment: Environment
var _fallback_sky_material: ProceduralSkyMaterial
var _terrain_material: ShaderMaterial
var _lamp_component: Node
var _window_materials: Array[StandardMaterial3D] = []
var _lighting: Dictionary = {}
var _editor_preview_hour := -1.0

func configure(cloud_profile: String = "medium", lighting: Dictionary = {}) -> void:
	_lighting = lighting.duplicate(true)
	var time_manager := _world_time_manager()
	var sky_setup: Dictionary = time_manager.call("create_sky_rig", self, "Cielo y hora compartida · Aldea", true, 0.62, 0.30, cloud_profile) if time_manager != null else _create_fallback_sky_rig()
	_sky_rig = sky_setup.get("rig") as Node
	_environment = sky_setup.get("environment") as Environment
	_sun = sky_setup.get("sun") as DirectionalLight3D
	_moon = sky_setup.get("moon") as DirectionalLight3D
	_time_of_day = sky_setup.get("time") as Node
	if _environment != null:
		_environment.tonemap_exposure = 0.94
	if _sky_rig != null:
		_sky_rig.set("tonemap_exposure", 0.94)
	update_lighting()

func set_terrain_material(material: ShaderMaterial) -> void:
	_terrain_material = material
	update_lighting()

func set_lamp_component(component: Node) -> void:
	_lamp_component = component
	update_lighting()

func register_window_material(material: StandardMaterial3D) -> void:
	if material != null and not _window_materials.has(material):
		_window_materials.append(material)

func set_preview_hour(hour: float) -> void:
	_editor_preview_hour = -1.0 if hour < 0.0 else clampf(hour, 0.0, 23.99)
	update_lighting()

func set_lighting(lighting: Dictionary) -> void:
	_lighting = lighting.duplicate(true)
	update_lighting()

func _process(_delta: float) -> void:
	update_lighting()

func update_lighting() -> void:
	if _sun == null or _environment == null:
		return
	var hour := _editor_preview_hour if _editor_preview_hour >= 0.0 else _shared_world_hour()
	var time_manager := _world_time_manager()
	var daylight := float(time_manager.call("daylight_at", hour)) if time_manager != null else _local_daylight_at(hour)
	var sun_intensity := maxf(clampf(float(_lighting.get("sunIntensity", 1.0)), 0.0, 3.0), 0.25)
	# Preserve fill light so Compatibility keeps imported materials legible.
	var ambient_intensity := maxf(clampf(float(_lighting.get("ambientIntensity", 1.0)), 0.0, 3.0), 0.8)
	var lantern_intensity := clampf(float(_lighting.get("lanternIntensity", 1.0)), 0.0, 4.0)
	var window_intensity := clampf(float(_lighting.get("windowIntensity", 1.0)), 0.0, 4.0)
	if time_manager != null and time_manager.has_method("apply_hour_to_rig"):
		time_manager.call("apply_hour_to_rig", _sky_rig, hour)
	elif _time_of_day != null:
		var bounded_hour := fposmod(hour, 24.0)
		if _time_of_day.has_method("set_time"):
			_time_of_day.call("set_time", floori(bounded_hour), floori(fposmod(bounded_hour * 60.0, 60.0)), floori(fposmod(bounded_hour * 3600.0, 60.0)))
		elif _time_of_day.get("current_time") != null:
			_time_of_day.set("current_time", bounded_hour)
		if _time_of_day.has_method("_update_celestial_coords"):
			_time_of_day.call("_update_celestial_coords")
	var night_tint := Color("#a8b8ce")
	var dawn_tint := Color("#f2c08a")
	var day_tint := Color("#eef4e8")
	var twilight := maxf(1.0 - absf(hour - 6.25) / 1.25, 1.0 - absf(hour - 18.25) / 1.25)
	if _fallback_sky_material != null:
		_update_fallback_sky(hour, daylight, twilight)
	_environment.ambient_light_color = night_tint.lerp(day_tint, daylight).lerp(dawn_tint, clampf(twilight, 0.0, 1.0))
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	var ambient_energy := lerpf(0.46, 0.78, daylight) * ambient_intensity
	_environment.ambient_light_energy = ambient_energy
	if _sky_rig != null:
		_sky_rig.set("sun_energy", 1.06 * sun_intensity)
		_sky_rig.set("ambient_energy", ambient_energy)
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("daylight", daylight)
		_terrain_material.set_shader_parameter("wetness", clampf(float(_lighting.get("terrainWetness", 0.0)), 0.0, 1.0))
	_sun.light_energy = lerpf(0.08, 1.06, daylight) * sun_intensity
	_sun.shadow_enabled = bool(_lighting.get("shadows", true))
	_sun.shadow_opacity = 0.58 if daylight > 0.5 else 0.72
	if _moon != null:
		_moon.light_color = Color("#a8bcdf")
		_moon.light_energy = lerpf(0.0, 0.2, 1.0 - daylight)
		_moon.shadow_enabled = false
	if is_instance_valid(_lamp_component) and _lamp_component.has_method("apply_night_lighting"):
		_lamp_component.call("apply_night_lighting", daylight, lantern_intensity)
	for window_material in _window_materials:
		if is_instance_valid(window_material):
			window_material.emission_energy_multiplier = (1.0 - daylight) * window_intensity

func _world_time_manager() -> Node:
	if Engine.is_editor_hint():
		return null
	var tree := get_tree()
	return tree.root.get_node_or_null("EtheriaWorldTime") if tree != null and tree.root != null else null

func _shared_world_hour() -> float:
	var manager := _world_time_manager()
	if manager != null and manager.has_method("get_hour"):
		return float(manager.call("get_hour"))
	var local_time := Time.get_datetime_dict_from_system()
	return float(local_time.get("hour", 12)) + float(local_time.get("minute", 0)) / 60.0 + float(local_time.get("second", 0)) / 3600.0

func _local_daylight_at(hour: float) -> float:
	var normalized := fposmod(hour, 24.0)
	var dawn_amount := clampf((normalized - 5.5) / 1.5, 0.0, 1.0)
	var dusk_amount := clampf((normalized - 17.5) / 1.5, 0.0, 1.0)
	var dawn := dawn_amount * dawn_amount * (3.0 - 2.0 * dawn_amount)
	var dusk := 1.0 - dusk_amount * dusk_amount * (3.0 - 2.0 * dusk_amount)
	return dawn * dusk

func _create_fallback_sky_rig() -> Dictionary:
	push_warning("WorldTimeManager no está disponible; se usa una iluminación procedural de respaldo.")
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = Sky.new()
	_fallback_sky_material = ProceduralSkyMaterial.new()
	environment.sky.sky_material = _fallback_sky_material
	environment.sky.process_mode = Sky.PROCESS_MODE_QUALITY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#d8dfd1")
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 0.68
	var world_environment := WorldEnvironment.new()
	world_environment.name = "Cielo procedural de respaldo"
	world_environment.environment = environment
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.name = "Sol de respaldo"
	sun.rotation_degrees = Vector3(-55.0, -25.0, 0.0)
	sun.light_energy = 0.62
	sun.shadow_enabled = true
	add_child(sun)
	return {"rig": null, "environment": environment, "sun": sun, "moon": null, "sky": null, "time": null}

func _update_fallback_sky(hour: float, daylight: float, twilight: float) -> void:
	if _fallback_sky_material == null:
		return
	var night_top := Color("#081426")
	var night_horizon := Color("#25334a")
	var day_top := Color("#438fc5")
	var day_horizon := Color("#c2e0ec")
	var dusk := Color("#e5a477")
	_fallback_sky_material.sky_top_color = night_top.lerp(day_top, daylight)
	_fallback_sky_material.sky_horizon_color = night_horizon.lerp(day_horizon, daylight).lerp(dusk, clampf(twilight, 0.0, 1.0) * 0.55)
	_fallback_sky_material.ground_bottom_color = Color("#15241e").lerp(Color("#354b35"), daylight)
	_fallback_sky_material.ground_horizon_color = Color("#34443a").lerp(Color("#94a77d"), daylight)
	_fallback_sky_material.energy_multiplier = 1.0
	if _sun != null:
		var solar_phase := (fposmod(hour, 24.0) - 6.0) / 12.0 * PI
		var elevation := sin(solar_phase)
		_sun.rotation_degrees = Vector3(-elevation * 68.0, (fposmod(hour, 24.0) - 12.0) * 7.5, 0.0)