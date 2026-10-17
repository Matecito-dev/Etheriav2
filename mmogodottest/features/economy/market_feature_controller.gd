extends Node

signal panel_mounted(panel: PanelContainer)
signal panel_closed
signal mutation_completed(message: String)

const MARKET_PANEL_SCENE := preload("res://features/economy/ui/market_panel.tscn")

var _modal_layer: Control
var _screen_size := Vector2.ZERO
var _snapshot: Dictionary = {}
var _world_id := ""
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
	_world_id = str(context.get("world_id", ""))
	_city_id = str(context.get("city_id", ""))
	_clock_offset_seconds = float(context.get("clock_offset_seconds", 0.0))
	_error_formatter = context.get("error_formatter", Callable())
	if not is_instance_valid(_modal_layer):
		return null
	discard_panel()
	_panel = MARKET_PANEL_SCENE.instantiate() as PanelContainer
	if _panel == null:
		return null
	var short_screen := _screen_size.y < 500.0
	var compact := _screen_size.x < 760.0 or short_screen
	_panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.16)
	_panel.anchor_top = 0.025 if short_screen else 0.19
	_panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.84)
	_panel.anchor_bottom = 0.975 if short_screen else 0.88
	_panel.connect("closed", _on_panel_closed)
	_panel.connect("create_offer_requested", create_offer)
	_panel.connect("accept_offer_requested", accept_offer)
	_panel.connect("send_caravan_requested", send_caravan)
	_modal_layer.add_child(_panel)
	_panel.call("configure", _snapshot, _clock_offset_seconds)
	panel_mounted.emit(_panel)
	var query := "?worldId=" + _world_id.uri_encode() + "&cityId=" + _city_id.uri_encode()
	_request("market_list:" + _panel_id(), "/market/offers" + query)
	_request("market_cities:" + _panel_id(), "/city/list/all" + query)
	_request("market_movements:" + _panel_id(), "/city/world/movements" + query)
	return _panel


func get_panel() -> PanelContainer:
	return _panel


func discard_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


func create_offer(payload: Dictionary) -> void:
	if _city_id.is_empty():
		_set_error("No hay una ciudad activa para publicar la oferta.")
		return
	_request("market_create", "/market/offers", HTTPClient.METHOD_POST, payload)


func accept_offer(offer_id: String) -> void:
	if offer_id.is_empty() or _city_id.is_empty():
		_set_error("Falta la oferta o la ciudad activa.")
		return
	_request("market_accept:" + offer_id, "/market/offers/" + offer_id.uri_encode() + "/accept", HTTPClient.METHOD_POST, {"cityId": _city_id})


func send_caravan(payload: Dictionary) -> void:
	if _city_id.is_empty():
		_set_caravan_error("No hay una ciudad activa para enviar la caravana.")
		return
	_request("caravan_send", "/city/" + _city_id.uri_encode() + "/trade", HTTPClient.METHOD_POST, payload)


func _request(action: String, path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null) -> void:
	_request_actions[EtheriaAPI.request_json(path, method, payload)] = action


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.is_empty():
		return
	if action.begins_with("market_list:") or action.begins_with("market_cities:") or action.begins_with("market_movements:"):
		if not _panel_is_current() or not _action_matches_panel(action):
			return
		if _request_failed(result, status_code) or not data is Dictionary:
			if action.begins_with("market_cities:"):
				_set_caravan_error(_format_error(data, "No se pudieron cargar las ciudades destino."))
			elif action.begins_with("market_list:"):
				_set_error(_format_error(data, "No se pudieron cargar las ofertas."))
		elif action.begins_with("market_list:"):
			_panel.call("set_offers", data)
		elif action.begins_with("market_cities:"):
			_panel.call("set_cities", data)
		else:
			_panel.call("set_movements", data)
		return
	if action == "market_create" or action.begins_with("market_accept:") or action == "caravan_send":
		if _request_failed(result, status_code):
			var message := "No se pudo enviar la caravana." if action == "caravan_send" else "No se pudo completar la operación de mercado."
			if action == "caravan_send":
				_set_caravan_error(_format_error(data, message))
			else:
				_set_error(_format_error(data, message))
			return
		var message := "Oferta publicada."
		if action == "caravan_send":
			var travel_seconds := int(data.get("travelTimeSeconds", 0)) if data is Dictionary else 0
			message = "Caravana enviada · viaje estimado %s." % _format_duration(travel_seconds)
		elif action.begins_with("market_accept:"):
			message = "Intercambio completado por el servidor."
		mutation_completed.emit(message)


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
	if _panel_is_current() and _panel.has_method("set_error"):
		_panel.call("set_error", message)


func _set_caravan_error(message: String) -> void:
	if _panel_is_current() and _panel.has_method("set_caravan_error"):
		_panel.call("set_caravan_error", message)


func _format_duration(seconds: int) -> String:
	var total := maxi(0, seconds)
	if total < 60:
		return str(total) + " s"
	if total < 3600:
		return str(total / 60) + " min"
	return str(total / 3600) + " h " + str((total % 3600) / 60) + " min"
