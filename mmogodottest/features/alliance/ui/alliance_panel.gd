extends PanelContainer

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")

signal closed
signal create_requested(payload: Dictionary)
signal join_requested(alliance_id: String)
signal update_requested(payload: Dictionary)
signal leave_requested
signal disband_requested
signal kick_requested(member_id: String)
signal role_requested(member_id: String, role: String)
signal transfer_requested(member_id: String)
signal peace_requested(payload: Dictionary)
signal break_treaty_requested(treaty_id: String)
signal contribute_requested(objective_id: String, payload: Dictionary)

const RESOURCES := ["gold", "wood", "stone", "food", "gems"]
const RESOURCE_NAMES := {"gold": "Oro", "wood": "Madera", "stone": "Piedra", "food": "Alimento", "gems": "Gemas"}
const ROLE_NAMES := {"LEADER": "Líder", "OFFICER": "Oficial", "DIPLOMAT": "Diplomático", "MEMBER": "Miembro"}
const HERALDRY_FIELDS := {
	"shape": ["heater", "round", "kite", "banner"],
	"pattern": ["solid", "diagonal", "perPale", "perFess", "quartered", "chevron"],
	"symbol": ["wolf", "eagle", "dragon", "castle", "sword", "crown", "axe", "tree", "star"],
}

var _snapshot: Dictionary = {}
var _dashboard: Dictionary = {}
var _world_id := ""
var _city_id := ""
var _clock_offset_seconds := 0.0
var _status: Label
var _content: VBoxContainer
var _scroll: ScrollContainer
var _name_input: LineEdit
var _tag_input: LineEdit
var _public_intro_input: TextEdit
var _forum_input: TextEdit
var _peace_target: OptionButton
var _peace_hours: SpinBox
var _contribution_amounts: Dictionary = {}
var _heraldry_pickers: Dictionary = {}
var _heraldry_colors: Dictionary = {}
var _heraldry_summary: Label

func configure(snapshot: Dictionary, world_id: String, clock_offset_seconds: float) -> void:
	_snapshot = snapshot.duplicate(true)
	_world_id = world_id
	_clock_offset_seconds = clock_offset_seconds
	var city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	_city_id = str(city.get("id", ""))
	_build_ui()

func set_dashboard(data: Dictionary) -> void:
	_dashboard = data.duplicate(true)
	_render_dashboard()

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
	title.text = "ALIANZAS Y DIPLOMACIA"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close_button := Button.new()
	close_button.text = "Cerrar"
	close_button.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close_button)
	_status = Label.new()
	_status.text = "Cargando estado de alianza…"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	root.add_child(_status)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(_scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 10)
	_scroll.add_child(_content)

func _render_dashboard() -> void:
	if not is_instance_valid(_content): return
	for child in _content.get_children(): child.queue_free()
	_name_input = null
	_tag_input = null
	_public_intro_input = null
	_forum_input = null
	_peace_target = null
	_contribution_amounts.clear()
	var gate: Dictionary = _dashboard.get("gate", {}) if _dashboard.get("gate", {}) is Dictionary else {}
	if not bool(gate.get("allowed", false)):
		var reason := str(gate.get("reason", "Necesitás un Centro de Alianzas de nivel 5."))
		_content.add_child(_section_message("CENTRO DE ALIANZAS", reason + " La disponibilidad la determina el servidor para esta ciudad y mundo."))
		_status.text = "Algunas funciones de alianza todavía no están habilitadas para esta ciudad."
		return
	var membership: Variant = _dashboard.get("membership")
	if not membership is Dictionary:
		_status.text = "Mundo %s · no pertenecés a una alianza." % _world_id
		_render_create_and_join()
		return
	var alliance: Dictionary = membership.get("alliance", {}) if membership.get("alliance", {}) is Dictionary else {}
	var role := str(membership.get("role", "MEMBER"))
	_status.text = "Mundo %s · %s" % [_world_id, ROLE_NAMES.get(role, role)]
	_render_identity(alliance, role)
	if role == "LEADER" or role == "OFFICER": _render_alliance_editor(alliance)
	_render_members(membership, role)
	_render_diplomacy(membership, role)
	_render_objectives()
	_render_effects()
	_render_history()
	_render_membership_actions(role)

