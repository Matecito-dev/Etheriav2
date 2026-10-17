extends PanelContainer

signal closed
signal load_requested(section: String)
signal wonder_attack_requested(units: Array)

var _snapshot: Dictionary = {}
var _section := "events"
var _clock_offset_seconds := 0.0
var _events_data: Dictionary = {}
var _wonder_data: Dictionary = {}
var _status: Label
var _events_page: VBoxContainer
var _wonder_page: VBoxContainer
var _events_list: VBoxContainer
var _holder: Label
var _control_progress: ProgressBar
var _unit_picker: OptionButton
var _unit_count: SpinBox
var _owned_units: Dictionary = {}
var _timer: Timer

const ETHERIA_PROGRESS_BAR_SCENE := preload("res://shared/ui/components/etheria_progress_bar.tscn")
const UNIT_LABELS := {"WARRIOR": "Guerrero", "ARCHER": "Arquero", "CAVALRY": "Caballería", "SIEGE": "Asedio", "SPY": "Espía", "PIKEMAN": "Piquero", "CROSSBOWMAN": "Ballestero", "CATAPULT": "Catapulta"}

func configure(snapshot: Dictionary, initial_section: String, clock_offset_seconds: float) -> void:
	_snapshot = snapshot.duplicate(true)
	_section = "wonder" if initial_section == "wonder" else "events"
	_clock_offset_seconds = clock_offset_seconds
	_build_ui()
	_show_section()
	load_requested.emit(_section)

func current_section() -> String:
	return _section

func set_events(data: Dictionary) -> void:
	_events_data = data
	_render_events()

func set_wonder(data: Dictionary) -> void:
	_wonder_data = data
	_render_wonder()

func set_error(message: String) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#ff9d82"))

func set_notice(message: String) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#b4d8ab"))

func _build_ui() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.055, 0.05, 0.98)
	style.border_color = Color("#a98239")
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 9
	style.content_margin_bottom = 9
	add_theme_stylebox_override("panel", style)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 7)
	add_child(root)
	var heading := HBoxContainer.new()
	root.add_child(heading)
	var title := Label.new()
	title.text = "MUNDO Y EVENTOS"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	root.add_child(tabs)
	for section in ["events", "wonder"]:
		var button := Button.new()
		button.text = "Eventos" if section == "events" else "La Maravilla"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_select_section.bind(section))
		tabs.add_child(button)
	_status = Label.new()
	_status.text = "Cargando…"
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	scroll.add_child(content)
	_events_page = VBoxContainer.new()
	_events_page.add_theme_constant_override("separation", 6)
	content.add_child(_events_page)
	_wonder_page = _build_wonder_page()
	content.add_child(_wonder_page)
	_timer = Timer.new()
	_timer.wait_time = 30.0
	_timer.autostart = true
	_timer.timeout.connect(_render_events)
	add_child(_timer)
	_render_events()
	_render_wonder()

func _build_wonder_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	_holder = Label.new()
	_holder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_holder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_holder.add_theme_color_override("font_color", Color("#f0d390"))
	page.add_child(_holder)
	_control_progress = ETHERIA_PROGRESS_BAR_SCENE.instantiate() as ProgressBar
	_control_progress.min_value = 0
	_control_progress.max_value = 7
	_control_progress.show_percentage = false
	_control_progress.custom_minimum_size.y = 14
	page.add_child(_control_progress)
	var instruction := Label.new()
	instruction.text = "Elegí una unidad y una cantidad. La batalla y sus pérdidas las resuelve el servidor."
	instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instruction.add_theme_color_override("font_color", Color("#aeb6a9"))
	page.add_child(instruction)
	var attack_row := HBoxContainer.new()
	attack_row.add_theme_constant_override("separation", 6)
	page.add_child(attack_row)
	_unit_picker = OptionButton.new()
	_unit_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	var units: Variant = city.get("units", [])
	if units is Array:
		for unit_variant in units:
			if not unit_variant is Dictionary: continue
			var unit: Dictionary = unit_variant
			var unit_type := str(unit.get("type", ""))
			var count := int(unit.get("count", 0))
			if count <= 0: continue
			_owned_units[unit_type] = count
			_unit_picker.add_item("%s · %d" % [str(UNIT_LABELS.get(unit_type, unit_type.capitalize())), count])
			_unit_picker.set_item_metadata(_unit_picker.item_count - 1, unit_type)
	attack_row.add_child(_unit_picker)
	_unit_count = SpinBox.new()
	_unit_count.min_value = 1
	_unit_count.max_value = 1
	_unit_count.step = 1
	_unit_count.value = 1
	_unit_count.custom_minimum_size.x = 80
	attack_row.add_child(_unit_count)
	_unit_picker.item_selected.connect(_on_unit_selected)
	var attack := Button.new()
	attack.text = "Atacar"
	attack.disabled = _unit_picker.item_count == 0
	attack.pressed.connect(_submit_wonder_attack)
	page.add_child(attack)
	page.add_child(_muted("Se requiere pertenecer a una alianza. Los requisitos, la composición enemiga y el resultado los verifica el servidor."))
	return page

