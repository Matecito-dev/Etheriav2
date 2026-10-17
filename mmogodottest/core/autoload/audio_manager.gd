extends Node

signal preferences_changed(preferences: Dictionary)

const SETTINGS_PATH := "user://etheria_audio.cfg"
const MAX_ACTIVE_VOICES := 12
const BUS_NAMES := {"music": "Music", "ambient": "Ambient", "building": "Buildings", "units": "Units", "combat": "Combat", "ui": "UI"}
const DEFAULT_PREFERENCES := {"master": 1.0, "music": 0.5, "ambient": 0.3, "building": 0.45, "units": 0.45, "combat": 0.45, "ui": 0.35, "muted": false}
const MUSIC_TRACKS := [
	"res://assets/audio/music/01_moonspire.ogg",
	"res://assets/audio/music/02_winds_of_valor.ogg",
	"res://assets/audio/music/03_darkwood_path.ogg",
	"res://assets/audio/music/04_frostbound.ogg",
	"res://assets/audio/music/05_emberlight.ogg",
	"res://assets/audio/music/06_silverbrook.ogg",
	"res://assets/audio/music/07_mystic_grove.ogg",
	"res://assets/audio/music/08_throne_of_storms.ogg",
	"res://assets/audio/music/09_sorrows_edge.ogg",
	"res://assets/audio/music/10_elven_dawn.ogg",
]
const EFFECTS := {
	"click": {"group": "ui", "paths": ["res://assets/audio/sfx/ui-click.wav"], "volume_db": -12.0},
	"construction": {"group": "building", "paths": ["res://assets/audio/sfx/construction.wav", "res://assets/audio/village/construction/hammer_01.ogg", "res://assets/audio/village/construction/hammer_02.ogg", "res://assets/audio/village/construction/hammer_03.ogg", "res://assets/audio/village/construction/hammer_04.ogg"], "volume_db": -15.0},
	"construction_foundation": {"group": "building", "paths": ["res://assets/audio/village/construction/stone_01.ogg", "res://assets/audio/village/construction/stone_02.ogg", "res://assets/audio/village/construction/stone_03.ogg", "res://assets/audio/village/construction/stone_04.ogg"], "volume_db": -18.0},
	"construction_frame": {"group": "building", "paths": ["res://assets/audio/village/construction/wood_hammer_01.ogg", "res://assets/audio/village/construction/wood_hammer_02.ogg"], "volume_db": -18.0},
	"construction_structure": {"group": "building", "paths": ["res://assets/audio/village/construction/hammer_01.ogg", "res://assets/audio/village/construction/hammer_02.ogg", "res://assets/audio/village/construction/hammer_03.ogg", "res://assets/audio/village/construction/hammer_04.ogg"], "volume_db": -18.0},
	"construction_roof": {"group": "building", "paths": ["res://assets/audio/village/construction/hammer_02.ogg", "res://assets/audio/village/construction/hammer_03.ogg", "res://assets/audio/village/buildings/metal_hit_01.ogg", "res://assets/audio/village/buildings/metal_hit_03.ogg"], "volume_db": -19.0},
	"construction_finishing": {"group": "building", "paths": ["res://assets/audio/village/buildings/bell_01.ogg", "res://assets/audio/village/buildings/bell_02.ogg", "res://assets/audio/village/buildings/bell_03.ogg"], "volume_db": -20.0},
	"stone": {"group": "building", "paths": ["res://assets/audio/village/buildings/stone_01.ogg", "res://assets/audio/village/buildings/stone_02.ogg", "res://assets/audio/village/buildings/stone_03.ogg", "res://assets/audio/village/buildings/stone_04.ogg"], "volume_db": -16.0},
	"wood": {"group": "building", "paths": ["res://assets/audio/village/buildings/wood_hit_01.ogg", "res://assets/audio/village/buildings/wood_hit_02.ogg", "res://assets/audio/village/buildings/wood_hit_03.ogg", "res://assets/audio/village/buildings/wood_hit_04.ogg", "res://assets/audio/village/buildings/wood_hit_05.ogg", "res://assets/audio/village/buildings/wood_hit_06.ogg", "res://assets/audio/village/buildings/wood_hit_07.ogg", "res://assets/audio/village/buildings/wood_hit_08.ogg", "res://assets/audio/village/buildings/wood_hit_09.ogg"], "volume_db": -17.0},
	"metal": {"group": "building", "paths": ["res://assets/audio/village/buildings/metal_hit_01.ogg", "res://assets/audio/village/buildings/metal_hit_02.ogg", "res://assets/audio/village/buildings/metal_hit_03.ogg", "res://assets/audio/village/buildings/metal_hit_04.ogg", "res://assets/audio/village/buildings/metal_hit_05.ogg"], "volume_db": -17.0},
	"bell": {"group": "building", "paths": ["res://assets/audio/village/buildings/bell_01.ogg", "res://assets/audio/village/buildings/bell_02.ogg", "res://assets/audio/village/buildings/bell_03.ogg"], "volume_db": -18.0},
	"recruit": {"group": "units", "paths": ["res://assets/audio/village/construction/hammer_01.ogg", "res://assets/audio/village/construction/hammer_02.ogg", "res://assets/audio/village/buildings/metal_hit_01.ogg", "res://assets/audio/village/buildings/metal_hit_03.ogg"], "volume_db": -16.0},
	"notification": {"group": "ui", "paths": ["res://assets/audio/village/buildings/bell_01.ogg", "res://assets/audio/village/buildings/bell_02.ogg", "res://assets/audio/village/buildings/bell_03.ogg"], "volume_db": -18.0},
	"battle": {"group": "combat", "paths": ["res://assets/audio/sfx/battle-clash.wav"], "volume_db": -13.0},
}

