extends Control

signal closed

const VIEW_SCENE := "res://features/village/village_view.tscn"
const DEFAULT_LAYOUT_PATH := "res://assets/layout/default_layout.json"
const LOCAL_DRAFT_PATH := "user://village-design-draft.json"
const LOCAL_PREFABS_PATH := "user://village-design-prefabs.json"
const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")
const DECORATION_ASSETS := ["tree", "bush", "garden", "tree_round", "hedge", "market_stall", "stall_red", "stall_green", "fountain", "banner", "banner_red", "banner_green", "barrel", "crate", "cart", "well", "house"]
const DECORATION_LABELS := {"tree": "Árbol", "bush": "Arbusto", "garden": "Jardín", "tree_round": "Árbol frondoso", "hedge": "Seto", "market_stall": "Puesto según raza", "stall_red": "Puesto rojo", "stall_green": "Puesto verde", "fountain": "Fuente", "banner": "Estandarte según raza", "banner_red": "Estandarte rojo", "banner_green": "Estandarte verde", "barrel": "Barril", "crate": "Caja", "cart": "Carro", "well": "Pozo", "house": "Casa"}
const PLANNING_BUILDING_TYPES := [
	{"id":"TOWN_HALL","label":"Ayuntamiento"},{"id":"GOLD_MINE","label":"Mina de oro"},
	{"id":"LUMBER_MILL","label":"Aserradero"},{"id":"QUARRY","label":"Cantera"},
	{"id":"FARM","label":"Granja"},{"id":"BARRACKS","label":"Cuartel"},
	{"id":"STABLE","label":"Establo"},{"id":"ALLIANCE_CENTER","label":"Centro de alianzas"},
	{"id":"LIBRARY","label":"Biblioteca"},{"id":"STORAGE","label":"Almacén"},
	{"id":"TOWER","label":"Torre"},{"id":"MARKET","label":"Mercado"}
]

var _city_id := ""
var _snapshot: Dictionary = {}
var _city: Dictionary = {}
var _draft: Dictionary = {}
var _server_revision := -1
var _server_layout_loaded := false
var _layout_ready := false
var _snapshot_ready := false
var _started := false
var _request_actions: Dictionary = {}
var _view: Node3D
var _subviewport: SubViewport
var _selected: Dictionary = {}
var _selected_revision_id := ""
var _selected_revision_number := -1
var _restore_revision_id := ""
var _admin_secret := ""
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _drag_before: Dictionary = {}
var _updating_controls := false
var _road_width := 1.1

var _status: Label
var _revision_label: Label
var _secret_input: LineEdit
var _undo_button: Button
var _redo_button: Button
var _publish_button: Button
var _recovery_button: Button
var _inspector_title: Label
var _inspector_kind: Label
var _position_x: SpinBox
var _position_z: SpinBox
var _scale: SpinBox
var _rotation: SpinBox
var _locked: CheckButton
var _hidden: CheckButton
var _decoration_picker: OptionButton
var _planning_building_picker: OptionButton
var _model_search: LineEdit
var _model_picker: OptionButton
var _lamp_color: LineEdit
var _lamp_intensity: SpinBox
var _lamp_distance: SpinBox
var _road_kind_picker: OptionButton
var _road_material_picker: OptionButton
var _road_width_field: SpinBox
var _snap_to_grid_check: CheckButton
var _prefab_name: LineEdit
var _prefab_picker: OptionButton
var _prefabs: Array[Dictionary] = []
var _terrain_mode_picker: OptionButton
var _terrain_material_picker: OptionButton
var _terrain_radius_field: SpinBox
var _terrain_strength_field: SpinBox
var _preview_time: OptionButton
var _hour_slider: HSlider
var _layer_checks: Dictionary = {}
var _history_dialog: AcceptDialog
var _restore_dialog: ConfirmationDialog
var _restore_status: Label

func configure(city_id: String, snapshot: Dictionary = {}) -> void:
	_city_id = city_id
	_snapshot = snapshot.duplicate(true)
	if is_node_ready():
		_start_loading()

func _ready() -> void:
	_build_ui()
	_load_prefabs()
	EtheriaAPI.request_completed.connect(_on_api_completed)
	_load_local_fallback()
	_start_loading()
	_load_recovery_state()

func _start_loading() -> void:
	if _started: return
	_started = true
	if not _snapshot.is_empty():
		_set_snapshot(_snapshot)
	else:
		_request("snapshot", "/city/" + _city_id.uri_encode() + "/play-initial")
	_request("layout", "/api/editor/layout")

func _exit_tree() -> void:
	if EtheriaAPI.request_completed.is_connected(_on_api_completed):
		EtheriaAPI.request_completed.disconnect(_on_api_completed)
	_admin_secret = ""

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is SpinBox:
		return
	var key := event as InputEventKey
	if key.ctrl_pressed and key.keycode == KEY_Z:
		_undo()
		get_viewport().set_input_as_handled()
	elif key.ctrl_pressed and key.keycode == KEY_Y:
		_redo()
		get_viewport().set_input_as_handled()
	elif key.ctrl_pressed and key.keycode == KEY_D:
		_duplicate_selected()
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_DELETE or key.keycode == KEY_BACKSPACE:
		_delete_selected()
		get_viewport().set_input_as_handled()
	elif key.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN] and is_instance_valid(_view):
		var step := 1.0 if key.shift_pressed else 0.25
		var delta := Vector3.ZERO
		match key.keycode:
			KEY_LEFT: delta.x = -step
			KEY_RIGHT: delta.x = step
			KEY_UP: delta.z = -step
			KEY_DOWN: delta.z = step
		_view.call("editor_move_selected_by", delta)
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_ESCAPE and is_instance_valid(_view):
		_view.call("cancel_editor_road")

