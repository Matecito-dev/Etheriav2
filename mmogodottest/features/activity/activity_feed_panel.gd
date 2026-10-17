extends PanelContainer

signal closed
signal refresh_requested

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")

const TYPE_PRESENTATION := {
	"CITY_CONQUERED": {"icon": "castle", "text": "conquistó la ciudad de %s"},
	"WONDER_CAPTURED": {"icon": "castle", "text": "capturó una maravilla"},
	"WONDER_SIEGE_STARTED": {"icon": "castle", "text": "inició un asedio a una maravilla"},
	"WONDER_VICTORY": {"icon": "trophy-cup", "text": "alcanzó una victoria de maravilla"},
	"BATTLE_MAJOR_VICTORY": {"icon": "crossed-swords", "text": "obtuvo una gran victoria contra %s"},
	"BARBARIAN_CAMP_CLEARED": {"icon": "stone-pile", "text": "limpió un campamento bárbaro"},
	"WORLD_BARBARIAN_CLASH": {"icon": "crossed-swords", "text": "venció a %s en un conflicto bárbaro"},
	"WORLD_BARBARIAN_WARLORD": {"icon": "crossed-swords", "text": "derrotó a un señor de la guerra bárbaro"},
	"ALLIANCE_FORMED": {"icon": "eagle-emblem", "text": "fundó una alianza"},
	"PLAYER_JOINED": {"icon": "person", "text": "se unió al reino"},
	"FIRST_VICTORY": {"icon": "achievement", "text": "consiguió su primera victoria"},
	"RALLY_LAUNCHED": {"icon": "banner", "text": "lanzó un rally de alianza"},
	"ACHIEVEMENT_UNLOCKED": {"icon": "achievement", "text": "desbloqueó un logro"}
}

var _status: Label
var _list: VBoxContainer
var _refresh_button: Button
var _feed: Array = []
var _refresh_timer: Timer

func _ready() -> void:
	theme = UI_THEME.make_theme()
	UI_THEME.style_modal(self)
	_refresh_timer = Timer.new()
	_refresh_timer.name = "Actualizar actividad pública"
	_refresh_timer.wait_time = 30.0
	_refresh_timer.timeout.connect(func() -> void: refresh_requested.emit())
	add_child(_refresh_timer)
	_refresh_timer.start()

func configure() -> void:
	_build_ui()

func set_loading() -> void:
	if is_instance_valid(_status):
		_status.text = "Cargando actividad pública del reino…"
		_status.add_theme_color_override("font_color", Color("#b9b1a0"))
	if is_instance_valid(_refresh_button):
		_refresh_button.disabled = true

func set_feed(data: Dictionary) -> void:
	var incoming: Variant = data.get("feed", [])
	_feed = incoming if incoming is Array else []
	if is_instance_valid(_status):
		_status.text = "%d acontecimientos públicos · actualización automática cada 30 s" % _feed.size()
		_status.add_theme_color_override("font_color", Color("#c9c0ad"))
	if is_instance_valid(_refresh_button):
		_refresh_button.disabled = false
	_render_feed()

func set_error(message: String) -> void:
	if is_instance_valid(_status):
		_status.text = message
		_status.add_theme_color_override("font_color", Color("#ff9d82"))
	if is_instance_valid(_refresh_button):
		_refresh_button.disabled = false
	_render_feed()

func _build_ui() -> void:
	for child in get_children():
		if child == _refresh_timer:
			continue
		remove_child(child)
		child.queue_free()
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 8)
	root.add_child(heading)
	var title_stack := VBoxContainer.new()
	title_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_stack.add_theme_constant_override("separation", 1)
	heading.add_child(title_stack)
	var title := Label.new()
	title.text = "ACTIVIDAD DEL REINO"
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	title_stack.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Conquistas, alianzas y acontecimientos públicos"
	subtitle.add_theme_color_override("font_color", Color("#b9b1a0"))
	subtitle.add_theme_font_size_override("font_size", 10)
	title_stack.add_child(subtitle)
	_refresh_button = Button.new()
	_refresh_button.text = "Actualizar"
	_refresh_button.pressed.connect(func() -> void: refresh_requested.emit())
	heading.add_child(_refresh_button)
	var close_button := Button.new()
	close_button.text = "Cerrar"
	close_button.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close_button)
	_status = Label.new()
	_status.text = "Esperando al reino…"
	_status.add_theme_color_override("font_color", Color("#c9c0ad"))
	_status.add_theme_font_size_override("font_size", 11)
	root.add_child(_status)
	var separator := HSeparator.new()
	root.add_child(separator)
	var scroll := ScrollContainer.new()
	scroll.name = "Lista desplazable"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	_render_feed()

