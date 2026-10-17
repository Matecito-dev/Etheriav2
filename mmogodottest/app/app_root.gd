extends Control

const WORLD_PREFERENCES_PATH := "user://world_preferences.cfg"
const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")
const MODAL_BACKDROP_SCENE := preload("res://shared/ui/overlays/modal_backdrop.tscn")
const GAME_SHELL_SCENE := preload("res://app/game_shell.tscn")
const AUTH_SCREEN_SCENE := preload("res://app/auth_screen.tscn")
const SOCIAL_CONTROLLER_SCENE := preload("res://features/chat/social_feature_controller.tscn")
const ALLIANCE_CONTROLLER_SCENE := preload("res://features/alliance/alliance_feature_controller.tscn")
const OPERATIONS_CONTROLLER_SCENE := preload("res://features/combat/operations_feature_controller.tscn")
const ALERTS_CONTROLLER_SCENE := preload("res://features/notifications/alerts_feature_controller.tscn")
const QUEST_CONTROLLER_SCENE := preload("res://features/quests/quest_feature_controller.tscn")
const PROFILE_CONTROLLER_SCENE := preload("res://features/profile/profile_feature_controller.tscn")
const MARKET_CONTROLLER_SCENE := preload("res://features/economy/market_feature_controller.tscn")
const ACTIVITY_FEED_PANEL_SCENE := preload("res://features/activity/activity_feed_panel.tscn")
const CITY_QUEUE_MANAGER_SCENE := preload("res://features/city/ui/city_queue_manager.tscn")
const BUILDING_LABELS := {
	"TOWN_HALL": "Ayuntamiento", "BARRACKS": "Cuartel", "QUARRY": "Cantera", "GOLD_MINE": "Mina de oro",
	"FARM": "Granja", "LUMBER_MILL": "Aserradero", "STABLE": "Establo", "STORAGE": "Almacén",
	"LIBRARY": "Biblioteca", "ALLIANCE_CENTER": "Centro de alianzas", "MARKET": "Mercado", "TOWER": "Torre"
}
const BUILDING_HUD_ICONS := {
	"TOWN_HALL": "castle", "BARRACKS": "barracks", "QUARRY": "stone-pile", "GOLD_MINE": "gold-mine",
	"FARM": "grain-bundle", "LUMBER_MILL": "wood-pile", "STABLE": "stable", "STORAGE": "chest",
	"LIBRARY": "book-cover", "ALLIANCE_CENTER": "templar-shield", "MARKET": "shop", "TOWER": "watchtower"
}

var _screen_root: Control
var _auth_screen: Control
var _social_controller: Node
var _alliance_controller: Node
var _operations_controller: Node
var _alerts_controller: Node
var _quest_controller: Node
var _profile_controller: Node
var _market_controller: Node
var _game_shell: Control
var _game_layer: Control
var _world_layer: Control
var _hud_layer: Control
var _modal_layer: Control
var _game_hud: Control
var _village_view: Node3D
var _village_design_editor: Control
var _game_viewport: SubViewport
var _game_scene_slot: Node3D
var _view_mode := "village"
var _building_panel: PanelContainer
var _building_error_label: Label
var _modal_backdrop: ColorRect
var _snapshot_refresh_timer: Timer
var _hud_movement_refresh_timer: Timer
var _hud_summary_refresh_timer: Timer
var _hud_status_refresh_timer: Timer
var _hud_tactical_refresh_timer: Timer
var _snapshot_refresh_pending := false
var _snapshot_refresh_city_id := ""
var _hud_movement_refresh_pending := false
var _hud_summary_refresh_pending := false
var _hud_summary_request_city_id := ""
var _hud_status_requests_pending: Dictionary = {}
var _activity_feed_panel: PanelContainer
var _selected_building: Dictionary = {}
var _selected_camp_id := ""
var _selected_camp_entity: Dictionary = {}
var _pending_notice_after_refresh := ""
var _market_panel_instance_id := 0
var _market_reopen_after_refresh := false
var _alliance_reopen_after_refresh := false
var _progression_reopen_after_refresh := false
var _progression_section_after_refresh := "quests"
var _world_events_reopen_after_refresh := false
var _world_events_section_after_refresh := "wonder"
var _operations_reopen_after_refresh := false
var _operations_section_after_refresh := "attack"
var _camp_reopen_after_refresh := false
var _camp_entity_after_refresh: Dictionary = {}
var _map_quest_event_sent := false
var _city_overview_reopen_after_refresh := false
var _research_reopen_after_refresh := false
var _recruit_reopen_after_refresh := false
var _queue_manager_reopen_after_refresh := false
var _worlds: Array = []
var _races: Array = []
var _request_actions: Dictionary = {}
var _player: Dictionary = {}
var _active_world_id := ""
var _active_city_id := ""
var _server_clock_offset_seconds := 0.0
var _pending_snapshot: Dictionary = {}
var _pending_layout: Dictionary = {}
var _restore_session_on_start := false
var _auth_submission_since_start := false

func _ready() -> void:
	_build_shell()
	if is_instance_valid(EtheriaAudio):
		EtheriaAudio.start_music()
	EtheriaAPI.request_completed.connect(_on_api_completed)
	EtheriaRealtime.event_received.connect(_on_realtime_event)
	EtheriaRealtime.connection_changed.connect(_on_realtime_connection_changed)
	EtheriaRealtime.snapshot_required.connect(_on_realtime_snapshot_required)
	EtheriaRealtime.snapshot_received.connect(_on_realtime_snapshot_received)
	_snapshot_refresh_timer = Timer.new()
	_snapshot_refresh_timer.name = "Actualización periódica de ciudad"
	_snapshot_refresh_timer.wait_time = 30.0
	_snapshot_refresh_timer.one_shot = false
	_snapshot_refresh_timer.timeout.connect(_refresh_periodic_snapshot)
	add_child(_snapshot_refresh_timer)
	_hud_movement_refresh_timer = Timer.new()
	_hud_movement_refresh_timer.name = "Actualizar marchas del reino"
	_hud_movement_refresh_timer.wait_time = 15.0
	_hud_movement_refresh_timer.one_shot = false
	_hud_movement_refresh_timer.timeout.connect(_refresh_hud_movements)
	add_child(_hud_movement_refresh_timer)
	_hud_summary_refresh_timer = Timer.new()
	_hud_summary_refresh_timer.name = "Actualizar contadores sin leer"
	_hud_summary_refresh_timer.wait_time = 60.0
	_hud_summary_refresh_timer.one_shot = false
	_hud_summary_refresh_timer.timeout.connect(_refresh_hud_summary)
	add_child(_hud_summary_refresh_timer)
	_hud_status_refresh_timer = Timer.new()
	_hud_status_refresh_timer.name = "Actualizar estación y eventos"
	_hud_status_refresh_timer.wait_time = 60.0
	_hud_status_refresh_timer.one_shot = false
	_hud_status_refresh_timer.timeout.connect(_refresh_hud_status)
	add_child(_hud_status_refresh_timer)
	_hud_tactical_refresh_timer = Timer.new()
	_hud_tactical_refresh_timer.name = "Actualizar rallies y alertas bárbaras"
	_hud_tactical_refresh_timer.wait_time = 15.0
	_hud_tactical_refresh_timer.one_shot = false
	_hud_tactical_refresh_timer.timeout.connect(_refresh_hud_tactical_status)
	add_child(_hud_tactical_refresh_timer)
	_layout_panel()
	resized.connect(_layout_panel)
	_restore_session_on_start = EtheriaAPI.should_restore_session(OS.has_feature("web"))
	_set_status("Comprobando el servidor…")
	_request("health", "/health")

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if is_instance_valid(_building_panel):
		_clear_building_selection()
		get_viewport().set_input_as_handled()
	elif is_instance_valid(_social_controller) and _social_controller.has_method("is_chat_open") and bool(_social_controller.call("is_chat_open")):
		_social_controller.call("close_chat_drawer")
		get_viewport().set_input_as_handled()
	elif is_instance_valid(_game_hud):
		if bool(_game_hud.call("has_activity_open")):
			_game_hud.call("toggle_activity")
			get_viewport().set_input_as_handled()
		elif bool(_game_hud.call("has_more_open")):
			_toggle_hud_more()
			get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_panel()

func _build_shell() -> void:
	_screen_root = get_node_or_null("ScreenRoot") as Control
	if _screen_root == null:
		_screen_root = Control.new()
		_screen_root.name = "ScreenRoot"
		_screen_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(_screen_root)
	var background := ColorRect.new()
	background.name = "Background"
	background.color = Color("#071715")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen_root.add_child(background)
	_screen_root.move_child(background, 0)

	_auth_screen = AUTH_SCREEN_SCENE.instantiate() as Control
	if _auth_screen == null:
		push_error("No se pudo crear la pantalla de autenticación.")
		return
	_auth_screen.name = "AuthScreen"
	_auth_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen_root.add_child(_auth_screen)
	_auth_screen.connect("auth_submitted", _submit_auth)
	_auth_screen.connect("world_bootstrap_requested", _confirm_world_and_race)
	_auth_screen.connect("logout_requested", _request_logout)
	_social_controller = SOCIAL_CONTROLLER_SCENE.instantiate() as Node
	if _social_controller != null:
		add_child(_social_controller)
		_social_controller.connect("panel_mounted", _on_social_panel_mounted)
		_social_controller.connect("panel_closed", _on_social_panel_closed)
		_social_controller.connect("unread_state_changed", _refresh_hud_summary)
		_social_controller.connect("coordinate_focus_requested", _on_social_coordinate_focus)
	_alliance_controller = ALLIANCE_CONTROLLER_SCENE.instantiate() as Node
	if _alliance_controller != null:
		add_child(_alliance_controller)
		_alliance_controller.connect("panel_mounted", _on_alliance_panel_mounted)
		_alliance_controller.connect("panel_closed", _on_alliance_panel_closed)
		_alliance_controller.connect("mutation_completed", _on_alliance_mutation_completed)
	_operations_controller = OPERATIONS_CONTROLLER_SCENE.instantiate() as Node
	if _operations_controller != null:
		add_child(_operations_controller)
		_operations_controller.connect("panel_mounted", _on_operations_panel_mounted)
		_operations_controller.connect("panel_closed", _on_operations_panel_closed)
		_operations_controller.connect("mutation_completed", _on_operations_mutation_completed)
	_alerts_controller = ALERTS_CONTROLLER_SCENE.instantiate() as Node
	if _alerts_controller != null:
		add_child(_alerts_controller)
		_alerts_controller.connect("panel_mounted", _on_alerts_panel_mounted)
		_alerts_controller.connect("panel_closed", _on_alerts_panel_closed)
		_alerts_controller.connect("unread_state_changed", _refresh_hud_summary)
	_quest_controller = QUEST_CONTROLLER_SCENE.instantiate() as Node
	if _quest_controller != null:
		add_child(_quest_controller)
		_quest_controller.connect("panel_mounted", _on_quest_panel_mounted)
		_quest_controller.connect("panel_closed", _on_quest_panel_closed)
		_quest_controller.connect("reward_claimed", _on_quest_reward_claimed)
	_profile_controller = PROFILE_CONTROLLER_SCENE.instantiate() as Node
	if _profile_controller != null:
		add_child(_profile_controller)
		_profile_controller.connect("panel_mounted", _on_profile_panel_mounted)
		_profile_controller.connect("panel_closed", _on_profile_panel_closed)
	_market_controller = MARKET_CONTROLLER_SCENE.instantiate() as Node
	if _market_controller != null:
		add_child(_market_controller)
		_market_controller.connect("panel_mounted", _on_market_panel_mounted)
		_market_controller.connect("panel_closed", _on_market_panel_closed)
		_market_controller.connect("mutation_completed", _on_market_mutation_completed)

func _layout_panel() -> void:
	if is_instance_valid(_auth_screen) and _auth_screen.has_method("layout_panel"):
		_auth_screen.call("layout_panel")
	_layout_game_hud()

func _set_status(message: String, is_error: bool = false) -> void:
	if is_instance_valid(_auth_screen):
		_auth_screen.call("set_status", message, is_error)

func _show_loading(message: String) -> void:
	if not is_instance_valid(_auth_screen):
		return
	_auth_screen.show()
	_auth_screen.call("show_loading", message)

func _show_auth(message: String = "") -> void:
	if not is_instance_valid(_auth_screen):
		return
	_auth_screen.call("show_auth", message, EtheriaAPI.base_url)

