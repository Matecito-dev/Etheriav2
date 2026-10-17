extends Node

signal request_completed(request_id: int, result: int, status_code: int, data: Variant, headers: PackedStringArray)

const SESSION_FILE := "user://session.cfg"
const SESSION_COOKIE_NAME := "etheria_session"
const DEFAULT_REQUEST_TIMEOUT_SECONDS := 15.0
const TERRAIN_REQUEST_TIMEOUT_SECONDS := 45.0
const DEFAULT_GET_RETRIES := 2
const TERRAIN_GET_RETRIES := 1
const RETRY_BASE_DELAY_SECONDS := 0.45

var base_url := "http://127.0.0.1:4000"
var web_base_url := "http://127.0.0.1:3001"
var session_cookie := ""
var _next_request_id := 1
var _active_requests: Dictionary = {}
var _request_options: Dictionary = {}

## Cancel an in-flight or retry-delayed request. The request_completed signal is
## intentionally not emitted: the owner is responsible for clearing its own state.
func cancel_request(request_id: int) -> void:
	var cancelled_options: Dictionary = _request_options.get(request_id, {})
	_request_options.erase(request_id)
	var request_node := _active_requests.get(request_id) as HTTPRequest
	_active_requests.erase(request_id)
	if request_node != null and is_instance_valid(request_node):
		request_node.cancel_request()
		request_node.queue_free()
	if not cancelled_options.is_empty():
		_record_performance(cancelled_options, -1, 0, true)

func _ready() -> void:
	var configured_url := str(ProjectSettings.get_setting("etheria/api_base_url", base_url)).strip_edges()
	# An Android device's 127.0.0.1 is the phone itself. Keep editor/dev defaults
	# local, while allowing the exported phone build to use its HTTPS API origin.
	var android_url := str(ProjectSettings.get_setting("etheria/android_api_base_url", "")).strip_edges()
	if OS.has_feature("android") and not android_url.is_empty():
		configured_url = android_url
	var environment_url := OS.get_environment("ETHERIA_API_URL").strip_edges()
	if not environment_url.is_empty():
		configured_url = environment_url
	if not configured_url.is_empty():
		base_url = configured_url.trim_suffix("/")
	web_base_url = str(ProjectSettings.get_setting("etheria/web_base_url", web_base_url)).trim_suffix("/")
	_load_session()

func request_json(path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null) -> int:
	return request_url(_api_url(path), method, payload, "application/json")

func request_binary(path: String) -> int:
	return request_url(_api_url(path), HTTPClient.METHOD_GET, null, "application/vnd.etheria.world-terrain", PackedStringArray(), TERRAIN_REQUEST_TIMEOUT_SECONDS, TERRAIN_GET_RETRIES)

func request_web_json(path: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null, extra_headers: PackedStringArray = PackedStringArray()) -> int:
	var origin := _browser_origin()
	return request_url(origin + path, method, payload, "application/json", extra_headers)

func request_admin_json(path: String, method: int, payload: Variant, admin_secret: String, extra_headers: PackedStringArray = PackedStringArray()) -> int:
	var headers := extra_headers.duplicate()
	if not admin_secret.is_empty():
		headers.append("X-Admin-Secret: " + admin_secret)
	return request_web_json(path, method, payload, headers)

func should_restore_session(web_build: bool) -> bool:
	# Browsers manage same-origin cookies; Godot cannot inspect the Cookie header.
	return web_build or not session_cookie.is_empty()

func _api_url(path: String) -> String:
	if OS.has_feature("web"):
		return _browser_origin() + "/api" + path
	return base_url + path

func _browser_origin() -> String:
	if OS.has_feature("web"):
		var browser_origin := str(JavaScriptBridge.eval("window.location.origin", true)).trim_suffix("/")
		if not browser_origin.is_empty():
			return browser_origin
	return web_base_url.trim_suffix("/")

