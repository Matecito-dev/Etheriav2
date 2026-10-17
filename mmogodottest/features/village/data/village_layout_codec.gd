@tool
class_name VillageLayoutCodec
extends RefCounted

const CURRENT_VERSION := 4
const MAX_DOCUMENT_BYTES := 16 * 1024 * 1024

static func parse_text(text: String) -> Dictionary:
	if text.to_utf8_buffer().size() > MAX_DOCUMENT_BYTES:
		return {"error": "El archivo de diseño supera el límite de 16 MB."}
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		return {"error": "El JSON debe contener un objeto de diseño."}
	var document: Dictionary = parsed.duplicate(true)
	var issues := validate(document)
	if not issues.is_empty():
		return {"error": "El diseño contiene datos inválidos.", "issues": issues}
	return {"layout": document}

static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "No existe el archivo: " + path}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "No se pudo leer el archivo de diseño."}
	return parse_text(file.get_as_text())

static func validate(layout: Dictionary) -> PackedStringArray:
	var issues := PackedStringArray()
	var version := int(layout.get("version", 1))
	if version < 1 or version > CURRENT_VERSION:
		issues.append("Versión de diseño no compatible: %d" % version)
	var anchors: Variant = layout.get("anchors", {})
	if not anchors is Dictionary:
		issues.append("anchors debe ser un objeto.")
	else:
		for key in anchors:
			var anchor: Variant = anchors[key]
			if not anchor is Dictionary:
				issues.append("Ancla %s debe ser un objeto." % str(key))
				continue
			for field in ["x", "y"]:
				if not _normalized_value(anchor, field):
					issues.append("Ancla %s: %s debe estar entre 0 y 1." % [str(key), field])
			for field in ["scale", "rotation"]:
				if anchor.has(field) and not VillageCoordinates.finite_number(anchor[field]):
					issues.append("Ancla %s: %s debe ser un número finito." % [str(key), field])
	var roads: Variant = layout.get("roads", [])
	if not roads is Array:
		issues.append("roads debe ser una lista.")
	else:
		var road_ids := {}
		for road in roads:
			if not road is Dictionary:
				issues.append("Cada camino debe ser un objeto.")
				continue
			var road_id := str(road.get("id", ""))
			if road_id.is_empty() or road_ids.has(road_id):
				issues.append("Los caminos necesitan IDs únicos y no vacíos.")
			else:
				road_ids[road_id] = true
			var points: Variant = road.get("points", [])
			if not points is Array or points.size() < 2:
				issues.append("Camino %s necesita al menos dos puntos." % road_id)
				continue
			for point in points:
				if not point is Dictionary or not _normalized_value(point, "x") or not (_normalized_value(point, "z") or _normalized_value(point, "y")):
					issues.append("Camino %s contiene un punto fuera de rango." % road_id)
			if road.has("width") and (not VillageCoordinates.finite_number(road.width) or float(road.width) < 0.1 or float(road.width) > 10.0):
				issues.append("Camino %s: ancho fuera del rango 0.1–10." % road_id)
	_validate_object_array(layout.get("decorations", []), "decorations", issues, true)
	_validate_object_array(layout.get("sceneObjects", []), "sceneObjects", issues, false)
	_validate_rectangle(layout, "wall", issues, 1.0, 50.0)
	_validate_rectangle(layout, "plaza", issues, 0.5, 30.0)
	if layout.has("wall") and layout.wall is Dictionary:
		var wall: Dictionary = layout.wall
		if wall.has("gateSide") and str(wall.gateSide) not in ["north", "south", "east", "west"]:
			issues.append("wall.gateSide debe ser north, south, east o west.")
		if wall.has("gateOffset") and (not VillageCoordinates.finite_number(wall.gateOffset) or absf(float(wall.gateOffset)) > 0.5):
			issues.append("wall.gateOffset debe estar entre -0.5 y 0.5.")
		for field in ["height", "thickness"]:
			if wall.has(field) and (not VillageCoordinates.finite_number(wall[field]) or float(wall[field]) <= 0.0 or float(wall[field]) > 8.0):
				issues.append("wall.%s debe ser positivo y no superar 8 m." % field)
	if layout.has("plaza") and layout.plaza is Dictionary and layout.plaza.has("material") and str(layout.plaza.material) not in ["stone", "cobble", "dirt", "wood"]:
		issues.append("plaza.material no es compatible con la aldea.")
	_validate_lighting(layout.get("lighting", {}), issues)
	var terrain: Variant = layout.get("terrain", {})
	if not terrain is Dictionary:
		issues.append("terrain debe ser un objeto.")
	elif not terrain.is_empty():
		var resolution := int(terrain.get("resolution", 33))
		if resolution < 2 or resolution > 129:
			issues.append("terrain.resolution debe estar entre 2 y 129.")
		else:
			for field in ["heights", "materials"]:
				var values: Variant = terrain.get(field, [])
				if not values is Array or values.size() != resolution * resolution:
					issues.append("terrain.%s debe tener resolution² valores." % field)
				elif field == "heights":
					for value in values:
						if not VillageCoordinates.finite_number(value):
							issues.append("terrain.heights contiene un valor no finito.")
							break
				else:
					for value in values:
						if not (value is int or value is float) or int(value) < 0 or int(value) > 4:
							issues.append("terrain.materials solo admite índices de 0 a 4.")
							break
	return issues

