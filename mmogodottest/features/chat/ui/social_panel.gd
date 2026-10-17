extends PanelContainer

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")

signal closed
signal chat_refresh_requested(channel: String)
signal mail_refresh_requested
signal blocks_refresh_requested
signal cities_refresh_requested
signal chat_send_requested(payload: Dictionary)
signal mail_send_requested(payload: Dictionary)
signal mail_read_requested(message_id: String)
signal block_requested(user_id: String)
signal unblock_requested(user_id: String)

const CHAT_CHANNELS := ["GLOBAL", "ALLIANCE", "PRIVATE"]
const CHANNEL_LABELS := {"GLOBAL": "Mundo", "ALLIANCE": "Alianza", "PRIVATE": "Privado"}

var _snapshot: Dictionary = {}
var _city_id := ""
var _user_id := ""
var _world_id := ""
var _clock_offset_seconds := 0.0
var _mode := "chat"
var _mail_mode := "inbox"
var _channel := "GLOBAL"
var _chat_messages: Array = []
var _mail_inbox: Array = []
var _mail_sent: Array = []
var _blocks: Array = []
var _cities: Array = []
var _selected_mail_id := ""
var _read_pending: Dictionary = {}

var _status: Label
var _chat_page: VBoxContainer
var _mail_page: VBoxContainer
var _blocked_page: VBoxContainer
var _chat_scroll: ScrollContainer
var _chat_list: VBoxContainer
var _chat_channel_picker: OptionButton
var _chat_recipient_picker: OptionButton
var _chat_recipient_row: HBoxContainer
var _chat_input: LineEdit
var _mail_tabs: HBoxContainer
var _mail_list: VBoxContainer
var _mail_detail: VBoxContainer
var _mail_compose: VBoxContainer
var _mail_recipient_picker: OptionButton
var _mail_subject: LineEdit
var _mail_body: TextEdit
var _blocks_list: VBoxContainer
var _block_picker: OptionButton

func configure(snapshot: Dictionary, world_id: String, initial_mode: String, clock_offset_seconds: float, player_id: String = "") -> void:
	_snapshot = snapshot.duplicate(true)
	_world_id = world_id
	_clock_offset_seconds = clock_offset_seconds
	var city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	_city_id = str(city.get("id", ""))
	_user_id = player_id if not player_id.is_empty() else str(city.get("userId", ""))
	_mode = "mail"
	_build_ui()
	_show_mode()

func set_cities(data: Dictionary) -> void:
	var entries: Variant = data.get("cities", [])
	_cities = entries if entries is Array else []
	_render_recipient_pickers()

func set_chat_messages(data: Dictionary) -> void:
	var entries: Variant = data.get("messages", [])
	_chat_messages = entries if entries is Array else []
	_render_chat_messages()
	if is_instance_valid(_status):
		_status.text = "%d mensajes · %s" % [_chat_messages.size(), CHANNEL_LABELS.get(_channel, _channel)]
		_status.add_theme_color_override("font_color", Color("#aeb6a9"))

func set_mail_data(data: Dictionary) -> void:
	var inbox: Variant = data.get("inbox", [])
	var sent: Variant = data.get("sent", [])
	_mail_inbox = inbox if inbox is Array else []
	_mail_sent = sent if sent is Array else []
	_render_mail()
	if is_instance_valid(_status):
		_status.text = "%d sin leer · %d recibidos · %d enviados" % [int(data.get("unreadCount", 0)), _mail_inbox.size(), _mail_sent.size()]
		_status.add_theme_color_override("font_color", Color("#aeb6a9"))

func set_blocks(data: Dictionary) -> void:
	var entries: Variant = data.get("blocks", [])
	_blocks = entries if entries is Array else []
	_render_blocks()

func set_error(message: String) -> void:
	if is_instance_valid(_status):
		_status.text = message
		_status.add_theme_color_override("font_color", Color("#ff9d82"))

func set_notice(message: String) -> void:
	if is_instance_valid(_status):
		_status.text = message
		_status.add_theme_color_override("font_color", Color("#b4d8ab"))

func current_channel() -> String:
	return _channel

func clear_chat_draft() -> void:
	if is_instance_valid(_chat_input): _chat_input.clear()

func clear_mail_draft() -> void:
	if is_instance_valid(_mail_subject): _mail_subject.clear()
	if is_instance_valid(_mail_body): _mail_body.clear()
	_mail_mode = "sent"
	_show_mail_mode()

