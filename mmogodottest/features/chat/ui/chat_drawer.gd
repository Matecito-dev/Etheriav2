@tool
extends Control

signal closed
signal opened
signal channel_selected(channel: String)
signal conversation_selected(conversation_id: String)
signal conversation_started(recipient_user_id: String)
signal older_messages_requested(cursor: String)
signal send_requested(payload: Dictionary)
signal read_requested(channel: String, message_id: String, conversation_id: String)
signal reaction_requested(message_id: String, reaction: String)
signal pin_requested(message_id: String, pin: bool)
signal report_requested(message_id: String, reason: String)
signal block_requested(user_id: String)
signal unblock_requested(user_id: String)
signal players_requested
signal conversations_requested
signal coordinate_focus_requested(world_id: String, x: float, y: float)
signal shared_report_requested(grant_id: String)
signal reports_requested

const REACTIONS := ["👍", "❤️", "⚔️", "🛡️"]
const CHANNELS := ["GLOBAL", "ALLIANCE", "PRIVATE"]
const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")
const HUD_SKIN := preload("res://assets/layout/etheria_hud_skin.tres")
const DISPLAY_SAFE_AREA := preload("res://shared/ui/display_safe_area.gd")
const CINZEL_FONT := preload("res://assets/ui/etheria/fonts/cinzel/Cinzel-Regular.ttf")
const CHAT_HANDLE_LEFT := preload("res://assets/ui/etheria/icons/kenney/arrowLeft.png")
const CHAT_HANDLE_RIGHT := preload("res://assets/ui/etheria/icons/kenney/arrowRight.png")
const DEFAULT_EMBLEM := preload("res://assets/ui/etheria/icons/gohud/medieval/shield.svg")
const CHAT_MESSAGE_CARD_SCENE := preload("res://features/chat/ui/chat_message_card.tscn")

var _world_id := ""
var _user_id := ""
var _channel := "GLOBAL"
var _conversation_id := ""
var _recipient_user_id := ""
var _messages: Array = []
var _conversations: Array = []
var _players: Array = []
var _pins: Array = []
var _reports: Array = []
var _blocks: Array = []
var _unread := {"GLOBAL": 0, "ALLIANCE": 0, "PRIVATE": 0}
var _next_cursor := ""
var _has_more := false
var _alliance_id := ""
var _can_pin := false
var _busy := false
var _older_loading := false

var _drawer: PanelContainer
var _drawer_margin: MarginContainer
var _drawer_handle: Button
var _drawer_handle_icon: TextureRect
var _drawer_handle_badge: PanelContainer
var _drawer_handle_count: Label
var _header_status: Label
var _header_title: Label
var _channel_tabs: HBoxContainer
var _channel_buttons: Dictionary = {}
var _conversation_row: HBoxContainer
var _conversation_picker: OptionButton
var _player_picker: OptionButton
var _open_conversation_button: Button
var _pin_banner: PanelContainer
var _pin_list: VBoxContainer
var _list_scroll: ScrollContainer
var _message_list: VBoxContainer
var _message_status: Label
var _blocks_list: VBoxContainer
var _composer: LineEdit
var _send_button: Button
var _coordinate_popup: ConfirmationDialog
var _coordinate_x: LineEdit
var _coordinate_y: LineEdit
var _notice: Label
var _older_button: Button
var _report_picker: OptionButton
var _scene_composition_bound := false


func _ready() -> void:
	theme = UI_THEME.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bind_visual_scene()
	if not _scene_composition_bound:
		_build()
	if not resized.is_connected(_layout):
		resized.connect(_layout)
	visible = true
	if not Engine.is_editor_hint():
		_drawer.hide()
	else:
		call_deferred("_configure_editor_fixture")
	_sync_drawer_handle()

func _configure_editor_fixture() -> void:
	if not Engine.is_editor_hint() or not _scene_composition_bound:
		return
	configure("etheria-studio-world", "etheria-studio-player", true)
	set_alliance_permissions("etheria-studio-alliance", true)
	set_unread_counts({"globalChat": 12, "allianceChat": 0, "privateChat": 1})
	_select_channel("ALLIANCE")
	set_pins({"allianceId": "etheria-studio-alliance", "canPin": true, "pins": [{"message": {
		"id": "studio-pin",
		"senderName": "Consejo de Etheria",
		"message": "Mañana iniciamos la campaña contra los Señores de la Bruma. Reúnanse a las 20:00."
	}}]})
	set_messages({"messages": [
		{"id": "studio-message-1", "senderUserId": "valeria", "senderName": "Valeria", "message": "Ya terminé la muralla al 16. ¿Alguien necesita refuerzos?", "createdAt": "2026-10-12T11:03:00Z", "reactions": [{"reaction": "👍", "count": 4}]},
		{"id": "studio-message-2", "senderUserId": "thorgar", "senderName": "Thorgar", "message": "Necesito ayuda con los bárbaros del norte (K:132 X:445). Son nivel 25.", "createdAt": "2026-10-12T11:12:00Z", "reactions": [{"reaction": "⚔️", "count": 2}]},
		{"id": "studio-message-3", "senderUserId": "lyrien", "senderName": "Lyrien", "message": "En camino, envío 2 marchas. Llegan en 3 minutos.", "createdAt": "2026-10-12T11:15:00Z", "reactions": [{"reaction": "🛡️", "count": 1}]},
		{"id": "studio-message-4", "senderUserId": "darian", "senderName": "Darian", "message": "Excelente equipo. La alianza cada vez más fuerte.", "createdAt": "2026-10-12T11:28:00Z", "reactions": [{"reaction": "👍", "count": 3}]}
	], "hasMore": false, "allianceId": "etheria-studio-alliance"})
	open_drawer()


func _exit_tree() -> void:
	if is_instance_valid(_coordinate_popup):
		_coordinate_popup.queue_free()


func configure(world_id: String, user_id: String, can_pin: bool = false) -> void:
	_world_id = world_id
	_user_id = user_id
	_can_pin = can_pin
	if is_instance_valid(_drawer):
		_layout()
		_update_channel_tabs()
	_sync_drawer_handle()


