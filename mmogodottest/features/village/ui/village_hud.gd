@tool
extends Control

signal destination_requested(destination_id: String)
signal camera_recenter_requested
signal city_name_change_requested(name: String)
signal queue_manager_requested

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")
const DISPLAY_SAFE_AREA := preload("res://shared/ui/display_safe_area.gd")
const HUD_SKIN := preload("res://assets/layout/etheria_hud_skin.tres")
const HUD_ICON_BUTTON_SCENE := preload("res://shared/ui/components/etheria_icon_button.tscn")
const RESOURCE_COUNTER_SCENE := preload("res://shared/ui/components/resource_counter.tscn")

var _player: Dictionary = {}
var _city: Dictionary = {}
var _active_world_id := ""
var _identity_panel: PanelContainer
var _identity_margin: MarginContainer
var _resource_panel: PanelContainer
var _resource_margin: MarginContainer
var _topnav_panel: PanelContainer
var _topnav_content: Control
var _nav_panel: PanelContainer
var _more_panel: PanelContainer
var _activity_panel: PanelContainer
var _side_rail_panel: PanelContainer
var _side_rail_scroll: ScrollContainer
var _side_rail_items: VBoxContainer
var _season_button: Button
var _season_caption: Label
var _season_panel: PanelContainer
var _season_effects_label: Label
var _world_status_panel: PanelContainer
var _activity_button: Button
var _connection_indicator: Label
var _activity_list: VBoxContainer
var _world_status_row: HBoxContainer
var _activity_clock: Timer
var _more_grids: Array[GridContainer] = []
var _side_rail_buttons: Array[Button] = []
var _side_rail_captions: Array[Label] = []
var _activity_entries: Array[Dictionary] = []
var _activity_time_labels: Array[Label] = []
var _activity_snapshot: Dictionary = {}
var _world_status_snapshot: Dictionary = {}
var _world_status_events: Dictionary = {}
var _world_status_rallies: Array = []
var _world_status_barbarian_alerts: Array = []
var _world_status_winter: Dictionary = {}
var _queue_strip_buttons: Array[Button] = []
var _queue_strip_category_labels: Array[Label] = []
var _queue_strip_item_labels: Array[Label] = []
var _queue_strip_progress_bars: Array[ProgressBar] = []
var _queue_strip_percent_labels: Array[Label] = []
var _primary_buttons: Dictionary = {}
var _unread_badges: Dictionary = {}
var _resource_row: HBoxContainer
var _more_button: Button
var _notice: Label
var _app_suspended := false
var _resource_labels: Array[Label] = []
var _resource_rate_labels: Array[Label] = []
var _resource_counters: Array[PanelContainer] = []
var _city_title_label: Label
var _player_crest: TextureRect
var _player_name_label: Label
var _scene_composition_bound := false

func _ready() -> void:
	if not resized.is_connected(layout_hud):
		resized.connect(layout_hud)
	_activity_clock = get_node_or_null("ActivityClock") as Timer
	if not is_instance_valid(_activity_clock):
		_activity_clock = Timer.new()
		_activity_clock.name = "ActivityClock"
		_activity_clock.wait_time = 1.0
		add_child(_activity_clock)
	if not _activity_clock.timeout.is_connected(_refresh_activity_countdowns):
		_activity_clock.timeout.connect(_refresh_activity_countdowns)
	_bind_visual_scene()
	if Engine.is_editor_hint():
		call_deferred("_configure_editor_fixture")
	layout_hud()

func _configure_editor_fixture() -> void:
	if not Engine.is_editor_hint() or not _scene_composition_bound:
		return
	var now := Time.get_unix_time_from_system()
	var city := {
		"id": "etheria-studio-city",
		"name": "Puerto de Roble",
		"worldId": "Etheria Studio",
		"resources": {"gold": 2450, "wood": 1860, "stone": 1290, "food": 2130, "gems": 18},
		"storage": {"maxGold": 8000, "maxWood": 8000, "maxStone": 7000, "maxFood": 9000},
		"production": {"goldPerHour": 114, "woodPerHour": 114, "stonePerHour": 80, "foodPerHour": 87}
	}
	var player := {"id": "etheria-studio-player", "name": "Comandante de prueba", "heraldry": {}}
	var snapshot := {"city": {
		"buildQueues": [{"id": "studio-build", "buildingType": "QUARRY", "targetLevel": 3, "startedAt": Time.get_datetime_string_from_unix_time(int(now - 900.0)), "completesAt": Time.get_datetime_string_from_unix_time(int(now + 2700.0))}],
		"researchQueue": [{"id": "studio-research", "techId": "Masonry", "targetLevel": 2, "startedAt": Time.get_datetime_string_from_unix_time(int(now - 1500.0)), "completesAt": Time.get_datetime_string_from_unix_time(int(now + 3900.0))}],
		"trainingQueues": [{"id": "studio-training", "unitType": "WARRIOR", "count": 12, "startedAt": Time.get_datetime_string_from_unix_time(int(now - 300.0)), "completesAt": Time.get_datetime_string_from_unix_time(int(now + 1200.0))}]
	}}
	configure(city, player, "Etheria Studio", snapshot)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_app_suspended = true
		_sync_activity_clock()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_app_suspended = false
		_sync_activity_clock(true)

func configure(city: Dictionary, player: Dictionary, active_world_id: String, snapshot: Dictionary = {}) -> void:
	var hud_theme := UI_THEME.make_theme()
	if HUD_SKIN.font_override != null:
		hud_theme.default_font = HUD_SKIN.font_override
	hud_theme.default_font_size = roundi(14.0 * float(HUD_SKIN.font_scale))
	hud_theme.set_color("font_color", "Label", HUD_SKIN.text_color)
	hud_theme.set_color("font_hover_color", "Button", HUD_SKIN.accent_color)
	theme = hud_theme
	_city = city.duplicate(true)
	_player = player.duplicate(true)
	_active_world_id = active_world_id
	if not _scene_composition_bound:
		_build(city)
	else:
		_refresh_player_identity()
		update_resources(city)
	update_activity(snapshot)
	update_world_status_snapshot(snapshot)
	layout_hud()


func _bind_visual_scene() -> void:
	if _scene_composition_bound or get_node_or_null("TopNav") == null:
		return
	_scene_composition_bound = true
	_topnav_panel = get_node_or_null("%TopNav") as PanelContainer
	_topnav_content = get_node_or_null("%TopNavContent") as Control
	_identity_panel = get_node_or_null("%CityIdentity") as PanelContainer
	_identity_margin = get_node_or_null("%IdentityMargin") as MarginContainer
	_resource_panel = get_node_or_null("%ResourcesPanel") as PanelContainer
	_resource_margin = get_node_or_null("%ResourcesMargin") as MarginContainer
	_resource_row = get_node_or_null("%ResourceRow") as HBoxContainer
	_world_status_panel = get_node_or_null("%QueueStrip") as PanelContainer
	_world_status_row = get_node_or_null("%QueueRow") as HBoxContainer
	_notice = get_node_or_null("%GameNotice") as Label
	_nav_panel = get_node_or_null("%BottomNav") as PanelContainer
	_more_panel = get_node_or_null("%MorePanel") as PanelContainer
	_activity_panel = get_node_or_null("%ActivityPanel") as PanelContainer
	_side_rail_panel = get_node_or_null("%SideRail") as PanelContainer
	_side_rail_scroll = get_node_or_null("%SideRailScroll") as ScrollContainer
	_side_rail_items = get_node_or_null("%SideRailItems") as VBoxContainer
	_season_button = get_node_or_null("%SeasonButton") as Button
	_season_caption = _season_button.get_parent().get_node_or_null("Caption") as Label if is_instance_valid(_season_button) else null
	_season_panel = get_node_or_null("%SeasonPanel") as PanelContainer
	_season_effects_label = get_node_or_null("%SeasonEffects") as Label
	_activity_list = get_node_or_null("%ActivityList") as VBoxContainer
	_city_title_label = get_node_or_null("%CityName") as Label
	_player_crest = get_node_or_null("%PlayerBanner") as TextureRect
	_player_name_label = get_node_or_null("%PlayerName") as Label
	_activity_clock = get_node_or_null("ActivityClock") as Timer
	_resource_counters.clear()
	_resource_labels.clear()
	_resource_rate_labels.clear()
	for resource_name in ["Gold", "Wood", "Stone", "Food", "Gems"]:
		var counter := get_node_or_null("%Resource_" + resource_name) as PanelContainer
		if not is_instance_valid(counter):
			continue
		_resource_counters.append(counter)
		_resource_labels.append(counter.call("get_amount_label") as Label)
		_resource_rate_labels.append(counter.call("get_rate_label") as Label)
	_queue_strip_buttons.clear()
	_queue_strip_category_labels.clear()
	_queue_strip_item_labels.clear()
	_queue_strip_progress_bars.clear()
	_queue_strip_percent_labels.clear()
	for kind in ["build", "research", "training"]:
		var button := get_node_or_null("%Queue_" + kind) as Button
		if not is_instance_valid(button):
			continue
		_queue_strip_buttons.append(button)
		_queue_strip_category_labels.append(_find_named_node(button, "Categoría") as Label)
		_queue_strip_item_labels.append(_find_named_node(button, "Trabajo activo") as Label)
		_queue_strip_progress_bars.append(_find_named_node(button, "Avance") as ProgressBar)
		_queue_strip_percent_labels.append(_find_named_node(button, "Porcentaje") as Label)
		if not button.pressed.is_connected(_emit_queue_manager_requested):
			button.pressed.connect(_emit_queue_manager_requested)
	_primary_buttons.clear()
	_more_button = null
	_more_grids.clear()
	_side_rail_buttons.clear()
	_side_rail_captions.clear()
	_activity_button = null
	for node in _all_descendants(self):
		if node is Button:
			var button := node as Button
			if str(button.name).begins_with("HUD · "):
				var destination_id := str(button.name).trim_prefix("HUD · ")
				if destination_id in ["village", "map", "troops", "mail"]:
					_primary_buttons[destination_id] = button
				if destination_id == "more":
					_more_button = button
				if not button.pressed.is_connected(_on_destination_pressed.bind(destination_id)):
					button.pressed.connect(_on_destination_pressed.bind(destination_id))
				if not button.button_down.is_connected(_play_button_sound.bind(button)):
					button.button_down.connect(_play_button_sound.bind(button))
			elif button.has_meta("rail_destination"):
				var destination_id := str(button.get_meta("rail_destination"))
				_side_rail_buttons.append(button)
				var caption := button.get_parent().get_node_or_null("Caption") as Label
				_side_rail_captions.append(caption)
				if destination_id == "activity":
					_activity_button = button
				if not button.pressed.is_connected(_on_destination_pressed.bind(destination_id)):
					button.pressed.connect(_on_destination_pressed.bind(destination_id))
		elif node is GridContainer and is_instance_valid(_more_panel) and _more_panel.is_ancestor_of(node):
			_more_grids.append(node as GridContainer)
	_unread_badges.clear()
	for node in _all_descendants(self):
		if node is PanelContainer and str(node.name).begins_with("No leídos · "):
			_unread_badges[str(node.name).trim_prefix("No leídos · ")] = node
	if is_instance_valid(_city_title_label) and not _city_title_label.gui_input.is_connected(_on_city_title_input):
		_city_title_label.gui_input.connect(_on_city_title_input)
	if is_instance_valid(_activity_panel):
		var close_button := _find_button_by_text(_activity_panel, "Cerrar")
		if is_instance_valid(close_button) and not close_button.pressed.is_connected(toggle_activity):
			close_button.pressed.connect(toggle_activity)
	if is_instance_valid(_season_panel):
		var close_season := _find_button_by_text(_season_panel, "×")
		if is_instance_valid(close_season) and not close_season.pressed.is_connected(_close_season_panel):
			close_season.pressed.connect(_close_season_panel)
	_refresh_player_identity()
	update_resources(_city)


