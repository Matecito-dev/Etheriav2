extends PanelContainer

signal closed
signal research_requested(tech_id: String)
signal queue_cancel_requested(queue_id: String)
signal queue_refresh_requested

const CATEGORY_LABELS := {"ECONOMY": "Economía", "MILITARY": "Militar", "DEFENSE": "Defensa"}

var _techs: Array = []
var _queues: Array = []
var _selected: Dictionary = {}
var _clock_offset_seconds := 0.0
var _list: VBoxContainer
var _detail: Label
var _status: Label
var _queue_list: VBoxContainer
var _category: OptionButton
var _research_button: Button
var _queue_timer: Timer
var _queue_rows: Array[Dictionary] = []
var _queue_refresh_pending := false
var _completion_refresh_grace_msec := 5000

func configure(snapshot: Dictionary, clock_offset_seconds: float) -> void:
	_clock_offset_seconds = clock_offset_seconds
	var tech_data: Dictionary = snapshot.get("techs", {}) if snapshot.get("techs", {}) is Dictionary else {}
	var tech_rows: Variant = tech_data.get("techs", [])
	_techs = tech_rows if tech_rows is Array else []
	var city: Dictionary = snapshot.get("city", {}) if snapshot.get("city", {}) is Dictionary else {}
	var queues: Variant = tech_data.get("researchQueue", city.get("researchQueue", snapshot.get("researchQueue", [])))
	_queues = queues if queues is Array else []
	if not _techs.is_empty() and _techs[0] is Dictionary: _selected = _techs[0]
	_build_ui()

func set_error(message: String) -> void:
	if is_instance_valid(_status):
		_status.text = message
		_status.add_theme_color_override("font_color", Color("#ff9d82"))

func _build_ui() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.055, 0.05, 0.97)
	style.border_color = Color("#a98239")
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	add_theme_stylebox_override("panel", style)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 7)
	add_child(root)
	var heading := HBoxContainer.new()
	root.add_child(heading)
	var title := Label.new()
	title.text = "INVESTIGACIÓN"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close)
	var filter_row := HBoxContainer.new()
	root.add_child(filter_row)
	var filter_label := Label.new()
	filter_label.text = "Categoría"
	filter_row.add_child(filter_label)
	_category = OptionButton.new()
	_category.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_category.add_item("Todas")
	_category.set_item_metadata(0, "ALL")
	for key in ["ECONOMY", "MILITARY", "DEFENSE"]:
		_category.add_item(CATEGORY_LABELS[key])
		_category.set_item_metadata(_category.item_count - 1, key)
	_category.item_selected.connect(_on_category_changed)
	filter_row.add_child(_category)
	var scroll := ScrollContainer.new()
	var short_screen := get_viewport().get_visible_rect().size.y < 500.0
	scroll.custom_minimum_size.y = 96.0 if short_screen else 160.0
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 3)
	scroll.add_child(_list)
	_detail = Label.new()
	_detail.custom_minimum_size.y = 76.0 if short_screen else 120.0
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_theme_color_override("font_color", Color("#e9e1cf"))
	root.add_child(_detail)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(_status)
	var action_row := HBoxContainer.new()
	root.add_child(action_row)
	_research_button = Button.new()
	_research_button.text = "Investigar siguiente nivel"
	_research_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_research_button.pressed.connect(_submit_research)
	action_row.add_child(_research_button)
	var queue_heading := Label.new()
	queue_heading.text = "COLA DE INVESTIGACIÓN"
	queue_heading.add_theme_color_override("font_color", Color("#d3b464"))
	root.add_child(queue_heading)
	_queue_list = VBoxContainer.new()
	_queue_list.add_theme_constant_override("separation", 3)
	root.add_child(_queue_list)
	_render_techs()
	_render_detail()
	_render_queues()
	_start_queue_clock()

func _render_techs() -> void:
	for child in _list.get_children(): child.queue_free()
	var selected_category := str(_category.get_item_metadata(_category.selected))
	var shown := 0
	for tech_variant in _techs:
		if not tech_variant is Dictionary: continue
		var tech: Dictionary = tech_variant
		if selected_category != "ALL" and str(tech.get("category", "")) != selected_category: continue
		var button := Button.new()
		var current_level := int(tech.get("currentLevel", 0))
		button.text = "%s · Nv %d/%d%s" % [str(tech.get("name", tech.get("techId", "Tecnología"))), current_level, int(tech.get("maxLevel", 1)), "  ✓" if current_level > 0 else ""]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_select_tech.bind(str(tech.get("techId", ""))))
		_list.add_child(button)
		shown += 1
	if shown == 0:
		var empty := Label.new()
		empty.text = "El snapshot no contiene el catálogo de investigación."
		empty.add_theme_color_override("font_color", Color("#ff9d82"))
		_list.add_child(empty)