var _preferences: Dictionary = DEFAULT_PREFERENCES.duplicate(true)
var _active_voices: Array[Node] = []
var _ambience_players: Dictionary = {}
var _construction_ambience_players: Dictionary = {}
var _music_player: AudioStreamPlayer
var _music_order: Array[String] = []
var _music_cursor := 0
var _last_music_path := ""
var _music_requested := false
var _app_suspended := false

func _ready() -> void:
	_ensure_buses()
	_load_preferences()
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "EtheriaMusic"
	_music_player.bus = "Music"
	_music_player.finished.connect(_on_music_finished)
	add_child(_music_player)
	_apply_preferences()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_app_suspended = true
		_pause_scene_audio(true)
		_apply_preferences()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_app_suspended = false
		_apply_preferences()
		_pause_scene_audio(false)

func get_preferences() -> Dictionary:
	return _preferences.duplicate(true)

func set_volume(channel: String, value: float) -> void:
	if not _preferences.has(channel) or channel == "muted": return
	_preferences[channel] = clampf(value if is_finite(value) else 0.0, 0.0, 1.0)
	_apply_preferences()
	_save_preferences()
	preferences_changed.emit(get_preferences())

func set_muted(muted: bool) -> void:
	_preferences["muted"] = muted
	_apply_preferences()
	_save_preferences()
	preferences_changed.emit(get_preferences())

func toggle_muted() -> void:
	set_muted(not bool(_preferences.get("muted", false)))

func start_music() -> void:
	_music_requested = true
	if _app_suspended or not is_instance_valid(_music_player):
		return
	if not _music_player.playing:
		_play_next_music()

func stop_music() -> void:
	_music_requested = false
	if is_instance_valid(_music_player):
		_music_player.stop()
		_music_player.stream = null

func _on_music_finished() -> void:
	if _music_requested and not _app_suspended:
		_play_next_music()

func _play_next_music() -> void:
	if not _music_requested or _app_suspended or not is_instance_valid(_music_player):
		return
	if _music_order.is_empty() or _music_cursor >= _music_order.size():
		_music_order.clear()
		for track in MUSIC_TRACKS:
			_music_order.append(str(track))
		_music_order.shuffle()
		_music_cursor = 0
		if _music_order.size() > 1 and _music_order[0] == _last_music_path:
			var swap_index := randi_range(1, _music_order.size() - 1)
			var first_track := _music_order[0]
			_music_order[0] = _music_order[swap_index]
			_music_order[swap_index] = first_track
	while _music_cursor < _music_order.size():
		var path := _music_order[_music_cursor]
		_music_cursor += 1
		if not ResourceLoader.exists(path):
			push_warning("No se encontró la pista de música: " + path)
			continue
		var stream := load(path) as AudioStreamOggVorbis
		if stream == null:
			push_warning("No se pudo cargar la pista OGG: " + path)
			continue
		stream.loop = false
		_music_player.stream = stream
		_music_player.play()
		_last_music_path = path
		return
	_music_order.clear()