func _select_section(section: String) -> void:
	_section = "wonder" if section == "wonder" else "events"
	_show_section()
	load_requested.emit(_section)

func _show_section() -> void:
	if not is_instance_valid(_events_page): return
	_events_page.visible = _section == "events"
	_wonder_page.visible = _section == "wonder"

func _render_events() -> void:
	if not is_instance_valid(_events_page): return
	for child in _events_page.get_children(): child.queue_free()
	var current: Variant = _events_data.get("current")
	var today: Variant = _events_data.get("today")
	if current is Dictionary:
		_events_page.add_child(_event_card(current, true, "ACTIVO"))
	elif today is Dictionary:
		var starts_at := str(today.get("startsAt", ""))
		_events_page.add_child(_event_card(today, false, "HOY · 20:00 UTC" if not starts_at.is_empty() else "HOY"))
	var schedule: Variant = _events_data.get("schedule", [])
	if schedule is Array:
		var sorted: Array = schedule.duplicate()
		sorted.sort_custom(func(a: Variant, b: Variant) -> bool: return int(a.get("dayOfWeek", 0)) < int(b.get("dayOfWeek", 0)) if a is Dictionary and b is Dictionary else false)
		for event_variant in sorted:
			if not event_variant is Dictionary: continue
			var event: Dictionary = event_variant
			if current is Dictionary and str(event.get("id", "")) == str(current.get("id", "")): continue
			if today is Dictionary and str(event.get("id", "")) == str(today.get("id", "")): continue
			_events_page.add_child(_event_card(event, false, _weekday(int(event.get("dayOfWeek", 0))) + " · 20:00 UTC"))
	if _events_page.get_child_count() == 0:
		_events_page.add_child(_muted("No se pudo cargar el calendario de eventos."))
	_status.text = "Los efectos se aplican en el servidor durante su horario activo."
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))

func _event_card(event: Dictionary, active: bool, badge: String) -> Control:
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.17, 0.13, 0.065, 0.98) if active else Color(0.08, 0.11, 0.09, 0.92)
	style.border_color = Color("#d5af56") if active else Color("#34413a")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	card.add_theme_stylebox_override("panel", style)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 3)
	card.add_child(stack)
	var heading := HBoxContainer.new()
	stack.add_child(heading)
	var name := Label.new()
	name.text = str(event.get("name", "Evento"))
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.add_theme_color_override("font_color", Color("#f0d390"))
	name.add_theme_font_size_override("font_size", 15)
	heading.add_child(name)
	var time := Label.new()
	time.text = badge
	time.add_theme_color_override("font_color", Color("#dfc785"))
	time.add_theme_font_size_override("font_size", 10)
	heading.add_child(time)
	var summary := Label.new()
	summary.text = str(event.get("summary", ""))
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_color_override("font_color", Color("#c8c1b2"))
	stack.add_child(summary)
	return card

func _render_wonder() -> void:
	if not is_instance_valid(_holder): return
	var wonder: Variant = _wonder_data.get("wonder", {})
	if not wonder is Dictionary:
		_holder.text = "No se pudo leer el estado de La Maravilla."
		return
	var alliance_name := str(wonder.get("holderAllianceName", ""))
	if alliance_name.is_empty():
		_holder.text = "La Maravilla no tiene alianza controladora."
	else:
		_holder.text = "%s controla La Maravilla desde %s" % [alliance_name, str(wonder.get("holderCityName", "su ciudad"))]
	var days_to_win := maxi(1, int(wonder.get("daysToWin", 7)))
	_control_progress.max_value = days_to_win
	_control_progress.call("configure", float(wonder.get("daysControlled", 0)), float(days_to_win), Color("#d3a94e"))
	_holder.text += "\nControl: %d / %d días" % [int(wonder.get("daysControlled", 0)), days_to_win]

func _on_unit_selected(index: int) -> void:
	if index < 0 or index >= _unit_picker.item_count: return
	var unit_type := str(_unit_picker.get_item_metadata(index))
	_unit_count.max_value = maxf(1.0, float(_owned_units.get(unit_type, 1)))
	_unit_count.value = minf(_unit_count.value, _unit_count.max_value)

func _submit_wonder_attack() -> void:
	if _unit_picker.item_count == 0 or _unit_picker.selected < 0: return
	var unit_type := str(_unit_picker.get_item_metadata(_unit_picker.selected))
	var count := int(_unit_count.value)
	if count < 1 or count > int(_owned_units.get(unit_type, 0)):
		set_error("La cantidad supera las unidades disponibles.")
		return
	wonder_attack_requested.emit([{"type": unit_type, "count": count}])

func _weekday(day: int) -> String:
	return ["Domingo", "Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado"][clampi(day, 0, 6)]

func _muted(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#aeb6a9"))
	return label