func _bind_visual_scene() -> void:
	if _scene_composition_bound or get_node_or_null("ChatPanel") == null:
		return
	_scene_composition_bound = true
	_drawer = get_node_or_null("%ChatPanel") as PanelContainer
	_drawer_margin = get_node_or_null("%ChatMargin") as MarginContainer
	_drawer_handle = get_node_or_null("%ChatHandle") as Button
	_drawer_handle_icon = get_node_or_null("%ChatHandleIcon") as TextureRect
	_drawer_handle_badge = get_node_or_null("%UnreadBadge") as PanelContainer
	_drawer_handle_count = get_node_or_null("%UnreadCount") as Label
	_header_status = get_node_or_null("%ConnectionStatus") as Label
	_header_title = get_node_or_null("%ChatTitle") as Label
	_channel_tabs = get_node_or_null("%ChannelTabs") as HBoxContainer
	_channel_buttons.clear()
	for channel in CHANNELS:
		var button := get_node_or_null("%Channel_" + channel) as Button
		if is_instance_valid(button):
			_channel_buttons[channel] = button
	_conversation_row = get_node_or_null("%ConversationRow") as HBoxContainer
	_conversation_picker = get_node_or_null("%ConversationPicker") as OptionButton
	_player_picker = get_node_or_null("%PlayerPicker") as OptionButton
	_open_conversation_button = get_node_or_null("%OpenConversation") as Button
	_pin_banner = get_node_or_null("%PinBanner") as PanelContainer
	_pin_list = get_node_or_null("%PinList") as VBoxContainer
	_older_button = get_node_or_null("%OlderButton") as Button
	_list_scroll = get_node_or_null("%MessageScroll") as ScrollContainer
	_message_list = get_node_or_null("%MessageList") as VBoxContainer
	_message_status = get_node_or_null("%MessageStatus") as Label
	_blocks_list = get_node_or_null("%BlocksList") as VBoxContainer
	_notice = get_node_or_null("%ChatNotice") as Label
	_composer = get_node_or_null("%Composer") as LineEdit
	_send_button = get_node_or_null("%SendButton") as Button
	_report_picker = get_node_or_null("%ReportPicker") as OptionButton
	_ensure_coordinate_popup()
	_connect_authored_actions()
	_update_channel_tabs()


func _connect_authored_actions() -> void:
	var block_button := _find_button_with_tooltip(_drawer, "Jugadores bloqueados")
	if is_instance_valid(block_button) and not block_button.pressed.is_connected(_toggle_blocks):
		block_button.pressed.connect(_toggle_blocks)
	var report_button := _find_button_with_text(_drawer, "▤ Informe")
	if is_instance_valid(report_button) and not report_button.pressed.is_connected(_emit_reports_requested):
		report_button.pressed.connect(_emit_reports_requested)
	if is_instance_valid(_older_button) and not _older_button.pressed.is_connected(_request_older_messages):
		_older_button.pressed.connect(_request_older_messages)
	if is_instance_valid(_composer) and not _composer.text_submitted.is_connected(_on_composer_submitted):
		_composer.text_submitted.connect(_on_composer_submitted)
	if is_instance_valid(_drawer_handle) and not _drawer_handle.button_down.is_connected(_play_handle_sound):
		_drawer_handle.button_down.connect(_play_handle_sound)
	if is_instance_valid(_drawer_handle) and not _drawer_handle.pressed.is_connected(toggle_drawer):
		_drawer_handle.pressed.connect(toggle_drawer)
	if is_instance_valid(_send_button) and not _send_button.pressed.is_connected(_send):
		_send_button.pressed.connect(_send)
	if is_instance_valid(_open_conversation_button) and not _open_conversation_button.pressed.is_connected(_start_conversation):
		_open_conversation_button.pressed.connect(_start_conversation)
	if is_instance_valid(_conversation_picker) and not _conversation_picker.item_selected.is_connected(_on_conversation_option):
		_conversation_picker.item_selected.connect(_on_conversation_option)
	if is_instance_valid(_report_picker) and not _report_picker.item_selected.is_connected(_on_report_selected):
		_report_picker.item_selected.connect(_on_report_selected)
	for channel in CHANNELS:
		var button := _channel_buttons.get(channel) as Button
		if is_instance_valid(button) and not button.pressed.is_connected(_select_channel.bind(channel)):
			button.pressed.connect(_select_channel.bind(channel))
	if is_instance_valid(_coordinate_popup) and not _coordinate_popup.confirmed.is_connected(_submit_coordinate):
		_coordinate_popup.confirmed.connect(_submit_coordinate)


func _ensure_coordinate_popup() -> void:
	if is_instance_valid(_coordinate_popup):
		return
	_coordinate_popup = ConfirmationDialog.new()
	_coordinate_popup.theme = UI_THEME.make_theme()
	_coordinate_popup.title = "Compartir coordenadas"
	_coordinate_popup.ok_button_text = "Compartir"
	var form := VBoxContainer.new()
	form.custom_minimum_size = Vector2(280, 80)
	_coordinate_x = LineEdit.new()
	_coordinate_x.placeholder_text = "Coordenada X"
	form.add_child(_coordinate_x)
	_coordinate_y = LineEdit.new()
	_coordinate_y.placeholder_text = "Coordenada Y"
	form.add_child(_coordinate_y)
	_coordinate_popup.add_child(form)
	_coordinate_popup.confirmed.connect(_submit_coordinate)
	if not Engine.is_editor_hint():
		get_tree().root.call_deferred("add_child", _coordinate_popup)


func _toggle_blocks() -> void:
	if is_instance_valid(_blocks_list):
		_blocks_list.visible = not _blocks_list.visible


func _emit_reports_requested() -> void:
	reports_requested.emit()


func _request_older_messages() -> void:
	if not _next_cursor.is_empty() and not _older_loading:
		set_older_loading(true)
		older_messages_requested.emit(_next_cursor)


func _on_composer_submitted(_text: String) -> void:
	_send()


func _find_button_with_tooltip(root_node: Node, value: String) -> Button:
	for node in _all_descendants(root_node):
		if node is Button and (node as Button).tooltip_text == value:
			return node as Button
	return null