func _select_tech(tech_id: String) -> void:
	for tech_variant in _techs:
		if tech_variant is Dictionary and str(tech_variant.get("techId", "")) == tech_id:
			_selected = tech_variant
			break
	_render_detail()

func _render_detail() -> void:
	if _selected.is_empty():
		_detail.text = "No hay tecnologías para mostrar."
		_status.text = ""
		_research_button.disabled = true
		return
	var current_level := int(_selected.get("currentLevel", 0))
	var max_level := int(_selected.get("maxLevel", 1))
	var prereqs: Variant = _selected.get("prerequisites", [])
	var prereq_text := "Ninguna"
	if prereqs is Array and not prereqs.is_empty():
		var names: Array[String] = []
		for prerequisite in prereqs: names.append(str(prerequisite).replace("_", " ").capitalize())
		prereq_text = ", ".join(PackedStringArray(names))
	var cost: Dictionary = _selected.get("nextLevelCost", {}) if _selected.get("nextLevelCost", {}) is Dictionary else {}
	var cost_parts: Array[String] = []
	for resource in ["gold", "wood", "stone", "food"]:
		if cost.has(resource): cost_parts.append("%s %s" % [resource.capitalize(), str(cost[resource])])
	var effects: Variant = _selected.get("effects", [])
	var effect_parts: Array[String] = []
	if effects is Array:
		for effect in effects:
			if effect is Dictionary:
				effect_parts.append("%s · %s %s %s" % [str(effect.get("type", "Bonus")).replace("_", " ").capitalize(), str(effect.get("target", "")), str(effect.get("operation", "ADD")), str(effect.get("value", ""))])
	_detail.text = "%s · %s\n%s\nNivel %d/%d · Requisitos: %s\nPróximo coste: %s · Duración: %s\nEfectos: %s" % [
		str(_selected.get("name", _selected.get("techId", "Tecnología"))),
		str(CATEGORY_LABELS.get(str(_selected.get("category", "")), str(_selected.get("category", "")))),
		str(_selected.get("description", "")), current_level, max_level, prereq_text,
		" · ".join(PackedStringArray(cost_parts)) if not cost_parts.is_empty() else "nivel máximo",
		_format_duration(int(_selected.get("nextLevelTime", 0))),
		"; ".join(PackedStringArray(effect_parts)) if not effect_parts.is_empty() else "sin efectos publicados",
	]
	var can_research := bool(_selected.get("canResearch", false))
	_research_button.disabled = not can_research
	_research_button.text = "Investigar nivel %d" % (current_level + 1) if current_level < max_level else "Nivel máximo"
	if current_level >= max_level:
		_status.text = "Esta tecnología ya está al nivel máximo."
	elif can_research:
		_status.text = "Requisitos disponibles. El servidor valida recursos y espacios de cola al iniciar."
	else:
		var reason := str(_selected.get("researchBlockedReason", "Requisitos pendientes"))
		_status.text = "Bloqueada · " + _translate_reason(reason)

func _render_queues() -> void:
	_queue_rows.clear()
	for child in _queue_list.get_children(): child.queue_free()
	var active := 0
	for queue_variant in _queues:
		if not queue_variant is Dictionary or bool(queue_variant.get("isComplete", false)): continue
		active += 1
		var queue: Dictionary = queue_variant
		var row := HBoxContainer.new()
		_queue_list.add_child(row)
		var remaining := _remaining_seconds(str(queue.get("completesAt", "")))
		var label := Label.new()
		label.text = "%s · nivel %s · %s" % [str(queue.get("techId", "Tecnología")).replace("_", " ").capitalize(), str(queue.get("targetLevel", 1)), _format_duration(remaining)]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_color_override("font_color", Color("#e9e1cf"))
		row.add_child(label)
		_queue_rows.append({"label": label, "name": "%s · nivel %s" % [str(queue.get("techId", "Tecnología")).replace("_", " ").capitalize(), str(queue.get("targetLevel", 1))], "completesAt": str(queue.get("completesAt", ""))})
		var cancel := Button.new()
		cancel.text = "Cancelar"
		cancel.pressed.connect(_emit_cancel.bind(str(queue.get("id", ""))))
		row.add_child(cancel)
	if active == 0:
		var empty := Label.new()
		empty.text = "No hay investigaciones en curso."
		empty.add_theme_color_override("font_color", Color("#aeb6a9"))
		_queue_list.add_child(empty)