func _render_feed() -> void:
	if not is_instance_valid(_list):
		return
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	if _feed.is_empty():
		var empty := Label.new()
		empty.text = "Todavía no hay acontecimientos públicos para mostrar."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", Color("#b9b1a0"))
		empty.custom_minimum_size.y = 58
		_list.add_child(empty)
		return
	for item_variant in _feed:
		if not item_variant is Dictionary:
			continue
		var item: Dictionary = item_variant
		_list.add_child(_make_entry(item))

func _make_entry(entry: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UI_THEME.panel_style("card"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var icon_frame := PanelContainer.new()
	icon_frame.custom_minimum_size = Vector2(38, 38)
	icon_frame.add_theme_stylebox_override("panel", _icon_frame_style())
	row.add_child(icon_frame)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(24, 24)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var event_type := str(entry.get("type", ""))
	var presentation: Dictionary = TYPE_PRESENTATION.get(event_type, {"icon": "castle", "text": "alcanzó un hito en el reino"})
	var icon_name := str(presentation.get("icon", "castle"))
	var icon_path := "res://assets/ui/etheria/icons/game-icons/lorc/" + icon_name + ".svg"
	if not ResourceLoader.exists(icon_path):
		icon_path = "res://assets/ui/etheria/icons/game-icons/delapouite/" + icon_name + ".svg"
	if ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path) as Texture2D
	icon.modulate = Color("#edca79")
	icon_frame.add_child(icon)
	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_theme_constant_override("separation", 3)
	row.add_child(copy)
	var body := RichTextLabel.new()
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = false
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", 12)
	body.add_theme_color_override("default_color", Color("#e9dfca"))
	var actor := _escape_bbcode(str(entry.get("actorName", "Un comandante")))
	body.text = "[color=#f5dfa9][b]%s[/b][/color] %s" % [actor, _entry_description(event_type, entry.get("payload", {}))]
	copy.add_child(body)
	var date := Label.new()
	date.text = _time_ago(str(entry.get("createdAt", "")))
	date.add_theme_color_override("font_color", Color("#a9a18f"))
	date.add_theme_font_size_override("font_size", 10)
	copy.add_child(date)
	return card

func _entry_description(event_type: String, payload_value: Variant) -> String:
	var payload: Dictionary = payload_value if payload_value is Dictionary else {}
	var presentation: Dictionary = TYPE_PRESENTATION.get(event_type, {"text": "alcanzó un hito en el reino"})
	var template := str(presentation.get("text", "alcanzó un hito en el reino"))
	if template.contains("%s"):
		var detail := str(payload.get("defenderName", payload.get("loser", ""))).strip_edges()
		if detail.is_empty():
			template = template.replace(" %s", "")
		else:
			template = template % _escape_bbcode(detail)
	return template

func _time_ago(iso: String) -> String:
	if iso.is_empty():
		return "Fecha desconocida"
	var event_time := float(Time.get_unix_time_from_datetime_string(iso))
	if event_time <= 0.0:
		return "Fecha desconocida"
	var elapsed := maxi(0, roundi(float(Time.get_unix_time_from_system()) - event_time))
	if elapsed < 60:
		return "Ahora"
	if elapsed < 3600:
		return "Hace %d min" % (elapsed / 60)
	if elapsed < 86400:
		return "Hace %d h" % (elapsed / 3600)
	return "Hace %d d" % (elapsed / 86400)

func _escape_bbcode(value: String) -> String:
	return value.replace("[", "\\[").replace("]", "\\]")

func _icon_frame_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#23352d")
	style.border_color = Color("#8f7549", 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 5
	style.content_margin_right = 5
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	return style