func _refresh_player_identity() -> void:
	if is_instance_valid(_city_title_label):
		set_city_name(str(_city.get("name", "Tu ciudad")))
	if is_instance_valid(_player_name_label):
		_player_name_label.text = str(_player.get("name", "Comandante")).strip_edges()
		_player_name_label.tooltip_text = _player_name_label.text + " · Mundo " + str(_city.get("worldId", _active_world_id))
	if is_instance_valid(_player_crest):
		var texture: Texture2D = HUD_SKIN.icon_player_banner
		if texture == null:
			texture = _skin_icon("icon_nav_village", "res://assets/ui/etheria/icons/game-icons/delapouite/village.svg")
		var renderer := get_node_or_null("/root/EtheriaHeraldry")
		if HUD_SKIN.icon_player_banner == null and is_instance_valid(renderer) and renderer.has_method("emblem_texture"):
			var generated: Variant = renderer.call("emblem_texture", _player.get("heraldry", {}), str(_player.get("id", "etheria")), "city-banner", 96)
			if generated is Texture2D:
				texture = generated
		_player_crest.texture = texture


func _emit_queue_manager_requested() -> void:
	queue_manager_requested.emit()


func _close_season_panel() -> void:
	_set_season_effects_open(false)


func _all_descendants(node: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child in node.get_children():
		result.append(child)
		result.append_array(_all_descendants(child))
	return result


func _find_button_by_text(root_node: Node, target_text: String) -> Button:
	for node in _all_descendants(root_node):
		if node is Button and (node as Button).text == target_text:
			return node as Button
	return null


func _find_named_node(root_node: Node, target_name: String) -> Node:
	for node in _all_descendants(root_node):
		if node.name == target_name:
			return node
	return null

func has_more_open() -> bool:
	return is_instance_valid(_more_panel) and _more_panel.visible

func has_activity_open() -> bool:
	return is_instance_valid(_activity_panel) and _activity_panel.visible

func has_season_effects_open() -> bool:
	return is_instance_valid(_season_panel) and _season_panel.visible

func toggle_more() -> void:
	if not is_instance_valid(_more_panel):
		return
	_more_panel.visible = not _more_panel.visible
	if _more_panel.visible and is_instance_valid(_activity_panel):
		_activity_panel.hide()
		if is_instance_valid(_activity_button):
			_apply_button_style(_activity_button, false)
	if _more_panel.visible:
		_set_season_effects_open(false)
	if is_instance_valid(_more_button):
		_apply_button_style(_more_button, _more_panel.visible)
	_sync_activity_clock()

func toggle_activity() -> void:
	if not is_instance_valid(_activity_panel):
		return
	_activity_panel.visible = not _activity_panel.visible
	if _activity_panel.visible and is_instance_valid(_more_panel):
		_more_panel.hide()
		if is_instance_valid(_more_button):
			_apply_button_style(_more_button, false)
	if _activity_panel.visible:
		_set_season_effects_open(false)
	if is_instance_valid(_activity_button):
		_apply_button_style(_activity_button, _activity_panel.visible)
	_sync_activity_clock()

func toggle_resource_details() -> void:
	# Kept for older callers; production is now always visible in the HUD.
	layout_hud()

func set_active_view(view_mode: String) -> void:
	for destination_id in _primary_buttons:
		var button := _primary_buttons[destination_id] as Button
		if is_instance_valid(button):
			_apply_button_style(button, (destination_id == "village" and view_mode == "village") or (destination_id == "map" and view_mode == "world_map"))

func set_notice(message: String, is_error: bool = false) -> void:
	if not is_instance_valid(_notice):
		return
	_notice.text = message
	_notice.visible = not message.is_empty()
	_notice.add_theme_color_override("font_color", Color("#ff9d82") if is_error else Color("#d9d0bc"))

func set_city_name(city_name: String) -> void:
	if is_instance_valid(_city_title_label):
		_city_title_label.text = city_name
		_city_title_label.tooltip_text = city_name + " · doble clic para cambiar el nombre"

func _on_city_title_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and event.double_click:
		_open_city_rename_dialog()
	elif event is InputEventScreenTouch and event.pressed and event.double_tap:
		_open_city_rename_dialog()

func _open_city_rename_dialog() -> void:
	if not is_instance_valid(_city_title_label):
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = "Renombrar ciudad"
	dialog.dialog_text = "Elige un nombre de 2 a 30 caracteres."
	dialog.ok_button_text = "Guardar"
	dialog.cancel_button_text = "Cancelar"
	dialog.theme = UI_THEME.make_theme()
	var form := VBoxContainer.new()
	form.custom_minimum_size = Vector2(280.0, 48.0)
	var editor := LineEdit.new()
	editor.name = "Nombre de la ciudad"
	editor.text = _city_title_label.text
	editor.max_length = 30
	editor.placeholder_text = "Nombre de la ciudad"
	editor.custom_minimum_size = Vector2(280.0, 42.0)
	form.add_child(editor)
	dialog.add_child(form)
	add_child(dialog)
	var ok_button := dialog.get_ok_button()
	if is_instance_valid(ok_button):
		ok_button.disabled = editor.text.strip_edges().length() < 2
	editor.text_changed.connect(func(value: String) -> void:
		if is_instance_valid(ok_button):
			ok_button.disabled = value.strip_edges().length() < 2
	)
	dialog.confirmed.connect(func() -> void:
		var requested_name := editor.text.strip_edges()
		if requested_name.length() < 2 or requested_name.length() > 30:
			set_notice("El nombre debe tener entre 2 y 30 caracteres.", true)
		else:
			city_name_change_requested.emit(requested_name)
		dialog.queue_free()
	)
	dialog.canceled.connect(dialog.queue_free)
	dialog.close_requested.connect(dialog.queue_free)
	var popup_width := mini(380, maxi(280, roundi(size.x - 24.0)))
	dialog.popup_centered(Vector2i(popup_width, 172))
	editor.grab_focus()
	editor.select_all()


func set_connection_state(state: String) -> void:
	if not is_instance_valid(_connection_indicator):
		return
	match state:
		"connected":
			_connection_indicator.text = "●"
			_connection_indicator.tooltip_text = "Conectado en tiempo real"
			_connection_indicator.add_theme_color_override("font_color", Color("#6ed6a2"))
		"connecting", "authenticating", "resynchronizing":
			_connection_indicator.text = "◌"
			_connection_indicator.tooltip_text = "Sincronizando con el reino…"
			_connection_indicator.add_theme_color_override("font_color", Color("#e9c976"))
		"reconnecting":
			_connection_indicator.text = "↻"
			_connection_indicator.tooltip_text = "Reconectando; las acciones siguen usando el servidor"
			_connection_indicator.add_theme_color_override("font_color", Color("#e9c976"))
		"offline":
			_connection_indicator.text = "●"
			_connection_indicator.tooltip_text = "Sin conexión en tiempo real; se mantiene la sincronización periódica"
			_connection_indicator.add_theme_color_override("font_color", Color("#e87565"))
		_:
			_connection_indicator.text = "●"
			_connection_indicator.tooltip_text = "Conectando con el reino…"
			_connection_indicator.add_theme_color_override("font_color", Color("#e9c976"))

func set_unread_counts(unread: Dictionary) -> void:
	var values := {
		"mail": int(unread.get("mail", 0)),
		"reports": int(unread.get("reports", 0)),
		"alerts": int(unread.get("notifications", 0)),
		"notification_bell": int(unread.get("notifications", 0)),
		"chat": int(unread.get("chat", 0)),
	}
	values["more"] = values["alerts"] + values["chat"]
	for destination_id in _unread_badges:
		var badge := _unread_badges[destination_id] as PanelContainer
		if not is_instance_valid(badge):
			continue
		var count := int(values.get(destination_id, 0))
		badge.visible = count > 0
		var label := badge.get_node_or_null("Count") as Label
		if is_instance_valid(label):
			label.text = "99+" if count > 99 else str(count)

func update_resources(city: Dictionary) -> void:
	var resources: Dictionary = city.get("resources", {}) if city.get("resources", {}) is Dictionary else {}
	var production: Dictionary = city.get("production", {}) if city.get("production", {}) is Dictionary else {}
	var storage: Dictionary = city.get("storage", {}) if city.get("storage", {}) is Dictionary else {}
	var resource_ids := ["gold", "wood", "stone", "food", "gems"]
	var production_ids := ["goldPerHour", "woodPerHour", "stonePerHour", "foodPerHour", ""]
	var capacity_ids := ["maxGold", "maxWood", "maxStone", "maxFood", ""]
	for index in range(mini(_resource_labels.size(), resource_ids.size())):
		var resource_id := str(resource_ids[index])
		var production_id := str(production_ids[index])
		var capacity_id := str(capacity_ids[index])
		var amount := int(resources.get(resource_id, city.get(resource_id, 0)))
		var capacity := int(storage.get(capacity_id, city.get(capacity_id, 0))) if not capacity_id.is_empty() else 0
		var rate_text := ("+" + _format_number(production.get(production_id, 0)) + "/h") if not production_id.is_empty() else "—/h"
		if index < _resource_counters.size() and is_instance_valid(_resource_counters[index]):
			_resource_counters[index].call("update_values", _format_number(amount), rate_text, amount, capacity)
		elif is_instance_valid(_resource_labels[index]):
			_resource_labels[index].text = _format_number(amount)

func update_world_status_snapshot(snapshot: Dictionary) -> void:
	_world_status_snapshot = snapshot.duplicate(true)
	_render_world_status()

func update_world_status_source(source: String, data: Variant) -> void:
	match source:
		"events": _world_status_events = data.duplicate(true) if data is Dictionary else {}
		"rallies": _world_status_rallies = data.get("rallies", []) if data is Dictionary and data.get("rallies", []) is Array else []
		"barbarian_alerts": _world_status_barbarian_alerts = data.get("alerts", []) if data is Dictionary and data.get("alerts", []) is Array else []
		"winter": _world_status_winter = data.duplicate(true) if data is Dictionary else {}
	_render_world_status()

func _render_world_status() -> void:
	if not is_instance_valid(_world_status_row):
		return
	var snapshot := _world_status_snapshot
	var city: Dictionary = snapshot.get("city", snapshot) if snapshot.get("city", snapshot) is Dictionary else {}
	var season: Dictionary = snapshot.get("seasonState", {}) if snapshot.get("seasonState", {}) is Dictionary else {}
	_render_season_control(season, city)
	_render_queue_strip()
	_world_status_panel.visible = true
	layout_hud()

func _current_daily_event() -> Dictionary:
	var current: Variant = _world_status_events.get("current")
	if current is Dictionary:
		return current
	var today: Variant = _world_status_events.get("today")
	if today is Dictionary:
		var starts_at := str(today.get("startsAt", ""))
		if starts_at.is_empty() or _seconds_until(starts_at) > 0:
			var upcoming: Dictionary = today.duplicate(true)
			upcoming["isUpcoming"] = true
			return upcoming
	var next_event: Variant = _world_status_events.get("next")
	if next_event is Dictionary:
		var next: Dictionary = next_event.duplicate(true)
		next["isUpcoming"] = true
		return next
	return {}

func _active_effect_lines(city: Dictionary, season: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	var membership: Dictionary = city.get("allianceMembership", {}) if city.get("allianceMembership", {}) is Dictionary else {}
	var alliance_effects: Variant = city.get("allianceEffects", membership.get("effects", []))
	if alliance_effects is Array:
		for effect_variant in alliance_effects:
			if not effect_variant is Dictionary: continue
			var effect: Dictionary = effect_variant
			var expires := str(effect.get("expiresAt", ""))
			if not expires.is_empty() and _seconds_until(expires) <= 0: continue
			var value := roundi(float(effect.get("value", 0.0)) * 100.0)
			match str(effect.get("type", "")):
				"PEACE_PRODUCTION": lines.append("Tratado de paz: +%d%% producción%s" % [value, " · " + _format_status_duration(_seconds_until(expires)) if not expires.is_empty() else ""])
				"DISHONOR_ATTACK": lines.append("Deshonra: -%d%% ataque%s" % [absi(value), " · " + _format_status_duration(_seconds_until(expires)) if not expires.is_empty() else ""])
	var tech_bonuses: Variant = city.get("techBonuses", {})
	if tech_bonuses is Dictionary:
		var production_bonus: Variant = tech_bonuses.get("resourceProdBonus", {})
		if production_bonus is Dictionary:
			for resource in production_bonus:
				var pct := roundi(float(production_bonus[resource]) * 100.0)
				if pct > 0: lines.append("Tecnología: +%d%% %s" % [pct, str(resource)])
		for key in ["trainingCostReduction", "wallBonusMultiplier", "towerDamageBonus"]:
			var value := float(tech_bonuses.get(key, 0.0))
			if value > 0.0:
				lines.append("Tecnología: %s · %s" % [key.replace("Bonus", " bono").replace("Reduction", " reducción"), str(snappedf(value, 0.01))])
	if not season.is_empty():
		var seasonal := _season_modifier_text(str(season.get("currentSeason", "")).to_upper(), roundi(float(season.get("intensity", 1.0)) * 100.0))
		if not seasonal.is_empty(): lines.append("Estación: " + seasonal)
	var winter := _world_status_winter
	if bool(winter.get("isWinter", false)):
		lines.append("Invierno: consumo de alimento %s/h" % _format_number(winter.get("hourlyConsumption", 0)))
		var winter_state: Dictionary = winter.get("winterState", {}) if winter.get("winterState", {}) is Dictionary else {}
		if bool(winter_state.get("isStarving", false)): lines.append("Hambruna activa; revisa la reserva de alimento.")
	return lines

func _season_modifier_text(season_id: String, intensity: int) -> String:
	var mods: Array[String] = []
	var ratio := float(intensity) / 100.0
	match season_id:
		"SPRING": mods.append("+%d%% alimento" % roundi(10.0 * ratio))
		"SUMMER": mods.append("+%d%% producción general" % roundi(5.0 * ratio))
		"AUTUMN": mods.append("+%d%% alimento" % roundi(15.0 * ratio))
		"WINTER":
			mods.append("-%d%% alimento" % roundi(15.0 * ratio))
			mods.append("-%d%% madera" % roundi(5.0 * ratio))
	return " · ".join(mods)

func _season_name(season_id: String) -> String:
	return str({"SPRING": "Primavera", "SUMMER": "Verano", "AUTUMN": "Otoño", "WINTER": "Invierno"}.get(season_id, season_id.capitalize()))

func _season_icon_path(season_id: String) -> String:
	match season_id:
		"SPRING": return "res://assets/ui/etheria/icons/game-icons/lorc/pine-tree.svg"
		"SUMMER": return "res://assets/ui/etheria/icons/game-icons/carl-olsen/flame.svg"
		"AUTUMN": return "res://assets/ui/etheria/icons/game-icons/delapouite/grain-bundle.svg"
		"WINTER": return "res://assets/ui/etheria/icons/game-icons/lorc/snowflake-1.svg"
	return "res://assets/ui/etheria/icons/game-icons/delapouite/calendar.svg"

func _render_season_control(season: Dictionary, city: Dictionary) -> void:
	if not is_instance_valid(_season_button) or not is_instance_valid(_season_effects_label):
		return
	var season_id := str(season.get("currentSeason", "")).to_upper()
	var season_name := _season_name(season_id) if not season_id.is_empty() else "Estación"
	var icon_path := _season_icon_path(season_id)
	var season_icon := _season_button.get_node_or_null("IconCenter/Icon") as TextureRect
	if is_instance_valid(season_icon):
		season_icon.texture = _destination_icon("season", icon_path)
	if is_instance_valid(_season_caption):
		_season_caption.text = season_name
	_season_button.tooltip_text = season_name + " · pulsa para ver sus efectos"
	var lines: Array[String] = []
	if season_id.is_empty():
		lines.append("Todavía no hay datos de estación disponibles.")
	else:
		lines.append("La estación actual es %s." % season_name)
		var intensity := roundi(float(season.get("intensity", 1.0)) * 100.0)
		var modifiers := _season_modifier_text(season_id, intensity)
		if not modifiers.is_empty():
			lines.append("Efectos de estación: %s." % modifiers)
		var season_end := str(season.get("endsAt", ""))
		if not season_end.is_empty():
			lines.append("Cambio de estación en %s." % _format_status_duration(_seconds_until(season_end)))
		var active_effects := _active_effect_lines(city, season)
		var city_effects: Array[String] = []
		for effect_line in active_effects:
			if not effect_line.begins_with("Estación:"):
				city_effects.append(effect_line)
		if not city_effects.is_empty():
			lines.append("Efectos activos en tu ciudad:\n" + "\n".join(city_effects))
	_season_effects_label.text = "\n\n".join(lines)

func _toggle_season_effects() -> void:
	if not is_instance_valid(_season_panel):
		return
	var should_open := not _season_panel.visible
	if should_open:
		if is_instance_valid(_more_panel):
			_more_panel.hide()
		if is_instance_valid(_more_button):
			_apply_button_style(_more_button, false)
		if is_instance_valid(_activity_panel):
			_activity_panel.hide()
		if is_instance_valid(_activity_button):
			_apply_button_style(_activity_button, false)
	_set_season_effects_open(should_open)
	_sync_activity_clock()
	layout_hud()

func _set_season_effects_open(open: bool) -> void:
	if is_instance_valid(_season_panel):
		_season_panel.visible = open
	if is_instance_valid(_season_button):
		_style_floating_rail_button(_season_button, open)
	if is_instance_valid(_season_caption):
		_season_caption.add_theme_color_override("font_color", HUD_SKIN.accent_color if open else HUD_SKIN.text_color)

func _next_barbarian_alert() -> Dictionary:
	var upcoming: Array[Dictionary] = []
	for item in _world_status_barbarian_alerts:
		if not item is Dictionary or bool(item.get("read", false)): continue
		var arrival := str(item.get("arrivesAt", ""))
		if arrival.is_empty() or _seconds_until(arrival) <= 0: continue
		upcoming.append(item)
	upcoming.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return _seconds_until(str(a.get("arrivesAt", ""))) < _seconds_until(str(b.get("arrivesAt", "")))
	)
	return upcoming[0] if not upcoming.is_empty() else {}

func _open_rallies() -> Array[Dictionary]:
	var open: Array[Dictionary] = []
	for item in _world_status_rallies:
		if item is Dictionary and str(item.get("status", "OPEN")) == "OPEN": open.append(item)
	open.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _seconds_until(str(a.get("launchAt", ""))) < _seconds_until(str(b.get("launchAt", "")))
	)
	return open

