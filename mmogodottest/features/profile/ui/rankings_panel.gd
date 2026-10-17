extends PanelContainer

signal closed
signal rankings_refresh_requested(category: String)
signal profile_requested(city_id: String)

const CATEGORIES := ["power", "military", "defense", "commerce", "pve", "development"]
const CATEGORY_LABELS := {
	"power": "Poder", "military": "Militar", "defense": "Defensa",
	"commerce": "Comercio", "pve": "PvE", "development": "Desarrollo"
}

var _world_id := ""
var _city_id := ""
var _category := "power"
var _rankings: Array = []
var _my_rank: Dictionary = {}
var _status: Label
var _my_summary: Label
var _rows: VBoxContainer
var _category_row: HBoxContainer

func configure(snapshot: Dictionary, world_id: String) -> void:
	_world_id = world_id
	var city: Dictionary = snapshot.get("city", {}) if snapshot.get("city", {}) is Dictionary else {}
	_city_id = str(city.get("id", ""))
	_build_ui()
	rankings_refresh_requested.emit(_category)

func set_rankings(data: Dictionary) -> void:
	var items: Variant = data.get("rankings", [])
	_rankings = items if items is Array else []
	_render_rows()
	if is_instance_valid(_status):
		_status.text = "%d jugadores · %s" % [int(data.get("total", _rankings.size())), CATEGORY_LABELS.get(_category, _category)]
		_status.add_theme_color_override("font_color", Color("#aeb6a9"))

func set_my_rank(data: Dictionary) -> void:
	_my_rank = data
	_render_my_rank()

func set_error(message: String) -> void:
	if is_instance_valid(_status):
		_status.text = message
		_status.add_theme_color_override("font_color", Color("#ff9d82"))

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
	title.text = "RANKINGS DEL MUNDO"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close_button := Button.new()
	close_button.text = "Cerrar"
	close_button.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close_button)
	_category_row = HBoxContainer.new()
	_category_row.add_theme_constant_override("separation", 5)
	root.add_child(_category_row)
	for category in CATEGORIES:
		var button := Button.new()
		button.text = str(CATEGORY_LABELS[category])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_select_category.bind(category))
		_category_row.add_child(button)
	_my_summary = Label.new()
	_my_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_my_summary.add_theme_color_override("font_color", Color("#f0d390"))
	root.add_child(_my_summary)
	_status = Label.new()
	_status.text = "Consultando clasificación…"
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 4)
	scroll.add_child(_rows)
	_render_rows()
	_render_my_rank()

func _select_category(category: String) -> void:
	if category not in CATEGORIES: return
	_category = category
	_rankings.clear()
	_my_rank.clear()
	_render_rows()
	_render_my_rank()
	_status.text = "Consultando clasificación…"
	rankings_refresh_requested.emit(_category)

