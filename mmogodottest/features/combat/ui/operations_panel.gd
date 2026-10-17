extends PanelContainer

signal closed
signal load_requested(section: String)
signal operation_requested(operation: String, payload: Dictionary)
signal rally_join_requested(rally_id: String, units: Array)
signal rally_cancel_requested(rally_id: String)

const UNIT_LABELS := {
	"WARRIOR": "Guerrero", "ARCHER": "Arquero", "CAVALRY": "Caballería", "SIEGE": "Asedio",
	"PIKEMAN": "Piquero", "CROSSBOWMAN": "Ballestero", "CATAPULT": "Catapulta", "SPY": "Espía",
}
const SECTION_LABELS := {"attack": "Ataque", "scout": "Reconocimiento", "espionage": "Espionaje", "rally": "Rally de alianza"}

var _snapshot: Dictionary = {}
var _city_id := ""
var _world_id := ""
var _player_id := ""
var _section := "attack"
var _cities: Array = []
var _camps: Array = []
var _rallies: Array = []
var _missions: Array = []
var _selected_target_id := ""
var _selected_target_type := "CITY"
var _status: Label
var _content: VBoxContainer
var _unit_spins: Dictionary = {}
var _target_picker: OptionButton
var _launch_minutes: SpinBox

func configure(snapshot: Dictionary, player_id: String, initial_section: String) -> void:
	_snapshot = snapshot.duplicate(true)
	var city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	_city_id = str(city.get("id", ""))
	_world_id = str(city.get("worldId", ""))
	_player_id = player_id
	_section = initial_section if SECTION_LABELS.has(initial_section) else "attack"
	_build_shell()
	_render()
	load_requested.emit(_section)

func current_section() -> String:
	return _section

func set_cities(data: Dictionary) -> void:
	var rows: Variant = data.get("cities", [])
	_cities = rows if rows is Array else []
	if not _has_target(_selected_target_id, _selected_target_type): _select_first_target()
	_render()

func set_camps(data: Dictionary) -> void:
	if not str(data.get("worldId", _world_id)).is_empty() and str(data.get("worldId", _world_id)) != _world_id:
		_camps.clear()
	else:
		var rows: Variant = data.get("barbarianCamps", data.get("camps", []))
		_camps = rows if rows is Array else []
	if not _has_target(_selected_target_id, _selected_target_type): _select_first_target()
	_render()

func set_rallies(data: Dictionary) -> void:
	var rows: Variant = data.get("rallies", [])
	_rallies = rows if rows is Array else []
	_render()

func set_missions(data: Dictionary) -> void:
	var rows: Variant = data.get("missions", [])
	_missions = rows if rows is Array else []
	_render()

func set_result(data: Dictionary, message: String = "Operación recibida por el servidor.") -> void:
	_set_status(message, Color("#b4d8ab"))
	if _section == "scout" and data.has("report"):
		var report: Dictionary = data.get("report", {}) if data.get("report", {}) is Dictionary else {}
		var summary := str(report.get("summary", "Reconocimiento completado."))
		var payload: Dictionary = report.get("payload", {}) if report.get("payload", {}) is Dictionary else {}
		var details := Label.new()
		details.text = summary + ("\n" + JSON.stringify(payload, "  ") if not payload.is_empty() else "")
		details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		details.add_theme_color_override("font_color", Color("#e0dccd"))
		_content.add_child(details)
	_render_lists_only()

func set_error(message: String) -> void:
	_set_status(message, Color("#ff9d82"))

func set_notice(message: String) -> void:
	_set_status(message, Color("#b4d8ab"))

func _build_shell() -> void:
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
	title.text = "OPERACIONES MILITARES"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	root.add_child(tabs)
	for key in ["attack", "scout", "espionage", "rally"]:
		var button := Button.new()
		button.text = SECTION_LABELS[key]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_select_section.bind(key))
		tabs.add_child(button)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.text = "Cargando objetivos del mismo mundo…"
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 7)
	scroll.add_child(_content)

func _select_section(section: String) -> void:
	_section = section
	_set_status("Cargando %s…" % SECTION_LABELS.get(section, "operación"), Color("#aeb6a9"))
	_render()
	load_requested.emit(_section)