func mail_read_failed(message_id: String) -> void:
	_read_pending.erase(message_id)

func refresh_current_mode() -> void:
	match _mode:
		"chat":
			chat_refresh_requested.emit(_channel)
			cities_refresh_requested.emit()
		"mail":
			mail_refresh_requested.emit()
			cities_refresh_requested.emit()
		"blocked":
			blocks_refresh_requested.emit()
			cities_refresh_requested.emit()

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
	title.text = "CORREO"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close_button := Button.new()
	close_button.text = "Cerrar"
	close_button.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close_button)
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	root.add_child(mode_row)
	for mode in ["mail"]:
		var button := Button.new()
		button.text = "Mensajes"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_set_mode.bind(mode))
		mode_row.add_child(button)
	_status = Label.new()
	_status.text = "Cargando comunidad…"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(_status)
	_chat_page = _build_chat_page()
	root.add_child(_chat_page)
	_mail_page = _build_mail_page()
	root.add_child(_mail_page)
	_blocked_page = _build_blocked_page()
	root.add_child(_blocked_page)

func _build_chat_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 6)
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 6)
	page.add_child(controls)
	_chat_channel_picker = OptionButton.new()
	_chat_channel_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for channel in CHAT_CHANNELS:
		_chat_channel_picker.add_item(str(CHANNEL_LABELS[channel]))
		_chat_channel_picker.set_item_metadata(_chat_channel_picker.item_count - 1, channel)
	_chat_channel_picker.item_selected.connect(_on_channel_selected)
	controls.add_child(_chat_channel_picker)
	_chat_recipient_row = HBoxContainer.new()
	_chat_recipient_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_recipient_picker = OptionButton.new()
	_chat_recipient_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_recipient_row.add_child(_chat_recipient_picker)
	controls.add_child(_chat_recipient_row)
	_chat_scroll = ScrollContainer.new()
	_chat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(_chat_scroll)
	_chat_list = VBoxContainer.new()
	_chat_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_list.add_theme_constant_override("separation", 5)
	_chat_scroll.add_child(_chat_list)
	var composer := HBoxContainer.new()
	composer.add_theme_constant_override("separation", 6)
	page.add_child(composer)
	_chat_input = LineEdit.new()
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.max_length = 280
	_chat_input.placeholder_text = "Escribí un mensaje (máximo 280 caracteres)"
	_chat_input.text_submitted.connect(func(_value: String) -> void: _submit_chat())
	composer.add_child(_chat_input)
	var send := Button.new()
	send.text = "Enviar"
	send.pressed.connect(_submit_chat)
	composer.add_child(send)
	_chat_recipient_row.visible = false
	_render_chat_messages()
	return page

func _build_mail_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 6)
	_mail_tabs = HBoxContainer.new()
	_mail_tabs.add_theme_constant_override("separation", 5)
	page.add_child(_mail_tabs)
	for mode in ["inbox", "sent", "compose"]:
		var button := Button.new()
		button.text = {"inbox": "Entrada", "sent": "Enviados", "compose": "Redactar"}[mode]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_set_mail_mode.bind(mode))
		_mail_tabs.add_child(button)
	var content_scroll := ScrollContainer.new()
	content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(content_scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	content_scroll.add_child(content)
	_mail_list = VBoxContainer.new()
	_mail_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mail_list.add_theme_constant_override("separation", 4)
	content.add_child(_mail_list)
	_mail_detail = VBoxContainer.new()
	_mail_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mail_detail.add_theme_constant_override("separation", 5)
	content.add_child(_mail_detail)
	_mail_compose = VBoxContainer.new()
	_mail_compose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mail_compose.add_theme_constant_override("separation", 6)
	_mail_recipient_picker = OptionButton.new()
	_mail_recipient_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mail_compose.add_child(_mail_recipient_picker)
	_mail_subject = LineEdit.new()
	_mail_subject.max_length = 80
	_mail_subject.placeholder_text = "Asunto (máximo 80 caracteres)"
	_mail_compose.add_child(_mail_subject)
	_mail_body = TextEdit.new()
	_mail_body.custom_minimum_size.y = 150
	_mail_body.placeholder_text = "Mensaje (máximo 1200 caracteres)"
	_mail_compose.add_child(_mail_body)
	var send := Button.new()
	send.text = "Enviar mensaje"
	send.pressed.connect(_submit_mail)
	_mail_compose.add_child(send)
	content.add_child(_mail_compose)
	_render_mail()
	_render_recipient_pickers()
	return page

func _build_blocked_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 7)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	page.add_child(row)
	_block_picker = OptionButton.new()
	_block_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_block_picker)
	var block_button := Button.new()
	block_button.text = "Bloquear jugador"
	block_button.pressed.connect(_submit_block)
	row.add_child(block_button)
	_blocks_list = VBoxContainer.new()
	_blocks_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_blocks_list.add_theme_constant_override("separation", 5)
	page.add_child(_blocks_list)
	_render_blocks()
	_render_recipient_pickers()
	return page