func _find_button_with_text(root_node: Node, value: String) -> Button:
	for node in _all_descendants(root_node):
		if node is Button and (node as Button).text == value:
			return node as Button
	return null


func _all_descendants(root_node: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child in root_node.get_children():
		result.append(child)
		result.append_array(_all_descendants(child))
	return result


func toggle_drawer() -> void:
	if is_open():
		close_drawer()
	else:
		open_drawer()


func open_drawer() -> void:
	if is_open():
		return
	_drawer.show()
	_layout()
	var safe := Vector4.ZERO if Engine.is_editor_hint() else DISPLAY_SAFE_AREA.insets_for(self)
	var target_x := size.x - safe.z - _drawer.size.x
	_drawer.position.x = size.x
	if Engine.is_editor_hint():
		_drawer.position.x = target_x
		_sync_drawer_handle()
		return
	var tween := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_drawer, "position:x", target_x, 0.22)
	_sync_drawer_handle()
	opened.emit()
	conversations_requested.emit()
	if _channel == "PRIVATE":
		players_requested.emit()
	channel_selected.emit(_channel)


func close_drawer() -> void:
	if not is_open():
		return
	var tween := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_property(_drawer, "position:x", size.x, 0.16)
	tween.tween_callback(func() -> void:
		_drawer.hide()
		_layout()
		_sync_drawer_handle()
		closed.emit()
	)


func is_open() -> bool:
	return is_instance_valid(_drawer) and _drawer.visible


func current_channel() -> String:
	return _channel


func current_conversation_id() -> String:
	return _conversation_id


func current_cursor() -> String:
	return _next_cursor


func set_conversations(data: Dictionary) -> void:
	var entries: Variant = data.get("conversations", [])
	_conversations = entries if entries is Array else []
	_rebuild_conversations()


func set_players(data: Dictionary) -> void:
	var entries: Variant = data.get("players", [])
	_players = entries if entries is Array else []
	_rebuild_players()


func set_active_conversation(conversation_id: String) -> void:
	_channel = "PRIVATE"
	_conversation_id = conversation_id
	_recipient_user_id = ""
	_conversation_row.visible = true
	_update_channel_tabs()
	_rebuild_conversations()
	_load_report_picker_visibility()
	conversation_selected.emit(_conversation_id)


func clear_conversation_if(participant_user_id: String) -> void:
	if _channel != "PRIVATE" or participant_user_id.is_empty():
		return
	var current_participant := _recipient_user_id
	for conversation in _conversations:
		if conversation is Dictionary and str(conversation.get("id", "")) == _conversation_id:
			current_participant = str(conversation.get("participantUserId", current_participant))
			break
	if current_participant != participant_user_id:
		return
	_conversation_id = ""
	_recipient_user_id = ""
	_messages.clear()
	_next_cursor = ""
	_has_more = false
	_render_messages()
	_rebuild_conversations()
	_load_report_picker_visibility()


func set_messages(data: Dictionary, append_older: bool = false) -> void:
	var entries: Variant = data.get("messages", [])
	var previous_scroll := _list_scroll.scroll_vertical if append_older and is_instance_valid(_list_scroll) else 0
	var previous_max := _list_scroll.get_v_scroll_bar().max_value if append_older and is_instance_valid(_list_scroll) else 0.0
	var incoming: Array = entries if entries is Array else []
	if append_older:
		_messages = incoming + _messages
		if _messages.size() > 200:
			_messages = _messages.slice(0, 200)
	else:
		_messages = incoming
	if not append_older and _messages.size() > 200:
		_messages = _messages.slice(_messages.size() - 200)
	_older_loading = false
	_has_more = bool(data.get("hasMore", false))
	_next_cursor = str(data.get("nextCursor", ""))
	_alliance_id = str(data.get("allianceId", _alliance_id))
	_render_messages()
	if append_older:
		call_deferred("_restore_prepend_scroll", previous_scroll, previous_max)
	else:
		_list_scroll.call_deferred("set", "scroll_vertical", 2_147_483_647)
		if not _messages.is_empty():
			var last_message: Dictionary = _messages.back()
			read_requested.emit(_channel, str(last_message.get("id", "")), _conversation_id)
	_update_channel_tabs()


func append_realtime_message(message: Dictionary) -> void:
	var message_channel := str(message.get("channel", ""))
	if message_channel != _channel or not visible:
		if str(message.get("worldId", "")) == _world_id and str(message.get("senderUserId", "")) != _user_id:
			_unread[message_channel] = int(_unread.get(message_channel, 0)) + 1
			if message_channel == "PRIVATE":
				var conversation_id := str(message.get("conversationId", ""))
				var found := false
				for conversation in _conversations:
					if conversation is Dictionary and str(conversation.get("id", "")) == conversation_id:
						conversation["unreadCount"] = int(conversation.get("unreadCount", 0)) + 1
						found = true
						break
				if not found:
					conversations_requested.emit()
			_update_channel_tabs()
		return
	if _channel == "PRIVATE" and str(message.get("conversationId", "")) != _conversation_id:
		var found := false
		for conversation in _conversations:
			if conversation is Dictionary and str(conversation.get("id", "")) == str(message.get("conversationId", "")):
				conversation["unreadCount"] = int(conversation.get("unreadCount", 0)) + 1
				found = true
				break
		if not found:
			conversations_requested.emit()
		_unread["PRIVATE"] = int(_unread.get("PRIVATE", 0)) + 1
		_update_channel_tabs()
		return
	for current in _messages:
		if current is Dictionary and str(current.get("id", "")) == str(message.get("id", "")):
			return
	_messages.append(message)
	if _messages.size() > 200:
		_messages.pop_front()
	_render_messages()
	_list_scroll.call_deferred("set", "scroll_vertical", 2_147_483_647)
	if visible:
		read_requested.emit(_channel, str(message.get("id", "")), _conversation_id)


func set_pins(data: Dictionary) -> void:
	var entries: Variant = data.get("pins", [])
	_pins = entries if entries is Array else []
	_can_pin = bool(data.get("canPin", _can_pin))
	_alliance_id = str(data.get("allianceId", _alliance_id))
	_render_pin_banner()


