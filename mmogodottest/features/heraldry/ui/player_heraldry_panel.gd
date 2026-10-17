extends PanelContainer

signal closed
signal save_requested(config: Dictionary)

const SHAPE_OPTIONS := [["heater", "Clásico"], ["round", "Redondo"], ["kite", "En punta"], ["banner", "Gonfalón"]]
const PATTERN_OPTIONS := [["solid", "Liso"], ["diagonal", "Banda"], ["perPale", "Partido"], ["perFess", "Cortado"], ["quartered", "Cuartelado"], ["chevron", "Chevron"]]
const SYMBOL_OPTIONS := [["wolf", "Lobo"], ["eagle", "Águila"], ["dragon", "Dragón"], ["castle", "Castillo"], ["sword", "Espada"], ["crown", "Corona"], ["axe", "Hacha"], ["tree", "Árbol"], ["star", "Estrella"]]

var _seed := "etheria"
var _draft: Dictionary = {}
var _status: Label
var _save_button: Button
var _pickers: Dictionary = {}
var _color_buttons: Dictionary = {}
var _shield_preview: TextureRect
var _banner_preview: TextureRect
var _busy := false

func configure(value: Variant, seed: String) -> void:
	_seed = seed if not seed.is_empty() else "etheria"
	_draft = EtheriaHeraldry.normalize_config(value, _seed)
	if is_node_ready():
		_sync_controls()

func _ready() -> void:
	_build_ui()
	_sync_controls()

func _build_ui() -> void:
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.025, 0.055, 0.05, 0.98)
	panel_style.border_color = Color("#a98239")
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(14)
	panel_style.content_margin_left = 16
	panel_style.content_margin_right = 16
	panel_style.content_margin_top = 12
	panel_style.content_margin_bottom = 12
	add_theme_stylebox_override("panel", panel_style)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	var heading := HBoxContainer.new()
	root.add_child(heading)
	var title := Label.new()
	title.text = "HERÁLDICA DEL JUGADOR"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close_button := Button.new()
	close_button.text = "Cerrar"
	close_button.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close_button)

	var help := Label.new()
	help.text = "Este escudo identifica tu perfil. La misma configuración se usa en la bandera de tu ciudad."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(help)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	scroll.add_child(content)

	var previews := HBoxContainer.new()
	previews.alignment = BoxContainer.ALIGNMENT_CENTER
	previews.add_theme_constant_override("separation", 30)
	content.add_child(previews)
	_shield_preview = _add_preview(previews, "Perfil", "shield")
	_banner_preview = _add_preview(previews, "Ciudad", "city-banner")

	_add_picker(content, "Forma del escudo", "shape", SHAPE_OPTIONS)
	_add_picker(content, "Diseño", "pattern", PATTERN_OPTIONS)
	_add_picker(content, "Símbolo", "symbol", SYMBOL_OPTIONS)
	_add_color_palette(content, "Color principal", "primaryColor")
	_add_color_palette(content, "Color secundario", "secondaryColor")

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	root.add_child(footer)
	_status = Label.new()
	_status.text = "Los cambios se guardan en tu cuenta."
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	footer.add_child(_status)
	_save_button = Button.new()
	_save_button.text = "Guardar escudo"
	_save_button.pressed.connect(_submit)
	footer.add_child(_save_button)

func _add_preview(parent: HBoxContainer, title_text: String, display: String) -> TextureRect:
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(stack)
	var preview := TextureRect.new()
	preview.custom_minimum_size = Vector2(78, 88)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.set_meta("heraldry_display", display)
	stack.add_child(preview)
	var label := Label.new()
	label.text = title_text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color("#d8c89f"))
	stack.add_child(label)
	return preview