func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = Color("#091512")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	root.add_child(_build_toolbar())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	root.add_child(body)
	var view_frame := PanelContainer.new()
	view_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view_frame.add_theme_stylebox_override("panel", _panel_style(Color("#10221d")))
	body.add_child(view_frame)
	var viewport_container := SubViewportContainer.new()
	viewport_container.stretch = true
	viewport_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewport_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewport_container.mouse_filter = Control.MOUSE_FILTER_STOP
	view_frame.add_child(viewport_container)
	_subviewport = SubViewport.new()
	_subviewport.name = "Aldea del jugador"
	_subviewport.size = Vector2i(1280, 720)
	_subviewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_subviewport.physics_object_picking = true
	viewport_container.add_child(_subviewport)
	var inspector_scroll := ScrollContainer.new()
	inspector_scroll.custom_minimum_size.x = 310
	inspector_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inspector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inspector_scroll.add_theme_stylebox_override("panel", _panel_style(Color("#111e1a")))
	body.add_child(inspector_scroll)
	inspector_scroll.add_child(_build_inspector())
	var footer := PanelContainer.new()
	footer.add_theme_stylebox_override("panel", _panel_style(Color("#0b1714")))
	root.add_child(footer)
	_status = Label.new()
	_status.text = "Cargando ciudad y diseño publicado…"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color("#c6d1c5"))
	footer.add_child(_with_margin(_status, 8, 6))
	_history_dialog = AcceptDialog.new()
	_history_dialog.title = "Revisiones publicadas"
	_history_dialog.dialog_autowrap = true
	add_child(_history_dialog)
	_restore_dialog = ConfirmationDialog.new()
	_restore_dialog.title = "Restaurar revisión"
	_restore_dialog.confirmed.connect(_restore_selected_revision)
	add_child(_restore_dialog)
	_layout_label()

func _build_toolbar() -> Control:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _panel_style(Color("#111e1a")))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bar.add_child(_with_margin(row, 8, 7))
	var title := Label.new()
	title.text = "EDITOR DE ALDEA"
	title.add_theme_color_override("font_color", Color("#efd28d"))
	title.add_theme_font_size_override("font_size", 16)
	row.add_child(title)
	_revision_label = Label.new()
	_revision_label.text = "Sin revisión"
	_revision_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_revision_label.add_theme_color_override("font_color", Color("#9db2a6"))
	row.add_child(_with_margin(_revision_label, 12, 0))
	var secret_label := Label.new()
	secret_label.text = "Clave admin"
	secret_label.add_theme_color_override("font_color", Color("#aebbb1"))
	row.add_child(secret_label)
	_secret_input = LineEdit.new()
	_secret_input.placeholder_text = "Solo para publicar"
	_secret_input.secret = true
	_secret_input.custom_minimum_size.x = 155
	_secret_input.text_changed.connect(func(value: String) -> void: _admin_secret = value.strip_edges())
	row.add_child(_secret_input)
	_undo_button = _toolbar_button("Deshacer", _undo)
	_undo_button.disabled = true
	row.add_child(_undo_button)
	_redo_button = _toolbar_button("Rehacer", _redo)
	_redo_button.disabled = true
	row.add_child(_redo_button)
	_recovery_button = _toolbar_button("Recuperar borrador", _recover_local_draft)
	_recovery_button.visible = false
	row.add_child(_recovery_button)
	row.add_child(_toolbar_button("Historial", _load_history))
	row.add_child(_toolbar_button("Copiar borrador", _copy_draft))
	_publish_button = _toolbar_button("Publicar", _publish_layout)
	_publish_button.disabled = true
	row.add_child(_publish_button)
	row.add_child(_toolbar_button("Cerrar", func() -> void: closed.emit()))
	return bar

