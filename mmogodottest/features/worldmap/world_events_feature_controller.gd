extends Node

signal panel_mounted(panel: PanelContainer)
signal panel_closed
signal attack_completed(message: String)

const WORLD_EVENTS_PANEL_SCENE := preload("res://features/quests/ui/world_events_panel.tscn")

var _modal_layer: Control
var _screen_size := Vector2.ZERO
var _snapshot: Dictionary = {}
var _city_id := ""
var _clock_offset_seconds := 0.0
var _error_formatter: Callable
var _panel: PanelContainer
var _request_actions: Dictionary = {}


func _ready() -> void:
	if not EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.connect(_on_api_completed)


func _exit_tree() -> void:
	if EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.disconnect(_on_api_completed)


func open(context: Dictionary) -> PanelContainer:
	_modal_layer = context.get("modal_layer") as Control
	_screen_size = context.get("screen_size", Vector2.ZERO)
	_snapshot = context.get("snapshot", {}).duplicate(true)
	_city_id = str(context.get("city_id", ""))
	_clock_offset_seconds = float(context.get("clock_offset_seconds", 0.0))
	_error_formatter = context.get("error_formatter", Callable())
	if not is_instance_valid(_modal_layer) or _city_id.is_empty():
		return null
	discard_panel()
	_panel = WORLD_EVENTS_PANEL_SCENE.instantiate() as PanelContainer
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
	_panel.connect("wonder_attack_requested", attack_wonder)
	_modal_layer.add_child(_panel)
	_panel.call("configure", _snapshot, str(context.get("initial_section", "events")), _clock_offset_seconds)
	panel_mounted.emit(_panel)
	return _panel


func get_panel() -> PanelContainer:
	return _panel


func discard_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


func load_section(section: String) -> void:
	if not _panel_is_current():
		return
	var panel_id := _panel_id()
	if section == "wonder":
		_request("world_wonder:" + panel_id, "/wonder")
	else:
		_request("world_events:" + panel_id, "/events/current")


func attack_wonder(units: Array) -> void:
	if not _panel_is_current() or _city_id.is_empty():
		return
	_request("wonder_attack:" + _panel_id(), "/wonder/attack", HTTPClient.METHOD_POST, {"cityId": _city_id, "units": units})


func _request(action: String, path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null) -> void:
	_request_actions[EtheriaAPI.request_json(path, method, payload)] = action


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.is_empty() or not _panel_is_current() or not _action_matches_panel(action):
		return
	if action.begins_with("world_events:") or action.begins_with("world_wonder:"):
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudo cargar el estado del mundo."))
		elif action.begins_with("world_events:"):
			_panel.call("set_events", data)
		else:
			_panel.call("set_wonder", data)
		return
	if action.begins_with("wonder_attack:"):
		if _request_failed(result, status_code):
			_set_error(_format_error(data, "No se pudo enviar el ataque a La Maravilla."))
		else:
			attack_completed.emit("Ataque a La Maravilla enviado; la alianza y el servidor resolverán la acción.")


func _on_panel_closed() -> void:
	_panel = null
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
