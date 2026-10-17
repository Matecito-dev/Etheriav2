extends Node

signal panel_mounted(panel: PanelContainer)
signal panel_closed
signal unread_state_changed
signal coordinate_focus_requested(world_id: String, x: float, y: float)

const SOCIAL_PANEL_SCENE := preload("res://features/chat/ui/social_panel.tscn")
const CHAT_DRAWER_SCENE := preload("res://features/chat/ui/chat_drawer.tscn")

var _modal_layer: Control
var _hud_layer: Control
var _screen_size := Vector2.ZERO
var _snapshot: Dictionary = {}
var _world_id := ""
var _city_id := ""
var _player_id := ""
var _clock_offset_seconds := 0.0
var _error_formatter: Callable
var _panel: PanelContainer
var _drawer: Control
var _request_actions: Dictionary = {}
var _drawer_requests: Dictionary = {}
var _drawer_generation := 0
var _drawer_message_request_token := 0
var _pending_chat_client_id := ""
var _pending_chat_fingerprint := ""
var _last_unread: Dictionary = {}


func _ready() -> void:
	if not EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.connect(_on_api_completed)
	if not EtheriaRealtime.connection_changed.is_connected(_on_realtime_connection_changed):
		EtheriaRealtime.connection_changed.connect(_on_realtime_connection_changed)


func _exit_tree() -> void:
	if EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.disconnect(_on_api_completed)
	if EtheriaRealtime.connection_changed.is_connected(_on_realtime_connection_changed):
		EtheriaRealtime.connection_changed.disconnect(_on_realtime_connection_changed)


func configure_chat_drawer(context: Dictionary) -> void:
	var next_hud := context.get("hud_layer") as Control
	var next_world := str(context.get("world_id", ""))
	var next_player := str(context.get("player_id", ""))
	var must_recreate := not is_instance_valid(_drawer) or _drawer.get_parent() != next_hud or _world_id != next_world or _player_id != next_player
	_update_context(context)
	if not is_instance_valid(next_hud) or _world_id.is_empty() or _player_id.is_empty():
		discard_chat_state()
		return
	if must_recreate:
		if is_instance_valid(_drawer):
			_drawer.queue_free()
		_drawer = null
		_drawer_requests.clear()
		_drawer_generation += 1
		_drawer_message_request_token += 1
		_drawer = CHAT_DRAWER_SCENE.instantiate() as Control
		if not is_instance_valid(_drawer):
			push_error("No se pudo crear el chat persistente.")
			return
		_drawer.name = "Chat social persistente"
		next_hud.add_child(_drawer)
		_connect_drawer_signals()
	_drawer.call("configure", _world_id, _player_id, false)
	_drawer.call("set_unread_counts", _last_unread)
	_drawer.call("set_connection_state", EtheriaRealtime.call("get_connection_state"))


func open_chat(context: Dictionary) -> Control:
	configure_chat_drawer(context)
	if not is_instance_valid(_drawer):
		return null
	if is_instance_valid(_panel):
		discard_panel()
	_drawer.call("toggle_drawer")
	return _drawer


func set_unread_counts(unread: Dictionary) -> void:
	_last_unread = unread.duplicate(true)
	if is_instance_valid(_drawer):
		_drawer.call("set_unread_counts", unread)


func close_chat_drawer() -> void:
	if is_instance_valid(_drawer):
		_drawer.call("close_drawer")


func is_chat_open() -> bool:
	return is_instance_valid(_drawer) and bool(_drawer.call("is_open"))