func _show_world_select(worlds: Array, message: String = "") -> void:
	_worlds = worlds
	if not is_instance_valid(_auth_screen):
		return
	_auth_screen.call("show_world_select", worlds, message, _load_preferred_world_id(), _races)

func _submit_auth(payload: Dictionary, mode: String) -> void:
	_auth_submission_since_start = true
	var action := "register" if mode == "register" else "login"
	var message := "Creando la cuenta…" if action == "register" else "Validando la cuenta…"
	_show_loading(message)
	_request(action, "/auth/" + action, HTTPClient.METHOD_POST, payload)

func _confirm_world_and_race(world_id: String, race_id: String, city_id: String) -> void:
	if world_id.is_empty() or (city_id.is_empty() and race_id.is_empty()):
		_set_status("Elige un mundo y, si no tienes ciudad allí, una raza.", true)
		return
	var selected_world: Dictionary = {}
	for world_variant in _worlds:
		if world_variant is Dictionary and str(world_variant.get("id", "")) == world_id:
			selected_world = world_variant
			break
	if selected_world.is_empty():
		_show_world_select(_worlds, "El mundo seleccionado ya no está disponible. Elegí uno de la lista.")
		return
	if not city_id.is_empty():
		var city_belongs_to_world := false
		for city_variant in selected_world.get("cities", []):
			if city_variant is Dictionary and str(city_variant.get("id", "")) == city_id:
				city_belongs_to_world = true
				break
		if not city_belongs_to_world:
			_show_world_select(_worlds, "La ciudad ya no está disponible en ese mundo. Volvé a seleccionarla.")
			return
	elif not _races.any(func(race_variant: Variant) -> bool: return race_variant is Dictionary and str(race_variant.get("id", "")) == race_id):
		_set_status("La raza seleccionada no es válida.", true)
		return
	_active_world_id = world_id
	_save_preferred_world_id(world_id)
	_show_loading("Preparando tu ciudad…" if city_id.is_empty() else "Recuperando tu ciudad…")
	var payload := {"worldId": world_id}
	if city_id.is_empty(): payload["race"] = race_id
	else: payload["cityId"] = city_id
	_request("bootstrap", "/city/bootstrap", HTTPClient.METHOD_POST, payload)

func _request_logout() -> void:
	_show_loading("Cerrando sesión…")
	_request("logout", "/auth/logout", HTTPClient.METHOD_POST, {})

func _clear_authenticated_game_state(message: String) -> void:
	EtheriaRealtime.disconnect_from_game()
	if is_instance_valid(_social_controller) and _social_controller.has_method("discard_chat_state"):
		_social_controller.call("discard_chat_state")
	EtheriaAPI.clear_session()
	if is_instance_valid(_snapshot_refresh_timer):
		_snapshot_refresh_timer.stop()
	if is_instance_valid(_hud_movement_refresh_timer):
		_hud_movement_refresh_timer.stop()
	if is_instance_valid(_hud_summary_refresh_timer):
		_hud_summary_refresh_timer.stop()
	if is_instance_valid(_hud_status_refresh_timer):
		_hud_status_refresh_timer.stop()
	if is_instance_valid(_hud_tactical_refresh_timer):
		_hud_tactical_refresh_timer.stop()
	_snapshot_refresh_pending = false
	_snapshot_refresh_city_id = ""
	_hud_movement_refresh_pending = false
	_hud_summary_refresh_pending = false
	_hud_summary_request_city_id = ""
	_hud_status_requests_pending.clear()
	_request_actions.clear()
	_player.clear()
	_worlds.clear()
	_races.clear()
	_active_world_id = ""
	_active_city_id = ""
	_server_clock_offset_seconds = 0.0
	_view_mode = "village"
	_pending_snapshot.clear()
	_pending_layout.clear()
	_pending_notice_after_refresh = ""
	_selected_building.clear()
	_selected_camp_id = ""
	_selected_camp_entity.clear()
	_market_panel_instance_id = 0
	_map_quest_event_sent = false
	_market_reopen_after_refresh = false
	_alliance_reopen_after_refresh = false
	_progression_reopen_after_refresh = false
	_world_events_reopen_after_refresh = false
	_operations_reopen_after_refresh = false
	_camp_reopen_after_refresh = false
	_camp_entity_after_refresh.clear()
	_city_overview_reopen_after_refresh = false
	_research_reopen_after_refresh = false
	_recruit_reopen_after_refresh = false
	_queue_manager_reopen_after_refresh = false
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	if is_instance_valid(_activity_feed_panel):
		_activity_feed_panel.queue_free()
	_activity_feed_panel = null
	_building_error_label = null
	_village_design_editor = null
	for controller in [_social_controller, _alliance_controller, _operations_controller, _alerts_controller, _quest_controller, _profile_controller, _market_controller]:
		if is_instance_valid(controller) and controller.has_method("discard_panel"):
			controller.call("discard_panel")
	if is_instance_valid(_game_shell):
		_game_shell.queue_free()
	_game_shell = null
	_game_layer = null
	_world_layer = null
	_hud_layer = null
	_modal_layer = null
	_game_hud = null
	_village_view = null
	_game_viewport = null
	_game_scene_slot = null
	_modal_backdrop = null
	if is_instance_valid(_auth_screen):
		_auth_screen.call("reset_auth_mode")
		_auth_screen.show()
	_show_auth(message)

func _expire_session() -> void:
	_clear_authenticated_game_state("Tu sesión expiró. Inicia sesión nuevamente para volver a tu ciudad.")

func _load_preferred_world_id() -> String:
	var preferences := ConfigFile.new()
	if preferences.load(WORLD_PREFERENCES_PATH) != OK:
		return ""
	return str(preferences.get_value("world", "selected_id", ""))

func _save_preferred_world_id(world_id: String) -> void:
	var preferences := ConfigFile.new()
	preferences.set_value("world", "selected_id", world_id)
	var error := preferences.save(WORLD_PREFERENCES_PATH)
	if error != OK:
		push_warning("No se pudo guardar el mundo preferido: %s" % error_string(error))

func _request(action: String, path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null) -> void:
	var request_id := EtheriaAPI.request_json(path, method, payload)
	_request_actions[request_id] = action

func _refresh_periodic_snapshot() -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty() or _snapshot_refresh_pending: return
	_snapshot_refresh_pending = true
	_snapshot_refresh_city_id = _active_city_id
	_request("background_snapshot", "/city/" + _active_city_id.uri_encode() + "/play-initial")
	_refresh_hud_movements()

func _refresh_hud_movements() -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty() or _active_world_id.is_empty() or _hud_movement_refresh_pending:
		return
	_hud_movement_refresh_pending = true
	_request("hud_movements", "/city/" + _active_city_id.uri_encode() + "/activity")

func _refresh_hud_summary() -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty() or _active_world_id.is_empty() or _hud_summary_refresh_pending:
		return
	_hud_summary_refresh_pending = true
	_hud_summary_request_city_id = _active_city_id
	var query := "?worldId=" + _active_world_id.uri_encode() + "&cityId=" + _active_city_id.uri_encode()
	_request("hud_summary", "/auth/hud-summary" + query)

func _refresh_hud_status() -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty(): return
	_request_hud_status("hud_status_events", "/events/current")
	var season: Dictionary = _pending_snapshot.get("seasonState", {}) if _pending_snapshot.get("seasonState", {}) is Dictionary else {}
	if str(season.get("currentSeason", "")).to_upper() == "WINTER":
		_request_hud_status("hud_status_winter", "/world/winter-pressure/" + _active_city_id.uri_encode())
	else:
		_hud_status_requests_pending.erase("hud_status_winter")
		if is_instance_valid(_game_shell): _game_shell.call("update_world_status_source", "winter", {})

func _refresh_hud_tactical_status() -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty(): return
	_request_hud_status("hud_status_rallies", "/rally/active?cityId=" + _active_city_id.uri_encode())
	_request_hud_status("hud_status_barbarian_alerts", "/world/barbarian-alerts/" + _active_city_id.uri_encode())

func _request_hud_status(action: String, path: String) -> void:
	if bool(_hud_status_requests_pending.get(action, false)): return
	_hud_status_requests_pending[action] = true
	var request_id := EtheriaAPI.request_json(path)
	_request_actions[request_id] = action

