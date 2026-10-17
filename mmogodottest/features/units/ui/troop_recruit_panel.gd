extends PanelContainer

signal closed
signal training_requested(unit_type: String, count: int)
signal queue_cancel_requested(kind: String, queue_id: String)
signal queue_refresh_requested

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")
const UNIT_TYPES := ["WARRIOR", "ARCHER", "PIKEMAN", "CROSSBOWMAN", "CAVALRY", "SPY", "SIEGE", "CATAPULT"]
const UNIT_NAMES := {
	"WARRIOR": "Guerrero", "ARCHER": "Arquero", "PIKEMAN": "Piquero", "CROSSBOWMAN": "Ballestero",
	"CAVALRY": "Caballería", "SPY": "Espía", "SIEGE": "Arma de asedio", "CATAPULT": "Catapulta"
}
const TECH_NAMES := {"HORSE_BREEDING": "Cría de caballos", "SIEGE_ENGINEERING": "Ingeniería de asedio", "REINFORCED_BOWS": "Arcos reforzados"}

var _snapshot: Dictionary = {}
var _clock_offset_seconds := 0.0
var _status: Label
var _queue_labels: Array[Dictionary] = []
var _completion_due_since := 0
var _refresh_requested := false

func configure(snapshot: Dictionary, clock_offset_seconds: float, compact: bool) -> void:
	_snapshot = snapshot.duplicate(true)
	_clock_offset_seconds = clock_offset_seconds
	UI_THEME.style_modal(self)
	_build_contents(compact)
	set_process(not _queue_labels.is_empty())

func _process(_delta: float) -> void:
	var completion_due := false
	for entry in _queue_labels:
		var label := entry.get("label") as Label
		if not is_instance_valid(label):
			continue
		var deadline := float(entry.get("deadline", 0.0))
		if deadline <= 0.0:
			label.text = str(entry.get("name", "Unidad")) + " · horario no disponible"
			continue
		var remaining := maxi(0, int(deadline - Time.get_unix_time_from_system() - _clock_offset_seconds))
		label.text = "%s · %s" % [str(entry.get("name", "Unidad")), _duration(remaining) if remaining > 0 else "verificando servidor…"]
		if remaining == 0:
			completion_due = true
	if completion_due:
		if _completion_due_since == 0:
			_completion_due_since = Time.get_ticks_msec()
		elif not _refresh_requested and Time.get_ticks_msec() - _completion_due_since >= 5000:
			_refresh_requested = true
			queue_refresh_requested.emit()
	else:
		_completion_due_since = 0

func set_error(message: String) -> void:
	_set_status(message, Color("#ffac91"))

func set_notice(message: String) -> void:
	_set_status(message, Color("#aee4ad"))

func _set_status(message: String, color: Color) -> void:
	if is_instance_valid(_status):
		_status.text = message
		_status.add_theme_color_override("font_color", color)

func _build_contents(compact: bool) -> void:
	var city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	add_child(stack)
	var header := HBoxContainer.new()
	stack.add_child(header)
	var title := Label.new()
	title.text = "RECLUTAMIENTO · " + str(city.get("name", "Aldea"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#ffdf9c"))
	header.add_child(title)
	var close := Button.new()
	close.text = "Cerrar ×"
	close.pressed.connect(func() -> void: closed.emit())
	header.add_child(close)
	var subtitle := Label.new()
	subtitle.text = "Elegí una unidad y una cantidad. Las colas y los recursos se verifican en el servidor."
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_color_override("font_color", Color("#ddcfaf"))
	stack.add_child(subtitle)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color("#aee4ad"))
	stack.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stack.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)
	_add_training_queues(content, city)
	var grid := GridContainer.new()
	grid.columns = 1 if get_viewport_rect().size.x < 500.0 else 2 if compact else 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	content.add_child(grid)
	var counts := _unit_counts(city)
	var unit_catalog: Dictionary = city.get("unitCatalog", {}) if city.get("unitCatalog", {}) is Dictionary else {}
	for unit_type in UNIT_TYPES:
		var unit_data: Dictionary = unit_catalog.get(unit_type, {}) if unit_catalog.get(unit_type, {}) is Dictionary else {}
		_add_unit_card(grid, unit_type, int(counts.get(unit_type, 0)), unit_data)

