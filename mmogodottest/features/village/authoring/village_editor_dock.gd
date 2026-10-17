@tool
extends VBoxContainer

const AUTHORING_SCENE := "res://features/village/authoring/village_authoring.tscn"
const SAMPLE_ORC := "res://assets/layout/authoring_samples/orc_village.json"
const SAMPLE_HUMAN := "res://assets/layout/authoring_samples/human_village.json"
const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")
const ASSET_PREVIEW_SCRIPT := preload("res://features/village/authoring/village_asset_preview.gd")
const HUD_PREVIEW_SCENE := preload("res://features/village/ui/village_hud.tscn")
var HUD_SKIN: EtheriaHudSkin = preload("res://assets/layout/etheria_hud_skin.tres")
const HUD_SKIN_PATH := "res://assets/layout/etheria_hud_skin.tres"
const BUILDING_TYPES := ["TOWN_HALL", "BARRACKS", "FARM", "QUARRY", "GOLD_MINE", "STABLE", "ALLIANCE_CENTER", "LIBRARY", "STORAGE", "LUMBER_MILL", "MARKET", "TOWER"]
const TOOLS := ["select", "road", "decoration", "lamp", "npc_spawn", "ambient_effect", "virtual_building", "prefab", "eraser", "terrain_raise", "terrain_lower", "terrain_flatten", "terrain_smooth", "terrain_paint"]
const DECORATIONS := ["tree", "bush", "garden", "tree_round", "hedge", "market_stall", "stall_red", "stall_green", "fountain", "banner", "banner_red", "banner_green", "barrel", "crate", "cart", "well", "house"]
const DECORATION_LABELS := {"tree": "Árbol", "bush": "Arbusto", "garden": "Jardín", "tree_round": "Árbol frondoso", "hedge": "Seto", "market_stall": "Puesto según raza", "stall_red": "Puesto rojo", "stall_green": "Puesto verde", "fountain": "Fuente", "banner": "Estandarte según raza", "banner_red": "Estandarte rojo", "banner_green": "Estandarte verde", "barrel": "Barril", "crate": "Caja", "cart": "Carro", "well": "Pozo", "house": "Casa"}

var _plugin: EditorPlugin
var _root: Node
var _request: HTTPRequest
var _file_dialog: FileDialog
var _status: Label
var _web_url: LineEdit
var _admin_secret: LineEdit
var _history: OptionButton
var _model_search: LineEdit
var _models: OptionButton
var _model_preview: SubViewportContainer
var _model_metadata: Label
var _race: OptionButton
var _level: SpinBox
var _tool: OptionButton
var _decoration: OptionButton
var _npc_type: OptionButton
var _effect_type: OptionButton
var _effect_intensity: SpinBox
var _building_type: OptionButton
var _wall_width: SpinBox
var _wall_depth: SpinBox
var _gate_side: OptionButton
var _gate_offset: SpinBox
var _plaza_enabled: CheckBox
var _plaza_width: SpinBox
var _plaza_depth: SpinBox
var _sun: SpinBox
var _ambient: SpinBox
var _windows: SpinBox
var _lanterns: SpinBox
var _shadows: CheckBox
var _hour: SpinBox
var _real_time: CheckBox
var _test_cycle: CheckBox
var _cycle_duration: OptionButton
var _brush_radius: SpinBox
var _brush_strength: SpinBox
var _terrain_material: OptionButton
var _scale: SpinBox
var _rotation: SpinBox
var _decoration_milestone: SpinBox
var _locked: CheckBox
var _selected_summary: Label
var _lamp_color: ColorPickerButton
var _lamp_intensity: SpinBox
var _lamp_distance: SpinBox
var _prefab_name: LineEdit
var _prefab_picker: OptionButton
var _snap_to_grid: CheckBox
var _prefabs: Array[Dictionary] = []
var _syncing := false
var _layer_checks: Dictionary = {}
var _web_request_kind := ""
var _pending_publish: Dictionary = {}
var _published_revision := -1
var _known_revision := -1
var _conflict_revision := -1
var _published_hash := ""
var _model_files: Array[Dictionary] = []
var _hud_preview_container: SubViewportContainer
var _hud_preview_viewport: SubViewport
var _hud_preview_root: Control
var _hud_preview_format: OptionButton
var _studio_fixture: OptionButton
var _studio_context: Label
var _hud_preview_signature := -1
var _hud_preview_elapsed := 0.0

func configure(plugin: EditorPlugin) -> void:
	_plugin = plugin
	set_process(true)
	if _request != null:
		return
	_request = HTTPRequest.new()
	_request.timeout = 30.0
	add_child(_request)
	_request.request_completed.connect(_on_request_completed)
	_file_dialog = FileDialog.new()
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.filters = PackedStringArray(["*.json ; Diseño de aldea JSON"])
	_file_dialog.file_selected.connect(_on_file_selected)
	add_child(_file_dialog)
	_build_interface()
	_refresh_model_catalog()
	_load_prefabs()
	_set_status("Etheria Studio listo. Editá las escenas canónicas; Guardar sincroniza la escena y su JSON derivado.")

func set_active_root(root: Node) -> void:
	_root = root
	if is_instance_valid(_root):
		_sync_controls_from_layout()
		_refresh_selection()
		_update_studio_context()

func _build_interface() -> void:
	custom_minimum_size.x = 300.0
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var heading := Label.new()
	heading.text = "ETHERIA STUDIO · EDITOR VISUAL"
	heading.add_theme_font_size_override("font_size", 15)
	add_child(heading)
	var open_button := Button.new()
	open_button.text = "Abrir escena visual"
	open_button.pressed.connect(func() -> void: _plugin.open_authoring_scene())
	add_child(open_button)
	var refresh_button := Button.new()
	refresh_button.text = "Actualizar selección"
	refresh_button.pressed.connect(_refresh_selection)
	add_child(refresh_button)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.y = 42.0
	add_child(_status)
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(tabs)
	_build_studio_tab(tabs)
	_build_layout_tab(tabs)
	_build_objects_tab(tabs)
	_build_terrain_tab(tabs)
	_build_world_tab(tabs)
	_build_hud_tab(tabs)
	tabs.current_tab = 0

func _build_studio_tab(tabs: TabContainer) -> void:
	var page := _new_tab(tabs, "Studio")
	_section(page, "ESCENAS CANÓNICAS")
	var help := Label.new()
	help.text = "Abrí y editá los recursos reales del juego en el editor normal de Godot. El HUD, chat, aldea y World Map mantienen sus jerarquías editables; el código enlaza datos y acciones."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(help)
	var scenes := [
		["Aldea · escena de autoría", AUTHORING_SCENE],
		["HUD · composición original", "res://features/village/ui/village_hud.tscn"],
		["Chat · composición original", "res://features/chat/ui/chat_drawer.tscn"],
		["World Map · renderer de chunks", "res://features/worldmap/world_map_view.tscn"],
		["Pantalla de acceso", "res://app/auth_screen.tscn"],
		["Shell del juego", "res://app/game_shell.tscn"],
		["Aplicación completa", "res://app/app.tscn"]
	]
	for entry in scenes:
		var button := Button.new()
		button.text = str(entry[0])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_open_canonical_scene.bind(str(entry[1])))
		page.add_child(button)
	_studio_context = Label.new()
	_studio_context.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_studio_context.custom_minimum_size.y = 38.0
	page.add_child(_studio_context)
	var validate_button := Button.new()
	validate_button.text = "Validar escena, IDs y assets"
	validate_button.pressed.connect(_validate_active_design)
	page.add_child(validate_button)
	var save_button := Button.new()
	save_button.text = "Guardar escena y JSON local"
	save_button.pressed.connect(_save_source_file)
	page.add_child(save_button)
	_section(page, "VISTA PREVIA DE INTERFAZ")
	_studio_fixture = OptionButton.new()
	_studio_fixture.add_item("Aldea de muestra · colas activas")
	_studio_fixture.add_item("Aldea de muestra · colas vacías")
	_studio_fixture.add_item("Aldea de muestra · almacenes llenos")
	_studio_fixture.item_selected.connect(func(_index: int) -> void: _refresh_hud_preview())
	page.add_child(_studio_fixture)
	_hud_preview_format = OptionButton.new()
	_hud_preview_format.add_item("Móvil vertical · 390 × 844")
	_hud_preview_format.add_item("Móvil horizontal · 844 × 390")
	_hud_preview_format.add_item("Escritorio · 1280 × 720")
	_hud_preview_format.item_selected.connect(_set_hud_preview_format)
	page.add_child(_hud_preview_format)
	var preview_hint := Label.new()
	preview_hint.text = "La pestaña HUD muestra el recurso canónico con datos de prueba temporales. Estos fixtures solo existen mientras inspeccionás el editor."
	preview_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(preview_hint)
	_update_studio_context()

