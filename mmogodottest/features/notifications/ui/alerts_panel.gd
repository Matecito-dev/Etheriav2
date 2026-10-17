extends PanelContainer

signal closed
signal notifications_refresh_requested
signal reports_refresh_requested
signal barbarian_alerts_refresh_requested
signal winter_refresh_requested
signal notification_read_requested(notification_id: String)
signal notifications_read_all_requested
signal report_read_requested(report_id: String)
signal barbarian_alert_read_requested(alert_id: String)

var _mode := "notifications"
var _notifications: Array = []
var _reports: Array = []
var _barbarian_alerts: Array = []
var _winter_pressure: Dictionary = {}
var _selected_notification := ""
var _selected_report := ""
var _selected_barbarian_alert := ""
var _status: Label
var _list: VBoxContainer
var _detail: VBoxContainer
var _read_all_button: Button

func configure(initial_mode: String = "notifications") -> void:
	_mode = initial_mode if ["notifications", "reports", "barbarians", "winter"].has(initial_mode) else "notifications"
	_build_ui()
	_show_mode()

func current_mode() -> String:
	return _mode

func refresh_current_mode() -> void:
	match _mode:
		"reports": reports_refresh_requested.emit()
		"barbarians": barbarian_alerts_refresh_requested.emit()
		"winter": winter_refresh_requested.emit()
		_: notifications_refresh_requested.emit()

func set_notifications(data: Dictionary) -> void:
	var entries: Variant = data.get("notifications", [])
	_notifications = entries if entries is Array else []
	_render_items()
	var unread := 0
	for entry in _notifications:
		if entry is Dictionary and not bool(entry.get("read", false)): unread += 1
	_status.text = "%d notificaciones · %d sin leer" % [_notifications.size(), unread]

func set_reports(data: Dictionary) -> void:
	var entries: Variant = data.get("reports", [])
	_reports = entries if entries is Array else []
	_render_items()
	_status.text = "%d informes · %d sin leer" % [_reports.size(), int(data.get("unreadCount", 0))]

func set_barbarian_alerts(data: Dictionary) -> void:
	var entries: Variant = data.get("alerts", [])
	_barbarian_alerts = entries if entries is Array else []
	_render_items()
	var unread := 0
	for entry in _barbarian_alerts:
		if entry is Dictionary and not bool(entry.get("read", false)): unread += 1
	_status.text = "%d alertas bárbaras · %d sin leer" % [_barbarian_alerts.size(), unread]

func set_winter_pressure(data: Dictionary) -> void:
	_winter_pressure = data
	_render_items()
	_status.text = "Presión de invierno · %s" % str(data.get("currentSeason", "estación desconocida"))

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
	title.text = "NOTICIAS DEL REINO"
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
	var notification_tab := Button.new()
	notification_tab.text = "Notificaciones"
	notification_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	notification_tab.pressed.connect(_select_mode.bind("notifications"))
	tabs.add_child(notification_tab)
	var report_tab := Button.new()
	report_tab.text = "Reportes"
	report_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	report_tab.pressed.connect(_select_mode.bind("reports"))
	tabs.add_child(report_tab)
	var barbarian_tab := Button.new()
	barbarian_tab.text = "Bárbaros"
	barbarian_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	barbarian_tab.pressed.connect(_select_mode.bind("barbarians"))
	tabs.add_child(barbarian_tab)
	var winter_tab := Button.new()
	winter_tab.text = "Invierno"
	winter_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	winter_tab.pressed.connect(_select_mode.bind("winter"))
	tabs.add_child(winter_tab)
	_read_all_button = Button.new()
	_read_all_button.text = "Marcar todas leídas"
	_read_all_button.pressed.connect(func() -> void: notifications_read_all_requested.emit())
	tabs.add_child(_read_all_button)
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
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	content.add_child(_list)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 5)
	content.add_child(_detail)
	_render_items()

func _select_mode(mode: String) -> void:
	_mode = mode
	_selected_notification = ""
	_selected_report = ""
	_selected_barbarian_alert = ""
	_show_mode()
	_render_items()
	refresh_current_mode()

func _show_mode() -> void:
	if not is_instance_valid(_list): return
	_read_all_button.visible = _mode == "notifications"
	_render_items()