func _set_mode(mode: String) -> void:
	_mode = mode
	_show_mode()
	match mode:
		"chat":
			chat_refresh_requested.emit(_channel)
			cities_refresh_requested.emit()
		"mail":
			mail_refresh_requested.emit()
			cities_refresh_requested.emit()
		"blocked":
			blocks_refresh_requested.emit()
			cities_refresh_requested.emit()

func _show_mode() -> void:
	if not is_instance_valid(_chat_page): return
	_chat_page.visible = _mode == "chat"
	_mail_page.visible = _mode == "mail"
	_blocked_page.visible = _mode == "blocked"

func _set_mail_mode(mode: String) -> void:
	_mail_mode = mode
	_selected_mail_id = ""
	_show_mail_mode()
	_render_mail()
	if mode in ["inbox", "sent"]: mail_refresh_requested.emit()
	else: cities_refresh_requested.emit()

func _show_mail_mode() -> void:
	if not is_instance_valid(_mail_list): return
	_mail_list.visible = _mail_mode in ["inbox", "sent"]
	_mail_detail.visible = _mail_mode in ["inbox", "sent"]
	_mail_compose.visible = _mail_mode == "compose"

func _on_channel_selected(index: int) -> void:
	if index < 0: return
	_channel = str(_chat_channel_picker.get_item_metadata(index))
	_chat_recipient_row.visible = _channel == "PRIVATE"
	chat_refresh_requested.emit(_channel)
	if _channel == "PRIVATE": cities_refresh_requested.emit()
	_render_chat_messages()

func _render_chat_messages() -> void:
	if not is_instance_valid(_chat_list): return
	for child in _chat_list.get_children(): child.queue_free()
	if _chat_messages.is_empty():
		_chat_list.add_child(_muted("Todavía no hay mensajes en este canal."))
		return
	for message_variant in _chat_messages:
		if not message_variant is Dictionary: continue
		var message: Dictionary = message_variant
		var row := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.08, 0.11, 0.09, 0.92)
		style.set_corner_radius_all(7)
		style.content_margin_left = 8
		style.content_margin_right = 8
		style.content_margin_top = 6
		style.content_margin_bottom = 6
		row.add_theme_stylebox_override("panel", style)
		var stack := VBoxContainer.new()
		stack.add_theme_constant_override("separation", 3)
		row.add_child(stack)
		var sender := str(message.get("senderName", "Jugador"))
		var stamp := _time_label(str(message.get("createdAt", "")))
		var heading := Label.new()
		heading.text = "%s · %s" % [sender, stamp]
		heading.add_theme_color_override("font_color", Color("#f0d390") if str(message.get("senderUserId", "")) == _user_id else Color("#c8bfae"))
		stack.add_child(heading)
		var body := _body_label(str(message.get("message", "")))
		stack.add_child(body)
		if str(message.get("senderUserId", "")) != _user_id and not str(message.get("senderUserId", "")).is_empty():
			var block := Button.new()
			block.text = "Bloquear a %s" % sender
			block.size_flags_horizontal = Control.SIZE_SHRINK_END
			block.pressed.connect(_confirm_block.bind(str(message.get("senderUserId", "")), sender))
			stack.add_child(block)
		_chat_list.add_child(row)
	_chat_scroll.set_deferred("scroll_vertical", 2147483647)