func _build_inspector() -> Control:
	var root := VBoxContainer.new()
	root.custom_minimum_size.x = 290
	root.add_theme_constant_override("separation", 8)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 14)
	margin.add_child(root)
	_inspector_title = Label.new()
	_inspector_title.text = "Composición"
	_inspector_title.add_theme_color_override("font_color", Color("#efd28d"))
	_inspector_title.add_theme_font_size_override("font_size", 18)
	root.add_child(_inspector_title)
	_inspector_kind = _muted_label("Seleccioná un objeto en la aldea.")
	root.add_child(_inspector_kind)
	root.add_child(_section_label("Posición normalizada"))
	_position_x = _number_field(root, "X", 0.0, 1.0, 0.001)
	_position_z = _number_field(root, "Z", 0.0, 1.0, 0.001)
	root.add_child(_section_label("Transformación"))
	_scale = _number_field(root, "Escala", 0.1, 3.0, 0.05)
	_rotation = _number_field(root, "Rotación", -180.0, 180.0, 1.0, "°")
	_position_x.value_changed.connect(_apply_position)
	_position_z.value_changed.connect(_apply_position)
	_scale.value_changed.connect(_apply_transform)
	_rotation.value_changed.connect(_apply_transform)
	_locked = CheckButton.new()
	_locked.text = "Bloquear movimiento"
	_locked.toggled.connect(_toggle_lock)
	root.add_child(_locked)
	_hidden = CheckButton.new()
	_hidden.text = "Ocultar edificio en juego"
	_hidden.toggled.connect(_toggle_hidden)
	root.add_child(_hidden)
	var object_actions := HBoxContainer.new()
	object_actions.add_child(_tool_button("Duplicar", _duplicate_selected))
	object_actions.add_child(_tool_button("Eliminar", _delete_selected))
	root.add_child(object_actions)
	root.add_child(_section_label("Reemplazar modelo del edificio"))
	_model_search = LineEdit.new()
	_model_search.placeholder_text = "Filtrar modelos locales…"
	_model_search.text_changed.connect(_refresh_model_picker)
	root.add_child(_model_search)
	_model_picker = OptionButton.new()
	_model_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(_model_picker)
	root.add_child(_tool_button("Aplicar modelo a esta raza y nivel", _apply_building_model))
	root.add_child(_section_label("Crear en el terreno"))
	_decoration_picker = OptionButton.new()
	for asset in DECORATION_ASSETS:
		_decoration_picker.add_item(str(DECORATION_LABELS.get(asset, str(asset).replace("_", " ").capitalize())))
	root.add_child(_decoration_picker)
	var placement_row := HBoxContainer.new()
	placement_row.add_child(_tool_button("Seleccionar", _tool_select))
	placement_row.add_child(_tool_button("Camino", _tool_road))
	root.add_child(placement_row)
	var placement_row2 := HBoxContainer.new()
	placement_row2.add_child(_tool_button("Decoración", _tool_decoration))
	placement_row2.add_child(_tool_button("Farola", _tool_lamp))
	root.add_child(placement_row2)
	_snap_to_grid_check = CheckButton.new()
	_snap_to_grid_check.text = "Ajustar objetos a cuadrícula · 0,5 m"
	_snap_to_grid_check.toggled.connect(_toggle_snap_to_grid)
	root.add_child(_snap_to_grid_check)
	root.add_child(_section_label("Prefabs locales · caminos y decoración"))
	_prefab_name = LineEdit.new()
	_prefab_name.placeholder_text = "Nombre del prefab"
	root.add_child(_prefab_name)
	root.add_child(_tool_button("Guardar selección como prefab", _save_selected_prefab))
	_prefab_picker = OptionButton.new()
	root.add_child(_prefab_picker)
	root.add_child(_tool_button("Colocar prefab", _place_selected_prefab))
	_planning_building_picker = OptionButton.new()
	for building in PLANNING_BUILDING_TYPES:
		_planning_building_picker.add_item(str(building.label))
		_planning_building_picker.set_item_metadata(_planning_building_picker.item_count - 1, str(building.id))
	root.add_child(_planning_building_picker)
	root.add_child(_tool_button("Edificio visual de planificación", _tool_virtual_building))
	root.add_child(_section_label("Esculpir terreno"))
	_terrain_mode_picker = OptionButton.new()
	_terrain_mode_picker.add_item("Elevar terreno", 0)
	_terrain_mode_picker.add_item("Bajar terreno", 1)
	_terrain_mode_picker.add_item("Aplanar terreno", 2)
	_terrain_mode_picker.add_item("Suavizar terreno", 3)
	_terrain_mode_picker.add_item("Pintar material", 4)
	root.add_child(_terrain_mode_picker)
	_terrain_material_picker = OptionButton.new()
	_terrain_material_picker.add_item("Hierba", 0)
	_terrain_material_picker.add_item("Tierra", 1)
	_terrain_material_picker.add_item("Piedra", 2)
	_terrain_material_picker.add_item("Tierra oscura", 3)
	_terrain_material_picker.add_item("Arena", 4)
	root.add_child(_terrain_material_picker)
	_terrain_radius_field = _number_field(root, "Radio de brocha", 0.5, 12.0, 0.25, " m")
	_terrain_radius_field.value = 3.0
	_terrain_strength_field = _number_field(root, "Intensidad", 0.01, 1.0, 0.01)
	_terrain_strength_field.value = 0.12
	root.add_child(_tool_button("Activar brocha de terreno", _activate_terrain_tool))
	root.add_child(_muted_label("Pintá con clic y arrastre. El cambio queda en el borrador y se puede deshacer con Ctrl+Z."))
	var width_row := HBoxContainer.new()
	width_row.add_child(_muted_label("Ancho camino"))
	_road_width_field = SpinBox.new()
	_road_width_field.min_value = 0.35
	_road_width_field.max_value = 3.0
	_road_width_field.step = 0.05
	_road_width_field.value = _road_width
	_road_width_field.value_changed.connect(_set_road_width)
	width_row.add_child(_road_width_field)
	root.add_child(width_row)
	_road_kind_picker = OptionButton.new()
	_road_kind_picker.add_item("Camino principal")
	_road_kind_picker.add_item("Camino secundario")
	_road_kind_picker.add_item("Sendero")
	root.add_child(_road_kind_picker)
	_road_material_picker = OptionButton.new()
	_road_material_picker.add_item("Tierra")
	_road_material_picker.add_item("Piedra")
	_road_material_picker.add_item("Adoquín")
	root.add_child(_road_material_picker)
	root.add_child(_tool_button("Aplicar estilo al camino seleccionado", _apply_road_properties))
	root.add_child(_section_label("Luz y hora de prueba"))
	_preview_time = OptionButton.new()
	_preview_time.add_item("Hora real", 0)
	_preview_time.add_item("Día", 1)
	_preview_time.add_item("Noche", 2)
	_preview_time.item_selected.connect(_select_preview_time)
	root.add_child(_preview_time)
	_hour_slider = HSlider.new()
	_hour_slider.min_value = 0.0
	_hour_slider.max_value = 23.0
	_hour_slider.step = 0.25
	_hour_slider.value = 12.0
	_hour_slider.value_changed.connect(_preview_hour_changed)
	root.add_child(_hour_slider)
	root.add_child(_section_label("Propiedades de farola"))
	_lamp_color = LineEdit.new()
	_lamp_color.placeholder_text = "Color hexadecimal · #ffc978"
	_lamp_color.text = "#ffc978"
	root.add_child(_lamp_color)
	_lamp_intensity = _number_field(root, "Intensidad", 0.1, 8.0, 0.1)
	_lamp_distance = _number_field(root, "Alcance", 1.0, 40.0, 0.5)
	root.add_child(_tool_button("Aplicar luz a farola", _apply_lamp_light))
	root.add_child(_section_label("Capas"))
	for layer in [{"id":"buildings","label":"Edificios"},{"id":"roads","label":"Caminos"},{"id":"decorations","label":"Decoración"},{"id":"lighting","label":"Farolas"},{"id":"terrain","label":"Terreno"}]:
		var check := CheckButton.new()
		check.text = str(layer.label)
		check.button_pressed = true
		check.toggled.connect(_toggle_layer.bind(str(layer.id)))
		_layer_checks[str(layer.id)] = check
		root.add_child(check)
	return margin

func _set_snapshot(snapshot: Dictionary) -> void:
	_snapshot = snapshot.duplicate(true)
	_city = snapshot.get("city", {}) if snapshot.get("city", {}) is Dictionary else {}
	if _city.is_empty():
		return
	_city_id = str(_city.get("id", _city_id))
	_snapshot_ready = true
	_try_mount_view()

func _load_local_fallback() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DEFAULT_LAYOUT_PATH))
	if parsed is Dictionary:
		_draft = parsed.duplicate(true)
		_draft["revision"] = int(_draft.get("revision", 0))
		_layout_ready = true
	_update_revision_text()

