extends Node3D

## Procedural, articulated voxel guard used for ambient village patrols.
## The imported village packs do not contain a rigged humanoid, so this keeps
## the patrol animated without depending on a model from the retired art set.

var _left_leg: Node3D
var _right_leg: Node3D
var _left_arm: Node3D
var _right_arm: Node3D
var _torso: MeshInstance3D
var _walk_time := 0.0
var _phase_offset := 0.0
var _box_mesh_cache: Dictionary = {}
var _material_cache: Dictionary = {}

func configure_guard(race: String = "human", guard_index: int = 0) -> void:
	_phase_offset = float(guard_index) * 2.094
	var orc := race.to_lower().contains("orc")
	var cloth := Color("#8e3223") if orc else Color("#315447")
	var armor := Color("#d7a934") if orc else Color("#8999a0")
	var armor_dark := Color("#76501d") if orc else Color("#38464b")
	var leather := Color("#593525")
	var skin := Color("#a96f48") if orc else Color("#d3a27a")
	var steel := Color("#bdc5c5")
	var gold := Color("#f0cf71")

	# Torso and belt
	_torso = _box(self, "Túnica", Vector3(0.64, 0.68, 0.38), Vector3(0, 1.22, 0), cloth)
	_box(self, "Cinturón", Vector3(0.66, 0.12, 0.41), Vector3(0, 0.91, 0), leather)
	_box(self, "Hebilla", Vector3(0.13, 0.13, 0.04), Vector3(0, 0.92, 0.23), gold)
	_box(self, "Peto", Vector3(0.50, 0.42, 0.08), Vector3(0, 1.27, 0.22), armor)
	_box(self, "Insignia", Vector3(0.12, 0.18, 0.035), Vector3(0, 1.27, 0.27), gold)
	_box(self, "Capa", Vector3(0.44, 0.57, 0.08), Vector3(0, 1.25, -0.24), cloth.darkened(0.18))

	# Head, face and helmet
	_box(self, "Cuello", Vector3(0.22, 0.15, 0.22), Vector3(0, 1.62, 0), skin)
	_box(self, "Cabeza", Vector3(0.38, 0.40, 0.34), Vector3(0, 1.87, 0), skin)
	_box(self, "Yelmo", Vector3(0.46, 0.20, 0.42), Vector3(0, 2.12, 0), armor_dark)
	_box(self, "Cresta del yelmo", Vector3(0.12, 0.19, 0.16), Vector3(0, 2.29, -0.01), armor)
	_box(self, "Visera", Vector3(0.39, 0.09, 0.12), Vector3(0, 1.98, 0.19), armor)
	_box(self, "Rendija", Vector3(0.23, 0.035, 0.025), Vector3(0, 1.96, 0.26), Color("#242522"))

	# Articulated legs and boots.
	_left_leg = _pivot("Pierna izquierda", Vector3(-0.18, 0.83, 0))
	_right_leg = _pivot("Pierna derecha", Vector3(0.18, 0.83, 0))
	for leg in [_left_leg, _right_leg]:
		_box(leg, "Greba", Vector3(0.25, 0.48, 0.29), Vector3(0, -0.23, 0), armor_dark)
		_box(leg, "Bota", Vector3(0.29, 0.16, 0.39), Vector3(0, -0.48, 0.06), leather)
	_box(_left_leg, "Rodillera", Vector3(0.27, 0.15, 0.31), Vector3(0, -0.07, 0.02), armor)
	_box(_right_leg, "Rodillera", Vector3(0.27, 0.15, 0.31), Vector3(0, -0.07, 0.02), armor)

	# Arm pivots swing opposite the legs to make the patrol read as walking.
	_left_arm = _pivot("Brazo izquierdo", Vector3(-0.39, 1.47, 0))
	_right_arm = _pivot("Brazo derecho", Vector3(0.39, 1.47, 0))
	for arm in [_left_arm, _right_arm]:
		_box(arm, "Hombrera", Vector3(0.30, 0.25, 0.38), Vector3(0, -0.05, 0), armor)
		_box(arm, "Brazal", Vector3(0.23, 0.43, 0.25), Vector3(0, -0.34, 0), cloth)
		_box(arm, "Guante", Vector3(0.24, 0.18, 0.27), Vector3(0, -0.62, 0.02), leather)

	# Shield on the left arm; sword and hilt on the right hand.
	_box(_left_arm, "Escudo", Vector3(0.40, 0.50, 0.10), Vector3(-0.02, -0.39, 0.18), armor_dark)
	_box(_left_arm, "Frente del escudo", Vector3(0.29, 0.38, 0.04), Vector3(-0.02, -0.39, 0.25), armor)
	_box(_left_arm, "Emblema del escudo", Vector3(0.12, 0.20, 0.03), Vector3(-0.02, -0.39, 0.28), gold)
	_box(_right_arm, "Empuñadura", Vector3(0.09, 0.25, 0.09), Vector3(0.02, -0.68, 0.08), leather)
	_box(_right_arm, "Guarda", Vector3(0.30, 0.07, 0.08), Vector3(0.02, -0.79, 0.08), gold)
	_box(_right_arm, "Hoja", Vector3(0.10, 0.60, 0.055), Vector3(0.02, -1.11, 0.08), steel)
	_box(_right_arm, "Punta", Vector3(0.08, 0.12, 0.055), Vector3(0.02, -1.46, 0.08), steel)

func _process(delta: float) -> void:
	_walk_time += delta
	var gait := _walk_time * 7.0 + _phase_offset
	if is_instance_valid(_left_leg):
		_left_leg.rotation.x = sin(gait) * 0.42
	if is_instance_valid(_right_leg):
		_right_leg.rotation.x = sin(gait + PI) * 0.42
	if is_instance_valid(_left_arm):
		_left_arm.rotation.x = sin(gait + PI) * 0.30
	if is_instance_valid(_right_arm):
		_right_arm.rotation.x = sin(gait) * 0.30
	if is_instance_valid(_torso):
		_torso.position.y = 1.22 + absf(sin(gait * 2.0)) * 0.025

func _pivot(node_name: String, at: Vector3) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = node_name
	pivot.position = at
	add_child(pivot)
	return pivot

func _box(parent: Node3D, node_name: String, dimensions: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var mesh_key := "%.3f:%.3f:%.3f" % [dimensions.x, dimensions.y, dimensions.z]
	var box := _box_mesh_cache.get(mesh_key) as BoxMesh
	if box == null:
		box = BoxMesh.new()
		box.size = dimensions
		_box_mesh_cache[mesh_key] = box
	mesh_instance.mesh = box
	var material_key := color.to_html()
	var material := _material_cache.get(material_key) as StandardMaterial3D
	if material == null:
		material = StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.88
		_material_cache[material_key] = material
	mesh_instance.material_override = material
	mesh_instance.position = at
	parent.add_child(mesh_instance)
	return mesh_instance