func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.is_empty():
		return
	if action.begins_with("hud_status_"):
		_hud_status_requests_pending.erase(action)
	# Health and session restore may finish after the player has already submitted
	# credentials. Ignore those startup responses so an old /auth/me 401 cannot
	# erase the cookie just saved by a successful login/register.
	if _auth_submission_since_start and action in ["health", "me"]:
		return
	if result == HTTPRequest.RESULT_SUCCESS and status_code == 401 and action not in ["health", "me", "login", "register", "logout"]:
		_expire_session()
		return
	if action == "logout":
		_clear_authenticated_game_state("Sesión cerrada.")
		return
	if action == "rename_city":
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary and data.get("city", {}) is Dictionary:
			var renamed_city: Dictionary = data.get("city", {})
			var confirmed_name := str(renamed_city.get("name", "")).strip_edges()
			if not confirmed_name.is_empty() and str(renamed_city.get("id", _active_city_id)) == _active_city_id:
				var city_snapshot: Dictionary = _pending_snapshot.get("city", {}) if _pending_snapshot.get("city", {}) is Dictionary else {}
				city_snapshot["name"] = confirmed_name
				_pending_snapshot["city"] = city_snapshot
				if is_instance_valid(_game_shell):
					_game_shell.call("update_snapshot", _pending_snapshot)
				if is_instance_valid(_game_hud):
					_game_hud.call("set_city_name", confirmed_name)
					_game_hud.call("set_notice", "Ciudad renombrada: " + confirmed_name)
			else:
				_show_game_notice("La API respondió, pero no confirmó el nombre de esta ciudad.", true)
		else:
			_show_game_notice(_format_error(data, "No se pudo cambiar el nombre de la ciudad."), true)
		return
	if action.begins_with("activity_feed:"):
		var feed_panel_id := int(action.get_slice(":", 1))
		if not is_instance_valid(_activity_feed_panel) or _activity_feed_panel.get_instance_id() != feed_panel_id: return
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary:
			_activity_feed_panel.call("set_feed", data)
		else:
			_activity_feed_panel.call("set_error", _format_error(data, "No se pudo cargar la actividad del reino."))
		return
	if action.begins_with("hud_status_"):
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary and is_instance_valid(_game_shell):
			if action == "hud_status_events": _game_shell.call("update_world_status_source", "events", data)
			elif action == "hud_status_rallies": _game_shell.call("update_world_status_source", "rallies", data)
			elif action == "hud_status_barbarian_alerts": _game_shell.call("update_world_status_source", "barbarian_alerts", data)
			elif action == "hud_status_winter": _game_shell.call("update_world_status_source", "winter", data)
		return
	if action == "hud_movements":
		_hud_movement_refresh_pending = false
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary:
			var activities: Variant = data.get("activities", [])
			if is_instance_valid(_game_shell) and activities is Array and str(data.get("worldId", "")) == _active_world_id:
				_game_shell.call("update_movements", activities)
		return
	if action == "hud_summary":
		_hud_summary_refresh_pending = false
		var requested_city_id := _hud_summary_request_city_id
		_hud_summary_request_city_id = ""
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary and str(data.get("cityId", "")) == requested_city_id and requested_city_id == _active_city_id:
			var unread: Variant = data.get("unread", {})
			if unread is Dictionary and is_instance_valid(_game_hud) and _game_hud.has_method("set_unread_counts"):
				_game_hud.call("set_unread_counts", unread)
				if is_instance_valid(_social_controller) and _social_controller.has_method("set_unread_counts"):
					_social_controller.call("set_unread_counts", unread)
		return
	if action == "player_heraldry_save":
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary and data.get("user") is Dictionary:
			var saved_user: Dictionary = data.get("user", {})
			if saved_user.get("heraldry") is Dictionary:
				_player["heraldry"] = saved_user.get("heraldry")
				if is_instance_valid(_building_panel) and _building_panel.has_method("set_saved"):
					_building_panel.call("set_saved", _player.get("heraldry"))
				_show_game_notice("Escudo de jugador actualizado y guardado en tu cuenta.")
			else:
				if is_instance_valid(_building_panel) and _building_panel.has_method("set_error"):
					_building_panel.call("set_error", "El servidor guardó la solicitud, pero no devolvió la heráldica.")
		else:
			if is_instance_valid(_building_panel) and _building_panel.has_method("set_error"):
				_building_panel.call("set_error", _format_error(data, "No se pudo guardar el escudo."))
		return
	if action == "background_snapshot":
		_snapshot_refresh_pending = false
		var requested_city_id := _snapshot_refresh_city_id
		_snapshot_refresh_city_id = ""
		var city_data: Variant = data.get("city") if data is Dictionary else null
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and city_data is Dictionary and str(city_data.get("id", "")) == requested_city_id and requested_city_id == _active_city_id:
			_pending_snapshot = data
			var city_visuals_changed := false
			if is_instance_valid(_game_shell):
				city_visuals_changed = bool(_game_shell.call("update_snapshot", data))
			if city_visuals_changed and not _selected_building.is_empty() and is_instance_valid(_building_panel):
				var refreshed_selection := _selected_building_from_snapshot()
				if not refreshed_selection.is_empty():
					_on_building_selected(refreshed_selection, false)
			var city: Dictionary = city_data
			var server_time := str(data.get("serverTime", ""))
			if not server_time.is_empty():
				EtheriaWorldTime.sync_server_time_iso(server_time, str(data.get("serverLocalTime", "")), str(data.get("serverTimeZone", "")), int(data.get("serverUtcOffsetMinutes", 0)))
				var parsed_time := float(Time.get_unix_time_from_datetime_string(server_time))
				if parsed_time > 0.0: _server_clock_offset_seconds = parsed_time - float(Time.get_unix_time_from_system())
			_update_resource_labels(city)
		return
	if action == "layout":
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary and not data.has("error"):
			_pending_layout = data
		else:
			_pending_layout = _load_fallback_layout()
		if not _pending_snapshot.is_empty():
			_show_game(_pending_snapshot, _pending_layout)
		return
	if action == "upgrade":
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300:
			EtheriaAudio.play_effect("construction", self)
			_show_game_notice("Mejora enviada a la cola del servidor. Actualizando ciudad…")
			_request("refresh_city", "/city/" + _active_city_id + "/play-initial")
		else:
			_set_building_error(_format_error(data, "No se pudo mejorar este edificio."))
		return
	if action == "build_create":
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300:
			EtheriaAudio.play_effect("construction", self)
			_pending_notice_after_refresh = "Edificio construido. Actualizando la ciudad…"
			_city_overview_reopen_after_refresh = true
			_request("refresh_city", "/city/" + _active_city_id + "/play-initial")
		else:
			_show_game_notice(_format_error(data, "No se pudo construir el edificio."))
		return
	if action == "train":
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300:
			EtheriaAudio.play_effect("recruit", self)
			_pending_notice_after_refresh = "Entrenamiento iniciado. Ciudad sincronizada."
			_recruit_reopen_after_refresh = _is_active_panel_script("troop_recruit_panel.gd")
			_request("refresh_city", "/city/" + _active_city_id + "/play-initial")
		else:
			var train_error := _format_error(data, "No se pudo iniciar el entrenamiento.")
			if is_instance_valid(_building_panel) and _building_panel.has_method("set_error"):
				_building_panel.call("set_error", train_error)
			else:
				_show_game_notice(train_error)
		return
	if action == "research":
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300:
			EtheriaAudio.play_effect("notification", self)
			_pending_notice_after_refresh = "Investigación enviada a la cola del servidor."
			_research_reopen_after_refresh = true
			_request("refresh_city", "/city/" + _active_city_id + "/play-initial")
		else:
			if is_instance_valid(_building_panel) and _building_panel.has_method("set_error"):
				_building_panel.call("set_error", _format_error(data, "No se pudo iniciar la investigación."))
		return
	if action.begins_with("world_events:") or action.begins_with("world_wonder:"):
		var world_panel_id := int(action.get_slice(":", 1))
		if not is_instance_valid(_building_panel) or _building_panel.get_instance_id() != world_panel_id: return
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary:
			if action.begins_with("world_events:"):
				_building_panel.call("set_events", data)
			else:
				_building_panel.call("set_wonder", data)
		else:
			_building_panel.call("set_error", _format_error(data, "No se pudo cargar el estado del mundo."))
		return
	if action.begins_with("wonder_attack:"):
		var wonder_panel_id := int(action.get_slice(":", 1))
		if not is_instance_valid(_building_panel) or _building_panel.get_instance_id() != wonder_panel_id: return
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300:
			_pending_notice_after_refresh = "Ataque a La Maravilla enviado; la alianza y el servidor resolverán la acción."
			_world_events_section_after_refresh = "wonder"
			_world_events_reopen_after_refresh = true
			_request("refresh_city", "/city/" + _active_city_id + "/play-initial")
		else:
			_building_panel.call("set_error", _format_error(data, "No se pudo enviar el ataque a La Maravilla."))
		return
	if action == "quest_map_event":
		if result != HTTPRequest.RESULT_SUCCESS or status_code < 200 or status_code >= 300:
			_map_quest_event_sent = false
		return
	if action.begins_with("battle_reports:") or action.begins_with("battle_active:"):
		var report_panel_id := int(action.get_slice(":", 1))
		if is_instance_valid(_building_panel) and _building_panel.get_instance_id() == report_panel_id and data is Dictionary:
			if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300:
				if action.begins_with("battle_reports:"):
					_building_panel.call("set_reports", data)
				else:
					_building_panel.call("set_battles", data)
			elif _building_panel.has_method("set_error"):
				_building_panel.call("set_error", _format_error(data, "No se pudieron cargar los informes de batalla."))
		return
	if action.begins_with("battle_mark_read:"):
		var read_payload := action.trim_prefix("battle_mark_read:")
		var separator := read_payload.find(":")
		if separator < 0: return
		var read_panel_id := int(read_payload.substr(0, separator))
		var report_id := read_payload.substr(separator + 1)
		if is_instance_valid(_building_panel) and _building_panel.get_instance_id() == read_panel_id:
			if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300:
				_request("battle_reports:" + str(read_panel_id), "/city/" + _active_city_id + "/battles/reports")
			elif _building_panel.has_method("set_error"):
				_building_panel.call("set_error", _format_error(data, "No se pudo marcar el informe como leído."))
		return
	if action.begins_with("camp_detail:"):
		var camp_id := action.trim_prefix("camp_detail:")
		if is_instance_valid(_building_panel) and camp_id == _selected_camp_id and _building_panel.has_method("set_camp_detail"):
			if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary:
				_building_panel.call("set_camp_detail", data)
			else:
				_building_panel.call("set_error", _format_error(data, "No se pudo cargar el ejército del campamento."))
		return
	if action.begins_with("attack_camp:"):
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary:
			var seconds := int(data.get("travelTime", 0))
			var arrival := str(data.get("arrivesAt", ""))
			_pending_notice_after_refresh = "Marcha enviada · llega en %s%s" % [_format_duration(seconds), " · " + arrival if not arrival.is_empty() else ""]
			_clear_building_selection()
			_request("refresh_city", "/city/" + _active_city_id + "/play-initial")
		else:
			if is_instance_valid(_building_panel): _building_panel.call("set_error", _format_error(data, "No se pudo enviar la marcha."))
		return
	if action.begins_with("scout_camp:"):
		var scout_parts := action.split(":")
		if scout_parts.size() < 3: return
		var scout_panel_id := int(scout_parts[1])
		var camp_id := scout_parts[2]
		if not is_instance_valid(_building_panel) or _building_panel.get_instance_id() != scout_panel_id or camp_id != _selected_camp_id: return
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary:
			var report: Dictionary = data.get("report", {}) if data.get("report", {}) is Dictionary else {}
			var summary := str(report.get("summary", "Reconocimiento completado; el espía se consumió."))
			_pending_notice_after_refresh = summary
			_camp_reopen_after_refresh = true
			_camp_entity_after_refresh = _selected_camp_entity.duplicate(true)
			_request("refresh_city", "/city/" + _active_city_id + "/play-initial")
		else:
			_building_panel.call("set_error", _format_error(data, "No se pudo reconocer el campamento."))
		return
	if action.begins_with("cancel_build:") or action.begins_with("cancel_training:") or action.begins_with("cancel_research:"):
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300:
			_set_queue_panel_reopen_flag(action.get_slice(":", 0))
			_pending_notice_after_refresh = "Cola cancelada por el servidor. Sincronizando ciudad…"
			_request("refresh_city", "/city/" + _active_city_id + "/play-initial")
		else:
			_queue_manager_reopen_after_refresh = false
			_show_game_notice(_format_error(data, "No se pudo cancelar la cola."))
		return
	if action == "refresh_city":
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary:
			_pending_snapshot = data
			_show_game(data, _pending_layout)
			var reopen_queue_manager := _queue_manager_reopen_after_refresh
			_queue_manager_reopen_after_refresh = false
			var reopen_market := _market_reopen_after_refresh
			_market_reopen_after_refresh = false
			var reopen_alliance := _alliance_reopen_after_refresh
			_alliance_reopen_after_refresh = false
			var reopen_progression := _progression_reopen_after_refresh
			_progression_reopen_after_refresh = false
			var reopen_world_events := _world_events_reopen_after_refresh
			_world_events_reopen_after_refresh = false
			var reopen_operations := _operations_reopen_after_refresh
			_operations_reopen_after_refresh = false
			var reopen_city_overview := _city_overview_reopen_after_refresh
			_city_overview_reopen_after_refresh = false
			var reopen_research := _research_reopen_after_refresh
			_research_reopen_after_refresh = false
			var reopen_recruit := _recruit_reopen_after_refresh
			_recruit_reopen_after_refresh = false
			var reopen_camp := _camp_reopen_after_refresh
			_camp_reopen_after_refresh = false
			var camp_entity := _camp_entity_after_refresh.duplicate(true)
			_camp_entity_after_refresh.clear()
			if reopen_queue_manager: _open_queue_manager_panel()
			elif reopen_market: _open_market_panel()
			elif reopen_alliance: _open_alliance_panel()
			elif reopen_progression: _open_progression_panel(_progression_section_after_refresh)
			elif reopen_world_events: _open_world_events_panel(_world_events_section_after_refresh)
			elif reopen_operations: _open_operations_panel(_operations_section_after_refresh)
			elif reopen_city_overview: _open_city_overview()
			elif reopen_research: _open_research_panel()
			elif reopen_recruit: _open_troop_recruit_panel()
			elif reopen_camp and not camp_entity.is_empty(): _open_barbarian_camp(camp_entity)
			if not _pending_notice_after_refresh.is_empty():
				_show_game_notice(_pending_notice_after_refresh)
				_pending_notice_after_refresh = ""
		else:
			var resume_city_queue_clock := _city_overview_reopen_after_refresh
			var resume_research_queue_clock := _research_reopen_after_refresh
			_pending_notice_after_refresh = ""
			_market_reopen_after_refresh = false
			_queue_manager_reopen_after_refresh = false
			_alliance_reopen_after_refresh = false
			_progression_reopen_after_refresh = false
			_world_events_reopen_after_refresh = false
			_operations_reopen_after_refresh = false
			_camp_reopen_after_refresh = false
			_camp_entity_after_refresh.clear()
			_city_overview_reopen_after_refresh = false
			_research_reopen_after_refresh = false
			_recruit_reopen_after_refresh = false
			if resume_city_queue_clock and _is_active_panel_script("city_overview.gd"):
				_building_panel.call("resume_queue_clock")
			if resume_research_queue_clock and _is_active_panel_script("research_panel.gd"):
				_building_panel.call("resume_queue_clock")
			_show_game_notice("La acción se envió; no se pudo actualizar la ciudad. Vuelve a entrar para sincronizar.")
		return

	if result != HTTPRequest.RESULT_SUCCESS:
		if action == "health":
			_show_auth("No se pudo conectar con la API. Revisa que esté activa en " + EtheriaAPI.base_url)
		else:
			_show_auth("No se pudo conectar con el servidor. " + EtheriaAPI.base_url)
		return

	var ok := status_code >= 200 and status_code < 300
	match action:
		"health":
			if not ok:
				_show_auth("La API respondió con estado " + str(status_code))
			elif _restore_session_on_start:
				_request("me", "/auth/me")
			else:
				_show_auth("Servidor conectado. Inicia sesión para continuar.")
		"me":
			if ok and data is Dictionary and data.get("user") is Dictionary:
				_accept_account(data)
			else:
				EtheriaAPI.clear_session()
				_show_auth("Ingresa para continuar con tu reino.")
		"login", "register":
			if ok and data is Dictionary:
				_accept_account(data)
			else:
				_show_auth(_format_error(data, "No se pudo validar la cuenta."))
		"worlds":
			if ok and data is Dictionary:
				var worlds_variant: Variant = data.get("worlds", [])
				var races_variant: Variant = data.get("races", [])
				_races = races_variant if races_variant is Array else []
				_show_world_select(worlds_variant if worlds_variant is Array else [])
			else:
				_show_auth(_format_error(data, "No se pudieron cargar los mundos."))
		"bootstrap":
			if ok and data is Dictionary:
				_active_city_id = str(data.get("cityId", data.get("city", {}).get("id", "")))
				_active_world_id = str(data.get("worldId", data.get("city", {}).get("worldId", _active_world_id)))
				if _active_city_id.is_empty():
					_show_world_select(_worlds, "El servidor no devolvió el identificador de ciudad.")
				else:
					_show_loading("Cargando el estado de tu ciudad…")
					_request("play_initial", "/city/" + _active_city_id + "/play-initial")
			else:
				_show_world_select(_worlds, _format_error(data, "No se pudo preparar la ciudad."))
		"play_initial":
			if ok and data is Dictionary and data.get("city") is Dictionary:
				_pending_snapshot = data
				# Godot debug runs use the same source JSON edited by Village Authoring.
				# This keeps local iteration independent from the server-published revision.
				if _uses_local_village_layout():
					var local_layout := _load_fallback_layout()
					if not local_layout.is_empty():
						_pending_layout = local_layout
						_set_status("Ciudad lista · usando el diseño local de Village Authoring.")
						_show_game(_pending_snapshot, _pending_layout)
						return
				_pending_layout = {}
				_set_status("Ciudad lista · cargando composición compartida…")
				_request_web("layout", "/api/editor/layout")
				var fallback_timer := get_tree().create_timer(3.0)
				fallback_timer.timeout.connect(_finish_layout_fallback)
			else:
				_show_world_select(_worlds, _format_error(data, "No se pudo cargar la ciudad."))
		_:
			_show_auth("Respuesta inesperada del servidor.")

