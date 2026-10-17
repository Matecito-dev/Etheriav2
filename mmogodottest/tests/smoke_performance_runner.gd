extends Node

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var diagnostics := get_node_or_null("/root/EtheriaPerformance")
	if diagnostics == null:
		push_error("Performance diagnostics autoload is missing.")
		get_tree().quit(1)
		return
	diagnostics.call("set_collection_enabled", true)
	for _frame in range(45):
		await get_tree().process_frame
	diagnostics.call("record_api_request", "GET", "https://api.example.test/world/terrain/chunks/12/16?worldId=private-secret", 200, 42.5, 1024, false)
	diagnostics.call("record_timing", "smoke.stage", 12.5, {"case": "safe"})
	diagnostics.call("record_counter", "smoke.counter", 2)
	diagnostics.call("set_gauge", "smoke.gauge", 3.0)
	# Headless mode does not publish rendered frame deltas. Exercise the same bounded
	# sampler with deterministic synthetic samples; device reports still use real deltas.
	for index in range(45):
		diagnostics.call("_record_frame_sample", 14.0 + float(index % 7))
	var snapshot: Dictionary = diagnostics.call("get_snapshot")
	var frame: Dictionary = snapshot.get("frame", {})
	if str(snapshot.get("schema", "")) != "etheria-performance-v1" or int(frame.get("count", 0)) < 30:
		push_error("Performance snapshot did not retain the rolling frame samples.")
		get_tree().quit(1)
		return
	if float(frame.get("p99_ms", 0.0)) < float(frame.get("p50_ms", 0.0)) or frame.get("gpu_time_ms", "missing") != null:
		push_error("Frame percentiles or Compatibility GPU availability were reported incorrectly.")
		get_tree().quit(1)
		return
	var api: Dictionary = snapshot.get("api", {})
	var routes: Array = api.get("by_route", [])
	if routes.is_empty() or str(routes[0].get("route", "")).contains("private-secret") or str(routes[0].get("route", "")) != "GET /world/terrain/chunks/:id/:id":
		push_error("API diagnostics exposed a query value or failed to normalize the route.")
		get_tree().quit(1)
		return
	if not snapshot.get("timings", {}).has("smoke.stage") or int(snapshot.get("counters", {}).get("smoke.counter", 0)) != 2:
		push_error("Stage timing or counters were missing from the performance snapshot.")
		get_tree().quit(1)
		return
	var report_path := str(diagnostics.call("export_report"))
	if report_path.is_empty() or not FileAccess.file_exists(report_path):
		push_error("Performance JSON export did not produce a report.")
		get_tree().quit(1)
		return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(report_path))
	print("Performance diagnostics smoke OK: frame P50/P95/P99, route redaction, stage timings and JSON export.")
	get_tree().quit()
