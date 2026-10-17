extends SceneTree

const REGISTRY := preload("res://features/buildings/voxel_asset_registry.gd")
const BUILDING_RENDERER := preload("res://features/buildings/village_building_renderer.gd")
const LAYOUT_PATH := "res://assets/layout/default_layout.json"
const OPTIMIZED_MANIFEST_PATH := "res://assets/optimized/gltfpack-v1.3/manifest.json"
const OUTPUT_PATH := "res://assets/active/android_active_asset_manifest.json"
const RACES := ["HUMAN", "ELF", "ORC", "DWARF"]

var _source_file_records: Dictionary = {}
var _optimized_file_records: Dictionary = {}
var _model_paths: Dictionary = {}
var _include_files: Dictionary = {}
var _missing: Array[String] = []


func _initialize() -> void:
	var layout := _read_json(LAYOUT_PATH)
	var optimized_manifest := _read_json(OPTIMIZED_MANIFEST_PATH)
	if layout.is_empty() or optimized_manifest.is_empty():
		push_error("No se pudo leer el layout o el manifiesto gltfpack; no se escribió el manifiesto Android activo.")
		quit(1)
		return

	for record_value in optimized_manifest.get("assets", []):
		if not record_value is Dictionary:
			continue
		var record: Dictionary = record_value
		var source := _normalize(str(record.get("source", "")))
		if not source.is_empty() and not source.begins_with("assets/3d/"):
			source = "assets/3d/" + source
		_source_file_records[source] = record
		var optimized := _normalize(str(record.get("optimized", "")))
		if not optimized.is_empty():
			_optimized_file_records[optimized] = record

	_collect_active_models(layout)
	for model_path in _model_paths.keys():
		_add_model_dependencies(str(model_path))

	if not _missing.is_empty():
		push_error("Assets dinámicos no encontrados: " + ", ".join(_missing))
		quit(1)
		return

	var include_list := _include_files.keys()
	include_list.sort()
	var model_list := _model_paths.keys()
	model_list.sort()
	var output := {
		"manifestVersion": 2,
		"target": "active-runtime",
		"platforms": ["android", "web"],
		"generatedBy": "tools/generate_android_active_asset_manifest.gd",
		"rootScenes": ["res://app/app.tscn"],
		"dynamicAssetGroups": [
			"all-city-building-race-tier-variants",
			"published-layout-model-selections",
			"village-decoration-lamps-walls-and-floors",
			"world-map-city-barbarian-and-troop-models",
			"runtime-layout-dependencies-from-gltfpack-manifest"
		],
		"sourceLayoutRevision": int(layout.get("revision", 0)),
		"modelPaths": model_list,
		"includeFiles": include_list
	}
	var directory := DirAccess.open("res://assets")
	if directory == null:
		push_error("No se pudo abrir res://assets.")
		quit(1)
		return
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://assets/active")):
		var make_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/active"))
		if make_error != OK:
			push_error("No se pudo crear assets/active (%s)." % make_error)
			quit(1)
			return
	var file := FileAccess.open(OUTPUT_PATH, FileAccess.WRITE)
	if file == null:
		push_error("No se pudo escribir %s (%s)." % [OUTPUT_PATH, FileAccess.get_open_error()])
		quit(1)
		return
	file.store_string(JSON.stringify(output, "\t") + "\n")
	file.close()
	print("Manifiesto Android activo: %d modelos dinámicos, %d archivos incluidos; layout rev %d." % [model_list.size(), include_list.size(), int(layout.get("revision", 0))])
	quit(0)