func _accept_account(data: Dictionary) -> void:
	_player = data.get("user", {}) if data.get("user") is Dictionary else {}
	_active_city_id = ""
	_active_world_id = ""
	_show_loading("Cargando tus mundos y ciudades…")
	_request("worlds", "/auth/worlds")

func _show_game(snapshot: Dictionary, layout: Dictionary = {}) -> void:
	var had_game := is_instance_valid(_game_shell)
	var city: Dictionary = snapshot.get("city", {})
	var server_time := str(snapshot.get("serverTime", ""))
	if not server_time.is_empty():
		EtheriaWorldTime.sync_server_time_iso(server_time, str(snapshot.get("serverLocalTime", "")), str(snapshot.get("serverTimeZone", "")), int(snapshot.get("serverUtcOffsetMinutes", 0)))
		var parsed_server_time := float(Time.get_unix_time_from_datetime_string(server_time))
		if parsed_server_time > 0.0: _server_clock_offset_seconds = parsed_server_time - float(Time.get_unix_time_from_system())
	_active_city_id = str(city.get("id", _active_city_id))
	_active_world_id = str(city.get("worldId", _active_world_id))
	_pending_snapshot = snapshot
	_pending_layout = layout
	_auth_screen.hide()
	if is_instance_valid(_game_shell):
		_game_shell.queue_free()
	_modal_backdrop = null
	_game_shell = GAME_SHELL_SCENE.instantiate() as Control
	_game_shell.name = "Interfaz de aldea"
	_game_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen_root.add_child(_game_shell)
	_game_layer = _game_shell
	_world_layer = _game_shell.get_node("WorldLayer") as Control
	_hud_layer = _game_shell.get_node("HudLayer") as Control
	_modal_layer = _game_shell.get_node("ModalLayer") as Control
	_game_hud = _game_shell.call("get_game_hud") as Control
	_game_viewport = _game_shell.call("get_game_viewport") as SubViewport
	_game_scene_slot = _game_shell.call("get_scene_slot") as Node3D
	_game_shell.connect("destination_requested", Callable(self, "_activate_hud_destination"))
	_game_shell.connect("queue_manager_requested", Callable(self, "_open_queue_manager_panel"))
	_game_shell.connect("building_selected", Callable(self, "_on_building_selected"))
	_game_shell.connect("selection_cleared", Callable(self, "_clear_building_selection"))
	_game_shell.connect("map_entity_selected", Callable(self, "_on_map_entity_selected"))
	_game_shell.connect("map_status_changed", Callable(self, "_on_map_status_changed"))
	if is_instance_valid(_game_hud) and _game_hud.has_signal("city_name_change_requested"):
		_game_hud.connect("city_name_change_requested", Callable(self, "_on_city_name_change_requested"))
	_snapshot_refresh_timer.start()
	_hud_movement_refresh_timer.start()
	_hud_summary_refresh_timer.start()
	_hud_status_refresh_timer.start()
	_hud_tactical_refresh_timer.start()
	if not had_game:
		_view_mode = "village"
	_game_shell.call("configure", snapshot, layout, _player, _active_world_id, _active_city_id, _view_mode)
	if is_instance_valid(_social_controller):
		_social_controller.call("configure_chat_drawer", _social_context())
	EtheriaRealtime.configure(str(_player.get("id", "")), _active_world_id, _active_city_id)
	_refresh_hud_movements()
	_refresh_hud_summary()
	_refresh_hud_status()
	_refresh_hud_tactical_status()
	_village_view = _game_shell.call("get_village_view") as Node3D
	_selected_building = {}
	_selected_camp_id = ""
	_market_panel_instance_id = 0
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	_activity_feed_panel = null
	if is_instance_valid(_social_controller):
		_social_controller.call("discard_panel")
	if is_instance_valid(_alliance_controller):
		_alliance_controller.call("discard_panel")
	if is_instance_valid(_operations_controller):
		_operations_controller.call("discard_panel")
	if is_instance_valid(_alerts_controller):
		_alerts_controller.call("discard_panel")
	if is_instance_valid(_quest_controller):
		_quest_controller.call("discard_panel")
	if is_instance_valid(_profile_controller):
		_profile_controller.call("discard_panel")
	if is_instance_valid(_market_controller):
		_market_controller.call("discard_panel")

func _on_city_name_change_requested(city_name: String) -> void:
	var requested_name := city_name.strip_edges()
	if _active_city_id.is_empty():
		_show_game_notice("No hay una ciudad activa para renombrar.", true)
		return
	if requested_name.length() < 2 or requested_name.length() > 30:
		_show_game_notice("El nombre debe tener entre 2 y 30 caracteres.", true)
		return
	_request("rename_city", "/city/" + _active_city_id.uri_encode() + "/name", HTTPClient.METHOD_PATCH, {"name": requested_name})

func _on_realtime_connection_changed(state: String) -> void:
	if is_instance_valid(_game_hud) and _game_hud.has_method("set_connection_state"):
		_game_hud.call("set_connection_state", state)


func _on_realtime_event(event: Dictionary) -> void:
	var event_type := str(event.get("eventType", ""))
	var event_city_id := str(event.get("cityId", ""))
	var event_world_id := str(event.get("worldId", ""))
	if event_city_id == _active_city_id and not event_city_id.is_empty():
		_refresh_periodic_snapshot()
	if event_world_id == _active_world_id and event_type in ["MOVEMENT_CREATED", "MOVEMENT_UPDATED", "ATTACK_INCOMING", "CARAVAN_UPDATED"]:
		_refresh_hud_movements()
	if event_type.begins_with("CHAT_") and is_instance_valid(_social_controller) and _social_controller.has_method("receive_realtime_event"):
		_social_controller.call("receive_realtime_event", event)
	if event_type in ["CHAT_MESSAGE_CREATED", "MAIL_RECEIVED", "BATTLE_REPORT_CREATED", "NOTIFICATION_CREATED"]:
		_refresh_hud_summary()
	var incoming_chat_message := false
	if event_type == "CHAT_MESSAGE_CREATED":
		var chat_payload: Dictionary = event.get("payload", {}) if event.get("payload", {}) is Dictionary else {}
		var chat_message: Dictionary = chat_payload.get("message", {}) if chat_payload.get("message", {}) is Dictionary else {}
		var sender_id := str(chat_message.get("senderUserId", ""))
		incoming_chat_message = not sender_id.is_empty() and sender_id != str(_player.get("id", ""))
	if is_instance_valid(EtheriaAudio):
		if event_type in ["MAIL_RECEIVED", "NOTIFICATION_CREATED"] or incoming_chat_message:
			EtheriaAudio.play_effect("notification", self)
		elif event_type in ["BATTLE_REPORT_CREATED", "ATTACK_INCOMING"]:
			EtheriaAudio.play_effect("battle", self)
	if event_type in ["MAIL_RECEIVED", "BATTLE_REPORT_CREATED", "NOTIFICATION_CREATED", "ATTACK_INCOMING"] and is_instance_valid(_game_hud) and _game_hud.has_method("set_notice"):
		var notice := ""
		match event_type:
			"MAIL_RECEIVED": notice = "Llegó un correo nuevo."
			"BATTLE_REPORT_CREATED": notice = "Hay un informe de batalla nuevo."
			"ATTACK_INCOMING": notice = "Alerta: hay un ataque en camino."
			_: notice = "Tienes una notificación nueva."
		_game_hud.call("set_notice", notice)


func _on_realtime_snapshot_required(reason: String) -> void:
	if is_instance_valid(_game_hud) and _game_hud.has_method("set_connection_state"):
		_game_hud.call("set_connection_state", "resynchronizing")
	if not reason.is_empty():
		_set_status("Reconectando el estado del reino…")


func _on_realtime_snapshot_received(snapshot: Dictionary) -> void:
	var city_variant: Variant = snapshot.get("city", {})
	if not city_variant is Dictionary or str(city_variant.get("id", "")) != _active_city_id:
		return
	_pending_snapshot = snapshot
	if is_instance_valid(_game_shell):
		_game_shell.call("update_snapshot", snapshot)
	var city: Dictionary = city_variant
	_update_resource_labels(city)
	var server_time := str(snapshot.get("serverTime", ""))
	if not server_time.is_empty():
		EtheriaWorldTime.sync_server_time_iso(server_time, str(snapshot.get("serverLocalTime", "")), str(snapshot.get("serverTimeZone", "")), int(snapshot.get("serverUtcOffsetMinutes", 0)))
	if is_instance_valid(_game_hud) and _game_hud.has_method("set_connection_state"):
		_game_hud.call("set_connection_state", "connected")
func _activate_hud_destination(destination_id: String) -> void:
	match destination_id:
		"village": _set_game_view("village")
		"map": _set_game_view("world_map")
		"mail": _open_social_panel("mail")
		"quests": _open_progression_panel("quests")
		"city": _open_city_overview()
		"troops": _open_troop_recruit_panel()
		"operations": _open_operations_panel("attack")
		"reports": _open_battle_reports_panel()
		"alerts": _open_alerts_panel()
		"notification_bell": _open_alerts_panel("notifications")
		"alerts_barbarians": _open_alerts_panel("barbarians")
		"alerts_winter": _open_alerts_panel("winter")
		"research": _open_research_panel()
		"chat": _open_social_panel("chat")
		"alliance": _open_alliance_panel()
		"market": _open_market_panel()
		"daily": _open_progression_panel("daily")
		"achievements": _open_progression_panel("achievements")
		"ranking": _open_rankings_panel()
		"feed": _open_activity_feed_panel()
		"rallies": _open_operations_panel("rally")
		"events": _open_world_events_panel("events")
		"wonder": _open_world_events_panel("wonder")
		"tutorial": _open_tutorial_panel()
		"settings": _open_settings_panel()
		"logout": _request_logout()

func _toggle_hud_more() -> void:
	if is_instance_valid(_game_hud):
		_game_hud.call("toggle_more")

func _refresh_hud_active_view() -> void:
	if is_instance_valid(_game_hud):
		_game_hud.call("set_active_view", _view_mode)

func _layout_game_hud() -> void:
	if is_instance_valid(_game_hud):
		_game_hud.call("layout_hud")

func _mount_game_view() -> void:
	if not is_instance_valid(_game_shell):
		return
	_game_shell.call("mount_game_view")
	_village_view = _game_shell.call("get_village_view") as Node3D

