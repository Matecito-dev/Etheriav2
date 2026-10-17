@tool
extends Node3D

signal selected

const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")
const RACE_COLORS := {"HUMAN": "blue", "ELF": "green", "ORC": "yellow", "DWARF": "red"}
const DEFAULT_TIER_MODELS := ["Towers/Tower_Simple.glb", "Towers/Tower_Door.glb", "Towers/Tower_Complex.glb", "Towers/Tower_Window_Large_On.glb", "Towers/Tower_Complex.glb"]

@export_enum("Humana:blue", "Elfo:green", "Orco:yellow", "Enano:red") var race_color := "blue":
	set(value):
		race_color = value
		_refresh_model()

@export_range(1, 5, 1) var visual_tier := 1:
	set(value):
		visual_tier = value
		_refresh_model()

@export var tier_models: PackedStringArray = PackedStringArray(DEFAULT_TIER_MODELS):
	set(value):
		tier_models = value
		_refresh_model()

@export_file("*.glb", "*.gltf", "*.tscn") var custom_model_path := "":
	set(value):
		custom_model_path = value
		_refresh_model()

@export var model_scale := Vector3.ONE:
	set(value):
		model_scale = value
		_apply_scale()

@export var show_selection_area := true:
	set(value):
		show_selection_area = value
		var area := get_node_or_null("SelectionArea")
		if area is CollisionObject3D:
			area.input_ray_pickable = value

var _visual_root: Node3D
var _loaded_path := ""

func _ready() -> void:
	_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)
	_refresh_model()
	var area := get_node_or_null("SelectionArea") as Area3D
	if area != null and not area.input_event.is_connected(_on_selection_input_event):
		area.input_event.connect(_on_selection_input_event)

func get_model_path() -> String:
	if not custom_model_path.strip_edges().is_empty():
		if ResourceLoader.exists(custom_model_path):
			return custom_model_path
	var race := "HUMAN"
	match race_color.to_upper():
		"GREEN", "ELF": race = "ELF"
		"YELLOW", "ORC": race = "ORC"
		"RED", "DWARF": race = "DWARF"
	var model_index := clampi(visual_tier - 1, 0, maxi(0, tier_models.size() - 1))
	var relative_path := str(tier_models[model_index]) if not tier_models.is_empty() else str(DEFAULT_TIER_MODELS[0])
	if relative_path.begins_with("res://") and ResourceLoader.exists(relative_path):
		return relative_path
	return VOXEL_ASSETS.building_model("TOWN_HALL", race, visual_tier)

func _refresh_model() -> void:
	if not is_inside_tree():
		return
	if _visual_root == null:
		_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		return
	var path := get_model_path()
	if path == _loaded_path and _visual_root.get_child_count() > 0:
		_apply_scale()
		return
	for child in _visual_root.get_children():
		_visual_root.remove_child(child)
		child.queue_free()
	_loaded_path = path
	var runtime_path := VOXEL_ASSETS.optimized_runtime_model(path)
	if not ResourceLoader.exists(runtime_path):
		push_warning("No existe el modelo del Ayuntamiento: " + runtime_path)
		return
	var packed := ResourceLoader.load(runtime_path) as PackedScene
	if packed == null:
		push_warning("No se pudo importar el modelo del Ayuntamiento: " + runtime_path)
		return
	var model := packed.instantiate()
	model.name = "Modelo · %s · Nv %d" % [race_color, visual_tier]
	_visual_root.add_child(model)
	_apply_scale()

func _apply_scale() -> void:
	if _visual_root != null:
		_visual_root.scale = model_scale

func _on_selection_input_event(_camera: Camera3D, event: InputEvent, _position: Vector3, _normal: Vector3, _shape_index: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		selected.emit()