func _render_mail() -> void:
	if not is_instance_valid(_mail_list): return
	for child in _mail_list.get_children(): child.queue_free()
	for child in _mail_detail.get_children(): child.queue_free()
	_show_mail_mode()
	if _mail_mode == "compose": return
	var messages := _mail_inbox if _mail_mode == "inbox" else _mail_sent
	if messages.is_empty():
		_mail_list.add_child(_muted("No hay mensajes en esta carpeta."))
	else:
		for message_variant in messages:
			if not message_variant is Dictionary: continue
			var message: Dictionary = message_variant
			var id := str(message.get("id", ""))
			var button := Button.new()
			var unread := _mail_mode == "inbox" and str(message.get("readAt", "")).is_empty()
			var counterpart_id := str(message.get("senderUserId", "")) if _mail_mode == "inbox" else str(message.get("recipientUserId", ""))
			var counterpart := _player_label(str(message.get("senderName", "")), counterpart_id) if _mail_mode == "inbox" else _player_label(str(message.get("recipientName", "")), counterpart_id)
			button.text = ("● " if unread else "") + str(message.get("subject", "(sin asunto)")) + "\n" + counterpart + " · " + _time_label(str(message.get("createdAt", "")))
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.pressed.connect(_select_mail.bind(id))
			_mail_list.add_child(button)
	var selected: Dictionary = {}
	for item in messages:
		if item is Dictionary and str(item.get("id", "")) == _selected_mail_id:
			selected = item
			break
	if selected.is_empty():
		_mail_detail.add_child(_muted("Seleccioná un mensaje para leerlo."))
	else:
		var title := Label.new()
		title.text = str(selected.get("subject", ""))
		title.add_theme_color_override("font_color", Color("#f0d390"))
		title.add_theme_font_size_override("font_size", 18)
		_mail_detail.add_child(title)
		var counterpart_id := str(selected.get("senderUserId", "")) if _mail_mode == "inbox" else str(selected.get("recipientUserId", ""))
		var counterpart := _player_label(str(selected.get("senderName", "")), counterpart_id) if _mail_mode == "inbox" else _player_label(str(selected.get("recipientName", "")), counterpart_id)
		_mail_detail.add_child(_muted(("De: " if _mail_mode == "inbox" else "Para: ") + counterpart + " · " + _time_label(str(selected.get("createdAt", "")))))
		var body := _body_label(str(selected.get("body", "")))
		_mail_detail.add_child(body)

func _render_blocks() -> void:
	if not is_instance_valid(_blocks_list): return
	for child in _blocks_list.get_children(): child.queue_free()
	if _blocks.is_empty():
		_blocks_list.add_child(_muted("No bloqueaste a ningún jugador."))
		return
	for block_variant in _blocks:
		if not block_variant is Dictionary: continue
		var block: Dictionary = block_variant
		var id := str(block.get("blockedUserId", ""))
		var row := HBoxContainer.new()
		_blocks_list.add_child(row)
		var name := Label.new()
		name.text = str(block.get("blockedName", "Jugador")) + " · " + _short_id(id)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.add_theme_color_override("font_color", Color("#ddd4c2"))
		row.add_child(name)
		var unblock := Button.new()
		unblock.text = "Desbloquear"
		unblock.pressed.connect(func() -> void: unblock_requested.emit(id))
		row.add_child(unblock)

func _render_recipient_pickers() -> void:
	if is_instance_valid(_chat_recipient_picker):
		_chat_recipient_picker.clear()
		var seen_users: Dictionary = {}
		for city_variant in _cities:
			if not city_variant is Dictionary: continue
			var city: Dictionary = city_variant
			var user_id := str(city.get("userId", ""))
			if user_id.is_empty() or user_id == _user_id or seen_users.has(user_id): continue
			seen_users[user_id] = true
			_chat_recipient_picker.add_item(str(city.get("name", "Jugador")))
			_chat_recipient_picker.set_item_metadata(_chat_recipient_picker.item_count - 1, user_id)
		if _chat_recipient_picker.item_count == 0:
			_chat_recipient_picker.add_item("Sin jugadores disponibles")
			_chat_recipient_picker.disabled = true
		else:
			_chat_recipient_picker.disabled = false
	if is_instance_valid(_mail_recipient_picker):
		_mail_recipient_picker.clear()
		var recipient_count := 0
		for city_variant in _cities:
			if not city_variant is Dictionary: continue
			var city: Dictionary = city_variant
			if str(city.get("userId", "")) == _user_id or str(city.get("id", "")) == _city_id: continue
			_mail_recipient_picker.add_item(str(city.get("name", "Ciudad")))
			_mail_recipient_picker.set_item_metadata(_mail_recipient_picker.item_count - 1, str(city.get("id", "")))
			recipient_count += 1
		_mail_recipient_picker.disabled = recipient_count == 0
		if recipient_count == 0: _mail_recipient_picker.add_item("Sin ciudades disponibles")
	if is_instance_valid(_block_picker):
		_block_picker.clear()
		var blockable_count := 0
		var seen_blockable_users: Dictionary = {}
		for city_variant in _cities:
			if not city_variant is Dictionary: continue
			var city: Dictionary = city_variant
			var user_id := str(city.get("userId", ""))
			if user_id.is_empty() or user_id == _user_id or seen_blockable_users.has(user_id): continue
			seen_blockable_users[user_id] = true
			_block_picker.add_item(str(city.get("name", "Jugador")))
			_block_picker.set_item_metadata(_block_picker.item_count - 1, user_id)
			blockable_count += 1
		_block_picker.disabled = blockable_count == 0
		if blockable_count == 0: _block_picker.add_item("Sin jugadores disponibles")