func _set_game_view(mode: String) -> void:
	if mode == _view_mode or mode not in ["village", "world_map"]:
		return
	_view_mode = mode
	if mode == "world_map" and not _map_quest_event_sent and not _active_city_id.is_empty():
		_map_quest_event_sent = true
		_request("quest_map_event", "/quests/events/open-map", HTTPClient.METHOD_POST, {"cityId": _active_city_id})
	_clear_building_selection()
	if is_instance_valid(_game_shell):
		_game_shell.call("set_view_mode", mode)
		_village_view = _game_shell.call("get_village_view") as Node3D
	_refresh_hud_active_view()
	_show_game_notice("Aldea 3D" if mode == "village" else "Conectando con WorldTerrain V3…")

func _resize_game_viewport() -> void:
	if is_instance_valid(_game_shell):
		_game_shell.call("_resize_game_viewport")
func _on_map_status_changed(message: String, is_error: bool) -> void:
	_show_game_notice(message, is_error)

func _on_map_entity_selected(entity: Dictionary) -> void:
	_selected_building = {}
	if str(entity.get("kind", "")) == "camp":
		_open_barbarian_camp(entity)
		return
	_selected_camp_id = ""
	if str(entity.get("kind", "")) != "city":
		_open_map_reference_info(entity)
		return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
	_building_panel = _game_panel()
	_selected_building = {}
	_building_panel.anchor_left = 0.02
	_building_panel.anchor_top = 0.225
	_building_panel.anchor_right = 0.30
	_building_panel.anchor_bottom = 0.49
	_modal_layer.add_child(_building_panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	_building_panel.add_child(content)
	var is_city := str(entity.get("kind", "")) == "city"
	var title := Label.new()
	title.text = str(entity.get("name", "Entidad del mundo"))
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	content.add_child(title)
	var details := Label.new()
	if is_city:
		var alliance_tag := str(entity.get("allianceTag", ""))
		details.text = str(entity.get("race", "")) + " · Poder " + _format_number(entity.get("power", 0)) + (" · [" + alliance_tag + "]" if not alliance_tag.is_empty() else "") + (" · Tu ciudad" if entity.get("isOwn", false) else "")
	else:
		details.text = "Campamento bárbaro · Nivel " + str(entity.get("level", 1)) + " · Poder estimado " + _format_number(entity.get("estimatedPower", 0))
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_theme_color_override("font_color", Color("#d9d0bc"))
	content.add_child(details)
	if is_city and not str(entity.get("id", "")).is_empty():
		var profile_button := Button.new()
		profile_button.text = "Ver perfil público"
		profile_button.pressed.connect(_open_public_profile_panel.bind(str(entity.get("id", ""))))
		content.add_child(profile_button)
	var close := Button.new()
	close.text = "Cerrar"
	close.custom_minimum_size.y = 36
	close.pressed.connect(_clear_building_selection)
	content.add_child(close)
	_wire_panel_sounds(_building_panel)

func _open_map_reference_info(entity: Dictionary) -> void:
	if is_instance_valid(_building_panel): _building_panel.queue_free()
	_selected_building = {}
	_building_panel = _game_panel()
	var compact := _game_layer.size.x < 760.0 or _game_layer.size.y < 500.0
	_building_panel.anchor_left = 0.035 if compact else 0.68
	_building_panel.anchor_top = 0.18
	_building_panel.anchor_right = 0.965 if compact else 0.975
	_building_panel.anchor_bottom = 0.82 if compact else 0.58
	_modal_layer.add_child(_building_panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	_building_panel.add_child(content)
	var kind := str(entity.get("kind", ""))
	var title := Label.new()
	title.text = str(entity.get("name", "Referencia del mapa"))
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	content.add_child(title)
	var details := Label.new()
	var coordinate_text := "X %.0f · Y %.0f" % [float(entity.get("posX", 0.0)), float(entity.get("posY", 0.0))]
	match kind:
		"alliance":
			var tag := str(entity.get("tag", ""))
			details.text = "Alianza" + (" · [" + tag + "]" if not tag.is_empty() else "") + " · Posición de referencia\n" + coordinate_text
		"movement":
			var ownership := "Tu marcha" if bool(entity.get("isOwn", false)) else "Marcha visible"
			details.text = "%s · %s · %s\nLlegada: %s\n%s" % [ownership, str(entity.get("movementType", "")), str(entity.get("status", "")), str(entity.get("arrivesAt", "sin hora")), coordinate_text]
		"cluster":
			details.text = "%d ciudades · %d campamentos\n%s" % [int(entity.get("cityCount", 0)), int(entity.get("campCount", 0)), coordinate_text]
		"poi":
			details.text = "Punto de interés · %s\n%s" % [str(entity.get("type", "")), coordinate_text]
		_:
			details.text = coordinate_text
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_theme_color_override("font_color", Color("#d9d0bc"))
	content.add_child(details)
	var close := Button.new()
	close.text = "Cerrar"
	close.custom_minimum_size.y = 36
	close.pressed.connect(_clear_building_selection)
	content.add_child(close)
	_wire_panel_sounds(_building_panel)

func _open_barbarian_camp(entity: Dictionary) -> void:
	if is_instance_valid(_building_panel): _building_panel.queue_free()
	var scene := load("res://features/worldmap/ui/barbarian_camp_panel.tscn") as PackedScene
	if scene == null:
		_show_game_notice("No se encontró el panel de campamento bárbaro.")
		return
	_building_panel = scene.instantiate() as PanelContainer
	if _building_panel == null: return
	var short_screen := _game_layer.size.y < 500.0
	var compact := _game_layer.size.x < 760.0 or short_screen
	_building_panel.anchor_left = 0.025 if short_screen else (0.04 if compact else 0.68)
	_building_panel.anchor_top = 0.025 if short_screen else 0.22
	_building_panel.anchor_right = 0.975 if short_screen else (0.96 if compact else 0.98)
	_building_panel.anchor_bottom = 0.975 if short_screen else (0.84 if compact else 0.78)
	_building_panel.connect("closed", _clear_building_selection)
	_building_panel.connect("attack_requested", _request_barbarian_attack)
	_building_panel.connect("scout_requested", _request_barbarian_scout)
	_modal_layer.add_child(_building_panel)
	_building_panel.call("configure", entity, _pending_snapshot)
	var camp_id := str(entity.get("id", ""))
	_selected_camp_id = camp_id
	_selected_camp_entity = entity.duplicate(true)
	if camp_id.is_empty():
		_building_panel.call("set_error", "El servidor no devolvió el identificador del campamento.")
	else:
		_request("camp_detail:" + camp_id, "/world/barbarians/" + camp_id)
	_wire_panel_sounds(_building_panel)

func _request_barbarian_attack(camp_id: String, units: Array) -> void:
	if camp_id.is_empty() or _active_city_id.is_empty():
		if is_instance_valid(_building_panel): _building_panel.call("set_error", "Falta la ciudad o el campamento activo.")
		return
	_show_game_notice("Enviando marcha al servidor…")
	_request("attack_camp:" + camp_id, "/world/barbarians/" + camp_id + "/attack", HTTPClient.METHOD_POST, {"cityId": _active_city_id, "units": units})

func _request_barbarian_scout(camp_id: String) -> void:
	if camp_id.is_empty() or _active_city_id.is_empty():
		if is_instance_valid(_building_panel): _building_panel.call("set_error", "Falta la ciudad o el campamento activo.")
		return
	if is_instance_valid(_building_panel): _building_panel.call("set_notice", "Enviando al espía; esta misión consume una unidad…")
	var panel_id := str(_building_panel.get_instance_id()) if is_instance_valid(_building_panel) else "0"
	_request("scout_camp:" + panel_id + ":" + camp_id, "/world/scout", HTTPClient.METHOD_POST, {"cityId": _active_city_id, "targetType": "BARBARIAN_CAMP", "targetId": camp_id})

func _on_building_selected(building: Dictionary, play_accent: bool = true) -> void:
	_selected_building = building
	if is_instance_valid(_village_view) and _village_view.has_method("set_selected_building"):
		_village_view.call("set_selected_building", building)
	var world_position: Variant = building.get("worldPosition", Vector3.ZERO)
	if play_accent and _village_view != null and world_position is Vector3:
		EtheriaAudio.play_building_accent(str(building.get("type", "")), _village_view, world_position)
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
	_building_panel = _game_panel()
	var compact := _game_layer.size.x < 850.0
	_building_panel.anchor_left = 0.03
	_building_panel.anchor_top = 0.20
	_building_panel.anchor_right = 0.97 if compact else 0.34
	_building_panel.anchor_bottom = 0.70 if compact else 0.58
	_modal_layer.add_child(_building_panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 11)
	_building_panel.add_child(content)
	var building_type := str(building.get("type", ""))
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 10)
	content.add_child(heading)
	var icon_name := str(BUILDING_HUD_ICONS.get(building_type, "castle"))
	heading.add_child(_hud_icon("res://assets/ui/etheria/icons/game-icons/delapouite/" + icon_name + ".svg", 38, Color("#f4d48b")))
	var title := Label.new()
	title.text = str(BUILDING_LABELS.get(building_type, "Edificio"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 20)
	heading.add_child(title)
	var close := Button.new()
	close.text = "×"
	close.custom_minimum_size.x = 38
	close.pressed.connect(_clear_building_selection)
	heading.add_child(close)
	var level := Label.new()
	var is_unbuilt := bool(building.get("isUnbuilt", false))
	var availability_status := str(building.get("availabilityStatus", building.get("status", ""))).to_upper()
	if is_unbuilt:
		level.text = "No construido · " + ("Disponible" if availability_status == "AVAILABLE" else "Bloqueado") + " · " + str(_pending_snapshot.get("city", {}).get("name", "Tu aldea"))
	else:
		level.text = "Nivel " + str(building.get("level", 1)) + " · " + str(_pending_snapshot.get("city", {}).get("name", "Tu aldea"))
	level.add_theme_color_override("font_color", Color("#d9d0bc"))
	content.add_child(level)
	if is_unbuilt:
		var availability_reason := str(building.get("reason", ""))
		if availability_status == "BLOCKED" and not availability_reason.is_empty():
			var blocked_reason := Label.new()
			blocked_reason.text = "Sin espacio libre" if availability_reason == "NO_SPACE" else "Faltan recursos"
			blocked_reason.add_theme_color_override("font_color", Color("#c5a98a"))
			content.add_child(blocked_reason)
		var construction_help := Label.new()
		construction_help.text = "El servidor confirma el estado y vuelve a validar los requisitos al construir."
		construction_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		construction_help.add_theme_color_override("font_color", Color("#aeb6a9"))
		content.add_child(construction_help)
		var construction_options := Button.new()
		construction_options.name = "UnbuiltConstructionOptions"
		construction_options.text = "Ver opciones de construcción"
		construction_options.pressed.connect(_open_city_overview)
		content.add_child(construction_options)
		_wire_panel_sounds(_building_panel)
		return
	var build_queue: Dictionary = building.get("buildQueue", {}) if building.get("buildQueue", {}) is Dictionary else {}
	if not build_queue.is_empty():
		var queue_status := Label.new()
		queue_status.text = "En mejora · próximo nivel " + str(build_queue.get("targetLevel", int(building.get("level", 1)) + 1))
		queue_status.add_theme_color_override("font_color", Color("#ffdf98"))
		queue_status.add_theme_font_size_override("font_size", 14)
		content.add_child(queue_status)
	_building_error_label = Label.new()
	_building_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_building_error_label.add_theme_color_override("font_color", Color("#ff9d82"))
	content.add_child(_building_error_label)
	var actions: BoxContainer = VBoxContainer.new() if compact else HBoxContainer.new()
	actions.add_theme_constant_override("separation", 7)
	content.add_child(actions)
	var upgrade := Button.new()
	upgrade.text = "En mejora" if not build_queue.is_empty() else "Mejorar"
	upgrade.disabled = not build_queue.is_empty()
	upgrade.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	upgrade.pressed.connect(_request_building_upgrade)
	actions.add_child(upgrade)
	if building_type in ["BARRACKS", "STABLE"]:
		var recruit := Button.new()
		recruit.text = "Reclutar tropas"
		recruit.pressed.connect(_open_troop_recruit_panel)
		actions.add_child(recruit)
	elif building_type == "LIBRARY":
		var research := Button.new()
		research.text = "Investigar"
		research.pressed.connect(_open_research_panel)
		actions.add_child(research)
	elif building_type == "MARKET":
		var trade := Button.new()
		trade.text = "Abrir mercado"
		trade.pressed.connect(_open_market_panel)
		actions.add_child(trade)
	_wire_panel_sounds(_building_panel)

func _selected_building_from_snapshot() -> Dictionary:
	var city: Dictionary = _pending_snapshot.get("city", {}) if _pending_snapshot.get("city", {}) is Dictionary else {}
	var buildings: Array = city.get("buildings", []) if city.get("buildings", []) is Array else []
	var selected_id := str(_selected_building.get("id", ""))
	var selected_type := str(_selected_building.get("type", "")).to_upper()
	var selected_x := int(_selected_building.get("positionX", _selected_building.get("x", -1)))
	var selected_y := int(_selected_building.get("positionY", _selected_building.get("y", -1)))
	var current: Dictionary = {}
	for building_value in buildings:
		if not building_value is Dictionary:
			continue
		var candidate: Dictionary = building_value
		var same_id := not selected_id.is_empty() and str(candidate.get("id", "")) == selected_id
		var same_position := selected_id.is_empty() and str(candidate.get("type", "")).to_upper() == selected_type and int(candidate.get("positionX", candidate.get("x", -2))) == selected_x and int(candidate.get("positionY", candidate.get("y", -2))) == selected_y
		if same_id or same_position:
			current = candidate.duplicate(true)
			break
	if current.is_empty():
		return {}
	current["worldPosition"] = _selected_building.get("worldPosition", Vector3.ZERO)
	var queues: Array = city.get("buildQueues", []) if city.get("buildQueues", []) is Array else []
	for queue_value in queues:
		if not queue_value is Dictionary or bool(queue_value.get("isComplete", false)):
			continue
		var queue: Dictionary = queue_value
		var matches_id := not selected_id.is_empty() and str(queue.get("buildingId", "")) == selected_id
		var matches_type := selected_id.is_empty() and str(queue.get("buildingType", "")).to_upper() == selected_type
		if matches_id or matches_type:
			current["buildQueue"] = queue.duplicate(true)
			break
	return current

func _clear_building_selection() -> void:
	if is_instance_valid(_village_view) and _village_view.has_method("clear_building_selection"):
		_village_view.call("clear_building_selection")
	_selected_building = {}
	_selected_camp_id = ""
	_market_panel_instance_id = 0
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	if is_instance_valid(_social_controller):
		_social_controller.call("discard_panel")
	if is_instance_valid(_alliance_controller):
		_alliance_controller.call("discard_panel")
	if is_instance_valid(_operations_controller):
		_operations_controller.call("discard_panel")
	if is_instance_valid(_alerts_controller):
		_alerts_controller.call("discard_panel")
	if is_instance_valid(_quest_controller):
		_quest_controller.call("discard_panel")
	if is_instance_valid(_profile_controller):
		_profile_controller.call("discard_panel")
	if is_instance_valid(_market_controller):
		_market_controller.call("discard_panel")
	if is_instance_valid(_modal_backdrop):
		_modal_backdrop.queue_free()
		_modal_backdrop = null

func _request_building_upgrade() -> void:
	var building_id := str(_selected_building.get("id", ""))
	if building_id.is_empty() or _active_city_id.is_empty():
		_set_building_error("El servidor no devolvió el identificador de este edificio.")
		return
	if is_instance_valid(_building_error_label):
		_building_error_label.text = "Enviando acción al servidor…"
		_building_error_label.add_theme_color_override("font_color", Color("#d9d0bc"))
	_request("upgrade", "/city/" + _active_city_id + "/buildings/" + building_id + "/upgrade", HTTPClient.METHOD_POST)

func _create_building(building_type: String, position_x: int, position_y: int) -> void:
	if _active_city_id.is_empty() or building_type.is_empty() or position_x < 0 or position_x > 24 or position_y < 0 or position_y > 24:
		_show_game_notice("Seleccioná un edificio y una posición válida.")
		return
	_request("build_create", "/city/" + _active_city_id + "/build", HTTPClient.METHOD_POST, {"type": building_type, "positionX": position_x, "positionY": position_y})

func _open_queue_manager_panel() -> void:
	if not is_instance_valid(_game_layer) or not is_instance_valid(_modal_layer):
		return
	if _is_active_panel_script("city_queue_manager.gd"):
		return
	if is_instance_valid(_building_panel):
		_clear_building_selection()
	var panel := CITY_QUEUE_MANAGER_SCENE.instantiate() as PanelContainer
	if panel == null:
		_show_game_notice("No se pudo abrir el administrador de colas.", true)
		return
	_building_panel = panel
	_selected_building = {}
	var compact := _game_layer.size.x < 760.0
	var short_screen := _game_layer.size.y < 570.0
	panel.anchor_left = 0.025 if compact else 0.16
	panel.anchor_right = 0.975 if compact else 0.84
	panel.anchor_top = 0.025 if short_screen else 0.10
	panel.anchor_bottom = 0.975 if short_screen else 0.90
	panel.set("size_flags_horizontal", Control.SIZE_EXPAND_FILL)
	panel.set("size_flags_vertical", Control.SIZE_EXPAND_FILL)
	panel.connect("closed", _clear_building_selection)
	panel.connect("cancel_requested", _cancel_queue_from_manager)
	_modal_layer.add_child(panel)
	panel.call("configure", _pending_snapshot, _server_clock_offset_seconds)
	_wire_panel_sounds(panel)
	_market_panel_instance_id = 0


func _open_city_overview() -> void:
	if not is_instance_valid(_game_layer): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
	var overview_scene := load("res://features/village/ui/city_overview.tscn") as PackedScene
	if overview_scene == null:
		_show_game_notice("No se encontró el panel de ciudad.")
		return
	_building_panel = overview_scene.instantiate() as PanelContainer
	if _building_panel == null: return
	_selected_building = {}
	var compact := _game_layer.size.x < 760.0
	var short_screen := _game_layer.size.y < 570.0
	_building_panel.anchor_left = 0.03 if compact else 0.20
	_building_panel.anchor_top = 0.025 if short_screen else 0.22
	_building_panel.anchor_right = 0.97 if compact else 0.80
	_building_panel.anchor_bottom = 0.975 if short_screen else 0.86
	_building_panel.set("size_flags_horizontal", Control.SIZE_EXPAND_FILL)
	_building_panel.set("size_flags_vertical", Control.SIZE_EXPAND_FILL)
	_building_panel.connect("closed", _clear_building_selection)
	_building_panel.connect("building_selected", _on_building_selected)
	_building_panel.connect("queue_cancel_requested", _cancel_city_queue)
	_building_panel.connect("queue_refresh_requested", _refresh_city_overview_queues)
	_building_panel.connect("recruitment_requested", _open_troop_recruit_panel)
	_building_panel.connect("building_create_requested", _create_building)
	_modal_layer.add_child(_building_panel)
	_building_panel.call("configure", _pending_snapshot, _server_clock_offset_seconds, compact)
	_wire_panel_sounds(_building_panel)
	_market_panel_instance_id = 0

func _open_troop_recruit_panel() -> void:
	if not is_instance_valid(_game_layer): return
	if is_instance_valid(_building_panel): _building_panel.queue_free()
	var scene := load("res://features/units/ui/troop_recruit_panel.tscn") as PackedScene
	if scene == null:
		_show_game_notice("No se encontró el panel de reclutamiento.")
		return
	_building_panel = scene.instantiate() as PanelContainer
	if _building_panel == null: return
	_selected_building = {}
	var compact := _game_layer.size.x < 850.0
	var short_screen := _game_layer.size.y < 570.0
	_building_panel.anchor_left = 0.025 if short_screen else 0.03 if compact else 0.13
	_building_panel.anchor_right = 0.975 if short_screen else 0.97 if compact else 0.87
	_building_panel.anchor_top = 0.025 if short_screen else 0.16
	_building_panel.anchor_bottom = 0.975 if short_screen else 0.88
	_building_panel.connect("closed", _clear_building_selection)
	_building_panel.connect("training_requested", _request_unit_training)
	_building_panel.connect("queue_cancel_requested", _cancel_city_queue)
	_building_panel.connect("queue_refresh_requested", _refresh_troop_panel_queues)
	_modal_layer.add_child(_building_panel)
	_building_panel.call("configure", _pending_snapshot, _server_clock_offset_seconds, compact)
	_wire_panel_sounds(_building_panel)
	_market_panel_instance_id = 0

func _open_activity_feed_panel() -> void:
	if not is_instance_valid(_game_layer) or _active_world_id.is_empty(): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	_activity_feed_panel = ACTIVITY_FEED_PANEL_SCENE.instantiate() as PanelContainer
	if not is_instance_valid(_activity_feed_panel):
		_show_game_notice("No se encontró la actividad del reino.")
		return
	var short_screen := _game_layer.size.y < 500.0
	var compact := _game_layer.size.x < 760.0 or short_screen
	_activity_feed_panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.18)
	_activity_feed_panel.anchor_top = 0.025 if short_screen else 0.19
	_activity_feed_panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.82)
	_activity_feed_panel.anchor_bottom = 0.975 if short_screen else 0.87
	_activity_feed_panel.connect("closed", _on_activity_feed_panel_closed)
	_activity_feed_panel.connect("refresh_requested", _load_activity_feed)
	_modal_layer.add_child(_activity_feed_panel)
	_building_panel = _activity_feed_panel
	_activity_feed_panel.call("configure")
	_wire_panel_sounds(_activity_feed_panel)
	_load_activity_feed()