func play_effect(effect_key: String, owner: Node, positional: bool = false, position: Vector3 = Vector3.ZERO) -> void:
	if not EFFECTS.has(effect_key) or not is_instance_valid(owner): return
	if DisplayServer.get_name() == "headless": return
	if bool(_preferences.get("muted", false)) or float(_preferences.get("master", 1.0)) <= 0.0: return
	var definition: Dictionary = EFFECTS[effect_key]
	var group := str(definition.get("group", "ui"))
	if float(_preferences.get(group, 1.0)) <= 0.0: return
	_prune_voices()
	if _active_voices.size() >= MAX_ACTIVE_VOICES:
		var oldest: Node = _active_voices.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	var paths: Array = definition.get("paths", [])
	if paths.is_empty(): return
	var path := str(paths[randi_range(0, paths.size() - 1)])
	if not ResourceLoader.exists(path): return
	var stream := load(path) as AudioStream
	if stream == null: return
	var player: Node
	if positional and owner is Node3D:
		var spatial := AudioStreamPlayer3D.new()
		spatial.max_distance = 900.0
		spatial.unit_size = 100.0
		spatial.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		spatial.global_position = position
		player = spatial
	else:
		player = AudioStreamPlayer.new()
	player.name = "EtheriaSFX_" + effect_key
	player.set("bus", str(BUS_NAMES.get(group, "UI")))
	player.set("stream", stream)
	player.set("volume_db", float(definition.get("volume_db", -14.0)) + randf_range(-1.4, 0.8))
	player.set("pitch_scale", randf_range(0.94, 1.06))
	player.connect("finished", _release_voice.bind(player))
	owner.add_child(player)
	if player is Node3D and positional:
		(player as Node3D).global_position = position
	_active_voices.append(player)
	player.call("play")

func play_building_accent(building_type: String, owner: Node3D, position: Vector3) -> void:
	var key := "stone"
	match building_type.to_upper():
		"TOWN_HALL", "ALLIANCE_CENTER", "LIBRARY", "MARKET": key = "bell"
		"LUMBER_MILL", "FARM", "STABLE", "STORAGE": key = "wood"
		"BARRACKS", "TOWER": key = "metal"
	play_effect(key, owner, true, position)

func play_construction_step(step: String, owner: Node3D, position: Vector3) -> void:
	var effect_key := "construction_" + step.to_lower()
	if not EFFECTS.has(effect_key):
		return
	play_effect(effect_key, owner, true, position)

func set_construction_ambience(owner: Node3D, active: bool, position: Vector3 = Vector3.ZERO) -> void:
	if not is_instance_valid(owner) or DisplayServer.get_name() == "headless":
		return
	var owner_id := owner.get_instance_id()
	var player: AudioStreamPlayer3D = _construction_ambience_players.get(owner_id) as AudioStreamPlayer3D
	if not active:
		_construction_ambience_players.erase(owner_id)
		if is_instance_valid(player):
			player.stop()
			player.queue_free()
		return
	if not is_instance_valid(player):
		var path := "res://assets/audio/village/construction/construction-site.ogg"
		if not ResourceLoader.exists(path):
			return
		var stream := load(path) as AudioStreamOggVorbis
		if stream == null:
			return
		stream.loop = true
		player = AudioStreamPlayer3D.new()
		player.name = "Ambiente de obra"
		player.bus = "Buildings"
		player.stream = stream
		player.max_distance = 34.0
		player.unit_size = 8.0
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player.volume_db = -18.0
		owner.add_child(player)
		_construction_ambience_players[owner_id] = player
		player.play()
	player.global_position = position
	player.stream_paused = _app_suspended or bool(_preferences.get("muted", false)) or float(_preferences.get("master", 1.0)) <= 0.0 or float(_preferences.get("building", 1.0)) <= 0.0

