extends Node

signal panel_mounted(panel: PanelContainer)
signal panel_closed
signal player_heraldry_saved(config: Dictionary)

const PLAYER_HERALDRY_PANEL_SCENE := preload("res://features/heraldry/ui/player_heraldry_panel.tscn")

var _modal_layer: Control
var _screen_size := Vector2.ZERO
var _user_id := ""
var _error_formatter: Callable
var _panel: PanelContainer
var _request_actions: Dictionary = {}


func _ready() -> void:
	if not EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.connect(_on_api_completed)


func _exit_tree() -> void:
	if EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.disconnect(_on_api_completed)


func open_player_editor(context: Dictionary, heraldry: Variant, user_id: String) -> PanelContainer:
	_modal_layer = context.get("modal_layer") as Control
	_screen_size = context.get("screen_size", Vector2.ZERO)
	_error_formatter = context.get("error_formatter", Callable())
	_user_id = user_id
	discard_panel()
	if not is_instance_valid(_modal_layer) or _user_id.is_empty():
		return null
	_panel = PLAYER_HERALDRY_PANEL_SCENE.instantiate() as PanelContainer
	if _panel == null:
		return null
	var short_screen := _screen_size.y < 500.0
	var compact := _screen_size.x < 760.0 or short_screen
	_panel.anchor_left = 0.025 if short_screen else (0.04 if compact else 0.20)
	_panel.anchor_top = 0.025 if short_screen else 0.10
	_panel.anchor_right = 0.975 if short_screen else (0.96 if compact else 0.80)
	_panel.anchor_bottom = 0.975 if short_screen else 0.90
	_panel.connect("closed", _on_panel_closed)
	_panel.connect("save_requested", save_player_heraldry)
	_modal_layer.add_child(_panel)
	_panel.call("configure", heraldry, _user_id)
	panel_mounted.emit(_panel)
	return _panel


func save_player_heraldry(config: Dictionary) -> void:
	if not _panel_is_current() or _user_id.is_empty():
		_set_error("Iniciá sesión para guardar tu escudo.")
		return
	if _panel.has_method("set_saving"):
		_panel.call("set_saving", true)
	var request_id := EtheriaAPI.request_json("/auth/heraldry", HTTPClient.METHOD_PATCH, {"heraldry": config})
	_request_actions[request_id] = "save:%s" % _panel_id()


func discard_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.is_empty() or not _panel_is_current() or not _action_matches_panel(action):
		return
	if result != HTTPRequest.RESULT_SUCCESS or status_code < 200 or status_code >= 300:
		_set_error(_format_error(data, "No se pudo guardar el escudo."))
		return
	if not data is Dictionary or not data.get("user") is Dictionary or not data.get("user", {}).get("heraldry") is Dictionary:
		_set_error("El servidor guardó la solicitud, pero no devolvió la heráldica.")
		return
	var saved_config: Dictionary = data.get("user", {}).get("heraldry", {})
	_panel.call("set_saved", saved_config)
	player_heraldry_saved.emit(saved_config.duplicate(true))


func _on_panel_closed() -> void:
	_panel = null
	panel_closed.emit()


func _panel_id() -> String:
	return str(_panel.get_instance_id()) if _panel_is_current() else "0"


func _panel_is_current() -> bool:
	return is_instance_valid(_panel) and not _panel.is_queued_for_deletion() and _panel.is_inside_tree() and is_instance_valid(_modal_layer) and _panel.get_parent() == _modal_layer


func _action_matches_panel(action: String) -> bool:
	return action.get_slice(":", 1).is_valid_int() and int(action.get_slice(":", 1)) == _panel.get_instance_id()


func _format_error(data: Variant, fallback: String) -> String:
	if _error_formatter.is_valid():
		return str(_error_formatter.call(data, fallback))
	if data is Dictionary and not str(data.get("error", "")).is_empty():
		return str(data.get("error"))
	return fallback


func _set_error(message: String) -> void:
	if _panel_is_current():
		_panel.call("set_error", message)
