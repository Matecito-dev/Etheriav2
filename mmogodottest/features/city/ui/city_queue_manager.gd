extends PanelContainer

signal closed
signal cancel_requested(kind: String, queue_id: String)

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")
const SLOT_COUNT := 3
const BUILDING_NAMES := {
	"TOWN_HALL": "Ayuntamiento", "GOLD_MINE": "Mina de oro", "LUMBER_MILL": "Aserradero",
	"QUARRY": "Cantera", "FARM": "Granja", "BARRACKS": "Cuartel", "STABLE": "Establo",
	"ALLIANCE_CENTER": "Centro de alianzas", "LIBRARY": "Biblioteca", "STORAGE": "Almacén",
	"TOWER": "Torre", "MARKET": "Mercado"
}
const UNIT_NAMES := {
	"WARRIOR": "Guerrero", "ARCHER": "Arquero", "CAVALRY": "Caballería", "SIEGE": "Arma de asedio",
	"SPY": "Espía", "PIKEMAN": "Piquero", "CROSSBOWMAN": "Ballestero", "CATAPULT": "Catapulta"
}

var _snapshot: Dictionary = {}
var _clock_offset_seconds := 0.0
var _row_states: Array[Dictionary] = []
var _clock: Timer


func configure(snapshot: Dictionary, clock_offset_seconds: float) -> void:
	_snapshot = snapshot.duplicate(true)
	_clock_offset_seconds = clock_offset_seconds
	theme = UI_THEME.make_theme()
	UI_THEME.style_modal(self)
	_build_contents()
	_clock = Timer.new()
	_clock.name = "Progreso de colas"
	_clock.wait_time = 1.0
	_clock.timeout.connect(_refresh_progress)
	add_child(_clock)
	_refresh_progress()
	_clock.start()


func _build_contents() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 4)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 4)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 10)
	root.add_child(heading)
	var title_stack := VBoxContainer.new()
	title_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_stack.add_theme_constant_override("separation", 2)
	heading.add_child(title_stack)
	var title := Label.new()
	title.text = "COLAS DE LA CIUDAD"
	title.add_theme_color_override("font_color", UI_THEME.GOLD)
	title.add_theme_font_size_override("font_size", 18)
	title_stack.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Hasta tres espacios por categoría y una tarea activa. Cancelar devuelve el 50% del coste; los recursos respetan la capacidad del almacén."
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_color_override("font_color", UI_THEME.MUTED)
	subtitle.add_theme_font_size_override("font_size", 11)
	title_stack.add_child(subtitle)
	var close := Button.new()
	close.text = "Cerrar"
	close.custom_minimum_size = Vector2(76, 42)
	close.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var categories := VBoxContainer.new()
	categories.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	categories.add_theme_constant_override("separation", 10)
	scroll.add_child(categories)

	var city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	_add_category(categories, "build", "CONSTRUCCIÓN", _array_or_empty(city.get("buildQueues", [])))
	_add_category(categories, "research", "INVESTIGACIÓN", _research_queues(city))
	_add_category(categories, "training", "ENTRENAMIENTO MILITAR", _array_or_empty(city.get("trainingQueues", [])))


func _add_category(parent: VBoxContainer, kind: String, heading_text: String, source: Array) -> void:
	var entries: Array[Dictionary] = []
	for item in source:
		if item is Dictionary and not _queue_is_complete(item):
			entries.append(item)
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_start := _timestamp(str(a.get("startedAt", "")))
		var b_start := _timestamp(str(b.get("startedAt", "")))
		if a_start != b_start:
			return a_start < b_start
		return _timestamp(str(a.get("completesAt", ""))) < _timestamp(str(b.get("completesAt", "")))
	)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UI_THEME.panel_style("card"))
	parent.add_child(card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	card.add_child(content)
	var title_row := HBoxContainer.new()
	content.add_child(title_row)
	var title := Label.new()
	title.text = heading_text
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", UI_THEME.GOLD)
	title.add_theme_font_size_override("font_size", 12)
	title_row.add_child(title)
	var count := Label.new()
	count.text = "%d / %d" % [mini(entries.size(), SLOT_COUNT), SLOT_COUNT]
	count.add_theme_color_override("font_color", UI_THEME.MUTED)
	count.add_theme_font_size_override("font_size", 11)
	title_row.add_child(count)
	for slot_index in range(SLOT_COUNT):
		_add_slot(content, kind, slot_index, entries[slot_index] if slot_index < entries.size() else {})


func _add_slot(parent: VBoxContainer, kind: String, slot_index: int, queue: Dictionary) -> void:
	var slot := PanelContainer.new()
	var slot_style := StyleBoxFlat.new()
	slot_style.bg_color = Color("#101d22", 0.72)
	slot_style.border_color = Color("#617267", 0.55)
	slot_style.set_border_width_all(1)
	slot_style.set_corner_radius_all(7)
	slot_style.content_margin_left = 8
	slot_style.content_margin_right = 8
	slot_style.content_margin_top = 6
	slot_style.content_margin_bottom = 6
	slot.add_theme_stylebox_override("panel", slot_style)
	parent.add_child(slot)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 5)
	slot.add_child(body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	body.add_child(row)
	var number := Label.new()
	number.text = "%02d" % (slot_index + 1)
	number.custom_minimum_size.x = 26
	number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	number.add_theme_color_override("font_color", UI_THEME.GOLD)
	number.add_theme_font_size_override("font_size", 12)
	row.add_child(number)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 2)
	row.add_child(details)
	var name := Label.new()
	name.text = _queue_name(kind, queue) if not queue.is_empty() else "Espacio disponible"
	name.clip_text = true
	name.add_theme_color_override("font_color", UI_THEME.TEXT if not queue.is_empty() else UI_THEME.MUTED)
	name.add_theme_font_size_override("font_size", 12)
	details.add_child(name)
	var state := Label.new()
	state.text = "Sin trabajo en este espacio" if queue.is_empty() else "Preparando estado…"
	state.add_theme_color_override("font_color", UI_THEME.MUTED)
	state.add_theme_font_size_override("font_size", 10)
	details.add_child(state)
	var progress := ProgressBar.new()
	progress.custom_minimum_size.y = 7
	progress.min_value = 0
	progress.max_value = 100
	progress.value = 0
	progress.show_percentage = false
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#071115", 0.95)
	track.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#79cfa4")
	fill.set_corner_radius_all(4)
	progress.add_theme_stylebox_override("background", track)
	progress.add_theme_stylebox_override("fill", fill)
	body.add_child(progress)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 6)
	body.add_child(actions)
	var cancel := Button.new()
	cancel.text = "Cancelar · 50%"
	cancel.custom_minimum_size = Vector2(132, 34)
	var queue_id := str(queue.get("id", ""))
	cancel.disabled = queue.is_empty() or queue_id.is_empty()
	if not cancel.disabled:
		cancel.pressed.connect(func() -> void:
			cancel_requested.emit(kind, queue_id)
		)
	actions.add_child(cancel)
	var accelerate := Button.new()
	accelerate.text = "Acelerar · gemas"
	accelerate.custom_minimum_size = Vector2(144, 34)
	accelerate.disabled = true
	accelerate.tooltip_text = "La aceleración con gemas todavía no está implementada."
	actions.add_child(accelerate)
	if queue.is_empty():
		progress.visible = false
		actions.visible = false
	else:
		_row_states.append({"queue": queue, "kind": kind, "state": state, "progress": progress, "slot": slot_index})


