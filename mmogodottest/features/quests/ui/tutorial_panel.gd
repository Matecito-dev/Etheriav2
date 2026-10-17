extends PanelContainer

signal closed
signal step_refresh_requested
signal advance_requested
signal complete_requested

const STEPS := [
	{"title": "¡Bienvenido a Etheria!", "body": "Esta es tu aldea. Construye edificios, entrena tropas y domina el mundo."},
	{"title": "Construye una Granja", "body": "Selecciona la Granja y mejórala para producir más comida para tus tropas."},
	{"title": "Entrena tropas", "body": "En el Cuartel puedes reclutar unidades para defenderte y atacar."},
	{"title": "Explora el mapa", "body": "Abre el Mapa Mundial para ver otros reinos, explorar y coordinar con aliados."},
]

var _step := 0
var _step_label: Label
var _title_label: Label
var _body_label: Label
var _status: Label
var _next_button: Button
var _skip_button: Button

func configure() -> void:
	_build_ui()
	_render()
	step_refresh_requested.emit()

func set_step(data: Dictionary) -> void:
	_step = clampi(int(data.get("step", 0)), 0, STEPS.size())
	_status.text = "Progreso guardado en tu cuenta."
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	_render()

func set_error(message: String) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#ff9d82"))

func _build_ui() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.055, 0.05, 0.98)
	style.border_color = Color("#a98239")
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	add_theme_stylebox_override("panel", style)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	add_child(root)
	var header := HBoxContainer.new()
	root.add_child(header)
	var heading := Label.new()
	heading.text = "GUÍA DE ETHERIA"
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_color_override("font_color", Color("#f0d390"))
	heading.add_theme_font_size_override("font_size", 18)
	header.add_child(heading)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(func() -> void: closed.emit())
	header.add_child(close)
	_step_label = Label.new()
	_step_label.add_theme_color_override("font_color", Color("#cbb66d"))
	root.add_child(_step_label)
	_title_label = Label.new()
	_title_label.add_theme_color_override("font_color", Color("#f7edcf"))
	_title_label.add_theme_font_size_override("font_size", 20)
	root.add_child(_title_label)
	_body_label = Label.new()
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_label.custom_minimum_size.y = 54
	_body_label.add_theme_color_override("font_color", Color("#c8c1b2"))
	root.add_child(_body_label)
	_status = Label.new()
	_status.text = "Consultando el progreso…"
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(_status)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 8)
	root.add_child(actions)
	_skip_button = Button.new()
	_skip_button.text = "Saltar tutorial"
	_skip_button.pressed.connect(func() -> void: complete_requested.emit())
	actions.add_child(_skip_button)
	_next_button = Button.new()
	_next_button.text = "Siguiente →"
	_next_button.pressed.connect(_advance)
	actions.add_child(_next_button)

func _advance() -> void:
	if _step >= STEPS.size() - 1:
		complete_requested.emit()
	else:
		advance_requested.emit()

func _render() -> void:
	if not is_instance_valid(_step_label): return
	if _step >= STEPS.size():
		_step_label.text = "COMPLETADO"
		_title_label.text = "¡Tu aventura empieza ahora!"
		_body_label.text = "Puedes volver a esta guía cuando quieras desde el HUD."
		_next_button.visible = false
		_skip_button.visible = false
		return
	var step: Dictionary = STEPS[_step]
	_step_label.text = "PASO %d / %d" % [_step + 1, STEPS.size()]
	_title_label.text = str(step.get("title", ""))
	_body_label.text = str(step.get("body", ""))
	_next_button.text = "¡Empezar!" if _step == STEPS.size() - 1 else "Siguiente →"
	_next_button.visible = true
	_skip_button.visible = true
