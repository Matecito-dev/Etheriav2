extends Node

signal panel_mounted(panel: PanelContainer)
signal panel_closed
signal mutation_completed(message: String, section: String)

const OPERATIONS_PANEL_SCENE := preload("res://features/combat/ui/operations_panel.tscn")

var _modal_layer: Control
var _screen_size := Vector2.ZERO
var _snapshot: Dictionary = {}
var _player_id := ""
var _world_id := ""
var _city_id := ""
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
	_player_id = str(context.get("player_id", ""))
	_world_id = str(context.get("world_id", ""))
	_city_id = str(context.get("city_id", ""))
	_error_formatter = context.get("error_formatter", Callable())
	if not is_instance_valid(_modal_layer) or _city_id.is_empty():
		return null
	discard_panel()
	_panel = OPERATIONS_PANEL_SCENE.instantiate() as PanelContainer
	if _panel == null:
		return null
	var short_screen := _screen_size.y < 500.0
	var compact := _screen_size.x < 760.0 or short_screen
	_panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.14)
	_panel.anchor_top = 0.025 if short_screen else 0.17
	_panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.86)
	_panel.anchor_bottom = 0.975 if short_screen else 0.88
	_panel.connect("closed", _on_panel_closed)
	_panel.connect("load_requested", load_section)
	_panel.connect("operation_requested", send_city_operation)
	_panel.connect("rally_join_requested", join_rally)
	_panel.connect("rally_cancel_requested", cancel_rally)
	_modal_layer.add_child(_panel)
	_panel.call("configure", _snapshot, _player_id, str(context.get("initial_section", "attack")))
	panel_mounted.emit(_panel)
	return _panel


func get_panel() -> PanelContainer:
	return _panel


func discard_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


func load_section(section: String) -> void:
	if not _panel_is_current() or _city_id.is_empty():
		return
	var panel_id := _panel_id()
	var city_query := "?worldId=" + _world_id.uri_encode() + "&cityId=" + _city_id.uri_encode()
	if section == "scout" or section == "rally":
		_request("operations_targets:" + panel_id, "/city/world-map" + city_query)
	else:
		_request("operations_cities:" + panel_id, "/city/list/all" + city_query)
	if section == "rally":
		_request("operations_rallies:" + panel_id, "/rally/active?cityId=" + _city_id.uri_encode())
	elif section == "espionage":
		_request("operations_missions:" + panel_id, "/espionage/missions?cityId=" + _city_id.uri_encode())


func send_city_operation(operation: String, payload: Dictionary) -> void:
	if not _panel_is_current() or _city_id.is_empty():
		return
	var panel_id := _panel_id()
	match operation:
		"attack":
			_request("operation_attack:" + panel_id, "/city/" + _city_id.uri_encode() + "/attack", HTTPClient.METHOD_POST, payload)
		"scout":
			_request("operation_scout:" + panel_id, "/world/scout", HTTPClient.METHOD_POST, payload)
		"espionage":
			_request("operation_espionage:" + panel_id, "/espionage/send", HTTPClient.METHOD_POST, payload)
		"rally_create":
			_request("operation_rally_create:" + panel_id, "/rally", HTTPClient.METHOD_POST, payload)


func join_rally(rally_id: String, units: Array) -> void:
	if not _panel_is_current() or rally_id.is_empty() or _city_id.is_empty():
		return
	_request("operation_rally_join:" + _panel_id() + ":" + rally_id, "/rally/" + rally_id.uri_encode() + "/join", HTTPClient.METHOD_POST, {"cityId": _city_id, "units": units})


func cancel_rally(rally_id: String) -> void:
	if not _panel_is_current() or rally_id.is_empty() or _city_id.is_empty():
		return
	var path := "/rally/" + rally_id.uri_encode() + "/cancel?worldId=" + _world_id.uri_encode()
	_request("operation_rally_cancel:" + _panel_id() + ":" + rally_id, path, HTTPClient.METHOD_POST, {})


func _request(action: String, path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null) -> void:
	var request_id := EtheriaAPI.request_json(path, method, payload)
	_request_actions[request_id] = action


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.is_empty() or not _panel_is_current():
		return
	if action.begins_with("operations_targets:") or action.begins_with("operations_cities:") or action.begins_with("operations_rallies:") or action.begins_with("operations_missions:"):
		if not _action_matches_panel(action):
			return
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudieron cargar los objetivos o las operaciones."))
		elif action.begins_with("operations_targets:"):
			_panel.call("set_cities", data)
			_panel.call("set_camps", data)
		elif action.begins_with("operations_cities:"):
			_panel.call("set_cities", data)
		elif action.begins_with("operations_rallies:"):
			_panel.call("set_rallies", data)
		else:
			_panel.call("set_missions", data)
		return
	if action.begins_with("operation_attack:") or action.begins_with("operation_scout:") or action.begins_with("operation_espionage:"):
		if not _action_matches_panel(action):
			return
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "La operación fue rechazada por el servidor."))
			return
		var travel_seconds := int(data.get("travelTime", data.get("travelTimeSeconds", 0)))
		var message := ""
		var section := "attack"
		if action.begins_with("operation_attack:"):
			message = "Ataque enviado · llega en %s." % _format_duration(travel_seconds)
		elif action.begins_with("operation_scout:"):
			message = "Reconocimiento resuelto. El informe quedó en Alertas e informes."
			section = "scout"
		else:
			message = "Espía enviado · llega en %s." % _format_duration(int(data.get("travelSeconds", 0)))
			section = "espionage"
		mutation_completed.emit(message, section)
		return
	if action.begins_with("operation_rally_create:") or action.begins_with("operation_rally_join:") or action.begins_with("operation_rally_cancel:"):
		if not _action_matches_panel(action):
			return
		if _request_failed(result, status_code):
			_set_error(_format_error(data, "No se pudo actualizar el rally."))
		else:
			_panel.call("set_notice", "Rally actualizado por el servidor.")
			load_section("rally")


func _on_panel_closed() -> void:
	_panel = null
	panel_closed.emit()


func _panel_id() -> String:
	return str(_panel.get_instance_id()) if _panel_is_current() else "0"


func _panel_is_current() -> bool:
	return is_instance_valid(_panel) and not _panel.is_queued_for_deletion() and _panel.is_inside_tree() and is_instance_valid(_modal_layer) and _panel.get_parent() == _modal_layer


func _action_matches_panel(action: String) -> bool:
	var panel_id := int(action.get_slice(":", 1))
	return _panel_is_current() and _panel.get_instance_id() == panel_id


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


func _format_duration(seconds: int) -> String:
	var total := maxi(0, seconds)
	if total < 60:
		return str(total) + " s"
	if total < 3600:
		return str(total / 60) + " min"
	return str(total / 3600) + " h " + str((total % 3600) / 60) + " min"