func _load_activity_feed() -> void:
	if not is_instance_valid(_activity_feed_panel): return
	_activity_feed_panel.call("set_loading")
	_request("activity_feed:" + str(_activity_feed_panel.get_instance_id()), "/activity?limit=50")

func _on_activity_feed_panel_closed() -> void:
	_activity_feed_panel = null
	_clear_building_selection()

func _open_research_panel() -> void:
	if not is_instance_valid(_game_layer): return
	if is_instance_valid(_building_panel): _building_panel.queue_free()
	var scene := load("res://features/research/ui/research_panel.tscn") as PackedScene
	if scene == null:
		_show_game_notice("No se encontró el panel de investigación.")
		return
	_building_panel = scene.instantiate() as PanelContainer
	if _building_panel == null: return
	var short_screen := _game_layer.size.y < 500.0
	var compact := _game_layer.size.x < 760.0 or short_screen
	_building_panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.18)
	_building_panel.anchor_top = 0.025 if short_screen else 0.19
	_building_panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.82)
	_building_panel.anchor_bottom = 0.975 if short_screen else 0.87
	_building_panel.connect("closed", _clear_building_selection)
	_building_panel.connect("research_requested", _start_research)
	_building_panel.connect("queue_cancel_requested", _cancel_research_queue)
	_building_panel.connect("queue_refresh_requested", _refresh_research_panel_queues)
	_modal_layer.add_child(_building_panel)
	_building_panel.call("configure", _pending_snapshot, _server_clock_offset_seconds)
	_market_panel_instance_id = 0
	_wire_panel_sounds(_building_panel)

func _open_market_panel() -> void:
	if not is_instance_valid(_game_layer) or not is_instance_valid(_market_controller): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	var panel := _market_controller.call("open", {
		"modal_layer": _modal_layer,
		"screen_size": _game_layer.size,
		"snapshot": _pending_snapshot,
		"world_id": _active_world_id,
		"city_id": _active_city_id,
		"clock_offset_seconds": _server_clock_offset_seconds,
		"error_formatter": Callable(self, "_format_error")
	}) as PanelContainer
	if panel == null:
		_show_game_notice("No se encontró el panel del mercado.")

func _on_market_panel_mounted(panel: PanelContainer) -> void:
	_building_panel = panel
	_market_panel_instance_id = panel.get_instance_id()
	_wire_panel_sounds(panel)

func _on_market_panel_closed() -> void:
	_clear_building_selection()

func _on_market_mutation_completed(message: String) -> void:
	_pending_notice_after_refresh = message
	_market_reopen_after_refresh = true
	if not _active_city_id.is_empty():
		_request("refresh_city", "/city/" + _active_city_id.uri_encode() + "/play-initial")