func set_unread_counts(data: Dictionary) -> void:
	_unread["GLOBAL"] = int(data.get("globalChat", _unread.get("GLOBAL", 0)))
	_unread["ALLIANCE"] = int(data.get("allianceChat", _unread.get("ALLIANCE", 0)))
	_unread["PRIVATE"] = int(data.get("privateChat", _unread.get("PRIVATE", 0)))
	_update_channel_tabs()
	_sync_drawer_handle()


func set_connection_state(state: String) -> void:
	if not is_instance_valid(_header_status):
		return
	match state:
		"connected":
			_header_status.text = "●"
			_header_status.tooltip_text = "Chat conectado en tiempo real"
			_header_status.add_theme_color_override("font_color", Color("#7ed0a2"))
		"offline", "reconnecting":
			_header_status.text = "↻"
			_header_status.tooltip_text = "Reconectando; al volver se sincronizarán los mensajes"
			_header_status.add_theme_color_override("font_color", Color("#e9c976"))
		_:
			_header_status.text = "◌"
			_header_status.tooltip_text = "Conectando con el reino…"
			_header_status.add_theme_color_override("font_color", Color("#e9c976"))


func set_older_loading(loading: bool) -> void:
	_older_loading = loading
	if is_instance_valid(_older_button):
		_older_button.disabled = loading
		_older_button.text = "Cargando…" if loading else "Cargar mensajes anteriores"


func set_blocks(data: Dictionary) -> void:
	var entries: Variant = data.get("blocks", [])
	_blocks = entries if entries is Array else []
	_render_blocks()


func set_reports(data: Dictionary) -> void:
	var entries: Variant = data.get("reports", [])
	_reports = entries if entries is Array else []
	_rebuild_reports()


func show_shared_report(report: Dictionary) -> void:
	var dialog := AcceptDialog.new()
	dialog.theme = UI_THEME.make_theme()
	dialog.title = str(report.get("title", "Informe compartido"))
	var content := VBoxContainer.new()
	content.custom_minimum_size = Vector2(380, 220)
	var summary := Label.new()
	summary.text = str(report.get("summary", "Informe de batalla"))
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(summary)
	var details := RichTextLabel.new()
	details.fit_content = true
	details.scroll_active = true
	details.custom_minimum_size.y = 150
	details.text = JSON.stringify(report.get("payload", {}), "  ")
	content.add_child(details)
	dialog.add_child(content)
	get_tree().root.add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.close_requested.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(520, 420))


func set_notice(text: String, is_error: bool = false) -> void:
	_notice.text = text
	_notice.add_theme_color_override("font_color", Color("#ff9d82") if is_error else Color("#b7d8a8"))
	_notice.visible = not text.is_empty()


func set_alliance_permissions(alliance_id: String, can_pin: bool) -> void:
	_alliance_id = alliance_id
	_can_pin = can_pin


func apply_reaction_update(message_id: String, user_id: String, reaction: String, previous_reaction: String = "") -> void:
	for message in _messages:
		if not message is Dictionary or str(message.get("id", "")) != message_id:
			continue
		var reactions: Array = message.get("reactions", []) if message.get("reactions", []) is Array else []
		if previous_reaction.is_empty() and user_id == _user_id:
			for item in reactions:
				if item is Dictionary and bool(item.get("mine", false)):
					previous_reaction = str(item.get("reaction", ""))
					break
		if not previous_reaction.is_empty():
			for index in range(reactions.size() - 1, -1, -1):
				if not reactions[index] is Dictionary or str(reactions[index].get("reaction", "")) != previous_reaction:
					continue
				reactions[index]["count"] = maxi(0, int(reactions[index].get("count", 0)) - 1)
				if user_id == _user_id:
					reactions[index]["mine"] = false
				if int(reactions[index]["count"]) == 0:
					reactions.remove_at(index)
				break
		if not reaction.is_empty():
			var match_index := -1
			for index in range(reactions.size()):
				if str(reactions[index].get("reaction", "")) == reaction:
					match_index = index
					break
			if match_index >= 0:
				reactions[match_index]["count"] = int(reactions[match_index].get("count", 0)) + 1
				reactions[match_index]["mine"] = user_id == _user_id
			else:
				reactions.append({"reaction": reaction, "count": 1, "mine": user_id == _user_id})
		message["reactions"] = reactions
		_render_messages()
		break


func apply_pin_update(message_id: String, pinned: bool) -> void:
	if pinned:
		var found := false
		for message in _messages:
			if message is Dictionary and str(message.get("id", "")) == message_id:
				message["pinned"] = true
				found = true
				break
		if not found:
			return
	else:
		for message in _messages:
			if message is Dictionary and str(message.get("id", "")) == message_id:
				message["pinned"] = false
		_render_messages()