func _render_create_and_join() -> void:
	var create_section := _section("FUNDAR ALIANZA")
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "Nombre (2–32 caracteres)"
	_name_input.max_length = 32
	create_section.add_child(_name_input)
	_tag_input = LineEdit.new()
	_tag_input.placeholder_text = "Etiqueta (2–6 caracteres)"
	_tag_input.max_length = 6
	create_section.add_child(_tag_input)
	var create_button := Button.new()
	create_button.text = "Crear alianza"
	create_button.pressed.connect(_submit_create)
	create_section.add_child(create_button)
	var alliances: Array = _dashboard.get("alliances", []) if _dashboard.get("alliances", []) is Array else []
	var join_section := _section("ALIANZAS DE ESTE MUNDO")
	var count := 0
	for alliance_variant in alliances:
		if not alliance_variant is Dictionary: continue
		var alliance: Dictionary = alliance_variant
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		join_section.add_child(row)
		var emblem := TextureRect.new()
		emblem.custom_minimum_size = Vector2(34, 34)
		emblem.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var shield_path := "res://assets/ui/etheria/icons/game-icons/delapouite/templar-shield.svg"
		if ResourceLoader.exists(shield_path): emblem.texture = load(shield_path) as Texture2D
		row.add_child(emblem)
		var identity := Label.new()
		identity.text = "[%s] %s · honor %s" % [str(alliance.get("tag", "—")), str(alliance.get("name", "Alianza")), _format_number(alliance.get("honorScore", 100))]
		identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		identity.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		identity.add_theme_color_override("font_color", Color("#e8ddc6"))
		row.add_child(identity)
		var join_button := Button.new()
		join_button.text = "Unirse"
		join_button.pressed.connect(func() -> void: join_requested.emit(str(alliance.get("id", ""))))
		row.add_child(join_button)
		count += 1
	if count == 0: join_section.add_child(_muted("Todavía no hay alianzas en este mundo."))

func _render_identity(alliance: Dictionary, role: String) -> void:
	var section := _section("TU ALIANZA")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	section.add_child(row)
	var emblem := TextureRect.new()
	emblem.custom_minimum_size = Vector2(48, 48)
	emblem.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var shield_path := "res://assets/ui/etheria/icons/game-icons/delapouite/templar-shield.svg"
	if ResourceLoader.exists(shield_path): emblem.texture = load(shield_path) as Texture2D
	row.add_child(emblem)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(details)
	var title := Label.new()
	title.text = "[%s] %s" % [str(alliance.get("tag", "—")), str(alliance.get("name", "Alianza"))]
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 20)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(title)
	var summary := Label.new()
	summary.text = "Rol %s · Honor %s · Tratados rotos %s" % [ROLE_NAMES.get(role, role), _format_number(alliance.get("honorScore", 100)), _format_number(alliance.get("treatiesBroken", 0))]
	summary.add_theme_color_override("font_color", Color("#bcb5a7"))
	details.add_child(summary)
	var presentation := str(alliance.get("publicIntro", "")).strip_edges()
	if not presentation.is_empty(): section.add_child(_muted(presentation))
	var heraldry: Variant = alliance.get("heraldry")
	if heraldry is Dictionary:
		section.add_child(_muted("Estandarte · %s · %s · %s · %s" % [str(heraldry.get("shape", "heater")), str(heraldry.get("pattern", "solid")), str(heraldry.get("symbol", "shield")), str(heraldry.get("primaryColor", "#24472e"))]))