func _add_picker(parent: VBoxContainer, label_text: String, field: String, options: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size.x = 142
	label.add_theme_color_override("font_color", Color("#e9e1cf"))
	row.add_child(label)
	var picker := OptionButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.custom_minimum_size.y = 38
	for index in range(options.size()):
		var option: Array = options[index]
		picker.add_item(str(option[1]))
		picker.set_item_metadata(index, str(option[0]))
	row.add_child(picker)
	picker.item_selected.connect(_on_picker_selected.bind(field, picker))
	_pickers[field] = picker

func _add_color_palette(parent: VBoxContainer, label_text: String, field: String) -> void:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 4)
	parent.add_child(section)
	var label := Label.new()
	label.text = label_text
	label.add_theme_color_override("font_color", Color("#e9e1cf"))
	section.add_child(label)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	section.add_child(grid)
	var buttons: Array[Button] = []
	for color_value in EtheriaHeraldry.COLORS:
		var color_button := Button.new()
		color_button.custom_minimum_size = Vector2(30, 28)
		color_button.tooltip_text = str(color_value)
		color_button.toggle_mode = true
		color_button.pressed.connect(_on_color_selected.bind(str(color_value), field))
		grid.add_child(color_button)
		buttons.append(color_button)
	_color_buttons[field] = buttons

func _on_picker_selected(index: int, field: String, picker: OptionButton) -> void:
	if index < 0 or index >= picker.item_count:
		return
	_draft[field] = str(picker.get_item_metadata(index))
	_refresh_previews()
	_status.text = "Cambios sin guardar."

func _on_color_selected(color_value: String, field: String) -> void:
	_draft[field] = color_value
	_sync_controls()
	_status.text = "Cambios sin guardar."

func _sync_controls() -> void:
	for field in _pickers:
		var picker := _pickers[field] as OptionButton
		var selected := -1
		for index in range(picker.item_count):
			if str(picker.get_item_metadata(index)) == str(_draft.get(field, "")):
				selected = index
				break
		if selected >= 0:
			picker.select(selected)
	for field in _color_buttons:
		var chosen := str(_draft.get(field, ""))
		var buttons: Array = _color_buttons[field]
		for index in range(buttons.size()):
			var button := buttons[index] as Button
			var color_value := str(EtheriaHeraldry.COLORS[index])
			button.button_pressed = color_value == chosen
			var swatch_style := StyleBoxFlat.new()
			swatch_style.bg_color = Color(color_value)
			swatch_style.border_color = Color("#fff1c5") if color_value == chosen else Color("#626657")
			swatch_style.set_border_width_all(2 if color_value == chosen else 1)
			swatch_style.set_corner_radius_all(6)
			button.add_theme_stylebox_override("normal", swatch_style)
			button.add_theme_stylebox_override("hover", swatch_style)
			button.add_theme_stylebox_override("pressed", swatch_style)
	_refresh_previews()
	if is_instance_valid(_save_button):
		_save_button.disabled = _busy

func _refresh_previews() -> void:
	if not is_instance_valid(_shield_preview) or not is_instance_valid(_banner_preview):
		return
	_shield_preview.texture = EtheriaHeraldry.emblem_texture(_draft, _seed, "shield", 192)
	_banner_preview.texture = EtheriaHeraldry.emblem_texture(_draft, _seed, "city-banner", 192)

func _submit() -> void:
	if _busy:
		return
	_busy = true
	_save_button.disabled = true
	_status.text = "Guardando en el servidor…"
	_status.add_theme_color_override("font_color", Color("#e5c979"))
	save_requested.emit(_draft.duplicate(true))

func set_saving(value: bool) -> void:
	_busy = value
	if is_instance_valid(_save_button):
		_save_button.disabled = value

func set_error(message: String) -> void:
	set_saving(false)
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#ff9d82"))

func set_saved(value: Variant) -> void:
	_draft = EtheriaHeraldry.normalize_config(value, _seed)
	_busy = false
	_sync_controls()
	_status.text = "Escudo guardado en tu cuenta."
	_status.add_theme_color_override("font_color", Color("#9fe1b5"))