func receive_realtime_event(event: Dictionary) -> void:
	if not is_instance_valid(_drawer):
		return
	var world_id := str(event.get("worldId", ""))
	if not world_id.is_empty() and world_id != _world_id:
		return
	var event_type := str(event.get("eventType", ""))
	var payload: Variant = event.get("data", {})
	if not payload is Dictionary:
		return
	match event_type:
		"CHAT_MESSAGE_CREATED":
			var message: Variant = payload.get("message", {})
			if message is Dictionary and str(message.get("worldId", _world_id)) == _world_id:
				_drawer.call("append_realtime_message", message)
				if str(message.get("channel", payload.get("chatChannel", ""))) == "PRIVATE":
					_load_drawer_conversations()
				unread_state_changed.emit()
		"CHAT_REACTION_UPDATED":
			var reaction_value: Variant = payload.get("reaction", "")
			var previous_reaction_value: Variant = payload.get("previousReaction", "")
			var reaction := str(reaction_value) if reaction_value is String else ""
			var previous_reaction := str(previous_reaction_value) if previous_reaction_value is String else ""
			_drawer.call("apply_reaction_update", str(payload.get("messageId", "")), str(payload.get("userId", "")), reaction, previous_reaction)
		"CHAT_PIN_UPDATED":
			_drawer.call("apply_pin_update", str(payload.get("messageId", "")), bool(payload.get("pinned", false)))
			_load_drawer_pins()


func discard_chat_state() -> void:
	_drawer_generation += 1
	_drawer_message_request_token += 1
	_drawer_requests.clear()
	_last_unread.clear()
	_pending_chat_client_id = ""
	_pending_chat_fingerprint = ""
	if is_instance_valid(_drawer):
		_drawer.queue_free()
	_drawer = null
	_world_id = ""
	_player_id = ""
	_snapshot.clear()


func open(context: Dictionary, initial_mode: String = "chat") -> PanelContainer:
	_update_context(context)
	if not is_instance_valid(_modal_layer) or _city_id.is_empty():
		return null
	if is_instance_valid(_panel):
		_panel.queue_free()
		_panel = null
	_panel = SOCIAL_PANEL_SCENE.instantiate() as PanelContainer
	if _panel == null:
		return null
	var short_screen := _screen_size.y < 500.0
	var compact := _screen_size.x < 760.0 or short_screen
	_panel.anchor_left = 0.025 if short_screen else (0.03 if compact else 0.14)
	_panel.anchor_top = 0.025 if short_screen else 0.17
	_panel.anchor_right = 0.975 if short_screen else (0.97 if compact else 0.86)
	_panel.anchor_bottom = 0.975 if short_screen else 0.88
	_panel.connect("closed", _on_panel_closed)
	_panel.connect("chat_refresh_requested", load_chat)
	_panel.connect("mail_refresh_requested", load_mail)
	_panel.connect("blocks_refresh_requested", load_blocks)
	_panel.connect("cities_refresh_requested", load_cities)
	_panel.connect("chat_send_requested", send_chat)
	_panel.connect("mail_send_requested", send_mail)
	_panel.connect("mail_read_requested", mark_mail_read)
	_panel.connect("block_requested", block_user)
	_panel.connect("unblock_requested", unblock_user)
	_modal_layer.add_child(_panel)
	_panel.call("configure", _snapshot, _world_id, initial_mode, _clock_offset_seconds, _player_id)
	_panel.call_deferred("refresh_current_mode")
	panel_mounted.emit(_panel)
	return _panel


func get_panel() -> PanelContainer:
	return _panel


func discard_panel() -> void:
	if is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


func load_chat(channel: String) -> void:
	if _world_id.is_empty() or not _panel_is_current():
		return
	var encoded_channel := channel.uri_encode()
	_request("social_chat:" + _panel_id() + ":" + channel, "/chat/messages?channel=" + encoded_channel + "&worldId=" + _world_id)


func load_mail() -> void:
	if _panel_is_current():
		_request("social_mail:" + _panel_id(), "/mail/messages")


func load_blocks() -> void:
	if _panel_is_current():
		_request("social_blocks:" + _panel_id(), "/blocks")


func load_cities() -> void:
	if not _city_id.is_empty() and not _world_id.is_empty() and _panel_is_current():
		_request("social_cities:" + _panel_id(), "/city/list/all?worldId=" + _world_id + "&cityId=" + _city_id)


func send_chat(payload: Dictionary) -> void:
	if not _world_id.is_empty() and _panel_is_current():
		_request("social_send_chat:" + _panel_id(), "/chat/messages?worldId=" + _world_id, HTTPClient.METHOD_POST, payload)