func _build() -> void:
	_drawer = PanelContainer.new()
	_drawer.name = "Chat social"
	_drawer.mouse_filter = Control.MOUSE_FILTER_STOP
	_drawer.add_theme_stylebox_override("panel", _panel_style())
	add_child(_drawer)
	_drawer_margin = MarginContainer.new()
	_drawer_margin.add_theme_constant_override("margin_left", 15)
	_drawer_margin.add_theme_constant_override("margin_right", 15)
	_drawer_margin.add_theme_constant_override("margin_top", 16)
	_drawer_margin.add_theme_constant_override("margin_bottom", 14)
	_drawer.add_child(_drawer_margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	_drawer_margin.add_child(root)

	var heading := HBoxContainer.new()
	root.add_child(heading)
	_header_title = Label.new()
	_header_title.text = "Chat"
	_header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_title.add_theme_color_override("font_color", UI_THEME.GOLD)
	_header_title.add_theme_font_size_override("font_size", 22)
	_header_title.add_theme_font_override("font", CINZEL_FONT)
	heading.add_child(_header_title)
	_header_status = Label.new()
	_header_status.text = "●"
	_header_status.tooltip_text = "Chat en tiempo real"
	_header_status.add_theme_color_override("font_color", Color("#7ed0a2"))
	heading.add_child(_header_status)
	var blocked_button := Button.new()
	blocked_button.text = "⋯"
	blocked_button.tooltip_text = "Jugadores bloqueados"
	blocked_button.custom_minimum_size = Vector2(40, 40)
	blocked_button.pressed.connect(func() -> void: _blocks_list.visible = not _blocks_list.visible)
	heading.add_child(blocked_button)
	var close_button := Button.new()
	close_button.text = "×"
	close_button.custom_minimum_size = Vector2(42, 42)
	close_button.pressed.connect(close_drawer)
	heading.add_child(close_button)

	_channel_tabs = HBoxContainer.new()
	_channel_tabs.add_theme_constant_override("separation", 5)
	root.add_child(_channel_tabs)
	for channel in CHANNELS:
		var tab := Button.new()
		tab.text = _channel_name(channel)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.pressed.connect(_select_channel.bind(channel))
		_channel_tabs.add_child(tab)
		_channel_buttons[channel] = tab

	_conversation_row = HBoxContainer.new()
	_conversation_row.add_theme_constant_override("separation", 5)
	root.add_child(_conversation_row)
	_conversation_picker = OptionButton.new()
	_conversation_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_conversation_picker.item_selected.connect(_on_conversation_option)
	_conversation_row.add_child(_conversation_picker)
	_player_picker = OptionButton.new()
	_player_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_conversation_row.add_child(_player_picker)
	_open_conversation_button = Button.new()
	_open_conversation_button.text = "+"
	_open_conversation_button.tooltip_text = "Iniciar conversación privada"
	_open_conversation_button.pressed.connect(_start_conversation)
	_conversation_row.add_child(_open_conversation_button)

	_pin_banner = PanelContainer.new()
	_pin_banner.visible = false
	_pin_banner.add_theme_stylebox_override("panel", _subpanel_style(Color("#263730")))
	_pin_list = VBoxContainer.new()
	_pin_list.add_theme_constant_override("separation", 3)
	_pin_banner.add_child(_pin_list)
	root.add_child(_pin_banner)
	_older_button = Button.new()
	_older_button.text = "Cargar mensajes anteriores"
	_older_button.visible = false
	_older_button.pressed.connect(func() -> void:
		if not _next_cursor.is_empty() and not _older_loading:
			set_older_loading(true)
			older_messages_requested.emit(_next_cursor)
	)
	root.add_child(_older_button)
	_list_scroll = ScrollContainer.new()
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(_list_scroll)
	_message_list = VBoxContainer.new()
	_message_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_message_list.add_theme_constant_override("separation", 7)
	_list_scroll.add_child(_message_list)
	_message_status = Label.new()
	_message_status.visible = false
	_message_status.add_theme_color_override("font_color", Color("#c7baa1"))
	root.add_child(_message_status)
	_blocks_list = VBoxContainer.new()
	_blocks_list.visible = false
	_blocks_list.custom_minimum_size.y = 130
	root.add_child(_blocks_list)

	_notice = Label.new()
	_notice.visible = false
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_notice)
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 5)
	root.add_child(tools)
	var coordinate_button := Button.new()
	coordinate_button.text = "⌖ Coordenadas"
	coordinate_button.tooltip_text = "Compartir coordenadas del mundo"
	coordinate_button.custom_minimum_size.y = 36
	coordinate_button.disabled = Engine.is_editor_hint()
	coordinate_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coordinate_button.pressed.connect(_show_coordinate_popup)
	tools.add_child(coordinate_button)
	var report_share_button := Button.new()
	report_share_button.text = "▤ Informe"
	report_share_button.tooltip_text = "Compartir informe permitido"
	report_share_button.custom_minimum_size.y = 36
	report_share_button.pressed.connect(func() -> void: reports_requested.emit())
	tools.add_child(report_share_button)
	_report_picker = OptionButton.new()
	_report_picker.custom_minimum_size.x = 90
	_report_picker.visible = false
	_report_picker.item_selected.connect(_on_report_selected)
	tools.add_child(_report_picker)

	var compose_row := HBoxContainer.new()
	compose_row.add_theme_constant_override("separation", 5)
	root.add_child(compose_row)
	_composer = LineEdit.new()
	_composer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_composer.max_length = 280
	_composer.placeholder_text = "Escribe al mundo…"
	_composer.editable = not Engine.is_editor_hint()
	_composer.text_submitted.connect(func(_text: String) -> void: _send())
	compose_row.add_child(_composer)
	_send_button = Button.new()
	_send_button.text = "➤"
	_send_button.tooltip_text = "Enviar mensaje"
	_send_button.custom_minimum_size = Vector2(44, 42)
	_send_button.disabled = Engine.is_editor_hint()
	_send_button.pressed.connect(_send)
	compose_row.add_child(_send_button)

	_coordinate_popup = ConfirmationDialog.new()
	_coordinate_popup.theme = UI_THEME.make_theme()
	_coordinate_popup.title = "Compartir coordenadas"
	_coordinate_popup.ok_button_text = "Compartir"
	_coordinate_popup.confirmed.connect(_submit_coordinate)
	if not Engine.is_editor_hint():
		get_tree().root.add_child(_coordinate_popup)
	var coordinate_form := VBoxContainer.new()
	_coordinate_x = LineEdit.new()
	_coordinate_x.placeholder_text = "Coordenada X"
	coordinate_form.add_child(_coordinate_x)
	_coordinate_y = LineEdit.new()
	_coordinate_y.placeholder_text = "Coordenada Y"
	coordinate_form.add_child(_coordinate_y)
	_coordinate_popup.add_child(coordinate_form)
	_drawer_handle = Button.new()
	_drawer_handle.name = "Abrir chat"
	_drawer_handle.tooltip_text = "Abrir chat del reino"
	_drawer_handle.custom_minimum_size = Vector2(46, 74)
	_drawer_handle.mouse_filter = Control.MOUSE_FILTER_STOP
	_drawer_handle.z_index = 10
	_drawer_handle.pressed.connect(toggle_drawer)
	_drawer_handle.button_down.connect(_play_handle_sound)
	_drawer_handle.add_theme_stylebox_override("normal", _handle_button_style(false))
	_drawer_handle.add_theme_stylebox_override("hover", _handle_button_style(true))
	_drawer_handle.add_theme_stylebox_override("pressed", _handle_button_style(true))
	_drawer_handle.add_theme_stylebox_override("focus", _handle_button_style(true))
	add_child(_drawer_handle)
	_drawer_handle_icon = TextureRect.new()
	_drawer_handle_icon.name = "Flecha"
	_drawer_handle_icon.custom_minimum_size = Vector2(22, 22)
	_drawer_handle_icon.modulate = UI_THEME.GOLD
	_drawer_handle_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_drawer_handle_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_drawer_handle_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drawer_handle_icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_drawer_handle_icon.anchor_left = 0.5
	_drawer_handle_icon.anchor_right = 0.5
	_drawer_handle_icon.offset_left = -11
	_drawer_handle_icon.offset_right = 11
	_drawer_handle_icon.offset_top = 17
	_drawer_handle_icon.offset_bottom = 39
	_drawer_handle.add_child(_drawer_handle_icon)
	var handle_caption := Label.new()
	handle_caption.text = "CHAT"
	handle_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	handle_caption.add_theme_font_size_override("font_size", 8)
	handle_caption.add_theme_color_override("font_color", UI_THEME.TEXT)
	handle_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	handle_caption.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	handle_caption.offset_top = -21
	handle_caption.offset_bottom = -5
	_drawer_handle.add_child(handle_caption)
	_drawer_handle_badge = PanelContainer.new()
	_drawer_handle_badge.name = "Mensajes sin leer"
	_drawer_handle_badge.visible = false
	_drawer_handle_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drawer_handle_badge.z_index = 12
	_drawer_handle_badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_drawer_handle_badge.offset_left = -22
	_drawer_handle_badge.offset_right = -1
	_drawer_handle_badge.offset_top = 2
	_drawer_handle_badge.offset_bottom = 23
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = Color("#a83b32")
	badge_style.border_color = Color("#f0bf72")
	badge_style.set_border_width_all(1)
	badge_style.set_corner_radius_all(9)
	badge_style.content_margin_left = 4
	badge_style.content_margin_right = 4
	badge_style.content_margin_top = 0
	badge_style.content_margin_bottom = 0
	_drawer_handle_badge.add_theme_stylebox_override("panel", badge_style)
	_drawer_handle_count = Label.new()
	_drawer_handle_count.text = "0"
	_drawer_handle_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drawer_handle_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_drawer_handle_count.add_theme_font_size_override("font_size", 9)
	_drawer_handle_count.add_theme_color_override("font_color", Color("#fff2d7"))
	_drawer_handle_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drawer_handle_badge.add_child(_drawer_handle_count)
	_drawer_handle.add_child(_drawer_handle_badge)

	_layout()
	_update_channel_tabs()