func _open_canonical_scene(scene_path: String) -> void:
	_plugin.open_canonical_scene(scene_path)

func _update_studio_context() -> void:
	if not is_instance_valid(_studio_context):
		return
	var edited := EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited):
		_studio_context.text = "Escena: ninguna · seleccioná una escena para ver su estado."
		return
	var origin := "escena original" if _root == edited else "instancia dentro de la escena"
	var scene_path := edited.scene_file_path if not edited.scene_file_path.is_empty() else "sin guardar"
	_studio_context.text = "Editando %s · %s\nRaíz inspeccionada: %s" % [origin, scene_path, _root.name if is_instance_valid(_root) else edited.name]

func _validate_active_design() -> void:
	var issues := PackedStringArray()
	var edited := EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited):
		_set_status("No hay una escena abierta para validar.")
		return
	if edited.scene_file_path.is_empty() or not ResourceLoader.exists(edited.scene_file_path):
		issues.append("La escena actual no tiene una ruta canónica guardada.")
	if is_instance_valid(_root) and _root.has_method("get_layout_data"):
		var layout: Dictionary = _root.call("get_layout_data", true)
		issues.append_array(VillageLayoutCodec.validate(layout))
		var object_ids: Dictionary = {}
		for node in _root.find_children("*", "Node3D", true, false):
			if not node.has_meta("editor_object"):
				continue
			var data: Dictionary = node.get_meta("editor_object")
			var object_id := str(data.get("id", ""))
			if object_id.is_empty():
				issues.append("Objeto de autoría sin ID estable: %s" % node.name)
			elif object_ids.has(object_id):
				issues.append("ID de objeto duplicado: %s" % object_id)
			else:
				object_ids[object_id] = true
		var missing_assets := PackedStringArray()
		_collect_missing_assets(layout, missing_assets)
		issues.append_array(missing_assets)
	if issues.is_empty():
		_set_status("Validación correcta · escena y referencias disponibles.")
	else:
		_set_status("Validación encontró %d problema(s):\n%s" % [issues.size(), "\n".join(issues)])

func _collect_missing_assets(value: Variant, issues: PackedStringArray) -> void:
	if value is Dictionary:
		for item in value.values():
			_collect_missing_assets(item, issues)
	elif value is Array:
		for item in value:
			_collect_missing_assets(item, issues)
	elif value is String and value.begins_with("res://") and not ResourceLoader.exists(value):
		if not issues.has("Asset no encontrado: " + value):
			issues.append("Asset no encontrado: " + value)

func _process(delta: float) -> void:
	if _hud_preview_root == null:
		return
	_hud_preview_elapsed += delta
	if _hud_preview_elapsed < 0.25:
		return
	_hud_preview_elapsed = 0.0
	var signature := _hud_skin_signature()
	if signature != _hud_preview_signature:
		_refresh_hud_preview()

func _hud_skin_signature() -> int:
	var parts := PackedStringArray()
	for property in HUD_SKIN.get_property_list():
		var property_name := str(property.get("name", ""))
		if property_name in ["resource_name", "resource_path", "resource_local_to_scene", "script"]:
			continue
		if (int(property.get("usage", 0)) & PROPERTY_USAGE_EDITOR) == 0:
			continue
		var value: Variant = HUD_SKIN.get(property_name)
		parts.append(property_name + "=" + str(value))
	return hash("|".join(parts))

func _build_hud_tab(tabs: TabContainer) -> void:
	var page := _new_tab(tabs, "HUD")
	_section(page, "TALLER VISUAL DEL HUD")
	var help := Label.new()
	help.text = "Vista previa del HUD real con una ciudad de muestra. Asigná texturas importadas del FileSystem a los campos Texture2D del Inspector para cambiar iconos y marcos; también podés editar paleta, opacidad, tipografía y tamaños. Los cambios se reflejan aquí sin iniciar sesión ni conectar la API."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color", Color("#d4c7a6"))
	page.add_child(help)
	var inspector_button := Button.new()
	inspector_button.text = "Editar assets, colores y estilo…"
	inspector_button.pressed.connect(func() -> void: EditorInterface.inspect_object(HUD_SKIN))
	page.add_child(inspector_button)
	var save_button := Button.new()
	save_button.text = "Guardar perfil HUD"
	save_button.pressed.connect(_save_hud_skin)
	page.add_child(save_button)
	var scale_row := HBoxContainer.new()
	page.add_child(scale_row)
	_add_hud_slider(scale_row, "Escala", "ui_scale", 0.75, 1.35, 0.05)
	_add_hud_slider(scale_row, "Iconos", "icon_scale", 0.75, 1.75, 0.05)
	var queue_row := HBoxContainer.new()
	page.add_child(queue_row)
	_add_hud_slider(queue_row, "Opacidad cola", "queue_opacity", 0.15, 1.0, 0.05)
	_add_hud_slider(queue_row, "Alto cola", "queue_height", 48.0, 100.0, 1.0)
	var layout_row := HBoxContainer.new()
	page.add_child(layout_row)
	_add_hud_slider(layout_row, "Alto superior", "topnav_height", 48.0, 100.0, 1.0)
	_add_hud_slider(layout_row, "Alto inferior", "bottomnav_height", 52.0, 100.0, 1.0)
	var typography_row := HBoxContainer.new()
	page.add_child(typography_row)
	_add_hud_slider(typography_row, "Tamaño de texto", "font_scale", 0.75, 1.5, 0.05)
	_add_hud_slider(typography_row, "Opacidad superior", "topnav_opacity", 0.15, 1.0, 0.05)
	var opacity_row := HBoxContainer.new()
	page.add_child(opacity_row)
	_add_hud_slider(opacity_row, "Opacidad recursos", "resource_opacity", 0.15, 1.0, 0.05)
	_add_hud_slider(opacity_row, "Opacidad navegación", "bottomnav_opacity", 0.15, 1.0, 0.05)
	_add_hud_slider(opacity_row, "Opacidad paneles", "popup_opacity", 0.15, 1.0, 0.05)
	var rail_row := HBoxContainer.new()
	page.add_child(rail_row)
	_add_hud_slider(rail_row, "Opacidad columna flotante", "side_rail_opacity", 0.15, 1.0, 0.05)
	var rail_background := CheckBox.new()
	rail_background.text = "Mostrar fondo de la columna flotante"
	rail_background.button_pressed = HUD_SKIN.side_rail_background_enabled
	rail_background.toggled.connect(func(enabled: bool) -> void:
		HUD_SKIN.side_rail_background_enabled = enabled
		_refresh_hud_preview()
	)
	page.add_child(rail_background)
	var color_row := HBoxContainer.new()
	page.add_child(color_row)
	_add_hud_color_picker(color_row, "Topnav", "topnav_color")
	_add_hud_color_picker(color_row, "Colas", "queue_color")
	_add_hud_color_picker(color_row, "Navegación", "bottomnav_color")
	var panel_color_row := HBoxContainer.new()
	page.add_child(panel_color_row)
	_add_hud_color_picker(panel_color_row, "Recursos", "resource_color")
	_add_hud_color_picker(panel_color_row, "Paneles", "popup_color")
	_add_hud_color_picker(panel_color_row, "Rail", "side_rail_color")
	var palette_row := HBoxContainer.new()
	page.add_child(palette_row)
	_add_hud_color_picker(palette_row, "Acento", "accent_color")
	_add_hud_color_picker(palette_row, "Texto", "text_color")
	_add_hud_color_picker(palette_row, "Borde", "frame_border_color")
	var state_color_row := HBoxContainer.new()
	page.add_child(state_color_row)
	_add_hud_color_picker(state_color_row, "Botón activo", "navigation_active_color")
	_add_hud_color_picker(state_color_row, "Botón normal", "navigation_idle_color")
	_add_hud_color_picker(state_color_row, "Fondo de progreso", "queue_track_color")
	_hud_preview_container = SubViewportContainer.new()
	_hud_preview_container.name = "Vista previa interactiva del HUD"
	_hud_preview_container.stretch = true
	_hud_preview_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_preview_container.custom_minimum_size = Vector2(240.0, 0.0)
	_hud_preview_container.resized.connect(_layout_hud_preview)
	page.add_child(_hud_preview_container)
	_hud_preview_viewport = SubViewport.new()
	_hud_preview_viewport.name = "Viewport de prueba · móvil"
	_hud_preview_viewport.size = Vector2i(390, 844)
	_hud_preview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_hud_preview_viewport.gui_embed_subwindows = true
	_hud_preview_container.add_child(_hud_preview_viewport)
	_hud_preview_root = Control.new()
	_hud_preview_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_preview_viewport.add_child(_hud_preview_root)
	_refresh_hud_preview()

