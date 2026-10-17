extends Node3D

const DEFAULT_ASSET := "res://assets/3d/kaykit-medieval-hex/gltf/buildings/yellow/building_castle_yellow.gltf"
const ASSET_ROOT := "res://assets/3d"

@onready var _camera: Camera3D = $Camera3D
@onready var _model_root: Node3D = $ModelRoot
@onready var _asset_picker: OptionButton = $CanvasLayer/Toolbar/Content/AssetPicker
@onready var _search: LineEdit = $CanvasLayer/Toolbar/Content/Search
@onready var _asset_info: Label = $CanvasLayer/Toolbar/Content/AssetInfo
@onready var _sky_preview: Node = $EtheriaSky

var _catalog: PackedStringArray = PackedStringArray()
var _yaw := 0.55
var _pitch := -0.18
var _distance := 9.0
var _dragging := false
var _orbit_target := Vector3(0.0, 1.0, 0.0)

func _ready() -> void:
	_build_catalog()
	_search.text_changed.connect(_on_search_changed)
	_asset_picker.item_selected.connect(_on_asset_selected)
	$CanvasLayer/Toolbar/Content/DayButton.pressed.connect(func(): _set_preview_hour(12.0))
	$CanvasLayer/Toolbar/Content/SunsetButton.pressed.connect(func(): _set_preview_hour(18.0))
	$CanvasLayer/Toolbar/Content/NightButton.pressed.connect(func(): _set_preview_hour(0.0))
	$CanvasLayer/Toolbar/Content/FrameButton.pressed.connect(_load_selected_asset)
	_refresh_picker(DEFAULT_ASSET)
	_update_camera()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_distance = maxf(2.0, _distance * 0.88)
			_update_camera()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_distance = minf(40.0, _distance * 1.14)
			_update_camera()
	elif event is InputEventMouseMotion and _dragging:
		_yaw -= event.relative.x * 0.008
		_pitch = clampf(_pitch - event.relative.y * 0.006, -1.15, 0.55)
		_update_camera()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		_reset_camera()

func _build_catalog() -> void:
	_catalog.clear()
	_scan_models(ASSET_ROOT)
	_catalog.sort()
	if _catalog.is_empty():
		_asset_info.text = "No se encontraron modelos GLB/GLTF en assets/3d."

func _scan_models(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	for filename in directory.get_files():
		var extension := filename.get_extension().to_lower()
		if extension in ["glb", "gltf"]:
			_catalog.append(path.path_join(filename))
	for subdirectory in directory.get_directories():
		if subdirectory.begins_with("."):
			continue
		_scan_models(path.path_join(subdirectory))

func _refresh_picker(preferred_path: String = "") -> void:
	_asset_picker.clear()
	var query := _search.text.strip_edges().to_lower()
	var selected_index := -1
	for path in _catalog:
		var display := path.get_file().get_basename().replace("_", " ").capitalize()
		if not query.is_empty() and not path.to_lower().contains(query):
			continue
		_asset_picker.add_item(display)
		var index := _asset_picker.item_count - 1
		_asset_picker.set_item_metadata(index, path)
		if path == preferred_path:
			selected_index = index
	if selected_index < 0 and _asset_picker.item_count > 0:
		selected_index = 0
	if selected_index >= 0:
		_asset_picker.select(selected_index)
		_load_path(str(_asset_picker.get_item_metadata(selected_index)))
	elif not query.is_empty():
		_asset_info.text = "No hay modelos que coincidan con la búsqueda."

func _load_selected_asset() -> void:
	if _asset_picker.selected < 0:
		return
	_load_path(str(_asset_picker.get_item_metadata(_asset_picker.selected)))

func _load_path(path: String) -> void:
	for child in _model_root.get_children():
		_model_root.remove_child(child)
		child.queue_free()
	if not ResourceLoader.exists(path):
		_asset_info.text = "No se encontró: " + path
		return
	var packed := ResourceLoader.load(path) as PackedScene
	if packed == null:
		_asset_info.text = "No se pudo importar: " + path
		return
	var model := packed.instantiate()
	_model_root.add_child(model)
	var bounds := _model_bounds(model)
	if bounds.size.length() <= 0.001:
		_asset_info.text = "Modelo cargado sin mallas visibles: " + path.get_file()
		return
	var height := maxf(bounds.size.y, 0.1)
	var normalize_scale := clampf(3.2 / height, 0.01, 100.0)
	model.scale *= normalize_scale
	bounds = _model_bounds(model)
	model.position += Vector3(-bounds.get_center().x, -bounds.position.y, -bounds.get_center().z)
	_orbit_target = Vector3(0.0, maxf(0.7, bounds.size.y * 0.42), 0.0)
	_distance = clampf(maxf(maxf(bounds.size.x, bounds.size.y), bounds.size.z) * 1.8, 3.0, 24.0)
	_asset_info.text = "%s   ·   %s" % [path.get_file(), path.get_base_dir().trim_prefix(ASSET_ROOT + "/")]
	_update_camera()

func _model_bounds(root: Node) -> AABB:
	var bounds := AABB()
	var found := false
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is VisualInstance3D:
			var visual := current as VisualInstance3D
			var box := visual.global_transform * visual.get_aabb()
			bounds = bounds.merge(box) if found else box
			found = true
		for child in current.get_children():
			stack.append(child)
	return bounds if found else AABB()

func _update_camera() -> void:
	if _camera == null:
		return
	var direction := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))
	_camera.global_position = _orbit_target + direction * _distance
	_camera.look_at(_orbit_target, Vector3.UP)

func _reset_camera() -> void:
	_yaw = 0.55
	_pitch = -0.18
	_distance = 9.0
	_update_camera()

func _set_preview_hour(hour: float) -> void:
	if _sky_preview != null and _sky_preview.has_method("set_preview_hour"):
		_sky_preview.call("set_preview_hour", hour)

func _on_search_changed(_text: String) -> void:
	_refresh_picker()

func _on_asset_selected(index: int) -> void:
	_load_path(str(_asset_picker.get_item_metadata(index)))