func _try_mount_view() -> void:
	if not _snapshot_ready or not _layout_ready or _city.is_empty():
		return
	for child in _subviewport.get_children():
		_subviewport.remove_child(child)
		child.queue_free()
	var packed := load(VIEW_SCENE) as PackedScene
	if packed == null:
		_set_status("No se encontró la escena 3D de aldea.", true)
		return
	_view = packed.instantiate() as Node3D
	if _view == null:
		_set_status("No se pudo instanciar la aldea.", true)
		return
	_view.call("setup", _city, _draft)
	_subviewport.add_child(_view)
	_view.call("set_editor_mode", true)
	_view.connect("editor_object_selected", _on_object_selected)
	_view.connect("editor_selection_changed", _on_selection_changed)
	_view.connect("selection_cleared", _clear_selection)
	_view.connect("editor_layout_changed", _on_layout_changed)
	_view.connect("editor_drag_started", _on_drag_started)
	_view.connect("editor_drag_finished", _on_drag_finished)
	var editor_data: Dictionary = _draft.get("editor", {}) if _draft.get("editor", {}) is Dictionary else {}
	_snap_to_grid_check.set_pressed_no_signal(bool(editor_data.get("snapToGrid", false)))
	_apply_layers()
	_refresh_inspector()
	_set_status("Aldea del jugador lista. Arrastrá objetos; clic derecho mueve la vista; rueda acerca.")

func _on_drag_started() -> void:
	_drag_before = _draft.duplicate(true)

func _on_drag_finished() -> void:
	if not _drag_before.is_empty():
		_record_undo(_drag_before)
		_drag_before = {}

func _on_object_selected(data: Dictionary) -> void:
	_selected = data.duplicate(true)
	_refresh_inspector()

func _clear_selection() -> void:
	_selected = {}
	_refresh_inspector()

func _on_selection_changed(selected_ids: Array) -> void:
	if selected_ids.size() > 1:
		_inspector_title.text = "%d objetos seleccionados" % selected_ids.size()
		_inspector_kind.text = "Shift+clic suma o quita objetos. Arrastrá para moverlos juntos; los controles editan el principal."

func _on_layout_changed(layout: Dictionary) -> void:
	_draft = layout.duplicate(true)
	_draft["revision"] = maxi(0, _server_revision) if _server_revision >= 0 else int(_draft.get("revision", 0))
	_save_local_draft()
	_update_undo_buttons()
	_update_revision_text()
	if _server_layout_loaded:
		_publish_button.disabled = false

func _record_undo(before: Dictionary) -> void:
	if before.is_empty() or JSON.stringify(before, "", true, true) == JSON.stringify(_draft, "", true, true):
		return
	_undo_stack.append(before.duplicate(true))
	if _undo_stack.size() > 80:
		_undo_stack.pop_front()
	_redo_stack.clear()
	_update_undo_buttons()

func _undo() -> void:
	if _undo_stack.is_empty() or not is_instance_valid(_view):
		return
	_redo_stack.append(_draft.duplicate(true))
	_draft = _undo_stack.pop_back()
	_draft["revision"] = maxi(0, _server_revision)
	_mount_current_draft()
	_save_local_draft()
	_update_undo_buttons()

func _redo() -> void:
	if _redo_stack.is_empty() or not is_instance_valid(_view):
		return
	_undo_stack.append(_draft.duplicate(true))
	_draft = _redo_stack.pop_back()
	_draft["revision"] = maxi(0, _server_revision)
	_mount_current_draft()
	_save_local_draft()
	_update_undo_buttons()

func _mount_current_draft() -> void:
	var selected_id := str(_selected.get("id", ""))
	var editor_data: Dictionary = _draft.get("editor", {}) if _draft.get("editor", {}) is Dictionary else {}
	_snap_to_grid_check.set_pressed_no_signal(bool(editor_data.get("snapToGrid", false)))
	_try_mount_view()
	if not selected_id.is_empty() and _view.has_method("_find_editor_object"):
		var selected_node: Node3D = _view.call("_find_editor_object", selected_id)
		if selected_node != null:
			_on_object_selected(_view.call("_editor_object_data", selected_node))

func _update_undo_buttons() -> void:
	if is_instance_valid(_undo_button):
		_undo_button.disabled = _undo_stack.is_empty()
	if is_instance_valid(_redo_button):
		_redo_button.disabled = _redo_stack.is_empty()

func _refresh_inspector() -> void:
	if not is_instance_valid(_inspector_title):
		return
	_updating_controls = true
	var has_selection := not _selected.is_empty()
	var kind := str(_selected.get("kind", ""))
	_inspector_title.text = str(_selected.get("name", "Inspector de aldea")) if has_selection else "Composición"
	_inspector_kind.text = "%s · %s" % [kind.capitalize(), str(_selected.get("id", ""))] if has_selection else "Seleccioná un objeto en la aldea."
	for field in [_position_x, _position_z, _scale, _rotation, _lamp_intensity, _lamp_distance]:
		field.editable = has_selection and not bool(_selected.get("locked", false))
	_position_x.value = float(_selected.get("x", 0.5))
	_position_z.value = float(_selected.get("z", 0.5))
	_scale.value = float(_selected.get("scale", 1.0))
	_rotation.value = rad_to_deg(float(_selected.get("rotation", 0.0)))
	_locked.visible = has_selection
	_locked.button_pressed = bool(_selected.get("locked", false))
	_hidden.visible = kind == "building"
	var editor_buildings: Dictionary = _draft.get("editor", {}).get("buildings", {}) if _draft.get("editor", {}) is Dictionary else {}
	var building_data: Dictionary = editor_buildings.get(str(_selected.get("key", "")), {}) if editor_buildings.get(str(_selected.get("key", "")), {}) is Dictionary else {}
	_hidden.button_pressed = bool(building_data.get("hidden", false))
	_model_search.visible = kind in ["building", "virtual_building"]
	_model_picker.visible = kind in ["building", "virtual_building"]
	_refresh_model_picker(_model_search.text)
	_lamp_color.visible = kind == "lamp"
	_lamp_intensity.visible = kind == "lamp"
	_lamp_distance.visible = kind == "lamp"
	var light: Dictionary = _selected.get("light", {}) if _selected.get("light", {}) is Dictionary else {}
	_lamp_color.text = str(light.get("color", "#ffc978"))
	_lamp_intensity.value = float(light.get("intensity", 1.7))
	_lamp_distance.value = float(light.get("distance", 8.0))
	_road_kind_picker.visible = kind == "road"
	_road_material_picker.visible = kind == "road"
	_road_width_field.visible = kind == "road"
	if kind == "road":
		_road_kind_picker.select(0 if str(_selected.get("roadKind", "secondary")) == "main" else 2 if str(_selected.get("roadKind", "")) == "trail" else 1)
		_road_material_picker.select(0 if str(_selected.get("material", "")) == "dirt" else 1 if str(_selected.get("material", "")) == "stone" else 2)
		_road_width_field.value = float(_selected.get("width", _road_width))
	_updating_controls = false

