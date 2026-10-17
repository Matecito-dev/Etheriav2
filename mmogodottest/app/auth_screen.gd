@tool
extends Control

signal auth_submitted(payload: Dictionary, mode: String)
signal world_bootstrap_requested(world_id: String, race_id: String, city_id: String)
signal logout_requested

const DISPLAY_SAFE_AREA := preload("res://shared/ui/display_safe_area.gd")
const LOADING_BACKGROUND_PATH := "res://assets/ui/loading/etheria-loading-valley.png"

@onready var _backdrop: TextureRect = %Backdrop
@onready var _panel: PanelContainer = %AuthPanel
@onready var _form_scroll: ScrollContainer = %FormScroll
@onready var _layout_content: VBoxContainer = %Content
@onready var _title_label: Label = %Title
@onready var _subtitle_label: Label = %Subtitle
@onready var _status: Label = %Status
@onready var _content: VBoxContainer = %FormFields

var _email: LineEdit
var _password: LineEdit
var _player_name: LineEdit
var _city_name: LineEdit
var _world_picker: OptionButton
var _city_picker: OptionButton
var _world_detail_label: Label
var _race_picker: OptionButton
var _race_label: Label
var _race_detail_label: Label
var _worlds: Array = []
var _races: Array = []
var _auth_mode := "login"
var _api_url := ""
var _loading_progress: ProgressBar
var _loading_tween: Tween


func _ready() -> void:
	if not ResourceLoader.exists(LOADING_BACKGROUND_PATH):
		_backdrop.hide()
	resized.connect(layout_panel)
	layout_panel()
	if Engine.is_editor_hint():
		call_deferred("_configure_editor_fixture")


func _configure_editor_fixture() -> void:
	if not Engine.is_editor_hint():
		return
	_auth_mode = "login"
	show_auth("Vista previa local · no conecta con la API", "https://api.etheria.invalid")


func show_loading(message: String) -> void:
	_clear_content()
	_add_title("ETHERIA", message)
	_add_status()
	set_status("Conectando con el servidor de juego…")
	_add_loading_progress()
	call_deferred("layout_panel")


func show_auth(message: String = "", api_url: String = "") -> void:
	_stop_loading_animation()
	if not api_url.is_empty():
		_api_url = api_url
	show()
	_clear_content()
	_add_title("ETHERIA", "Un reino persistente. Tu ciudad sigue guardada en el servidor.")
	_add_status()
	set_status(message if not message.is_empty() else "API: " + _api_url)
	_add_form_label("Correo electrónico")
	_email = _add_field("jugador@ejemplo.com")
	_add_form_label("Contraseña")
	_password = _add_field("Tu contraseña", true)
	if _auth_mode == "register":
		_add_form_label("Nombre de jugador (opcional)")
		_player_name = _add_field("Comandante")
		_add_form_label("Nombre de la ciudad (opcional)")
		_city_name = _add_field("Nueva ciudad")
	var submit := _add_button("Entrar" if _auth_mode == "login" else "Crear cuenta", true)
	submit.pressed.connect(_submit_auth)
	var toggle := _add_button("Crear una cuenta" if _auth_mode == "login" else "Ya tengo una cuenta")
	toggle.pressed.connect(_toggle_auth_mode)
	call_deferred("layout_panel")


