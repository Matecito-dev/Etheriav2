@tool
extends Node3D

const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")

var _world_width := 42.64
var _world_depth := 26.9
var _ground_sampler: Callable
var _model_loader: Callable
var _bounds_provider: Callable
var _pick_shape: Callable
var _lights: Array[OmniLight3D] = []

func configure(layout: Dictionary, world_width: float, world_depth: float, ground_sampler: Callable, model_loader: Callable, bounds_provider: Callable, pick_shape: Callable) -> void:
	_world_width = maxf(world_width, 1.0)
	_world_depth = maxf(world_depth, 1.0)
	_ground_sampler = ground_sampler
	_model_loader = model_loader
	_bounds_provider = bounds_provider
	_pick_shape = pick_shape
	_build(layout)

func bind_authored_lights() -> void:
	_lights.clear()
	for node in find_children("*", "OmniLight3D", true, false):
		var lamp := node as OmniLight3D
		if lamp != null and lamp.has_meta("night_intensity"):
			_lights.append(lamp)

func _build(layout: Dictionary) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_lights.clear()
	var editor: Dictionary = layout.get("editor", {}) if layout.get("editor", {}) is Dictionary else {}
	var layers: Dictionary = editor.get("layers", {}) if editor.get("layers", {}) is Dictionary else {}
	visible = bool(layers.get("lamps", true))
	var scene_objects: Array = layout.get("sceneObjects", []) if layout.get("sceneObjects", []) is Array else []
	var scene_lamp_ids := {}
	for item in scene_objects:
		if item is Dictionary and str(item.get("kind", "")) == "lamp":
			add_lamp(item)
			scene_lamp_ids[str(item.get("id", ""))] = true
	var positions: Dictionary = editor.get("lampPositions", {}) if editor.get("lampPositions", {}) is Dictionary else {}
	var fallback_positions := {"night-lamp-0": Vector2(0.31, 0.42), "night-lamp-1": Vector2(0.82, 0.51), "night-lamp-2": Vector2(0.36, 0.72), "night-lamp-3": Vector2(0.80, 0.85)}
	for key in fallback_positions:
		if scene_lamp_ids.has(key):
			continue
		var point: Variant = positions.get(key, fallback_positions[key])
		var x: float = float(point.get("x", 0.5)) if point is Dictionary else point.x
		var z: float = float(point.get("z", 0.5)) if point is Dictionary else point.y
		var transforms: Dictionary = editor.get("lampTransforms", {}).get(key, {}) if editor.get("lampTransforms", {}) is Dictionary else {}
		add_lamp({"id": key, "kind": "lamp", "asset": "lamp", "x": x, "z": z, "scale": transforms.get("scale", 1.0), "rotation": transforms.get("rotation", 0.0), "source": "generated", "locked": false, "light": {"color": "#ffc978", "intensity": 1.7, "distance": 8.0}})

func add_lamp(item: Dictionary) -> Node3D:
	var x := clampf(float(item.get("x", 0.5)), 0.0, 1.0)
	var z := clampf(float(item.get("z", 0.5)), 0.0, 1.0)
	var lamp_scale := clampf(float(item.get("scale", 1.0)), 0.1, 3.0)
	var holder := Node3D.new()
	holder.name = "Farola · " + str(item.get("id", "lamp"))
	holder.position = Vector3((x - 0.5) * _world_width, _ground_height(x, z), (z - 0.5) * _world_depth)
	holder.scale = Vector3.ONE * lamp_scale
	holder.rotation.y = float(item.get("rotation", 0.0))
	var light_data: Dictionary = item.get("light", {}) if item.get("light", {}) is Dictionary else {}
	holder.set_meta("editor_object", {"id": str(item.get("id", "lamp")), "kind": "lamp", "name": "Farola", "asset": "lamp", "x": x, "z": z, "scale": lamp_scale, "rotation": float(item.get("rotation", 0.0)), "baseScale": 1.0, "locked": bool(item.get("locked", false)), "light": light_data.duplicate(true), "source": str(item.get("source", "manual"))})
	add_child(holder)
	var lamp_model := _load_model(VOXEL_ASSETS.lamp_path(str(item.get("lampStyle", "ground"))))
	var lamp_height := 3.05
	if lamp_model != null:
		var lamp_bounds: AABB = _bounds_provider.call(lamp_model, Transform3D.IDENTITY) if _bounds_provider.is_valid() else AABB(Vector3.ZERO, Vector3.ONE)
		var imported_height := maxf(lamp_bounds.size.y, 0.001)
		lamp_model.scale = Vector3.ONE * (lamp_height / imported_height)
		lamp_model.position.y = -lamp_bounds.position.y * lamp_height / imported_height
		holder.add_child(lamp_model)
	else:
		var pole := MeshInstance3D.new()
		var pole_mesh := BoxMesh.new()
		pole_mesh.size = Vector3(0.12, 2.4, 0.12)
		pole.mesh = pole_mesh
		pole.position.y = 1.2
		var pole_mat := StandardMaterial3D.new()
		pole_mat.albedo_color = Color("#493522")
		pole.material_override = pole_mat
		holder.add_child(pole)
	var bulb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.22
	sphere.height = 0.44
	bulb.mesh = sphere
	bulb.position = Vector3(0, lamp_height * 0.84, 0)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color("#ffd57b")
	bulb.material_override = glow
	holder.add_child(bulb)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, lamp_height * 0.84, 0)
	lamp.light_color = Color(str(light_data.get("color", "#ffc978")))
	lamp.omni_range = float(light_data.get("distance", 8.0))
	lamp.light_energy = 0.0
	lamp.set_meta("night_intensity", float(light_data.get("intensity", 1.7)))
	holder.add_child(lamp)
	_lights.append(lamp)
	if _pick_shape.is_valid():
		_pick_shape.call(holder, Vector3(0, 1.15, 0), 0.55)
	return holder

func apply_night_lighting(daylight: float, lantern_intensity: float) -> void:
	for lamp in _lights:
		if is_instance_valid(lamp):
			lamp.light_energy = (1.0 - daylight) * float(lamp.get_meta("night_intensity", 1.7)) * lantern_intensity

func _load_model(path: String) -> Node3D:
	return _model_loader.call(path) as Node3D if _model_loader.is_valid() else null

func _ground_height(x: float, z: float) -> float:
	return float(_ground_sampler.call(x, z)) if _ground_sampler.is_valid() else 0.0
