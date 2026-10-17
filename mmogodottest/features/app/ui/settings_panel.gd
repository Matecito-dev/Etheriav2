extends PanelContainer

signal closed
signal heraldry_editor_requested
signal village_design_editor_requested

const CHANNELS := [
	{"id": "master", "label": "General"},
	{"id": "music", "label": "Música"},
	{"id": "ambient", "label": "Ambiente"},
	{"id": "building", "label": "Aldea y edificios"},
	{"id": "units", "label": "Unidades"},
	{"id": "combat", "label": "Combate"},
	{"id": "ui", "label": "Interfaz"},
]

var _quality_selector: OptionButton
var _quality_description: Label
var _adaptive_resolution_toggle: CheckButton

func _ready() -> void:
	_build_ui()
	var graphics_manager := _graphics_manager()
	if graphics_manager != null and not graphics_manager.is_connected("quality_changed", _on_quality_changed):
		graphics_manager.connect("quality_changed", _on_quality_changed)

func _exit_tree() -> void:
	var graphics_manager := _graphics_manager()
	if graphics_manager != null and graphics_manager.is_connected("quality_changed", _on_quality_changed):
		graphics_manager.disconnect("quality_changed", _on_quality_changed)

func _build_ui() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.055, 0.05, 0.97)
	style.border_color = Color("#a98239")
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	add_theme_stylebox_override("panel", style)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	var heading := HBoxContainer.new()
	root.add_child(heading)
	var title := Label.new()
	title.text = "AJUSTES"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close)
	var help := Label.new()
	help.text = "Preferencias de gráficos y audio guardadas en este dispositivo."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(help)
	var heraldry_button := Button.new()
	heraldry_button.text = "Editar escudo del jugador"
	heraldry_button.custom_minimum_size.y = 38
	heraldry_button.pressed.connect(func() -> void: heraldry_editor_requested.emit())
	root.add_child(heraldry_button)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var channels := VBoxContainer.new()
	channels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	channels.add_theme_constant_override("separation", 4)
	scroll.add_child(channels)
	_add_graphics_quality_row(channels)
	var audio_manager := _audio_manager()
	var preferences: Dictionary = audio_manager.call("get_preferences") if audio_manager != null else {}
	for channel in CHANNELS:
		_add_channel_row(channels, preferences, str(channel.id), str(channel.label))
	var sky_credits := RichTextLabel.new()
	sky_credits.bbcode_enabled = true
	sky_credits.fit_content = true
	sky_credits.scroll_active = false
	sky_credits.custom_minimum_size.y = 72.0
	sky_credits.text = "Cielo Sky3D por Cory Petkovsek, J. Cuéllar y colaboradores ([url=https://github.com/TokisanGames/Sky3D]MIT[/url]). The Milky Way panorama de ESO/S. Brunier, CC BY 4.0; StarField.jpg es una versión modificada ([url=https://www.eso.org/public/images/eso0932a/]fuente[/url] · [url=https://creativecommons.org/licenses/by/4.0/]licencia[/url]). MoonMap de GPoSM ([url=https://opensource.org/license/mit]MIT[/url])."
	sky_credits.meta_clicked.connect(func(meta: Variant) -> void: OS.shell_open(str(meta)))
	channels.add_child(sky_credits)
	var muted := CheckButton.new()
	muted.text = "Silenciar todo"
	muted.button_pressed = bool(preferences.get("muted", false))
	muted.toggled.connect(func(value: bool) -> void:
		var manager := _audio_manager()
		if manager != null:
			manager.call("set_muted", value))
	root.add_child(muted)
	var attribution := Label.new()
	attribution.text = "Efectos CC0 · variaciones de construcción, madera, piedra, campanas y combate."
	attribution.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	attribution.add_theme_color_override("font_color", Color("#c2c7b8"))
	root.add_child(attribution)

