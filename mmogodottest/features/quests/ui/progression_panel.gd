extends PanelContainer

signal closed
signal load_requested(section: String)
signal claim_requested(section: String, quest_id: String)

const ETHERIA_PROGRESS_BAR_SCENE := preload("res://shared/ui/components/etheria_progress_bar.tscn")
const SECTIONS := ["quests", "daily", "achievements"]
const SECTION_LABELS := {"quests": "Misiones", "daily": "Diarias", "achievements": "Logros"}
const TEXT_BY_KEY := {
	"play.quests.upgrade.title": "Primeras mejoras", "play.quests.upgrade.summary": "Construye o mejora un edificio.",
	"play.quests.train.title": "Guardia inicial", "play.quests.train.summary": "Entrena tus primeras unidades.",
	"play.quests.research.title": "Saber básico", "play.quests.research.summary": "Inicia una investigación.",
	"play.quests.map.title": "Mirar el mundo", "play.quests.map.summary": "Abre el mapa mundial.",
	"play.quests.trade.title": "Intercambio", "play.quests.trade.summary": "Envía comercio o acepta una oferta.",
	"play.quests.alliance.title": "Vida de alianza", "play.quests.alliance.summary": "Usa una acción de alianza.",
	"play.quests.barbarian.title": "Primer campamento", "play.quests.barbarian.summary": "Ataca un campamento bárbaro.",
	"play.quests.lore.firstWinter.title": "La Primera Tormenta", "play.quests.lore.firstWinter.summary": "Los Enanos del Norte advierten de un invierno feroz. Mejora tres edificios para prepararte.",
	"play.quests.lore.barbarianLeader.title": "La Cabeza de Saúl", "play.quests.lore.barbarianLeader.summary": "Derrota cinco campamentos bárbaros para frenar a Saúl.",
	"play.quests.lore.allianceOath.title": "El Juramento de las Tierras", "play.quests.lore.allianceOath.summary": "Únete a una alianza y actúa en su nombre.",
	"play.quests.lore.marketDeal.title": "El Primer Trato", "play.quests.lore.marketDeal.summary": "Realiza tres intercambios en el mercado.",
	"play.quests.lore.wonderGaze.title": "El Ojo de la Maravilla", "play.quests.lore.wonderGaze.summary": "Derrota un campamento bárbaro cercano.",
	"play.dailyQuests.templates.attackBarbarian.title": "Saqueador del día", "play.dailyQuests.templates.attackBarbarian.summary": "Ataca tres campos bárbaros hoy.",
	"play.dailyQuests.templates.trainUnits.title": "Reclutamiento activo", "play.dailyQuests.templates.trainUnits.summary": "Entrena 20 unidades hoy.",
	"play.dailyQuests.templates.upgradeBuilding.title": "Constructor del día", "play.dailyQuests.templates.upgradeBuilding.summary": "Mejora un edificio.",
	"play.dailyQuests.templates.sendTrade.title": "Comerciante", "play.dailyQuests.templates.sendTrade.summary": "Envía una caravana de comercio.",
	"play.dailyQuests.templates.attackPlayer.title": "Guerrero", "play.dailyQuests.templates.attackPlayer.summary": "Lanza un ataque a otro jugador.",
	"play.dailyQuests.templates.donateAlliance.title": "Aliado leal", "play.dailyQuests.templates.donateAlliance.summary": "Contribuye a un objetivo de alianza."
}

var _section := "quests"
var _clock_offset_seconds := 0.0
var _quests: Array = []
var _daily_quests: Array = []
var _achievements: Array = []
var _next_reset := ""
var _status: Label
var _reset_label: Label
var _cards: VBoxContainer
var _timer: Timer

func configure(initial_section: String, clock_offset_seconds: float) -> void:
	_section = initial_section if initial_section in SECTIONS else "quests"
	_clock_offset_seconds = clock_offset_seconds
	_build_ui()
	_show_section()
	load_requested.emit(_section)

func set_quests(data: Dictionary) -> void:
	_quests = _array_from(data, "quests")
	_render()
	_set_status("%d misiones" % _quests.size())

func set_daily_quests(data: Dictionary) -> void:
	_daily_quests = _array_from(data, "quests")
	_next_reset = str(data.get("nextReset", ""))
	_render()
	_update_reset_label()
	_set_status("%d misiones diarias" % _daily_quests.size())

