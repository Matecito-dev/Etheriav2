extends Node

signal city_refresh_requested(notice: String, reopen_target: String)
signal action_error(message: String, show_in_panel: bool)
signal notice_requested(message: String)

var _city_id := ""
var _error_formatter: Callable
var _request_actions: Dictionary = {}


func _ready() -> void:
	if not EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.connect(_on_api_completed)


func _exit_tree() -> void:
	if EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.disconnect(_on_api_completed)


func configure(city_id: String, error_formatter: Callable = Callable()) -> void:
	if _city_id != city_id:
		_request_actions.clear()
	_city_id = city_id
	_error_formatter = error_formatter


func upgrade_building(building_id: String) -> void:
	if _city_id.is_empty() or building_id.is_empty():
		action_error.emit("El servidor no devolvió el identificador de este edificio.", true)
		return
	_send("upgrade", "/city/%s/buildings/%s/upgrade" % [_city_id.uri_encode(), building_id.uri_encode()], HTTPClient.METHOD_POST, null, "", true)


func create_building(building_type: String, position_x: int, position_y: int) -> void:
	if _city_id.is_empty() or building_type.is_empty() or position_x < 0 or position_x > 24 or position_y < 0 or position_y > 24:
		action_error.emit("Seleccioná un edificio y una posición válida.", false)
		return
	_send("build_create", "/city/%s/build" % _city_id.uri_encode(), HTTPClient.METHOD_POST, {"type": building_type, "positionX": position_x, "positionY": position_y}, "city")


func request_training(unit_type: String, count: int, reopen_after_refresh: bool) -> void:
	if _city_id.is_empty():
		action_error.emit("No hay una ciudad activa para entrenar unidades.", false)
		return
	if unit_type.is_empty() or count < 1 or count > 1000:
		action_error.emit("La cantidad debe estar entre 1 y 1000.", false)
		return
	notice_requested.emit("Solicitando %d · %s al servidor…" % [count, unit_type.replace("_", " ").capitalize()])
	_send("train", "/city/%s/train" % _city_id.uri_encode(), HTTPClient.METHOD_POST, {"unitType": unit_type, "count": count}, "recruit" if reopen_after_refresh else "")


func start_research(tech_id: String) -> void:
	if _city_id.is_empty() or tech_id.is_empty():
		action_error.emit("Falta la ciudad o la tecnología activa.", true)
		return
	_send("research", "/city/%s/research" % _city_id.uri_encode(), HTTPClient.METHOD_POST, {"techId": tech_id}, "research", true)


func cancel_queue(kind: String, queue_id: String, reopen_target: String) -> void:
	if _city_id.is_empty() or queue_id.is_empty():
		action_error.emit("Falta la ciudad o la cola que querés cancelar.", false)
		return
	var resource := ""
	match kind:
		"build": resource = "build-queues"
		"training": resource = "training-queues"
		"research": resource = "research-queues"
		_:
			action_error.emit("El tipo de cola no es válido.", false)
			return
	_send("cancel_%s" % kind, "/city/%s/%s/%s/cancel" % [_city_id.uri_encode(), resource, queue_id.uri_encode()], HTTPClient.METHOD_POST, null, reopen_target)


func _send(kind: String, path: String, method: int, payload: Variant, reopen_target: String, show_error_in_panel: bool = false) -> void:
	var request_id := EtheriaAPI.request_json(path, method, payload)
	_request_actions[request_id] = {
		"kind": kind,
		"reopen_target": reopen_target,
		"show_error_in_panel": show_error_in_panel
	}


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	if not _request_actions.has(request_id):
		return
	var request: Dictionary = _request_actions[request_id]
	_request_actions.erase(request_id)
	var kind := str(request.get("kind", ""))
	var ok := result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300
	if not ok:
		var fallback := "No se pudo completar la acción de ciudad."
		match kind:
			"upgrade": fallback = "No se pudo mejorar este edificio."
			"build_create": fallback = "No se pudo construir el edificio."
			"train": fallback = "No se pudo iniciar el entrenamiento."
			"research": fallback = "No se pudo iniciar la investigación."
			_: fallback = "No se pudo cancelar la cola."
		var message := str(_error_formatter.call(data, fallback)) if _error_formatter.is_valid() else fallback
		action_error.emit(message, bool(request.get("show_error_in_panel", false)))
		return
	var notice := ""
	match kind:
		"upgrade": notice = "Mejora enviada a la cola del servidor. Actualizando ciudad…"
		"build_create": notice = "Edificio construido. Actualizando la ciudad…"
		"train": notice = "Entrenamiento iniciado. Ciudad sincronizada."
		"research": notice = "Investigación enviada a la cola del servidor."
		_: notice = "Cola cancelada por el servidor. Sincronizando ciudad…"
	city_refresh_requested.emit(notice, str(request.get("reopen_target", "")))