func _apply_position(_value: float) -> void:
	if _updating_controls or _selected.is_empty(): return
	var before := _draft.duplicate(true)
	_view.call("set_editor_object_position", str(_selected.get("id", "")), _position_x.value, _position_z.value)
	_record_undo(before)

func _apply_transform(_value: float) -> void:
	if _updating_controls or _selected.is_empty(): return
	var before := _draft.duplicate(true)
	_view.call("set_editor_transform", str(_selected.get("id", "")), _scale.value, _rotation.value)
	_record_undo(before)

func _toggle_lock(locked: bool) -> void:
	if _updating_controls or _selected.is_empty(): return
	var before := _draft.duplicate(true)
	_view.call("set_editor_object_locked", str(_selected.get("id", "")), locked)
	_record_undo(before)

func _toggle_hidden(hidden: bool) -> void:
	if _updating_controls or _selected.is_empty(): return
	var before := _draft.duplicate(true)
	_view.call("set_editor_object_hidden", str(_selected.get("id", "")), hidden)
	_record_undo(before)

func _duplicate_selected() -> void:
	if _selected.is_empty(): return
	var before := _draft.duplicate(true)
	var duplicated_ids: Array[String] = []
	var source_ids: Array = _view.call("editor_get_selected_ids")
	if source_ids.size() <= 1: source_ids = [str(_selected.get("id", ""))]
	for source_id in source_ids:
		var object_id := str(_view.call("editor_duplicate_object", str(source_id)))
		if not object_id.is_empty(): duplicated_ids.append(object_id)
	if duplicated_ids.is_empty():
		_set_status("No se pudo duplicar esta selección; los elementos bloqueados se omiten.", true)
		return
	_record_undo(before)
	_view.call("set_editor_selection", duplicated_ids)
	var node: Node3D = _view.call("_find_editor_object", duplicated_ids.back())
	if node != null: _on_object_selected(_view.call("_editor_object_data", node))
	_set_status("Duplicación lista. Los edificios copiados son vistas de planificación y no cambian la ciudad real.")

func _delete_selected() -> void:
	if _selected.is_empty(): return
	var before := _draft.duplicate(true)
	var source_ids: Array = _view.call("editor_get_selected_ids")
	if source_ids.is_empty(): source_ids = [str(_selected.get("id", ""))]
	var survivors: Array[String] = []
	var deleted_count := 0
	for source_id in source_ids:
		if bool(_view.call("editor_delete_object", str(source_id))): deleted_count += 1
		else: survivors.append(str(source_id))
	if deleted_count == 0:
		_set_status("Los objetos están bloqueados o no se pueden quitar.", true)
		return
	_record_undo(before)
	_view.call("set_editor_selection", survivors)
	if survivors.is_empty():
		_selected = {}
		_refresh_inspector()
	_set_status("Se quitaron %d objeto(s); los elementos bloqueados quedaron seleccionados." % deleted_count)

func _refresh_model_picker(filter_text: String) -> void:
	if not is_instance_valid(_model_picker): return
	_model_picker.clear()
	if str(_selected.get("kind", "")) not in ["building", "virtual_building"]: return
	var query := filter_text.strip_edges().to_lower()
	for item in VOXEL_ASSETS.building_catalog():
		var searchable := (str(item.get("category", "")) + " " + str(item.get("name", "")) + " " + str(item.get("assetPath", ""))).to_lower()
		if not query.is_empty() and not searchable.contains(query):
			continue
		_model_picker.add_item("%s · %s" % [str(item.get("category", "Objeto")), str(item.get("name", "Modelo"))])
		_model_picker.set_item_metadata(_model_picker.item_count - 1, item)

func _apply_building_model() -> void:
	if _selected.is_empty() or str(_selected.get("kind", "")) not in ["building", "virtual_building"] or _model_picker.item_count == 0: return
	var before := _draft.duplicate(true)
	var selection: Dictionary = _model_picker.get_item_metadata(_model_picker.selected)
	if not bool(_view.call("editor_set_building_model", str(_selected.get("id", "")), selection)):
		_set_status("El modelo elegido no se pudo cargar desde el catálogo voxel.", true)
		return
	_draft = _view.call("editor_get_layout")
	_draft["revision"] = maxi(0, _server_revision)
	_record_undo(before)
	_save_local_draft()
	_mount_current_draft()

func _tool_select() -> void:
	_view.call("set_editor_tool", "select")
	_set_status("Herramienta selección: arrastrá un edificio, decoración o farola.")

func _tool_road() -> void:
	_view.call("set_editor_tool", "road")
	_view.call("set_editor_road_style", _road_kind_from_picker(), _road_material_from_picker(), _road_width_field.value)
	_set_status("Camino: tocá dos puntos del terreno para crear un tramo. Esc cancela el primer punto.")

func _tool_decoration() -> void:
	var index := _decoration_picker.selected
	var asset := str(DECORATION_ASSETS[index]) if index >= 0 and index < DECORATION_ASSETS.size() else "tree"
	_view.call("set_editor_tool", "decoration", asset)
	_set_status("Decoración: tocá el terreno para colocar " + asset + ".")

func _tool_lamp() -> void:
	_view.call("set_editor_tool", "lamp")
	_set_status("Farola: tocá el terreno para colocarla; luego ajustá color, alcance e intensidad.")

func _tool_virtual_building() -> void:
	var index := clampi(_planning_building_picker.selected, 0, _planning_building_picker.item_count - 1)
	var building_type := str(_planning_building_picker.get_item_metadata(index))
	_view.call("set_editor_virtual_building_type", building_type)
	_view.call("set_editor_tool", "virtual_building")
	_set_status("Edificio visual de planificación: tocá el terreno para colocarlo. No modifica la ciudad real.")

