extends PanelContainer

signal closed
signal building_selected(building: Dictionary)
signal queue_cancel_requested(kind: String, queue_id: String)
signal queue_refresh_requested
signal recruitment_requested
signal building_create_requested(building_type: String, position_x: int, position_y: int)

const RESOURCE_NAMES := {"gold": "Oro", "wood": "Madera", "stone": "Piedra", "food": "Alimento", "gems": "Gemas"}
const BUILD_COST_RESOURCE_ORDER := ["gold", "wood", "stone", "food", "gems"]
const RESOURCE_CAPS := {"gold": "maxGold", "wood": "maxWood", "stone": "maxStone", "food": "maxFood"}
const PRODUCTION_KEYS := {"gold": "goldPerHour", "wood": "woodPerHour", "stone": "stonePerHour", "food": "foodPerHour"}
const RESOURCE_ICONS := {
	"gold": "delapouite/coins-pile", "wood": "delapouite/wood-pile", "stone": "delapouite/stone-pile",
	"food": "delapouite/grain-bundle", "gems": "lorc/gems"
}
const BUILDING_NAMES := {
	"TOWN_HALL": "Ayuntamiento", "GOLD_MINE": "Mina de oro", "LUMBER_MILL": "Aserradero",
	"QUARRY": "Cantera", "FARM": "Granja", "BARRACKS": "Cuartel", "STABLE": "Establo",
	"ALLIANCE_CENTER": "Centro de alianzas", "LIBRARY": "Biblioteca", "STORAGE": "Almacén",
	"TOWER": "Torre", "MARKET": "Mercado"
}
const BUILDING_ICONS := {
	"TOWN_HALL": "delapouite/castle", "GOLD_MINE": "delapouite/gold-mine", "LUMBER_MILL": "delapouite/wood-pile",
	"QUARRY": "delapouite/stone-pile", "FARM": "delapouite/wheat", "BARRACKS": "delapouite/barracks",
	"STABLE": "delapouite/stable", "ALLIANCE_CENTER": "delapouite/templar-shield", "LIBRARY": "delapouite/open-book",
	"STORAGE": "delapouite/chest", "TOWER": "delapouite/watchtower", "MARKET": "delapouite/shop"
}
const UNIT_NAMES := {
	"WARRIOR": "Guerrero", "ARCHER": "Arquero", "CAVALRY": "Caballería", "SIEGE": "Arma de asedio",
	"SPY": "Espía", "PIKEMAN": "Piquero", "CROSSBOWMAN": "Ballestero", "CATAPULT": "Catapulta"
}
const UNIT_PORTRAITS := {
	"WARRIOR": "warrior", "ARCHER": "archer", "CAVALRY": "cavalry", "SIEGE": "catapult",
	"SPY": "spy", "PIKEMAN": "pikeman", "CROSSBOWMAN": "crossbowman", "CATAPULT": "catapult"
}

var _clock_offset_seconds := 0.0
var _queue_timer: Timer
var _queue_rows: Array[Dictionary] = []
var _queue_refresh_pending := false
var _completion_refresh_grace_msec := 5000

func configure(snapshot: Dictionary, clock_offset_seconds: float, compact: bool) -> void:
	_clock_offset_seconds = clock_offset_seconds
	_apply_panel_style()
	_build_contents(snapshot, compact)

func _apply_panel_style() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.055, 0.05, 0.96)
	style.border_color = Color("#a98239")
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	add_theme_stylebox_override("panel", style)