func send_mail(payload: Dictionary) -> void:
	if _panel_is_current():
		_request("social_send_mail:" + _panel_id(), "/mail/messages", HTTPClient.METHOD_POST, payload)


func mark_mail_read(message_id: String) -> void:
	if _panel_is_current() and not message_id.is_empty():
		_request("social_mail_read:" + _panel_id() + ":" + message_id, "/mail/messages/" + message_id + "/read", HTTPClient.METHOD_POST, {"read": true})


func block_user(user_id: String) -> void:
	if _panel_is_current() and not user_id.is_empty():
		_request("social_block:" + _panel_id() + ":" + user_id, "/blocks", HTTPClient.METHOD_POST, {"userId": user_id})


func unblock_user(user_id: String) -> void:
	if _panel_is_current() and not user_id.is_empty():
		_request("social_unblock:" + _panel_id() + ":" + user_id, "/blocks/" + user_id.uri_encode(), HTTPClient.METHOD_DELETE)


func _update_context(context: Dictionary) -> void:
	_hud_layer = context.get("hud_layer") as Control if context.has("hud_layer") else _hud_layer
	_modal_layer = context.get("modal_layer") as Control if context.has("modal_layer") else _modal_layer
	_screen_size = context.get("screen_size", _screen_size)
	_snapshot = context.get("snapshot", _snapshot).duplicate(true)
	_world_id = str(context.get("world_id", _world_id))
	_city_id = str(context.get("city_id", _city_id))
	_player_id = str(context.get("player_id", _player_id))
	_clock_offset_seconds = float(context.get("clock_offset_seconds", _clock_offset_seconds))
	_error_formatter = context.get("error_formatter", _error_formatter)


func _connect_drawer_signals() -> void:
	_drawer.connect("opened", _on_drawer_opened)
	_drawer.connect("channel_selected", _load_drawer_messages)
	_drawer.connect("conversation_selected", _load_private_messages)
	_drawer.connect("conversation_started", _start_private_conversation)
	_drawer.connect("older_messages_requested", _load_older_drawer_messages)
	_drawer.connect("send_requested", _send_drawer_message)
	_drawer.connect("read_requested", _mark_chat_read)
	_drawer.connect("reaction_requested", _react_to_message)
	_drawer.connect("pin_requested", _pin_message)
	_drawer.connect("report_requested", _report_message)
	_drawer.connect("block_requested", _block_drawer_user)
	_drawer.connect("unblock_requested", _unblock_drawer_user)
	_drawer.connect("players_requested", _load_drawer_players)
	_drawer.connect("conversations_requested", _load_drawer_conversations)
	_drawer.connect("coordinate_focus_requested", _focus_coordinate)
	_drawer.connect("shared_report_requested", _load_shared_report)
	_drawer.connect("reports_requested", _load_drawer_reports)


func _on_drawer_opened() -> void:
	_load_drawer_blocks()


func _drawer_request(action: String, path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null, metadata: Dictionary = {}) -> void:
	if not is_instance_valid(_drawer) or _world_id.is_empty():
		return
	var request_id := EtheriaAPI.request_json(path, method, payload)
	metadata["action"] = action
	metadata["generation"] = _drawer_generation
	_drawer_requests[request_id] = metadata


func _world_query() -> String:
	return "?worldId=" + _world_id.uri_encode()


func _load_drawer_conversations() -> void:
	_drawer_request("conversations", "/chat/conversations" + _world_query())


func _load_drawer_players() -> void:
	_drawer_request("players", "/chat/players" + _world_query())


func _load_drawer_messages(channel: String) -> void:
	var normalized := channel.to_upper()
	_drawer_message_request_token += 1
	var token := _drawer_message_request_token
	if normalized == "PRIVATE":
		_load_drawer_conversations()
		_load_drawer_players()
		_load_drawer_pins(false)
		if str(_drawer.call("current_conversation_id")).is_empty():
			_drawer.call("set_messages", {"messages": [], "hasMore": false, "nextCursor": ""})
			return
		_load_private_messages(str(_drawer.call("current_conversation_id")), token)
		return
	if normalized == "ALLIANCE":
		_load_drawer_pins()
	else:
		_load_drawer_pins(false)
	var path := "/chat/messages?channel=%s&worldId=%s&limit=50&ack=false" % [normalized.uri_encode(), _world_id.uri_encode()]
	_drawer_request("messages", path, HTTPClient.METHOD_GET, null, {"channel": normalized, "append": false, "viewToken": token})