func _render_rows() -> void:
	if not is_instance_valid(_rows): return
	for child in _rows.get_children(): child.queue_free()
	if _rankings.is_empty():
		_rows.add_child(_muted("No hay jugadores en esta categoría todavía."))
		return
	for item in _rankings:
		if not item is Dictionary: continue
		var row: Dictionary = item
		var card := PanelContainer.new()
		var panel_style := StyleBoxFlat.new()
		panel_style.bg_color = Color(0.08, 0.11, 0.09, 0.92) if not bool(row.get("isMe", false)) else Color(0.16, 0.13, 0.07, 0.96)
		panel_style.set_corner_radius_all(7)
		panel_style.content_margin_left = 8
		panel_style.content_margin_right = 8
		panel_style.content_margin_top = 6
		panel_style.content_margin_bottom = 6
		card.add_theme_stylebox_override("panel", panel_style)
		_rows.add_child(card)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		card.add_child(line)
		var place := Label.new()
		place.text = "#" + str(row.get("rank", "?"))
		place.custom_minimum_size.x = 36
		place.add_theme_color_override("font_color", Color("#e7c06c") if int(row.get("rank", 99)) <= 3 else Color("#aaa797"))
		line.add_child(place)
		var emblem := TextureRect.new()
		var heraldry: Variant = row.get("heraldry")
		emblem.custom_minimum_size = Vector2(34, 38)
		emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		emblem.texture = EtheriaHeraldry.emblem_texture(heraldry, str(row.get("userId", row.get("playerId", "etheria"))), "shield", 96)
		line.add_child(emblem)
		var identity := VBoxContainer.new()
		identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		identity.add_theme_constant_override("separation", 2)
		line.add_child(identity)
		var name := Label.new()
		name.text = str(row.get("playerName", "Comandante")) + (" · Tú" if bool(row.get("isMe", false)) else "")
		name.add_theme_color_override("font_color", Color("#f0d390") if bool(row.get("isMe", false)) else Color("#e8e0cf"))
		identity.add_child(name)
		var alliance: Variant = row.get("alliance")
		var alliance_text := "[%s] %s · " % [str(alliance.get("tag", "")), str(alliance.get("name", ""))] if alliance is Dictionary else ""
		var city_count := int(row.get("cityCount", 0))
		var detail := Label.new()
		detail.text = alliance_text + str(city_count) + " ciudades · " + _context(row)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.add_theme_color_override("font_color", Color("#aeb6a9"))
		detail.add_theme_font_size_override("font_size", 11)
		identity.add_child(detail)
		var metric := Label.new()
		metric.text = _number(row.get("primaryValue", 0))
		metric.add_theme_color_override("font_color", Color("#f0d390"))
		metric.add_theme_font_size_override("font_size", 16)
		line.add_child(metric)
		var city_id := str(row.get("cityId", ""))
		if not city_id.is_empty():
			var profile := Button.new()
			profile.text = "Perfil"
			profile.pressed.connect(func() -> void: profile_requested.emit(city_id))
			line.add_child(profile)

func _render_my_rank() -> void:
	if not is_instance_valid(_my_summary): return
	if _my_rank.is_empty():
		_my_summary.text = ""
		return
	var rank := int(_my_rank.get("rank", 0))
	if rank <= 0:
		_my_summary.text = "Tu puesto aún no está disponible en este mundo."
	else:
		_my_summary.text = "Tu puesto: #%d de %d · %s %s · Poder total %s" % [rank, int(_my_rank.get("total", 0)), _number(_my_rank.get("value", 0)), str(CATEGORY_LABELS.get(_category, _category)).to_lower(), _number(_my_rank.get("power", 0))]

func _context(row: Dictionary) -> String:
	var stats: Variant = row.get("stats", {})
	if not stats is Dictionary: stats = {}
	match _category:
		"military": return "%s victorias · %s derrotas · %s bajas" % [_number(stats.get("pvpWins", 0)), _number(stats.get("pvpLosses", 0)), _number(stats.get("pvpUnitsKilled", 0))]
		"defense": return "%s defensas ganadas · %s derrotas · %s bajas" % [_number(stats.get("defenseWins", 0)), _number(stats.get("defenseLosses", 0)), _number(stats.get("defenseUnitsKilled", 0))]
		"commerce": return "%s caravanas · %s ofertas · %s recursos enviados" % [_number(stats.get("caravansDelivered", 0)), _number(stats.get("marketOffersAccepted", 0)), _number(stats.get("resourcesSent", 0))]
		"pve": return "%s victorias · %s campamentos · %s derrotas" % [_number(stats.get("pveWins", 0)), _number(stats.get("pveCampWins", 0)), _number(stats.get("pveLosses", 0))]
		"development": return "%s ciudades fundadas · %s niveles · %s tecnologías" % [_number(stats.get("citiesFounded", 0)), _number(stats.get("buildingLevelsGained", 0)), _number(stats.get("technologiesCompleted", 0))]
		_: return "%s victorias PvP · %s encuentros PvE" % [_number(stats.get("pvpWins", 0)), _number(stats.get("pveWins", 0))]

func _number(value: Variant) -> String:
	if value is int or value is float: return String.num_int64(int(value))
	return str(value)

func _muted(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#aeb6a9"))
	return label