func set_achievements(data: Dictionary) -> void:
	_achievements = _array_from(data, "achievements")
	_render()
	var unlocked := 0
	var points := 0
	for item in _achievements:
		if item is Dictionary and bool(item.get("unlocked", false)):
			unlocked += 1
			points += int(item.get("points", 0))
	_set_status("%d de %d logros · %d puntos" % [unlocked, _achievements.size(), points])

func set_error(message: String) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#ff9d82"))

func set_notice(message: String) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#b4d8ab"))

func current_section() -> String:
	return _section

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
	title.text = "PROGRESO DEL REINO"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 5)
	root.add_child(tabs)
	for section in SECTIONS:
		var button := Button.new()
		button.text = str(SECTION_LABELS[section])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_select_section.bind(section))
		tabs.add_child(button)
	_reset_label = Label.new()
	_reset_label.visible = false
	_reset_label.add_theme_color_override("font_color", Color("#d9c695"))
	root.add_child(_reset_label)
	_status = Label.new()
	_status.text = "Cargando…"
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_cards = VBoxContainer.new()
	_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.add_theme_constant_override("separation", 6)
	scroll.add_child(_cards)
	_timer = Timer.new()
	_timer.wait_time = 30.0
	_timer.autostart = true
	_timer.timeout.connect(_update_reset_label)
	add_child(_timer)
	_render()

func _select_section(section: String) -> void:
	if section not in SECTIONS: return
	_section = section
	_show_section()
	load_requested.emit(section)

func _show_section() -> void:
	if not is_instance_valid(_reset_label): return
	_reset_label.visible = _section == "daily"
	_render()

func _render() -> void:
	if not is_instance_valid(_cards): return
	for child in _cards.get_children(): child.queue_free()
	if _section == "achievements":
		_render_achievements()
		return
	var items := _quests if _section == "quests" else _daily_quests
	if items.is_empty():
		_cards.add_child(_muted("No hay misiones en esta sección."))
		return
	var regular_added := false
	var lore_added := false
	for item_variant in items:
		if not item_variant is Dictionary: continue
		var quest: Dictionary = item_variant
		var is_lore := str(quest.get("questId", "")).begins_with("lore_") and _section == "quests"
		if is_lore and not lore_added:
			_cards.add_child(_section_label("HISTORIA"))
			lore_added = true
		elif not is_lore and not regular_added and _section == "quests":
			_cards.add_child(_section_label("CAMPAÑA"))
			regular_added = true
		_cards.add_child(_quest_card(quest))

func _quest_card(quest: Dictionary) -> Control:
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	var status := str(quest.get("status", "ACTIVE"))
	style.bg_color = Color(0.08, 0.11, 0.09, 0.94) if status != "CLAIMED" else Color(0.055, 0.075, 0.065, 0.72)
	style.border_color = Color("#7a6334") if status == "CLAIMABLE" else Color("#34413a")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	card.add_theme_stylebox_override("panel", style)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	card.add_child(stack)
	var top := HBoxContainer.new()
	stack.add_child(top)
	var name := Label.new()
	name.text = _quest_text(quest, "title")
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.add_theme_color_override("font_color", Color("#f0d390"))
	name.add_theme_font_size_override("font_size", 15)
	top.add_child(name)
	var status_label := Label.new()
	status_label.text = "RECLAMAR" if status == "CLAIMABLE" else "✓ RECLAMADA" if status == "CLAIMED" else "EN CURSO"
	status_label.add_theme_color_override("font_color", Color("#b4d8ab") if status == "CLAIMED" else Color("#e5c374") if status == "CLAIMABLE" else Color("#aeb6a9"))
	status_label.add_theme_font_size_override("font_size", 10)
	top.add_child(status_label)
	var summary := Label.new()
	summary.text = _quest_text(quest, "summary")
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_color_override("font_color", Color("#c8c1b2"))
	stack.add_child(summary)
	var progress := ETHERIA_PROGRESS_BAR_SCENE.instantiate() as ProgressBar
	progress.min_value = 0
	progress.max_value = maxf(1.0, float(quest.get("target", 1)))
	progress.value = clampf(float(quest.get("progress", 0)), 0.0, progress.max_value)
	progress.show_percentage = false
	progress.custom_minimum_size.y = 8
	stack.add_child(progress)
	var bottom := HBoxContainer.new()
	stack.add_child(bottom)
	var reward := Label.new()
	reward.text = "%s / %s · Premio: %s" % [str(quest.get("progress", 0)), str(quest.get("target", 1)), _reward_text(quest.get("reward", {}))]
	reward.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reward.add_theme_color_override("font_color", Color("#aeb6a9"))
	reward.add_theme_font_size_override("font_size", 11)
	bottom.add_child(reward)
	if status == "CLAIMABLE":
		var claim := Button.new()
		claim.text = "Reclamar"
		claim.pressed.connect(func() -> void: claim_requested.emit(_section, str(quest.get("id", ""))))
		bottom.add_child(claim)
	return card

