@tool
extends Control

const CINZEL_FONT: Font = preload("res://assets/ui/etheria/fonts/cinzel/Cinzel-Regular.ttf")
const SOURCES: Array[Dictionary] = [
	{"name": "Kenney · Fantasy Borders", "path": "res://assets/ui/etheria/fantasy-borders", "license": "CC0 · 32 marcos"},
	{"name": "Kenney · RPG Expansion", "path": "res://assets/ui/etheria/rpg-expansion", "license": "CC0 · botones, paneles y barras"},
	{"name": "GoHUD · iconos medievales", "path": "res://assets/ui/etheria/icons/gohud/medieval", "license": "MIT · 16 iconos"},
	{"name": "GoHUD · recursos y acciones", "path": "res://assets/ui/etheria/icons/gohud/game", "license": "MIT · iconos seleccionados"},
	{"name": "GoHUD · iconos auxiliares", "path": "res://assets/ui/etheria/icons/gohud/default", "license": "MIT · iconos de HUD"},
	{"name": "Pixel UI Fantasy Free", "path": "res://dev/ui_asset_catalog_sources/pixel-ui-fantasy", "license": "CC BY 4.0 · requiere atribución"},
	{"name": "Lucifer RPG UI", "path": "res://dev/ui_asset_catalog_sources/foozle-lucifer-rpg-ui", "license": "CC0 · paquete de Foozle/Baldur"},
	{"name": "Game Icons · selección actual", "path": "res://assets/ui/etheria/icons/game-icons", "license": "CC BY 3.0 · atribución por autor"},
]

var _source_picker: OptionButton
var _search: LineEdit
var _grid: GridContainer
var _count_label: Label
var _selection_label: Label
var _preview: TextureRect
var _copy_button: Button
var _load_more_button: Button
var _matching_paths: Array[String] = []
var _selected_path := ""
var _next_asset_index := 0
const PAGE_SIZE := 80


func _ready() -> void:
	_build_catalog()
	resized.connect(_update_grid_columns)
	_update_grid_columns()
	_refresh_assets()


func _build_catalog() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color("#101a1b")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	margin.add_child(layout)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	layout.add_child(header)
	var title := Label.new()
	title.text = "Taller de assets del HUD"
	title.add_theme_font_override("font", CINZEL_FONT)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color("#e8c77f"))
	header.add_child(title)
	var title_spacer := Control.new()
	title_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_spacer)
	var font_sample := Label.new()
	font_sample.text = "Etheria · Cinzel"
	font_sample.add_theme_font_override("font", CINZEL_FONT)
	font_sample.add_theme_color_override("font_color", Color("#e9e0cd"))
	header.add_child(font_sample)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)
	layout.add_child(toolbar)
	_source_picker = OptionButton.new()
	_source_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for source in SOURCES:
		_source_picker.add_item(str(source.get("name", "Assets")))
	_source_picker.item_selected.connect(_on_source_selected)
	toolbar.add_child(_source_picker)
	_search = LineEdit.new()
	_search.placeholder_text = "Filtrar por nombre…"
	_search.custom_minimum_size.x = 190
	_search.text_changed.connect(_on_search_changed)
	toolbar.add_child(_search)
	_count_label = Label.new()
	_count_label.custom_minimum_size.x = 170
	_count_label.add_theme_color_override("font_color", Color("#c6b994"))
	toolbar.add_child(_count_label)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(body)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_grid = GridContainer.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_grid)
	_load_more_button = Button.new()
	_load_more_button.text = "Cargar más assets"
	_load_more_button.pressed.connect(_load_next_page)
	layout.add_child(_load_more_button)

	var inspector := PanelContainer.new()
	inspector.custom_minimum_size.x = 220
	inspector.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var inspector_style := StyleBoxFlat.new()
	inspector_style.bg_color = Color("#182526")
	inspector_style.border_color = Color("#8d7446")
	inspector_style.set_border_width_all(1)
	inspector_style.set_corner_radius_all(9)
	inspector.add_theme_stylebox_override("panel", inspector_style)
	body.add_child(inspector)
	var inspector_content := VBoxContainer.new()
	inspector_content.add_theme_constant_override("separation", 8)
	inspector.add_child(inspector_content)
	var inspector_margin := MarginContainer.new()
	inspector_margin.add_theme_constant_override("margin_left", 10)
	inspector_margin.add_theme_constant_override("margin_right", 10)
	inspector_margin.add_theme_constant_override("margin_top", 10)
	inspector_margin.add_theme_constant_override("margin_bottom", 10)
	inspector_content.add_child(inspector_margin)
	var inspector_stack := VBoxContainer.new()
	inspector_stack.add_theme_constant_override("separation", 8)
	inspector_margin.add_child(inspector_stack)
	_preview = TextureRect.new()
	_preview.custom_minimum_size = Vector2(190, 170)
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	inspector_stack.add_child(_preview)
	_selection_label = Label.new()
	_selection_label.text = "Elegí un asset para ver su ruta y licencia."
	_selection_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_selection_label.add_theme_color_override("font_color", Color("#e4dac2"))
	inspector_stack.add_child(_selection_label)
	_copy_button = Button.new()
	_copy_button.text = "Copiar ruta res://"
	_copy_button.disabled = true
	_copy_button.pressed.connect(_copy_selected_path)
	inspector_stack.add_child(_copy_button)