func _render_alliance_editor(alliance: Dictionary) -> void:
	var section := _section("PRESENTACIÓN Y FORO")
	_public_intro_input = TextEdit.new()
	_public_intro_input.placeholder_text = "Presentación pública (máximo 600 caracteres)"
	_public_intro_input.custom_minimum_size.y = 62
	_public_intro_input.text = str(alliance.get("publicIntro", ""))
	section.add_child(_public_intro_input)
	_forum_input = TextEdit.new()
	_forum_input.placeholder_text = "Mensaje del foro de alianza (máximo 2400 caracteres)"
	_forum_input.custom_minimum_size.y = 90
	_forum_input.text = str(alliance.get("forumText", ""))
	section.add_child(_forum_input)
	var save := Button.new()
	save.text = "Guardar presentación"
	save.pressed.connect(_submit_update)
	section.add_child(save)
	section.add_child(_heading("ESTANDARTE DE LA ALIANZA"))
	var saved_heraldry: Dictionary = alliance.get("heraldry", {}) if alliance.get("heraldry", {}) is Dictionary else {}
	var defaults := {"shape": "heater", "pattern": "solid", "symbol": "wolf", "primaryColor": "#24472e", "secondaryColor": "#be9a42"}
	for key in defaults: defaults[key] = str(saved_heraldry.get(key, defaults[key]))
	_heraldry_pickers.clear()
	_heraldry_colors.clear()
	for field in ["shape", "pattern", "symbol"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		section.add_child(row)
		var label := _muted({"shape": "Forma", "pattern": "Patrón", "symbol": "Símbolo"}[field])
		label.custom_minimum_size.x = 84
		row.add_child(label)
		var picker := OptionButton.new()
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for choice in HERALDRY_FIELDS[field]:
			picker.add_item(str(choice).replace("per", "por ").replace("Fess", "faja").replace("Pale", "palo").capitalize())
			picker.set_item_metadata(picker.item_count - 1, choice)
			if choice == defaults[field]: picker.select(picker.item_count - 1)
		row.add_child(picker)
		_heraldry_pickers[field] = picker
	var colors_row := HBoxContainer.new()
	colors_row.add_theme_constant_override("separation", 8)
	section.add_child(colors_row)
	for field in ["primaryColor", "secondaryColor"]:
		var picker := ColorPickerButton.new()
		picker.text = "Color principal" if field == "primaryColor" else "Color secundario"
		picker.color = Color.from_string(defaults[field], Color.WHITE)
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		colors_row.add_child(picker)
		_heraldry_colors[field] = picker
		picker.color_changed.connect(_refresh_heraldry_summary)
	_heraldry_summary = _muted("")
	section.add_child(_heraldry_summary)
	_refresh_heraldry_summary()
	var save_heraldry := Button.new()
	save_heraldry.text = "Guardar estandarte"
	save_heraldry.pressed.connect(_submit_heraldry)
	section.add_child(save_heraldry)

func _render_members(membership: Dictionary, role: String) -> void:
	var section := _section("MIEMBROS")
	var members: Array = _dashboard.get("members", []) if _dashboard.get("members", []) is Array else []
	var current_membership_id := str(membership.get("id", ""))
	var can_edit_roles := role == "LEADER"
	var can_kick := role == "LEADER" or role == "OFFICER"
	if members.is_empty():
		section.add_child(_muted("No hay datos de miembros para mostrar."))
		return
	for member_variant in members:
		if not member_variant is Dictionary: continue
		var member: Dictionary = member_variant
		var member_id := str(member.get("id", ""))
		var member_role := str(member.get("role", "MEMBER"))
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		section.add_child(row)
		var name := Label.new()
		name.text = "%s · %s" % [_short_id(str(member.get("userId", "Jugador"))), ROLE_NAMES.get(member_role, member_role)]
		name.add_theme_color_override("font_color", Color("#e8ddc6"))
		name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(name)
		var controls := HBoxContainer.new()
		controls.add_theme_constant_override("separation", 5)
		row.add_child(controls)
		if can_edit_roles and member_role != "LEADER":
			var role_picker := OptionButton.new()
			role_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			for role_option in ["MEMBER", "OFFICER", "DIPLOMAT"]:
				role_picker.add_item(ROLE_NAMES[role_option])
				role_picker.set_item_metadata(role_picker.item_count - 1, role_option)
				if role_option == member_role: role_picker.select(role_picker.item_count - 1)
			controls.add_child(role_picker)
			var role_button := Button.new()
			role_button.text = "Aplicar rol"
			role_button.pressed.connect(_submit_role.bind(member_id, role_picker))
			controls.add_child(role_button)
		if role == "LEADER" and member_id != current_membership_id:
			var transfer := Button.new()
			transfer.text = "Transferir liderazgo"
			transfer.pressed.connect(func() -> void: transfer_requested.emit(member_id))
			controls.add_child(transfer)
		if can_kick and member_id != current_membership_id and member_role != "LEADER" and (role != "OFFICER" or member_role == "MEMBER"):
			var kick := Button.new()
			kick.text = "Expulsar"
			kick.pressed.connect(func() -> void: kick_requested.emit(member_id))
			controls.add_child(kick)

func _render_diplomacy(membership: Dictionary, role: String) -> void:
	var section := _section("DIPLOMACIA")
	var can_manage := role in ["LEADER", "OFFICER", "DIPLOMAT"]
	var alliances: Array = _dashboard.get("alliances", []) if _dashboard.get("alliances", []) is Array else []
	var current_alliance_id := str(membership.get("allianceId", ""))
	var diplomacy: Array = _dashboard.get("diplomacy", []) if _dashboard.get("diplomacy", []) is Array else []
	if can_manage:
		var controls := HBoxContainer.new()
		controls.add_theme_constant_override("separation", 6)
		section.add_child(controls)
		_peace_target = OptionButton.new()
		_peace_target.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_peace_target.add_item("Elegir alianza")
		_peace_target.set_item_metadata(0, "")
		for alliance_variant in alliances:
			if not alliance_variant is Dictionary: continue
			var alliance: Dictionary = alliance_variant
			var target_id := str(alliance.get("id", ""))
			if target_id.is_empty() or target_id == current_alliance_id: continue
			_peace_target.add_item("[%s] %s" % [str(alliance.get("tag", "—")), str(alliance.get("name", "Alianza"))])
			_peace_target.set_item_metadata(_peace_target.item_count - 1, target_id)
		controls.add_child(_peace_target)
		_peace_hours = SpinBox.new()
		_peace_hours.min_value = 1
		_peace_hours.max_value = 168
		_peace_hours.value = 24
		_peace_hours.suffix = " h"
		controls.add_child(_peace_hours)
		var propose := Button.new()
		propose.text = "Proponer / aceptar paz"
		propose.pressed.connect(_submit_peace)
		controls.add_child(propose)
	if diplomacy.is_empty(): section.add_child(_muted("No hay tratados ni propuestas diplomáticas."))
	for treaty_variant in diplomacy:
		if not treaty_variant is Dictionary: continue
		var treaty: Dictionary = treaty_variant
		var other_id := str(treaty.get("allianceAId", "")) if str(treaty.get("allianceBId", "")) == current_alliance_id else str(treaty.get("allianceBId", ""))
		var counterpart := _alliance_name(other_id, alliances)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 7)
		section.add_child(row)
		var detail := Label.new()
		var expiry := str(treaty.get("expiresAt", ""))
		detail.text = "%s · %s%s" % [counterpart, str(treaty.get("status", "")), " · vence " + _date_label(expiry) if not expiry.is_empty() else ""]
		detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.add_theme_color_override("font_color", Color("#ddd4c2"))
		row.add_child(detail)
		if can_manage and str(treaty.get("status", "")) == "PEACE":
			var break_button := Button.new()
			break_button.text = "Romper"
			break_button.pressed.connect(func() -> void: break_treaty_requested.emit(str(treaty.get("id", ""))))
			row.add_child(break_button)