func _render_achievements() -> void:
	var unlocked: Array = []
	var locked: Array = []
	for item in _achievements:
		if not item is Dictionary: continue
		if bool(item.get("unlocked", false)): unlocked.append(item)
		else: locked.append(item)
	_cards.add_child(_section_label("DESBLOQUEADOS · %d" % unlocked.size()))
	for item in unlocked: _cards.add_child(_achievement_card(item, true))
	_cards.add_child(_section_label("POR DESBLOQUEAR · %d" % locked.size()))
	for item in locked: _cards.add_child(_achievement_card(item, false))
	if _achievements.is_empty(): _cards.add_child(_muted("No hay logros disponibles."))

func _achievement_card(item: Dictionary, unlocked: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	var icon := Label.new()
	icon.text = str(item.get("icon", "✦"))
	icon.custom_minimum_size.x = 32
	icon.add_theme_font_size_override("font_size", 22)
	icon.add_theme_color_override("font_color", Color("#e5c374") if unlocked else Color("#77786f"))
	row.add_child(icon)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := Label.new()
	title.text = str(item.get("title", "Logro"))
	title.add_theme_color_override("font_color", Color("#f0d390") if unlocked else Color("#aaa99f"))
	details.add_child(title)
	var summary := Label.new()
	summary.text = str(item.get("summary", ""))
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_color_override("font_color", Color("#aeb6a9"))
	details.add_child(summary)
	row.add_child(details)
	var points := Label.new()
	points.text = "%d p" % int(item.get("points", 0))
	points.add_theme_color_override("font_color", Color("#e5c374") if unlocked else Color("#77786f"))
	row.add_child(points)
	return row

func _quest_text(quest: Dictionary, field: String) -> String:
	var key := str(quest.get(field + "Key", ""))
	if TEXT_BY_KEY.has(key): return str(TEXT_BY_KEY[key])
	var fallback := str(quest.get(field, ""))
	if not fallback.is_empty(): return fallback
	return key.get_slice(".", key.get_slice_count(".") - 1).capitalize()

func _reward_text(reward_variant: Variant) -> String:
	if not reward_variant is Dictionary: return "—"
	var labels := {"gold": "oro", "wood": "madera", "stone": "piedra", "food": "cereal", "gems": "gemas"}
	var parts: Array[String] = []
	for key in ["gold", "wood", "stone", "food", "gems"]:
		var amount := int(reward_variant.get(key, 0))
		if amount > 0: parts.append("%d %s" % [amount, labels[key]])
	return " · ".join(parts) if not parts.is_empty() else "Sin recursos"

func _update_reset_label() -> void:
	if not is_instance_valid(_reset_label) or _next_reset.is_empty():
		if is_instance_valid(_reset_label): _reset_label.text = ""
		return
	var reset_time := Time.get_unix_time_from_datetime_string(_next_reset) - _clock_offset_seconds
	var remaining := maxi(0, int(reset_time - Time.get_unix_time_from_system()))
	_reset_label.text = "Renueva en %dh %02dm" % [remaining / 3600, (remaining % 3600) / 60]

func _array_from(data: Dictionary, key: String) -> Array:
	var value: Variant = data.get(key, [])
	return value if value is Array else []

func _set_status(text: String) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))

func _section_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color("#d3af62"))
	label.add_theme_font_size_override("font_size", 11)
	return label

func _muted(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#aeb6a9"))
	return label
