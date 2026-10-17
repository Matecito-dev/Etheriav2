@tool
extends EditorExportPlugin

const FEATURE := "etheria_optimized_asset_runtime"
const ACTIVE_ASSET_FEATURE := "etheria_active_assets"
const LEGACY_ACTIVE_ASSET_FEATURE := "etheria_android_active_assets"
const MANIFEST_PATH := "res://assets/optimized/gltfpack-v1.3/manifest.json"
const ACTIVE_MANIFEST_PATH := "res://assets/active/android_active_asset_manifest.json"
const SOURCE_PREFIX := "assets/3d/"
const OPTIMIZED_PREFIX := "assets/optimized/gltfpack-v1.3/"

var _source_catalog_files_to_skip: Dictionary = {}
var _active_asset_files_to_skip: Dictionary = {}


func _get_name() -> String:
	return "Etheria optimized asset export"


func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	_source_catalog_files_to_skip.clear()
	_active_asset_files_to_skip.clear()
	if not features.has(FEATURE):
		return

	var manifest_file := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if manifest_file == null:
		push_warning("Etheria: no se encontró el manifiesto de modelos optimizados; se incluirán los originales.")
		return
	var manifest_value: Variant = JSON.parse_string(manifest_file.get_as_text())
	if not manifest_value is Dictionary:
		push_warning("Etheria: el manifiesto optimizado no es válido; se incluirán los originales.")
		return
	var assets_value: Variant = (manifest_value as Dictionary).get("assets", null)
	if not assets_value is Array or (assets_value as Array).is_empty():
		push_warning("Etheria: el manifiesto optimizado no contiene assets; se incluirán los originales.")
		return

	var validated_models := 0
	var required_source_dependencies: Dictionary = {}
	for asset_value in assets_value as Array:
		if not asset_value is Dictionary:
			_source_catalog_files_to_skip.clear()
			push_warning("Etheria: entrada inválida en el manifiesto; se incluirán los originales.")
			return
		var asset: Dictionary = asset_value
		var source_record_path := _safe_project_path(str(asset.get("source", "")))
		var source_path := source_record_path if source_record_path.begins_with(SOURCE_PREFIX) else SOURCE_PREFIX + source_record_path
		var optimized_path := _safe_project_path(str(asset.get("optimized", "")))
		if not source_path.begins_with(SOURCE_PREFIX) or not optimized_path.begins_with(OPTIMIZED_PREFIX):
			_source_catalog_files_to_skip.clear()
			push_warning("Etheria: el manifiesto contiene una ruta fuera del catálogo previsto; se incluirán los originales.")
			return
		if source_path.get_extension().to_lower() not in ["glb", "gltf"] or not FileAccess.file_exists("res://" + source_path):
			_source_catalog_files_to_skip.clear()
			push_warning("Etheria: falta un modelo fuente; se incluirán los originales.")
			return
		if not ResourceLoader.exists("res://" + optimized_path):
			_source_catalog_files_to_skip.clear()
			push_warning("Etheria: falta un modelo optimizado importado; se incluirán los originales.")
			return
		var optimized_files_value: Variant = asset.get("optimizedFiles", null)
		if not optimized_files_value is Array or (optimized_files_value as Array).is_empty():
			_source_catalog_files_to_skip.clear()
			push_warning("Etheria: faltan dependencias en el manifiesto; se incluirán los originales.")
			return
		for file_value in optimized_files_value as Array:
			if not file_value is Dictionary:
				_source_catalog_files_to_skip.clear()
				push_warning("Etheria: dependencia inválida en el manifiesto; se incluirán los originales.")
				return
			var dependency_path := _safe_project_path(str((file_value as Dictionary).get("path", "")))
			if dependency_path.is_empty() or not FileAccess.file_exists("res://" + dependency_path):
				_source_catalog_files_to_skip.clear()
				push_warning("Etheria: falta una dependencia de modelos optimizados; se incluirán los originales.")
				return
			if dependency_path.begins_with(SOURCE_PREFIX):
				required_source_dependencies[dependency_path] = true
		var source_files_value: Variant = asset.get("sourceFiles", null)
		if not source_files_value is Array:
			_source_catalog_files_to_skip.clear()
			push_warning("Etheria: faltan referencias fuente en el manifiesto; se incluirán los originales.")
			return
		validated_models += 1

	if validated_models != (assets_value as Array).size() or validated_models < 1:
		push_warning("Etheria: no se validó el catálogo completo; se incluirán los originales.")
		return
	var source_catalog_files: Dictionary = {}
	_collect_project_files("res://assets/3d", source_catalog_files)
	if source_catalog_files.is_empty():
		push_warning("Etheria: no se pudo enumerar el catálogo fuente; se incluirán los originales.")
		return
	var manifest_bytes := FileAccess.get_file_as_bytes(MANIFEST_PATH)
	if manifest_bytes.is_empty():
		push_warning("Etheria: no se pudo incluir el manifiesto para el selector de assets; se incluirán los originales.")
		return
	for source_catalog_path in source_catalog_files:
		if not required_source_dependencies.has(source_catalog_path):
			_source_catalog_files_to_skip[source_catalog_path] = true
	add_file(MANIFEST_PATH, manifest_bytes, false)
	print("Etheria export: se excluyen ", _source_catalog_files_to_skip.size(), " archivos de catálogo no necesarios; se conservan en el proyecto las fuentes y se exportan los modelos optimizados con sus texturas requeridas.")
	if _has_active_asset_feature(features):
		var active_manifest_file := FileAccess.open(ACTIVE_MANIFEST_PATH, FileAccess.READ)
		var active_value: Variant = JSON.parse_string(active_manifest_file.get_as_text()) if active_manifest_file != null else null
		if not _active_manifest_is_valid(active_value):
			push_warning("Etheria: el manifiesto Android activo falta, está incompleto o tiene assets ausentes; se exportará el catálogo optimizado completo por seguridad.")
			return
		var active_files: Dictionary = {}
		for path_value in (active_value as Dictionary).get("includeFiles", []) as Array:
			active_files[str(path_value)] = true
		var candidates: Dictionary = {}
		_collect_export_asset_files("res://assets/3d", SOURCE_PREFIX, candidates)
		_collect_export_asset_files("res://assets/optimized/gltfpack-v1.3", OPTIMIZED_PREFIX, candidates)
		for candidate_path in candidates:
			if not active_files.has(candidate_path):
				_active_asset_files_to_skip[candidate_path] = true
		var active_bytes := FileAccess.get_file_as_bytes(ACTIVE_MANIFEST_PATH)
		if active_bytes.is_empty():
			_active_asset_files_to_skip.clear()
			push_warning("Etheria: no se pudo empaquetar el manifiesto Android activo; se incluirán todos los modelos optimizados.")
			return
		add_file(ACTIVE_MANIFEST_PATH, active_bytes, false)
		print("Etheria Android Active Assets: %d rutas requeridas, %d archivos de catálogo omitidos; los originales siguen intactos en el proyecto." % [active_files.size(), _active_asset_files_to_skip.size()])