func _toggle_snap_to_grid(enabled: bool) -> void:
	if is_instance_valid(_view): _view.call("set_editor_snap_to_grid", enabled)

func _load_prefabs() -> void:
	_prefabs.clear()
	if FileAccess.file_exists(LOCAL_PREFABS_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LOCAL_PREFABS_PATH))
		if parsed is Dictionary and parsed.get("prefabs", []) is Array:
			for prefab in parsed.prefabs:
				if prefab is Dictionary and prefab.get("items", []) is Array and not str(prefab.get("name", "")).is_empty():
					_prefabs.append(prefab.duplicate(true))
	_refresh_prefab_picker()

func _refresh_prefab_picker() -> void:
	if not is_instance_valid(_prefab_picker): return
	_prefab_picker.clear()
	for prefab in _prefabs:
		_prefab_picker.add_item(str(prefab.get("name", "Prefab")))
		_prefab_picker.set_item_metadata(_prefab_picker.item_count - 1, prefab.duplicate(true))
	if _prefab_picker.item_count > 0: _prefab_picker.select(0)

func _save_selected_prefab() -> void:
	if not is_instance_valid(_view): return
	var selected_ids: Array = _view.call("editor_get_selected_ids")
	if selected_ids.is_empty() and not _selected.is_empty(): selected_ids = [str(_selected.get("id", ""))]
	var entries: Array[Dictionary] = []
	var positions: Array[Vector2] = []
	for object_id_value in selected_ids:
		var object_id := str(object_id_value)
		var found := false
		for road in _draft.get("roads", []):
			if not road is Dictionary or str(road.get("id", "")) != object_id: continue
			entries.append({"kind":"road","data":road.duplicate(true)})
			for point in road.get("points", []):
				if point is Dictionary: positions.append(Vector2(float(point.get("x", 0.5)), float(point.get("z", point.get("y", 0.5)))))
			found = true
			break
		if found: continue
		for scene_item in _draft.get("sceneObjects", []):
			if scene_item is Dictionary and str(scene_item.get("id", "")) == object_id:
				entries.append({"kind":"scene","data":scene_item.duplicate(true)})
				positions.append(Vector2(float(scene_item.get("x", 0.5)), float(scene_item.get("z", 0.5))))
				found = true
				break
		if found: continue
		for decoration in _draft.get("decorations", []):
			if decoration is Dictionary and str(decoration.get("id", "")) == object_id:
				entries.append({"kind":"scene","data":{"id":object_id,"kind":"decoration","asset":decoration.get("asset","tree"),"x":decoration.get("x",0.5),"z":decoration.get("z",decoration.get("y",0.5)),"scale":decoration.get("scale",1.0),"rotation":decoration.get("rotation",0.0)}})
				positions.append(Vector2(float(decoration.get("x", 0.5)), float(decoration.get("z", decoration.get("y", 0.5)))))
				found = true
				break
		if not found:
			var node: Node3D = _view.call("_find_editor_object", object_id)
			if node != null:
				var object_data: Dictionary = _view.call("_editor_object_data", node)
				if str(object_data.get("kind", "")) == "lamp":
					entries.append({"kind":"scene","data":{"id":object_id,"kind":"lamp","asset":"lamp","x":object_data.get("x",0.5),"z":object_data.get("z",0.5),"scale":object_data.get("scale",1.0),"rotation":object_data.get("rotation",0.0),"light":object_data.get("light",{})}})
					positions.append(Vector2(float(object_data.get("x", 0.5)), float(object_data.get("z", 0.5))))
	if entries.is_empty() or positions.is_empty():
		_set_status("Seleccioná uno o más caminos, decoraciones o farolas para guardarlos como prefab.", true)
		return
	var center := Vector2.ZERO
	for position in positions: center += position
	center /= float(positions.size())
	var prefab_items: Array[Dictionary] = []
	for entry in entries:
		var data: Dictionary = entry.data
		if str(entry.kind) == "road":
			var prefab_points: Array[Dictionary] = []
			for point in data.get("points", []):
				if not point is Dictionary: continue
				prefab_points.append({"dx":(float(point.get("x",0.5))-center.x)*42.64,"dz":(float(point.get("z",point.get("y",0.5)))-center.y)*26.9})
			prefab_items.append({"kind":"road","roadKind":data.get("kind","secondary"),"material":data.get("material","cobble"),"width":data.get("width",1.1),"points":prefab_points})
		else:
			var item := {"kind":data.get("kind","decoration"),"asset":data.get("asset","tree"),"dx":(float(data.get("x",0.5))-center.x)*42.64,"dz":(float(data.get("z",data.get("y",0.5)))-center.y)*26.9,"scale":data.get("scale",1.0),"rotation":data.get("rotation",0.0)}
			if item.kind == "lamp": item["light"] = data.get("light",{}).duplicate(true)
			prefab_items.append(item)
	var name := _prefab_name.text.strip_edges()
	if name.is_empty(): name = "Prefab %d" % (_prefabs.size() + 1)
	_prefabs.append({"id":"prefab-%s" % str(Time.get_ticks_usec()),"name":name,"items":prefab_items})
	var file := FileAccess.open(LOCAL_PREFABS_PATH, FileAccess.WRITE)
	if file == null:
		_prefabs.pop_back()
		_set_status("No se pudo guardar el catálogo local de prefabs.", true)
		return
	file.store_string(JSON.stringify({"version":1,"prefabs":_prefabs}, "  ", true, true))
	file.close()
	_prefab_name.clear()
	_refresh_prefab_picker()
	_set_status("Prefab guardado en este dispositivo. Contiene %d elementos." % prefab_items.size())

func _place_selected_prefab() -> void:
	if not is_instance_valid(_view) or _prefab_picker.item_count == 0: return
	var prefab: Variant = _prefab_picker.get_item_metadata(_prefab_picker.selected)
	if not prefab is Dictionary: return
	_view.call("set_editor_prefab", prefab)
	_view.call("set_editor_tool", "prefab")
	_set_status("Prefab «%s» listo. Tocá el terreno para colocarlo; podés repetir la colocación." % str(prefab.get("name", "Prefab")))