func _build_contents(snapshot: Dictionary, compact: bool) -> void:
	var city: Dictionary = snapshot.get("city", {}) if snapshot.get("city", {}) is Dictionary else {}
	var buildings: Array = city.get("buildings", []) if city.get("buildings", []) is Array else []
	var surface := Control.new()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(surface)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	surface.add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)
	var heading := HBoxContainer.new()
	root.add_child(heading)
	var title := Label.new()
	title.text = "GESTIÓN DE CIUDAD · " + str(city.get("name", "Tu ciudad"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var sections := VBoxContainer.new()
	sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sections.add_theme_constant_override("separation", 10)
	scroll.add_child(sections)
	_add_resources(sections, city, compact)
	var availability: Array = city.get("buildingAvailability", []) if city.get("buildingAvailability", []) is Array else []
	var build_queues: Array = city.get("buildQueues", []) if city.get("buildQueues", []) is Array else []
	_add_buildings(sections, buildings, build_queues, availability)
	_add_units(sections, city)
	_add_queues(sections, city, snapshot)
	_start_queue_clock()

func _add_resources(parent: VBoxContainer, city: Dictionary, compact: bool) -> void:
	parent.add_child(_section_title("RECURSOS Y PRODUCCIÓN"))
	var resources: Dictionary = city.get("resources", {}) if city.get("resources", {}) is Dictionary else {}
	var production: Dictionary = city.get("production", {}) if city.get("production", {}) is Dictionary else {}
	var grid := GridContainer.new()
	grid.columns = 2 if compact else 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 4)
	parent.add_child(grid)
	for resource_name in ["gold", "wood", "stone", "food", "gems"]:
		var cap_key: String = RESOURCE_CAPS.get(resource_name, "")
		var production_key: String = PRODUCTION_KEYS.get(resource_name, "")
		var value_text := _format_number(resources.get(resource_name, 0))
		if not cap_key.is_empty(): value_text += " / " + _format_number(city.get(cap_key, 0))
		if not production_key.is_empty(): value_text += "   ·   +" + _format_number(production.get(production_key, 0)) + "/h"
		var resource_row := HBoxContainer.new()
		resource_row.add_theme_constant_override("separation", 7)
		grid.add_child(resource_row)
		var icon := _asset_icon("res://assets/ui/etheria/icons/game-icons/" + str(RESOURCE_ICONS[resource_name]) + ".svg", 24)
		resource_row.add_child(icon)
		var label := Label.new()
		label.text = str(RESOURCE_NAMES[resource_name]) + "   " + value_text
		label.add_theme_color_override("font_color", Color("#e9e1cf"))
		resource_row.add_child(label)

func _add_buildings(parent: VBoxContainer, buildings: Array, build_queues: Array, availability: Array) -> void:
	parent.add_child(_section_title("EDIFICIOS · " + str(buildings.size()) + "/12"))
	var availability_by_type: Dictionary = {}
	for item_variant in availability:
		if item_variant is Dictionary: availability_by_type[str(item_variant.get("type", ""))] = item_variant
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 4)
	parent.add_child(rows)
	for building_variant in buildings:
		if not building_variant is Dictionary: continue
		var building: Dictionary = building_variant
		var row := HBoxContainer.new()
		rows.add_child(row)
		var icon_path := str(BUILDING_ICONS.get(str(building.get("type", "")), "delapouite/castle"))
		row.add_child(_asset_icon("res://assets/ui/etheria/icons/game-icons/" + icon_path + ".svg", 22))
		var label := Label.new()
		label.text = str(BUILDING_NAMES.get(str(building.get("type", "")), str(building.get("type", "Edificio")))) + " · Nv " + str(building.get("level", 1))
		var building_type := str(building.get("type", ""))
		var state_data: Dictionary = availability_by_type.get(building_type, {}) if availability_by_type.get(building_type, {}) is Dictionary else {}
		var state := str(state_data.get("state", ""))
		var active_upgrade := _active_upgrade_for(build_queues, str(building.get("type", "")))
		if state == "UNDER_CONSTRUCTION": label.text += " · En construcción"
		elif state == "UPGRADING": label.text += " · En mejora a Nv " + str(state_data.get("targetLevel", active_upgrade.get("targetLevel", int(building.get("level", 1)) + 1)))
		elif state == "OPERATIONAL" or (state.is_empty() and active_upgrade.is_empty()): label.text += " · Operativo"
		elif state.is_empty() and not active_upgrade.is_empty(): label.text += " · En mejora a Nv " + str(active_upgrade.get("targetLevel", int(building.get("level", 1)) + 1))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_color_override("font_color", Color("#e9e1cf"))
		row.add_child(label)
		var manage := Button.new()
		manage.text = "Gestionar"
		manage.pressed.connect(_emit_building_selected.bind(building))
		row.add_child(manage)
	_add_construction(parent, availability)

