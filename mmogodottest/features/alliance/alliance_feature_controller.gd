extends Node

signal panel_mounted(panel: PanelContainer)
signal panel_closed
signal mutation_completed(message: String)

const ALLIANCE_PANEL_SCENE := preload("res://features/alliance/ui/alliance_panel.tscn")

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
	if not is_instance_valid(_modal_layer) or _city_id.is_empty() or _world_id.is_empty():
		return null
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = ALLIANCE_PANEL_SCENE.instantiate() as PanelContainer
	if _panel == null:
		return null
	var short_screen := _screen_size.y < 500.0
	var compact := _screen_size.x < 760.0 or short_screen
	_panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.12)
	_panel.anchor_top = 0.025 if short_screen else 0.15
	_panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.88)
	_panel.anchor_bottom = 0.975 if short_screen else 0.88
	_panel.connect("closed", _on_panel_closed)
	_panel.connect("create_requested", create_alliance)
	_panel.connect("join_requested", join_alliance)
	_panel.connect("update_requested", update_alliance)
	_panel.connect("leave_requested", leave_alliance)
	_panel.connect("disband_requested", disband_alliance)
	_panel.connect("kick_requested", kick_member)
	_panel.connect("role_requested", update_member_role)
	_panel.connect("transfer_requested", transfer_leadership)
	_panel.connect("peace_requested", propose_peace)
	_panel.connect("break_treaty_requested", break_treaty)
	_panel.connect("contribute_requested", contribute_objective)
	_modal_layer.add_child(_panel)
	_panel.call("configure", _snapshot, _world_id, _clock_offset_seconds)
	panel_mounted.emit(_panel)
	_request("alliance_load:" + _panel_id(), "/alliances/me?worldId=" + _world_id)
	return _panel


func get_panel() -> PanelContainer:
	return _panel


func discard_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


func create_alliance(payload: Dictionary) -> void:
	_action("create", "/alliances?worldId=" + _world_id, HTTPClient.METHOD_POST, payload)


func join_alliance(alliance_id: String) -> void:
	if not alliance_id.is_empty():
		_action("join", "/alliances/" + alliance_id + "/join?worldId=" + _world_id)


func update_alliance(payload: Dictionary) -> void:
	_action("update", "/alliances/me?worldId=" + _world_id, HTTPClient.METHOD_PATCH, payload)


func leave_alliance() -> void:
	_action("leave", "/alliances/me/leave?worldId=" + _world_id)


func disband_alliance() -> void:
	_action("disband", "/alliances/me/disband?worldId=" + _world_id)


func kick_member(member_id: String) -> void:
	_action("kick", "/alliances/members/" + member_id + "/kick?worldId=" + _world_id)


func update_member_role(member_id: String, role: String) -> void:
	_action("role", "/alliances/members/" + member_id + "/role?worldId=" + _world_id, HTTPClient.METHOD_PATCH, {"role": role})


func transfer_leadership(member_id: String) -> void:
	_action("transfer", "/alliances/members/" + member_id + "/transfer?worldId=" + _world_id)


func propose_peace(payload: Dictionary) -> void:
	_action("peace", "/alliances/diplomacy/peace?worldId=" + _world_id, HTTPClient.METHOD_POST, payload)


func break_treaty(treaty_id: String) -> void:
	_action("break_treaty", "/alliances/diplomacy/" + treaty_id + "/break?worldId=" + _world_id)


func contribute_objective(objective_id: String, payload: Dictionary) -> void:
	_action("contribute", "/alliances/objectives/" + objective_id + "/contribute?worldId=" + _world_id, HTTPClient.METHOD_POST, payload)


func _action(kind: String, path: String, method: int = HTTPClient.METHOD_POST, payload: Variant = null) -> void:
	if not _panel_is_current() or _world_id.is_empty():
		return
	_request("alliance_action:" + _panel_id() + ":" + kind, path, method, payload)


func _request(action: String, path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null) -> void:
	var request_id := EtheriaAPI.request_json(path, method, payload)
	_request_actions[request_id] = action


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.is_empty() or not _panel_is_current():
		return
	if action.begins_with("alliance_load:"):
		if int(action.trim_prefix("alliance_load:")) != _panel.get_instance_id():
			return
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudo cargar el estado de la alianza."))
		else:
			_panel.call("set_dashboard", data)
		return
	if action.begins_with("alliance_action:"):
		var parts := action.split(":")
		if parts.size() < 3 or int(parts[1]) != _panel.get_instance_id():
			return
		if _request_failed(result, status_code):
			_set_error(_format_error(data, "No se pudo completar la acción de alianza."))
		else:
			mutation_completed.emit(_success_message(parts[2]))


func _success_message(action_name: String) -> String:
	match action_name:
		"create": return "Alianza creada."
		"join": return "Te uniste a la alianza."
		"update": return "Presentación de alianza guardada."
		"leave": return "Abandonaste la alianza."
		"disband": return "Alianza disuelta."
		"kick": return "Integrante expulsado."
		"role": return "Rol actualizado."
		"transfer": return "Liderazgo transferido."
		"peace": return "Propuesta o tratado de paz actualizado."
		"break_treaty": return "Tratado roto; el servidor aplicó sus efectos."
		"contribute": return "Contribución enviada al objetivo."
		_: return "Acción de alianza completada."


func _on_panel_closed() -> void:
	_panel = null
	panel_closed.emit()


func _panel_id() -> String:
	return str(_panel.get_instance_id()) if _panel_is_current() else "0"


func _panel_is_current() -> bool:
	return is_instance_valid(_panel) and not _panel.is_queued_for_deletion() and _panel.is_inside_tree() and is_instance_valid(_modal_layer) and _panel.get_parent() == _modal_layer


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