func request_url(url: String, method: int = HTTPClient.METHOD_GET, payload: Variant = null, accept_type: String = "application/json", extra_headers: PackedStringArray = PackedStringArray(), timeout_seconds: float = DEFAULT_REQUEST_TIMEOUT_SECONDS, max_get_retries: int = DEFAULT_GET_RETRIES) -> int:
	var request_id := _next_request_id
	_next_request_id += 1

	var headers := PackedStringArray(["Accept: " + accept_type])
	headers.append_array(extra_headers)
	var request_body := ""
	if payload != null:
		headers.append("Content-Type: application/json")
		request_body = JSON.stringify(payload, "", true, true)
	_request_options[request_id] = {
		"url": url,
		"method": method,
		"headers": headers,
		"body": request_body,
		"attempt": 0,
		"max_get_retries": maxi(0, max_get_retries),
		"timeout_seconds": maxf(1.0, timeout_seconds),
		"started_usec": Time.get_ticks_usec(),
	}
	_dispatch_request(request_id)
	return request_id

func _dispatch_request(request_id: int) -> void:
	if not _request_options.has(request_id):
		return
	var options: Dictionary = _request_options[request_id]
	var request_node := HTTPRequest.new()
	request_node.timeout = float(options.get("timeout_seconds", DEFAULT_REQUEST_TIMEOUT_SECONDS))
	request_node.accept_gzip = true
	add_child(request_node)
	_active_requests[request_id] = request_node
	request_node.request_completed.connect(_on_request_completed.bind(request_id, request_node))

	var headers: PackedStringArray = options.get("headers", PackedStringArray()).duplicate()
	if not session_cookie.is_empty() and not OS.has_feature("web"):
		headers.append("Cookie: " + session_cookie)

	var error := request_node.request(str(options.get("url", "")), headers, int(options.get("method", HTTPClient.METHOD_GET)), str(options.get("body", "")))
	if error != OK:
		call_deferred("_handle_request_response", request_id, request_node, HTTPRequest.RESULT_CONNECTION_ERROR, 0, PackedStringArray(), PackedByteArray(), error)

func should_retry_request(method: int, result: int, status_code: int, attempt: int, max_retries: int = DEFAULT_GET_RETRIES, has_numeric_retry_after: bool = false) -> bool:
	if method != HTTPClient.METHOD_GET or attempt >= max_retries:
		return false
	if result != HTTPRequest.RESULT_SUCCESS:
		return result in [HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CONNECTION_ERROR, HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR, HTTPRequest.RESULT_NO_RESPONSE, HTTPRequest.RESULT_TIMEOUT]
	if status_code == 429:
		return has_numeric_retry_after
	return status_code == 408 or status_code >= 500 and status_code <= 599

func _has_numeric_retry_after(headers: PackedStringArray) -> bool:
	for header in headers:
		if header.to_lower().begins_with("retry-after:"):
			return header.get_slice(":", 1).strip_edges().to_float() > 0.0
	return false

func _retry_delay(headers: PackedStringArray, attempt: int) -> float:
	for header in headers:
		if header.to_lower().begins_with("retry-after:"):
			var retry_after := header.get_slice(":", 1).strip_edges().to_float()
			if retry_after > 0.0:
				return clampf(retry_after, 0.25, 3.0)
	return RETRY_BASE_DELAY_SECONDS * pow(2.0, float(attempt))

func clear_session() -> void:
	session_cookie = ""
	_save_session()

func _load_session() -> void:
	var config := ConfigFile.new()
	if config.load(SESSION_FILE) == OK:
		session_cookie = str(config.get_value("auth", "cookie", ""))

func _save_session() -> void:
	var config := ConfigFile.new()
	config.set_value("auth", "cookie", session_cookie)
	var error := config.save(SESSION_FILE)
	if error != OK:
		push_warning("Etheria session preference could not be saved.")