func show_world_select(worlds: Array, message: String, preferred_world_id: String, races: Array = []) -> void:
	_stop_loading_animation()
	_worlds = worlds
	_races = races
	show()
	_clear_content()
	_world_picker = null
	_city_picker = null
	_world_detail_label = null
	_race_picker = null
	_race_label = null
	_race_detail_label = null
	_add_title("ELIGE TU REINO", "Las ciudades, temporadas y rankings se guardan por mundo.")
	_add_status()
	set_status(message if not message.is_empty() else "Selecciona un mundo activo.")
	if _worlds.is_empty():
		var empty := Label.new()
		empty.text = "No hay mundos activos disponibles."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_content.add_child(empty)
		call_deferred("layout_panel")
		return
	_world_picker = OptionButton.new()
	_world_picker.custom_minimum_size.y = 44
	_world_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var preferred_index := 0
	for index in range(_worlds.size()):
		var world: Dictionary = _worlds[index]
		_world_picker.add_item(str(world.get("name", world.get("slug", "Mundo"))))
		var world_id := str(world.get("id", ""))
		_world_picker.set_item_metadata(index, world_id)
		if not preferred_world_id.is_empty() and world_id == preferred_world_id:
			preferred_index = index
	_world_picker.select(preferred_index)
	_content.add_child(_world_picker)
	_world_detail_label = Label.new()
	_world_detail_label.custom_minimum_size.y = 70
	_world_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_world_detail_label.add_theme_color_override("font_color", Color("#b8c4bd"))
	_world_detail_label.add_theme_font_size_override("font_size", 13)
	_content.add_child(_world_detail_label)
	_world_picker.item_selected.connect(_on_world_selected)
	_add_form_label("Ciudad")
	_city_picker = OptionButton.new()
	_city_picker.custom_minimum_size.y = 44
	_city_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(_city_picker)
	_race_label = Label.new()
	_race_label.text = "RAZA"
	_race_label.add_theme_color_override("font_color", Color("#e9c976"))
	_race_label.add_theme_font_size_override("font_size", 12)
	_content.add_child(_race_label)
	_race_picker = OptionButton.new()
	_race_picker.custom_minimum_size.y = 44
	_race_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for race_variant in _races:
		if not race_variant is Dictionary:
			continue
		var race: Dictionary = race_variant
		var race_id := str(race.get("id", ""))
		if race_id.is_empty():
			continue
		_race_picker.add_item(str(race.get("name", race_id)))
		_race_picker.set_item_metadata(_race_picker.item_count - 1, race_id)
	if _race_picker.item_count > 0:
		_race_picker.select(0)
	_content.add_child(_race_picker)
	_race_detail_label = Label.new()
	_race_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_race_detail_label.add_theme_color_override("font_color", Color("#b8c4bd"))
	_race_detail_label.add_theme_font_size_override("font_size", 12)
	_content.add_child(_race_detail_label)
	_race_picker.item_selected.connect(_update_race_details)
	_update_world_entry(_world_picker.selected)
	var confirm := _add_button("Crear o recuperar mi ciudad", true)
	confirm.pressed.connect(_confirm_world_and_race)
	var logout := _add_button("Cerrar sesión")
	logout.pressed.connect(func() -> void: logout_requested.emit())
	call_deferred("layout_panel")


func set_status(message: String, is_error: bool = false) -> void:
	if not is_instance_valid(_status):
		return
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#ff9d82") if is_error else Color("#a9b9b1"))


func reset_auth_mode() -> void:
	_auth_mode = "login"


func get_world_detail_label() -> Label:
	return _world_detail_label


func _submit_auth() -> void:
	var email := _email.text.strip_edges()
	var password := _password.text
	if email.is_empty() or password.is_empty():
		show_auth("Ingresa el correo y la contraseña.", _api_url)
		return
	var payload := {"email": email, "password": password, "remember": true}
	if _auth_mode == "register":
		var name := _player_name.text.strip_edges() if is_instance_valid(_player_name) else ""
		var city_name := _city_name.text.strip_edges() if is_instance_valid(_city_name) else ""
		if not name.is_empty():
			payload["name"] = name
		if not city_name.is_empty():
			payload["cityName"] = city_name
	auth_submitted.emit(payload, _auth_mode)


func _toggle_auth_mode() -> void:
	_auth_mode = "register" if _auth_mode == "login" else "login"
	show_auth("", _api_url)


func _confirm_world_and_race() -> void:
	if _worlds.is_empty() or not is_instance_valid(_world_picker) or not is_instance_valid(_city_picker) or not is_instance_valid(_race_picker):
		return
	var world_id := str(_world_picker.get_item_metadata(_world_picker.selected))
	var city_id := str(_city_picker.get_item_metadata(_city_picker.selected)) if _city_picker.item_count > 0 else ""
	var race_id := "" if not city_id.is_empty() else (str(_race_picker.get_item_metadata(_race_picker.selected)) if _race_picker.item_count > 0 else "")
	if world_id.is_empty() or (city_id.is_empty() and race_id.is_empty()):
		set_status("Elige un mundo y, si todavía no tienes ciudad allí, una raza.", true)
		return
	world_bootstrap_requested.emit(world_id, race_id, city_id)