func _render() -> void:
	if not is_instance_valid(_content): return
	if not _has_target(_selected_target_id, _selected_target_type): _select_first_target()
	for child in _content.get_children():
		child.queue_free()
	_unit_spins.clear()
	_target_picker = null
	_launch_minutes = null
	if _section == "attack":
		_content.add_child(_muted("Selecciona una ciudad del mismo mundo y envía tropas. El servidor valida protección, alianza, disponibilidad y resultado."))
		_add_target_picker()
		_add_unit_picker(false)
		_add_action_button("Lanzar ataque", "attack")
	elif _section == "scout":
		_content.add_child(_muted("El reconocimiento consume un espía. La API registra el informe y calcula detección y pérdidas."))
		_add_target_picker()
		_add_action_button("Enviar reconocimiento", "scout")
		_add_mission_list()
	elif _section == "espionage":
		_content.add_child(_muted("El espionaje envía un espía a otra ciudad. La misión y su resultado se resuelven en el servidor."))
		_add_target_picker()
		_add_action_button("Enviar espía", "espionage")
		_add_mission_list()
	else:
		_content.add_child(_muted("Los rallies son exclusivos de tu alianza. Crea una convocatoria o suma tropas a una que siga abierta."))
		_add_target_picker()
		_add_unit_picker(false)
		var launch_row := HBoxContainer.new()
		var launch_label := _muted("Sale en minutos")
		launch_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		launch_row.add_child(launch_label)
		_launch_minutes = SpinBox.new()
		_launch_minutes.min_value = 5
		_launch_minutes.max_value = 120
		_launch_minutes.step = 5
		_launch_minutes.value = 30
		launch_row.add_child(_launch_minutes)
		_content.add_child(launch_row)
		_add_action_button("Crear rally contra este campamento" if _selected_target_type == "BARBARIAN_CAMP" else "Crear rally contra esta ciudad", "rally_create")
		_add_rally_list()

func _add_target_picker() -> void:
	var row := HBoxContainer.new()
	var label := _muted("Objetivo")
	row.add_child(label)
	_target_picker = OptionButton.new()
	_target_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var selected_index := -1
	for city_variant in _cities:
		if not city_variant is Dictionary: continue
		var city: Dictionary = city_variant
		var target_id := str(city.get("id", ""))
		if target_id.is_empty() or target_id == _city_id or str(city.get("userId", "")) == _player_id: continue
		var alliance_name := " · alianza" if not str(city.get("allianceId", "")).is_empty() else ""
		_target_picker.add_item("%s%s · poder %s" % [str(city.get("name", "Ciudad")), alliance_name, _format_number(int(city.get("power", 0)))])
		_target_picker.set_item_metadata(_target_picker.item_count - 1, {"type": "CITY", "id": target_id})
		if target_id == _selected_target_id and _selected_target_type == "CITY": selected_index = _target_picker.item_count - 1
	if _section == "scout" or _section == "rally":
		for camp_variant in _camps:
			if not camp_variant is Dictionary: continue
			var camp: Dictionary = camp_variant
			var target_id := str(camp.get("id", ""))
			if target_id.is_empty() or str(camp.get("status", "ACTIVE")) != "ACTIVE": continue
			_target_picker.add_item("%s · campamento nv. %s · poder %s" % [str(camp.get("name", "Campamento bárbaro")), str(camp.get("level", 1)), _format_number(int(camp.get("estimatedPower", 0)))])
			_target_picker.set_item_metadata(_target_picker.item_count - 1, {"type": "BARBARIAN_CAMP", "id": target_id})
			if target_id == _selected_target_id and _selected_target_type == "BARBARIAN_CAMP": selected_index = _target_picker.item_count - 1
	if _target_picker.item_count > 0:
		_target_picker.select(selected_index if selected_index >= 0 else 0)
		_on_target_selected(_target_picker.selected)
	else:
		_target_picker.add_item("No hay objetivos disponibles en este mundo")
		_target_picker.disabled = true
		_selected_target_id = ""
	_target_picker.item_selected.connect(_on_target_selected)
	row.add_child(_target_picker)
	_content.add_child(row)

