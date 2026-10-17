@tool
extends Node

signal world_time_updated(hour: float, unix_time: float)

const SKY3D_SCRIPT_PATH := "res://addons/sky_3d/src/Sky3D.gd"
const CLOCK_REFRESH_SECONDS := 5.0

var _server_epoch_time := 0.0
var _server_clock_started_msec := 0
var _server_clock_synced := false
var _server_local_datetime: Dictionary = {}
var _server_time_zone := ""
var _server_utc_offset_minutes := 0
var _clock_accumulator := 0.0
var _cached_unix_time := 0.0
var _cached_hour := 0.0
var _cached_datetime: Dictionary = {}
var _debug_cycle_enabled := false
var _debug_cycle_duration_minutes := 120.0
var _debug_cycle_start_hour := 6.0
var _debug_cycle_start_ticks := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_refresh_clock(true)

func _process(delta: float) -> void:
	_clock_accumulator += maxf(delta, 0.0)
	if _clock_accumulator < CLOCK_REFRESH_SECONDS:
		return
	_clock_accumulator = fposmod(_clock_accumulator, CLOCK_REFRESH_SECONDS)
	_refresh_clock(false)

func sync_server_time_iso(value: String, local_datetime: String = "", time_zone: String = "", utc_offset_minutes: int = 0) -> void:
	var parsed := float(Time.get_unix_time_from_datetime_string(value))
	if parsed <= 0.0:
		return
	sync_server_clock(parsed, local_datetime, time_zone, utc_offset_minutes)

func sync_server_unix(value: float, local_datetime: String = "", time_zone: String = "", utc_offset_minutes: int = 0) -> void:
	if not is_finite(value) or value <= 0.0:
		return
	sync_server_clock(value, local_datetime, time_zone, utc_offset_minutes)

func sync_server_clock(unix_time: float, local_datetime: String = "", time_zone: String = "", utc_offset_minutes: int = 0) -> void:
	if not is_finite(unix_time) or unix_time <= 0.0:
		return
	_server_epoch_time = unix_time
	_server_clock_started_msec = Time.get_ticks_msec()
	_server_time_zone = time_zone.strip_edges()
	_server_utc_offset_minutes = utc_offset_minutes
	_server_local_datetime.clear()
	if not local_datetime.strip_edges().is_empty():
		_server_local_datetime = Time.get_datetime_dict_from_datetime_string(local_datetime, true)
	if not _server_local_datetime.has("year") or not _server_local_datetime.has("month") or not _server_local_datetime.has("day"):
		# Older API builds have no server-local fields. Do not trust the client's
		# timezone in game runtime; use a neutral clock until the new API syncs.
		_server_local_datetime = Time.get_datetime_dict_from_system() if Engine.is_editor_hint() else {"year": 2000, "month": 1, "day": 1, "weekday": 6, "hour": 12, "minute": 0, "second": 0}
	_server_clock_synced = true
	_refresh_clock(true)

func get_unix_time() -> float:
	if _server_clock_synced:
		return _server_epoch_time + maxf(0.0, float(Time.get_ticks_msec() - _server_clock_started_msec) / 1000.0)
	return float(Time.get_unix_time_from_system()) if Engine.is_editor_hint() else 0.0

func get_hour() -> float:
	if _debug_cycle_enabled:
		var elapsed_minutes := float(Time.get_ticks_msec() - _debug_cycle_start_ticks) / 60000.0
		return fposmod(_debug_cycle_start_hour + elapsed_minutes * 24.0 / _debug_cycle_duration_minutes, 24.0)
	return _cached_hour

func is_debug_cycle_enabled() -> bool:
	return _debug_cycle_enabled

func set_debug_cycle(enabled: bool, duration_minutes: float = 120.0, start_hour: float = -1.0) -> void:
	_debug_cycle_enabled = enabled
	_debug_cycle_duration_minutes = clampf(duration_minutes, 1.0, 1440.0)
	_debug_cycle_start_hour = fposmod(start_hour if start_hour >= 0.0 else _cached_hour, 24.0)
	_debug_cycle_start_ticks = Time.get_ticks_msec()
	world_time_updated.emit(get_hour(), get_unix_time())

func get_datetime() -> Dictionary:
	return _cached_datetime.duplicate(true)

func daylight_at(hour: float) -> float:
	var normalized := fposmod(hour, 24.0)
	var dawn := _smoothstep(5.5, 7.0, normalized)
	var dusk := 1.0 - _smoothstep(17.5, 19.0, normalized)
	return dawn * dusk