func _activate_terrain_tool() -> void:
	if not is_instance_valid(_view): return
	var modes := ["raise", "lower", "flatten", "smooth", "paint"]
	var mode_index := clampi(_terrain_mode_picker.selected, 0, modes.size() - 1)
	var mode := str(modes[mode_index])
	_view.call("set_editor_terrain_brush", mode, _terrain_radius_field.value, _terrain_strength_field.value, _terrain_material_picker.get_selected_id())
	_view.call("set_editor_tool", "terrain_" + mode)
	_set_status("Brocha de terreno activa: %s · radio %.1f m · intensidad %.2f." % [_terrain_mode_picker.get_item_text(mode_index).to_lower(), _terrain_radius_field.value, _terrain_strength_field.value])

func _set_road_width(value: float) -> void:
	_road_width = value
	if is_instance_valid(_view): _view.call("set_editor_road_style", _road_kind_from_picker(), _road_material_from_picker(), value)

func _road_kind_from_picker() -> String:
	return "main" if _road_kind_picker.selected == 0 else "trail" if _road_kind_picker.selected == 2 else "secondary"

func _road_material_from_picker() -> String:
	return "dirt" if _road_material_picker.selected == 0 else "stone" if _road_material_picker.selected == 1 else "cobble"

func _apply_road_properties() -> void:
	if str(_selected.get("kind", "")) != "road":
		return
	var before := _draft.duplicate(true)
	_view.call("set_editor_road_properties", str(_selected.get("id", "")), _road_kind_from_picker(), _road_material_from_picker(), _road_width_field.value)
	_record_undo(before)
	_mount_current_draft()

func _select_preview_time(index: int) -> void:
	if not is_instance_valid(_view): return
	if index == 0:
		_view.call("set_editor_preview_hour", -1.0)
		_hour_slider.editable = false
	elif index == 1:
		_hour_slider.editable = true
		_hour_slider.value = 12.0
		_view.call("set_editor_preview_hour", 12.0)
	else:
		_hour_slider.editable = true
		_hour_slider.value = 22.0
		_view.call("set_editor_preview_hour", 22.0)

func _preview_hour_changed(value: float) -> void:
	if is_instance_valid(_view): _view.call("set_editor_preview_hour", value)
	if is_instance_valid(_preview_time) and _preview_time.selected == 0:
		_preview_time.select(1)

func _apply_lamp_light() -> void:
	if str(_selected.get("kind", "")) != "lamp": return
	var before := _draft.duplicate(true)
	_view.call("set_editor_lamp_light", str(_selected.get("id", "")), _lamp_color.text, _lamp_intensity.value, _lamp_distance.value)
	_record_undo(before)

func _toggle_layer(visible: bool, layer: String) -> void:
	if not is_instance_valid(_view): return
	var before := _draft.duplicate(true)
	_view.call("set_editor_layer_visible", layer, visible)
	_record_undo(before)

func _apply_layers() -> void:
	var editor: Dictionary = _draft.get("editor", {}) if _draft.get("editor", {}) is Dictionary else {}
	var layers: Dictionary = editor.get("layers", {}) if editor.get("layers", {}) is Dictionary else {}
	for layer in _layer_checks.keys():
		var check := _layer_checks[layer] as CheckButton
		var visible := bool(layers.get(layer, true))
		check.set_pressed_no_signal(visible)
		_view.call("set_editor_layer_visible", layer, visible)

func _load_history() -> void:
	_request_admin("history", "/api/editor/layout?history=1", HTTPClient.METHOD_GET, null)

func _show_history(data: Dictionary) -> void:
	var versions: Array = data.get("versions", []) if data.get("versions", []) is Array else []
	var old_content := _history_dialog.get_node_or_null("Versiones")
	if old_content != null:
		_history_dialog.remove_child(old_content)
		old_content.queue_free()
	var content := VBoxContainer.new()
	content.name = "Versiones"
	content.custom_minimum_size = Vector2(480, 360)
	content.add_child(_muted_label("Elegí una versión para preparar su restauración. La restauración crea una revisión nueva."))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	for version in versions:
		if not version is Dictionary: continue
		var version_id := str(version.get("id", ""))
		var revision := int(version.get("revision", -1))
		var created := str(version.get("createdAt", ""))
		var button := Button.new()
		button.text = "Revisión %d · %s · %s KB" % [revision, created, str(roundi(float(version.get("size", 0)) / 1024.0))]
		button.pressed.connect(_choose_restore.bind(version_id, revision))
		rows.add_child(button)
	_history_dialog.add_child(content)
	_history_dialog.popup_centered(Vector2i(560, 440))

func _choose_restore(revision_id: String, revision: int) -> void:
	_selected_revision_id = revision_id
	_selected_revision_number = revision
	_history_dialog.hide()
	_restore_dialog.dialog_text = "Se creará una revisión nueva basada en la revisión %d. ¿Continuar?" % revision
	_restore_dialog.popup_centered()

func _restore_selected_revision() -> void:
	if _selected_revision_id.is_empty(): return
	var headers := PackedStringArray(["If-Match: \"%d\"" % _server_revision])
	_request_admin("restore", "/api/editor/layout?restore=" + _selected_revision_id.uri_encode(), HTTPClient.METHOD_POST, null, headers)

func _publish_layout() -> void:
	if not _server_layout_loaded or _server_revision < 0:
		_set_status("No hay una revisión compartida cargada; publicar está deshabilitado.", true)
		return
	_admin_secret = _secret_input.text.strip_edges()
	var payload := _draft.duplicate(true)
	payload["revision"] = _server_revision
	var headers := PackedStringArray(["If-Match: \"%d\"" % _server_revision])
	_publish_button.disabled = true
	_request_admin("publish", "/api/editor/layout", HTTPClient.METHOD_POST, payload, headers)
	_set_status("Publicando contra la revisión %d…" % _server_revision)

func _request_admin(action: String, path: String, method: int, payload: Variant, headers: PackedStringArray = PackedStringArray()) -> void:
	_admin_secret = _secret_input.text.strip_edges()
	var request_id: int = EtheriaAPI.request_admin_json(path, method, payload, _admin_secret, headers)
	_request_actions[request_id] = action