func _layout() -> void:
	if not is_instance_valid(_drawer):
		return
	var safe := Vector4.ZERO if Engine.is_editor_hint() else DISPLAY_SAFE_AREA.insets_for(self)
	var safe_width := maxf(1.0, size.x - safe.x - safe.z)
	var portrait := size.y >= size.x
	var width := clampf(safe_width * 0.90, 320.0, 440.0) if portrait else clampf(safe_width * 0.42, 360.0, 470.0)
	width = minf(width, safe_width)
	var top_reserve := safe.y + (clampf(size.y * 0.195, 132.0, 176.0) if portrait else 10.0)
	var bottom_reserve := safe.w + (float(HUD_SKIN.bottomnav_height) * float(HUD_SKIN.ui_scale) + 10.0 if portrait else 10.0)
	var drawer_height := maxf(180.0, size.y - top_reserve - bottom_reserve)
	var drawer_x := safe.x + safe_width - width if is_open() else size.x
	_drawer.size = Vector2(width, drawer_height)
	_drawer.position = Vector2(drawer_x, top_reserve)
	if is_instance_valid(_drawer_margin):
		_drawer_margin.add_theme_constant_override("margin_left", 12 if portrait else 16)
		_drawer_margin.add_theme_constant_override("margin_right", 12)
		_drawer_margin.add_theme_constant_override("margin_top", 12)
		_drawer_margin.add_theme_constant_override("margin_bottom", 11)
	if is_instance_valid(_drawer_handle):
		_drawer_handle.size = Vector2(40.0, 72.0)
		var handle_x := drawer_x - 20.0 if is_open() else size.x - safe.z - _drawer_handle.size.x
		var handle_y := top_reserve + maxf(0.0, (drawer_height - _drawer_handle.size.y) * 0.5)
		_drawer_handle.position = Vector2(maxf(0.0, handle_x), handle_y)
		_drawer_handle.tooltip_text = "Cerrar chat del reino" if is_open() else "Abrir chat del reino"
		_sync_drawer_handle()


func _sync_drawer_handle() -> void:
	if not is_instance_valid(_drawer_handle_icon):
		return
	var open := is_open()
	_drawer_handle_icon.texture = CHAT_HANDLE_RIGHT if open else CHAT_HANDLE_LEFT
	if is_instance_valid(_drawer_handle_badge):
		var unread_total := int(_unread.get("GLOBAL", 0)) + int(_unread.get("ALLIANCE", 0)) + int(_unread.get("PRIVATE", 0))
		_drawer_handle_badge.visible = unread_total > 0
		if is_instance_valid(_drawer_handle_count):
			_drawer_handle_count.text = "99+" if unread_total > 99 else str(unread_total)


func _handle_button_style(pressed: bool) -> StyleBox:
	return HUD_SKIN.navigation_style(pressed)


func _play_handle_sound() -> void:
	if Engine.is_editor_hint():
		return
	var audio_manager := get_node_or_null("/root/EtheriaAudio")
	if is_instance_valid(audio_manager) and audio_manager.has_method("play_effect"):
		audio_manager.call("play_effect", "click", self)


func _restore_prepend_scroll(previous_scroll: int, previous_max: float) -> void:
	var delta := _list_scroll.get_v_scroll_bar().max_value - previous_max
	_list_scroll.scroll_vertical = previous_scroll + roundi(delta)