func _winter_warning_text() -> String:
	var winter := _world_status_winter
	if not bool(winter.get("isWinter", false)): return ""
	var winter_state: Dictionary = winter.get("winterState", {}) if winter.get("winterState", {}) is Dictionary else {}
	if bool(winter_state.get("isStarving", false)): return "Hambruna activa"
	var net_food := float(winter.get("netFoodPerHour", 0.0))
	var hours := float(winter.get("hoursUntilStarvation", INF))
	if net_food < 0.0 and hours < 12.0:
		return "Déficit de alimento · %s" % _format_status_duration(roundi(hours * 3600.0))
	return ""

func _add_status_chip(text: String, tooltip: String, destination: String, tint: Color) -> void:
	var chip := Button.new()
	chip.text = text
	chip.tooltip_text = tooltip
	chip.custom_minimum_size = Vector2(0.0, 27.0)
	chip.add_theme_font_size_override("font_size", roundi(10.0 * float(HUD_SKIN.font_scale)))
	chip.add_theme_color_override("font_color", Color("#f2e7cc"))
	var style := StyleBoxFlat.new()
	style.bg_color = tint
	style.border_color = Color("#a7894c", 0.75)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	chip.add_theme_stylebox_override("normal", style)
	var hover := style.duplicate() as StyleBoxFlat
	hover.bg_color = tint.lightened(0.12)
	chip.add_theme_stylebox_override("hover", hover)
	chip.add_theme_stylebox_override("pressed", hover)
	if not destination.is_empty():
		chip.pressed.connect(_on_destination_pressed.bind(destination))
	else:
		chip.mouse_default_cursor_shape = Control.CURSOR_HELP
	_world_status_row.add_child(chip)

func _server_now() -> float:
	var world_time := get_node_or_null("/root/EtheriaWorldTime")
	return float(world_time.call("get_unix_time")) if is_instance_valid(world_time) and world_time.has_method("get_unix_time") else float(Time.get_unix_time_from_system())

func _seconds_until(value: String) -> int:
	if value.is_empty(): return -1
	var target := float(Time.get_unix_time_from_datetime_string(value))
	if target <= 0.0: return -1
	return maxi(0, roundi(target - _server_now()))

func _format_status_duration(seconds: int) -> String:
	if seconds < 0: return ""
	if seconds < 3600: return "%dm" % maxi(1, seconds / 60)
	if seconds < 86400: return "%dh %02dm" % [seconds / 3600, (seconds % 3600) / 60]
	return "%dd %dh" % [seconds / 86400, (seconds % 86400) / 3600]

func update_activity(snapshot: Dictionary, movements: Array = []) -> void:
	_activity_snapshot = snapshot.duplicate(true)
	_activity_entries.clear()
	for movement_variant in movements:
		if not movement_variant is Dictionary:
			continue
		var movement: Dictionary = movement_variant
		var movement_type := str(movement.get("type", ""))
		var status := str(movement.get("status", "MARCHING"))
		if movement_type not in ["ATTACK", "BARBARIAN_ATTACK", "BARBARIAN_RAID", "TRADE", "ESPIONAGE", "RALLY"]:
			continue
		var title := str(movement.get("title", ""))
		if title.is_empty():
			var target_data: Dictionary = movement.get("to", {}) if movement.get("to", {}) is Dictionary else {}
			title = movement_type.replace("_", " ").to_lower().capitalize() + " · " + str(target_data.get("name", "Objetivo"))
		var deadline := str(movement.get("returnsAt", "")) if status == "RETURNING" else str(movement.get("launchAt", movement.get("arrivesAt", "")))
		_activity_entries.append({"title": title, "deadline": deadline, "kind": "movement", "activityType": movement_type})
	_render_activity_entries()
	_render_queue_strip()

func update_movements(movements: Array) -> void:
	update_activity(_activity_snapshot, movements)