func _request(action: String, path: String) -> void:
	var request_id: int = EtheriaAPI.request_web_json(path)
	_request_actions[request_id] = action

func _on_api_completed(request_id: int, result: int, status_code: int, data: Variant, headers: PackedStringArray) -> void:
	if not _request_actions.has(request_id): return
	var action := str(_request_actions[request_id])
	_request_actions.erase(request_id)
	var ok := result == HTTPRequest.RESULT_SUCCESS and status_code >= 200 and status_code < 300
	match action:
		"snapshot":
			if ok and data is Dictionary: _set_snapshot(data)
			else: _set_status(_error_text(data, "No se pudo cargar la ciudad del jugador."), true)
		"layout":
			if ok and data is Dictionary:
				_draft = data.duplicate(true)
				_server_revision = int(_draft.get("revision", 0))
				_server_layout_loaded = true
				_layout_ready = true
				_load_recovery_state()
				_try_mount_view()
				_update_revision_text()
				_publish_button.disabled = false
			else:
				_layout_ready = true
				_try_mount_view()
				_set_status(_error_text(data, "No se pudo cargar el diseño publicado. Se muestra la copia local solo para inspección."), true)
		"history":
			if ok and data is Dictionary: _show_history(data)
			else: _set_status(_error_text(data, "No se pudo consultar el historial. Revisá la clave admin."), true)
		"publish", "restore":
			_publish_button.disabled = false
			if ok and data is Dictionary:
				_draft = data.duplicate(true)
				_server_revision = int(_draft.get("revision", _server_revision + 1))
				_server_layout_loaded = true
				_undo_stack.clear()
				_redo_stack.clear()
				_save_local_draft()
				_mount_current_draft()
				_set_status("Revisión %d publicada en PostgreSQL." % _server_revision)
			elif status_code == 409 and data is Dictionary:
				var latest := int(data.get("currentRevision", _server_revision))
				_set_status("Conflicto: el servidor está en revisión %d. El borrador quedó intacto; copiá o exportá antes de recargar." % latest, true)
			else:
				_set_status(_error_text(data, "No se pudo publicar el diseño."), true)
			_update_revision_text()

func _error_text(data: Variant, fallback: String) -> String:
	if data is Dictionary:
		var message := str(data.get("message", data.get("error", "")))
		var issues: Array = data.get("issues", []) if data.get("issues", []) is Array else []
		if not issues.is_empty(): message += " · " + " / ".join(PackedStringArray(issues.slice(0, 3)))
		if not message.is_empty(): return message
	return fallback

func _save_local_draft() -> void:
	if _draft.is_empty(): return
	var wrapper := {"baseRevision": _server_revision, "layout": _draft, "savedAt": Time.get_datetime_string_from_system(true)}
	var file := FileAccess.open(LOCAL_DRAFT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(wrapper, "", true, true))
		file.close()
	if is_instance_valid(_recovery_button): _recovery_button.visible = FileAccess.file_exists(LOCAL_DRAFT_PATH)

func _load_recovery_state() -> void:
	if not FileAccess.file_exists(LOCAL_DRAFT_PATH): return
	if is_instance_valid(_recovery_button): _recovery_button.visible = true

func _recover_local_draft() -> void:
	if not FileAccess.file_exists(LOCAL_DRAFT_PATH): return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LOCAL_DRAFT_PATH))
	if not parsed is Dictionary or not parsed.get("layout") is Dictionary:
		_set_status("El borrador local está dañado y no se cargó.", true)
		return
	var wrapper: Dictionary = parsed
	var before := _draft.duplicate(true)
	_draft = wrapper.layout.duplicate(true)
	var base_revision := int(wrapper.get("baseRevision", -1))
	_draft["revision"] = base_revision
	if _server_layout_loaded and base_revision != _server_revision:
		_set_status("Borrador recuperado desde revisión %d; el servidor está en %d. Revisá y compará antes de publicar." % [base_revision, _server_revision], true)
	else:
		_set_status("Borrador local recuperado.")
	_mount_current_draft()
	_record_undo(before)
	_publish_button.disabled = not _server_layout_loaded

func _copy_draft() -> void:
	if _draft.is_empty(): return
	DisplayServer.clipboard_set(JSON.stringify(_draft, "", true, true))
	_set_status("JSON del borrador copiado al portapapeles.")

func _update_revision_text() -> void:
	if not is_instance_valid(_revision_label): return
	_revision_label.text = "Revisión %d%s" % [_server_revision if _server_revision >= 0 else int(_draft.get("revision", 0)), " · borrador" if not _undo_stack.is_empty() else ""]

func _set_status(message: String, is_error: bool = false) -> void:
	if not is_instance_valid(_status): return
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#ff9a80") if is_error else Color("#c6d1c5"))

func _layout_label() -> void:
	if is_instance_valid(_revision_label): _update_revision_text()

func _section_label(text_value: String) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_color_override("font_color", Color("#dbbd79"))
	label.add_theme_font_size_override("font_size", 13)
	return label

func _muted_label(text_value: String) -> Label:
	var label := Label.new()
	label.text = text_value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#aab9af"))
	return label

func _number_field(parent: VBoxContainer, label_text: String, minimum: float, maximum: float, step: float, suffix: String = "") -> SpinBox:
	var row := HBoxContainer.new()
	var label := _muted_label(label_text)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	spin.suffix = suffix
	spin.custom_minimum_size.x = 112
	row.add_child(spin)
	parent.add_child(row)
	return spin

func _tool_button(text_value: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text_value
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 34
	button.pressed.connect(callback)
	return button

func _toolbar_button(text_value: String, callback: Callable) -> Button:
	var button := _tool_button(text_value, callback)
	button.custom_minimum_size = Vector2(68, 34)
	return button

func _panel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("#715d34")
	style.set_border_width_all(1)
	style.content_margin_left = 7
	style.content_margin_right = 7
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	return style

func _with_margin(control: Control, horizontal: int, vertical: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", horizontal)
	margin.add_theme_constant_override("margin_right", horizontal)
	margin.add_theme_constant_override("margin_top", vertical)
	margin.add_theme_constant_override("margin_bottom", vertical)
	margin.add_child(control)
	return margin