func _select_channel(channel: String) -> void:
	if channel == "ALLIANCE" and _alliance_id.is_empty():
		set_notice("Necesitas una alianza para usar este canal.", true)
		return
	_channel = channel
	_messages.clear()
	set_older_loading(false)
	_next_cursor = ""
	_has_more = false
	_conversation_row.visible = channel == "PRIVATE"
	_composer.placeholder_text = "Escribe a %s…" % _channel_name(channel).to_lower()
	_notice.visible = false
	_update_channel_tabs()
	channel_selected.emit(channel)
	if channel == "PRIVATE":
		conversations_requested.emit()
		players_requested.emit()


func _on_conversation_option(index: int) -> void:
	if index < 0 or index >= _conversation_picker.item_count:
		return
	_conversation_id = str(_conversation_picker.get_item_metadata(index))
	_recipient_user_id = ""
	if not _conversation_id.is_empty():
		for conversation in _conversations:
			if conversation is Dictionary and str(conversation.get("id", "")) == _conversation_id:
				_recipient_user_id = str(conversation.get("participantUserId", ""))
				break
		messages_requested_for_private()


func messages_requested_for_private() -> void:
	_messages.clear()
	_next_cursor = ""
	_has_more = false
	_render_messages()
	conversation_selected.emit(_conversation_id)


func _start_conversation() -> void:
	var index := _player_picker.selected
	if index < 0 or index >= _player_picker.item_count:
		set_notice("Elige un jugador del mundo.", true)
		return
	var user_id := str(_player_picker.get_item_metadata(index))
	if not user_id.is_empty() and user_id != _user_id:
		conversation_started.emit(user_id)


func _send() -> void:
	if _busy:
		return
	var body := _composer.text.strip_edges()
	if body.is_empty():
		return
	if _channel == "PRIVATE" and _conversation_id.is_empty():
		set_notice("Selecciona o inicia una conversación privada.", true)
		return
	var payload := {"channel": _channel, "message": body}
	if _channel == "PRIVATE":
		payload["conversationId"] = _conversation_id
		payload["recipientUserId"] = _recipient_user_id
	_busy = true
	_send_button.disabled = true
	send_requested.emit(payload)


func send_completed(success: bool, response: Dictionary = {}) -> void:
	_busy = false
	_send_button.disabled = false
	if success:
		_composer.clear()
		set_notice("Mensaje enviado.")
		var message: Variant = response.get("message")
		if message is Dictionary:
			append_realtime_message(message)
		return
	set_notice(str(response.get("error", "No se pudo enviar el mensaje.")), true)


func _show_coordinate_popup() -> void:
	_coordinate_x.clear()
	_coordinate_y.clear()
	_coordinate_popup.popup_centered(Vector2i(300, 180))


func _submit_coordinate() -> void:
	if (_channel == "PRIVATE" and _conversation_id.is_empty()) or not _coordinate_x.text.is_valid_float() or not _coordinate_y.text.is_valid_float():
		set_notice("Escribe coordenadas válidas.", true)
		return
	var payload := {"channel": _channel, "message": "Ubicación compartida", "messageKind": "COORDINATE", "coordinate": {"worldId": _world_id, "x": _coordinate_x.text.to_float(), "y": _coordinate_y.text.to_float()}}
	if _channel == "PRIVATE":
		payload["conversationId"] = _conversation_id
		payload["recipientUserId"] = _recipient_user_id
	send_requested.emit(payload)


func _rebuild_conversations() -> void:
	if not is_instance_valid(_conversation_picker):
		return
	_conversation_picker.clear()
	_conversation_picker.add_item("Conversaciones privadas")
	_conversation_picker.set_item_metadata(0, "")
	var selected_index := 0
	for conversation in _conversations:
		if not conversation is Dictionary:
			continue
		var unread := int(conversation.get("unreadCount", 0))
		var label := str(conversation.get("participantName", "Comandante"))
		var last_message: Dictionary = conversation.get("lastMessage", {}) if conversation.get("lastMessage", {}) is Dictionary else {}
		var preview := str(last_message.get("message", ""))
		if not preview.is_empty():
			label += " · " + preview.left(22)
		if unread > 0:
			label += " · %s" % ("99+" if unread > 99 else str(unread))
		var emblem := _emblem_texture(conversation.get("participantHeraldry"), str(conversation.get("participantUserId", "")), 40)
		_conversation_picker.add_icon_item(emblem, label)
		_conversation_picker.set_item_metadata(_conversation_picker.item_count - 1, str(conversation.get("id", "")))
		if str(conversation.get("id", "")) == _conversation_id:
			selected_index = _conversation_picker.item_count - 1
	_conversation_picker.select(selected_index)


func _rebuild_players() -> void:
	if not is_instance_valid(_player_picker):
		return
	_player_picker.clear()
	_player_picker.add_item("Nuevo mensaje privado…")
	_player_picker.set_item_metadata(0, "")
	for player in _players:
		if not player is Dictionary or str(player.get("id", "")) == _user_id:
			continue
		var heraldry := _emblem_texture(player.get("heraldry"), str(player.get("id", "")), 40)
		_player_picker.add_icon_item(heraldry, str(player.get("name", "Comandante")))
		_player_picker.set_item_metadata(_player_picker.item_count - 1, str(player.get("id", "")))


func _rebuild_reports() -> void:
	_report_picker.clear()
	_report_picker.add_item("Informe…")
	_report_picker.set_item_metadata(0, "")
	for report in _reports:
		if not report is Dictionary:
			continue
		_report_picker.add_item(str(report.get("title", report.get("summary", report.get("type", "Informe")))).left(26))
		_report_picker.set_item_metadata(_report_picker.item_count - 1, str(report.get("id", "")))
	_load_report_picker_visibility()


func _load_report_picker_visibility() -> void:
	if is_instance_valid(_report_picker):
		_report_picker.visible = _channel == "PRIVATE" and not _conversation_id.is_empty()