func _render_activity_entries() -> void:
	if not is_instance_valid(_activity_list):
		return
	for child in _activity_list.get_children():
		_activity_list.remove_child(child)
		child.queue_free()
	_activity_time_labels.clear()
	if _activity_entries.is_empty():
		var empty := Label.new()
		empty.text = "No hay marchas ni operaciones activas."
		empty.add_theme_color_override("font_color", Color("#c9c0ad"))
		_activity_list.add_child(empty)
	else:
		for entry in _activity_entries:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			_activity_list.add_child(row)
			var icon_path := "res://assets/ui/etheria/icons/game-icons/lorc/gear-hammer.svg"
			var icon_property := "icon_action_marches"
			match str(entry.get("activityType", entry.get("kind", ""))):
				"research":
					icon_path = "res://assets/ui/etheria/icons/game-icons/lorc/open-book.svg"
					icon_property = "icon_action_research"
				"training":
					icon_path = "res://assets/ui/etheria/icons/game-icons/delapouite/barracks.svg"
					icon_property = "icon_action_training"
				"ATTACK", "BARBARIAN_ATTACK", "BARBARIAN_RAID", "RALLY": icon_path = "res://assets/ui/etheria/icons/game-icons/lorc/crossed-swords.svg"
				"TRADE":
					icon_path = "res://assets/ui/etheria/icons/game-icons/lorc/trade.svg"
					icon_property = "icon_action_trade"
				"ESPIONAGE":
					icon_path = "res://assets/ui/etheria/icons/game-icons/delapouite/spy.svg"
					icon_property = "icon_action_spy"
			var row_icon := TextureRect.new()
			row_icon.custom_minimum_size = Vector2(19, 19)
			row_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			row_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			row_icon.texture = _skin_icon(icon_property, icon_path)
			row_icon.modulate = Color("#e4c777")
			row_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(row_icon)
			var title := Label.new()
			title.text = str(entry.get("title", "Actividad"))
			title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			title.clip_text = true
			title.add_theme_color_override("font_color", Color("#f0e3c6"))
			row.add_child(title)
			var remaining := Label.new()
			remaining.custom_minimum_size.x = 58.0
			remaining.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			remaining.add_theme_color_override("font_color", Color("#e9c976"))
			row.add_child(remaining)
			_activity_time_labels.append(remaining)
	_refresh_activity_countdowns()
	if is_instance_valid(_activity_button):
		_activity_button.call("configure", str(_activity_entries.size()), "res://assets/ui/etheria/icons/game-icons/lorc/crossed-swords.svg", 18, Color("#f1d18a"), true)
		_activity_button.custom_minimum_size = Vector2(38.0, 38.0)
		var activity_caption := _activity_button.get_node_or_null("Content/Caption") as Label
		if activity_caption != null:
			activity_caption.add_theme_font_size_override("font_size", roundi(9.0 * float(HUD_SKIN.font_scale)))
		_activity_button.tooltip_text = "%d marchas y operaciones activas" % _activity_entries.size()
	_sync_activity_clock(true)

func _sync_activity_clock(refresh_now: bool = false) -> void:
	if not is_instance_valid(_activity_clock):
		return
	var panel_open := is_instance_valid(_activity_panel) and _activity_panel.visible
	var has_queues := not _pending_queues_for("build").is_empty() or not _pending_queues_for("research").is_empty() or not _pending_queues_for("training").is_empty()
	var should_tick := not _app_suspended and ((panel_open and not _activity_entries.is_empty()) or has_queues)
	if not should_tick:
		_activity_clock.stop()
		return
	if refresh_now or _activity_clock.is_stopped():
		_refresh_activity_countdowns()
		_activity_clock.start()

func _refresh_activity_countdowns() -> void:
	var now := _server_now()
	if now <= 0.0:
		now = float(Time.get_unix_time_from_system())
	for index in range(mini(_activity_entries.size(), _activity_time_labels.size())):
		var deadline := str(_activity_entries[index].get("deadline", ""))
		var remaining := -1
		if not deadline.is_empty():
			var end_time := float(Time.get_unix_time_from_datetime_string(deadline))
			if end_time > 0.0:
				remaining = maxi(0, roundi(end_time - now))
		_activity_time_labels[index].text = _format_countdown(remaining) if remaining >= 0 else "En curso"
	_render_queue_strip()

func _format_countdown(seconds: int) -> String:
	if seconds < 60:
		return "%ds" % seconds
	if seconds < 3600:
		return "%dm %02ds" % [seconds / 60, seconds % 60]
	return "%dh %02dm" % [seconds / 3600, (seconds % 3600) / 60]