func _render_objectives() -> void:
	var section := _section("OBJETIVOS COMPARTIDOS")
	var objectives: Array = _dashboard.get("objectives", []) if _dashboard.get("objectives", []) is Array else []
	if objectives.is_empty():
		section.add_child(_muted("No hay objetivos activos."))
		return
	for objective_variant in objectives:
		if not objective_variant is Dictionary: continue
		var objective: Dictionary = objective_variant
		var objective_id := str(objective.get("id", ""))
		section.add_child(_heading(str(objective.get("title", "Objetivo"))))
		section.add_child(_muted(str(objective.get("summary", ""))))
		var progress: Dictionary = objective.get("progress", {}) if objective.get("progress", {}) is Dictionary else {}
		var target: Dictionary = objective.get("target", {}) if objective.get("target", {}) is Dictionary else {}
		var progress_parts := PackedStringArray()
		for resource in ["gold", "wood", "stone", "food"]:
			progress_parts.append("%s %s/%s" % [RESOURCE_NAMES[resource], _format_number(progress.get(resource, 0)), _format_number(target.get(resource, 0))])
		section.add_child(_muted(" · ".join(progress_parts) + " · " + str(objective.get("status", "ACTIVE"))))
		if str(objective.get("status", "")) != "ACTIVE": continue
		var contribution_row := HFlowContainer.new()
		contribution_row.add_theme_constant_override("h_separation", 6)
		contribution_row.add_theme_constant_override("v_separation", 4)
		section.add_child(contribution_row)
		for resource in RESOURCES:
			var amount := SpinBox.new()
			amount.min_value = 0
			amount.max_value = maxf(0.0, float(_city_balance(resource)))
			amount.step = 1
			amount.value = minf(50.0, amount.max_value)
			amount.prefix = str(RESOURCE_NAMES[resource]) + " "
			amount.custom_minimum_size.x = 140
			contribution_row.add_child(amount)
			_contribution_amounts[resource] = amount
		var contribute := Button.new()
		contribute.text = "Aportar"
		contribute.pressed.connect(_submit_contribution.bind(objective_id))
		section.add_child(contribute)

