extends Node

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var packed := load("res://dev/river_test.tscn") as PackedScene
	if packed == null:
		_fail("The standalone river lab could not be loaded.")
		return
	var lab := packed.instantiate()
	get_tree().root.add_child(lab)
	await get_tree().process_frame
	var terrain_mesh := lab.get_node_or_null("Terreno WorldTerrain V3") as MeshInstance3D
	var water_mesh := lab.get_node_or_null("Agua del constructor WorldMap") as MeshInstance3D
	if terrain_mesh == null or terrain_mesh.mesh == null or water_mesh == null or water_mesh.mesh == null:
		_fail("The river lab did not instantiate terrain and water geometry.")
		return
	if not water_mesh.material_override is ShaderMaterial:
		_fail("The river lab should use the production animated water shader material.")
		return
	var terrain_surface := terrain_mesh.mesh.surface_get_arrays(0)
	var water_surface := water_mesh.mesh.surface_get_arrays(0)
	var terrain_vertices: PackedVector3Array = terrain_surface[Mesh.ARRAY_VERTEX]
	var water_vertices: PackedVector3Array = water_surface[Mesh.ARRAY_VERTEX]
	if terrain_vertices.is_empty() or terrain_vertices.size() > 4225 * 6 or water_vertices.is_empty():
		_fail("The shared WorldMap builder did not produce a complete terrain and river fixture.")
		return
	lab.set("river_half_width", 4)
	lab.set("lake_enabled", false)
	lab.call("_rebuild_terrain")
	if (lab.get_node("Agua del constructor WorldMap") as MeshInstance3D).mesh == null:
		_fail("Changing the river settings did not rebuild the live water layer.")
		return
	lab.queue_free()
	await get_tree().process_frame
	var lighting_packed := load("res://dev/lighting_lab.tscn") as PackedScene
	if lighting_packed == null:
		_fail("The standalone lighting lab could not be loaded.")
		return
	var lighting := lighting_packed.instantiate()
	get_tree().root.add_child(lighting)
	await get_tree().process_frame
	var sky := lighting.get_node_or_null("Cielo Etheria editable")
	if sky == null:
		_fail("The lighting lab did not use the shared Etheria sky scene.")
		return
	lighting.call("_set_preview_hour", 0.0)
	if not is_equal_approx(float(sky.get("preview_hour")), 0.0):
		_fail("The lighting lab did not apply its night preset.")
		return
	lighting.call("_use_shared_clock")
	if not bool(sky.get("follow_shared_clock")):
		_fail("The lighting lab did not switch back to the authoritative shared clock.")
		return
	lighting.queue_free()
	await get_tree().process_frame
	var performance_packed := load("res://dev/performance_lab.tscn") as PackedScene
	if performance_packed == null:
		_fail("The standalone performance lab could not be loaded.")
		return
	var performance_lab := performance_packed.instantiate()
	get_tree().root.add_child(performance_lab)
	await get_tree().process_frame
	var instances := performance_lab.get_node_or_null("Instancias de prueba") as MultiMeshInstance3D
	if instances == null or instances.multimesh == null or instances.multimesh.instance_count != 250:
		_fail("The performance lab did not create its initial batched sample.")
		return
	performance_lab.call("_set_instance_count", 1000)
	if instances.multimesh.instance_count != 1000:
		_fail("Changing the performance sample size did not rebuild the MultiMesh.")
		return
	print("Standalone labs smoke OK: river lab uses production terrain/water, lighting lab uses the shared sky and server clock, performance lab measures configurable MultiMesh scenes.")
	performance_lab.queue_free()
	await get_tree().process_frame
	get_tree().quit()

func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