func _open_battle_reports_panel() -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty(): return
	if is_instance_valid(_building_panel): _building_panel.queue_free()
	var scene := load("res://features/combat/ui/battle_reports_panel.tscn") as PackedScene
	if scene == null:
		_show_game_notice("No se encontró la pantalla de informes.")
		return
	_building_panel = scene.instantiate() as PanelContainer
	if _building_panel == null: return
	var short_screen := _game_layer.size.y < 500.0
	var compact := _game_layer.size.x < 760.0 or short_screen
	_building_panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.16)
	_building_panel.anchor_top = 0.025 if short_screen else 0.19
	_building_panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.84)
	_building_panel.anchor_bottom = 0.975 if short_screen else 0.88
	_building_panel.connect("closed", _clear_building_selection)
	_building_panel.connect("mark_read_requested", _mark_battle_report_read)
	_modal_layer.add_child(_building_panel)
	_building_panel.call("configure", _pending_snapshot, _server_clock_offset_seconds)
	var panel_id := str(_building_panel.get_instance_id())
	_request("battle_reports:" + panel_id, "/city/" + _active_city_id + "/battles/reports")
	_request("battle_active:" + panel_id, "/city/" + _active_city_id + "/battles/active")
	_wire_panel_sounds(_building_panel)

func _mark_battle_report_read(report_id: String) -> void:
	if _active_city_id.is_empty() or report_id.is_empty(): return
	var panel_id := str(_building_panel.get_instance_id()) if is_instance_valid(_building_panel) else "0"
	_request("battle_mark_read:" + panel_id + ":" + report_id, "/city/" + _active_city_id + "/battles/reports/" + report_id + "/read", HTTPClient.METHOD_POST, {})

func _open_social_panel(initial_mode: String = "chat") -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty() or not is_instance_valid(_social_controller): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	if initial_mode == "chat":
		_social_controller.call("discard_panel")
		var drawer := _social_controller.call("open_chat", _social_context()) as Control
		if drawer == null:
			_show_game_notice("No se encontró el chat social.")
			return
		_market_panel_instance_id = 0
		return
	if _social_controller.has_method("close_chat_drawer"):
		_social_controller.call("close_chat_drawer")
	_social_controller.call("discard_panel")
	var context := _social_context()
	var panel := _social_controller.call("open", context, initial_mode) as PanelContainer
	if panel == null:
		_show_game_notice("No se encontró el panel de comunidad.")
		return
	_market_panel_instance_id = 0


func _social_context() -> Dictionary:
	return {
		"hud_layer": _hud_layer,
		"modal_layer": _modal_layer,
		"screen_size": _game_layer.size if is_instance_valid(_game_layer) else size,
		"snapshot": _pending_snapshot,
		"world_id": _active_world_id,
		"city_id": _active_city_id,
		"player_id": str(_player.get("id", "")),
		"clock_offset_seconds": _server_clock_offset_seconds,
		"error_formatter": Callable(self, "_format_error")
	}


func _on_social_coordinate_focus(world_id: String, x: float, y: float) -> void:
	if world_id != _active_world_id:
		_show_game_notice("Esta ubicación pertenece a otro mundo.", true)
		return
	if is_instance_valid(_social_controller) and _social_controller.has_method("close_chat_drawer"):
		_social_controller.call("close_chat_drawer")
	_set_game_view("world_map")
	call_deferred("_focus_world_map_coordinate", x, y, 0)


func _focus_world_map_coordinate(x: float, y: float, attempt: int = 0) -> void:
	if not is_instance_valid(_game_scene_slot):
		return
	for child in _game_scene_slot.get_children():
		if child.has_method("focus_coordinate"):
			child.call("focus_coordinate", x, y)
			return
	if attempt < 3:
		call_deferred("_focus_world_map_coordinate", x, y, attempt + 1)

func _on_social_panel_mounted(panel: PanelContainer) -> void:
	_building_panel = panel
	_wire_panel_sounds(panel)

func _on_social_panel_closed() -> void:
	_clear_building_selection()

func _social_panel_id() -> String:
	if not is_instance_valid(_social_controller): return "0"
	var panel := _social_controller.call("get_panel") as PanelContainer
	return str(panel.get_instance_id()) if is_instance_valid(panel) else "0"

func _load_social_chat(channel: String) -> void:
	if is_instance_valid(_social_controller): _social_controller.call("load_chat", channel)

func _load_social_mail() -> void:
	if is_instance_valid(_social_controller): _social_controller.call("load_mail")

func _load_social_blocks() -> void:
	if is_instance_valid(_social_controller): _social_controller.call("load_blocks")

func _load_social_cities() -> void:
	if is_instance_valid(_social_controller): _social_controller.call("load_cities")

func _send_social_chat(payload: Dictionary) -> void:
	if is_instance_valid(_social_controller): _social_controller.call("send_chat", payload)

func _send_social_mail(payload: Dictionary) -> void:
	if is_instance_valid(_social_controller): _social_controller.call("send_mail", payload)

func _mark_social_mail_read(message_id: String) -> void:
	if is_instance_valid(_social_controller): _social_controller.call("mark_mail_read", message_id)

func _block_social_user(user_id: String) -> void:
	if is_instance_valid(_social_controller): _social_controller.call("block_user", user_id)

func _unblock_social_user(user_id: String) -> void:
	if is_instance_valid(_social_controller): _social_controller.call("unblock_user", user_id)
func _open_rankings_panel() -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty() or not is_instance_valid(_profile_controller): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	var panel := _profile_controller.call("open_rankings", {
		"modal_layer": _modal_layer,
		"screen_size": _game_layer.size,
		"snapshot": _pending_snapshot,
		"world_id": _active_world_id,
		"city_id": _active_city_id,
		"error_formatter": Callable(self, "_format_error")
	}) as PanelContainer
	if panel == null:
		_show_game_notice("No se encontró el panel de rankings.")

func _on_profile_panel_mounted(panel: PanelContainer) -> void:
	_building_panel = panel
	_market_panel_instance_id = 0
	_wire_panel_sounds(panel)

func _on_profile_panel_closed() -> void:
	_clear_building_selection()

func _open_public_profile_panel(city_id: String) -> void:
	if not is_instance_valid(_game_layer) or city_id.is_empty() or not is_instance_valid(_profile_controller): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	var panel := _profile_controller.call("open_public_profile", city_id) as PanelContainer
	if panel == null:
		_show_game_notice("No se encontró el perfil público.")

func _open_alerts_panel(initial_mode: String = "notifications") -> void:
	if not is_instance_valid(_game_layer) or not is_instance_valid(_alerts_controller): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	var panel := _alerts_controller.call("open", {
		"modal_layer": _modal_layer,
		"screen_size": _game_layer.size,
		"city_id": _active_city_id,
		"initial_mode": initial_mode,
		"error_formatter": Callable(self, "_format_error")
	}) as PanelContainer
	if panel == null:
		_show_game_notice("No se encontró el panel de noticias.")

func _on_alerts_panel_mounted(panel: PanelContainer) -> void:
	_building_panel = panel
	_market_panel_instance_id = 0
	_wire_panel_sounds(panel)

func _on_alerts_panel_closed() -> void:
	_clear_building_selection()

func _open_progression_panel(initial_section: String = "quests") -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty() or not is_instance_valid(_quest_controller): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	var panel := _quest_controller.call("open_progression", {
		"modal_layer": _modal_layer,
		"screen_size": _game_layer.size,
		"city_id": _active_city_id,
		"clock_offset_seconds": _server_clock_offset_seconds,
		"initial_section": initial_section,
		"error_formatter": Callable(self, "_format_error")
	}) as PanelContainer
	if panel == null:
		_show_game_notice("No se encontró el panel de progreso.")

func _open_tutorial_panel() -> void:
	if not is_instance_valid(_game_layer) or not is_instance_valid(_quest_controller): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	var panel := _quest_controller.call("open_tutorial", {
		"modal_layer": _modal_layer,
		"screen_size": _game_layer.size,
		"city_id": _active_city_id,
		"clock_offset_seconds": _server_clock_offset_seconds,
		"error_formatter": Callable(self, "_format_error")
	}) as PanelContainer
	if panel == null:
		_show_game_notice("No se encontró la guía del juego.")

func _on_quest_panel_mounted(panel: PanelContainer) -> void:
	_building_panel = panel
	_market_panel_instance_id = 0
	_wire_panel_sounds(panel)

func _on_quest_panel_closed() -> void:
	_clear_building_selection()

func _on_quest_reward_claimed(message: String, section: String) -> void:
	_pending_notice_after_refresh = message
	_progression_section_after_refresh = section
	_progression_reopen_after_refresh = true
	if not _active_city_id.is_empty():
		_request("refresh_city", "/city/" + _active_city_id.uri_encode() + "/play-initial")

func _open_world_events_panel(initial_section: String = "events") -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty(): return
	if is_instance_valid(_building_panel): _building_panel.queue_free()
	var scene := load("res://features/quests/ui/world_events_panel.tscn") as PackedScene
	if scene == null:
		_show_game_notice("No se encontró el panel de eventos del mundo.")
		return
	_building_panel = scene.instantiate() as PanelContainer
	if _building_panel == null: return
	var short_screen := _game_layer.size.y < 500.0
	var compact := _game_layer.size.x < 760.0 or short_screen
	_building_panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.16)
	_building_panel.anchor_top = 0.025 if short_screen else 0.18
	_building_panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.84)
	_building_panel.anchor_bottom = 0.975 if short_screen else 0.88
	_building_panel.connect("closed", _clear_building_selection)
	_building_panel.connect("load_requested", _load_world_section)
	_building_panel.connect("wonder_attack_requested", _attack_wonder)
	_modal_layer.add_child(_building_panel)
	_building_panel.call("configure", _pending_snapshot, initial_section, _server_clock_offset_seconds)
	_market_panel_instance_id = 0
	_wire_panel_sounds(_building_panel)

func _load_world_section(section: String) -> void:
	if not is_instance_valid(_building_panel): return
	var panel_id := str(_building_panel.get_instance_id())
	if section == "wonder":
		_request("world_wonder:" + panel_id, "/wonder")
	else:
		_request("world_events:" + panel_id, "/events/current")

func _attack_wonder(units: Array) -> void:
	if not is_instance_valid(_building_panel) or _active_city_id.is_empty(): return
	_request("wonder_attack:" + str(_building_panel.get_instance_id()), "/wonder/attack", HTTPClient.METHOD_POST, {"cityId": _active_city_id, "units": units})

func _open_operations_panel(initial_section: String = "attack") -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty() or not is_instance_valid(_operations_controller): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	var panel := _operations_controller.call("open", {
		"modal_layer": _modal_layer,
		"screen_size": _game_layer.size,
		"snapshot": _pending_snapshot,
		"player_id": str(_player.get("id", "")),
		"world_id": _active_world_id,
		"city_id": _active_city_id,
		"initial_section": initial_section,
		"error_formatter": Callable(self, "_format_error")
	}) as PanelContainer
	if panel == null:
		_show_game_notice("No se encontró el panel de operaciones militares.")

func _on_operations_panel_mounted(panel: PanelContainer) -> void:
	_building_panel = panel
	_market_panel_instance_id = 0
	_wire_panel_sounds(panel)

func _on_operations_panel_closed() -> void:
	_clear_building_selection()

func _on_operations_mutation_completed(message: String, section: String) -> void:
	_pending_notice_after_refresh = message
	_operations_section_after_refresh = section
	_operations_reopen_after_refresh = true
	if not _active_city_id.is_empty():
		_request("refresh_city", "/city/" + _active_city_id.uri_encode() + "/play-initial")

func _open_alliance_panel() -> void:
	if not is_instance_valid(_game_layer) or _active_city_id.is_empty() or not is_instance_valid(_alliance_controller): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	var panel := _alliance_controller.call("open", {
		"modal_layer": _modal_layer,
		"screen_size": _game_layer.size,
		"snapshot": _pending_snapshot,
		"world_id": _active_world_id,
		"city_id": _active_city_id,
		"clock_offset_seconds": _server_clock_offset_seconds,
		"error_formatter": Callable(self, "_format_error")
	}) as PanelContainer
	if panel == null:
		_show_game_notice("No se encontró el panel de alianzas.")
		return
	_alliance_reopen_after_refresh = false

func _on_alliance_panel_mounted(panel: PanelContainer) -> void:
	_building_panel = panel
	_market_panel_instance_id = 0
	_wire_panel_sounds(panel)

func _on_alliance_panel_closed() -> void:
	_clear_building_selection()

