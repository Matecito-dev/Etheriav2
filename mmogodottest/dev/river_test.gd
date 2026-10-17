extends Node3D

const CHUNK_BUILDER := preload("res://features/worldmap/terrain/world_map_chunk_builder.gd")
const MATERIALS := preload("res://features/worldmap/terrain/world_map_materials.gd")

var river_half_width := 2
var river_flow := 220
var lake_enabled := true
var _terrain_mesh: MeshInstance3D
var _water_mesh: MeshInstance3D
var _status: Label

func _ready() -> void:
	_build_stage()
	_rebuild_terrain()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_BRACKETLEFT:
			river_half_width = maxi(1, river_half_width - 1)
			_rebuild_terrain()
		KEY_BRACKETRIGHT:
			river_half_width = mini(8, river_half_width + 1)
			_rebuild_terrain()
		KEY_L:
			lake_enabled = not lake_enabled
			_rebuild_terrain()
		KEY_R:
			_rebuild_terrain()

func _build_stage() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#9fb3a4")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#c5d3cb")
	environment.ambient_light_energy = 0.72
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.name = "Luz de trabajo"
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	add_child(sun)
	var camera := Camera3D.new()
	camera.name = "Cámara de prueba de cauce"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 5200.0
	camera.far = 14000.0
	camera.position = Vector3(2800, 5100, 3600)
	add_child(camera)
	camera.look_at(Vector3.ZERO, Vector3.UP)
	camera.current = true
	_terrain_mesh = MeshInstance3D.new()
	_terrain_mesh.name = "Terreno WorldTerrain V3"
	add_child(_terrain_mesh)
	_water_mesh = MeshInstance3D.new()
	_water_mesh.name = "Agua del constructor WorldMap"
	add_child(_water_mesh)
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 14)
	panel.custom_minimum_size = Vector2(370, 74)
	overlay.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	panel.add_child(column)
	var title := Label.new()
	title.text = "ETHERIA · LABORATORIO DE RÍOS"
	title.add_theme_color_override("font_color", Color("#e5c67f"))
	column.add_child(title)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)

func _rebuild_terrain() -> void:
	var terrain := _make_terrain_data()
	var arrays := CHUNK_BUILDER.build_chunk_arrays(terrain, 0, 0, 1)
	if arrays.is_empty():
		push_error("El constructor no pudo generar la muestra de terreno.")
		return
	_terrain_mesh.mesh = _arrays_to_mesh(arrays)
	_terrain_mesh.material_override = MATERIALS.make_terrain_material("medium")
	var water_vertices: PackedVector3Array = arrays.get("water_vertices", PackedVector3Array())
	if water_vertices.is_empty():
		push_error("El constructor no produjo el cauce de prueba.")
		return
	_water_mesh.mesh = _arrays_to_mesh(arrays, true)
	_water_mesh.material_override = MATERIALS.make_water_material("high")
	if is_instance_valid(_status):
		_status.text = "Ancho: %d celdas · lago: %s · [ y ] ajustan ancho · L alterna lago · R regenera" % [river_half_width * 2 + 1, "sí" if lake_enabled else "no"]

func _make_terrain_data() -> Dictionary:
	const COLS := 65
	const ROWS := 65
	var count := COLS * ROWS
	var cells := PackedByteArray()
	var heights := PackedByteArray()
	var flows := PackedByteArray()
	var lakes := PackedByteArray()
	var moisture := PackedByteArray()
	cells.resize(count)
	heights.resize(count)
	flows.resize(count)
	lakes.resize(count)
	moisture.resize(count)
	for row in range(ROWS):
		var channel_center := 32 + roundi(sin(float(row) * 0.105) * 6.0)
		for col in range(COLS):
			var index := row * COLS + col
			var distance_to_channel := absi(col - channel_center)
			var ground_height := 13 + roundi(sin(float(col) * 0.12) * 1.8 + cos(float(row) * 0.09) * 1.8)
			if distance_to_channel <= river_half_width:
				ground_height = 7 + mini(distance_to_channel, river_half_width)
				flows[index] = maxi(0, river_flow - distance_to_channel * 28)
			cells[index] = 0
			heights[index] = clampi(ground_height, 0, 255)
			moisture[index] = clampi(110 + (river_half_width - distance_to_channel) * 18, 0, 255)
		if lake_enabled and row in range(29, 36):
			for col in range(46, 54):
				var lake_index := row * COLS + col
				lakes[lake_index] = 1
				heights[lake_index] = 8
	return {"cols": COLS, "rows": ROWS, "width": 4000.0, "height": 4000.0, "seed": 27183, "cells": cells, "heights": heights, "river_flow": flows, "lake_mask": lakes, "moisture": moisture}

func _arrays_to_mesh(data: Dictionary, water: bool = false) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	if water:
		arrays[Mesh.ARRAY_VERTEX] = data["water_vertices"]
		arrays[Mesh.ARRAY_INDEX] = data["water_indices"]
	else:
		arrays[Mesh.ARRAY_VERTEX] = data["vertices"]
		arrays[Mesh.ARRAY_NORMAL] = data["normals"]
		arrays[Mesh.ARRAY_COLOR] = data["colors"]
		arrays[Mesh.ARRAY_TEX_UV] = data["uvs"]
		arrays[Mesh.ARRAY_INDEX] = data["indices"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