func _on_source_selected(_index: int) -> void:
	_refresh_assets()


func _on_search_changed(_value: String) -> void:
	_refresh_assets()


func _refresh_assets() -> void:
	if not is_instance_valid(_grid) or not is_instance_valid(_source_picker):
		return
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()

	var source_index := clampi(_source_picker.selected, 0, SOURCES.size() - 1)
	var source: Dictionary = SOURCES[source_index]
	var files: Array[String] = []
	_collect_images(str(source.get("path", "")), files)
	files.sort()
	var query := _search.text.strip_edges().to_lower() if is_instance_valid(_search) else ""
	_matching_paths.clear()
	for asset_path in files:
		var file_name := asset_path.get_file()
		if not query.is_empty() and not file_name.to_lower().contains(query):
			continue
		_matching_paths.append(asset_path)
	_next_asset_index = 0
	_count_label.text = "%d assets · %s" % [_matching_paths.size(), str(source.get("license", ""))]
	_load_next_page()


func _load_next_page() -> void:
	if not is_instance_valid(_grid):
		return
	var end_index := mini(_next_asset_index + PAGE_SIZE, _matching_paths.size())
	while _next_asset_index < end_index:
		var asset_path := _matching_paths[_next_asset_index]
		_next_asset_index += 1
		var texture := ResourceLoader.load(asset_path) as Texture2D
		if texture != null:
			_grid.add_child(_make_asset_card(asset_path, texture))
	if is_instance_valid(_load_more_button):
		_load_more_button.visible = _next_asset_index < _matching_paths.size()


func _collect_images(directory_path: String, output: Array[String]) -> void:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		return
	directory.list_dir_begin()
	var entry := directory.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var entry_path := directory_path.path_join(entry)
			if directory.current_is_dir():
				_collect_images(entry_path, output)
			elif entry.get_extension().to_lower() in ["png", "svg"]:
				output.append(entry_path)
		entry = directory.get_next()
	directory.list_dir_end()


func _make_asset_card(asset_path: String, texture: Texture2D) -> Button:
	var card := Button.new()
	card.custom_minimum_size = Vector2(146, 126)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color("#1b2b2b")
	card_style.border_color = Color("#5d6a58")
	card_style.set_border_width_all(1)
	card_style.set_corner_radius_all(7)
	card.add_theme_stylebox_override("normal", card_style)
	card.add_theme_stylebox_override("hover", card_style)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 3)
	card.add_child(content)
	var image := TextureRect.new()
	image.custom_minimum_size = Vector2(126, 91)
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	image.texture = texture
	content.add_child(image)
	var name_label := Label.new()
	name_label.text = asset_path.get_file()
	name_label.clip_text = true
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 10)
	name_label.add_theme_color_override("font_color", Color("#eee4d0"))
	content.add_child(name_label)
	card.pressed.connect(_select_asset.bind(asset_path, texture))
	return card


func _select_asset(asset_path: String, texture: Texture2D) -> void:
	_selected_path = asset_path
	_preview.texture = texture
	var source_index := clampi(_source_picker.selected, 0, SOURCES.size() - 1)
	var source: Dictionary = SOURCES[source_index]
	_selection_label.text = "%s\n%s\n%s" % [asset_path.get_file(), asset_path, str(source.get("license", "Licencia no indicada"))]
	_copy_button.disabled = false


func _copy_selected_path() -> void:
	if _selected_path.is_empty():
		return
	DisplayServer.clipboard_set(_selected_path)
	_selection_label.text = "Ruta copiada al portapapeles:\n%s" % _selected_path


func _update_grid_columns() -> void:
	if not is_instance_valid(_grid):
		return
	_grid.columns = clampi(int(size.x / 170.0), 2, 7)