func _on_alliance_mutation_completed(message: String) -> void:
	_pending_notice_after_refresh = message
	_alliance_reopen_after_refresh = true
	if not _active_city_id.is_empty():
		_request("refresh_city", "/city/" + _active_city_id.uri_encode() + "/play-initial")

func _open_settings_panel() -> void:
	if not is_instance_valid(_game_layer): return
	if is_instance_valid(_building_panel): _building_panel.queue_free()
	var scene := load("res://features/app/ui/settings_panel.tscn") as PackedScene
	if scene == null:
		_show_game_notice("No se encontró el panel de audio.")
		return
	_building_panel = scene.instantiate() as PanelContainer
	if _building_panel == null: return
	var short_screen := _game_layer.size.y < 500.0
	var compact := _game_layer.size.x < 760.0 or short_screen
	_building_panel.anchor_left = 0.025 if short_screen else (0.04 if compact else 0.20)
	_building_panel.anchor_top = 0.025 if short_screen else 0.18
	_building_panel.anchor_right = 0.975 if short_screen else (0.96 if compact else 0.80)
	_building_panel.anchor_bottom = 0.975 if short_screen else 0.86
	_building_panel.connect("closed", _clear_building_selection)
	_building_panel.connect("heraldry_editor_requested", _open_player_heraldry_panel)
	_building_panel.connect("village_design_editor_requested", _open_village_design_editor)
	_modal_layer.add_child(_building_panel)
	_wire_panel_sounds(_building_panel)

func _open_village_design_editor() -> void:
	if not is_instance_valid(_game_layer): return
	if is_instance_valid(_building_panel):
		_building_panel.queue_free()
		_building_panel = null
	if is_instance_valid(_village_design_editor):
		_village_design_editor.queue_free()
	var scene := load("res://features/village/authoring/village_design_editor.tscn") as PackedScene
	if scene == null:
		_show_game_notice("No se encontró el editor avanzado de aldea.")
		return
	_village_design_editor = scene.instantiate() as Control
	if _village_design_editor == null: return
	_village_design_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_village_design_editor.connect("closed", _close_village_design_editor)
	_village_design_editor.call("configure", _active_city_id, _pending_snapshot)
	_modal_layer.add_child(_village_design_editor)
	if is_instance_valid(_game_viewport):
		_game_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var viewport_host := _game_viewport.get_parent() as Control
		if viewport_host != null: viewport_host.hide()

func _close_village_design_editor() -> void:
	if is_instance_valid(_village_design_editor):
		_village_design_editor.queue_free()
		_village_design_editor = null
	if is_instance_valid(_game_viewport):
		_game_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var viewport_host := _game_viewport.get_parent() as Control
		if viewport_host != null: viewport_host.show()

func _open_player_heraldry_panel() -> void:
	if not is_instance_valid(_game_layer): return
	if is_instance_valid(_building_panel): _building_panel.queue_free()
	var scene := load("res://features/heraldry/ui/player_heraldry_panel.tscn") as PackedScene
	if scene == null:
		_show_game_notice("No se encontró el editor de heráldica.")
		return
	_building_panel = scene.instantiate() as PanelContainer
	if _building_panel == null: return
	var short_screen := _game_layer.size.y < 500.0
	var compact := _game_layer.size.x < 760.0 or short_screen
	_building_panel.anchor_left = 0.025 if short_screen else (0.04 if compact else 0.20)
	_building_panel.anchor_top = 0.025 if short_screen else 0.10
	_building_panel.anchor_right = 0.975 if short_screen else (0.96 if compact else 0.80)
	_building_panel.anchor_bottom = 0.975 if short_screen else 0.90
	_building_panel.connect("closed", _clear_building_selection)
	_building_panel.connect("save_requested", _save_player_heraldry)
	_modal_layer.add_child(_building_panel)
	_building_panel.call("configure", _player.get("heraldry"), str(_player.get("id", "etheria")))
	_wire_panel_sounds(_building_panel)

func _save_player_heraldry(config: Dictionary) -> void:
	if str(_player.get("id", "")).is_empty():
		if is_instance_valid(_building_panel) and _building_panel.has_method("set_error"):
			_building_panel.call("set_error", "Iniciá sesión para guardar tu escudo.")
		return
	if is_instance_valid(_building_panel) and _building_panel.has_method("set_saving"):
		_building_panel.call("set_saving", true)
	_request("player_heraldry_save", "/auth/heraldry", HTTPClient.METHOD_PATCH, {"heraldry": config})

func _wire_panel_sounds(panel: Node) -> void:
	if panel is PanelContainer:
		UI_THEME.style_modal(panel as PanelContainer)
		if panel.get_script() != null and is_instance_valid(_modal_layer):
			_modal_layer.call("register_modal", panel)
			if not is_instance_valid(_modal_backdrop):
				_modal_backdrop = MODAL_BACKDROP_SCENE.instantiate() as ColorRect
				_modal_backdrop.name = "Sombra de modal"
				_modal_backdrop.connect("dismissed", _clear_building_selection)
				_modal_layer.add_child(_modal_backdrop)
				_modal_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var backdrop_target := panel.get_index()
			if _modal_backdrop.get_index() < backdrop_target:
				backdrop_target -= 1
			_modal_layer.move_child(_modal_backdrop, backdrop_target)
	for button_variant in panel.find_children("*", "Button", true, false):
		var button := button_variant as Button
		var callback := _play_button_sound.bind(button)
		if not button.button_down.is_connected(callback): button.button_down.connect(callback)

func _play_button_sound(button: Button) -> void:
	var audio_parent: Node = _game_layer if is_instance_valid(_game_layer) else button
	EtheriaAudio.play_effect("click", audio_parent)

func _start_research(tech_id: String) -> void:
	if _active_city_id.is_empty() or tech_id.is_empty():
		if is_instance_valid(_building_panel) and _building_panel.has_method("set_error"):
			_building_panel.call("set_error", "Falta la ciudad o la tecnología activa.")
		return
	if is_instance_valid(_building_panel) and _building_panel.has_method("set_error"):
		_building_panel.call("set_error", "Enviando la investigación al servidor…")
	_request("research", "/city/" + _active_city_id + "/research", HTTPClient.METHOD_POST, {"techId": tech_id})

func _cancel_research_queue(queue_id: String) -> void:
	_cancel_city_queue("research", queue_id)

func _cancel_queue_from_manager(kind: String, queue_id: String) -> void:
	_queue_manager_reopen_after_refresh = true
	_cancel_city_queue(kind, queue_id)

func _cancel_city_queue(kind: String, queue_id: String) -> void:
	var route := "/city/%s/%s/%s/cancel" % [_active_city_id, "build-queues" if kind == "build" else "training-queues" if kind == "training" else "research-queues", queue_id]
	var action := "cancel_build" if kind == "build" else "cancel_training" if kind == "training" else "cancel_research"
	_request(action + ":" + queue_id, route, HTTPClient.METHOD_POST)

func _refresh_city_overview_queues() -> void:
	if not _is_active_panel_script("city_overview.gd") or _active_city_id.is_empty(): return
	_city_overview_reopen_after_refresh = true
	_pending_notice_after_refresh = "Una cola llegó a su hora prevista. Verificando su estado en el servidor…"
	_request("refresh_city", "/city/" + _active_city_id + "/play-initial")

func _refresh_research_panel_queues() -> void:
	if not _is_active_panel_script("research_panel.gd") or _active_city_id.is_empty(): return
	_research_reopen_after_refresh = true
	_pending_notice_after_refresh = "La investigación llegó a su hora prevista. Verificando su estado en el servidor…"
	_request("refresh_city", "/city/" + _active_city_id + "/play-initial")

func _refresh_troop_panel_queues() -> void:
	if not _is_active_panel_script("troop_recruit_panel.gd") or _active_city_id.is_empty(): return
	_recruit_reopen_after_refresh = true
	_pending_notice_after_refresh = "El entrenamiento llegó a su hora prevista. Verificando unidades con el servidor…"
	_request("refresh_city", "/city/" + _active_city_id + "/play-initial")

func _set_queue_panel_reopen_flag(action_name: String) -> void:
	if _queue_manager_reopen_after_refresh:
		return
	if action_name == "cancel_research" and _is_active_panel_script("research_panel.gd"):
		_research_reopen_after_refresh = true
	elif action_name == "cancel_training" and _is_active_panel_script("troop_recruit_panel.gd"):
		_recruit_reopen_after_refresh = true
	elif _is_active_panel_script("city_queue_manager.gd"):
		_queue_manager_reopen_after_refresh = true
	else:
		_city_overview_reopen_after_refresh = true

func _is_active_panel_script(script_file: String) -> bool:
	if not is_instance_valid(_building_panel): return false
	var panel_script := _building_panel.get_script() as Script
	return panel_script != null and panel_script.resource_path.get_file() == script_file

func _request_unit_training(unit_type: String, count: int) -> void:
	if _active_city_id.is_empty():
		_show_game_notice("No hay una ciudad activa para entrenar unidades.")
		return
	if count < 1 or count > 1000:
		_show_game_notice("La cantidad debe estar entre 1 y 1000.")
		return
	_show_game_notice("Solicitando " + str(count) + " · " + unit_type.replace("_", " ").capitalize() + " al servidor…")
	_request("train", "/city/" + _active_city_id + "/train", HTTPClient.METHOD_POST, {"unitType": unit_type, "count": count})

func _set_building_error(message: String) -> void:
	if is_instance_valid(_building_error_label):
		_building_error_label.text = message
		_building_error_label.add_theme_color_override("font_color", Color("#ff9d82"))

func _show_game_notice(message: String, is_error: bool = false) -> void:
	if is_instance_valid(_game_hud):
		_game_hud.call("set_notice", message, is_error)

func _game_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.set_meta("etheria_game_modal", true)
	UI_THEME.style_modal(panel)
	return panel

func _hud_icon(icon_path: String, icon_size: int, tint: Color) -> TextureRect:
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(icon_size, icon_size)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = load(icon_path) as Texture2D if ResourceLoader.exists(icon_path) else null
	icon.modulate = tint
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon

func _request_web(action: String, path: String) -> void:
	var request_id := EtheriaAPI.request_web_json(path)
	_request_actions[request_id] = action

func _load_fallback_layout() -> Dictionary:
	var file := FileAccess.open("res://assets/layout/default_layout.json", FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	return parsed if parsed is Dictionary else {}

func _uses_local_village_layout() -> bool:
	return OS.has_feature("debug") and not OS.has_feature("web")

func _finish_layout_fallback() -> void:
	if not _pending_snapshot.is_empty() and _pending_layout.is_empty():
		_pending_layout = _load_fallback_layout()
		_show_game(_pending_snapshot, _pending_layout)

func _format_number(value: Variant) -> String:
	if value is float or value is int:
		return String.num_int64(int(value))
	return str(value)

func _update_resource_labels(city: Dictionary) -> void:
	if is_instance_valid(_game_hud):
		_game_hud.call("update_resources", city)

func _format_duration(seconds: int) -> String:
	var total := maxi(0, seconds)
	if total < 60: return str(total) + " s"
	if total < 3600: return str(total / 60) + " min"
	return str(total / 3600) + " h " + str((total % 3600) / 60) + " min"

func _format_error(data: Variant, fallback: String) -> String:
	if data is Dictionary:
		var error: Variant = data.get("error", "")
		if str(error).to_lower() == "banned":
			var banned_message := "Esta cuenta está suspendida."
			var reason := str(data.get("reason", "")).strip_edges()
			if not reason.is_empty(): banned_message += " Motivo: " + reason
			var until := str(data.get("bannedUntil", "")).strip_edges()
			if until.is_empty() or until == "null":
				banned_message += " La suspensión no tiene fecha de finalización."
			else:
				var timestamp := int(Time.get_unix_time_from_datetime_string(until))
				if timestamp > 0:
					var date := Time.get_datetime_dict_from_unix_time(timestamp)
					banned_message += " Finaliza el %02d/%02d/%04d a las %02d:%02d UTC." % [date.day, date.month, date.year, date.hour, date.minute]
			return banned_message
		if error is Dictionary and error.get("issues") is Array:
			var messages: Array[String] = []
			for issue in error.get("issues", []):
				if issue is Dictionary:
					messages.append(str(issue.get("message", "")))
			if not messages.is_empty():
				return ", ".join(messages)
		if not error is Dictionary and not str(error).is_empty():
			return str(error)
		if not str(data.get("message", "")).is_empty():
			return str(data.get("message"))
	return fallback