func _submit_chat() -> void:
	var message := _chat_input.text.strip_edges() if is_instance_valid(_chat_input) else ""
	if message.is_empty(): return
	var payload := {"channel": _channel, "message": message}
	if _channel == "PRIVATE":
		if not is_instance_valid(_chat_recipient_picker) or _chat_recipient_picker.disabled or _chat_recipient_picker.selected < 0:
			set_error("Elegí un jugador del mismo mundo para el chat privado.")
			return
		payload["recipientUserId"] = str(_chat_recipient_picker.get_item_metadata(_chat_recipient_picker.selected))
	chat_send_requested.emit(payload)

func _submit_mail() -> void:
	if not is_instance_valid(_mail_recipient_picker) or _mail_recipient_picker.disabled or _mail_recipient_picker.selected < 0:
		set_error("No hay una ciudad destino disponible.")
		return
	var subject := _mail_subject.text.strip_edges() if is_instance_valid(_mail_subject) else ""
	var body := _mail_body.text.strip_edges() if is_instance_valid(_mail_body) else ""
	if subject.is_empty() or subject.length() > 80 or body.is_empty() or body.length() > 1200:
		set_error("Completá asunto y mensaje (hasta 80 y 1200 caracteres).")
		return
	mail_send_requested.emit({"recipientCityId": str(_mail_recipient_picker.get_item_metadata(_mail_recipient_picker.selected)), "subject": subject, "body": body})

func _select_mail(message_id: String) -> void:
	_selected_mail_id = message_id
	_render_mail()
	if _mail_mode == "inbox" and not _read_pending.has(message_id):
		for message_variant in _mail_inbox:
			if message_variant is Dictionary and str(message_variant.get("id", "")) == message_id and str(message_variant.get("readAt", "")).is_empty():
				_read_pending[message_id] = true
				mail_read_requested.emit(message_id)
				break

func _submit_block() -> void:
	if not is_instance_valid(_block_picker) or _block_picker.disabled or _block_picker.selected < 0: return
	block_requested.emit(str(_block_picker.get_item_metadata(_block_picker.selected)))

func _confirm_block(user_id: String, player_name: String) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.theme = UI_THEME.make_theme()
	dialog.title = "Bloquear jugador"
	dialog.dialog_text = "¿Bloquear a %s? Sus mensajes dejarán de aparecer." % player_name
	dialog.ok_button_text = "Bloquear"
	dialog.confirmed.connect(func() -> void: block_requested.emit(user_id))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(400, 160))

func _body_label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#e8e0cf"))
	return label

func _muted(value: String) -> Label:
	var label := _body_label(value)
	label.add_theme_color_override("font_color", Color("#aeb6a9"))
	return label

func _short_id(value: String) -> String:
	return value if value.length() <= 12 else "%s…%s" % [value.left(6), value.right(4)]

func _player_label(name: String, user_id: String) -> String:
	if not name.strip_edges().is_empty(): return name
	return _short_id(user_id) if not user_id.is_empty() else "Jugador"

func _time_label(value: String) -> String:
	if value.is_empty(): return ""
	var unix_time := int(Time.get_unix_time_from_datetime_string(value) + _clock_offset_seconds)
	var parts := Time.get_datetime_dict_from_unix_time(unix_time)
	return "%02d:%02d" % [parts.hour, parts.minute]