func _build(city: Dictionary) -> void:
	for child in get_children():
		if child == _activity_clock:
			continue
		remove_child(child)
		child.queue_free()
	_resource_labels.clear()
	_resource_rate_labels.clear()
	_resource_counters.clear()
	_queue_strip_buttons.clear()
	_queue_strip_category_labels.clear()
	_queue_strip_item_labels.clear()
	_queue_strip_progress_bars.clear()
	_queue_strip_percent_labels.clear()
	_more_grids.clear()
	_side_rail_buttons.clear()
	_side_rail_captions.clear()
	_primary_buttons.clear()
	_unread_badges.clear()
	_side_rail_panel = null
	_side_rail_scroll = null
	_side_rail_items = null
	_season_button = null
	_season_caption = null
	_season_panel = null
	_season_effects_label = null
	_world_status_events.clear()
	_world_status_rallies.clear()
	_world_status_barbarian_alerts.clear()
	_world_status_winter.clear()

	_topnav_panel = _panel("Barra superior")
	_topnav_panel.name = "Topnav del reino"
	_topnav_panel.clip_contents = false
	add_child(_topnav_panel)
	var topnav_margin := _margin(_topnav_panel, 5, 4)
	_topnav_content = Control.new()
	_topnav_content.name = "Identidad y recursos"
	_topnav_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_topnav_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	topnav_margin.add_child(_topnav_content)
	var unified_section_style := StyleBoxFlat.new()
	unified_section_style.bg_color = Color.TRANSPARENT
	unified_section_style.set_border_width_all(0)
	unified_section_style.set_content_margin_all(0)

	_identity_panel = _panel("Identidad de ciudad")
	_identity_panel.clip_contents = false
	_identity_panel.add_theme_stylebox_override("panel", unified_section_style)
	_topnav_content.add_child(_identity_panel)
	_identity_margin = _margin(_identity_panel, 3, 3)
	var identity_row := HBoxContainer.new()
	identity_row.add_theme_constant_override("separation", 5)
	_identity_margin.add_child(identity_row)
	var player_seed := str(_player.get("id", "etheria"))
	var heraldry: Variant = _player.get("heraldry")
	var heraldry_renderer := get_node_or_null("/root/EtheriaHeraldry")
	var crest_texture: Texture2D = HUD_SKIN.icon_player_banner
	if crest_texture == null:
		crest_texture = _skin_icon("icon_nav_village", "res://assets/ui/etheria/icons/game-icons/delapouite/village.svg")
	if HUD_SKIN.icon_player_banner == null and is_instance_valid(heraldry_renderer) and heraldry_renderer.has_method("emblem_texture"):
		var generated_crest: Variant = heraldry_renderer.call("emblem_texture", heraldry, player_seed, "city-banner", 96)
		if generated_crest is Texture2D:
			crest_texture = generated_crest
	_player_crest = _image(crest_texture, Vector2(50, 72))
	_player_crest.name = "Estandarte del jugador"
	identity_row.add_child(_player_crest)
	var identity_copy := VBoxContainer.new()
	identity_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity_copy.alignment = BoxContainer.ALIGNMENT_CENTER
	identity_copy.add_theme_constant_override("separation", 1)
	identity_row.add_child(identity_copy)
	_city_title_label = Label.new()
	_city_title_label.name = "Nombre de la ciudad"
	_city_title_label.text = str(city.get("name", "Tu ciudad"))
	_city_title_label.add_theme_color_override("font_color", HUD_SKIN.text_color)
	_city_title_label.add_theme_font_size_override("font_size", roundi(12.0 * float(HUD_SKIN.font_scale)))
	if HUD_SKIN.heading_font_override != null:
		_city_title_label.add_theme_font_override("font", HUD_SKIN.heading_font_override)
	_city_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_city_title_label.clip_text = true
	_city_title_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_city_title_label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_city_title_label.tooltip_text = _city_title_label.text + " · doble clic para cambiar el nombre"
	_city_title_label.gui_input.connect(_on_city_title_input)
	identity_copy.add_child(_city_title_label)
	var player_name := str(_player.get("name", "Comandante")).strip_edges()
	var player_subtitle := Label.new()
	player_subtitle.text = player_name
	player_subtitle.tooltip_text = player_name + " · Mundo " + str(city.get("worldId", _active_world_id))
	player_subtitle.add_theme_color_override("font_color", UI_THEME.MUTED)
	player_subtitle.add_theme_font_size_override("font_size", roundi(9.0 * float(HUD_SKIN.font_scale)))
	player_subtitle.clip_text = true
	identity_copy.add_child(player_subtitle)

	_resource_panel = _panel("Recursos")
	_resource_panel.add_theme_stylebox_override("panel", unified_section_style)
	_topnav_content.add_child(_resource_panel)
	_resource_margin = _margin(_resource_panel, 3, 3)
	_resource_row = HBoxContainer.new()
	_resource_row.add_theme_constant_override("separation", 5)
	_resource_row.alignment = BoxContainer.ALIGNMENT_END
	_resource_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_resource_margin.add_child(_resource_row)
	var resources: Dictionary = city.get("resources", {}) if city.get("resources", {}) is Dictionary else {}
	var production: Dictionary = city.get("production", {}) if city.get("production", {}) is Dictionary else {}
	var storage: Dictionary = city.get("storage", {}) if city.get("storage", {}) is Dictionary else {}
	var ids := ["gold", "wood", "stone", "food", "gems"]
	var names := ["Oro", "Madera", "Piedra", "Alimento", "Gemas"]
	var production_ids := ["goldPerHour", "woodPerHour", "stonePerHour", "foodPerHour", ""]
	var capacity_ids := ["maxGold", "maxWood", "maxStone", "maxFood", ""]
	var icons := [
		"res://assets/ui/etheria/icons/game-icons/delapouite/gold-stack.svg",
		"res://assets/ui/etheria/icons/game-icons/delapouite/wood-pile.svg",
		"res://assets/ui/etheria/icons/game-icons/delapouite/stone-pile.svg",
		"res://assets/ui/etheria/icons/game-icons/delapouite/grain-bundle.svg",
		"res://assets/ui/etheria/icons/game-icons/lorc/gems.svg"
	]
	var tints := [Color("#f1ca63"), Color("#d7a16b"), Color("#c4cbd0"), Color("#a8d47d"), Color("#8ad9ec")]
	for index in range(ids.size()):
		var chip := RESOURCE_COUNTER_SCENE.instantiate() as PanelContainer
		chip.name = names[index]
		chip.size_flags_horizontal = Control.SIZE_SHRINK_END
		_resource_row.add_child(chip)
		var production_id := str(production_ids[index])
		var capacity_id := str(capacity_ids[index])
		var amount := int(resources.get(ids[index], city.get(ids[index], 0)))
		var capacity := int(storage.get(capacity_id, city.get(capacity_id, 0))) if not capacity_id.is_empty() else 0
		var rate_text := ("+" + _format_number(production.get(production_id, 0)) + "/h") if not production_id.is_empty() else "—/h"
		var icon_keys := ["icon_gold", "icon_wood", "icon_stone", "icon_food", "icon_gems"]
		chip.call("configure", names[index], _skin_icon(str(icon_keys[index]), str(icons[index])), _format_number(amount), rate_text, tints[index], amount, capacity)
		_resource_labels.append(chip.call("get_amount_label") as Label)
		_resource_rate_labels.append(chip.call("get_rate_label") as Label)
		_resource_counters.append(chip)

	_world_status_panel = _panel("Progreso de colas")
	_world_status_panel.name = "Progreso de construcción, investigación y entrenamiento"
	_world_status_panel.add_theme_stylebox_override("panel", HUD_SKIN.panel_style("queue"))
	_world_status_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	_world_status_panel.visible = true
	add_child(_world_status_panel)
	var status_margin := _margin(_world_status_panel, 8, 5)
	_world_status_row = HBoxContainer.new()
	_world_status_row.name = "Colas activas"
	_world_status_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_status_row.add_theme_constant_override("separation", 8)
	status_margin.add_child(_world_status_row)
	for queue_kind in ["build", "research", "training"]:
		_add_queue_strip_item(str(queue_kind))


	_notice = Label.new()
	_notice.name = "Avisos de juego"
	_notice.visible = false
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.add_theme_color_override("font_color", Color("#d9d0bc"))
	_notice.add_theme_font_size_override("font_size", roundi(11.0 * float(HUD_SKIN.font_scale)))
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_notice)

	_nav_panel = _panel("Navegación principal")
	add_child(_nav_panel)
	var nav_margin := _margin(_nav_panel, 5, 5)
	var nav_row := HBoxContainer.new()
	nav_row.alignment = BoxContainer.ALIGNMENT_CENTER
	nav_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nav_row.add_theme_constant_override("separation", 4)
	nav_margin.add_child(nav_row)
	var primary_items := [
		{"id": "village", "label": "Aldea", "icon": "res://assets/ui/etheria/icons/game-icons/delapouite/village.svg"},
		{"id": "map", "label": "Mundo", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/treasure-map.svg"},
		{"id": "troops", "label": "Tropas", "icon": "res://assets/ui/etheria/icons/gohud/game/swords.svg"},
		{"id": "mail", "label": "Correo", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/envelope.svg"}
	]
	for item in primary_items:
		var button := _destination_button(item, true)
		_primary_buttons[str(item.get("id", ""))] = button
		nav_row.add_child(button)
	_more_button = _destination_button({"id": "more", "label": "Más", "icon": "res://assets/ui/etheria/icons/kenney/menuGrid.png"}, true)
	nav_row.add_child(_more_button)

	_more_panel = _panel("Más destinos")
	_more_panel.name = "Accesos del reino"
	_more_panel.visible = false
	add_child(_more_panel)
	var more_margin := _margin(_more_panel, 10, 8)
	var more_content := VBoxContainer.new()
	more_content.add_theme_constant_override("separation", 6)
	more_margin.add_child(more_content)
	var more_heading := HBoxContainer.new()
	more_content.add_child(more_heading)
	var more_title := Label.new()
	more_title.text = "EXPLORAR ETHERIA"
	more_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	more_title.add_theme_color_override("font_color", HUD_SKIN.accent_color)
	more_title.add_theme_font_size_override("font_size", roundi(15.0 * float(HUD_SKIN.font_scale)))
	more_heading.add_child(more_title)
	var close_more := Button.new()
	close_more.text = "Cerrar"
	close_more.custom_minimum_size = Vector2(62, 44)
	_apply_button_style(close_more, false)
	close_more.pressed.connect(toggle_more)
	more_heading.add_child(close_more)
	var more_scroll := ScrollContainer.new()
	more_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	more_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	more_content.add_child(more_scroll)
	var more_sections := VBoxContainer.new()
	more_sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	more_sections.add_theme_constant_override("separation", 9)
	more_scroll.add_child(more_sections)
	var items_by_id: Dictionary = {}
	for item in _destination_items():
		items_by_id[str(item.get("id", ""))] = item
	_add_more_group(more_sections, "CIUDAD Y ECONOMÍA", ["city", "research", "market"], items_by_id)
	_add_more_group(more_sections, "GUERRA Y DEFENSA", ["operations", "activity", "alerts"], items_by_id)
	_add_more_group(more_sections, "NAVEGACIÓN", ["center"], items_by_id)
	_add_more_group(more_sections, "COMUNIDAD", ["mail", "chat", "alliance", "feed"], items_by_id)
	_add_more_group(more_sections, "PROGRESO DEL REINO", ["daily", "achievements", "events", "wonder", "tutorial"], items_by_id)
	_add_more_group(more_sections, "CUENTA", ["settings", "logout"], items_by_id)
	_activity_panel = _panel("Centro de actividad")
	_activity_panel.name = "Colas y marchas"
	_activity_panel.visible = false
	add_child(_activity_panel)
	var activity_margin := _margin(_activity_panel, 12, 10)
	var activity_content := VBoxContainer.new()
	activity_content.add_theme_constant_override("separation", 8)
	activity_margin.add_child(activity_content)
	var activity_heading := Label.new()
	activity_heading.text = "MARCHAS Y OPERACIONES"
	activity_heading.add_theme_color_override("font_color", HUD_SKIN.accent_color)
	activity_heading.add_theme_font_size_override("font_size", roundi(12.0 * float(HUD_SKIN.font_scale)))
	activity_content.add_child(activity_heading)
	var activity_scroll := ScrollContainer.new()
	activity_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	activity_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	activity_content.add_child(activity_scroll)
	_activity_list = VBoxContainer.new()
	_activity_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_activity_list.add_theme_constant_override("separation", 7)
	activity_scroll.add_child(_activity_list)
	_build_side_rail(items_by_id)
	set_active_view("village")
	_render_activity_entries()
	_render_season_control({}, city)


func _add_queue_strip_item(kind: String) -> void:
	var button := Button.new()
	button.name = "Abrir cola · " + kind
	button.custom_minimum_size = Vector2(0, 58)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_stylebox_override("normal", HUD_SKIN.navigation_style(false))
	button.add_theme_stylebox_override("hover", HUD_SKIN.navigation_style(true))
	button.add_theme_stylebox_override("pressed", HUD_SKIN.navigation_style(true))
	button.add_theme_stylebox_override("focus", HUD_SKIN.navigation_style(true))
	button.pressed.connect(func() -> void: queue_manager_requested.emit())
	button.button_down.connect(_play_button_sound.bind(button))
	_world_status_row.add_child(button)
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 2)
	button.add_child(body)
	var heading := HBoxContainer.new()
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(heading)
	var queue_icon := TextureRect.new()
	queue_icon.name = "Icono de cola"
	queue_icon.custom_minimum_size = Vector2(16.0, 16.0) * float(HUD_SKIN.icon_scale)
	queue_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	queue_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	queue_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_icon.texture = HUD_SKIN.icon_queue_build if kind == "build" else HUD_SKIN.icon_queue_research if kind == "research" else HUD_SKIN.icon_queue_training
	heading.add_child(queue_icon)
	var category := Label.new()
	category.name = "Categoría"
	category.mouse_filter = Control.MOUSE_FILTER_IGNORE
	category.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	category.text = "MEJORA" if kind == "build" else "CIENCIA" if kind == "research" else "TROPAS"
	category.add_theme_color_override("font_color", Color("#d9c080"))
	category.add_theme_font_size_override("font_size", roundi(8.0 * float(HUD_SKIN.font_scale)))
	heading.add_child(category)
	var percent := Label.new()
	percent.name = "Porcentaje"
	percent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	percent.text = "—"
	percent.add_theme_color_override("font_color", HUD_SKIN.accent_color)
	percent.add_theme_font_size_override("font_size", roundi(9.0 * float(HUD_SKIN.font_scale)))
	heading.add_child(percent)
	var item := Label.new()
	item.name = "Trabajo activo"
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.text = "Sin actividad"
	item.clip_text = true
	item.add_theme_color_override("font_color", HUD_SKIN.text_color)
	item.add_theme_font_size_override("font_size", roundi(9.0 * float(HUD_SKIN.font_scale)))
	body.add_child(item)
	var progress := ProgressBar.new()
	progress.name = "Avance"
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress.custom_minimum_size.y = 6
	progress.min_value = 0
	progress.max_value = 100
	progress.value = 0
	progress.show_percentage = false
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#070d10", 0.96)
	track.border_color = Color("#74613e", 0.68)
	track.set_border_width_all(1)
	track.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#c6974f")
	fill.set_corner_radius_all(3)
	progress.add_theme_stylebox_override("background", track)
	progress.add_theme_stylebox_override("fill", fill)
	body.add_child(progress)
	_queue_strip_buttons.append(button)
	_queue_strip_category_labels.append(category)
	_queue_strip_item_labels.append(item)
	_queue_strip_progress_bars.append(progress)
	_queue_strip_percent_labels.append(percent)


func _render_queue_strip() -> void:
	if not is_instance_valid(_world_status_panel):
		return
	_world_status_panel.visible = true
	for index in range(mini(_queue_strip_buttons.size(), 3)):
		var kind: String = ["build", "research", "training"][index]
		var active := _active_queue_for(kind)
		var item_label := _queue_strip_item_labels[index]
		var percent_label := _queue_strip_percent_labels[index]
		var progress := _queue_strip_progress_bars[index]
		if active.is_empty():
			var finished := _finished_queue_for(kind)
			if not finished.is_empty():
				item_label.text = _queue_item_name(kind, finished) + " · verificando"
				percent_label.text = "100%"
				progress.value = 100.0
				progress.visible = true
			else:
				item_label.text = "En espera" if not _pending_queues_for(kind).is_empty() else "Sin actividad"
				percent_label.text = "—"
				progress.value = 0.0
				progress.visible = false
			continue
		var title := _queue_item_name(kind, active)
		item_label.text = title
		progress.visible = true
		_queue_strip_buttons[index].tooltip_text = "%s · %s · clic para ver espacios y administrar" % [str(_queue_strip_category_labels[index].text), title]
		var now := _server_now()
		var end_at := _queue_timestamp(str(active.get("completesAt", "")))
		var ratio := _queue_progress_ratio(active, now)
		progress.value = ratio * 100.0
		percent_label.text = _format_countdown(maxi(0, roundi(end_at - now))) if end_at > 0.0 else "%d%%" % roundi(ratio * 100.0)
		percent_label.tooltip_text = "%d%% completado" % roundi(ratio * 100.0)
		if end_at > 0.0 and now >= end_at:
			item_label.text = title + " · verificando"


func _finished_queue_for(kind: String) -> Dictionary:
	var now := _server_now()
	for queue in _pending_queues_for(kind):
		var end_at := _queue_timestamp(str(queue.get("completesAt", "")))
		if end_at > 0.0 and now >= end_at:
			return queue
	return {}


func _queue_progress_ratio(queue: Dictionary, now: float) -> float:
	var start_at := _queue_timestamp(str(queue.get("startedAt", "")))
	var end_at := _queue_timestamp(str(queue.get("completesAt", "")))
	if end_at <= 0.0:
		return 0.0
	if start_at <= 0.0:
		return 0.0 if now < end_at else 1.0
	return clampf((now - start_at) / maxf(1.0, end_at - start_at), 0.0, 1.0)


func _pending_queues_for(kind: String) -> Array:
	var city: Dictionary = _activity_snapshot.get("city", _activity_snapshot) if _activity_snapshot.get("city", _activity_snapshot) is Dictionary else {}
	var source: Variant = []
	match kind:
		"build": source = city.get("buildQueues", [])
		"research": source = city.get("researchQueue", _activity_snapshot.get("researchQueue", []))
		"training": source = city.get("trainingQueues", [])
	var pending: Array = []
	if source is Array:
		for item in source:
			if item is Dictionary and not _queue_is_complete(item):
				pending.append(item)
	pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _queue_timestamp(str(a.get("startedAt", ""))) < _queue_timestamp(str(b.get("startedAt", "")))
	)
	return pending


func _queue_is_complete(queue: Dictionary) -> bool:
	var value: Variant = queue.get("isComplete", false)
	return value == true or str(value).to_lower() == "true"


func _active_queue_for(kind: String) -> Dictionary:
	var queues := _pending_queues_for(kind)
	var now := _server_now()
	for queue in queues:
		var start_at := _queue_timestamp(str(queue.get("startedAt", "")))
		var end_at := _queue_timestamp(str(queue.get("completesAt", "")))
		if end_at > now and (start_at <= 0.0 or start_at <= now):
			return queue
	return {}