func _on_report_selected(index: int) -> void:
	if index < 0 or index >= _report_picker.item_count:
		return
	var report_id := str(_report_picker.get_item_metadata(index))
	if report_id.is_empty() or _conversation_id.is_empty():
		return
	send_requested.emit({"channel": "PRIVATE", "message": "Informe compartido", "messageKind": "REPORT", "reportId": report_id, "conversationId": _conversation_id, "recipientUserId": _recipient_user_id})
	_report_picker.select(0)


func _update_channel_tabs() -> void:
	for channel in CHANNELS:
		var button := _channel_buttons.get(channel) as Button
		if not is_instance_valid(button):
			continue
		var count := int(_unread.get(channel, 0))
		button.text = _channel_name(channel) + (" · %s" % ("99+" if count > 99 else str(count)) if count > 0 else "")
		button.disabled = channel == "ALLIANCE" and _alliance_id.is_empty()
		var style := HUD_SKIN.navigation_style(channel == _channel)
		button.add_theme_stylebox_override("normal", style)
		button.add_theme_stylebox_override("hover", HUD_SKIN.navigation_style(true))
		button.add_theme_stylebox_override("pressed", HUD_SKIN.navigation_style(true))
		button.custom_minimum_size.y = 42
		button.add_theme_color_override("font_color", UI_THEME.GOLD if channel == _channel else UI_THEME.TEXT)
		button.add_theme_font_size_override("font_size", 12)


func _render_pin_banner() -> void:
	_pin_banner.visible = _channel == "ALLIANCE" and not _pins.is_empty()
	for child in _pin_list.get_children():
		child.queue_free()
	for pin_value in _pins:
		if not pin_value is Dictionary:
			continue
		var message: Dictionary = pin_value.get("message", {}) if pin_value.get("message", {}) is Dictionary else {}
		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 3)
		var row := HBoxContainer.new()
		var heading := Label.new()
		heading.text = "✦  ANUNCIO DE LA ALIANZA"
		heading.add_theme_font_size_override("font_size", 9)
		heading.add_theme_color_override("font_color", Color("#e9c36e"))
		card.add_child(heading)
		var label := Label.new()
		label.text = "%s: %s" % [str(message.get("senderName", "Alianza")), str(message.get("message", ""))]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_color_override("font_color", Color("#f0e2c2"))
		row.add_child(label)
		if _can_pin:
			var unpin := Button.new()
			unpin.text = "×"
			unpin.tooltip_text = "Quitar mensaje fijado"
			unpin.pressed.connect(pin_requested.emit.bind(str(message.get("id", "")), false))
			row.add_child(unpin)
		card.add_child(row)
		_pin_list.add_child(card)


func _render_messages() -> void:
	for child in _message_list.get_children():
		_message_list.remove_child(child)
		child.queue_free()
	_older_button.visible = _has_more and not _next_cursor.is_empty()
	_render_pin_banner()
	if _messages.is_empty():
		var empty := Label.new()
		empty.text = "El canal está en silencio."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_theme_color_override("font_color", Color("#b9ad96"))
		_message_list.add_child(empty)
		return
	for value in _messages:
		if value is Dictionary:
			_message_list.add_child(_message_card(value))


func _message_card(message: Dictionary) -> Control:
	var card := CHAT_MESSAGE_CARD_SCENE.instantiate() as Control
	var is_own_message := str(message.get("senderUserId", "")) == _user_id
	var style := _subpanel_style(Color("#1b2926", 0.98) if is_own_message else Color("#141e22", 0.98))
	var emblem := _emblem_texture(message.get("senderHeraldry"), str(message.get("senderUserId", "etheria")), 48)
	card.call_deferred("configure", message, _user_id, _channel, _can_pin, emblem, style, _world_id)
	card.connect("reaction_requested", reaction_requested.emit)
	card.connect("pin_requested", pin_requested.emit)
	card.connect("report_requested", report_requested.emit)
	card.connect("block_requested", block_requested.emit)
	card.connect("coordinate_focus_requested", coordinate_focus_requested.emit)
	card.connect("shared_report_requested", shared_report_requested.emit)
	return card


func _on_report_message(index: int, message_id: String) -> void:
	var reasons := ["", "SPAM", "HARASSMENT", "HATE", "EXPLOIT", "OTHER"]
	if index > 0 and index < reasons.size():
		report_requested.emit(message_id, reasons[index])


func _render_blocks() -> void:
	for child in _blocks_list.get_children():
		child.queue_free()
	if _blocks.is_empty():
		_blocks_list.add_child(_muted_label("No bloqueaste jugadores."))
		return
	for entry in _blocks:
		if not entry is Dictionary:
			continue
		var row := HBoxContainer.new()
		var name := Label.new()
		name.text = str(entry.get("name", entry.get("blockedName", "Jugador")))
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name)
		var button := Button.new()
		button.text = "Desbloquear"
		button.pressed.connect(unblock_requested.emit.bind(str(entry.get("userId", entry.get("blockedUserId", entry.get("id", ""))))))
		row.add_child(button)
		_blocks_list.add_child(row)


func _muted_label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", Color("#afa58f"))
	return label


func _channel_name(channel: String) -> String:
	return {"GLOBAL": "Global", "ALLIANCE": "Alianza", "PRIVATE": "Privado"}.get(channel, channel)


func _emblem_texture(value: Variant, seed: String, pixel_size: int) -> Texture2D:
	if Engine.is_editor_hint():
		return DEFAULT_EMBLEM
	var renderer := get_node_or_null("/root/EtheriaHeraldry")
	if is_instance_valid(renderer) and renderer.has_method("emblem_texture"):
		var result: Variant = renderer.call("emblem_texture", value, seed, "shield", pixel_size)
		if result is Texture2D:
			return result as Texture2D
	return DEFAULT_EMBLEM


func _time_label(value: String) -> String:
	if value.is_empty():
		return ""
	var parsed := Time.get_datetime_dict_from_datetime_string(value, true)
	return "%02d:%02d" % [int(parsed.get("hour", 0)), int(parsed.get("minute", 0))]


func _panel_style() -> StyleBox:
	return HUD_SKIN.panel_style("popup")


func _subpanel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("#79633e", 0.82)
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.shadow_color = Color("#02080a", 0.4)
	style.shadow_size = 3
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	return style