func _add_unit_picker(include_spy: bool) -> void:
	var heading := Label.new()
	heading.text = "TROPAS"
	heading.add_theme_color_override("font_color", Color("#f0d390"))
	_content.add_child(heading)
	var units_variant: Variant = (_snapshot.get("city", {}) as Dictionary).get("units", [])
	var available: Dictionary = {}
	if units_variant is Array:
		for unit_variant in units_variant:
			if unit_variant is Dictionary:
				available[str(unit_variant.get("type", ""))] = int(unit_variant.get("count", 0))
	var found := false
	for unit_type in UNIT_LABELS:
		if unit_type == "SPY" and not include_spy: continue
		var count := int(available.get(unit_type, 0))
		if count <= 0: continue
		found = true
		var row := HBoxContainer.new()
		var label := _muted("%s · %d disponibles" % [UNIT_LABELS[unit_type], count])
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var spin := SpinBox.new()
		spin.min_value = 0
		spin.max_value = count
		spin.step = 1
		spin.value = 1 if _unit_spins.is_empty() else 0
		spin.custom_minimum_size.x = 84
		row.add_child(spin)
		_content.add_child(row)
		_unit_spins[unit_type] = spin
	if not found:
		_content.add_child(_muted("No hay unidades disponibles en la ciudad."))

func _add_action_button(label: String, operation: String) -> void:
	var button := Button.new()
	if operation == "rally_create": button.name = "CreateRallyButton"
	button.text = label
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.disabled = _target_picker == null or _target_picker.disabled
	if operation == "scout" or operation == "espionage":
		button.disabled = button.disabled or _available_spies() < 1
	button.pressed.connect(_submit_operation.bind(operation))
	_content.add_child(button)

func _submit_operation(operation: String) -> void:
	if _selected_target_id.is_empty():
		set_error("Selecciona un objetivo disponible del mismo mundo.")
		return
	var payload := {"cityId": _city_id, "targetCityId": _selected_target_id}
	match operation:
		"attack":
			var units := _collect_units()
			if units.is_empty(): set_error("Selecciona al menos una unidad."); return
			payload["units"] = units
		"scout":
			payload = {"cityId": _city_id, "targetType": _selected_target_type, "targetId": _selected_target_id}
		"espionage":
			payload = {"spyCityId": _city_id, "targetCityId": _selected_target_id}
		"rally_create":
			payload = {"cityId": _city_id, "minutesUntilLaunch": int(_launch_minutes.value)}
			if _selected_target_type == "BARBARIAN_CAMP": payload["targetCampId"] = _selected_target_id
			else: payload["targetCityId"] = _selected_target_id
			operation = "rally_create"
	operation_requested.emit(operation, payload)

func _add_rally_list() -> void:
	_content.add_child(_muted("RALLIES ABIERTOS"))
	if _rallies.is_empty():
		_content.add_child(_muted("No hay rallies abiertos de tu alianza."))
		return
	for rally_variant in _rallies:
		if not rally_variant is Dictionary: continue
		var rally: Dictionary = rally_variant
		var row := HBoxContainer.new()
		var target_name := _rally_target_name(rally)
		var label := _muted("%s · salida %s" % [target_name, str(rally.get("launchAt", ""))])
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var join := Button.new()
		if str(rally.get("createdByCityId", "")) == _city_id:
			join.text = "Cancelar"
			join.pressed.connect(_cancel_rally.bind(str(rally.get("id", ""))))
		else:
			join.text = "Unirme"
			join.disabled = _collect_units().is_empty()
			join.pressed.connect(_join_rally.bind(str(rally.get("id", ""))))
		row.add_child(join)
		_content.add_child(row)

func _join_rally(rally_id: String) -> void:
	var units := _collect_units()
	if rally_id.is_empty() or units.is_empty():
		set_error("Selecciona unidades antes de unirte al rally.")
		return
	rally_join_requested.emit(rally_id, units)

func _cancel_rally(rally_id: String) -> void:
	if rally_id.is_empty(): return
	rally_cancel_requested.emit(rally_id)