func _refresh_progress() -> void:
	var now := float(Time.get_unix_time_from_system()) + _clock_offset_seconds
	for entry in _row_states:
		var queue: Dictionary = entry.get("queue", {})
		var state := entry.get("state") as Label
		var progress := entry.get("progress") as ProgressBar
		if not is_instance_valid(state) or not is_instance_valid(progress):
			continue
		var starts_at := _timestamp(str(queue.get("startedAt", "")))
		var ends_at := _timestamp(str(queue.get("completesAt", "")))
		if ends_at <= 0.0:
			state.text = "Horario no disponible"
			progress.value = 0
			continue
		if starts_at <= 0.0:
			if now >= ends_at:
				state.text = "100% · verificando finalización con el servidor…"
				progress.value = 100.0
			else:
				state.text = "Progreso no disponible · termina en %s" % _format_duration(ends_at - now)
				progress.value = 0.0
			continue
		var duration := maxf(1.0, ends_at - starts_at)
		var ratio := clampf((now - starts_at) / duration, 0.0, 1.0)
		progress.value = ratio * 100.0
		if now >= ends_at:
			state.text = "100% · verificando finalización con el servidor…"
		elif starts_at > now:
			state.text = "En espera · comienza en %s" % _format_duration(starts_at - now)
		else:
			state.text = "%d%% · termina en %s" % [roundi(ratio * 100.0), _format_duration(ends_at - now)]


func _research_queues(city: Dictionary) -> Array:
	var queues: Variant = city.get("researchQueue", _snapshot.get("researchQueue", []))
	return _array_or_empty(queues)


func _array_or_empty(value: Variant) -> Array:
	return value if value is Array else []


func _queue_is_complete(queue: Dictionary) -> bool:
	var value: Variant = queue.get("isComplete", false)
	return value == true or str(value).to_lower() == "true"


func _queue_name(kind: String, queue: Dictionary) -> String:
	match kind:
		"build":
			var building := str(queue.get("buildingType", "Edificio"))
			return "%s · nivel %s" % [str(BUILDING_NAMES.get(building, building.replace("_", " ").capitalize())), str(queue.get("targetLevel", "?"))]
		"research":
			var tech_id := str(queue.get("techId", "Investigación"))
			var tech_name := _technology_name(tech_id)
			return "%s · nivel %s" % [tech_name, str(queue.get("targetLevel", "?"))]
		"training":
			var unit_id := str(queue.get("unitType", "Unidades"))
			return "%s × %s" % [str(UNIT_NAMES.get(unit_id, unit_id.replace("_", " ").capitalize())), str(queue.get("count", 1))]
	return "Trabajo de la ciudad"


func _technology_name(tech_id: String) -> String:
	var tech_data: Dictionary = _snapshot.get("techs", {}) if _snapshot.get("techs", {}) is Dictionary else {}
	var techs: Variant = tech_data.get("techs", [])
	if techs is Array:
		for tech in techs:
			if tech is Dictionary and str(tech.get("techId", "")) == tech_id:
				return str(tech.get("name", tech_id.replace("_", " ").capitalize()))
	return tech_id.replace("_", " ").capitalize()


func _timestamp(value: String) -> float:
	if value.is_empty():
		return 0.0
	return float(Time.get_unix_time_from_datetime_string(value))


func _format_duration(seconds: float) -> String:
	var total := maxi(0, floori(seconds))
	if total >= 3600:
		return "%02d:%02d:%02d" % [int(total / 3600), int(total / 60) % 60, total % 60]
	return "%02d:%02d" % [int(total / 60), total % 60]
