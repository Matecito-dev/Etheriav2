extends Node

signal panel_mounted(panel: PanelContainer)
signal panel_closed

const RANKINGS_PANEL_SCENE := preload("res://features/profile/ui/rankings_panel.tscn")
const PUBLIC_PROFILE_PANEL_SCENE := preload("res://features/profile/ui/player_profile_panel.tscn")

var _modal_layer: Control
var _screen_size := Vector2.ZERO
var _snapshot: Dictionary = {}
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


func open_rankings(context: Dictionary) -> PanelContainer:
	_capture_context(context)
	if not _can_open():
		return null
	_panel = RANKINGS_PANEL_SCENE.instantiate() as PanelContainer
	if _panel == null:
		return null
	_apply_layout(_panel, false)
	_panel.connect("closed", _on_panel_closed)
	_panel.connect("rankings_refresh_requested", load_rankings)
	_panel.connect("profile_requested", open_public_profile)
	_modal_layer.add_child(_panel)
	_panel.call("configure", _snapshot, _world_id)
	panel_mounted.emit(_panel)
	return _panel


func open_public_profile(city_id: String) -> PanelContainer:
	if not _can_open() or city_id.is_empty():
		return null
	discard_panel()
	_panel = PUBLIC_PROFILE_PANEL_SCENE.instantiate() as PanelContainer
	if _panel == null:
		return null
	_apply_layout(_panel, true)
	_panel.connect("closed", _on_panel_closed)
	_modal_layer.add_child(_panel)
	_panel.call("configure", city_id)
	panel_mounted.emit(_panel)
	_request("public_profile:" + _panel_id(), "/city/" + city_id.uri_encode() + "/public")
	return _panel


func get_panel() -> PanelContainer:
	return _panel


func discard_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


func load_rankings(category: String) -> void:
	if not _panel_is_current() or not _panel.has_method("set_rankings"):
		return
	var world_query := ""
	if not _world_id.is_empty():
		world_query = "&worldId=" + _world_id.uri_encode()
	else:
		world_query = "&cityId=" + _city_id.uri_encode()
	var encoded_category := category.uri_encode()
	var panel_id := _panel_id()
	_request("rankings_list:" + panel_id + ":" + category, "/rankings?category=" + encoded_category + "&limit=50" + world_query)
	_request("rankings_me:" + panel_id + ":" + category, "/rankings/my-rank?category=" + encoded_category + world_query)


func _capture_context(context: Dictionary) -> void:
	_modal_layer = context.get("modal_layer") as Control
	_screen_size = context.get("screen_size", Vector2.ZERO)
	_snapshot = context.get("snapshot", {}).duplicate(true)
	_world_id = str(context.get("world_id", ""))
	_city_id = str(context.get("city_id", ""))
	_error_formatter = context.get("error_formatter", Callable())
	discard_panel()


func _can_open() -> bool:
	return is_instance_valid(_modal_layer)


func _apply_layout(panel: PanelContainer, profile_view: bool) -> void:
	var short_screen := _screen_size.y < 500.0
	var compact := _screen_size.x < 760.0 or short_screen
	if profile_view:
		panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.24)
		panel.anchor_top = 0.025 if short_screen else 0.24
		panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.76)
		panel.anchor_bottom = 0.975 if short_screen else 0.78
	else:
		panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.14)
		panel.anchor_top = 0.025 if short_screen else 0.17
		panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.86)
		panel.anchor_bottom = 0.975 if short_screen else 0.88


func _request(action: String, path: String) -> void:
	_request_actions[EtheriaAPI.request_json(path)] = action


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.is_empty() or not _panel_is_current() or not _action_matches_panel(action):
		return
	if action.begins_with("rankings_list:") or action.begins_with("rankings_me:"):
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudo cargar el ranking de este mundo."))
		elif action.begins_with("rankings_list:"):
			_panel.call("set_rankings", data)
		else:
			_panel.call("set_my_rank", data)
		return
	if action.begins_with("public_profile:"):
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudo cargar el perfil público."))
		else:
			_panel.call("set_profile", data)
		return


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