static func save_atomic(path: String, layout: Dictionary) -> Dictionary:
	var issues := validate(layout)
	if not issues.is_empty():
		return {"error": "El diseño no se guardó porque tiene errores.", "issues": issues}
	var absolute_path := ProjectSettings.globalize_path(path)
	# Godot can save the canonical scene many times during iterative authoring.
	# Keep the recoverable backup stable when its derived JSON did not change.
	if FileAccess.file_exists(absolute_path):
		var existing: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if existing is Dictionary and hash(existing) == hash(layout):
			return {"path": path, "hash": hash(layout), "backup": "", "unchanged": true}
	var directory_error := DirAccess.make_dir_recursive_absolute(absolute_path.get_base_dir())
	if directory_error != OK:
		return {"error": "No se pudo crear la carpeta de destino del diseño."}
	var temporary_path := absolute_path + ".tmp"
	var backup_path := absolute_path + ".bak"
	var file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if file == null:
		return {"error": "No se pudo crear el archivo temporal."}
	file.store_string(JSON.stringify(layout, "\t", true, true))
	file.flush()
	file.close()
	var had_original := FileAccess.file_exists(absolute_path)
	if had_original:
		if FileAccess.file_exists(backup_path):
			DirAccess.remove_absolute(backup_path)
		var backup_error := DirAccess.rename_absolute(absolute_path, backup_path)
		if backup_error != OK:
			DirAccess.remove_absolute(temporary_path)
			return {"error": "No se pudo crear la copia recuperable del diseño."}
	var rename_error := DirAccess.rename_absolute(temporary_path, absolute_path)
	if rename_error != OK:
		if had_original and FileAccess.file_exists(backup_path):
			DirAccess.rename_absolute(backup_path, absolute_path)
		DirAccess.remove_absolute(temporary_path)
		return {"error": "No se pudo reemplazar el diseño; se restauró la copia anterior."}
	return {"path": path, "hash": hash(layout), "backup": backup_path if had_original else ""}

static func hash(layout: Dictionary) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(JSON.stringify(layout, "\t", true, true).to_utf8_buffer())
	return context.finish().hex_encode()

static func _normalized_value(data: Dictionary, field: String) -> bool:
	return data.has(field) and VillageCoordinates.finite_number(data[field]) and float(data[field]) >= 0.0 and float(data[field]) <= 1.0