func _render_effects() -> void:
	var section := _section("EFECTOS ACTIVOS")
	var effects: Array = _dashboard.get("effects", []) if _dashboard.get("effects", []) is Array else []
	if effects.is_empty():
		section.add_child(_muted("No hay efectos de alianza activos."))
		return
	for effect_variant in effects:
		if not effect_variant is Dictionary: continue
		var effect: Dictionary = effect_variant
		section.add_child(_muted("%s · %s%% · vence %s" % [str(effect.get("reason", effect.get("type", "Efecto"))), _format_number(roundi(float(effect.get("value", 0.0)) * 100.0)), _date_label(str(effect.get("expiresAt", "")))]))

func _render_history() -> void:
	var section := _section("HISTORIAL")
	var events: Array = _dashboard.get("events", []) if _dashboard.get("events", []) is Array else []
	if events.is_empty():
		section.add_child(_muted("Todavía no hay eventos de alianza."))
		return
	for event_variant in events:
		if not event_variant is Dictionary: continue
		var event: Dictionary = event_variant
		section.add_child(_muted("%s · %s" % [_date_label(str(event.get("createdAt", ""))), str(event.get("message", "Evento de alianza"))]))

func _render_membership_actions(role: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_content.add_child(row)
	var leave := Button.new()
	leave.text = "Abandonar alianza"
	leave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	leave.pressed.connect(func() -> void: leave_requested.emit())
	row.add_child(leave)
	if role == "LEADER":
		var disband := Button.new()
		disband.text = "Disolver alianza"
		disband.pressed.connect(_confirm_disband)
		row.add_child(disband)

func _section(title: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.11, 0.09, 0.96)
	style.border_color = Color("#66552d")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	panel.add_child(inner)
	var heading := _heading(title)
	inner.add_child(heading)
	_content.add_child(panel)
	return inner

func _section_message(title: String, message: String) -> Control:
	var container := VBoxContainer.new()
	container.add_child(_heading(title))
	container.add_child(_muted(message))
	return container

func _heading(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", Color("#d3b464"))
	return label

func _muted(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#aeb6a9"))
	return label

func _submit_create() -> void:
	var name := _name_input.text.strip_edges() if is_instance_valid(_name_input) else ""
	var tag := _tag_input.text.strip_edges().to_upper() if is_instance_valid(_tag_input) else ""
	if name.length() < 2 or name.length() > 32 or tag.length() < 2 or tag.length() > 6:
		set_error("El nombre debe tener 2–32 caracteres y la etiqueta 2–6.")
		return
	create_requested.emit({"name": name, "tag": tag})

func _submit_update() -> void:
	if not is_instance_valid(_public_intro_input) or not is_instance_valid(_forum_input): return
	update_requested.emit({"publicIntro": _public_intro_input.text.left(600), "forumText": _forum_input.text.left(2400)})

func _submit_heraldry() -> void:
	var heraldry := {"shape": "heater", "pattern": "solid", "symbol": "wolf"}
	for field in HERALDRY_FIELDS:
		var picker: OptionButton = _heraldry_pickers.get(field)
		if not is_instance_valid(picker) or picker.selected < 0: return
		heraldry[field] = str(picker.get_item_metadata(picker.selected))
	for field in ["primaryColor", "secondaryColor"]:
		var picker: ColorPickerButton = _heraldry_colors.get(field)
		if not is_instance_valid(picker): return
		var hex := picker.color.to_html(false)
		if not hex.begins_with("#"): hex = "#" + hex
		heraldry[field] = hex
	update_requested.emit({"heraldry": heraldry})

func _refresh_heraldry_summary(_color: Color = Color.WHITE) -> void:
	if not is_instance_valid(_heraldry_summary): return
	var details := PackedStringArray()
	for field in ["shape", "pattern", "symbol"]:
		var picker: OptionButton = _heraldry_pickers.get(field)
		if is_instance_valid(picker) and picker.selected >= 0:
			details.append(str(picker.get_item_metadata(picker.selected)))
	_heraldry_summary.text = "Previsualización · " + " · ".join(details)

func _submit_role(member_id: String, picker: OptionButton) -> void:
	if not is_instance_valid(picker) or picker.selected < 0: return
	role_requested.emit(member_id, str(picker.get_item_metadata(picker.selected)))

func _submit_peace() -> void:
	if not is_instance_valid(_peace_target) or _peace_target.selected < 0: return
	var target_id := str(_peace_target.get_item_metadata(_peace_target.selected))
	if target_id.is_empty():
		set_error("Elegí una alianza para proponer la paz.")
		return
	peace_requested.emit({"targetAllianceId": target_id, "durationHours": int(_peace_hours.value) if is_instance_valid(_peace_hours) else 24})

func _submit_contribution(objective_id: String) -> void:
	if _city_id.is_empty():
		set_error("No se encontró la ciudad activa para aportar.")
		return
	var resources := {}
	var total := 0
	for resource in RESOURCES:
		var amount_control: SpinBox = _contribution_amounts.get(resource)
		var amount := int(amount_control.value) if is_instance_valid(amount_control) else 0
		resources[resource] = amount
		total += amount
	if total < 1:
		set_error("Elegí al menos un recurso para aportar.")
		return
	contribute_requested.emit(objective_id, {"cityId": _city_id, "resources": resources})

func _confirm_disband() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.theme = UI_THEME.make_theme()
	dialog.title = "Disolver alianza"
	dialog.dialog_text = "Se eliminará la membresía de todos los integrantes y la alianza quedará disuelta. ¿Continuar?"
	dialog.ok_button_text = "Disolver"
	dialog.confirmed.connect(func() -> void: disband_requested.emit())
	add_child(dialog)
	dialog.popup_centered(Vector2i(440, 180))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)

func _city_balance(resource: String) -> int:
	var city: Dictionary = _snapshot.get("city", {}) if _snapshot.get("city", {}) is Dictionary else {}
	var balances: Dictionary = city.get("resources", {}) if city.get("resources", {}) is Dictionary else {}
	return int(balances.get(resource, city.get(resource, 0)))

func _alliance_name(alliance_id: String, alliances: Array) -> String:
	for alliance_variant in alliances:
		if alliance_variant is Dictionary and str(alliance_variant.get("id", "")) == alliance_id:
			return "[%s] %s" % [str(alliance_variant.get("tag", "—")), str(alliance_variant.get("name", "Alianza"))]
	return "Alianza #%s" % alliance_id.right(6)

func _short_id(value: String) -> String:
	return value if value.length() <= 12 else "%s…%s" % [value.left(6), value.right(4)]

func _date_label(value: String) -> String:
	if value.is_empty(): return "sin fecha"
	var epoch := Time.get_unix_time_from_datetime_string(value)
	var local_time := Time.get_datetime_dict_from_unix_time(int(epoch + _clock_offset_seconds))
	return "%04d-%02d-%02d %02d:%02d" % [local_time.year, local_time.month, local_time.day, local_time.hour, local_time.minute]

func _format_number(value: Variant) -> String:
	return String.num_int64(int(value)) if value is int or value is float else str(value)
