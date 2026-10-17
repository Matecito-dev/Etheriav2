extends Node3D

const SKY_SCENE := preload("res://shared/environment/sky/etheria_sky.tscn")
const TOWN_HALL_SCENE := preload("res://features/buildings/town_hall/town_hall.tscn")

var _sky_preview: Node
var _status: Label

func _ready() -> void:
	_sky_preview = SKY_SCENE.instantiate()
	_sky_preview.name = "Cielo Etheria editable"
	add_child(_sky_preview)
	var ground := MeshInstance3D.new()
	ground.name = "Suelo de iluminación"
	var plane := PlaneMesh.new()
	plane.size = Vector2(36, 36)
	ground.mesh = plane
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color("#526b42")
	ground_material.roughness = 0.95
	ground.material_override = ground_material
	add_child(ground)
	var hall := TOWN_HALL_SCENE.instantiate() as Node3D
	hall.name = "Ayuntamiento para probar luces"
	hall.position = Vector3(0, 0.1, 0)
	add_child(hall)
	var camera := Camera3D.new()
	camera.name = "Cámara de iluminación"
	camera.position = Vector3(10, 8, 13)
	camera.fov = 42.0
	add_child(camera)
	camera.look_at(Vector3(0, 1.5, 0), Vector3.UP)
	camera.current = true
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 14)
	panel.custom_minimum_size = Vector2(340, 82)
	overlay.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	panel.add_child(column)
	var title := Label.new()
	title.text = "ETHERIA · LABORATORIO DE ILUMINACIÓN"
	title.add_theme_color_override("font_color", Color("#e5c67f"))
	column.add_child(title)
	var buttons := HBoxContainer.new()
	column.add_child(buttons)
	for preset in [{"text": "Día", "hour": 12.0}, {"text": "Atardecer", "hour": 18.0}, {"text": "Noche", "hour": 0.0}]:
		var button := Button.new()
		button.text = str(preset["text"])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_set_preview_hour.bind(float(preset["hour"])))
		buttons.add_child(button)
	var shared_button := Button.new()
	shared_button.text = "Hora del servidor"
	shared_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shared_button.pressed.connect(_use_shared_clock)
	buttons.add_child(shared_button)
	_status = Label.new()
	_status.text = "1 · Día   2 · Atardecer   3 · Noche"
	_status.add_theme_color_override("font_color", Color("#e1ddcf"))
	column.add_child(_status)

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_1: _set_preview_hour(12.0)
		KEY_2: _set_preview_hour(18.0)
		KEY_3: _set_preview_hour(0.0)

func _set_preview_hour(hour: float) -> void:
	if is_instance_valid(_sky_preview):
		_sky_preview.call("set_preview_hour", hour)
		_status.text = "Hora de prueba: %02d:00 · 1 día · 2 atardecer · 3 noche" % int(hour)

func _use_shared_clock() -> void:
	if is_instance_valid(_sky_preview):
		_sky_preview.call("use_shared_clock")
		_status.text = "Usando la hora autoritativa que entrega el servidor."