func _active_upgrade_for(build_queues: Array, building_type: String) -> Dictionary:
	for queue_variant in build_queues:
		if queue_variant is Dictionary and not bool(queue_variant.get("isComplete", false)) and str(queue_variant.get("buildingType", "")) == building_type:
			return queue_variant
	return {}

func _add_construction(parent: VBoxContainer, availability: Array) -> void:
	parent.add_child(_section_title("EDIFICIOS DISPONIBLES Y BLOQUEADOS"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	var picker := OptionButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var available_count := 0
	var available_rows := VBoxContainer.new()
	available_rows.add_theme_constant_override("separation", 3)
	for item_variant in availability:
		if not item_variant is Dictionary: continue
		var item: Dictionary = item_variant
		var building_type := str(item.get("type", ""))
		if str(item.get("status", "")) != "AVAILABLE": continue
		var position: Dictionary = item.get("suggestedPosition", {}) if item.get("suggestedPosition", {}) is Dictionary else {}
		if position.is_empty(): continue
		picker.add_item(str(BUILDING_NAMES.get(building_type, building_type)))
		picker.set_item_metadata(picker.item_count - 1, {"type": building_type, "x": int(position.get("x", -1)), "y": int(position.get("y", -1)), "cost": item.get("cost", {})})
		var available_label := Label.new()
		available_label.text = str(BUILDING_NAMES.get(building_type, building_type)) + " · No construido · Disponible"
		available_label.add_theme_color_override("font_color", Color("#d6d8ad"))
		available_rows.add_child(available_label)
		available_count += 1
	row.add_child(picker)
	var build := Button.new()
	build.text = "Construir"
	build.disabled = available_count == 0
	build.pressed.connect(_emit_building_create.bind(picker))
	row.add_child(build)
	if available_count > 0: parent.add_child(available_rows)
	var selection_hint := Label.new()
	selection_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	selection_hint.add_theme_color_override("font_color", Color("#f0d390"))
	parent.add_child(selection_hint)
	if available_count > 0:
		picker.item_selected.connect(_update_build_selection.bind(picker, selection_hint))
		_update_build_selection(picker.selected, picker, selection_hint)
	else:
		selection_hint.text = "No hay edificios habilitados para construir ahora."
	var hint := Label.new()
	hint.text = "El servidor informa disponibilidad y posición. Al construir vuelve a validar los datos."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color("#aeb6a9"))
	parent.add_child(hint)
	if availability.is_empty():
		var complete := Label.new()
		complete.text = "El servidor todavía no envió el catálogo de construcción. Actualizá la ciudad para cargarlo."
		complete.add_theme_color_override("font_color", Color("#aeb6a9"))
		parent.add_child(complete)
	else:
		var blocked_count := 0
		for item_variant in availability:
			if not item_variant is Dictionary: continue
			var item: Dictionary = item_variant
			if str(item.get("status", "")) != "BLOCKED": continue
			blocked_count += 1
			var reason := "Sin espacio libre" if str(item.get("reason", "")) == "NO_SPACE" else "Faltan recursos"
			var blocked := Label.new()
			var blocked_cost: Dictionary = item.get("cost", {}) if item.get("cost", {}) is Dictionary else {}
			blocked.text = str(BUILDING_NAMES.get(str(item.get("type", "")), item.get("type", "Edificio"))) + " · No construido · Bloqueado: " + reason
			if not blocked_cost.is_empty(): blocked.text += " · Costo: " + _format_building_cost(blocked_cost)
			blocked.add_theme_color_override("font_color", Color("#c5a98a"))
			parent.add_child(blocked)
		if available_count == 0 and blocked_count == 0:
			var complete := Label.new()
			complete.text = "Todos los tipos de edificio ya están construidos."
			complete.add_theme_color_override("font_color", Color("#aeb6a9"))
			parent.add_child(complete)

func _update_build_selection(_index: int, picker: OptionButton, target: Label) -> void:
	if picker.item_count == 0 or picker.selected < 0:
		target.text = "No hay edificios habilitados para construir ahora."
		return
	var item: Variant = picker.get_item_metadata(picker.selected)
	if not item is Dictionary:
		target.text = "El servidor no envió el costo ni la posición sugerida."
		return
	var cost: Dictionary = item.get("cost", {}) if item.get("cost", {}) is Dictionary else {}
	target.text = "Costo: " + _format_building_cost(cost) + " · Posición sugerida: %d, %d" % [int(item.get("x", -1)), int(item.get("y", -1))]

func _format_building_cost(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for resource_key in BUILD_COST_RESOURCE_ORDER:
		var amount := int(cost.get(resource_key, 0))
		if amount > 0: parts.append(str(RESOURCE_NAMES[resource_key]) + " " + _format_number(amount))
	return " · ".join(parts) if not parts.is_empty() else "sin costo"

func _add_units(parent: VBoxContainer, city: Dictionary) -> void:
	parent.add_child(_section_title("EJÉRCITO · UNIDADES DISPONIBLES"))
	var unit_counts: Dictionary = {}
	var units: Variant = city.get("units", [])
	if units is Array:
		for unit_variant in units:
			if unit_variant is Dictionary:
				unit_counts[str(unit_variant.get("type", ""))] = int(unit_variant.get("count", 0))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 5)
	parent.add_child(grid)
	for unit_type in UNIT_NAMES:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		grid.add_child(row)
		var portrait := TextureRect.new()
		portrait.name = "Retrato " + str(unit_type)
		portrait.custom_minimum_size = Vector2(32, 32)
		portrait.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var portrait_path := "res://assets/2d/units/etheria/" + str(UNIT_PORTRAITS[unit_type]) + ".webp"
		if ResourceLoader.exists(portrait_path): portrait.texture = load(portrait_path) as Texture2D
		row.add_child(portrait)
		var label := Label.new()
		label.text = str(UNIT_NAMES[unit_type]) + " · " + _format_number(unit_counts.get(unit_type, 0))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", Color("#e9e1cf"))
		row.add_child(label)
	var recruit := Button.new()
	recruit.text = "Abrir reclutamiento de tropas"
	recruit.pressed.connect(func() -> void: recruitment_requested.emit())
	parent.add_child(recruit)

func _add_queues(parent: VBoxContainer, city: Dictionary, snapshot: Dictionary) -> void:
	var queues: Array = []
	for key in ["buildQueues", "trainingQueues"]:
		var entries: Variant = city.get(key, [])
		if entries is Array: queues.append_array(entries)
	var research: Variant = snapshot.get("researchQueue", [])
	if research is Array: queues.append_array(research)
	parent.add_child(_section_title("COLAS ACTIVAS"))
	var active_count := 0
	for queue in queues:
		if queue is Dictionary and not bool(queue.get("isComplete", false)):
			active_count += 1
	if active_count == 0:
		var empty := Label.new()
		empty.text = "No hay construcciones, entrenamientos ni investigaciones en curso."
		empty.add_theme_color_override("font_color", Color("#aeb6a9"))
		parent.add_child(empty)
		return
	for key in ["buildQueues", "trainingQueues"]:
		var kind := "build" if key == "buildQueues" else "training"
		var entries: Variant = city.get(key, [])
		if entries is Array:
			for queue in entries: _add_queue_row(parent, queue, kind)
	if research is Array:
		for queue in research: _add_queue_row(parent, queue, "research")

func _add_queue_row(parent: VBoxContainer, queue_variant: Variant, kind: String) -> void:
	if not queue_variant is Dictionary: return
	var queue: Dictionary = queue_variant
	if bool(queue.get("isComplete", false)): return
	var queue_id := str(queue.get("id", ""))
	if queue_id.is_empty(): return
	var row := HBoxContainer.new()
	parent.add_child(row)
	var item_name := str(queue.get("buildingType", queue.get("unitType", queue.get("techId", "Investigación")))).replace("_", " ").capitalize()
	var target_level := int(queue.get("targetLevel", 0))
	if target_level > 0: item_name += " · Nv " + str(target_level)
	var completes_at := str(queue.get("completesAt", ""))
	var seconds_left := 0.0
	if not completes_at.is_empty():
		seconds_left = maxf(0.0, float(Time.get_unix_time_from_datetime_string(completes_at)) - (float(Time.get_unix_time_from_system()) + _clock_offset_seconds))
	var label := Label.new()
	label.text = item_name + " · " + _format_duration(seconds_left)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_color_override("font_color", Color("#e9e1cf"))
	row.add_child(label)
	_queue_rows.append({"label": label, "name": item_name, "completesAt": completes_at})
	row.add_child(_asset_icon("res://assets/ui/etheria/icons/game-icons/lorc/hourglass.svg", 20))
	var cancel := Button.new()
	cancel.text = "Cancelar"
	cancel.pressed.connect(_emit_queue_cancel.bind(kind, queue_id))
	row.add_child(cancel)

func _start_queue_clock() -> void:
	if _queue_rows.is_empty(): return
	_queue_timer = Timer.new()
	_queue_timer.name = "Actualización de colas de ciudad"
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
			label.text = str(row_data.get("name", "Cola")) + " · horario no disponible"
			continue
		var deadline := float(Time.get_unix_time_from_datetime_string(completes_at))
		if deadline <= 0.0:
			label.text = str(row_data.get("name", "Cola")) + " · horario no disponible"
			continue
		var remaining := maxi(0, roundi(deadline - (float(Time.get_unix_time_from_system()) + _clock_offset_seconds)))
		if remaining == 0:
			var due_since := int(row_data.get("dueSinceMsec", -1))
			if due_since < 0:
				due_since = Time.get_ticks_msec()
				row_data["dueSinceMsec"] = due_since
			var grace_left := maxi(0, _completion_refresh_grace_msec - (Time.get_ticks_msec() - due_since))
			if grace_left == 0:
				label.text = str(row_data.get("name", "Cola")) + " · tiempo cumplido, verificando servidor…"
				completion_due = true
			else:
				label.text = "%s · tiempo cumplido, verificando en %d s…" % [str(row_data.get("name", "Cola")), ceili(float(grace_left) / 1000.0)]
		else:
			row_data["dueSinceMsec"] = -1
			label.text = str(row_data.get("name", "Cola")) + " · " + _format_duration(remaining)
	if completion_due and not _queue_refresh_pending:
		_queue_refresh_pending = true
		if is_instance_valid(_queue_timer): _queue_timer.stop()
		queue_refresh_requested.emit()

func resume_queue_clock() -> void:
	if _queue_rows.is_empty(): return
	_queue_refresh_pending = false
	for row_data in _queue_rows: row_data["dueSinceMsec"] = -1
	if is_instance_valid(_queue_timer): _queue_timer.start()

func _emit_building_selected(building: Dictionary) -> void:
	building_selected.emit(building)

func _emit_queue_cancel(kind: String, queue_id: String) -> void:
	queue_cancel_requested.emit(kind, queue_id)

func _emit_building_create(picker: OptionButton) -> void:
	if picker.item_count == 0 or picker.selected < 0: return
	var placement: Variant = picker.get_item_metadata(picker.selected)
	if not placement is Dictionary: return
	building_create_requested.emit(str(placement.get("type", "")), int(placement.get("x", -1)), int(placement.get("y", -1)))

func _section_title(text_value: String) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_color_override("font_color", Color("#d3b464"))
	label.add_theme_font_size_override("font_size", 13)
	return label

func _asset_icon(path: String, icon_size: float) -> TextureRect:
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(icon_size, icon_size)
	icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists(path): icon.texture = load(path) as Texture2D
	return icon

func _format_number(value: Variant) -> String:
	return String.num_int64(int(value)) if value is int or value is float else str(value)

func _format_duration(seconds: float) -> String:
	var total := maxi(0, roundi(seconds))
	if total < 60: return str(total) + " s"
	if total < 3600: return str(total / 60) + " min"
	return str(total / 3600) + " h " + str((total % 3600) / 60) + " min"
