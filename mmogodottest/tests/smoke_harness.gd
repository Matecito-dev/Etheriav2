extends SceneTree

const RUNNERS := {
	"auth_session": "res://tests/smoke_auth_session_runner.tscn",
	"hud": "res://tests/smoke_hud_runner.tscn",
	"labs": "res://tests/smoke_labs_runner.tscn",
	"world_map": "res://tests/smoke_world_map_runner.tscn",
	"village": "res://tests/smoke_village_runner.tscn",
	"village_authoring": "res://tests/smoke_village_authoring_runner.tscn",
	"village_editor": "res://tests/smoke_village_editor_runner.tscn",
	"navigation": "res://tests/smoke_navigation_runner.tscn",
	"graphics": "res://tests/smoke_graphics_runner.tscn",
	"performance": "res://tests/smoke_performance_runner.tscn",
	"api_retry": "res://tests/smoke_api_retry_runner.tscn"
}

func _initialize() -> void:
	call_deferred("_start_runner")

func _start_runner() -> void:
	var args := OS.get_cmdline_user_args()
	var runner_name := str(args[0]) if not args.is_empty() else ""
	var runner_path := str(RUNNERS.get(runner_name, ""))
	if runner_path.is_empty():
		printerr("Usage: godot --headless --path <project> --script res://tests/smoke_harness.gd -- <runner>")
		printerr("Available runners: " + ", ".join(RUNNERS.keys()))
		quit(2)
		return
	var packed := load(runner_path) as PackedScene
	if packed == null:
		printerr("Could not load smoke runner: " + runner_path)
		quit(2)
		return
	print("Running smoke runner: " + runner_name)
	root.add_child(packed.instantiate())