func _load_private_messages(conversation_id: String, token: int = -1) -> void:
	if conversation_id.is_empty():
		_drawer.call("set_messages", {"messages": [], "hasMore": false, "nextCursor": ""})
		return
	if token < 0:
		_drawer_message_request_token += 1
		token = _drawer_message_request_token
	var path := "/chat/messages?channel=PRIVATE&worldId=%s&conversationId=%s&limit=50&ack=false" % [_world_id.uri_encode(), conversation_id.uri_encode()]
	_drawer_request("messages", path, HTTPClient.METHOD_GET, null, {"channel": "PRIVATE", "conversationId": conversation_id, "append": false, "viewToken": token})


func _load_older_drawer_messages(cursor: String) -> void:
	if cursor.is_empty() or not is_instance_valid(_drawer):
		return
	var channel := str(_drawer.call("current_channel"))
	_drawer.call("set_older_loading", true)
	var path := "/chat/messages?channel=%s&worldId=%s&limit=50&ack=false&before=%s" % [channel.uri_encode(), _world_id.uri_encode(), cursor.uri_encode()]
	if channel == "PRIVATE":
		var conversation_id := str(_drawer.call("current_conversation_id"))
		if conversation_id.is_empty():
			return
		path += "&conversationId=" + conversation_id.uri_encode()
	_drawer_request("messages", path, HTTPClient.METHOD_GET, null, {"channel": channel, "conversationId": str(_drawer.call("current_conversation_id")), "append": true, "viewToken": _drawer_message_request_token})


func _start_private_conversation(recipient_user_id: String) -> void:
	if recipient_user_id.is_empty():
		return
	_drawer_request("start_conversation", "/chat/conversations" + _world_query(), HTTPClient.METHOD_POST, {"recipientUserId": recipient_user_id}, {"recipientUserId": recipient_user_id})


func _send_drawer_message(payload: Dictionary) -> void:
	var body := payload.duplicate(true)
	var fingerprint := JSON.stringify(body)
	if not body.has("clientMessageId"):
		if _pending_chat_client_id.is_empty() or fingerprint != _pending_chat_fingerprint:
			_pending_chat_client_id = Crypto.new().generate_random_bytes(16).hex_encode()
			_pending_chat_fingerprint = fingerprint
		body["clientMessageId"] = _pending_chat_client_id
	var channel := str(body.get("channel", "GLOBAL")).to_upper()
	_drawer_request("send_message", "/chat/messages" + _world_query(), HTTPClient.METHOD_POST, body,
		{"channel": channel, "clientMessageId": str(body.get("clientMessageId", ""))})


func _mark_chat_read(channel: String, message_id: String, conversation_id: String) -> void:
	if message_id.is_empty():
		return
	var body := {"channel": channel, "messageId": message_id}
	if channel == "PRIVATE":
		if conversation_id.is_empty():
			return
		body["conversationId"] = conversation_id
	_drawer_request("mark_read", "/chat/read" + _world_query(), HTTPClient.METHOD_POST, body, {"channel": channel, "conversationId": conversation_id})


func _react_to_message(message_id: String, reaction: String) -> void:
	_drawer_request("reaction", "/chat/messages/%s/reaction" % message_id.uri_encode(), HTTPClient.METHOD_PUT, {"reaction": reaction})


func _pin_message(message_id: String, should_pin: bool) -> void:
	var method := HTTPClient.METHOD_POST if should_pin else HTTPClient.METHOD_DELETE
	_drawer_request("pin", "/chat/pins/%s%s" % [message_id.uri_encode(), _world_query()], method, null, {"pinned": should_pin})