static func _validate_object_array(value: Variant, field: String, issues: PackedStringArray, legacy: bool) -> void:
	if not value is Array:
		issues.append(field + " debe ser una lista.")
		return
	var ids := {}
	var npc_spawn_count := 0
	for item in value:
		if not item is Dictionary:
			issues.append("Cada elemento de %s debe ser un objeto." % field)
			continue
		var object_id := str(item.get("id", ""))
		if object_id.is_empty() and not legacy:
			issues.append("Cada elemento de %s necesita un ID estable." % field)
		elif not object_id.is_empty() and ids.has(object_id):
			issues.append("ID duplicado %s en %s." % [object_id, field])
		elif not object_id.is_empty():
			ids[object_id] = true
		for axis in ["x", "z"]:
			var alternate: String = "y" if axis == "z" else str(axis)
			if item.has(axis) or item.has(alternate):
				if not _normalized_value(item, axis) and not _normalized_value(item, alternate):
					issues.append("Elemento %s tiene una coordenada fuera de rango." % object_id)
					break
		for field_name in ["scale", "rotation"]:
			if item.has(field_name) and not VillageCoordinates.finite_number(item[field_name]):
				issues.append("Elemento %s tiene %s no finito." % [object_id, field_name])
		if item.has("scale") and (float(item.scale) < 0.05 or float(item.scale) > 5.0):
			issues.append("Elemento %s tiene escala fuera de 0.05–5." % object_id)
		if not legacy:
			var kind := str(item.get("kind", ""))
			if kind == "npc_spawn":
				npc_spawn_count += 1
			if kind not in ["decoration", "lamp", "npc_spawn", "ambient_effect"]:
				issues.append("Elemento %s tiene un tipo de escena no compatible." % object_id)
			for axis in ["x", "z"]:
				if not _normalized_value(item, axis):
					issues.append("Elemento %s necesita coordenadas x/z entre 0 y 1." % object_id)
					break
			if kind == "npc_spawn" and str(item.get("npcType", "")) != "guard":
				issues.append("El punto NPC %s necesita un tipo de guardia compatible." % object_id)
			if kind == "ambient_effect":
				if str(item.get("effectType", "")) not in ["smoke", "fireflies", "embers", "leaves", "mist"]:
					issues.append("El efecto %s no es compatible." % object_id)
				if item.has("intensity") and (not VillageCoordinates.finite_number(item.intensity) or float(item.intensity) < 0.25 or float(item.intensity) > 2.0):
					issues.append("La intensidad del efecto %s debe estar entre 0.25 y 2." % object_id)
	if not legacy and npc_spawn_count > 12:
		issues.append("sceneObjects admite hasta 12 puntos de guardia.")

static func _validate_rectangle(layout: Dictionary, key: String, issues: PackedStringArray, min_size: float, max_size: float) -> void:
	if not layout.has(key):
		return
	var value: Variant = layout[key]
	if not value is Dictionary:
		issues.append("%s debe ser un objeto." % key)
		return
	for field in ["x", "z"]:
		if value.has(field) and not _normalized_value(value, field):
			issues.append("%s.%s debe estar entre 0 y 1." % [key, field])
	for field in ["width", "depth"]:
		if value.has(field) and (not VillageCoordinates.finite_number(value[field]) or float(value[field]) < min_size or float(value[field]) > max_size):
			issues.append("%s.%s debe estar entre %.1f y %.1f m." % [key, field, min_size, max_size])
	if value.has("rotation") and not VillageCoordinates.finite_number(value.rotation):
		issues.append("%s.rotation debe ser finito." % key)
	if value.has("enabled") and not value.enabled is bool:
		issues.append("%s.enabled debe ser booleano." % key)

static func _validate_lighting(value: Variant, issues: PackedStringArray) -> void:
	if not value is Dictionary:
		issues.append("lighting debe ser un objeto.")
		return
	for field in ["sunIntensity", "ambientIntensity", "windowIntensity", "lanternIntensity"]:
		if value.has(field) and (not VillageCoordinates.finite_number(value[field]) or float(value[field]) < 0.0 or float(value[field]) > 8.0):
			issues.append("lighting.%s debe estar entre 0 y 8." % field)
	if value.has("shadows") and not value.shadows is bool:
		issues.append("lighting.shadows debe ser booleano.")
