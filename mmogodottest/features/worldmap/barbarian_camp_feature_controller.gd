extends Node

signal panel_mounted(panel: PanelContainer)
signal panel_closed
signal attack_completed(message: String)
signal scout_completed(message: String, entity: Dictionary)

const CAMP_PANEL_SCENE := preload("res://features/worldmap/ui/barbarian_camp_panel.tscn")

var _modal_layer: Control
var _screen_size := Vector2.ZERO
var _snapshot: Dictionary = {}
var _city_id := ""
var _error_formatter: Callable
var _panel: PanelContainer
var _camp_id := ""
var _camp_entity: Dictionary = {}
var _request_actions: Dictionary = {}


func _ready() -> void:
	if not EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.connect(_on_api_completed)


func _exit_tree() -> void:
	if EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.disconnect(_on_api_completed)


func open(context: Dictionary, entity: Dictionary) -> PanelContainer:
	_modal_layer = context.get("modal_layer") as Control
	_screen_size = context.get("screen_size", Vector2.ZERO)
	_snapshot = context.get("snapshot", {}).duplicate(true)
	_city_id = str(context.get("city_id", ""))
	_error_formatter = context.get("error_formatter", Callable())
	if not is_instance_valid(_modal_layer):
		return null
	discard_panel()
	_camp_entity = entity.duplicate(true)
	_camp_id = str(entity.get("id", ""))
	_panel = CAMP_PANEL_SCENE.instantiate() as PanelContainer
	if _panel == null:
		return null
	var short_screen := _screen_size.y < 500.0
	var compact := _screen_size.x < 760.0 or short_screen
	_panel.anchor_left = 0.025 if short_screen else (0.04 if compact else 0.68)
	_panel.anchor_top = 0.025 if short_screen else 0.22
	_panel.anchor_right = 0.975 if short_screen else (0.96 if compact else 0.98)
	_panel.anchor_bottom = 0.975 if short_screen else (0.84 if compact else 0.78)
	_panel.connect("closed", _on_panel_closed)
	_panel.connect("attack_requested", request_attack)
	_panel.connect("scout_requested", request_scout)
	_modal_layer.add_child(_panel)
	_panel.call("configure", _camp_entity, _snapshot)
	panel_mounted.emit(_panel)
	if _camp_id.is_empty():
		_panel.call("set_error", "El servidor no devolvió el identificador del campamento.")
	else:
		_request("camp_detail:" + _camp_id, "/world/barbarians/" + _camp_id.uri_encode())
	return _panel


func get_panel() -> PanelContainer:
	return _panel


func discard_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null
	_camp_id = ""
	_camp_entity.clear()


func request_attack(camp_id: String, units: Array) -> void:
	if not _panel_is_current() or camp_id.is_empty() or _city_id.is_empty():
		if _panel_is_current():
			_panel.call("set_error", "Falta la ciudad o el campamento activo.")
		return
	_panel.call("set_notice", "Enviando marcha al servidor…")
	_request("attack_camp:" + camp_id, "/world/barbarians/" + camp_id.uri_encode() + "/attack", HTTPClient.METHOD_POST, {"cityId": _city_id, "units": units})


func request_scout(camp_id: String) -> void:
	if not _panel_is_current() or camp_id.is_empty() or _city_id.is_empty():
		if _panel_is_current():
			_panel.call("set_error", "Falta la ciudad o el campamento activo.")
		return
	_panel.call("set_notice", "Enviando al espía; esta misión consume una unidad…")
	_request("scout_camp:" + _panel_id() + ":" + camp_id, "/world/scout", HTTPClient.METHOD_POST, {"cityId": _city_id, "targetType": "BARBARIAN_CAMP", "targetId": camp_id})


func _request(action: String, path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null) -> void:
	_request_actions[EtheriaAPI.request_json(path, method, payload)] = action


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.is_empty() or not _panel_is_current():
		return
	if action.begins_with("camp_detail:"):
		if action.trim_prefix("camp_detail:") != _camp_id:
			return
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudo cargar el ejército del campamento."))
		else:
			_panel.call("set_camp_detail", data)
		return
	if action.begins_with("attack_camp:"):
		if action.trim_prefix("attack_camp:") != _camp_id:
			return
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudo enviar la marcha."))
			return
		var seconds := int(data.get("travelTime", 0))
		var arrival := str(data.get("arrivesAt", ""))
		var message := "Marcha enviada · llega en %s%s" % [_format_duration(seconds), " · " + arrival if not arrival.is_empty() else ""]
		attack_completed.emit(message)
		return
	if action.begins_with("scout_camp:"):
		if not _action_matches_panel(action) or action.get_slice(":", 2) != _camp_id:
			return
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudo reconocer el campamento."))
			return
		var report: Dictionary = data.get("report", {}) if data.get("report", {}) is Dictionary else {}
		var message := str(report.get("summary", "Reconocimiento completado; el espía se consumió."))
		scout_completed.emit(message, _camp_entity.duplicate(true))


func _on_panel_closed() -> void:
	_panel = null
	_camp_id = ""
	_camp_entity.clear()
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


func _format_duration(seconds: int) -> String:
	var total := maxi(0, seconds)
	if total < 60:
		return str(total) + " s"
	if total < 3600:
		return str(total / 60) + " min"
	return str(total / 3600) + " h " + str((total % 3600) / 60) + " min"