func _on_world_selected(index: int) -> void:
	_update_world_entry(index)
	_update_selected_world_details(index)


func _update_world_entry(index: int) -> void:
	if not is_instance_valid(_city_picker) or not is_instance_valid(_race_picker):
		return
	_city_picker.clear()
	if index < 0 or index >= _worlds.size():
		_city_picker.hide()
		_race_picker.hide()
		if is_instance_valid(_race_label): _race_label.hide()
		if is_instance_valid(_race_detail_label): _race_detail_label.hide()
		return
	var world: Dictionary = _worlds[index]
	var cities_variant: Variant = world.get("cities", [])
	var cities: Array = cities_variant if cities_variant is Array else []
	for city_variant in cities:
		if not city_variant is Dictionary: continue
		var city: Dictionary = city_variant
		_city_picker.add_item("%s · %s" % [str(city.get("name", "Ciudad")), str(city.get("race", ""))])
		_city_picker.set_item_metadata(_city_picker.item_count - 1, str(city.get("id", "")))
	_city_picker.visible = not cities.is_empty()
	_race_picker.visible = cities.is_empty()
	if is_instance_valid(_race_label): _race_label.visible = cities.is_empty()
	if is_instance_valid(_race_detail_label): _race_detail_label.visible = cities.is_empty()
	if cities.is_empty() and _race_picker.item_count == 0:
		set_status("El servidor no publicó razas disponibles.", true)
	_update_selected_world_details(index)
	_update_race_details(_race_picker.selected)


func _update_selected_world_details(index: int) -> void:
	if not is_instance_valid(_world_detail_label):
		return
	if index < 0 or index >= _worlds.size():
		_world_detail_label.text = ""
		return
	var world: Dictionary = _worlds[index]
	var parts: Array[String] = []
	var description: String = str(world.get("description", "")).strip_edges()
	if not description.is_empty():
		parts.append(description)
	parts.append("%s ciudades registradas" % _format_number(int(world.get("playerCount", 0))))
	var season := _season_display_name(str(world.get("currentSeason", "")))
	if not season.is_empty():
		parts.append("Temporada: " + season)
	var cities: Array = world.get("cities", []) if world.get("cities", []) is Array else []
	if not cities.is_empty():
		parts.append("Tu progreso: %d ciudad(es) · continuar sin perder avances" % cities.size())
	else:
		parts.append("Todavía no tienes ciudad en este mundo · crea una con una raza")
	_world_detail_label.text = "\n".join(parts)


func _update_race_details(index: int) -> void:
	if not is_instance_valid(_race_detail_label) or not is_instance_valid(_race_picker):
		return
	if index < 0 or index >= _race_picker.item_count:
		_race_detail_label.text = ""
		return
	var race_id := str(_race_picker.get_item_metadata(index))
	for race_variant in _races:
		if race_variant is Dictionary and str(race_variant.get("id", "")) == race_id:
			_race_detail_label.text = str(race_variant.get("description", ""))
			return
	_race_detail_label.text = ""


func _season_display_name(season: String) -> String:
	match season.to_upper():
		"SPRING": return "Primavera"
		"SUMMER": return "Verano"
		"AUTUMN": return "Otoño"
		"WINTER": return "Invierno"
		_: return ""


func _clear_content() -> void:
	_stop_loading_animation()
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_loading_progress = null
	if is_instance_valid(_status):
		_status.text = ""

