extends PanelContainer

signal closed
signal attack_requested(camp_id: String, units: Array)
signal scout_requested(camp_id: String)

const ATTACKABLE_UNITS := {
	"WARRIOR": "Guerrero",
	"ARCHER": "Arquero",
	"CAVALRY": "Caballería",
	"SIEGE": "Asedio",
	"SPY": "Espía",
}

var _camp: Dictionary = {}
var _city_units: Dictionary = {}
var _unit_pickers: Dictionary = {}
var _detail_label: Label
var _army_label: Label
var _reward_label: Label
var _error_label: Label

func configure(entity: Dictionary, city_snapshot: Dictionary) -> void:
	_camp = entity.duplicate(true)
	_city_units.clear()
	var city: Dictionary = city_snapshot.get("city", {}) if city_snapshot.get("city", {}) is Dictionary else {}
	var units: Variant = city.get("units", [])
	if units is Array:
		for unit_variant in units:
			if unit_variant is Dictionary:
				_city_units[str(unit_variant.get("type", ""))] = maxi(0, int(unit_variant.get("count", 0)))
	_build_ui()

func set_camp_detail(detail: Dictionary) -> void:
	if detail.is_empty():
		if is_instance_valid(_detail_label):
			_detail_label.text = "Nivel %s · %s · Poder estimado %s" % [str(_camp.get("level", 1)), str(_camp.get("archetype", "RAIDERS")).replace("_", " ").capitalize(), _format_number(_camp.get("estimatedPower", 0))]
		if is_instance_valid(_army_label): _army_label.text = "Consultando la composición del campamento…"
		if is_instance_valid(_reward_label): _reward_label.text = "La recompensa depende del resultado del combate."
		return
	var camp: Variant = detail.get("camp", {})
	if camp is Dictionary and not camp.is_empty():
		_camp.merge(camp, true)
	if is_instance_valid(_detail_label):
		_detail_label.text = "Nivel %s · %s · Poder estimado %s" % [
			str(_camp.get("level", 1)),
			str(_camp.get("archetype", "RAIDERS")).replace("_", " ").capitalize(),
			_format_number(_camp.get("estimatedPower", 0)),
		]
	var army: Dictionary = detail.get("army", {}) if detail.get("army", {}) is Dictionary else {}
	var army_units: Dictionary = army.get("units", {}) if army.get("units", {}) is Dictionary else {}
	var army_parts: Array[String] = []
	for unit_type in army_units:
		if int(army_units[unit_type]) > 0:
			army_parts.append(str(unit_type).replace("_", " ").capitalize() + " " + _format_number(army_units[unit_type]))
	if is_instance_valid(_army_label):
		_army_label.text = "Defensa · Poder %s\n%s" % [
			_format_number(army.get("power", _camp.get("estimatedPower", 0))),
			", ".join(PackedStringArray(army_parts)) if not army_parts.is_empty() else "No se recibió el detalle de tropas.",
		]
	var reward: Dictionary = detail.get("estimatedReward", {}) if detail.get("estimatedReward", {}) is Dictionary else {}
	var reward_parts: Array[String] = []
	for resource in ["gold", "wood", "stone", "food"]:
		if reward.has(resource): reward_parts.append("%s %s" % [resource.capitalize(), _format_number(reward[resource])])
	if is_instance_valid(_reward_label):
		_reward_label.text = "Recompensa estimada · " + (" · ".join(PackedStringArray(reward_parts)) if not reward_parts.is_empty() else "se calcula al resolver")

func set_error(message: String) -> void:
	if is_instance_valid(_error_label):
		_error_label.text = message
		_error_label.add_theme_color_override("font_color", Color("#ff9d82"))

func set_notice(message: String) -> void:
	if is_instance_valid(_error_label):
		_error_label.text = message
		_error_label.add_theme_color_override("font_color", Color("#b4d8ab"))

func _build_ui() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.055, 0.05, 0.97)
	style.border_color = Color("#a98239")
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	add_theme_stylebox_override("panel", style)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 7)
	add_child(root)
	var heading := HBoxContainer.new()
	root.add_child(heading)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(38, 38)
	icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var icon_path := "res://assets/ui/etheria/icons/game-icons/lorc/campfire.svg"
	if ResourceLoader.exists(icon_path): icon.texture = load(icon_path) as Texture2D
	heading.add_child(icon)
	var title := Label.new()
	title.text = str(_camp.get("name", "Campamento bárbaro"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 17)
	heading.add_child(title)
	var close := Button.new()
	close.text = "×"
	close.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close)
	_detail_label = _new_label("Consultando detalles del campamento…", root)
	_army_label = _new_label("", root)
	_army_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reward_label = _new_label("", root)
	_reward_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var separator := HSeparator.new()
	root.add_child(separator)
	var units_title := _new_label("UNIDADES PARA LA MARCHA", root)
	units_title.add_theme_color_override("font_color", Color("#d3b464"))
	var scout_hint := _new_label("Reconocer un campamento siempre consume un espía.", root)
	scout_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var units_scroll := ScrollContainer.new()
	units_scroll.custom_minimum_size.y = 112.0 if get_viewport().get_visible_rect().size.y < 500.0 else 154.0
	units_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	units_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(units_scroll)
	var units_list := VBoxContainer.new()
	units_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	units_list.add_theme_constant_override("separation", 2)
	units_scroll.add_child(units_list)
	for unit_type in ATTACKABLE_UNITS:
		var row := HBoxContainer.new()
		units_list.add_child(row)
		var name := Label.new()
		var available := int(_city_units.get(unit_type, 0))
		name.text = "%s · disponibles %s" % [ATTACKABLE_UNITS[unit_type], _format_number(available)]
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.add_theme_color_override("font_color", Color("#e9e1cf"))
		row.add_child(name)
		var amount := SpinBox.new()
		amount.min_value = 0
		amount.max_value = available
		amount.step = 1
		amount.value = 0
		amount.custom_minimum_size.x = 96
		amount.editable = available > 0
		row.add_child(amount)
		_unit_pickers[unit_type] = amount
	_error_label = _new_label("", root)
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.add_theme_color_override("font_color", Color("#ff9d82"))
	var actions := HBoxContainer.new()
	root.add_child(actions)
	var scout := Button.new()
	scout.text = "Reconocer · 1 espía"
	scout.disabled = int(_city_units.get("SPY", 0)) < 1
	scout.tooltip_text = "El reconocimiento de un campamento consume siempre un espía."
	scout.pressed.connect(func() -> void: scout_requested.emit(str(_camp.get("id", ""))))
	actions.add_child(scout)
	var attack := Button.new()
	attack.text = "Enviar marcha"
	attack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	attack.pressed.connect(_submit_attack)
	actions.add_child(attack)
	var cancel := Button.new()
	cancel.text = "Cerrar"
	cancel.pressed.connect(func() -> void: closed.emit())
	actions.add_child(cancel)
	set_camp_detail({})

func _submit_attack() -> void:
	var units: Array = []
	for unit_type in _unit_pickers:
		var count := int((_unit_pickers[unit_type] as SpinBox).value)
		if count > 0: units.append({"type": unit_type, "count": count})
	if units.is_empty():
		set_error("Selecciona al menos una unidad para enviar la marcha.")
		return
	set_error("")
	attack_requested.emit(str(_camp.get("id", "")), units)

func _new_label(text_value: String, parent: Control) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_color_override("font_color", Color("#d9d0bc"))
	parent.add_child(label)
	return label

func _format_number(value: Variant) -> String:
	return String.num_int64(int(value)) if value is int or value is float else str(value)