func _start_queue_clock() -> void:
	if _queue_rows.is_empty(): return
	_queue_timer = Timer.new()
	_queue_timer.name = "Actualización de cola de investigación"
	_queue_timer.wait_time = 1.0
	_queue_timer.timeout.connect(_update_queue_countdowns)
	add_child(_queue_timer)
	_update_queue_countdowns()
	if not _queue_refresh_pending: _queue_timer.start()

func _update_queue_countdowns() -> void:
	var completion_due := false
	for row_data in _queue_rows:
		var label := row_data.get("label") as Label
		if not is_instance_valid(label): continue
		var completes_at := str(row_data.get("completesAt", ""))
		if completes_at.is_empty():
			label.text = str(row_data.get("name", "Investigación")) + " · horario no disponible"
			continue
		var deadline := float(Time.get_unix_time_from_datetime_string(completes_at))
		if deadline <= 0.0:
			label.text = str(row_data.get("name", "Investigación")) + " · horario no disponible"
			continue
		var remaining := maxi(0, roundi(deadline - (float(Time.get_unix_time_from_system()) + _clock_offset_seconds)))
		if remaining == 0:
			var due_since := int(row_data.get("dueSinceMsec", -1))
			if due_since < 0:
				due_since = Time.get_ticks_msec()
				row_data["dueSinceMsec"] = due_since
			var grace_left := maxi(0, _completion_refresh_grace_msec - (Time.get_ticks_msec() - due_since))
			if grace_left == 0:
				label.text = str(row_data.get("name", "Investigación")) + " · tiempo cumplido, verificando servidor…"
				completion_due = true
			else:
				label.text = "%s · tiempo cumplido, verificando en %d s…" % [str(row_data.get("name", "Investigación")), ceili(float(grace_left) / 1000.0)]
		else:
			row_data["dueSinceMsec"] = -1
			label.text = "%s · %s" % [str(row_data.get("name", "Investigación")), _format_duration(remaining)]
	if completion_due and not _queue_refresh_pending:
		_queue_refresh_pending = true
		if is_instance_valid(_queue_timer): _queue_timer.stop()
		queue_refresh_requested.emit()

func resume_queue_clock() -> void:
	if _queue_rows.is_empty(): return
	_queue_refresh_pending = false
	for row_data in _queue_rows: row_data["dueSinceMsec"] = -1
	if is_instance_valid(_queue_timer): _queue_timer.start()

func _on_category_changed(_index: int) -> void:
	_render_techs()

func _submit_research() -> void:
	if bool(_selected.get("canResearch", false)):
		research_requested.emit(str(_selected.get("techId", "")))

func _emit_cancel(queue_id: String) -> void:
	queue_cancel_requested.emit(queue_id)

func _translate_reason(reason: String) -> String:
	var normalized := reason.to_lower()
	if normalized.contains("queue full"): return "la cola de investigación está llena"
	if normalized.contains("max level"): return "ya alcanzó el nivel máximo"
	if normalized.contains("sequential"): return "debes investigar los niveles anteriores"
	if normalized.contains("missing prerequisite:"):
		return "falta el requisito " + reason.get_slice(":", 1).replace("_", " ").capitalize()
	if normalized.contains("mutually exclusive with:"):
		return "es incompatible con " + reason.get_slice(":", 1).replace("_", " ").capitalize()
	if normalized.contains("another research"):
		return "ya hay otra investigación en curso"
	return reason.replace("_", " ") if not reason.is_empty() else "requisitos pendientes"

func _remaining_seconds(timestamp: String) -> int:
	if timestamp.is_empty(): return 0
	return maxi(0, roundi(float(Time.get_unix_time_from_datetime_string(timestamp)) - (float(Time.get_unix_time_from_system()) + _clock_offset_seconds)))

func _format_duration(seconds: int) -> String:
	var total := maxi(0, seconds)
	if total < 60: return str(total) + " s"
	if total < 3600: return str(total / 60) + " min"
	return str(total / 3600) + " h " + str((total % 3600) / 60) + " min"
