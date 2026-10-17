extends Node

signal connection_changed(state: String)
signal event_received(event: Dictionary)
signal snapshot_required(reason: String)
signal snapshot_received(snapshot: Dictionary)
signal map_snapshot_required(world_id: String, reason: String)

const CURSOR_PATH := "user://realtime_cursor.cfg"
const RECONNECT_MAX_SECONDS := 30.0

var account_id := ""
var world_id := ""
var city_id := ""
var _enabled := false
var _ticket_request_id := 0
var _snapshot_request_id := 0
var _peer := WebSocketPeer.new()
var _ticket := ""
var _authenticated := false
var _auth_sent := false
var _waiting_snapshot := false
var _snapshot_cursor := ""
var _retry_count := 0
var _retry_at_msec := 0
var _last_event_id := ""
var _state := "disconnected"
var _last_ping_msec := 0
var _map_subscription: Dictionary = {}
var _last_map_event_ids: Dictionary = {}


func _ready() -> void:
	EtheriaAPI.request_completed.connect(_on_request_completed)
	randomize()


func configure(player_id: String, selected_world_id: String, selected_city_id: String) -> void:
	var changed := account_id != player_id or world_id != selected_world_id or city_id != selected_city_id
	if not changed and (_peer.get_ready_state() == WebSocketPeer.STATE_OPEN or _peer.get_ready_state() == WebSocketPeer.STATE_CONNECTING or _ticket_request_id != 0 or _retry_at_msec > Time.get_ticks_msec()):
		return
	account_id = player_id
	world_id = selected_world_id
	city_id = selected_city_id
	_enabled = not account_id.is_empty() and not world_id.is_empty() and not city_id.is_empty()
	_load_cursor()
	if changed:
		_map_subscription.clear()
		_last_map_event_ids.clear()
		_close_peer()
		_retry_count = 0
		_retry_at_msec = 0
		_authenticated = false
		_ticket_request_id = 0
	if _enabled:
		_request_ticket()
	else:
		_set_state("disconnected")


func disconnect_from_game() -> void:
	_enabled = false
	_ticket = ""
	_map_subscription.clear()
	if _ticket_request_id > 0:
		_ticket_request_id = 0
	_snapshot_request_id = 0
	_close_peer()
	_set_state("disconnected")


func get_connection_state() -> String:
	return _state


func _process(_delta: float) -> void:
	if not _enabled:
		return
	var now := Time.get_ticks_msec()
	if _peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_peer.poll()
		if not _auth_sent:
			var auth := {"type": "AUTH", "ticket": _ticket}
			if not _last_event_id.is_empty():
				auth["lastEventId"] = _last_event_id
			_peer.send_text(JSON.stringify(auth))
			_auth_sent = true
			_last_ping_msec = now
			_set_state("authenticating")
		while _peer.get_available_packet_count() > 0:
			var text := _peer.get_packet().get_string_from_utf8()
			var parsed: Variant = JSON.parse_string(text)
			if parsed is Dictionary:
				_handle_server_message(parsed)
		if _authenticated and now - _last_ping_msec >= 25_000:
			_peer.send_text(JSON.stringify({"type": "PING"}))
			_last_ping_msec = now
	elif _peer.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		_peer.poll()
		_set_state("connecting")
	elif _peer.get_ready_state() == WebSocketPeer.STATE_CLOSED and _retry_at_msec == 0 and _ticket_request_id == 0:
		_schedule_retry("reconnecting")
	elif _retry_at_msec > 0 and now >= _retry_at_msec and _ticket_request_id == 0:
		_retry_at_msec = 0
		_request_ticket()


func _request_ticket() -> void:
	if not _enabled or _ticket_request_id != 0:
		return
	_set_state("connecting")
	_ticket_request_id = EtheriaAPI.request_json("/auth/realtime/ticket", HTTPClient.METHOD_POST, {
		"worldId": world_id,
		"cityId": city_id,
	})

func subscribe_map_area(world: String, min_x: float, min_y: float, max_x: float, max_y: float, zoom: float, snapshot_cursor: String) -> void:
	if not _enabled or world.is_empty() or world != world_id: return
	_map_subscription = {
		"type": "SUBSCRIBE_MAP", "worldId": world,
		"minX": min_x, "minY": min_y, "maxX": max_x, "maxY": max_y,
		"zoom": zoom, "cursor": snapshot_cursor,
	}
	if _authenticated: _send_map_subscription()

func _send_map_subscription() -> void:
	if not _authenticated or _map_subscription.is_empty() or _peer.get_ready_state() != WebSocketPeer.STATE_OPEN: return
	_peer.send_text(JSON.stringify(_map_subscription))


