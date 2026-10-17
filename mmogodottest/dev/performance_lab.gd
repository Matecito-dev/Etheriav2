extends Node3D

var _instances: MultiMeshInstance3D
var _status: Label
var _active_count := 250
var _sample_elapsed := 0.0

func _ready() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#14241e")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#c6d2c5")
	environment.ambient_light_energy = 0.8
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-53, -30, 0)
	sun.light_energy = 1.4
	add_child(sun)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 210.0
	camera.far = 1000.0
	camera.position = Vector3(85, 125, 150)
	add_child(camera)
	camera.look_at(Vector3.ZERO, Vector3.UP)
	camera.current = true
	var ground := MeshInstance3D.new()
	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(220, 220)
	ground.mesh = ground_mesh
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color("#526646")
	ground_material.roughness = 1.0
	ground.material_override = ground_material
	add_child(ground)
	_instances = MultiMeshInstance3D.new()
	_instances.name = "Instancias de prueba"
	add_child(_instances)
	_set_instance_count(_active_count)
	_build_overlay()

func _process(delta: float) -> void:
	_sample_elapsed += delta
	if _sample_elapsed < 0.5:
		return
	_sample_elapsed = 0.0
	_update_status()

func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 14)
	panel.custom_minimum_size = Vector2(370, 112)
	layer.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	panel.add_child(column)
	var title := Label.new()
	title.text = "ETHERIA · LABORATORIO DE RENDIMIENTO"
	title.add_theme_color_override("font_color", Color("#e5c67f"))
	column.add_child(title)
	var note := Label.new()
	note.text = "Escena sintética MultiMesh; no representa la aldea ni el World Map. F9/F10 en el juego mide escenas reales."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 12)
	column.add_child(note)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)
	var buttons := HBoxContainer.new()
	column.add_child(buttons)
	for count in [250, 1000, 5000]:
		var button := Button.new()
		button.text = "%s instancias" % _format_count(count)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_set_instance_count.bind(count))
		buttons.add_child(button)
	_update_status()

func _set_instance_count(count: int) -> void:
	_active_count = clampi(count, 1, 10000)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	var sphere := SphereMesh.new()
	sphere.radius = 0.62
	sphere.height = 1.5
	multimesh.mesh = sphere
	multimesh.instance_count = _active_count
	var columns := ceili(sqrt(float(_active_count)))
	for index in range(_active_count):
		var row := floori(float(index) / float(columns))
		var col := index % columns
		var x := (float(col) - float(columns - 1) * 0.5) * 2.1
		var z := (float(row) - float(columns - 1) * 0.5) * 2.1
		var y := 0.75 + sin(x * 0.12) * 0.16 + cos(z * 0.11) * 0.16
		multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY, Vector3(x, y, z)))
	_instances.multimesh = multimesh
	_update_status()

func _update_status() -> void:
	if not is_instance_valid(_status):
		return
	var fps := int(Performance.get_monitor(Performance.TIME_FPS))
	var objects := int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	var primitives := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var memory_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0
	var frame_summary := "P95/P99 n/d"
	var diagnostics := get_node_or_null("/root/EtheriaPerformance")
	if diagnostics != null:
		var snapshot: Dictionary = diagnostics.call("get_snapshot")
		var frame: Dictionary = snapshot.get("frame", {})
		if int(frame.get("count", 0)) > 0:
			frame_summary = "P95/P99 %.1f/%.1f ms" % [float(frame.get("p95_ms", 0.0)), float(frame.get("p99_ms", 0.0))]
	_status.text = "%s instancias sintéticas · %d FPS · %d objetos · %s primitivas · %.1f MB video · %s" % [_format_count(_active_count), fps, objects, _format_count(primitives), memory_mb, frame_summary]

func _format_count(value: int) -> String:
	if value >= 1000:
		var compact := String.num(float(value) / 1000.0, 1)
		return compact.trim_suffix(".0") + "k"
	return str(value)
