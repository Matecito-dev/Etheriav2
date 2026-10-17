extends Node

var _server := TCPServer.new()
var _api: Node
var _request_id := -1
var _request_count := 0
var _port := -1
var _phase := "get"
var _peers: Array[StreamPeerTCP] = []

func _ready() -> void:
	for candidate_port in range(43120, 43220):
		if _server.listen(candidate_port, "127.0.0.1") == OK:
			_port = candidate_port
			break
	if _port < 0:
		_fail("Could not start the local HTTP fixture.")
		return
	_api = preload("res://core/network/api_client.gd").new()
	add_child(_api)
	_api.session_cookie = ""
	_api.request_completed.connect(_on_request_completed)
	_request_id = _api.request_url("http://127.0.0.1:%d/retry-test" % _port, HTTPClient.METHOD_GET, null, "application/json", PackedStringArray(), 3.0, 2)
	var watchdog := Timer.new()
	watchdog.name = "Retry smoke watchdog"
	watchdog.one_shot = true
	watchdog.wait_time = 8.0
	watchdog.timeout.connect(func() -> void: _fail("Safe GET retry did not complete before the watchdog."))
	add_child(watchdog)
	watchdog.start()

func _process(_delta: float) -> void:
	while _server.is_connection_available():
		var peer := _server.take_connection()
		if peer == null:
			continue
		_request_count += 1
		var response := ""
		if _phase == "get" and _request_count == 1:
			response = "HTTP/1.1 503 Service Unavailable\r\nRetry-After: 1\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
		elif _phase == "post":
			response = "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
		else:
			var body := "{\"ok\":true}"
			response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [body.to_utf8_buffer().size(), body]
		var error := peer.put_data(response.to_utf8_buffer())
		if error != OK:
			_fail("Local HTTP fixture could not send its response.")
			return
		_peers.append(peer)

func _on_request_completed(completed_id: int, result: int, status_code: int, data: Variant, _headers: PackedStringArray) -> void:
	if completed_id != _request_id:
		return
	if _phase == "get":
		if result != HTTPRequest.RESULT_SUCCESS or status_code != 200 or not data is Dictionary or not bool(data.get("ok", false)):
			_fail("GET retry did not return the fixture's final 200 response.")
			return
		if _request_count != 2:
			_fail("Expected exactly one retry after the fixture's 503; requests=%d" % _request_count)
			return
		_phase = "post"
		_request_id = _api.request_url("http://127.0.0.1:%d/retry-test" % _port, HTTPClient.METHOD_POST, {"command": "test"}, "application/json", PackedStringArray(), 3.0, 2)
		return
	if _phase == "post":
		if result != HTTPRequest.RESULT_SUCCESS or status_code != 503 or _request_count != 3:
			_fail("Mutating POST did not return its single 503 response without retry.")
			return
		_phase = "post_wait"
		var no_retry_window := get_tree().create_timer(0.9)
		no_retry_window.timeout.connect(_finish_post_check)

func _finish_post_check() -> void:
	if _request_count != 3:
		_fail("Mutating POST was unexpectedly repeated; requests=%d" % _request_count)
		return
	print("API retry smoke OK: GET retried transient 503 once; mutating POST was sent once.")
	_server.stop()
	get_tree().quit()

func _fail(message: String) -> void:
	push_error(message)
	_server.stop()
	get_tree().quit(1)