func _on_request_completed(request_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	if request_id == _snapshot_request_id:
		_snapshot_request_id = 0
		if result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300 and data is Dictionary and data.get("city") is Dictionary:
			if not _snapshot_cursor.is_empty(): _set_cursor(_snapshot_cursor)
			_waiting_snapshot = false
			_snapshot_cursor = ""
			snapshot_received.emit(data)
		else:
			_set_state("resynchronizing")
			var timer := get_tree().create_timer(2.0)
			timer.timeout.connect(_request_snapshot)
		return
	if request_id != _ticket_request_id:
		return
	_ticket_request_id = 0
	if not _enabled:
		return
	if result != HTTPRequest.RESULT_SUCCESS or status_code < 200 or status_code >= 300 or not data is Dictionary:
		_schedule_retry("offline")
		return
	_ticket = str(data.get("ticket", ""))
	if _ticket.is_empty():
		_schedule_retry("offline")
		return
	_close_peer()
	_peer = WebSocketPeer.new()
	_authenticated = false
	var error := _peer.connect_to_url(_realtime_url())
	if error != OK:
		_schedule_retry("offline")
		return
	_retry_at_msec = 0
	_set_state("connecting")


func _handle_server_message(message: Dictionary) -> void:
	match str(message.get("type", "")):
		"AUTH_OK":
			_retry_count = 0
			_authenticated = true
			var server_cursor := str(message.get("latestEventId", ""))
			if not bool(message.get("replay", false)) and not server_cursor.is_empty() and _last_event_id.is_empty():
				_set_cursor(server_cursor)
			_set_state("connected")
			_send_map_subscription()
		"REPLAY_COMPLETE":
			var completed_cursor := str(message.get("latestEventId", ""))
			if not completed_cursor.is_empty(): _set_cursor(completed_cursor)
		"EVENT":
			if _waiting_snapshot:
				return
			var event_id := str(message.get("eventId", ""))
			var region_key := str(message.get("regionKey", ""))
			if not region_key.is_empty():
				var map_world := str(message.get("worldId", ""))
				var previous_map_id := str(_last_map_event_ids.get(map_world, "0"))
				if event_id.is_empty() or int(event_id) <= int(previous_map_id): return
				_last_map_event_ids[map_world] = event_id
				event_received.emit(message)
				return
			if event_id.is_empty() or (not _last_event_id.is_empty() and int(event_id) <= int(_last_event_id)):
				return
			_set_cursor(event_id)
			event_received.emit(message)
		"SNAPSHOT_REQUIRED":
			_waiting_snapshot = true
			_snapshot_cursor = str(message.get("latestEventId", ""))
			snapshot_required.emit(str(message.get("reason", "resync")))
			_request_snapshot()
		"MAP_SNAPSHOT_REQUIRED":
			map_snapshot_required.emit(str(message.get("worldId", world_id)), str(message.get("reason", "map_resync")))
		"PROTOCOL_ERROR", "SUBSCRIPTION_DENIED":
			push_warning("Etheria realtime: " + str(message.get("reason", message.get("channel", "subscription denied"))))
		"MAP_SUBSCRIPTION_DENIED":
			push_warning("Etheria map realtime: " + str(message.get("reason", "subscription denied")))
		"PONG", "SUBSCRIBED", "UNSUBSCRIBED", "MAP_SUBSCRIBED", "MAP_UNSUBSCRIBED":
			pass


func _schedule_retry(state: String) -> void:
	_ticket = ""
	_authenticated = false
	_close_peer()
	_retry_count += 1
	var base := minf(RECONNECT_MAX_SECONDS, pow(2.0, minf(float(_retry_count - 1), 5.0)))
	var delay := base * randf_range(0.8, 1.2)
	_retry_at_msec = Time.get_ticks_msec() + int(delay * 1000.0)
	_auth_sent = false
	_authenticated = false
	_set_state(state)


func _request_snapshot() -> void:
	if not _enabled or _snapshot_request_id != 0 or city_id.is_empty():
		return
	_snapshot_request_id = EtheriaAPI.request_json("/city/" + city_id.uri_encode() + "/play-initial")


func _realtime_url() -> String:
	var explicit := str(ProjectSettings.get_setting("etheria/realtime_url", "")).strip_edges()
	if not explicit.is_empty():
		return explicit
	var api_url := EtheriaAPI.base_url
	if OS.has_feature("web"):
		var browser_origin := str(JavaScriptBridge.eval("window.location.origin", true))
		if not (browser_origin.contains("localhost") or browser_origin.contains("127.0.0.1")):
			api_url = str(ProjectSettings.get_setting("etheria/web_api_base_url", "https://api.conquestofetheria.com"))
	elif OS.has_feature("android"):
		api_url = str(ProjectSettings.get_setting("etheria/android_api_base_url", api_url))
	if api_url.begins_with("https://"):
		return "wss://" + api_url.trim_prefix("https://").trim_suffix("/") + "/realtime"
	return "ws://" + api_url.trim_prefix("http://").trim_suffix("/") + "/realtime"


func _load_cursor() -> void:
	_last_event_id = ""
	if account_id.is_empty():
		return
	var config := ConfigFile.new()
	if config.load(CURSOR_PATH) == OK:
		_last_event_id = str(config.get_value(account_id, "last_event_id", ""))


func _set_cursor(value: String) -> void:
	if not _last_event_id.is_empty() and value.is_valid_int() and _last_event_id.is_valid_int() and int(value) < int(_last_event_id):
		return
	_last_event_id = value
	var config := ConfigFile.new()
	config.load(CURSOR_PATH)
	config.set_value(account_id, "last_event_id", value)
	var error := config.save(CURSOR_PATH)
	if error != OK:
		push_warning("Etheria realtime cursor could not be persisted.")


func _close_peer() -> void:
	if _peer.get_ready_state() == WebSocketPeer.STATE_OPEN or _peer.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		_peer.close(1000, "switching game context")
	_peer = WebSocketPeer.new()
	_auth_sent = false
	_authenticated = false
	_waiting_snapshot = false


func _set_state(value: String) -> void:
	if _state == value:
		return
	_state = value
	connection_changed.emit(_state)
