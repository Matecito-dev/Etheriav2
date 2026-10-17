extends PanelContainer

signal closed

var _status: Label
var _content: VBoxContainer

func configure(city_id: String) -> void:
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
	title.text = "PERFIL DE JUGADOR"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close)
	_status = Label.new()
	_status.text = "Consultando perfil público…"
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(_status)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 8)
	root.add_child(_content)
	if city_id.is_empty(): set_error("No se recibió una ciudad para consultar.")

func set_profile(data: Dictionary) -> void:
	for child in _content.get_children(): child.queue_free()
	_status.text = "Datos públicos de la ciudad"
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	var identity := HBoxContainer.new()
	identity.add_theme_constant_override("separation", 12)
	_content.add_child(identity)
	var heraldry: Variant = data.get("heraldry", {})
	var seal := TextureRect.new()
	seal.custom_minimum_size = Vector2(58, 66)
	seal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	seal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var player_seed := str(data.get("playerId", data.get("userId", data.get("id", "etheria"))))
	seal.texture = EtheriaHeraldry.emblem_texture(heraldry, player_seed, "shield", 128)
	identity.add_child(seal)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.add_child(names)
	var player := Label.new()
	player.text = str(data.get("playerName", "Comandante"))
	player.add_theme_color_override("font_color", Color("#f0d390"))
	player.add_theme_font_size_override("font_size", 17)
	names.add_child(player)
	var city_name := Label.new()
	city_name.text = str(data.get("cityName", data.get("name", "Ciudad")))
	city_name.add_theme_color_override("font_color", Color("#e8e0cf"))
	names.add_child(city_name)
	var race := Label.new()
	race.text = str(data.get("race", "HUMAN")).replace("_", " ").capitalize()
	race.add_theme_color_override("font_color", Color("#aeb6a9"))
	names.add_child(race)
	var alliance_name := str(data.get("allianceName", ""))
	if not alliance_name.is_empty():
		var alliance := Label.new()
		alliance.text = "[%s] %s" % [str(data.get("allianceTag", "?")), alliance_name]
		alliance.add_theme_color_override("font_color", Color("#d9c695"))
		names.add_child(alliance)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 8)
	_content.add_child(stats)
	stats.add_child(_stat_card("Poder", _number(data.get("power", 0))))
	stats.add_child(_stat_card("Puesto", "#" + str(data.get("rank", 0))))
	var world_stats: Variant = data.get("worldStats", {})
	if world_stats is Dictionary:
		_content.add_child(_section_title("ESTADÍSTICAS DEL MUNDO"))
		var rows := GridContainer.new()
		rows.columns = 2
		rows.add_theme_constant_override("h_separation", 10)
		rows.add_theme_constant_override("v_separation", 5)
		_content.add_child(rows)
		for pair in [["Victorias PvP", "pvpWins"], ["Derrotas PvP", "pvpLosses"], ["Unidades derrotadas", "pvpUnitsKilled"], ["Defensas ganadas", "defenseWins"], ["Caravanas entregadas", "caravansDelivered"], ["Ofertas aceptadas", "marketOffersAccepted"], ["Victorias PvE", "pveWins"], ["Ciudades fundadas", "citiesFounded"], ["Niveles ganados", "buildingLevelsGained"], ["Tecnologías", "technologiesCompleted"]]:
			var item := Label.new()
			item.text = str(pair[0]) + " · " + _number(world_stats.get(str(pair[1]), 0))
			item.add_theme_color_override("font_color", Color("#d2c9b8"))
			rows.add_child(item)
	else:
		_content.add_child(_muted("Las estadísticas competitivas se muestran sólo a jugadores autenticados del mismo mundo."))
	var coords := Label.new()
	coords.text = "Coordenadas · %s, %s" % [str(data.get("posX", "—")), str(data.get("posY", "—"))]
	coords.add_theme_color_override("font_color", Color("#aeb6a9"))
	_content.add_child(coords)

func set_error(message: String) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#ff9d82"))

func _stat_card(label_text: String, value: String) -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.11, 0.09, 0.94)
	style.set_corner_radius_all(8)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	card.add_theme_stylebox_override("panel", style)
	var stack := VBoxContainer.new()
	var title := Label.new()
	title.text = label_text
	title.add_theme_color_override("font_color", Color("#aeb6a9"))
	stack.add_child(title)
	var amount := Label.new()
	amount.text = value
	amount.add_theme_color_override("font_color", Color("#f0d390"))
	amount.add_theme_font_size_override("font_size", 18)
	stack.add_child(amount)
	card.add_child(stack)
	return card

func _section_title(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", Color("#d3af62"))
	label.add_theme_font_size_override("font_size", 12)
	return label

func _muted(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#aeb6a9"))
	return label

func _number(value: Variant) -> String:
	return String.num_int64(int(value)) if value is int or value is float else str(value)