func _render_items() -> void:
	if not is_instance_valid(_list): return
	for child in _list.get_children(): child.queue_free()
	for child in _detail.get_children(): child.queue_free()
	if _mode == "winter":
		_render_winter()
		return
	var items: Array = []
	match _mode:
		"reports": items = _reports
		"barbarians": items = _barbarian_alerts
		_: items = _notifications
	if items.is_empty():
		_list.add_child(_muted("No hay elementos en esta sección."))
		return
	for item_variant in items:
		if not item_variant is Dictionary: continue
		var item: Dictionary = item_variant
		var id := str(item.get("id", ""))
		var unread := false
		if _mode == "notifications" or _mode == "barbarians": unread = not bool(item.get("read", false))
		else: unread = str(item.get("readAt", "")).is_empty()
		var title := str(item.get("title", "Notificación" if _mode == "notifications" else "Informe"))
		var summary := str(item.get("body", "")) if _mode == "notifications" else str(item.get("summary", ""))
		if _mode == "barbarians":
			title = str(item.get("campName", "Alerta bárbara"))
			summary = "Poder estimado %s · llegada %s" % [str(item.get("estimatedPower", "?")), _time_label(str(item.get("arrivesAt", "")))]
		var button := Button.new()
		var time_value := str(item.get("warnedAt", item.get("createdAt", ""))) if _mode == "barbarians" else str(item.get("createdAt", ""))
		button.text = ("● " if unread else "") + title + "\n" + summary + " · " + _time_label(time_value)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_select_item.bind(id))
		_list.add_child(button)
	var selected_id := _selected_notification if _mode == "notifications" else (_selected_barbarian_alert if _mode == "barbarians" else _selected_report)
	var selected: Dictionary = {}
	for item_variant in items:
		if item_variant is Dictionary and str(item_variant.get("id", "")) == selected_id:
			selected = item_variant
			break
	if selected.is_empty():
		_detail.add_child(_muted("Seleccioná una notificación para ver el detalle."))
		return
	var detail_title := Label.new()
	detail_title.text = str(selected.get("campName", "Alerta bárbara")) if _mode == "barbarians" else str(selected.get("title", ""))
	detail_title.add_theme_color_override("font_color", Color("#f0d390"))
	detail_title.add_theme_font_size_override("font_size", 17)
	_detail.add_child(detail_title)
	_detail.add_child(_muted(str(selected.get("type", "")) + " · " + _time_label(str(selected.get("createdAt", "")))))
	var body := Label.new()
	body.text = str(selected.get("body", selected.get("summary", "")))
	if _mode == "barbarians":
		body.text = "Campamento: %s\nPoder estimado: %s\nLlegada prevista: %s\nArquetipo: %s" % [str(selected.get("campName", "")), str(selected.get("estimatedPower", "?")), _time_label(str(selected.get("arrivesAt", ""))), str(selected.get("archetype", "desconocido"))]
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_color_override("font_color", Color("#e8e0cf"))
	_detail.add_child(body)
	var unread_selected := false
	if _mode == "notifications" or _mode == "barbarians": unread_selected = not bool(selected.get("read", false))
	else: unread_selected = str(selected.get("readAt", "")).is_empty()
	if unread_selected:
		var mark := Button.new()
		mark.text = "Marcar como leído"
		mark.size_flags_horizontal = Control.SIZE_SHRINK_END
		if _mode == "barbarians": mark.pressed.connect(func() -> void: barbarian_alert_read_requested.emit(selected_id))
		else: mark.pressed.connect(_mark_selected_read.bind(selected_id))
		_detail.add_child(mark)

func _render_winter() -> void:
	if _winter_pressure.is_empty():
		_list.add_child(_muted("No hay datos de presión estacional cargados."))
		return
	var season := str(_winter_pressure.get("currentSeason", "DESCONOCIDA"))
	var is_winter := bool(_winter_pressure.get("isWinter", false))
	var zone: Dictionary = _winter_pressure.get("zone", {}) if _winter_pressure.get("zone", {}) is Dictionary else {}
	_detail.add_child(_heading("INVIERNO" if is_winter else "PRESIÓN ESTACIONAL"))
	_detail.add_child(_muted("Estación: %s · Zona: %s (intensidad %.2f)" % [season, str(zone.get("name", "desconocida")), float(zone.get("intensity", 1.0))]))
	_detail.add_child(_muted("Alimento actual: %s · Reserva mínima: %s" % [_format_number(int(_winter_pressure.get("currentFood", 0))), _format_number(int(_winter_pressure.get("minimumReserve", 0)))]))
	_detail.add_child(_muted("Consumo: %s/h · Balance: %s/h" % [_format_number(int(_winter_pressure.get("hourlyConsumption", 0))), _format_signed(int(_winter_pressure.get("netFoodPerHour", 0)))]))
	var hours := float(_winter_pressure.get("hoursUntilStarvation", -1))
	if hours >= 0:
		var risk_color := Color("#ff9d82") if hours < 24.0 else Color("#e0d2a8")
		var risk := Label.new()
		risk.text = "Sin reservas, el cálculo estima %.1f horas hasta la escasez." % hours
		risk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		risk.add_theme_color_override("font_color", risk_color)
		_detail.add_child(risk)
	else:
		_detail.add_child(_muted("El balance actual no proyecta escasez de alimento."))
	if not is_winter:
		_detail.add_child(_muted("Las reglas de invierno no están activas en esta estación."))
	var state: Variant = _winter_pressure.get("winterState")
	if state is Dictionary and not state.is_empty(): _detail.add_child(_muted("Estado de invierno: " + JSON.stringify(state, "  ")))

func _select_item(id: String) -> void:
	if _mode == "notifications": _selected_notification = id
	elif _mode == "barbarians": _selected_barbarian_alert = id
	else: _selected_report = id
	_render_items()

func _mark_selected_read(id: String) -> void:
	if _mode == "notifications": notification_read_requested.emit(id)
	else: report_read_requested.emit(id)

func _heading(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color("#f0d390"))
	label.add_theme_font_size_override("font_size", 17)
	return label

func _format_number(value: int) -> String:
	return "%.1fk" % (float(value) / 1000.0) if value >= 1000 else str(value)

func _format_signed(value: int) -> String:
	return ("+" if value > 0 else "") + _format_number(value)

func _muted(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#aeb6a9"))
	return label

func _time_label(value: String) -> String:
	if value.is_empty(): return ""
	var unix_time := int(Time.get_unix_time_from_datetime_string(value))
	var parts := Time.get_datetime_dict_from_unix_time(unix_time)
	return "%02d/%02d %02d:%02d" % [parts.day, parts.month, parts.hour, parts.minute]