func create_sky_rig(parent: Node, name: String, clouds_enabled: bool, sun_energy: float = 0.62, ambient_energy: float = 0.34, cloud_profile: String = "") -> Dictionary:
	var sky_script := load(SKY3D_SCRIPT_PATH) as Script
	if sky_script == null:
		push_error("No se pudo cargar Sky3D; se necesita el complemento local addons/sky_3d.")
		return {}
	var rig := WorldEnvironment.new()
	rig.name = name
	rig.set_script(sky_script)
	parent.add_child(rig)
	var environment := rig.environment as Environment
	var sun := rig.get("sun") as DirectionalLight3D
	var moon := rig.get("moon") as DirectionalLight3D
	var sky_dome: Node = rig.get("sky") as Node
	var time_of_day: Node = rig.get("tod") as Node
	var normalized_cloud_profile := cloud_profile.strip_edges().to_lower()
	if normalized_cloud_profile.is_empty():
		normalized_cloud_profile = "high" if clouds_enabled else "none"
	var show_clouds := normalized_cloud_profile != "none"
	if environment != null:
		environment.background_mode = Environment.BG_SKY
		# Use a controlled color fill for Compatibility renderer reliability.
		# The sky radiance can be black on some GL drivers before its cubemap is
		# ready; relying on it as the only ambient source hides every model.
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.ambient_light_color = Color("#d8dfd1")
		# Keep the game assets in their readable mid-tones. Sky3D's default
		# exposure is intentionally reduced because the low-poly village models
		# have bright albedo colors and otherwise clip to white in daylight.
		environment.ambient_light_energy = ambient_energy
		environment.ambient_light_sky_contribution = 0.0
		environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		# QUALITY updates the sky radiance cubemap only when the sky changes;
		# never force a realtime cubemap rebuild on every rendered frame.
		if environment.sky != null:
			environment.sky.process_mode = Sky.PROCESS_MODE_QUALITY
		environment.tonemap_mode = Environment.TONE_MAPPER_ACES
		environment.tonemap_exposure = 0.68
		environment.glow_enabled = false
		environment.fog_enabled = false
	if rig.get("tod") is Node:
		time_of_day = rig.get("tod") as Node
		time_of_day.set("system_sync", false)
		time_of_day.set("game_time_enabled", false)
		time_of_day.set("editor_time_enabled", false)
		time_of_day.set("update_interval", 5.0)
		_apply_server_timezone_to_node(time_of_day)
		_apply_time_to_node(time_of_day, _cached_hour)
	if sky_dome != null:
		# Cirrus is the lightweight animated layer used on mobile/Web. The
		# fuller cumulus layer is reserved for high quality desktop rendering.
		sky_dome.set("cirrus_coverage", 0.34)
		sky_dome.set("cumulus_coverage", 0.36)
		sky_dome.set("cirrus_intensity", 0.75)
		sky_dome.set("cumulus_intensity", 0.24)
		sky_dome.set("wind_speed", 1.5)
	if rig.has_method("set"):
		rig.set("sky_contribution", 0.0)
		rig.set("sun_energy", sun_energy)
		rig.set("moon_energy", 0.12)
		rig.set("ambient_energy", ambient_energy)
		rig.set("tonemap_exposure", 0.68)
		rig.set("skydome_energy", 0.72)
		rig.set("auto_exposure", false)
		rig.set("fog_enabled", false)
		rig.set("clouds_enabled", show_clouds)
	if sky_dome != null:
		# Sky3D's aggregate clouds switch enables both layers, so apply the
		# tier-specific visibility after that setter.
		sky_dome.set("cirrus_visible", show_clouds)
		sky_dome.set("cumulus_visible", normalized_cloud_profile == "high")
	if sun != null:
		sun.name = "Sol · WorldTimeManager"
		sun.shadow_enabled = true
		sun.directional_shadow_max_distance = 90.0
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	if moon != null:
		moon.name = "Luna · WorldTimeManager"
		moon.shadow_enabled = false
	return {"rig": rig, "environment": environment, "sun": sun, "moon": moon, "sky": sky_dome, "time": time_of_day}

func apply_hour_to_rig(rig: Node, hour: float) -> void:
	if not is_instance_valid(rig):
		return
	var time_of_day: Node = rig.get("tod") as Node
	if time_of_day != null:
		_apply_server_timezone_to_node(time_of_day)
		_apply_time_to_node(time_of_day, hour)

