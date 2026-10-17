extends Node

const APP_SCENE := preload("res://app/app.tscn")

var _session_file_path := ""
var _session_file_existed := false
var _session_file_backup := PackedByteArray()
var _original_session_cookie := ""


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_session_file_path = ProjectSettings.globalize_path("user://session.cfg")
	_session_file_existed = FileAccess.file_exists(_session_file_path)
	if _session_file_existed:
		var saved_file := FileAccess.open(_session_file_path, FileAccess.READ)
		if saved_file == null:
			push_error("Could not preserve the existing local session file.")
			get_tree().quit(1)
			return
		_session_file_backup = saved_file.get_buffer(saved_file.get_length())
		saved_file.close()
	_original_session_cookie = EtheriaAPI.session_cookie
	EtheriaAPI.base_url = "http://127.0.0.1:1"

	var app := APP_SCENE.instantiate()
	if app == null:
		_fail("Application scene could not be instantiated.")
		return
	get_tree().root.add_child(app)
	await get_tree().process_frame
	await get_tree().process_frame

	var auth_screen := app.get("_auth_screen") as Control
	if auth_screen == null:
		_fail("Application did not mount the authentication screen.", app)
		return
	var fake_game_shell := Control.new()
	fake_game_shell.name = "SmokeGameShell"
	(app.get("_screen_root") as Control).add_child(fake_game_shell)
	app.set("_game_shell", fake_game_shell)
	app.set("_game_layer", fake_game_shell)
	app.set("_player", {"id": "smoke-user", "name": "Smoke"})
	app.set("_active_world_id", "smoke-world")
	app.set("_active_city_id", "smoke-city")
	var refresh_timer := app.get("_snapshot_refresh_timer") as Timer
	refresh_timer.start()

	EtheriaAPI.session_cookie = "etheria_session=smoke-valid"
	var request_actions: Dictionary = app.get("_request_actions")
	request_actions[900001] = "login"
	app.set("_request_actions", request_actions)
	app.call("_on_api_completed", 900001, HTTPRequest.RESULT_SUCCESS, 401, {"error": "Invalid credentials"}, PackedStringArray())
	if EtheriaAPI.session_cookie != "etheria_session=smoke-valid" or app.get("_game_shell") != fake_game_shell or str((app.get("_player") as Dictionary).get("id", "")) != "smoke-user":
		_fail("A login credential error was incorrectly treated as an expired gameplay session.", app)
		return

	request_actions = app.get("_request_actions")
	request_actions[900002] = "logout"
	app.set("_request_actions", request_actions)
	app.call("_on_api_completed", 900002, HTTPRequest.RESULT_SUCCESS, 200, {"ok": true}, PackedStringArray())
	var logout_status := str((auth_screen.get("_status") as Label).text) if is_instance_valid(auth_screen.get("_status")) else ""
	if not EtheriaAPI.session_cookie.is_empty() or app.get("_game_shell") != null or not (app.get("_player") as Dictionary).is_empty() or not str(app.get("_active_city_id")).is_empty() or not str(app.get("_active_world_id")).is_empty() or not logout_status.contains("Sesión cerrada"):
		_fail("Normal logout did not clear the same private game/session state.", app)
		return
	await get_tree().process_frame
	var next_game_shell := Control.new()
	next_game_shell.name = "SmokeGameShellAfterLogout"
	(app.get("_screen_root") as Control).add_child(next_game_shell)
	app.set("_game_shell", next_game_shell)
	app.set("_game_layer", next_game_shell)
	app.set("_player", {"id": "smoke-user", "name": "Smoke"})
	app.set("_active_world_id", "smoke-world")
	app.set("_active_city_id", "smoke-city")
	refresh_timer.start()
	EtheriaAPI.session_cookie = "etheria_session=smoke-valid"
	request_actions = app.get("_request_actions")
	request_actions[900003] = "background_snapshot"
	app.set("_request_actions", request_actions)
	app.call("_on_api_completed", 900003, HTTPRequest.RESULT_SUCCESS, 401, {"error": "Unauthorized"}, PackedStringArray())
	var expired_status := str((auth_screen.get("_status") as Label).text) if is_instance_valid(auth_screen.get("_status")) else ""
	if not EtheriaAPI.session_cookie.is_empty():
		_fail("An authenticated 401 did not clear the in-memory session.", app)
		return
	if app.get("_game_shell") != null or not (app.get("_player") as Dictionary).is_empty() or not str(app.get("_active_city_id")).is_empty():
		_fail("An authenticated 401 did not discard the private game state.", app)
		return
	if refresh_timer.is_stopped() == false or not auth_screen.visible or not expired_status.to_lower().contains("sesión expiró"):
		_fail("An authenticated 401 did not stop refreshes and return to login with an expiry message.", app)
		return

	app.queue_free()
	await get_tree().process_frame
	_restore_session()
	print("Auth session smoke OK: invalid login preserves the active game; logout and authenticated 401 clear private state and return to login.")
	get_tree().quit()


func _fail(message: String, app: Node = null) -> void:
	push_error(message)
	if is_instance_valid(app):
		app.queue_free()
	_restore_session()
	get_tree().quit(1)


func _restore_session() -> void:
	if _session_file_existed:
		var saved_file := FileAccess.open(_session_file_path, FileAccess.WRITE)
		if saved_file == null:
			push_error("Could not restore the original local session file after smoke verification.")
		else:
			saved_file.store_buffer(_session_file_backup)
			saved_file.close()
	elif FileAccess.file_exists(_session_file_path):
		var remove_error := DirAccess.remove_absolute(_session_file_path)
		if remove_error != OK:
			push_error("Could not remove the temporary local session file after smoke verification.")
	EtheriaAPI.session_cookie = _original_session_cookie
