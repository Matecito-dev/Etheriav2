extends Node

signal panel_mounted(panel: PanelContainer)
signal panel_closed
signal reward_claimed(message: String, section: String)

const PROGRESSION_PANEL_SCENE := preload("res://features/quests/ui/progression_panel.tscn")
const TUTORIAL_PANEL_SCENE := preload("res://features/quests/ui/tutorial_panel.tscn")

var _modal_layer: Control
var _screen_size := Vector2.ZERO
var _city_id := ""
var _clock_offset_seconds := 0.0
var _error_formatter: Callable
var _panel: PanelContainer
var _panel_kind := ""
var _request_actions: Dictionary = {}
var _map_open_event_pending := false
var _map_open_event_recorded := false
var _map_open_event_generation := 0


func _ready() -> void:
	if not EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.connect(_on_api_completed)


func _exit_tree() -> void:
	if EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.disconnect(_on_api_completed)


func open_progression(context: Dictionary) -> PanelContainer:
	_capture_context(context)
	if not is_instance_valid(_modal_layer) or _city_id.is_empty():
		return null
	_panel = PROGRESSION_PANEL_SCENE.instantiate() as PanelContainer
	_panel_kind = "progression"
	if _panel == null:
		return null
	var short_screen := _screen_size.y < 500.0
	var compact := _screen_size.x < 760.0 or short_screen
	_panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.16)
	_panel.anchor_top = 0.025 if short_screen else 0.18
	_panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.84)
	_panel.anchor_bottom = 0.975 if short_screen else 0.88
	_panel.connect("closed", _on_panel_closed)
	_panel.connect("load_requested", load_section)
	_panel.connect("claim_requested", claim_reward)
	_modal_layer.add_child(_panel)
	_panel.call("configure", str(context.get("initial_section", "quests")), _clock_offset_seconds)
	panel_mounted.emit(_panel)
	return _panel


func open_tutorial(context: Dictionary) -> PanelContainer:
	_capture_context(context)
	if not is_instance_valid(_modal_layer):
		return null
	_panel = TUTORIAL_PANEL_SCENE.instantiate() as PanelContainer
	_panel_kind = "tutorial"
	if _panel == null:
		return null
	_panel.anchor_left = 0.2
	_panel.anchor_top = 0.2
	_panel.anchor_right = 0.8
	_panel.anchor_bottom = 0.8
	_panel.connect("closed", _on_panel_closed)
	_panel.connect("step_refresh_requested", load_tutorial_step)
	_panel.connect("advance_requested", advance_tutorial)
	_panel.connect("complete_requested", complete_tutorial)
	_modal_layer.add_child(_panel)
	_panel.call("configure")
	panel_mounted.emit(_panel)
	return _panel


func get_panel() -> PanelContainer:
	return _panel


func discard_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null
	_panel_kind = ""


func load_section(section: String) -> void:
	if not _panel_is_current() or _panel_kind != "progression":
		return
	var city_query := "?cityId=" + _city_id.uri_encode()
	var path := "/quests" + city_query
	match section:
		"daily": path = "/daily-quests" + city_query
		"achievements": path = "/achievements"
	_request("progression_load:" + _panel_id() + ":" + section, path)


func claim_reward(section: String, quest_id: String) -> void:
	if not _panel_is_current() or _panel_kind != "progression" or quest_id.is_empty():
		return
	var route := "/daily-quests/" + quest_id.uri_encode() + "/claim" if section == "daily" else "/quests/" + quest_id.uri_encode() + "/claim"
	_request("progression_claim:" + _panel_id() + ":" + section + ":" + quest_id, route, HTTPClient.METHOD_POST)


func load_tutorial_step() -> void:
	_request_tutorial("tutorial_step:", "/tutorial/step", HTTPClient.METHOD_GET)


func advance_tutorial() -> void:
	_request_tutorial("tutorial_advance:", "/tutorial/advance", HTTPClient.METHOD_POST)


func complete_tutorial() -> void:
	_request_tutorial("tutorial_complete:", "/tutorial/complete", HTTPClient.METHOD_POST)


func record_map_open(city_id: String) -> void:
	if city_id.is_empty() or _map_open_event_pending or _map_open_event_recorded:
		return
	_map_open_event_pending = true
	var request_id := EtheriaAPI.request_json("/quests/events/open-map", HTTPClient.METHOD_POST, {"cityId": city_id})
	_request_actions[request_id] = "map_open:%d" % _map_open_event_generation


func reset_map_open_tracking() -> void:
	_map_open_event_generation += 1
	_map_open_event_pending = false
	_map_open_event_recorded = false


func _request_tutorial(prefix: String, path: String, method: int) -> void:
	if _panel_is_current() and _panel_kind == "tutorial":
		_request(prefix + _panel_id(), path, method, {} if method != HTTPClient.METHOD_GET else null)


func _request(action: String, path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null) -> void:
	_request_actions[EtheriaAPI.request_json(path, method, payload)] = action


func _capture_context(context: Dictionary) -> void:
	_modal_layer = context.get("modal_layer") as Control
	_screen_size = context.get("screen_size", Vector2.ZERO)
	_city_id = str(context.get("city_id", ""))
	_clock_offset_seconds = float(context.get("clock_offset_seconds", 0.0))
	_error_formatter = context.get("error_formatter", Callable())
	discard_panel()


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.begins_with("map_open:"):
		if int(action.get_slice(":", 1)) == _map_open_event_generation:
			_map_open_event_pending = false
			_map_open_event_recorded = not _request_failed(result, status_code)
		return
	if action.is_empty() or not _panel_is_current() or not _action_matches_panel(action):
		return
	if action.begins_with("progression_load:"):
		var section := action.get_slice(":", 2)
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudo cargar el progreso."))
		else:
			match section:
				"quests": _panel.call("set_quests", data)
				"daily": _panel.call("set_daily_quests", data)
				"achievements": _panel.call("set_achievements", data)
		return
	if action.begins_with("progression_claim:"):
		if _request_failed(result, status_code):
			_set_error(_format_error(data, "No se pudo reclamar la recompensa."))
		else:
			reward_claimed.emit("Recompensa reclamada. Sincronizando recursos…", action.get_slice(":", 2))
		return
	if action.begins_with("tutorial_step:") or action.begins_with("tutorial_advance:") or action.begins_with("tutorial_complete:"):
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudo sincronizar el tutorial."))
		else:
			_panel.call("set_step", data)


func _on_panel_closed() -> void:
	_panel = null
	_panel_kind = ""
	panel_closed.emit()


func _panel_id() -> String:
	return str(_panel.get_instance_id()) if _panel_is_current() else "0"


func _panel_is_current() -> bool:
	return is_instance_valid(_panel) and not _panel.is_queued_for_deletion() and _panel.is_inside_tree() and is_instance_valid(_modal_layer) and _panel.get_parent() == _modal_layer


func _action_matches_panel(action: String) -> bool:
	return action.get_slice(":", 1).is_valid_int() and int(action.get_slice(":", 1)) == _panel.get_instance_id()


func _request_failed(result: int, status_code: int) -> bool:
	return result != HTTPRequest.RESULT_SUCCESS or status_code < 200 or status_code >= 300


func _format_error(data: Variant, fallback: String) -> String:
	if _error_formatter.is_valid():
		return str(_error_formatter.call(data, fallback))
	if data is Dictionary and not str(data.get("error", "")).is_empty():
		return str(data.get("error"))
	return fallback


func _set_error(message: String) -> void:
	if _panel_is_current():
		_panel.call("set_error", message)