func _collect_active_models(layout: Dictionary) -> void:
	var building_types: Array = REGISTRY.TYPE_NAMES.keys()
	var anchor_keys: Array = layout.get("anchors", {}).keys()
	if anchor_keys.is_empty():
		anchor_keys = ["10:10"]
	for race in RACES:
		_add_model(REGISTRY.patrol_character_model(race))
		for building_type_value in building_types:
			var building_type := str(building_type_value)
			for tier in range(1, 6):
				_add_model(REGISTRY.building_model(building_type, race, tier))
				for anchor_key_value in anchor_keys:
					_add_model(BUILDING_RENDERER.resolve_for_layout(layout, building_type, race, tier, str(anchor_key_value)))

	for asset in REGISTRY.DECORATION_ASSETS.keys():
		_add_model(REGISTRY.decoration_path(str(asset), "manifest-static-" + str(asset), "HUMAN"))
	_add_model(REGISTRY.decoration_path("banner", "manifest-banner-human", "HUMAN"))
	_add_model(REGISTRY.decoration_path("banner", "manifest-banner-elf", "ELF"))
	_add_model(REGISTRY.decoration_path("banner", "manifest-banner-orc", "ORC"))
	_add_model(REGISTRY.decoration_path("banner", "manifest-banner-dwarf", "DWARF"))
	for tree_index in range(3):
		_add_model("res://assets/3d/quaternius-stylized-nature/glTF/CommonTree_%d.gltf" % (tree_index + 1))
	for path in [
		REGISTRY.lamp_path("ground"), REGISTRY.lamp_path("wall"), REGISTRY.lamp_path("large"), REGISTRY.lamp_path("voxel"),
		REGISTRY.wall_straight(), REGISTRY.wall_gate(), REGISTRY.wall_corner(), REGISTRY.village_wall_straight(),
		REGISTRY.village_wall_door(), REGISTRY.village_wall_window(), REGISTRY.village_roof("small"),
		REGISTRY.village_roof("large"), REGISTRY.village_tower_roof(), REGISTRY.quarry_rock(0), REGISTRY.quarry_rock(1),
		REGISTRY.plaza_floor("stone"), REGISTRY.plaza_floor("brick"), REGISTRY.plaza_floor("red_brick"),
		REGISTRY.plaza_floor("wood"), REGISTRY.castle_tower(),
		"res://assets/3d/kaykit-medieval-hex/gltf/decoration/props/tent.gltf",
		"res://assets/3d/kaykit-adventurers/Knight.glb", "res://assets/3d/kaykit-adventurers/Barbarian.glb",
		"res://assets/3d/kaykit-adventurers/Rogue.glb"
	]:
		_add_model(str(path))

	# Dynamic layout objects can select models by either res:// path or stable pack asset ID.
	for selections_key in ["modelSelections", "modelSelectionsByLevel", "modelSelectionsByRace", "modelSelectionsByRaceAndLevel"]:
		_collect_selection_tree(layout.get(selections_key, {}))
	var editor: Variant = layout.get("editor", {})
	if editor is Dictionary:
		_collect_selection_tree(editor)
	for collection_key in ["sceneObjects", "decorations"]:
		var collection: Variant = layout.get(collection_key, [])
		if collection is Array:
			for item_value in collection:
				if item_value is Dictionary:
					var item: Dictionary = item_value
					var asset := str(item.get("asset", ""))
					if not asset.is_empty():
						_add_model(REGISTRY.decoration_path(asset, str(item.get("id", asset)), str(item.get("race", "HUMAN"))))
					_collect_selection_tree(item)


func _collect_selection_tree(value: Variant) -> void:
	if value is Dictionary:
		var data: Dictionary = value
		if data.has("assetPath") or data.has("assetId"):
			var model_path := REGISTRY.resolve_selection(data)
			if model_path.is_empty():
				_missing.append("selección " + str(data.get("assetId", data.get("assetPath", "desconocida"))))
			else:
				_add_model(model_path)
		for nested_value in data.values():
			_collect_selection_tree(nested_value)
	elif value is Array:
		for nested_value in value:
			_collect_selection_tree(nested_value)


func _add_model(path_value: String) -> void:
	var path := path_value.replace("\\", "/")
	if path.begins_with("res://assets/3d/") and (path.to_lower().ends_with(".glb") or path.to_lower().ends_with(".gltf")):
		_model_paths[path] = true


func _add_model_dependencies(model_path: String) -> void:
	var relative := _normalize(model_path)
	if not FileAccess.file_exists("res://" + relative):
		_missing.append(model_path)
		return
	if relative.begins_with("assets/optimized/gltfpack-v1.3/"):
		var optimized_key := relative
		if not _optimized_file_records.has(optimized_key):
			_missing.append("sin registro optimizado " + model_path)
			return
		_add_record_files(_optimized_file_records[optimized_key], "optimizedFiles")
		return
	if _source_file_records.has(relative):
		_add_record_files(_source_file_records[relative], "optimizedFiles")
		return
	_include_files[relative] = true
	if relative.to_lower().ends_with(".gltf"):
		var document := _read_json("res://" + relative)
		for section in ["buffers", "images"]:
			var entries: Variant = document.get(section, [])
			if not entries is Array:
				continue
			for entry_value in entries:
				if not entry_value is Dictionary:
					continue
				var uri := str(entry_value.get("uri", ""))
				if uri.is_empty() or uri.begins_with("data:"):
					continue
				var dependency := relative.get_base_dir().path_join(uri).simplify_path()
				if not FileAccess.file_exists("res://" + dependency):
					_missing.append("%s -> %s" % [relative, dependency])
				else:
					_include_files[dependency] = true


func _add_record_files(record: Dictionary, field: String) -> void:
	var records: Variant = record.get(field, [])
	if not records is Array or records.is_empty():
		_missing.append("dependencias vacías: " + str(record.get("source", record.get("optimized", "modelo"))))
		return
	for dependency_value in records:
		if not dependency_value is Dictionary:
			_missing.append("dependencia inválida")
			continue
		var dependency := _normalize(str((dependency_value as Dictionary).get("path", "")))
		if dependency.is_empty() or not FileAccess.file_exists("res://" + dependency):
			_missing.append("dependencia ausente " + dependency)
		else:
			_include_files[dependency] = true


func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var value: Variant = JSON.parse_string(file.get_as_text())
	return value as Dictionary if value is Dictionary else {}


func _normalize(path: String) -> String:
	return path.replace("\\", "/").trim_prefix("res://").trim_prefix("/")
