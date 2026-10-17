@tool
class_name WorldMapDraftStore
extends RefCounted

const ROOT := "user://world_drafts"

static func directory_for(world_id: String) -> String:
	var safe_id := world_id.validate_filename()
	return ROOT.path_join(safe_id)

static func save_admin_secret(secret: String) -> Error:
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ROOT))
	if error != OK and error != ERR_ALREADY_EXISTS:
		return error
	var file := FileAccess.open(ROOT.path_join("admin_secret.txt"), FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(secret.strip_edges())
	file.close()
	return OK

static func load_admin_secret() -> String:
	var file := FileAccess.open(ROOT.path_join("admin_secret.txt"), FileAccess.READ)
	if file == null:
		return ""
	var secret := file.get_as_text().strip_edges()
	file.close()
	return secret

static func save_draft(world_id: String, draft: Dictionary) -> Error:
	var dir := directory_for(world_id)
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if error != OK and error != ERR_ALREADY_EXISTS:
		return error
	var file := FileAccess.open(dir.path_join("draft.json"), FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(draft, "\t"))
	file.close()
	return OK

static func load_draft(world_id: String) -> Dictionary:
	var file := FileAccess.open(directory_for(world_id).path_join("draft.json"), FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary and int(parsed.get("schemaVersion", 0)) == 1 and str(parsed.get("worldId", "")) == world_id else {}

static func save_preview(world_id: String, compressed_ewm3: PackedByteArray) -> Error:
	var dir := directory_for(world_id)
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if error != OK and error != ERR_ALREADY_EXISTS:
		return error
	var file := FileAccess.open(dir.path_join("preview.ewm3.gz"), FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(compressed_ewm3)
	file.close()
	return OK

static func set_f5_enabled(world_id: String, enabled: bool) -> Error:
	var dir := directory_for(world_id)
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if error != OK and error != ERR_ALREADY_EXISTS:
		return error
	var file := FileAccess.open(dir.path_join("f5.enabled"), FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string("true" if enabled else "false")
	file.close()
	return OK

static func is_f5_enabled(world_id: String) -> bool:
	var file := FileAccess.open(directory_for(world_id).path_join("f5.enabled"), FileAccess.READ)
	if file == null:
		return false
	var enabled := file.get_as_text().strip_edges().to_lower() == "true"
	file.close()
	return enabled

static func prefabs_directory(world_id: String) -> String:
	return directory_for(world_id).path_join("prefabs")

static func save_prefab(world_id: String, name: String, prefab: Dictionary) -> Error:
	var safe_name := name.strip_edges().validate_filename()
	if safe_name.is_empty() or safe_name in [".", ".."]: return ERR_INVALID_PARAMETER
	var dir := prefabs_directory(world_id)
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if error != OK and error != ERR_ALREADY_EXISTS: return error
	var file := FileAccess.open(dir.path_join(safe_name + ".json"), FileAccess.WRITE)
	if file == null: return FileAccess.get_open_error()
	file.store_string(JSON.stringify(prefab, "\t"))
	file.close()
	return OK

static func load_prefab(world_id: String, name: String) -> Dictionary:
	var safe_name := name.strip_edges().validate_filename()
	if safe_name.is_empty(): return {}
	var file := FileAccess.open(prefabs_directory(world_id).path_join(safe_name + ".json"), FileAccess.READ)
	if file == null: return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary and int(parsed.get("schemaVersion", 0)) == 1 else {}

static func list_prefabs(world_id: String) -> PackedStringArray:
	var result := PackedStringArray()
	var dir := DirAccess.open(prefabs_directory(world_id))
	if dir == null: return result
	for file_name in dir.get_files():
		if file_name.ends_with(".json"): result.append(file_name.trim_suffix(".json"))
	result.sort()
	return result