func _report_message(message_id: String, reason: String) -> void:
	_drawer_request("report_message", "/chat/messages/%s/report" % message_id.uri_encode(), HTTPClient.METHOD_POST, {"reason": reason})


func _block_drawer_user(user_id: String) -> void:
	_drawer_request("block_user", "/blocks", HTTPClient.METHOD_POST, {"userId": user_id}, {"userId": user_id})


func _unblock_drawer_user(user_id: String) -> void:
	_drawer_request("unblock_user", "/blocks/%s" % user_id.uri_encode(), HTTPClient.METHOD_DELETE, null, {"userId": user_id})


func _load_drawer_blocks() -> void:
	_drawer_request("blocks", "/blocks")


func _load_drawer_pins(enabled: bool = true) -> void:
	if enabled and is_instance_valid(_drawer):
		_drawer_request("pins", "/chat/pins" + _world_query())
	elif is_instance_valid(_drawer):
		_drawer.call("set_pins", {"pins": [], "canPin": false})


func _load_drawer_reports() -> void:
	_drawer_request("reports", "/reports")


func _load_shared_report(grant_id: String) -> void:
	if grant_id.is_empty():
		return
	_drawer_request("shared_report", "/chat/shared-reports/%s%s" % [grant_id.uri_encode(), _world_query()])


func _focus_coordinate(world_id: String, x: float, y: float) -> void:
	coordinate_focus_requested.emit(world_id, x, y)


func _on_realtime_connection_changed(state: String) -> void:
	if is_instance_valid(_drawer):
		_drawer.call("set_connection_state", state)
	if state == "connected" and is_instance_valid(_drawer) and bool(_drawer.call("is_open")):
		_load_drawer_conversations()
		_load_drawer_messages(str(_drawer.call("current_channel")))


func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	if _drawer_requests.has(request_id):
		var metadata: Dictionary = _drawer_requests[request_id]
		_drawer_requests.erase(request_id)
		if int(metadata.get("generation", -1)) == _drawer_generation and is_instance_valid(_drawer):
			_handle_drawer_response(str(metadata.get("action", "")), metadata, result, status_code, data)
		return
	var action := str(_request_actions.get(request_id, ""))
	_request_actions.erase(request_id)
	if action.is_empty() or not _panel_is_current():
		return
	if action.begins_with("social_chat:") or action.begins_with("social_mail:") or action.begins_with("social_blocks:") or action.begins_with("social_cities:"):
		if _request_failed(result, status_code) or not data is Dictionary:
			_set_error(_format_error(data, "No se pudieron cargar los datos sociales."))
			return
		if action.begins_with("social_chat:"):
			_panel.call("set_chat_messages", data)
			unread_state_changed.emit()
		elif action.begins_with("social_mail:"):
			_panel.call("set_mail_data", data)
			unread_state_changed.emit()
		elif action.begins_with("social_blocks:"):
			_panel.call("set_blocks", data)
		else:
			_panel.call("set_cities", data)
		return
	if action.begins_with("social_send_chat:") or action.begins_with("social_send_mail:") or action.begins_with("social_mail_read:") or action.begins_with("social_block:") or action.begins_with("social_unblock:"):
		var action_parts := action.split(":")
		if action_parts.size() < 2 or int(action_parts[1]) != _panel.get_instance_id():
			return
		var action_name := action_parts[0]
		if not _request_failed(result, status_code):
			match action_name:
				"social_send_chat":
					_panel.call("clear_chat_draft")
					_panel.call("set_notice", "Mensaje enviado.")
					load_chat(str(_panel.call("current_channel")))
				"social_send_mail":
					_panel.call("clear_mail_draft")
					_panel.call("set_notice", "Mensaje enviado.")
					load_mail()
				"social_mail_read":
					load_mail()
					unread_state_changed.emit()
				"social_block", "social_unblock":
					_panel.call("set_notice", "Lista de bloqueos actualizada.")
					load_blocks()
		else:
			if action_name == "social_mail_read" and action_parts.size() >= 3:
				_panel.call("mail_read_failed", action_parts[2])
			_set_error(_format_error(data, "No se pudo completar la acción social."))