func _queue_item_name(kind: String, queue: Dictionary) -> String:
	match kind:
		"build":
			var building := str(queue.get("buildingType", "Edificio"))
			var names := {"TOWN_HALL": "Ayuntamiento", "GOLD_MINE": "Mina de oro", "LUMBER_MILL": "Aserradero", "QUARRY": "Cantera", "FARM": "Granja", "BARRACKS": "Cuartel", "STABLE": "Establo", "ALLIANCE_CENTER": "Centro de alianzas", "LIBRARY": "Biblioteca", "STORAGE": "Almacén", "TOWER": "Torre", "MARKET": "Mercado"}
			return "%s Nv %s" % [str(names.get(building, building.replace("_", " ").capitalize())), str(queue.get("targetLevel", "?"))]
		"research":
			var tech_id := str(queue.get("techId", "Investigación"))
			var tech_name := tech_id.replace("_", " ").capitalize()
			var tech_data: Dictionary = _activity_snapshot.get("techs", {}) if _activity_snapshot.get("techs", {}) is Dictionary else {}
			var tech_rows: Variant = tech_data.get("techs", [])
			if tech_rows is Array:
				for tech in tech_rows:
					if tech is Dictionary and str(tech.get("techId", "")) == tech_id:
						tech_name = str(tech.get("name", tech_name))
						break
			return "%s Nv %s" % [tech_name, str(queue.get("targetLevel", "?"))]
		"training":
			var unit := str(queue.get("unitType", "Unidades"))
			var unit_names := {"WARRIOR": "Guerrero", "ARCHER": "Arquero", "CAVALRY": "Caballería", "SIEGE": "Asedio", "SPY": "Espía", "PIKEMAN": "Piquero", "CROSSBOWMAN": "Ballestero", "CATAPULT": "Catapulta"}
			return "%s × %s" % [str(unit_names.get(unit, unit.replace("_", " ").capitalize())), str(queue.get("count", 1))]
	return "Trabajo activo"


func _queue_timestamp(value: String) -> float:
	if value.is_empty():
		return 0.0
	return float(Time.get_unix_time_from_datetime_string(value))

func _build_side_rail(items_by_id: Dictionary) -> void:
	_side_rail_panel = _panel("Accesos rápidos del reino")
	_side_rail_panel.name = "Estación, eventos, misiones, ranking e informes"
	_side_rail_panel.z_index = 20
	_side_rail_panel.clip_contents = true
	add_child(_side_rail_panel)
	var rail_margin := _margin(_side_rail_panel, 3, 3)
	_side_rail_scroll = ScrollContainer.new()
	_side_rail_scroll.name = "Accesos rápidos"
	_side_rail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_rail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side_rail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_side_rail_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	rail_margin.add_child(_side_rail_scroll)
	_side_rail_items = VBoxContainer.new()
	_side_rail_items.name = "Estación y destinos frecuentes"
	_side_rail_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_rail_items.add_theme_constant_override("separation", 2)
	_side_rail_scroll.add_child(_side_rail_items)

	_season_button = _add_floating_rail_item("season", "Estación", "res://assets/ui/etheria/icons/game-icons/delapouite/calendar.svg")

	for destination_id in ["events", "quests", "ranking", "reports"]:
		if not items_by_id.has(destination_id):
			continue
		var item: Dictionary = items_by_id[destination_id]
		_add_floating_rail_item(destination_id, str(item.get("label", destination_id.capitalize())), str(item.get("icon", "")))

	_season_panel = _panel("Efectos de estación")
	_season_panel.name = "Detalle de estación"
	_season_panel.visible = false
	_season_panel.z_index = 21
	add_child(_season_panel)
	var season_margin := _margin(_season_panel, 12, 10)
	var season_content := VBoxContainer.new()
	season_content.add_theme_constant_override("separation", 8)
	season_margin.add_child(season_content)
	var season_heading := HBoxContainer.new()
	season_heading.add_theme_constant_override("separation", 8)
	season_content.add_child(season_heading)
	var season_title := Label.new()
	season_title.text = "ESTACIÓN Y EFECTOS"
	season_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	season_title.add_theme_color_override("font_color", HUD_SKIN.accent_color)
	season_title.add_theme_font_size_override("font_size", roundi(13.0 * float(HUD_SKIN.font_scale)))
	season_heading.add_child(season_title)
	var close_season := Button.new()
	close_season.text = "×"
	close_season.tooltip_text = "Cerrar"
	close_season.custom_minimum_size = Vector2(36, 36)
	_apply_button_style(close_season, false)
	close_season.pressed.connect(_set_season_effects_open.bind(false))
	season_heading.add_child(close_season)
	var season_scroll := ScrollContainer.new()
	season_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	season_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	season_content.add_child(season_scroll)
	_season_effects_label = Label.new()
	_season_effects_label.name = "Efectos actuales"
	_season_effects_label.text = "Todavía no hay datos de estación disponibles."
	_season_effects_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_season_effects_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_season_effects_label.add_theme_color_override("font_color", HUD_SKIN.text_color)
	_season_effects_label.add_theme_font_size_override("font_size", roundi(12.0 * float(HUD_SKIN.font_scale)))
	season_scroll.add_child(_season_effects_label)

func _add_floating_rail_item(destination_id: String, label_text: String, icon_path: String) -> Button:
	var item := VBoxContainer.new()
	item.name = "Acceso flotante · " + destination_id
	item.alignment = BoxContainer.ALIGNMENT_CENTER
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.add_theme_constant_override("separation", 0)
	_side_rail_items.add_child(item)
	var button := Button.new()
	button.name = "Botón flotante · " + destination_id
	button.tooltip_text = label_text
	button.set_meta("rail_destination", destination_id)
	button.custom_minimum_size = Vector2(50, 50)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.size_flags_vertical = Control.SIZE_FILL
	button.focus_mode = Control.FOCUS_NONE
	var icon_center := CenterContainer.new()
	icon_center.name = "IconCenter"
	icon_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.custom_minimum_size = Vector2(21, 21) * float(HUD_SKIN.icon_scale)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = _destination_icon(destination_id, icon_path)
	icon.modulate = HUD_SKIN.accent_color
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_center.add_child(icon)
	button.add_child(icon_center)
	_style_floating_rail_button(button, false)
	button.pressed.connect(_on_destination_pressed.bind(destination_id))
	button.button_down.connect(_play_button_sound.bind(button))
	item.add_child(button)
	var caption := Label.new()
	caption.name = "Caption"
	caption.text = label_text
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.clip_text = true
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_theme_color_override("font_color", HUD_SKIN.text_color)
	caption.add_theme_font_size_override("font_size", roundi(8.0 * float(HUD_SKIN.font_scale)))
	item.add_child(caption)
	_side_rail_buttons.append(button)
	_side_rail_captions.append(caption)
	if destination_id == "season":
		_season_caption = caption
	if destination_id in ["reports"]:
		_attach_unread_badge(button, destination_id)
	return button

func _style_floating_rail_button(button: Button, active: bool) -> void:
	var normal := _floating_button_style(false)
	var hover := _floating_button_style(true)
	var current := hover if active else normal
	button.add_theme_stylebox_override("normal", current)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_stylebox_override("focus", hover)
	var icon := button.get_node_or_null("IconCenter/Icon") as TextureRect
	if is_instance_valid(icon):
		icon.modulate = HUD_SKIN.accent_color

func _floating_button_style(active: bool) -> StyleBox:
	var texture: Texture2D = HUD_SKIN.floating_button_active_frame if active else HUD_SKIN.floating_button_frame
	if texture != null:
		var textured := StyleBoxTexture.new()
		textured.texture = texture
		textured.draw_center = true
		textured.texture_margin_left = HUD_SKIN.nine_slice_margin
		textured.texture_margin_right = HUD_SKIN.nine_slice_margin
		textured.texture_margin_top = HUD_SKIN.nine_slice_margin
		textured.texture_margin_bottom = HUD_SKIN.nine_slice_margin
		textured.set_content_margin_all(0.0)
		return textured
	var flat := StyleBoxFlat.new()
	flat.bg_color = HUD_SKIN.navigation_active_color if active else HUD_SKIN.navigation_idle_color
	flat.border_color = HUD_SKIN.navigation_active_border_color if active else HUD_SKIN.navigation_idle_border_color
	flat.set_border_width_all(2 if active else 1)
	flat.set_corner_radius_all(roundi(HUD_SKIN.corner_radius))
	flat.shadow_color = Color(0.0, 0.0, 0.0, 0.48)
	flat.shadow_size = 7
	flat.shadow_offset = Vector2(0.0, 3.0)
	flat.set_content_margin_all(0.0)
	return flat