func set_water_ambience(owner: Node3D, active: bool, position: Vector3 = Vector3.ZERO) -> void:
	if not is_instance_valid(owner): return
	if DisplayServer.get_name() == "headless": return
	var owner_id := owner.get_instance_id()
	var player: AudioStreamPlayer3D = _ambience_players.get(owner_id) as AudioStreamPlayer3D
	if not active or bool(_preferences.get("muted", false)) or float(_preferences.get("ambient", 1.0)) <= 0.0:
		if is_instance_valid(player):
			_ambience_players.erase(owner_id)
			var fade := create_tween()
			fade.tween_property(player, "volume_db", -60.0, 0.5)
			fade.tween_callback(player.queue_free)
		return
	if not is_instance_valid(player):
		var path := "res://assets/audio/ambience/village-water-flowing.ogg"
		if not ResourceLoader.exists(path): return
		var stream := load(path) as AudioStreamOggVorbis
		if stream == null: return
		stream.loop = true
		player = AudioStreamPlayer3D.new()
		player.name = "EtheriaWaterAmbience"
		player.bus = "Ambient"
		player.stream = stream
		player.max_distance = 2800.0
		player.unit_size = 500.0
		player.volume_db = -60.0
		owner.add_child(player)
		player.global_position = position
		player.play()
		_ambience_players[owner_id] = player
		var fade_in := create_tween()
		fade_in.tween_property(player, "volume_db", -25.0, 1.2)
	else:
		player.global_position = position

func stop_ambience(owner: Node3D) -> void:
	if not is_instance_valid(owner): return
	var player: AudioStreamPlayer3D = _ambience_players.get(owner.get_instance_id()) as AudioStreamPlayer3D
	_ambience_players.erase(owner.get_instance_id())
	if is_instance_valid(player):
		player.stop()
		player.queue_free()

func _pause_scene_audio(paused: bool) -> void:
	if is_instance_valid(_music_player) and _music_player.playing:
		_music_player.stream_paused = paused
	elif not paused and _music_requested:
		_play_next_music()
	for player_value in _ambience_players.values():
		var player := player_value as AudioStreamPlayer3D
		if is_instance_valid(player):
			player.stream_paused = paused or float(_preferences.get("ambient", 1.0)) <= 0.0 or bool(_preferences.get("muted", false))
	for player_value in _construction_ambience_players.values():
		var player := player_value as AudioStreamPlayer3D
		if is_instance_valid(player):
			player.stream_paused = paused or float(_preferences.get("building", 1.0)) <= 0.0 or bool(_preferences.get("muted", false))

func _ensure_buses() -> void:
	for bus_name in BUS_NAMES.values():
		if AudioServer.get_bus_index(str(bus_name)) >= 0: continue
		var index := AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, str(bus_name))
		AudioServer.set_bus_send(index, "Master")

func _apply_preferences() -> void:
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		AudioServer.set_bus_volume_db(master, _volume_db(float(_preferences.get("master", 1.0))))
		AudioServer.set_bus_mute(master, bool(_preferences.get("muted", false)) or _app_suspended)
	for channel in BUS_NAMES:
		var index := AudioServer.get_bus_index(str(BUS_NAMES[channel]))
		if index >= 0: AudioServer.set_bus_volume_db(index, _volume_db(float(_preferences.get(channel, 1.0))))
	_pause_scene_audio(_app_suspended)

func _volume_db(volume: float) -> float:
	return linear_to_db(maxf(0.0001, clampf(volume, 0.0, 1.0)))

func _load_preferences() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK: return
	for key in DEFAULT_PREFERENCES:
		_preferences[key] = config.get_value("audio", key, DEFAULT_PREFERENCES[key])
	for channel in ["master", "music", "ambient", "building", "units", "combat", "ui"]:
		_preferences[channel] = clampf(float(_preferences[channel]), 0.0, 1.0)
	_preferences["muted"] = bool(_preferences.get("muted", false))

func _save_preferences() -> void:
	var config := ConfigFile.new()
	for key in _preferences:
		config.set_value("audio", key, _preferences[key])
	config.save(SETTINGS_PATH)

func _prune_voices() -> void:
	for index in range(_active_voices.size() - 1, -1, -1):
		if not is_instance_valid(_active_voices[index]): _active_voices.remove_at(index)

func _release_voice(player: Node) -> void:
	_active_voices.erase(player)
	if is_instance_valid(player): player.queue_free()