func _add_mission_list() -> void:
	_content.add_child(_muted("MISIONES RECIENTES"))
	if _missions.is_empty():
		_content.add_child(_muted("No hay misiones de espionaje para mostrar."))
		return
	for mission_variant in _missions:
		if not mission_variant is Dictionary: continue
		var mission: Dictionary = mission_variant
		var status := str(mission.get("status", ""))
		var status_label: String = str({"TRAVELING": "En camino", "SUCCESS": "Informe disponible", "CAUGHT": "Espía capturado", "FAILED": "Fallida"}.get(status, status))
		_content.add_child(_muted("%s · %s · llegada %s" % [str(mission.get("targetCityId", "Ciudad")), status_label, str(mission.get("arrivesAt", ""))]))
		var intel: Variant = mission.get("result", {})
		if intel is Dictionary and not intel.is_empty():
			_content.add_child(_muted("Informe de inteligencia: " + JSON.stringify(intel, "  ")))

func _collect_units() -> Array:
	var units: Array = []
	for unit_type in _unit_spins:
		var spin := _unit_spins[unit_type] as SpinBox
		if int(spin.value) > 0: units.append({"type": unit_type, "count": int(spin.value)})
	return units

func _available_spies() -> int:
	var city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	var units: Variant = city.get("units", [])
	if units is Array:
		for unit_variant in units:
			if unit_variant is Dictionary and str(unit_variant.get("type", "")) == "SPY": return int(unit_variant.get("count", 0))
	return 0

func _render_lists_only() -> void:
	if _section == "rally": _add_rally_list()
	elif _section == "espionage" or _section == "scout": _add_mission_list()

func _on_target_selected(index: int) -> void:
	if is_instance_valid(_target_picker) and index >= 0 and index < _target_picker.item_count:
		var target: Variant = _target_picker.get_item_metadata(index)
		if target is Dictionary:
			_selected_target_type = str(target.get("type", "CITY"))
			_selected_target_id = str(target.get("id", ""))
			var rally_button := _content.find_child("CreateRallyButton", true, false) as Button
			if rally_button != null:
				rally_button.text = "Crear rally contra este campamento" if _selected_target_type == "BARBARIAN_CAMP" else "Crear rally contra esta ciudad"

func _has_target(target_id: String, target_type: String) -> bool:
	if target_id.is_empty(): return false
	if target_type == "BARBARIAN_CAMP":
		if _section != "scout" and _section != "rally": return false
		for camp_variant in _camps:
			if camp_variant is Dictionary and str(camp_variant.get("id", "")) == target_id and str(camp_variant.get("status", "ACTIVE")) == "ACTIVE": return true
		return false
	for city_variant in _cities:
		if city_variant is Dictionary and str(city_variant.get("id", "")) == target_id and target_id != _city_id and str(city_variant.get("userId", "")) != _player_id: return true
	return false

func _select_first_target() -> void:
	for city_variant in _cities:
		if city_variant is Dictionary:
			var city: Dictionary = city_variant
			var target_id := str(city.get("id", ""))
			if not target_id.is_empty() and target_id != _city_id and str(city.get("userId", "")) != _player_id:
				_selected_target_type = "CITY"
				_selected_target_id = target_id
				return
	if _section == "scout" or _section == "rally":
		for camp_variant in _camps:
			if camp_variant is Dictionary and str(camp_variant.get("status", "ACTIVE")) == "ACTIVE":
				_selected_target_type = "BARBARIAN_CAMP"
				_selected_target_id = str(camp_variant.get("id", ""))
				if not _selected_target_id.is_empty(): return
	_selected_target_type = "CITY"
	_selected_target_id = ""

func _rally_target_name(rally: Dictionary) -> String:
	var camp_id := str(rally.get("targetCampId", ""))
	if not camp_id.is_empty():
		for camp_variant in _camps:
			if camp_variant is Dictionary and str(camp_variant.get("id", "")) == camp_id:
				return "%s · campamento" % str(camp_variant.get("name", "Campamento bárbaro"))
		return "Campamento bárbaro"
	var city_id := str(rally.get("targetCityId", ""))
	for city_variant in _cities:
		if city_variant is Dictionary and str(city_variant.get("id", "")) == city_id:
			return str(city_variant.get("name", "Ciudad objetivo"))
	return str(rally.get("targetCityName", "Ciudad objetivo"))

func _set_status(message: String, color: Color) -> void:
	if not is_instance_valid(_status): return
	_status.text = message
	_status.add_theme_color_override("font_color", color)

func _muted(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#aeb6a9"))
	return label

func _format_number(value: int) -> String:
	return "%.1fk" % (float(value) / 1000.0) if value >= 1000 else str(value)
