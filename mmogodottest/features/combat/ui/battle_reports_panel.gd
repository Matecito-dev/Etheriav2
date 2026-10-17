extends PanelContainer

signal closed
signal mark_read_requested(report_id: String)

var _clock_offset_seconds := 0.0
var _city_id := ""
var _reports: Array = []
var _battles: Array = []
var _reports_list: VBoxContainer
var _battles_list: VBoxContainer
var _status: Label

func configure(snapshot: Dictionary, clock_offset_seconds: float) -> void:
	_clock_offset_seconds = clock_offset_seconds
	var city: Dictionary = snapshot.get("city", {}) if snapshot.get("city", {}) is Dictionary else {}
	_city_id = str(city.get("id", ""))
	_build_ui()

func set_reports(data: Dictionary) -> void:
	var entries: Variant = data.get("reports", [])
	_reports = entries if entries is Array else []
	_render_reports()
	if is_instance_valid(_status):
		_status.text = "%d informes recientes." % _reports.size()
		_status.add_theme_color_override("font_color", Color("#aeb6a9"))

func set_battles(data: Dictionary) -> void:
	var entries: Variant = data.get("battles", [])
	_battles = entries if entries is Array else []
	_render_battles()

func set_error(message: String) -> void:
	if not is_instance_valid(_status): return
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#ff9d82"))

func _build_ui() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.055, 0.05, 0.98)
	style.border_color = Color("#a98239")
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	add_theme_stylebox_override("panel", style)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	var heading := HBoxContainer.new()
	root.add_child(heading)
	var title := Label.new()
	title.text = "INFORMES DE BATALLA"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close_button := Button.new()
	close_button.text = "Cerrar"
	close_button.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close_button)
	_status = Label.new()
	_status.text = "Cargando informes y movimientos…"
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	scroll.add_child(content)
	var active_title := _heading_label("COMBATES ACTIVOS")
	content.add_child(active_title)
	_battles_list = VBoxContainer.new()
	_battles_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_battles_list.add_theme_constant_override("separation", 5)
	content.add_child(_battles_list)
	var reports_title := _heading_label("RESULTADOS RECIENTES")
	content.add_child(reports_title)
	_reports_list = VBoxContainer.new()
	_reports_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reports_list.add_theme_constant_override("separation", 7)
	content.add_child(_reports_list)
	_render_battles()
	_render_reports()

func _heading_label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", Color("#d3b464"))
	return label

func _render_battles() -> void:
	if not is_instance_valid(_battles_list): return
	for child in _battles_list.get_children(): child.queue_free()
	if _battles.is_empty():
		_battles_list.add_child(_muted_label("No hay batallas en curso para esta ciudad."))
		return
	for battle_variant in _battles:
		if not battle_variant is Dictionary: continue
		var battle: Dictionary = battle_variant
		var attacker_city_id := str(battle.get("attackerCityId", ""))
		var defender_city_id := str(battle.get("defenderCityId", ""))
		var is_barbarian := bool(battle.get("isBarbarian", false))
		var route := ""
		if is_barbarian:
			route = "Tu marcha → campamento bárbaro" if attacker_city_id == _city_id else "Campamento bárbaro → tu ciudad"
		elif attacker_city_id == _city_id:
			route = "Tu ataque → %s" % _city_label(defender_city_id)
		else:
			route = "Ataque de %s a tu ciudad" % _city_label(attacker_city_id)
		var arrival := str(battle.get("arrivesAt", ""))
		var row := _card()
		var content := row.get_child(0) as VBoxContainer
		var label := _body_label("%s\n%s · %s" % [route, _movement_status(str(battle.get("status", "MARCHING"))), _eta(arrival)])
		content.add_child(label)
		_battles_list.add_child(row)