func _handle_drawer_response(action: String, metadata: Dictionary, result: int, status_code: int, data: Variant) -> void:
	var failed := _request_failed(result, status_code)
	if action == "messages":
		var active_channel := str(_drawer.call("current_channel"))
		var active_conversation := str(_drawer.call("current_conversation_id"))
		var response_channel := str(metadata.get("channel", ""))
		var response_conversation := str(metadata.get("conversationId", ""))
		if int(metadata.get("viewToken", -1)) != _drawer_message_request_token or response_channel != active_channel:
			return
		if response_channel == "PRIVATE" and response_conversation != active_conversation:
			return
		if failed:
			_drawer.call("set_older_loading", false)
	if failed and action not in ["pins"]:
		_drawer.call("set_notice", _format_error(data, "No se pudo completar la acción del chat."), true)
		if action == "send_message":
			_drawer.call("send_completed", false, {"error": _format_error(data, "No se pudo enviar el mensaje.")})
		return
	var response: Dictionary = data if data is Dictionary else {}
	match action:
		"conversations":
			_drawer.call("set_conversations", response)
		"players":
			_drawer.call("set_players", response)
		"messages":
			if not failed:
				_drawer.call("set_messages", response, bool(metadata.get("append", false)))
				if str(metadata.get("channel", "")) == "ALLIANCE":
					_load_drawer_pins()
				unread_state_changed.emit()
		"start_conversation":
			var conversation: Variant = response.get("conversation", {})
			if conversation is Dictionary:
				_drawer.call("set_active_conversation", str(conversation.get("id", "")))
				_load_drawer_conversations()
		"send_message":
			_drawer.call("send_completed", not failed, response)
			if not failed and str(metadata.get("clientMessageId", "")) == _pending_chat_client_id:
				_pending_chat_client_id = ""
				_pending_chat_fingerprint = ""
			if not failed and str(metadata.get("channel", "")) == "PRIVATE":
				_load_drawer_conversations()
			if not failed:
				unread_state_changed.emit()
		"mark_read":
			if not failed:
				if str(metadata.get("channel", "")) == "PRIVATE":
					_load_drawer_conversations()
				unread_state_changed.emit()
		"reaction":
			if not failed:
				_load_drawer_messages(str(_drawer.call("current_channel")))
		"pin":
			if not failed:
				_load_drawer_pins()
				_load_drawer_messages("ALLIANCE")
		"report_message":
			if not failed:
				_drawer.call("set_notice", "Denuncia enviada al equipo de moderación.")
		"block_user", "unblock_user":
			if not failed:
				if action == "block_user":
					_drawer.call("clear_conversation_if", str(metadata.get("userId", "")))
				_drawer.call("set_notice", "Lista de bloqueos actualizada.")
				_load_drawer_blocks()
				_load_drawer_conversations()
				_load_drawer_messages(str(_drawer.call("current_channel")))
		"blocks":
			var normalized: Array = []
			for entry in response.get("blocks", []):
				if entry is Dictionary:
					normalized.append({"userId": entry.get("blockedUserId", ""), "name": entry.get("blockedName", "Jugador")})
			_drawer.call("set_blocks", {"blocks": normalized})
		"pins":
			if not failed:
				_drawer.call("set_pins", response)
		"reports":
			_drawer.call("set_reports", response)
		"shared_report":
			if response.get("report") is Dictionary:
				_drawer.call("show_shared_report", response.report)


func _on_panel_closed() -> void:
	_panel = null
	panel_closed.emit()


func _panel_id() -> String:
	return str(_panel.get_instance_id()) if _panel_is_current() else "0"


func _panel_is_current() -> bool:
	return is_instance_valid(_panel) and not _panel.is_queued_for_deletion() and _panel.is_inside_tree() and is_instance_valid(_modal_layer) and _panel.get_parent() == _modal_layer


func _request(action: String, path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null) -> void:
	var request_id := EtheriaAPI.request_json(path, method, payload)
	_request_actions[request_id] = action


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