func _add_graphics_quality_row(parent: VBoxContainer) -> void:
	var graphics_manager := _graphics_manager()
	if graphics_manager == null:
		return
	var heading := Label.new()
	heading.text = "CALIDAD GRÁFICA"
	heading.add_theme_color_override("font_color", Color("#f0d390"))
	parent.add_child(heading)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var label := Label.new()
	label.text = "Nivel"
	label.custom_minimum_size.x = 112
	label.add_theme_color_override("font_color", Color("#e9e1cf"))
	row.add_child(label)
	_quality_selector = OptionButton.new()
	_quality_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var qualities := ["low", "medium", "high"]
	for quality in qualities:
		_quality_selector.add_item(str(graphics_manager.call("get_quality_label", str(quality))))
		_quality_selector.set_item_metadata(_quality_selector.item_count - 1, quality)
		if str(quality) == str(graphics_manager.call("get_quality")):
			_quality_selector.select(_quality_selector.item_count - 1)
	row.add_child(_quality_selector)
	_quality_selector.item_selected.connect(_on_quality_selected.bind(_quality_selector))
	_quality_description = Label.new()
	_quality_description.text = str(graphics_manager.call("get_quality_description"))
	_quality_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quality_description.add_theme_color_override("font_color", Color("#aeb6a9"))
	parent.add_child(_quality_description)
	_adaptive_resolution_toggle = CheckButton.new()
	_adaptive_resolution_toggle.text = "Resolución 3D automática"
	_adaptive_resolution_toggle.tooltip_text = "Desactivada por defecto. Solo reduce la escala si la carga de scripts y física no parece ser el límite; requiere una GPU compatible con el escalado del viewport."
	_adaptive_resolution_toggle.button_pressed = bool(graphics_manager.call("is_adaptive_resolution_enabled"))
	_adaptive_resolution_toggle.toggled.connect(func(enabled: bool) -> void: graphics_manager.call("set_adaptive_resolution_enabled", enabled))
	parent.add_child(_adaptive_resolution_toggle)

func _on_quality_selected(index: int, selector: OptionButton) -> void:
	var quality := str(selector.get_item_metadata(index))
	var graphics_manager := _graphics_manager()
	if graphics_manager == null:
		return
	if not bool(graphics_manager.call("set_quality", quality)):
		for option_index in range(selector.item_count):
			if str(selector.get_item_metadata(option_index)) == str(graphics_manager.call("get_quality")):
				selector.select(option_index)
				break

func _on_quality_changed(quality: String) -> void:
	var graphics_manager := _graphics_manager()
	if graphics_manager == null:
		return
	if is_instance_valid(_quality_description):
		_quality_description.text = str(graphics_manager.call("get_quality_description", quality))
	if is_instance_valid(_quality_selector):
		for index in range(_quality_selector.item_count):
			if str(_quality_selector.get_item_metadata(index)) == quality:
				_quality_selector.select(index)
				break

func _add_channel_row(parent: VBoxContainer, preferences: Dictionary, channel: String, label_text: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	parent.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size.x = 112
	label.add_theme_color_override("font_color", Color("#e9e1cf"))
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = float(preferences.get(channel, 0.5))
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var value_label := Label.new()
	value_label.custom_minimum_size.x = 42
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.add_theme_color_override("font_color", Color("#d3b464"))
	row.add_child(value_label)
	_update_value_label(value_label, slider.value)
	slider.value_changed.connect(_on_volume_changed.bind(channel, value_label))

func _on_volume_changed(value: float, channel: String, value_label: Label) -> void:
	var audio_manager := _audio_manager()
	if audio_manager != null:
		audio_manager.call("set_volume", channel, value)
	_update_value_label(value_label, value)

func _update_value_label(label: Label, value: float) -> void:
	label.text = "%d%%" % roundi(value * 100.0)

func _graphics_manager() -> Node:
	var tree := get_tree()
	return tree.root.get_node_or_null("EtheriaGraphics") if tree != null and tree.root != null else null

func _audio_manager() -> Node:
	var tree := get_tree()
	return tree.root.get_node_or_null("EtheriaAudio") if tree != null and tree.root != null else null