func _add_hud_slider(parent: HBoxContainer, label_text: String, property_name: String, minimum: float, maximum: float, step: float) -> void:
	var group := VBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(group)
	var label := Label.new()
	label.text = label_text
	group.add_child(label)
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step
	slider.value = float(HUD_SKIN.get(property_name))
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(func(value: float) -> void:
		HUD_SKIN.set(property_name, value)
		_refresh_hud_preview()
	)
	group.add_child(slider)

func _add_hud_color_picker(parent: HBoxContainer, label_text: String, property_name: String) -> void:
	var group := VBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(group)
	var label := Label.new()
	label.text = label_text
	group.add_child(label)
	var picker := ColorPickerButton.new()
	var initial_color: Variant = HUD_SKIN.get(property_name)
	if initial_color is Color:
		picker.color = initial_color
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.color_changed.connect(func(color: Color) -> void:
		HUD_SKIN.set(property_name, color)
		_refresh_hud_preview()
	)
	group.add_child(picker)

func _set_hud_preview_format(index: int) -> void:
	if not is_instance_valid(_hud_preview_viewport):
		return
	var sizes := [Vector2i(390, 844), Vector2i(844, 390), Vector2i(1280, 720)]
	var selected_size: Vector2i = sizes[clampi(index, 0, sizes.size() - 1)]
	_hud_preview_viewport.size = selected_size
	_layout_hud_preview()
	_refresh_hud_preview()

func _layout_hud_preview() -> void:
	if not is_instance_valid(_hud_preview_container) or not is_instance_valid(_hud_preview_viewport):
		return
	var ratio := float(_hud_preview_viewport.size.y) / maxf(1.0, float(_hud_preview_viewport.size.x))
	var preview_width := maxf(_hud_preview_container.size.x, _hud_preview_container.custom_minimum_size.x)
	_hud_preview_container.custom_minimum_size.y = preview_width * ratio

func _refresh_hud_preview() -> void:
	if not is_instance_valid(_hud_preview_root) or not is_instance_valid(_hud_preview_viewport):
		return
	for child in _hud_preview_root.get_children():
		_hud_preview_root.remove_child(child)
		child.queue_free()
	var backdrop := ColorRect.new()
	backdrop.name = "Fondo de muestra"
	backdrop.color = Color("#29432f")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_preview_root.add_child(backdrop)
	var hud := HUD_PREVIEW_SCENE.instantiate() as Control
	hud.name = "HUD real · vista previa"
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_preview_root.add_child(hud)
	var now := Time.get_unix_time_from_system()
	var fixture_index := _studio_fixture.selected if is_instance_valid(_studio_fixture) else 0
	var sample_resources := {"gold": 2450, "wood": 1860, "stone": 1290, "food": 2130, "gems": 18}
	if fixture_index == 2:
		sample_resources = {"gold": 8000, "wood": 8000, "stone": 7000, "food": 9000, "gems": 18}
	var sample_city := {
		"id": "hud-workshop-city",
		"name": "Puerto de Roble",
		"worldId": "Taller local",
		"resources": sample_resources,
		"storage": {"maxGold": 8000, "maxWood": 8000, "maxStone": 7000, "maxFood": 9000},
		"production": {"goldPerHour": 114, "woodPerHour": 114, "stonePerHour": 80, "foodPerHour": 87}
	}
	var sample_player := {"id": "hud-workshop-player", "name": "Comandante de prueba", "heraldry": {}}
	var queue_build: Array = []
	var queue_research: Array = []
	var queue_training: Array = []
	if fixture_index != 1:
		queue_build = [{"id": "sample-build", "buildingType": "QUARRY", "targetLevel": 3, "startedAt": Time.get_datetime_string_from_unix_time(int(now - 900.0)), "completesAt": Time.get_datetime_string_from_unix_time(int(now + 2700.0))}]
		queue_research = [{"id": "sample-research", "techId": "Masonry", "targetLevel": 2, "startedAt": Time.get_datetime_string_from_unix_time(int(now - 1500.0)), "completesAt": Time.get_datetime_string_from_unix_time(int(now + 3900.0))}]
		queue_training = [{"id": "sample-training", "unitType": "WARRIOR", "count": 12, "startedAt": Time.get_datetime_string_from_unix_time(int(now - 300.0)), "completesAt": Time.get_datetime_string_from_unix_time(int(now + 1200.0))}]
	var snapshot := {
		"city": {
			"buildQueues": queue_build,
			"researchQueue": queue_research,
			"trainingQueues": queue_training
		}
	}
	hud.call("configure", sample_city, sample_player, "Taller local", snapshot)
	_hud_preview_signature = _hud_skin_signature()

func _save_hud_skin() -> void:
	var error := ResourceSaver.save(HUD_SKIN, HUD_SKIN_PATH)
	_set_status("Perfil HUD guardado en %s." % HUD_SKIN_PATH if error == OK else "No se pudo guardar el perfil HUD (%s)." % error)

func _new_tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 6)
	content.add_theme_constant_override("margin_left", 8)
	content.add_theme_constant_override("margin_right", 8)
	scroll.add_child(content)
	tabs.add_child(scroll)
	return content

func _build_layout_tab(tabs: TabContainer) -> void:
	var page := _new_tab(tabs, "Diseño")
	_section(page, "VISTA PREVIA")
	_race = _option(page, ["Humanos", "Orcos", "Elfos", "Enanos"])
	_race.item_selected.connect(func(index: int) -> void:
		if _syncing: return
		if is_instance_valid(_root):
			var races := ["HUMAN", "ORC", "ELF", "DWARF"]
			_root.call("set_preview_race", races[index])
			_refresh_model_catalog()
	)
	_level = _spin(page, 1, 25, 1, 0, "Nivel visual · ")
	_level.value_changed.connect(func(value: float) -> void:
		if _syncing: return
		if is_instance_valid(_root): _root.call("set_preview_level", int(value)))
	var sample_row := HBoxContainer.new()
	page.add_child(sample_row)
	var orc_sample := Button.new()
	orc_sample.text = "Muestra orca"
	orc_sample.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	orc_sample.pressed.connect(func() -> void: _load_sample(SAMPLE_ORC))
	sample_row.add_child(orc_sample)
	var human_sample := Button.new()
	human_sample.text = "Muestra humana"
	human_sample.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	human_sample.pressed.connect(func() -> void: _load_sample(SAMPLE_HUMAN))
	sample_row.add_child(human_sample)
	_section(page, "GUARDADO LOCAL Y APLICACIÓN")
	var import_button := Button.new()
	import_button.text = "Importar JSON…"
	import_button.pressed.connect(func() -> void:
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.title = "Importar diseño de aldea"
		_file_dialog.popup_file_dialog())
	page.add_child(import_button)
	var export_row := HBoxContainer.new()
	page.add_child(export_row)
	var save_button := Button.new()
	save_button.text = "Guardar escena y JSON local"
	save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_button.pressed.connect(_save_source_file)
	export_row.add_child(save_button)
	var export_button := Button.new()
	export_button.text = "Exportar como…"
	export_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	export_button.pressed.connect(func() -> void:
		_file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		_file_dialog.title = "Exportar diseño de aldea"
		_file_dialog.current_file = "etheria-village-layout.json"
		_file_dialog.popup_file_dialog())
	export_row.add_child(export_button)
	var save_help := Label.new()
	save_help.text = "Guardar conserva la escena editada en Godot y exporta el JSON compatible para F5, web y Android local. Solo ‘Aplicar al mundo’ actualiza el diseño compartido de la API."
	save_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	save_help.add_theme_color_override("font_color", Color("#d4c7a6"))
	page.add_child(save_help)
	var web_label := Label.new()
	web_label.text = "Servidor web"
	page.add_child(web_label)
	_web_url = LineEdit.new()
	_web_url.text = str(ProjectSettings.get_setting("etheria/web_base_url", "http://127.0.0.1:3001"))
	_web_url.placeholder_text = "http://127.0.0.1:3001"
	page.add_child(_web_url)
	_admin_secret = LineEdit.new()
	_admin_secret.secret = true
	_admin_secret.placeholder_text = "Secreto admin (solo memoria de esta sesión)"
	page.add_child(_admin_secret)
	var publish_button := Button.new()
	publish_button.text = "Aplicar al mundo"
	publish_button.pressed.connect(_publish_preflight)
	page.add_child(publish_button)