func _export_file(path: String, _type: String, features: PackedStringArray) -> void:
	if not features.has(FEATURE):
		return
	var normalized_path := path.trim_prefix("res://").replace("\\", "/")
	if normalized_path == MANIFEST_PATH.trim_prefix("res://") or (_has_active_asset_feature(features) and normalized_path == ACTIVE_MANIFEST_PATH.trim_prefix("res://")):
		skip()
		return
	if _has_active_asset_feature(features) and _active_asset_files_to_skip.has(normalized_path):
		skip()
		return
	if _source_catalog_files_to_skip.has(normalized_path):
		skip()


func _export_end() -> void:
	_source_catalog_files_to_skip.clear()
	_active_asset_files_to_skip.clear()


func _collect_project_files(directory: String, output: Dictionary) -> void:
	var handle := DirAccess.open(directory)
	if handle == null:
		return
	handle.list_dir_begin()
	var entry := handle.get_next()
	while not entry.is_empty():
		var full_path := directory.path_join(entry)
		if handle.current_is_dir():
			_collect_project_files(full_path, output)
		else:
			var normalized := full_path.trim_prefix("res://").replace("\\", "/")
			if normalized.begins_with(SOURCE_PREFIX):
				output[normalized] = true
		entry = handle.get_next()
	handle.list_dir_end()


func _collect_export_asset_files(directory: String, expected_prefix: String, output: Dictionary) -> void:
	var handle := DirAccess.open(directory)
	if handle == null:
		return
	handle.list_dir_begin()
	var entry := handle.get_next()
	while not entry.is_empty():
		var full_path := directory.path_join(entry)
		if handle.current_is_dir():
			_collect_export_asset_files(full_path, expected_prefix, output)
		else:
			var normalized := full_path.trim_prefix("res://").replace("\\", "/")
			if normalized.begins_with(expected_prefix):
				output[normalized] = true
		entry = handle.get_next()
	handle.list_dir_end()


func _active_manifest_is_valid(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var manifest: Dictionary = value
	var manifest_version := int(manifest.get("manifestVersion", 0))
	var target := str(manifest.get("target", ""))
	var legacy_manifest := manifest_version == 1 and target == "android-active"
	var shared_manifest := manifest_version == 2 and target == "active-runtime"
	if not legacy_manifest and not shared_manifest:
		return false
	if shared_manifest:
		var layout_file := FileAccess.open("res://assets/layout/default_layout.json", FileAccess.READ)
		if layout_file == null:
			return false
		var layout_value: Variant = JSON.parse_string(layout_file.get_as_text())
		layout_file.close()
		if not layout_value is Dictionary or int(manifest.get("sourceLayoutRevision", -1)) != int(layout_value.get("revision", -2)):
			return false
	var roots: Variant = manifest.get("rootScenes", null)
	var files: Variant = manifest.get("includeFiles", null)
	if not roots is Array or (roots as Array).is_empty() or not files is Array or (files as Array).is_empty():
		return false
	for root_value in roots as Array:
		var root_path := str(root_value)
		if not root_path.begins_with("res://") or not ResourceLoader.exists(root_path):
			return false
	for file_value in files as Array:
		var path := _safe_project_path(str(file_value))
		if path.is_empty() or not (path.begins_with(SOURCE_PREFIX) or path.begins_with(OPTIMIZED_PREFIX)):
			return false
		if not FileAccess.file_exists("res://" + path):
			return false
	return true


func _has_active_asset_feature(features: PackedStringArray) -> bool:
	return features.has(ACTIVE_ASSET_FEATURE) or features.has(LEGACY_ACTIVE_ASSET_FEATURE)

func _safe_project_path(path: String) -> String:
	var normalized := path.replace("\\", "/").trim_prefix("res://")
	if normalized.is_empty() or normalized.begins_with("/") or normalized.contains(":"):
		return ""
	for segment in normalized.split("/", false):
		if segment == ".." or segment == ".":
			return ""
	return normalized
