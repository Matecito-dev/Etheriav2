extends Node

signal panel_mounted(panel: PanelContainer)
signal panel_closed
signal unread_state_changed

const ALERTS_PANEL_SCENE := preload("res://features/notifications/ui/alerts_panel.tscn")

var _modal_layer: Control
var _screen_size := Vector2.ZERO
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
	_city_id = str(context.get("city_id", ""))
	_error_formatter = context.get("error_formatter", Callable())
	if not is_instance_valid(_modal_layer):
		return null
	discard_panel()
	_panel = ALERTS_PANEL_SCENE.instantiate() as PanelContainer
	if _panel == null:
		return null
	var short_screen := _screen_size.y < 500.0
	var compact := _screen_size.x < 760.0 or short_screen
	_panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.16)
	_panel.anchor_top = 0.025 if short_screen else 0.18
	_panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.84)
	_panel.anchor_bottom = 0.975 if short_screen else 0.88
	_panel.connect("closed", _on_panel_closed)
	_panel.connect("notifications_refresh_requested", load_notifications)
	_panel.connect("reports_refresh_requested", load_reports)
	_panel.connect("barbarian_alerts_refresh_requested", load_barbarian_alerts)
	_panel.connect("winter_refresh_requested", load_winter_pressure)
	_panel.connect("notification_read_requested", mark_notification_read)
	_panel.connect("notifications_read_all_requested", mark_all_notifications_read)
	_panel.connect("report_read_requested", mark_report_read)
	_panel.connect("barbarian_alert_read_requested", mark_barbarian_alert_read)
	_modal_layer.add_child(_panel)
	_panel.call("configure", str(context.get("initial_mode", "notifications")))
	panel_mounted.emit(_panel)
	_panel.call_deferred("refresh_current_mode")
	return _panel


func get_panel() -> PanelContainer:
	return _panel


func discard_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


func load_notifications() -> void:
	_request_panel("alerts_notifications:", "/notifications")


func load_reports() -> void:
	_request_panel("alerts_reports:", "/reports")


func load_barbarian_alerts() -> void:
	if not _city_id.is_empty():
		_request_panel("alerts_barbarians:", "/world/barbarian-alerts/" + _city_id.uri_encode())


func load_winter_pressure() -> void:
	if not _city_id.is_empty():
		_request_panel("alerts_winter:", "/world/winter-pressure/" + _city_id.uri_encode())


func mark_notification_read(notification_id: String) -> void:
	if _panel_is_current() and not notification_id.is_empty():
		_request("alerts_notification_read:" + _panel_id() + ":" + notification_id, "/notifications/" + notification_id.uri_encode() + "/read", HTTPClient.METHOD_POST)


func mark_all_notifications_read() -> void:
	if _panel_is_current():
		_request("alerts_notifications_read_all:" + _panel_id(), "/notifications/read-all", HTTPClient.METHOD_POST)


func mark_report_read(report_id: String) -> void:
	if _panel_is_current() and not report_id.is_empty():
		_request("alerts_report_read:" + _panel_id() + ":" + report_id, "/reports/" + report_id.uri_encode() + "/read", HTTPClient.METHOD_POST)


func mark_barbarian_alert_read(alert_id: String) -> void:
	if _panel_is_current() and not alert_id.is_empty():
		_request("alerts_barbarian_read:" + _panel_id() + ":" + alert_id, "/world/barbarian-alerts/" + alert_id.uri_encode() + "/read", HTTPClient.METHOD_POST)


func _request_panel(prefix: String, path: String) -> void:
	if _panel_is_current():
		_request(prefix + _panel_id(), path)


func _request(action: String, path: String, method: int = HTTPClient.METHOD_GET) -> void:
	_request_actions[EtheriaAPI.request_json(path, method)] = action


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.is_empty() or not _panel_is_current() or not _action_matches_panel(action):
		return
	if action.begins_with("alerts_notifications:") or action.begins_with("alerts_reports:") or action.begins_with("alerts_barbarians:") or action.begins_with("alerts_winter:"):
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudieron cargar las noticias y la presión estacional."))
		elif action.begins_with("alerts_notifications:"):
			_panel.call("set_notifications", data)
		elif action.begins_with("alerts_reports:"):
			_panel.call("set_reports", data)
		elif action.begins_with("alerts_barbarians:"):
			_panel.call("set_barbarian_alerts", data)
		else:
			_panel.call("set_winter_pressure", data)
		return
	if action.begins_with("alerts_notification_read:") or action.begins_with("alerts_notifications_read_all:") or action.begins_with("alerts_report_read:") or action.begins_with("alerts_barbarian_read:"):
		if _request_failed(result, status_code):
			_set_error(_format_error(data, "No se pudo actualizar el estado de lectura."))
			return
		_panel.call("set_notice", "Estado de lectura actualizado.")
		unread_state_changed.emit()
		_refresh_current_mode()


func _refresh_current_mode() -> void:
	if not _panel_is_current():
		return
	match str(_panel.call("current_mode")):
		"reports": load_reports()
		"barbarians": load_barbarian_alerts()
		"winter": load_winter_pressure()
		_: load_notifications()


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