func _add_unit_card(grid: GridContainer, unit_type: String, owned: int, unit_data: Dictionary) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(148, 228)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UI_THEME.panel_style("card"))
	grid.add_child(card)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 5)
	card.add_child(stack)
	var heading := HBoxContainer.new()
	stack.add_child(heading)
	var portrait := TextureRect.new()
	portrait.custom_minimum_size = Vector2(60, 60)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var portrait_path := "res://assets/ui/etheria/icons/game-icons/delapouite/siege-tower.svg" if unit_type == "SIEGE" else "res://assets/2d/units/etheria/" + unit_type.to_lower() + ".webp"
	if ResourceLoader.exists(portrait_path):
		portrait.texture = load(portrait_path) as Texture2D
	if unit_type == "SIEGE":
		portrait.modulate = Color("#e8c685")
	heading.add_child(portrait)
	var name_stack := VBoxContainer.new()
	name_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(name_stack)
	var name_label := Label.new()
	name_label.text = str(UNIT_NAMES[unit_type])
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.add_theme_color_override("font_color", Color("#ffe2a6"))
	name_stack.add_child(name_label)
	var count_label := Label.new()
	count_label.text = "Disponibles: " + str(owned)
	count_label.add_theme_font_size_override("font_size", 11)
	count_label.add_theme_color_override("font_color", Color("#c8d9c4"))
	name_stack.add_child(count_label)
	var stats: Dictionary = unit_data.get("stats", {}) if unit_data.get("stats", {}) is Dictionary else {}
	var stats_label := Label.new()
	stats_label.name = "Stats · " + unit_type
	stats_label.text = "ATQ %d · DEF %d · PV %d\nVel %d · Carga %d · AP %d" % [
		int(stats.get("attack", 0)), int(stats.get("defense", 0)), int(stats.get("hp", 0)),
		int(stats.get("speed", 0)), int(stats.get("carry", 0)), int(stats.get("armorPenetration", 0))
	] if not stats.is_empty() else "Estadísticas del servidor no disponibles."
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_label.add_theme_font_size_override("font_size", 11)
	stats_label.add_theme_color_override("font_color", Color("#d9d1bc"))
	stack.add_child(stats_label)
	var cost_label := Label.new()
	cost_label.name = "Coste · " + unit_type
	cost_label.text = _cost_preview_text(unit_data, 1)
	cost_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cost_label.add_theme_font_size_override("font_size", 11)
	cost_label.add_theme_color_override("font_color", Color("#e7d9bb"))
	stack.add_child(cost_label)
	var requirement_variant: Variant = unit_data.get("requiredTechId", null)
	var requirement := "" if requirement_variant == null else str(requirement_variant)
	var catalog_ready := unit_data.has("costPerUnit") and unit_data.get("costPerUnit") is Dictionary and unit_data.has("baseTrainingTimeSeconds") and not stats.is_empty()
	var locked := not catalog_ready or not bool(unit_data.get("unlocked", false))
	if locked:
		var lock_label := Label.new()
		if not catalog_ready:
			lock_label.text = "Esperando las reglas de entrenamiento del servidor."
		else:
			lock_label.text = "Requiere: " + str(TECH_NAMES.get(requirement, requirement))
		lock_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lock_label.add_theme_font_size_override("font_size", 11)
		lock_label.add_theme_color_override("font_color", Color("#ffbb93"))
		stack.add_child(lock_label)
	var quantity := SpinBox.new()
	quantity.min_value = 1
	quantity.max_value = 1000
	quantity.step = 1
	quantity.value = 1
	quantity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_child(quantity)
	var total := Label.new()
	total.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	total.add_theme_font_size_override("font_size", 11)
	total.add_theme_color_override("font_color", Color("#e2c991"))
	stack.add_child(total)
	quantity.value_changed.connect(_update_cost_preview.bind(unit_data, total))
	_update_cost_preview(quantity.value, unit_data, total)
	var train := Button.new()
	train.name = "Reclutar · " + unit_type
	train.text = "Reclutar"
	train.disabled = locked
	train.pressed.connect(_submit.bind(unit_type, quantity))
	stack.add_child(train)