func _add_loading_progress() -> void:
	_loading_progress = ProgressBar.new()
	_loading_progress.name = "Progreso de conexión"
	_loading_progress.min_value = 0.0
	_loading_progress.max_value = 100.0
	_loading_progress.value = 16.0
	_loading_progress.show_percentage = false
	_loading_progress.custom_minimum_size = Vector2(0, 8)
	_loading_progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(_loading_progress)
	_loading_tween = create_tween().set_loops()
	_loading_tween.tween_property(_loading_progress, "value", 86.0, 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_loading_tween.tween_property(_loading_progress, "value", 28.0, 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _stop_loading_animation() -> void:
	if is_instance_valid(_loading_tween):
		_loading_tween.kill()
	_loading_tween = null


func _add_title(title_text: String, subtitle_text: String = "") -> void:
	_title_label.text = title_text
	_subtitle_label.text = subtitle_text
	_subtitle_label.visible = not subtitle_text.is_empty()


func _add_status() -> void:
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _add_form_label(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color("#c6c5b7"))
	_content.add_child(label)


func _add_field(placeholder: String, secret: bool = false) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = placeholder
	field.secret = secret
	field.clear_button_enabled = true
	field.custom_minimum_size.y = 42
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_theme_color_override("font_color", Color("#f3ead3"))
	field.add_theme_color_override("font_placeholder_color", Color("#82918a"))
	var field_style := StyleBoxFlat.new()
	field_style.bg_color = Color("#081512")
	field_style.border_color = Color("#344b40")
	field_style.set_border_width_all(1)
	field_style.set_corner_radius_all(8)
	field_style.content_margin_left = 10
	field_style.content_margin_right = 10
	field.add_theme_stylebox_override("normal", field_style)
	field.add_theme_stylebox_override("focus", field_style)
	field.focus_entered.connect(_on_auth_field_focused.bind(field))
	_content.add_child(field)
	return field


func _add_button(text: String, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 44
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_color_override("font_color", Color("#162019") if primary else Color("#e6dcc4"))
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#d5ae5c") if primary else Color("#1b302a")
	style.border_color = Color("#ebcc82") if primary else Color("#46594c")
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	button.add_theme_stylebox_override("normal", style)
	var hover := style.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#e3bf70") if primary else Color("#253d35")
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	_content.add_child(button)
	return button


static func calculate_panel_rect(viewport_size: Vector2, content_height: float, safe: Vector4, screen_size: Vector2, keyboard_height: float, has_virtual_keyboard: bool) -> Rect2:
	var keyboard_scale := viewport_size.y / float(maxi(1, int(screen_size.y)))
	var keyboard_inset := 0.0
	if has_virtual_keyboard:
		keyboard_inset = minf(viewport_size.y * 0.65, maxf(0.0, keyboard_height) * keyboard_scale)
	var bottom_inset := maxf(safe.w, keyboard_inset)
	var available_width := maxf(1.0, viewport_size.x - safe.x - safe.z - 32.0)
	var panel_width := minf(520.0, available_width)
	var available_height := maxf(1.0, viewport_size.y - safe.y - bottom_inset - 32.0)
	var panel_height := minf(maxf(1.0, content_height + 64.0), available_height)
	var panel_position := Vector2(
		(viewport_size.x - panel_width + safe.x - safe.z) * 0.5,
		(viewport_size.y - panel_height + safe.y - bottom_inset) * 0.5
	)
	return Rect2(panel_position, Vector2(panel_width, panel_height))


func layout_panel() -> void:
	if not is_instance_valid(_panel) or not is_instance_valid(_content) or size.x <= 0.0 or size.y <= 0.0:
		return
	var safe := DISPLAY_SAFE_AREA.insets_for(self)
	var screen_size := DisplayServer.screen_get_size()
	var keyboard_height := float(DisplayServer.virtual_keyboard_get_height()) if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) else 0.0
	var panel_rect := calculate_panel_rect(size, _layout_content.get_combined_minimum_size().y, safe, screen_size, keyboard_height, DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD))
	_panel.custom_minimum_size = Vector2(minf(288.0, panel_rect.size.x), 0.0)
	_panel.position = panel_rect.position
	_panel.size = panel_rect.size


func _on_auth_field_focused(field: Control) -> void:
	# Android may report the virtual keyboard height one or two frames after the
	# LineEdit receives focus. Reflow once the IME has appeared, then scroll the
	# focused field into the unobscured part of the form.
	await get_tree().process_frame
	layout_panel()
	await get_tree().create_timer(0.18).timeout
	if not is_instance_valid(field):
		return
	layout_panel()
	_form_scroll.ensure_control_visible(field)


func _format_number(value: Variant) -> String:
	if value is float or value is int:
		return String.num_int64(int(value))
	return str(value)