func _on_request_completed(result: int, status_code: int, headers: PackedStringArray, body: PackedByteArray, request_id: int, request_node: HTTPRequest) -> void:
	_handle_request_response(request_id, request_node, result, status_code, headers, body)

func _handle_request_response(request_id: int, request_node: HTTPRequest, result: int, status_code: int, headers: PackedStringArray, body: PackedByteArray, transport_error: int = OK) -> void:
	if not _active_requests.has(request_id) or _active_requests[request_id] != request_node:
		return
	_active_requests.erase(request_id)
	request_node.queue_free()
	if not _request_options.has(request_id):
		return
	var options: Dictionary = _request_options[request_id]
	var attempt := int(options.get("attempt", 0))
	var method := int(options.get("method", HTTPClient.METHOD_GET))
	var max_retries := int(options.get("max_get_retries", 0))
	if should_retry_request(method, result, status_code, attempt, max_retries, _has_numeric_retry_after(headers)):
		options["attempt"] = attempt + 1
		_request_options[request_id] = options
		var retry_delay := _retry_delay(headers, attempt)
		var retry_timer := get_tree().create_timer(retry_delay)
		retry_timer.timeout.connect(_dispatch_request.bind(request_id))
		return

	for header in headers:
		if header.to_lower().begins_with("set-cookie: " + SESSION_COOKIE_NAME + "="):
			var cookie_line := header.substr(header.find(":") + 1).strip_edges()
			session_cookie = cookie_line.split(";")[0].strip_edges()
			_save_session()

	var content_type := ""
	for header in headers:
		if header.to_lower().begins_with("content-type:"):
			content_type = header.get_slice(":", 1).strip_edges().to_lower()
	var response_data: Variant = body
	var is_json_response := content_type.contains("json") or _body_starts_with_json(body)
	if not body.is_empty() and (is_json_response or content_type.begins_with("text/")):
		var response_text := body.get_string_from_utf8()
		if is_json_response:
			var parser := JSON.new()
			if parser.parse(response_text) == OK:
				response_data = parser.data
		else:
			response_data = response_text

	_request_options.erase(request_id)
	if transport_error != OK and result != HTTPRequest.RESULT_SUCCESS:
		response_data = {"transport_error": transport_error}
	_record_performance(options, status_code, body.size(), false)
	request_completed.emit(request_id, result, status_code, response_data, headers)

func _record_performance(options: Dictionary, status_code: int, response_bytes: int, cancelled: bool) -> void:
	var diagnostics := get_node_or_null("/root/EtheriaPerformance")
	if diagnostics == null:
		return
	var method_id := int(options.get("method", HTTPClient.METHOD_GET))
	var method_name := "OTHER"
	match method_id:
		HTTPClient.METHOD_GET: method_name = "GET"
		HTTPClient.METHOD_HEAD: method_name = "HEAD"
		HTTPClient.METHOD_POST: method_name = "POST"
		HTTPClient.METHOD_PUT: method_name = "PUT"
		HTTPClient.METHOD_DELETE: method_name = "DELETE"
		HTTPClient.METHOD_PATCH: method_name = "PATCH"
	var duration_ms := float(Time.get_ticks_usec() - int(options.get("started_usec", Time.get_ticks_usec()))) / 1000.0
	diagnostics.call("record_api_request", method_name, str(options.get("url", "")), status_code, duration_ms, response_bytes, cancelled)
	diagnostics.call("record_counter", "api.requests")
	if cancelled:
		diagnostics.call("record_counter", "api.cancelled")
	elif status_code >= 400 or status_code == 0:
		diagnostics.call("record_counter", "api.failures")
	diagnostics.call("set_gauge", "api.inflight", float(_request_options.size()))

func _body_starts_with_json(body: PackedByteArray) -> bool:
	for byte_value in body:
		if byte_value == 0x20 or byte_value == 0x09 or byte_value == 0x0a or byte_value == 0x0d:
			continue
		return byte_value == 0x7b or byte_value == 0x5b
	return false