func _apply_server_timezone_to_node(time_of_day: Node) -> void:
	if not is_instance_valid(time_of_day):
		return
	var offset_minutes := _server_utc_offset_minutes if _server_clock_synced else 0
	if int(time_of_day.get_meta("etheria_server_offset_minutes", 2147483647)) == offset_minutes:
		return
	# Sky3D expects UTC plus geographic longitude. We drive the game clock from
	# the server's local clock, so use its timezone meridian to cancel the UTC
	# conversion and keep solar noon aligned with 12:00 server-local time.
	time_of_day.set("utc", float(offset_minutes) / 60.0)
	time_of_day.set("longitude", deg_to_rad(float(offset_minutes) / 4.0))
	time_of_day.set_meta("etheria_server_offset_minutes", offset_minutes)

func _apply_time_to_node(time_of_day: Node, hour: float) -> void:
	var date_time := get_datetime()
	if date_time.is_empty():
		date_time = Time.get_datetime_dict_from_system() if Engine.is_editor_hint() else {"year": 2000, "month": 1, "day": 1, "weekday": 6, "hour": 12, "minute": 0, "second": 0}
	date_time["hour"] = floori(fposmod(hour, 24.0))
	date_time["minute"] = floori(fposmod(hour * 60.0, 60.0))
	date_time["second"] = floori(fposmod(hour * 3600.0, 60.0))
	if time_of_day.has_method("set_from_datetime_dict"):
		time_of_day.call("set_from_datetime_dict", date_time)
	else:
		time_of_day.set("current_time", fposmod(hour, 24.0))

func _refresh_clock(force_signal: bool) -> void:
	if _server_clock_synced:
		var elapsed_seconds := maxf(0.0, float(Time.get_ticks_msec() - _server_clock_started_msec) / 1000.0)
		_cached_unix_time = _server_epoch_time + elapsed_seconds
		_cached_datetime = _advance_local_datetime(_server_local_datetime, elapsed_seconds)
	else:
		if Engine.is_editor_hint():
			_cached_unix_time = float(Time.get_unix_time_from_system())
			_cached_datetime = Time.get_datetime_dict_from_system()
		else:
			_cached_unix_time = 0.0
			_cached_datetime = {"year": 2000, "month": 1, "day": 1, "weekday": 6, "hour": 12, "minute": 0, "second": 0}
	_cached_hour = float(_cached_datetime.get("hour", 12)) + float(_cached_datetime.get("minute", 0)) / 60.0 + float(_cached_datetime.get("second", 0)) / 3600.0
	if force_signal or _debug_cycle_enabled:
		world_time_updated.emit(get_hour(), _cached_unix_time)

func _advance_local_datetime(base_datetime: Dictionary, elapsed_seconds: float) -> Dictionary:
	var result := base_datetime.duplicate(true)
	var seconds_of_day := int(result.get("hour", 12)) * 3600 + int(result.get("minute", 0)) * 60 + int(result.get("second", 0)) + maxi(0, floori(elapsed_seconds))
	var days_to_advance := floori(float(seconds_of_day) / 86400.0)
	seconds_of_day = posmod(seconds_of_day, 86400)
	result["hour"] = floori(float(seconds_of_day) / 3600.0)
	result["minute"] = floori(float(seconds_of_day % 3600) / 60.0)
	result["second"] = seconds_of_day % 60
	while days_to_advance > 0:
		var year := int(result.get("year", 2000))
		var month := int(result.get("month", 1))
		var day := int(result.get("day", 1)) + 1
		if day > _days_in_month(year, month):
			day = 1
			month += 1
			if month > 12:
				month = 1
				year += 1
		result["year"] = year
		result["month"] = month
		result["day"] = day
		if result.has("weekday"):
			result["weekday"] = posmod(int(result["weekday"]) + 1, 7)
		days_to_advance -= 1
	return result

func _days_in_month(year: int, month: int) -> int:
	match month:
		4, 6, 9, 11:
			return 30
		2:
			return 29 if year % 400 == 0 or (year % 4 == 0 and year % 100 != 0) else 28
		_:
			return 31

func _smoothstep(edge_start: float, edge_end: float, value: float) -> float:
	var amount := clampf((value - edge_start) / maxf(edge_end - edge_start, 0.001), 0.0, 1.0)
	return amount * amount * (3.0 - 2.0 * amount)