func _add_training_queues(parent: VBoxContainer, city: Dictionary) -> void:
	var heading := Label.new()
	heading.text = "ENTRENAMIENTO EN CURSO"
	heading.add_theme_color_override("font_color", Color("#ffdf9c"))
	parent.add_child(heading)
	var entries: Array = city.get("trainingQueues", []) if city.get("trainingQueues", []) is Array else []
	if entries.is_empty():
		var empty := Label.new()
		empty.text = "No hay tropas entrenándose."
		empty.add_theme_color_override("font_color", Color("#c8d9c4"))
		parent.add_child(empty)
		return
	for entry in entries:
		if not entry is Dictionary or bool(entry.get("isComplete", false)):
			continue
		var row := HBoxContainer.new()
		parent.add_child(row)
		var unit_type := str(entry.get("unitType", ""))
		var unit_name := str(entry.get("count", 0)) + " × " + str(UNIT_NAMES.get(unit_type, unit_type))
		var countdown := Label.new()
		countdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(countdown)
		_queue_labels.append({"label": countdown, "name": unit_name, "deadline": float(Time.get_unix_time_from_datetime_string(str(entry.get("completesAt", ""))))})
		var cancel := Button.new()
		cancel.text = "Cancelar"
		cancel.pressed.connect(_request_cancel.bind(str(entry.get("id", ""))))
		row.add_child(cancel)

func _request_cancel(queue_id: String) -> void:
	if queue_id.is_empty(): return
	queue_cancel_requested.emit("training", queue_id)

func _update_cost_preview(value: float, unit_data: Dictionary, label: Label) -> void:
	label.text = _cost_preview_text(unit_data, int(value))

func _cost_preview_text(unit_data: Dictionary, quantity: int) -> String:
	var cost: Dictionary = unit_data.get("costPerUnit", {}) if unit_data.get("costPerUnit", {}) is Dictionary else {}
	var stats: Dictionary = unit_data.get("stats", {}) if unit_data.get("stats", {}) is Dictionary else {}
	var base_training_time := int(unit_data.get("baseTrainingTimeSeconds", 0))
	if cost.is_empty() or stats.is_empty() or base_training_time <= 0:
		return "El coste y el tiempo se mostrarán cuando responda el servidor."
	var count := clampi(quantity, 1, 1000)
	var gems := int(cost.get("gems", 0)) * count
	var gem_text := " · Gemas %d" % gems if gems > 0 else ""
	return "Total: Oro %d · Madera %d\nPiedra %d · Comida %d%s\nTiempo base: %s" % [
		int(cost.get("gold", 0)) * count, int(cost.get("wood", 0)) * count,
		int(cost.get("stone", 0)) * count, int(cost.get("food", 0)) * count,
		gem_text, _duration(base_training_time * count)
	]

func _submit(unit_type: String, quantity: SpinBox) -> void:
	var count := clampi(int(quantity.value), 1, 1000)
	set_notice("Enviando %d × %s al servidor…" % [count, str(UNIT_NAMES.get(unit_type, unit_type))])
	training_requested.emit(unit_type, count)

func _unit_counts(city: Dictionary) -> Dictionary:
	var counts := {}
	var units: Array = city.get("units", []) if city.get("units", []) is Array else []
	for unit in units:
		if unit is Dictionary:
			counts[str(unit.get("type", ""))] = int(unit.get("count", 0))
	return counts

func _duration(seconds: int) -> String:
	return "%02d:%02d:%02d" % [int(seconds / 3600), int(seconds / 60) % 60, seconds % 60]