func _build_objects_tab(tabs: TabContainer) -> void:
	var page := _new_tab(tabs, "Objetos")
	_section(page, "HERRAMIENTA DE COLOCACIÓN")
	_tool = _option(page, ["Seleccionar/mover", "Camino", "Decoración", "Farola", "Punto de guardia", "Efecto ambiental", "Edificio de planificación", "Colocar prefab", "Borrar", "Elevar terreno", "Bajar terreno", "Aplanar terreno", "Suavizar terreno", "Pintar terreno"])
	_tool.item_selected.connect(func(index: int) -> void:
		if is_instance_valid(_root):
			_apply_scene_object_options()
			_root.call("set_tool", TOOLS[index], _selected_decoration()))
	_decoration = _option(page, DECORATIONS)
	for index in range(DECORATIONS.size()):
		_decoration.set_item_text(index, str(DECORATION_LABELS.get(DECORATIONS[index], DECORATIONS[index].replace("_", " ").capitalize())))
	_decoration.item_selected.connect(func(_index: int) -> void: _apply_active_tool())
	_npc_type = _option(page, ["Guardia caminante"])
	_npc_type.tooltip_text = "Cada punto coloca un guardia que se incorpora a la ruta segura de la aldea."
	_npc_type.item_selected.connect(func(_index: int) -> void: _apply_active_tool())
	_effect_type = _option(page, ["Humo", "Luciérnagas", "Brasas", "Hojas", "Bruma"])
	_effect_type.tooltip_text = "Efectos locales livianos, compatibles con el renderizador móvil y WebGL."
	_effect_type.item_selected.connect(func(_index: int) -> void: _apply_active_tool())
	_building_type = _option(page, BUILDING_TYPES)
	_building_type.item_selected.connect(func(index: int) -> void:
		if is_instance_valid(_root): _root.call("set_building_type", BUILDING_TYPES[index]))
	var search_label := Label.new()
	search_label.text = "Modelo GLTF para edificios (raza actual)"
	page.add_child(search_label)
	_model_search = LineEdit.new()
	_model_search.placeholder_text = "castillo, cuartel…"
	_model_search.text_changed.connect(func(_text: String) -> void: _refresh_model_catalog())
	page.add_child(_model_search)
	_models = OptionButton.new()
	_models.item_selected.connect(_preview_selected_model)
	page.add_child(_models)
	_model_preview = SubViewportContainer.new()
	_model_preview.name = "Vista previa 3D del asset"
	_model_preview.set_script(ASSET_PREVIEW_SCRIPT)
	page.add_child(_model_preview)
	_model_metadata = Label.new()
	_model_metadata.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_model_metadata.custom_minimum_size.y = 38.0
	_model_metadata.text = "Seleccioná un modelo para inspeccionar su forma y procedencia."
	page.add_child(_model_metadata)
	var apply_model := Button.new()
	apply_model.text = "Aplicar modelo al edificio seleccionado"
	apply_model.pressed.connect(_apply_selected_model)
	page.add_child(apply_model)
	var full_catalog_button := Button.new()
	full_catalog_button.text = "Abrir selector web con todos los assets 3D"
	full_catalog_button.pressed.connect(func() -> void:
		var base_url := _web_url.text.strip_edges().trim_suffix("/") if _web_url != null else "http://127.0.0.1:3001"
		OS.shell_open(base_url + "/dev/3d-assets"))
	page.add_child(full_catalog_button)
	_section(page, "INSPECTOR")
	_selected_summary = Label.new()
	_selected_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_selected_summary.text = "Seleccioná un objeto 3D en el viewport y pulsá Actualizar selección."
	page.add_child(_selected_summary)
	_scale = _spin(page, 0.1, 3.0, 1.0, 2, "Escala · ")
	_rotation = _spin(page, -360.0, 360.0, 0.0, 1, "Rotación ° · ")
	_decoration_milestone = _spin(page, 1, 25, 1, 0, "Mostrar desde Ayuntamiento Nv. · ")
	_decoration_milestone.tooltip_text = "En juego, esta decoración aparece cuando el Ayuntamiento alcanza el nivel indicado. El editor siempre muestra todos los objetos."
	var milestone_button := Button.new()
	milestone_button.text = "Aplicar hito visual a decoración"
	milestone_button.pressed.connect(_apply_decoration_milestone)
	page.add_child(milestone_button)
	_locked = CheckBox.new()
	_locked.text = "Bloquear objeto"
	page.add_child(_locked)
	var transform_button := Button.new()
	transform_button.text = "Aplicar escala y rotación"
	transform_button.pressed.connect(_apply_transform)
	page.add_child(transform_button)
	_locked.toggled.connect(func(value: bool) -> void:
		if is_instance_valid(_root):
			var before: Dictionary = _root.call("get_layout_data", true)
			if bool(_root.call("set_selected_locked", value)):
				_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Bloquear objeto", str(_root.call("get_layout_path"))))
	_lamp_color = ColorPickerButton.new()
	_lamp_color.color = Color("#ffc978")
	_lamp_color.text = "Color de farola"
	page.add_child(_lamp_color)
	_lamp_intensity = _spin(page, 0.1, 8.0, 1.7, 2, "Intensidad · ")
	_lamp_distance = _spin(page, 1.0, 40.0, 8.0, 1, "Alcance · ")
	var lamp_button := Button.new()
	lamp_button.text = "Aplicar luz a farola seleccionada"
	lamp_button.pressed.connect(_apply_lamp_light)
	page.add_child(lamp_button)
	_effect_intensity = _spin(page, 0.25, 2.0, 1.0, 2, "Densidad del efecto · ")
	_effect_intensity.tooltip_text = "Ajusta la cantidad y presencia de partículas del efecto ambiental seleccionado."
	_effect_intensity.editable = false
	var effect_button := Button.new()
	effect_button.text = "Aplicar tipo e intensidad al efecto seleccionado"
	effect_button.pressed.connect(_apply_ambient_effect_options)
	page.add_child(effect_button)
	var actions := HBoxContainer.new()
	page.add_child(actions)
	var duplicate_button := Button.new()
	duplicate_button.text = "Duplicar"
	duplicate_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	duplicate_button.pressed.connect(func() -> void:
		if is_instance_valid(_root):
			var before: Dictionary = _root.call("get_layout_data", true)
			if bool(_root.call("duplicate_selected")):
				_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Duplicar selección", str(_root.call("get_layout_path")))
				_set_status("Objeto duplicado. Guardá el JSON para conservarlo."))
	actions.add_child(duplicate_button)
	var delete_button := Button.new()
	delete_button.text = "Borrar"
	delete_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	delete_button.pressed.connect(func() -> void:
		if is_instance_valid(_root):
			var before: Dictionary = _root.call("get_layout_data", true)
			if bool(_root.call("delete_selected")):
				_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Borrar objeto", str(_root.call("get_layout_path")))
				_set_status("Objeto borrado del diseño."))
	actions.add_child(delete_button)
	_section(page, "CAMINOS")
	var road_kind := _option(page, ["principal", "secundario", "sendero"])
	var road_material := _option(page, ["piedra", "adoquín", "tierra"])
	var road_width := _spin(page, 0.35, 3.0, 1.1, 2, "Ancho camino · ")
	var road_button := Button.new()
	road_button.text = "Aplicar estilo al próximo camino"
	road_button.pressed.connect(func() -> void:
		if is_instance_valid(_root):
			var kinds := ["main", "secondary", "trail"]
			var materials := ["stone", "cobble", "dirt"]
			_root.call("set_road_options", kinds[road_kind.selected], materials[road_material.selected], road_width.value))
	page.add_child(road_button)
	_section(page, "PREFABS LOCALES")
	_prefab_name = LineEdit.new()
	_prefab_name.placeholder_text = "Nombre del prefab seleccionado"
	page.add_child(_prefab_name)
	var prefab_save := Button.new()
	prefab_save.text = "Guardar selección como prefab"
	prefab_save.pressed.connect(_save_prefab)
	page.add_child(prefab_save)
	_prefab_picker = OptionButton.new()
	page.add_child(_prefab_picker)
	var prefab_use := Button.new()
	prefab_use.text = "Elegir prefab para colocar"
	prefab_use.pressed.connect(_use_selected_prefab)
	page.add_child(prefab_use)

func _build_terrain_tab(tabs: TabContainer) -> void:
	var page := _new_tab(tabs, "Terreno")
	_section(page, "PINCEL")
	var tool_help := Label.new()
	tool_help.text = "Elegí la herramienta en la pestaña Objetos. El terreno se pinta en el viewport 3D."
	tool_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(tool_help)
	_brush_radius = _spin(page, 0.5, 12.0, 3.0, 1, "Radio · ")
	_brush_strength = _spin(page, 0.01, 1.0, 0.12, 2, "Fuerza · ")
	_terrain_material = _option(page, ["Pradera", "Tierra", "Piedra", "Arena", "Nieve"])
	var apply_brush := Button.new()
	apply_brush.text = "Actualizar pincel"
	apply_brush.pressed.connect(_apply_brush)
	page.add_child(apply_brush)
	_section(page, "CAPAS")
	_snap_to_grid = CheckBox.new()
	_snap_to_grid.text = "Ajustar a cuadrícula de 0,5 m"
	_snap_to_grid.toggled.connect(func(value: bool) -> void:
		if _syncing: return
		if is_instance_valid(_root):
			var before: Dictionary = _root.call("get_layout_data", true)
			_root.call("set_snap_to_grid", value)
			_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Ajustar cuadrícula", str(_root.call("get_layout_path"))))
	page.add_child(_snap_to_grid)
	for pair in [["Edificios", "buildings"], ["Caminos", "roads"], ["Decoración", "decorations"], ["Luces", "lighting"], ["Puntos de guardia", "npcSpawns"], ["Efectos ambientales", "effects"], ["Terreno", "terrain"]]:
		var check := CheckBox.new()
		check.text = str(pair[0])
		check.button_pressed = true
		check.toggled.connect(func(value: bool, layer: String = str(pair[1])) -> void:
			if _syncing: return
			if is_instance_valid(_root):
				var before: Dictionary = _root.call("get_layout_data", true)
				_root.call("set_layer_visible", layer, value)
				_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Visibilidad de capa", str(_root.call("get_layout_path"))))
		_layer_checks[str(pair[1])] = check
		page.add_child(check)

func _build_world_tab(tabs: TabContainer) -> void:
	var page := _new_tab(tabs, "Escena")
	_section(page, "MURALLA Y PORTÓN")
	_wall_width = _spin(page, 12.0, 42.64, 33.26, 2, "Ancho muralla · ")
	_wall_depth = _spin(page, 8.0, 26.9, 23.4, 2, "Profundidad · ")
	_gate_side = _option(page, ["Sur", "Norte", "Este", "Oeste"])
	_gate_offset = _spin(page, -0.45, 0.45, 0.0, 2, "Portón desplazado · ")
	var wall_button := Button.new()
	wall_button.text = "Aplicar forma de muralla"
	wall_button.pressed.connect(_apply_wall_options)
	page.add_child(wall_button)
	_section(page, "PLAZA")
	_plaza_enabled = CheckBox.new()
	_plaza_enabled.text = "Mostrar plaza"
	page.add_child(_plaza_enabled)
	_plaza_width = _spin(page, 2.0, 24.0, 10.0, 1, "Ancho plaza · ")
	_plaza_depth = _spin(page, 2.0, 18.0, 7.0, 1, "Profundidad · ")
	var plaza_button := Button.new()
	plaza_button.text = "Aplicar plaza"
	plaza_button.pressed.connect(_apply_plaza_options)
	page.add_child(plaza_button)
	_section(page, "ILUMINACIÓN GLOBAL")
	_hour = _spin(page, 0.0, 24.0, 12.0, 1, "Hora del preview · ")
	var time_presets := HBoxContainer.new()
	for preset in [{"label": "Amanecer", "hour": 6.5}, {"label": "Día", "hour": 12.0}, {"label": "Atardecer", "hour": 18.0}, {"label": "Noche", "hour": 22.0}]:
		var preset_button := Button.new()
		preset_button.text = str(preset.label)
		preset_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preset_button.pressed.connect(_set_preview_hour_from_preset.bind(float(preset.hour)))
		time_presets.add_child(preset_button)
	page.add_child(time_presets)
	_cycle_duration = OptionButton.new()
	_cycle_duration.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cycle_duration.add_item("Día completo en 60 min")
	_cycle_duration.set_item_metadata(0, 60.0)
	_cycle_duration.add_item("Día completo en 120 min")
	_cycle_duration.set_item_metadata(1, 120.0)
	_cycle_duration.add_item("Día completo en 24 h")
	_cycle_duration.set_item_metadata(2, 1440.0)
	_cycle_duration.select(1)
	page.add_child(_cycle_duration)
	_test_cycle = CheckBox.new()
	_test_cycle.text = "Probar ciclo día/noche acelerado"
	_test_cycle.toggled.connect(_toggle_test_cycle)
	page.add_child(_test_cycle)
	var clock_help := Label.new()
	clock_help.text = "En juego se sincroniza con la hora del servidor. La aceleración solo afecta esta sesión de prueba."
	clock_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(clock_help)
	_real_time = CheckBox.new()
	_real_time.text = "Seguir el horario real"
	_real_time.toggled.connect(func(value: bool) -> void:
		if _syncing: return
		if is_instance_valid(_root):
			var before: Dictionary = _root.call("get_layout_data", true)
			_root.call("set_preview_hour", -1.0 if value else _hour.value)
			_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Horario de vista previa", str(_root.call("get_layout_path"))))
	page.add_child(_real_time)
	_hour.value_changed.connect(func(value: float) -> void:
		if _syncing: return
		if is_instance_valid(_root):
			if _real_time.button_pressed: return
			var before: Dictionary = _root.call("get_layout_data", true)
			_root.call("set_preview_hour", value)
			_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Horario de vista previa", str(_root.call("get_layout_path"))))
	_sun = _spin(page, 0.25, 3.0, 1.0, 2, "Intensidad del sol · ")
	_ambient = _spin(page, 0.7, 3.0, 1.0, 2, "Luz ambiental · ")
	_windows = _spin(page, 0.0, 5.0, 1.0, 2, "Luces de ventana · ")
	_lanterns = _spin(page, 0.0, 5.0, 1.0, 2, "Farolas · ")
	_shadows = CheckBox.new()
	_shadows.text = "Sombras"
	_shadows.button_pressed = true
	page.add_child(_shadows)
	var lighting_button := Button.new()
	lighting_button.text = "Aplicar iluminación"
	lighting_button.pressed.connect(_apply_lighting)
	page.add_child(lighting_button)

func _toggle_test_cycle(enabled: bool) -> void:
	if _syncing:
		return
	var world_time := _world_time_manager()
	if world_time == null:
		_set_status("WorldTimeManager no está disponible; no puedo cambiar el ciclo de prueba.")
		return
	if enabled:
		var duration_minutes := float(_cycle_duration.get_item_metadata(_cycle_duration.selected))
		world_time.call("set_debug_cycle", true, duration_minutes, 5.0)
		_real_time.set_pressed_no_signal(true)
		_real_time.disabled = true
		if is_instance_valid(_root):
			_root.call("set_preview_hour", -1.0)
	else:
		world_time.call("set_debug_cycle", false)
		_real_time.disabled = false
		if is_instance_valid(_root):
			_root.call("set_preview_hour", -1.0 if _real_time.button_pressed else _hour.value)

func _set_preview_hour_from_preset(hour: float) -> void:
	if _syncing or not is_instance_valid(_root):
		return
	var world_time := _world_time_manager()
	if world_time != null and bool(world_time.call("is_debug_cycle_enabled")):
		world_time.call("set_debug_cycle", false)
		_test_cycle.set_pressed_no_signal(false)
		_real_time.disabled = false
	var before: Dictionary = _root.call("get_layout_data", true)
	_real_time.set_pressed_no_signal(false)
	_hour.set_value_no_signal(hour)
	_root.call("set_preview_hour", hour)
	_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Horario de vista previa", str(_root.call("get_layout_path")))

func _world_time_manager() -> Node:
	var tree := get_tree()
	return tree.root.get_node_or_null("EtheriaWorldTime") if tree != null and tree.root != null else null

func _section(parent: Control, title: String) -> void:
	var label := Label.new()
	label.text = title
	label.add_theme_color_override("font_color", Color(0.92, 0.73, 0.35))
	label.add_theme_font_size_override("font_size", 11)
	parent.add_child(label)

func _option(parent: Control, options: Array) -> OptionButton:
	var result := OptionButton.new()
	for item in options: result.add_item(str(item))
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(result)
	return result

func _spin(parent: Control, minimum: float, maximum: float, value: float, decimals: int, caption: String = "Valor · ") -> SpinBox:
	var result := SpinBox.new()
	result.min_value = minimum
	result.max_value = maximum
	result.value = value
	result.step = pow(10.0, -decimals) if decimals > 0 else 1.0
	result.rounded = decimals == 0
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size.x = 104.0
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	row.add_child(result)
	parent.add_child(row)
	return result

func _on_file_selected(path: String) -> void:
	if not is_instance_valid(_root):
		_set_status("Abrí la escena de autoría antes de importar un diseño.")
		return
	if _file_dialog.file_mode == FileDialog.FILE_MODE_OPEN_FILE:
		var result := VillageLayoutCodec.load_file(path)
		if not result.has("layout"):
			_set_status("Importación rechazada: %s" % str(result.get("error", "JSON inválido")))
			return
		var issues: PackedStringArray = VillageLayoutCodec.validate(result.layout)
		if not issues.is_empty():
			_set_status("Importación rechazada:\n%s" % "\n".join(issues))
			return
		_plugin.apply_layout_with_undo(_root, result.layout, str(_root.call("get_layout_path")), "Importar diseño")
		_set_status("JSON importado y cargado en el preview. El diseño anterior queda en Undo/Redo.")
	else:
		var layout: Dictionary = _root.call("get_layout_data", true)
		var save_result := VillageLayoutCodec.save_atomic(path, layout)
		if save_result.has("error"):
			_set_status(str(save_result.error))
		else:
			_set_status("Exportado a %s" % path)

func _save_source_file() -> void:
	var scene_error: Error = _plugin.save_active_scene()
	if scene_error != OK:
		_set_status("Godot no pudo guardar la escena activa (%s)." % error_string(scene_error))
		return
	if not is_instance_valid(_root) or not _root.has_method("save_local_layout"):
		_set_status("Escena Godot guardada. El JSON derivado solo aplica a la escena de autoría de aldea.")
		return
	var path := str(_root.call("get_layout_path"))
	var result: Dictionary = _root.call("save_local_layout") if _root.has_method("save_local_layout") else VillageLayoutCodec.save_atomic(path, _root.call("get_layout_data", true))
	if result.has("error"):
		var issues: Variant = result.get("issues", [])
		_set_status("No se pudo guardar el JSON derivado: %s%s" % [str(result.error), "\n" + "\n".join(issues) if issues is Array or issues is PackedStringArray else ""])
	else:
		_set_status("Escena Godot y JSON compatible guardados. JSON: %s%s" % [path, " · sin cambios en el JSON" if bool(result.get("unchanged", false)) else " · copia local anterior en .bak" if not str(result.get("backup", "")).is_empty() else ""])

func _load_sample(path: String) -> void:
	if is_instance_valid(_root):
		_root.call("set_sample", path)
		_sync_preview_controls()
		_set_status("Muestra cargada. La publicación usa el mismo diseño para todas las razas; esta opción solo cambia el preview.")

func _apply_active_tool() -> void:
	if is_instance_valid(_root):
		_apply_scene_object_options()
		_root.call("set_tool", TOOLS[_tool.selected], _selected_decoration())

func _apply_scene_object_options() -> void:
	if not is_instance_valid(_root):
		return
	var npc_types := ["guard"]
	var effect_types := ["smoke", "fireflies", "embers", "leaves", "mist"]
	var effect_index := _effect_type.selected if _effect_type != null and _effect_type.selected >= 0 else 0
	_root.call("set_scene_object_options", npc_types[0], effect_types[clampi(effect_index, 0, effect_types.size() - 1)])

func _selected_decoration() -> String:
	return DECORATIONS[_decoration.selected] if _decoration != null and _decoration.selected >= 0 else "tree"

func _apply_brush() -> void:
	if is_instance_valid(_root):
		_root.call("set_terrain_brush", _brush_radius.value, _brush_strength.value, _terrain_material.selected)
		_set_status("Pincel actualizado: radio %.1f m · fuerza %.2f." % [_brush_radius.value, _brush_strength.value])

func _apply_wall_options() -> void:
	if not is_instance_valid(_root): return
	var before: Dictionary = _root.call("get_layout_data", true)
	var sides := ["south", "north", "east", "west"]
	_root.call("set_wall_options", {"enabled": true, "width": _wall_width.value, "depth": _wall_depth.value, "gateSide": sides[_gate_side.selected], "gateOffset": _gate_offset.value})
	_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Editar muralla", str(_root.call("get_layout_path")))
	_set_status("Dimensiones y entrada de la muralla aplicadas al preview.")

func _apply_plaza_options() -> void:
	if not is_instance_valid(_root): return
	var before: Dictionary = _root.call("get_layout_data", true)
	_root.call("set_plaza_options", {"enabled": _plaza_enabled.button_pressed, "width": _plaza_width.value, "depth": _plaza_depth.value})
	_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Editar plaza", str(_root.call("get_layout_path")))
	_set_status("Plaza aplicada al preview.")

func _apply_lighting() -> void:
	if not is_instance_valid(_root): return
	var before: Dictionary = _root.call("get_layout_data", true)
	_root.call("set_lighting_options", {"sunIntensity": _sun.value, "ambientIntensity": _ambient.value, "windowIntensity": _windows.value, "lanternIntensity": _lanterns.value, "shadows": _shadows.button_pressed})
	_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Editar iluminación", str(_root.call("get_layout_path")))
	_set_status("Iluminación y sombras aplicadas. El horario del preview queda en %.1f." % _hour.value)

func _apply_transform() -> void:
	if is_instance_valid(_root):
		var before: Dictionary = _root.call("get_layout_data", true)
		if bool(_root.call("set_selected_transform", _scale.value, _rotation.value)):
			var after: Dictionary = _root.call("get_layout_data", true)
			_plugin.record_layout_change(_root, before, after, "Transformar objeto", str(_root.call("get_layout_path")))
			_set_status("Transformación aplicada al objeto seleccionado.")
		else:
			_set_status("Seleccioná un nodo de aldea que tenga metadatos de objeto.")

func _apply_decoration_milestone() -> void:
	if not is_instance_valid(_root): return
	var before: Dictionary = _root.call("get_layout_data", true)
	if bool(_root.call("set_selected_decoration_milestone", int(_decoration_milestone.value))):
		var after: Dictionary = _root.call("get_layout_data", true)
		_plugin.record_layout_change(_root, before, after, "Hito visual de decoración", str(_root.call("get_layout_path")))
		_set_status("La decoración aparecerá desde el nivel %d del Ayuntamiento; permanece visible en el editor." % int(_decoration_milestone.value))
	else:
		_set_status("Seleccioná una decoración desbloqueable; no se aplica a edificios ni farolas.")

func _apply_lamp_light() -> void:
	if not is_instance_valid(_root): return
	var before: Dictionary = _root.call("get_layout_data", true)
	if bool(_root.call("set_selected_lamp_light", _lamp_color.color.to_html(false), _lamp_intensity.value, _lamp_distance.value)):
		_plugin.record_layout_change(_root, before, _root.call("get_layout_data", true), "Ajustar farola", str(_root.call("get_layout_path")))
		_set_status("Color, intensidad y alcance de la farola guardados.")
	else:
		_set_status("Seleccioná una farola del preview para editar su luz.")

func _apply_ambient_effect_options() -> void:
	if not is_instance_valid(_root): return
	var selected: Dictionary = _root.call("get_selected_object_data")
	var effect_types := ["smoke", "fireflies", "embers", "leaves", "mist"]
	var before: Dictionary = _root.call("get_layout_data", true)
	if not selected.is_empty() and bool(_root.call("editor_set_ambient_effect_options", str(selected.get("id", "")), effect_types[clampi(_effect_type.selected, 0, effect_types.size() - 1)], _effect_intensity.value)):
		var after: Dictionary = _root.call("get_layout_data", true)
		_plugin.record_layout_change(_root, before, after, "Editar efecto ambiental", str(_root.call("get_layout_path")))
		_set_status("Tipo e intensidad del efecto guardados en el objeto seleccionado.")
	else:
		_set_status("Seleccioná un efecto ambiental para editarlo.")

func _refresh_selection() -> void:
	if not is_instance_valid(_root): return
	var data: Dictionary = _root.call("get_selected_object_data")
	if data.is_empty():
		_selected_summary.text = "Sin objeto seleccionado. Elegí un objeto en el viewport 3D."
		_decoration_milestone.editable = false
		_effect_intensity.editable = false
		return
	_selected_summary.text = "%s\nTipo: %s · ID: %s\nPosición: %.3f, %.3f" % [str(data.get("name", "Objeto")), str(data.get("kind", "")), str(data.get("id", "")), float(data.get("x", 0.5)), float(data.get("z", 0.5))]
	_scale.value = float(data.get("scale", 1.0))
	_rotation.value = rad_to_deg(float(data.get("rotation", 0.0)))
	_locked.button_pressed = bool(data.get("locked", false))
	_decoration_milestone.value = int(data.get("requiredTownHallLevel", 1))
	_decoration_milestone.editable = str(data.get("kind", "")) == "decoration" and not bool(data.get("locked", false))
	_effect_intensity.value = float(data.get("intensity", 1.0))
	_effect_intensity.editable = str(data.get("kind", "")) == "ambient_effect" and not bool(data.get("locked", false))
	var effect_type_index := ["smoke", "fireflies", "embers", "leaves", "mist"].find(str(data.get("effectType", "fireflies")))
	if effect_type_index >= 0: _effect_type.select(effect_type_index)
	var light: Dictionary = data.get("light", {}) if data.get("light", {}) is Dictionary else {}
	_lamp_color.color = Color(str(light.get("color", "#ffc978")))
	_lamp_intensity.value = float(light.get("intensity", 1.7))
	_lamp_distance.value = float(light.get("distance", 8.0))

func _refresh_model_catalog() -> void:
	if _models == null: return
	_models.clear()
	_model_files.clear()
	var query := _model_search.text.strip_edges().to_lower() if _model_search != null else ""
	for item in VOXEL_ASSETS.building_catalog():
		var searchable := (str(item.get("category", "")) + " " + str(item.get("name", "")) + " " + str(item.get("assetPath", ""))).to_lower()
		if query.is_empty() or searchable.contains(query):
			_model_files.append(item)
	for item in _model_files:
		_models.add_item("%s · %s" % [str(item.get("category", "Objeto")), str(item.get("name", "Modelo"))])
		_models.set_item_metadata(_models.item_count - 1, item)
	if _model_files.is_empty():
		_models.add_item("Sin coincidencias")
		_model_metadata.text = "No hay modelos que coincidan con la búsqueda."
		if is_instance_valid(_model_preview): _model_preview.call("set_asset", {})
	else:
		_models.select(0)
		_preview_selected_model(0)

func _preview_selected_model(index: int) -> void:
	if index < 0 or index >= _model_files.size(): return
	var selection: Dictionary = _model_files[index]
	if is_instance_valid(_model_preview):
		_model_preview.call("set_asset", selection)
	if is_instance_valid(_model_metadata):
		_model_metadata.text = "%s · %s · %s\n%s" % [str(selection.get("origin", "Pack local")), str(selection.get("format", "GLTF")), str(selection.get("license", "Licencia sin registrar")), str(selection.get("assetPath", ""))]

func _apply_selected_model() -> void:
	if not is_instance_valid(_root) or _models.selected < 0 or _models.selected >= _model_files.size():
		_set_status("Elegí un modelo del catálogo y seleccioná el edificio que vas a reemplazar.")
		return
	var selection := _model_files[_models.selected]
	var before: Dictionary = _root.call("get_layout_data", true)
	if bool(_root.call("set_selected_model", selection)):
		var after: Dictionary = _root.call("get_layout_data", true)
		_plugin.record_layout_change(_root, before, after, "Cambiar modelo", str(_root.call("get_layout_path")))
		_set_status("Modelo aplicado. Se guarda como variante del tipo, raza y nivel seleccionados.")
	else:
		_set_status("No se pudo aplicar: seleccioná un edificio compatible del viewport.")

func _compare_remote() -> void:
	_request_remote("compare")

func _load_remote() -> void:
	_request_remote("load")

func _publish_preflight() -> void:
	if _admin_secret.text.strip_edges().is_empty():
		_set_status("La API requiere el secreto de administrador para publicar. Se mantiene solo en memoria del editor.")
		return
	if not is_instance_valid(_root):
		_set_status("Abrí la escena de autoría antes de publicar.")
		return
	var layout: Dictionary = _root.call("get_layout_data", true)
	var issues: PackedStringArray = VillageLayoutCodec.validate(layout)
	if not issues.is_empty():
		_set_status("Publicación bloqueada por errores:\n%s" % "\n".join(issues))
		return
	var spacing_issues: PackedStringArray = _root.call("validate_preview_building_spacing")
	if not spacing_issues.is_empty():
		_set_status("Publicación bloqueada: separá los edificios que se solapan en la vista previa (%s):\n%s" % [_root.call("get_preview_race"), "\n".join(spacing_issues)])
		return
	var spawn_issues: PackedStringArray = _root.call("validate_preview_spawn_points")
	if not spawn_issues.is_empty():
		_set_status("Publicación bloqueada: acercá cada punto de guardia a una ruta transitable:\n%s" % "\n".join(spawn_issues))
		return
	_pending_publish = layout
	_request_remote("publish_preflight")

func _request_remote(kind: String) -> void:
	if _request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_set_status("Hay una solicitud web en curso. Esperá a que termine.")
		return
	_web_request_kind = kind
	var url := _web_url.text.strip_edges().trim_suffix("/") + "/api/editor/layout"
	if kind == "history": url += "?history=1"
	var headers := PackedStringArray(["Accept: application/json"])
	if kind == "history": headers.append("X-Admin-Secret: " + _admin_secret.text.strip_edges())
	var error := _request.request(url, headers, HTTPClient.METHOD_GET)
	if error != OK: _set_status("No se pudo iniciar la solicitud HTTP (%s)." % error_string(error))
	else: _set_status("Consultando el diseño compartido…")

func _load_history() -> void:
	if _admin_secret.text.strip_edges().is_empty():
		_set_status("El historial requiere el secreto de administrador.")
		return
	_request_remote("history")

func _restore_selected_revision() -> void:
	if _history.selected < 0 or _history.get_item_count() <= 1:
		_set_status("Cargá el historial y elegí una revisión.")
		return
	var revision_id := str(_history.get_item_metadata(_history.selected))
	if revision_id.is_empty(): return
	_pending_publish = {"restore": revision_id}
	_request_remote("restore_preflight")

func _on_request_completed(result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	var response: Variant = JSON.parse_string(body.get_string_from_utf8())
	if result != HTTPRequest.RESULT_SUCCESS:
		_set_status("Falló la conexión con el servidor web (%s)." % result)
		return
	if response_code < 200 or response_code >= 300:
		if response is Dictionary and response.get("error") == "layout_revision_conflict":
			_set_status("Conflicto: el servidor tiene la revisión %s. Tu borrador quedó intacto; compará y cargá/reaplicá los cambios." % str(response.get("currentRevision", "?")))
		else:
			var details := str(response.get("message", response.get("error", "HTTP %d" % response_code))) if response is Dictionary else "HTTP %d" % response_code
			_set_status("La API rechazó la operación: %s" % details)
		return
	var completed_kind := _web_request_kind
	_web_request_kind = ""
	match completed_kind:
		"history":
			_history.clear()
			_history.add_item("Elegí una revisión recuperable")
			if response is Dictionary:
				for item in response.get("versions", []):
					_history.add_item("Rev. %s · %s" % [str(item.get("revision", "?")), str(item.get("createdAt", ""))])
					_history.set_item_metadata(_history.item_count - 1, item.get("id", ""))
			_set_status("Historial cargado. La restauración crea una revisión nueva y conserva las anteriores.")
		"restore_preflight":
			_published_revision = int(response.get("revision", 0)) if response is Dictionary else 0
			_known_revision = _published_revision
			_post_restore()
		"compare", "load", "publish_preflight":
			if not response is Dictionary or response.has("error"):
				_set_status("La respuesta del servidor no contiene un diseño válido.")
				return
			var remote: Dictionary = response.duplicate(true)
			var remote_revision := int(remote.get("revision", 0))
			remote.erase("revision")
			if completed_kind == "compare":
				_published_revision = remote_revision
				_published_hash = VillageLayoutCodec.hash(remote)
				var local: Dictionary = _root.call("get_layout_data", true) if is_instance_valid(_root) else {}
				if _known_revision >= 0 and remote_revision != _known_revision:
					_conflict_revision = remote_revision
					_set_status("Apareció la revisión %d desde tu última base (%d). Tu borrador sigue local; cargá esa revisión y reaplicá los cambios antes de publicar.\nDiferencias: %s" % [remote_revision, _known_revision, ", ".join(_layout_diff_keys(local, remote))])
				else:
					_known_revision = remote_revision
					_set_status("Servidor: revisión %d · %s\nLocal: %s\nDiferencias: %s" % [remote_revision, _published_hash.left(12), VillageLayoutCodec.hash(local).left(12), ", ".join(_layout_diff_keys(local, remote))])
			elif completed_kind == "load":
				if is_instance_valid(_root):
					_plugin.apply_layout_with_undo(_root, remote, str(_root.call("get_layout_path")), "Cargar diseño publicado")
					_published_revision = remote_revision
					_known_revision = remote_revision
					_conflict_revision = -1
					_published_hash = VillageLayoutCodec.hash(remote)
					_set_status("Revisión %d cargada al preview. Podés deshacerla con Undo." % remote_revision)
			elif completed_kind == "publish_preflight":
				_published_revision = remote_revision
				_post_publish(remote_revision)
		"publish":
			if response is Dictionary:
				var saved: Dictionary = response.duplicate(true)
				var revision := int(saved.get("revision", 0))
				saved.erase("revision")
				_published_revision = revision
				_known_revision = revision
				_published_hash = VillageLayoutCodec.hash(saved)
				_set_status("Diseño aplicado al mundo. La API ya entrega la composición compartida al próximo acceso.")
		"restore":
			if response is Dictionary:
				var saved: Dictionary = response.duplicate(true)
				var revision := int(saved.get("revision", 0))
				saved.erase("revision")
				_published_revision = revision
				_known_revision = revision
				_conflict_revision = -1
				_published_hash = VillageLayoutCodec.hash(saved)
				if is_instance_valid(_root):
					_plugin.apply_layout_with_undo(_root, saved, str(_root.call("get_layout_path")), "Restaurar diseño publicado")
				_set_status("Versión histórica restaurada como revisión %d. Se conserva el historial." % revision)

func _post_publish(expected_revision: int) -> void:
	var layout := _pending_publish.duplicate(true)
	layout["revision"] = expected_revision
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json", "If-Match: \"%d\"" % expected_revision, "X-Admin-Secret: " + _admin_secret.text.strip_edges()])
	var url := _web_url.text.strip_edges().trim_suffix("/") + "/api/editor/layout"
	_web_request_kind = "publish"
	var error := _request.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(layout, "", true, true))
	if error != OK: _set_status("No se pudo aplicar el diseño (%s)." % error_string(error))
	else: _set_status("Validando y aplicando al mundo…")

func _post_restore() -> void:
	var revision_id := str(_pending_publish.get("restore", ""))
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json", "If-Match: \"%d\"" % _published_revision, "X-Admin-Secret: " + _admin_secret.text.strip_edges()])
	var url := _web_url.text.strip_edges().trim_suffix("/") + "/api/editor/layout?restore=" + revision_id.uri_encode()
	_web_request_kind = "restore"
	var error := _request.request(url, headers, HTTPClient.METHOD_POST, "{}")
	if error != OK: _set_status("No se pudo restaurar (%s)." % error_string(error))

func _layout_diff_keys(local: Dictionary, remote: Dictionary) -> PackedStringArray:
	var keys: Array[String] = []
	for key in local:
		if str(key) == "revision": continue
		if not remote.has(key) or JSON.stringify(local[key], "", true, true) != JSON.stringify(remote[key], "", true, true):
			keys.append(str(key))
	for key in remote:
		if str(key) != "revision" and not local.has(key):
			keys.append(str(key))
	keys.sort()
	return PackedStringArray(keys) if not keys.is_empty() else PackedStringArray(["sin diferencias"])

func _sync_controls_from_layout() -> void:
	if not is_instance_valid(_root): return
	_syncing = true
	var layout: Dictionary = _root.call("get_layout_data", false)
	var editor_settings: Dictionary = layout.get("editor", {}) if layout.get("editor", {}) is Dictionary else {}
	_sync_preview_controls()
	_snap_to_grid.button_pressed = bool(editor_settings.get("snapToGrid", false))
	var wall: Dictionary = layout.get("wall", {}) if layout.get("wall", {}) is Dictionary else {}
	_wall_width.value = float(wall.get("width", 33.26))
	_wall_depth.value = float(wall.get("depth", 23.4))
	var side := str(wall.get("gateSide", "south"))
	_gate_side.select(["south", "north", "east", "west"].find(side))
	_gate_offset.value = float(wall.get("gateOffset", 0.0))
	var plaza: Dictionary = layout.get("plaza", {}) if layout.get("plaza", {}) is Dictionary else {}
	_plaza_enabled.button_pressed = bool(plaza.get("enabled", false))
	_plaza_width.value = float(plaza.get("width", 10.0))
	_plaza_depth.value = float(plaza.get("depth", 7.0))
	var lighting: Dictionary = layout.get("lighting", {}) if layout.get("lighting", {}) is Dictionary else {}
	_sun.value = maxf(0.25, float(lighting.get("sunIntensity", 1.0)))
	_ambient.value = maxf(0.7, float(lighting.get("ambientIntensity", 1.0)))
	_windows.value = float(lighting.get("windowIntensity", 1.0))
	_lanterns.value = float(lighting.get("lanternIntensity", 1.0))
	_shadows.button_pressed = bool(lighting.get("shadows", true))
	var preview_hour := float(editor_settings.get("lightingPreviewHour", 12.0))
	_real_time.button_pressed = preview_hour < 0.0
	_hour.value = 12.0 if preview_hour < 0.0 else preview_hour
	var layers: Dictionary = editor_settings.get("layers", {}) if editor_settings.get("layers", {}) is Dictionary else {}
	for layer in _layer_checks:
		var check: CheckBox = _layer_checks[layer]
		check.button_pressed = bool(layers.get(layer, true))
	_syncing = false
	_apply_active_tool()
	_refresh_model_catalog()

func _sync_preview_controls() -> void:
	if not is_instance_valid(_root): return
	var was_syncing := _syncing
	_syncing = true
	var race := str(_root.call("get_preview_race"))
	var race_index := ["HUMAN", "ORC", "ELF", "DWARF"].find(race)
	_race.select(maxi(0, race_index))
	_level.value = int(_root.call("get_preview_level"))
	_syncing = was_syncing

func _save_prefab() -> void:
	if not is_instance_valid(_root): return
	var prefab: Dictionary = _root.call("create_prefab_from_selection", _prefab_name.text)
	if prefab.has("error"):
		_set_status(str(prefab.error))
		return
	_prefabs.append(prefab)
	_persist_prefabs()
	_rebuild_prefab_picker(_prefabs.size() - 1)
	_set_status("Prefab '%s' guardado localmente con %d objetos." % [str(prefab.get("name", "")), prefab.get("items", []).size()])

func _use_selected_prefab() -> void:
	if not is_instance_valid(_root) or _prefab_picker.selected < 0 or _prefab_picker.selected >= _prefabs.size():
		_set_status("Guardá o elegí un prefab primero.")
		return
	_root.call("set_active_prefab", _prefabs[_prefab_picker.selected])
	_tool.select(5)
	_set_status("Prefab listo. Hacé clic en el terreno para colocarlo.")

func _load_prefabs() -> void:
	var path := "user://etheria-village-prefabs.json"
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Array:
			for item in parsed:
				if item is Dictionary and item.get("items", []) is Array and not item.get("items", []).is_empty():
					_prefabs.append(item.duplicate(true))
	_rebuild_prefab_picker()

func _persist_prefabs() -> void:
	var absolute := ProjectSettings.globalize_path("user://etheria-village-prefabs.json")
	var temporary := absolute + ".tmp"
	var backup := absolute + ".bak"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		_set_status("No se pudo guardar la biblioteca local de prefabs.")
		return
	file.store_string(JSON.stringify(_prefabs, "\t", true, true))
	file.flush()
	file.close()
	if FileAccess.file_exists(absolute):
		if FileAccess.file_exists(backup): DirAccess.remove_absolute(backup)
		if DirAccess.rename_absolute(absolute, backup) != OK:
			DirAccess.remove_absolute(temporary)
			_set_status("No se pudo crear el respaldo de prefabs; el original quedó intacto.")
			return
	if DirAccess.rename_absolute(temporary, absolute) != OK:
		if FileAccess.file_exists(backup): DirAccess.rename_absolute(backup, absolute)
		DirAccess.remove_absolute(temporary)
		_set_status("No se pudo reemplazar el archivo de prefabs; se restauró el original.")

func _rebuild_prefab_picker(selected_index: int = 0) -> void:
	if _prefab_picker == null: return
	_prefab_picker.clear()
	for prefab in _prefabs: _prefab_picker.add_item(str(prefab.get("name", "Prefab")))
	if not _prefabs.is_empty(): _prefab_picker.select(clampi(selected_index, 0, _prefabs.size() - 1))

func _set_status(message: String) -> void:
	if _status != null:
		_status.text = message
	else:
		print("[Etheria Village Editor] " + message)