func _render_reports() -> void:
	if not is_instance_valid(_reports_list): return
	for child in _reports_list.get_children(): child.queue_free()
	if _reports.is_empty():
		_reports_list.add_child(_muted_label("Todavía no hay resultados."))
		return
	for report_variant in _reports:
		if not report_variant is Dictionary: continue
		var report: Dictionary = report_variant
		var card := _card()
		var content := card.get_child(0) as VBoxContainer
		var header := HBoxContainer.new()
		content.add_child(header)
		var title := Label.new()
		var outcome := str(report.get("status", "RESULTADO"))
		title.text = ("● " if not bool(report.get("read", true)) else "") + _outcome_label(outcome)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.add_theme_color_override("font_color", Color("#e5c47b") if outcome == "VICTORY" else Color("#e8a18a"))
		header.add_child(title)
		var date_text := _date_label(str(report.get("createdAt", "")))
		var date := _muted_label(date_text)
		header.add_child(date)
		var is_barbarian := bool(report.get("isBarbarian", false))
		var attacker_city_id := str(report.get("attackerCityId", ""))
		var defender_city_id := str(report.get("defenderCityId", ""))
		var attacker := str(report.get("attackerName", "Tu ciudad" if attacker_city_id == _city_id or is_barbarian else _city_label(attacker_city_id)))
		var defender := str(report.get("defenderName", "Tu ciudad" if defender_city_id == _city_id else _city_label(defender_city_id)))
		content.add_child(_body_label("%s · %s" % [attacker, defender]))
		content.add_child(_muted_label("Pérdidas propias: %s" % _format_losses(report.get("attackerLosses", {}))))
		content.add_child(_muted_label("Pérdidas enemigas: %s" % _format_losses(report.get("defenderLosses", {}))))
		var loot: Dictionary = report.get("loot", {}) if report.get("loot", {}) is Dictionary else {}
		if not loot.is_empty() and _sum_values(loot) > 0:
			content.add_child(_muted_label("Botín · oro %s · madera %s · piedra %s · alimento %s" % [
				_format_number(loot.get("gold", 0)), _format_number(loot.get("wood", 0)),
				_format_number(loot.get("stone", 0)), _format_number(loot.get("food", 0))
			]))
		if not bool(report.get("read", true)) and not bool(report.get("isBarbarian", false)):
			var read_button := Button.new()
			read_button.text = "Marcar como leído"
			read_button.pressed.connect(_emit_mark_read.bind(str(report.get("id", ""))))
			content.add_child(read_button)
		_reports_list.add_child(card)

func _card() -> PanelContainer:
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.11, 0.09, 0.96)
	style.border_color = Color("#66552d")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	card.add_theme_stylebox_override("panel", style)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	card.add_child(stack)
	return card

func _emit_mark_read(report_id: String) -> void:
	if not report_id.is_empty(): mark_read_requested.emit(report_id)

func _body_label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#e9e1cf"))
	return label

func _muted_label(value: String) -> Label:
	var label := _body_label(value)
	label.add_theme_color_override("font_color", Color("#aeb6a9"))
	return label

func _format_losses(value: Variant) -> String:
	if not value is Dictionary or value.is_empty(): return "sin pérdidas"
	var parts := PackedStringArray()
	for unit_type in value.keys():
		parts.append("%s %s" % [str(unit_type).to_lower(), _format_number(value[unit_type])])
	return ", ".join(parts)

func _sum_values(value: Dictionary) -> int:
	var total := 0
	for amount in value.values(): total += int(amount)
	return total

func _format_number(value: Variant) -> String:
	return String.num_int64(int(value)) if value is int or value is float else str(value)

func _outcome_label(value: String) -> String:
	match value:
		"VICTORY": return "Victoria"
		"DEFEAT": return "Derrota"
		"DRAW": return "Empate"
		_: return "Resultado de batalla"

func _movement_status(value: String) -> String:
	match value:
		"RETURNING": return "Regreso"
		"MARCHING": return "En marcha"
		_: return value.capitalize()

func _eta(timestamp: String) -> String:
	if timestamp.is_empty(): return "tiempo no disponible"
	var target := float(Time.get_unix_time_from_datetime_string(timestamp))
	var now := float(Time.get_unix_time_from_system()) + _clock_offset_seconds
	var seconds := maxi(0, roundi(target - now))
	if seconds >= 3600: return "llega en %dh %02dm" % [seconds / 3600, (seconds % 3600) / 60]
	return "llega en %dm" % maxi(1, seconds / 60)

func _date_label(timestamp: String) -> String:
	if timestamp.is_empty(): return ""
	return timestamp.replace("T", " ").trim_suffix("Z").left(16)

func _city_label(city_id: String) -> String:
	return "ciudad #%s" % city_id.right(6) if not city_id.is_empty() else "otra ciudad"