func _destination_items() -> Array:
	return [
		{"id": "city", "label": "Ciudad", "icon": "res://assets/ui/etheria/icons/game-icons/delapouite/house.svg"},
		{"id": "mail", "label": "Correo", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/envelope.svg"},
		{"id": "operations", "label": "Operaciones", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/crossed-swords.svg"},
		{"id": "activity", "label": "Marchas activas", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/crossed-swords.svg"},
		{"id": "center", "label": "Centrar vista", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/compass.svg"},
		{"id": "reports", "label": "Informes", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/scroll-unfurled.svg"},
		{"id": "alerts", "label": "Alertas", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/ringing-bell.svg"},
		{"id": "research", "label": "Investigación", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/open-book.svg"},
		{"id": "chat", "label": "Chat", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/conversation.svg"},
		{"id": "alliance", "label": "Alianzas", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/eagle-emblem.svg"},
		{"id": "market", "label": "Mercado", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/scales.svg"},
		{"id": "daily", "label": "Diarias", "icon": "res://assets/ui/etheria/icons/game-icons/delapouite/calendar.svg"},
		{"id": "achievements", "label": "Logros", "icon": "res://assets/ui/etheria/icons/game-icons/skoll/achievement.svg"},
		{"id": "feed", "label": "Actividad", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/scroll-unfurled.svg"},
		{"id": "ranking", "label": "Ranking", "icon": "res://assets/ui/etheria/icons/game-icons/delapouite/trophy-cup.svg"},
		{"id": "events", "label": "Eventos", "icon": "res://assets/ui/etheria/icons/game-icons/delapouite/calendar.svg"},
		{"id": "wonder", "label": "Maravilla", "icon": "res://assets/ui/etheria/icons/game-icons/delapouite/church.svg"},
		{"id": "tutorial", "label": "Tutorial", "icon": "res://assets/ui/etheria/icons/game-icons/lorc/open-book.svg"},
		{"id": "quests", "label": "Misiones", "icon": "res://assets/ui/etheria/icons/game-icons/delapouite/checklist.svg"},
		{"id": "settings", "label": "Ajustes", "icon": "res://assets/ui/etheria/icons/kenney/gear.png"},
		{"id": "logout", "label": "Salir", "icon": "res://assets/ui/etheria/icons/kenney/exit.png"}
	]

func _add_more_group(parent: VBoxContainer, title: String, ids: Array, items_by_id: Dictionary) -> void:
	var heading := Label.new()
	heading.text = title
	heading.add_theme_color_override("font_color", UI_THEME.MUTED)
	heading.add_theme_font_size_override("font_size", roundi(10.0 * float(HUD_SKIN.font_scale)))
	parent.add_child(heading)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	parent.add_child(grid)
	_more_grids.append(grid)
	for destination_id in ids:
		if items_by_id.has(destination_id):
			grid.add_child(_destination_button(items_by_id[destination_id], false))

func _destination_button(item: Dictionary, primary: bool) -> Button:
	var destination_id := str(item.get("id", ""))
	var label_text := str(item.get("label", destination_id.capitalize()))
	var button := HUD_ICON_BUTTON_SCENE.instantiate() as Button
	button.name = "HUD · " + destination_id
	button.tooltip_text = label_text
	button.set_meta("hud_primary", primary)
	button.custom_minimum_size = Vector2(62, 50) if primary else Vector2(66, 51)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var icon_size := roundi((23.0 if primary else 21.0) * float(HUD_SKIN.icon_scale))
	button.call("configure", label_text, _destination_icon(destination_id, str(item.get("icon", ""))), icon_size, HUD_SKIN.accent_color if primary else HUD_SKIN.text_color, true)
	_apply_button_style(button, false)
	button.pressed.connect(_on_destination_pressed.bind(destination_id))
	button.button_down.connect(_play_button_sound.bind(button))
	if destination_id in ["mail", "reports", "alerts", "chat", "more"]:
		_attach_unread_badge(button, destination_id)
	return button

func _attach_unread_badge(button: Button, destination_id: String) -> void:
	var badge := PanelContainer.new()
	badge.name = "No leídos · " + destination_id
	badge.visible = false
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.z_index = 5
	badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	badge.offset_left = -29.0
	badge.offset_right = -2.0
	badge.offset_top = 1.0
	badge.offset_bottom = 23.0
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = Color("#a83b32")
	badge_style.border_color = Color("#f0bf72")
	badge_style.set_border_width_all(1)
	badge_style.set_corner_radius_all(9)
	badge_style.content_margin_left = 5.0
	badge_style.content_margin_right = 5.0
	badge_style.content_margin_top = 1.0
	badge_style.content_margin_bottom = 1.0
	badge.add_theme_stylebox_override("panel", badge_style)
	var count_label := Label.new()
	count_label.name = "Count"
	count_label.text = "0"
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count_label.add_theme_font_size_override("font_size", roundi(10.0 * float(HUD_SKIN.font_scale)))
	count_label.add_theme_color_override("font_color", Color("#fff2d7"))
	count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(count_label)
	button.add_child(badge)
	_unread_badges[destination_id] = badge

func _icon_button(destination_id: String, label_text: String, icon_path: String) -> Button:
	var button := HUD_ICON_BUTTON_SCENE.instantiate() as Button
	button.name = "HUD · " + destination_id
	button.tooltip_text = label_text
	button.custom_minimum_size = Vector2(48, 48)
	button.set_meta("hud_primary", false)
	button.call("configure", "", icon_path, 21, Color("#f2d595"), false)
	_apply_button_style(button, false)
	button.pressed.connect(_on_destination_pressed.bind(destination_id))
	button.button_down.connect(_play_button_sound.bind(button))
	return button

func _on_destination_pressed(destination_id: String) -> void:
	if destination_id == "season":
		_toggle_season_effects()
		return
	if destination_id == "more":
		toggle_more()
		return
	if destination_id == "activity":
		toggle_activity()
		return
	if destination_id == "center":
		camera_recenter_requested.emit()
		return
	if is_instance_valid(_more_panel):
		_more_panel.hide()
	if is_instance_valid(_more_button):
		_apply_button_style(_more_button, false)
	if is_instance_valid(_activity_panel):
		_activity_panel.hide()
	_set_season_effects_open(false)
	if is_instance_valid(_activity_button):
		_apply_button_style(_activity_button, false)
	_sync_activity_clock()
	destination_requested.emit(destination_id)

func _panel(panel_name: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = panel_name
	var style: StyleBox = UI_THEME.panel_style("hud")
	if panel_name == "Barra superior":
		style = HUD_SKIN.panel_style("topnav")
	elif panel_name == "Progreso de colas":
		style = HUD_SKIN.panel_style("queue")
	elif panel_name == "Navegación principal":
		style = HUD_SKIN.panel_style("bottomnav")
	elif panel_name == "Recursos":
		style = HUD_SKIN.panel_style("resource")
	elif panel_name == "Accesos rápidos del reino":
		style = HUD_SKIN.panel_style("rail")
	elif panel_name in ["Más destinos", "Centro de actividad", "Efectos de estación"]:
		style = HUD_SKIN.panel_style("popup")
	if panel_name == "Accesos rápidos del reino" and HUD_SKIN.side_rail_frame == null and not HUD_SKIN.side_rail_background_enabled:
		var rail_style := style as StyleBoxFlat
		if rail_style != null:
			rail_style.bg_color = Color.TRANSPARENT
			rail_style.border_color = Color.TRANSPARENT
			rail_style.set_border_width_all(0)
			rail_style.shadow_size = 0
			rail_style.set_content_margin_all(0)
	elif panel_name in ["Más destinos", "Centro de actividad", "Efectos de estación"]:
		var popup_style := style as StyleBoxFlat
		if popup_style != null:
			popup_style.bg_color = Color(HUD_SKIN.popup_color.r, HUD_SKIN.popup_color.g, HUD_SKIN.popup_color.b, HUD_SKIN.popup_opacity)
			popup_style.border_color = HUD_SKIN.frame_border_color
	elif panel_name == "Navegación principal":
		var navigation_panel_style := style as StyleBoxFlat
		if navigation_panel_style != null:
			navigation_panel_style.bg_color = Color(HUD_SKIN.bottomnav_color.r, HUD_SKIN.bottomnav_color.g, HUD_SKIN.bottomnav_color.b, HUD_SKIN.bottomnav_opacity)
			navigation_panel_style.border_color = HUD_SKIN.frame_border_color
	panel.add_theme_stylebox_override("panel", style)
	return panel

func _margin(panel: Control, horizontal: int, vertical: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", horizontal)
	margin.add_theme_constant_override("margin_right", horizontal)
	margin.add_theme_constant_override("margin_top", vertical)
	margin.add_theme_constant_override("margin_bottom", vertical)
	panel.add_child(margin)
	return margin

func _image(texture: Texture2D, minimum_size: Vector2) -> TextureRect:
	var image := TextureRect.new()
	image.custom_minimum_size = minimum_size
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.texture = texture
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return image

func _skin_icon(property_name: String, fallback_path: String) -> Texture2D:
	if property_name.is_empty():
		return load(fallback_path) as Texture2D if ResourceLoader.exists(fallback_path) else null
	var selected: Variant = HUD_SKIN.get(property_name)
	if selected is Texture2D:
		return selected
	return load(fallback_path) as Texture2D if ResourceLoader.exists(fallback_path) else null

func _destination_icon(destination_id: String, fallback_path: String) -> Texture2D:
	var properties := {
		"village": "icon_nav_village", "city": "icon_nav_village",
		"map": "icon_nav_map", "alliance": "icon_nav_alliance",
		"mail": "icon_nav_mail", "more": "icon_nav_more",
		"season": "icon_rail_season", "events": "icon_rail_events",
		"quests": "icon_rail_quests", "ranking": "icon_rail_ranking",
		"reports": "icon_rail_reports", "activity": "icon_action_marches",
		"operations": "icon_action_marches", "alerts": "icon_action_alerts",
		"notification_bell": "icon_action_alerts", "center": "icon_action_center",
		"research": "icon_more_research", "chat": "icon_more_chat", "daily": "icon_more_daily",
		"missions": "icon_rail_quests", "troops": "icon_action_marches", "messages": "icon_nav_mail",
		"market": "icon_more_market", "achievements": "icon_more_achievements",
		"feed": "icon_more_feed", "wonder": "icon_more_wonder",
		"tutorial": "icon_more_tutorial", "settings": "icon_more_settings",
		"logout": "icon_more_logout"
	}
	return _skin_icon(str(properties.get(destination_id, "")), fallback_path)

func _apply_button_style(button: Button, active: bool) -> void:
	button.set_meta("hud_active", active)
	var primary := bool(button.get_meta("hud_primary", false))
	var normal := HUD_SKIN.navigation_style(false) if primary else UI_THEME.button_style(false)
	var highlighted := HUD_SKIN.navigation_style(true) if primary else UI_THEME.button_style(true)
	button.add_theme_stylebox_override("normal", highlighted if active else normal)
	button.add_theme_stylebox_override("hover", highlighted)
	button.add_theme_stylebox_override("pressed", highlighted)
	button.add_theme_stylebox_override("focus", highlighted)
	button.add_theme_color_override("font_color", HUD_SKIN.text_color)
	button.add_theme_color_override("font_hover_color", HUD_SKIN.accent_color)
	button.add_theme_color_override("font_pressed_color", HUD_SKIN.text_color)
	var icon := button.get_node_or_null("Content/Icon") as TextureRect
	if icon != null:
		icon.modulate = HUD_SKIN.accent_color if active else HUD_SKIN.text_color
	var caption := button.get_node_or_null("Content/Caption") as Label
	if caption != null:
		caption.add_theme_color_override("font_color", HUD_SKIN.accent_color if active else HUD_SKIN.text_color)

func _play_button_sound(button: Button) -> void:
	var audio_manager := get_node_or_null("/root/EtheriaAudio")
	if is_instance_valid(audio_manager) and audio_manager.has_method("play_effect"):
		audio_manager.call("play_effect", "click", self)

func layout_hud(safe_area_override: Vector4 = Vector4(-1.0, -1.0, -1.0, -1.0)) -> void:
	if not is_instance_valid(_identity_panel) or size.x < 1.0 or size.y < 1.0:
		return
	var width := size.x
	var height := size.y
	# Explicit insets keep notch/navigation-bar layouts deterministic in smoke tests.
	var safe := DISPLAY_SAFE_AREA.insets_for(self) if safe_area_override.x < 0.0 else safe_area_override
	var safe_width := maxf(1.0, width - safe.x - safe.z)
	var safe_height := maxf(1.0, height - safe.y - safe.w)
	var narrow := safe_width < 560.0
	var compact := safe_width < 900.0
	var hud_scale := clampf(float(HUD_SKIN.ui_scale), 0.75, 1.35)
	var edge := (8.0 if compact else 12.0) * hud_scale
	var nav_height := float(HUD_SKIN.bottomnav_height) * hud_scale
	_nav_panel.custom_minimum_size.x = 1.0
	var top_y := safe.y + edge
	# Native desktop safe-area APIs can return the monitor work area (excluding
	# the taskbar), not the actual game window. Use bottom insets only where
	# gesture bars/notches exist; desktop navigation sits on the window edge.
	var nav_bottom_inset := safe.w if OS.has_feature("web") or OS.get_name() in ["Android", "iOS"] or safe_area_override.x >= 0.0 else 0.0
	var nav_top := height - nav_bottom_inset - nav_height
	var available_width := maxf(1.0, safe_width - edge * 2.0)
	var nav_width_target := available_width
	var topnav_height := float(HUD_SKIN.topnav_height) * hud_scale
	_topnav_panel.position = Vector2(safe.x + edge, top_y)
	_topnav_panel.size = Vector2(available_width, topnav_height)
	var inner_width := maxf(1.0, available_width - 10.0)
	var inner_height := maxf(1.0, topnav_height - 8.0)
	if is_instance_valid(_player_crest):
		_player_crest.custom_minimum_size = Vector2(50.0, 72.0) if narrow else Vector2(54.0, 72.0)
	if is_instance_valid(_identity_margin):
		var identity_side_margin := 2 if narrow else 8
		_identity_margin.add_theme_constant_override("margin_left", identity_side_margin)
		_identity_margin.add_theme_constant_override("margin_right", identity_side_margin)
	if narrow:
		# Keep the heraldry and city name readable while reserving equal space for all five resources.
		var identity_width := clampf(inner_width * 0.33, 116.0, 144.0)
		_identity_panel.position = Vector2.ZERO
		_identity_panel.size = Vector2(identity_width, inner_height)
		_resource_panel.position = Vector2(identity_width + 5.0, 0.0)
		_resource_panel.size = Vector2(maxf(1.0, inner_width - identity_width - 5.0), inner_height)
	else:
		# One top bar: city/player identity left and resources right.
		var identity_width := clampf(inner_width * 0.29, 188.0, 292.0)
		_identity_panel.position = Vector2.ZERO
		_identity_panel.size = Vector2(identity_width, inner_height)
		_resource_panel.position = Vector2(identity_width + 8.0, 0.0)
		_resource_panel.size = Vector2(maxf(1.0, inner_width - identity_width - 8.0), inner_height)
	var secondary_y := top_y + topnav_height + 4.0
	var status_width := available_width
	_world_status_panel.position = Vector2(safe.x + edge, secondary_y)
	var queue_height := float(HUD_SKIN.queue_height) * hud_scale
	_world_status_panel.size = Vector2(status_width, queue_height)
	_notice.position = Vector2(safe.x + edge, secondary_y + queue_height + 4.0)
	_notice.size = Vector2(available_width, 24.0)
	_nav_panel.position = Vector2(safe.x + edge, nav_top)
	_nav_panel.size = Vector2(available_width, nav_height)
	if is_instance_valid(_side_rail_panel):
		var rail_top_guard := maxf(top_y + topnav_height + 8.0, _world_status_panel.position.y + _world_status_panel.size.y - 2.0)
		var rail_bottom_guard := nav_top - 8.0
		var rail_available_height := maxf(1.0, rail_bottom_guard - rail_top_guard)
		var rail_height := minf(334.0, rail_available_height)
		var rail_width := 72.0 if narrow else 80.0
		var desired_center := safe.y + safe_height * 0.35
		var center_min := rail_top_guard + rail_height * 0.5
		var center_max := maxf(center_min, rail_bottom_guard - rail_height * 0.5)
		var rail_center := clampf(desired_center, center_min, center_max)
		_side_rail_panel.position = Vector2(safe.x + edge, rail_center - rail_height * 0.5)
		_side_rail_panel.size = Vector2(rail_width, rail_height)
		var rail_button_size := 46.0 if narrow else 50.0
		for button_index in range(_side_rail_buttons.size()):
			var button := _side_rail_buttons[button_index]
			if not is_instance_valid(button):
				continue
			button.custom_minimum_size = Vector2.ONE * rail_button_size
			var rail_icon := button.get_node_or_null("IconCenter/Icon") as TextureRect
			if is_instance_valid(rail_icon):
				rail_icon.custom_minimum_size = Vector2.ONE * (19.0 if narrow else 21.0)
			var rail_caption := _side_rail_captions[button_index] if button_index < _side_rail_captions.size() else null
			if is_instance_valid(rail_caption):
				rail_caption.visible = true
				rail_caption.custom_minimum_size.x = rail_width - 10.0
				rail_caption.add_theme_font_size_override("font_size", roundi(float(8 if narrow else 9) * float(HUD_SKIN.font_scale)))
	if is_instance_valid(_season_panel):
		var rail_width_for_popup := 72.0 if narrow else 80.0
		var popup_width := minf(340.0, maxf(1.0, safe_width - rail_width_for_popup - edge * 3.0))
		var popup_top_guard := maxf(top_y + topnav_height + 8.0, _world_status_panel.position.y + _world_status_panel.size.y + 8.0)
		var popup_bottom_guard := nav_top - 8.0
		var popup_height := minf(288.0, maxf(1.0, popup_bottom_guard - popup_top_guard))
		var popup_x := safe.x + edge * 2.0 + rail_width_for_popup
		var safe_right := width - safe.z - edge
		if popup_x + popup_width > safe_right:
			popup_x = maxf(safe.x + edge, safe_right - popup_width)
		var popup_y := _side_rail_panel.position.y if is_instance_valid(_side_rail_panel) else popup_top_guard
		popup_y = clampf(popup_y, popup_top_guard, maxf(popup_top_guard, popup_bottom_guard - popup_height))
		_season_panel.position = Vector2(popup_x, popup_y)
		_season_panel.size = Vector2(popup_width, popup_height)
	if is_instance_valid(_more_panel):
		var top_guard := _world_status_panel.position.y + _world_status_panel.size.y + 8.0
		var more_bottom := nav_top - 8.0
		var max_more_height := minf(minf(height * 0.60, 465.0), maxf(96.0, more_bottom - top_guard))
		var more_width := minf(safe_width - 16.0, 520.0)
		_more_panel.size = Vector2(maxf(1.0, more_width), max_more_height)
		_more_panel.position = Vector2(safe.x + (safe_width - more_width) * 0.5, maxf(top_guard, more_bottom - max_more_height))
		for grid in _more_grids:
			if is_instance_valid(grid):
				grid.columns = 2 if safe_width < 520.0 else 3 if safe_width < 760.0 else 4
	if is_instance_valid(_activity_panel):
		var activity_width := minf(safe_width - 16.0, 380.0)
		var activity_top := _world_status_panel.position.y + _world_status_panel.size.y + 8.0
		var activity_bottom := _nav_panel.position.y - 10.0
		var activity_height := clampf(minf(300.0, activity_bottom - activity_top), 116.0, 300.0)
		_activity_panel.size = Vector2(maxf(1.0, activity_width), activity_height)
		_activity_panel.position = Vector2(safe.x + safe_width - activity_width - 8.0, maxf(activity_top, activity_bottom - activity_height))
	if is_instance_valid(_resource_row):
		_resource_row.add_theme_constant_override("separation", 2 if compact and safe_width < 360.0 else 3 if compact else 8)
		var resource_gap := 2.0 if compact and safe_width < 360.0 else 3.0 if compact else 8.0
		if is_instance_valid(_resource_margin):
			var resource_margin_x := 1 if compact else 5
			_resource_margin.add_theme_constant_override("margin_left", resource_margin_x)
			_resource_margin.add_theme_constant_override("margin_right", resource_margin_x)
		var resource_inner_width := maxf(1.0, _resource_panel.size.x - 10.0)
		var resource_chip_width := maxf(32.0, (resource_inner_width - resource_gap * 4.0) / 5.0)
		resource_chip_width = minf(resource_chip_width, 148.0)
		var amount_font_size := roundi(float(9 if compact and safe_width < 400.0 else 10 if compact else 13) * float(HUD_SKIN.font_scale))
		var resource_icon_size := 13.0 if compact and resource_chip_width < 60.0 else 16.0 if compact else 18.0
		var short_resource_names := ["Oro", "Mad.", "Pied.", "Alim.", "Gemas"]
		for index in range(5):
			var chip := _resource_row.get_child(index) as PanelContainer
			if chip is PanelContainer:
				chip.custom_minimum_size.x = resource_chip_width if compact else maxf(58.0, resource_chip_width)
				var chip_margin := chip.get_node_or_null("Margin") as MarginContainer
				if chip_margin != null:
					var horizontal_margin := 0 if resource_chip_width < 55.0 else 2 if compact else 3
					chip_margin.add_theme_constant_override("margin_left", horizontal_margin)
					chip_margin.add_theme_constant_override("margin_right", horizontal_margin)
				var chip_content := chip.get_node_or_null("Margin/Content") as HBoxContainer
				if chip_content != null:
					chip_content.add_theme_constant_override("separation", 0 if resource_chip_width < 55.0 else 2 if compact else 3)
				var amount := _resource_labels[index] if index < _resource_labels.size() else null
				if is_instance_valid(amount):
					amount.add_theme_font_size_override("font_size", amount_font_size)
				var title := chip.get_node_or_null("Margin/Content/Values/Title") as Label
				if title != null:
					title.visible = resource_chip_width >= 82.0
					if compact and safe_width < 400.0 and index < short_resource_names.size():
						title.text = short_resource_names[index]
					else:
						title.text = ["Oro", "Madera", "Piedra", "Alimento", "Gemas"][index]
						title.add_theme_font_size_override("font_size", roundi(float(7 if compact and safe_width < 400.0 else 8 if compact else 9) * float(HUD_SKIN.font_scale)))
				var icon := chip.get_node_or_null("Margin/Content/Icon") as TextureRect
				if icon != null:
					icon.custom_minimum_size = Vector2.ONE * resource_icon_size
					icon.visible = resource_chip_width >= 62.0
			if index < _resource_rate_labels.size():
				var rate_label := _resource_rate_labels[index]
				rate_label.visible = true
				rate_label.add_theme_font_size_override("font_size", roundi(float(7 if compact and safe_width < 400.0 else 8 if compact else 10) * float(HUD_SKIN.font_scale)))
	var nav_margin := _nav_panel.get_child(0) as MarginContainer
	var nav_row := nav_margin.get_child(0) as HBoxContainer if nav_margin != null and nav_margin.get_child_count() > 0 else null
	if nav_row != null:
		var nav_position := _nav_panel.position
		# Read the intended rectangle from the safe viewport, not the current
		# minimum-expanded size (which can otherwise feed back into button widths).
		var nav_size := Vector2(nav_width_target, nav_height)
		var nav_inner_width := maxf(1.0, nav_size.x - 14.0)
		var button_count := maxi(1, nav_row.get_child_count())
		var button_width := maxf(36.0, (nav_inner_width - 4.0 * float(button_count - 1)) / float(button_count))
		for button_variant in nav_row.get_children():
			var button := button_variant as Button
			button.custom_minimum_size = Vector2(button_width, nav_height - 10.0)
			var button_stack := button.get_child(0) as VBoxContainer if button.get_child_count() > 0 else null
			if button_stack != null and button_stack.get_child_count() >= 2:
				var nav_icon := button_stack.get_child(0) as TextureRect
				var nav_title := button_stack.get_child(1) as Label
				var narrow_phone := safe_width < 400.0
				var compact_phone := safe_width < 520.0
				var normal_style := HUD_SKIN.navigation_style(false)
				var active_style := HUD_SKIN.navigation_style(true)
				button.add_theme_stylebox_override("normal", active_style if bool(button.get_meta("hud_active", false)) else normal_style)
				button.add_theme_stylebox_override("hover", active_style)
				button.add_theme_stylebox_override("pressed", active_style)
				button.add_theme_stylebox_override("focus", active_style)
				if nav_icon != null:
					nav_icon.custom_minimum_size = Vector2.ONE * (18.0 if narrow_phone else 20.0 if compact_phone else 24.0)
				if nav_title != null:
					# At 360px the five primary destinations cannot keep readable
					# labels and 44px targets inside the safe area. Icons remain tappable;
					# each button still exposes its full tooltip/accessibility label.
					nav_title.visible = safe_width >= 340.0
					nav_title.add_theme_font_size_override("font_size", roundi(float(9 if narrow_phone else 10 if compact_phone else 12) * float(HUD_SKIN.font_scale)))
					if HUD_SKIN.heading_font_override != null:
						nav_title.add_theme_font_override("font", HUD_SKIN.heading_font_override)
		nav_row.update_minimum_size()
		nav_margin.update_minimum_size()
		_nav_panel.update_minimum_size()
		_nav_panel.position = nav_position
		_nav_panel.size = nav_size


func get_camera_safe_frame() -> Vector2:
	var safe := DISPLAY_SAFE_AREA.insets_for(self)
	var safe_width := maxf(1.0, size.x - safe.x - safe.z)
	var narrow := safe_width < 560.0
	return Vector2(safe.y + (178.0 if narrow else 116.0), safe.w + 82.0)

func _format_number(value: Variant) -> String:
	var amount := int(value) if value is int or value is float else 0
	var magnitude := absf(float(amount))
	if magnitude < 1000.0:
		return str(amount)
	var divisor := 1000.0
	var suffix := "K"
	if magnitude >= 1000000.0:
		divisor = 1000000.0
		suffix = "M"
	var compact := String.num(float(amount) / divisor, 1)
	if compact.ends_with(".0"):
		compact = compact.trim_suffix(".0")
	return compact + suffix
