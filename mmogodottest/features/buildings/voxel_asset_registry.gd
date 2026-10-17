@tool
extends RefCounted

## Stable presentation registry for the first shared voxel village. Functional
## building IDs and progression remain owned by Etheria's game state.
const ROOT := "res://assets/3d/etheria-village-voxel/"
const OPTIMIZED_ASSET_ROOT := "res://assets/optimized/gltfpack-v1.3/"
const KAYKIT_ROOT := "res://assets/3d/kaykit-medieval-hex/"
const KAYKIT_BUILDINGS_ROOT := KAYKIT_ROOT + "gltf/buildings/"
const KAYKIT_ADVENTURERS_ROOT := "res://assets/3d/kaykit-adventurers/"
const KAYKIT_ADVENTURERS_PACK := "kaykit-adventurers"
const FELIX_ROOT := ROOT + "felix-medieval/"
const DUNGEON_ROOT := ROOT + "felix-dungeon/GLFT/"
const VOX_ROOT := ROOT + "vox/"
const QUATERNIUS_MEDIEVAL_ROOT := "res://assets/3d/quaternius-medieval-modular/glTF/"
const QUATERNIUS_NATURE_ROOT := "res://assets/3d/quaternius-stylized-nature/glTF/"
const QUATERNIUS_VILLAGE_ROOT := "res://assets/3d/quaternius-medieval-village/"
const KENNEY_FANTASY_ROOT := "res://assets/3d/kenney-fantasy-town/"
const OPTIMIZED_EXPORT_FEATURE := "etheria_optimized_asset_runtime"
const OPTIMIZED_ASSET_MANIFEST := "res://assets/optimized/gltfpack-v1.3/manifest.json"
const FELIX_PACK := "felix-medieval-voxel-assets"
const DUNGEON_PACK := "felix-dungeon-voxel-assets"
const DHIL_PACK := "dhil-medieval-voxel-pack"
const PADADU_PACK := "padadu-voxel-pack-06"
const KAYKIT_PACK := "kaykit-medieval-hex"
const QUATERNIUS_PACK := "quaternius-freemodels"
const KENNEY_FANTASY_PACK := "kenney-fantasy-town"
const QUATERNIUS_MEDIEVAL_SOURCE_PREFIX := "Medieval Village MegaKit[Standard]/glTF/"
const QUATERNIUS_NATURE_SOURCE_PREFIX := "Stylized Nature MegaKit[Standard]/glTF/"
const KENNEY_FANTASY_SOURCE_PREFIX := "Models/GLB format/"

const TYPE_NAMES := {
	"TOWN_HALL": "Ayuntamiento", "GOLD_MINE": "Mina de oro", "LUMBER_MILL": "Aserradero",
	"QUARRY": "Cantera", "FARM": "Granja", "BARRACKS": "Cuartel", "STABLE": "Establo",
	"ALLIANCE_CENTER": "Centro de alianzas", "LIBRARY": "Biblioteca", "STORAGE": "Almacén",
	"TOWER": "Torre", "MARKET": "Mercado"
}
static var _optimized_model_path_cache: Dictionary = {}
static var _optimized_asset_manifest_loaded: bool = false
static var _optimized_asset_manifest_records: Dictionary = {}

## Tiers are art-only. They never affect building rules, footprint or stored level.
## Use the role-specific KayKit models where the pack has a matching building;
## use the downloaded Dhil/Felix packs for roles without a dedicated silhouette.

const DECORATION_ASSETS := {
	"barrel": DUNGEON_ROOT + "Barrels And Boxes/Barrels/Barrel_Empty.glb",
	"crate": DUNGEON_ROOT + "Barrels And Boxes/Boxes/Box_Big.glb",
	"gold_coins": DUNGEON_ROOT + "Coins/Gold/Coins_1_Gold.glb",
	"cart": FELIX_ROOT + "Others/Cart_Inclined.glb",
	"well": VOX_ROOT + "padadu/wells.glb",
	"house": FELIX_ROOT + "Houses/House_1.glb",
	"market_stall": FELIX_ROOT + "Shops/Shop_Simple.glb",
	"stall_red": FELIX_ROOT + "Shops/Shop_Simple.glb",
	"stall_green": FELIX_ROOT + "Shops/Shop_Simple.glb",
	"banner": FELIX_ROOT + "Flags And Banners/Banners/Simple_Banner_Red.glb",
	"banner_red": FELIX_ROOT + "Flags And Banners/Banners/Simple_Banner_Red.glb",
	"banner_green": FELIX_ROOT + "Flags And Banners/Banners/Simple_Banner_Green.glb",
	"fountain": VOX_ROOT + "padadu/wells_1.glb",
	"tree_round": QUATERNIUS_NATURE_ROOT + "CommonTree_2.gltf",
	"hedge": QUATERNIUS_NATURE_ROOT + "Bush_Common.gltf",
	"garden": QUATERNIUS_NATURE_ROOT + "Bush_Common_Flowers.gltf",
	"tree": QUATERNIUS_NATURE_ROOT + "CommonTree_1.gltf",
	"bush": QUATERNIUS_NATURE_ROOT + "Bush_Common.gltf"
}

const LAMP_ASSETS := {
	"ground": FELIX_ROOT + "Lamps/Lamp_Ground_Small.glb",
	"wall": FELIX_ROOT + "Lamps/Lamp_Wall.glb",
	"large": FELIX_ROOT + "Lamps/Lamp_Ground_Large.glb",
	"voxel": VOX_ROOT + "padadu/lanterns.glb"
}

static func building_model(type: String, race: String, tier: int) -> String:
	var building_type := type.to_upper()
	# Prefer exact role matches from KayKit and preserve its authored faction
	# palette. This avoids depicting a mine, farm or barracks as an anonymous hut.
	var kaykit_models := {
		"TOWN_HALL": "building_castle",
		"GOLD_MINE": "building_mine",
		"QUARRY": "building_blacksmith",
		"LUMBER_MILL": "building_lumbermill",
		"FARM": "building_windmill",
		"ALLIANCE_CENTER": "building_tavern",
		"LIBRARY": "building_church",
		"MARKET": "building_market"
	}
	if building_type == "BARRACKS":
		var barracks_tiers := ["building_barracks", "building_archeryrange", "building_archeryrange", "building_blacksmith", "building_blacksmith"]
		return _kaykit_faction_model(race, str(barracks_tiers[clampi(tier - 1, 0, barracks_tiers.size() - 1)]))
	if building_type == "STORAGE":
		var storage_tiers := ["building_home_A", "building_home_B", "building_home_B", "building_home_B", "building_home_B"]
		return _kaykit_faction_model(race, str(storage_tiers[clampi(tier - 1, 0, storage_tiers.size() - 1)]))
	if building_type == "STABLE":
		var stable_tiers := ["building_home_A", "building_home_B", "building_home_B", "building_home_B", "building_home_B"]
		return _kaykit_faction_model(race, str(stable_tiers[clampi(tier - 1, 0, stable_tiers.size() - 1)]))
	if building_type == "TOWER":
		var tower_tiers := ["building_tower_base", "building_tower_A", "building_tower_B", "building_tower_catapult", "building_tower_catapult"]
		return _kaykit_faction_model(race, str(tower_tiers[clampi(tier - 1, 0, tower_tiers.size() - 1)]))
	if kaykit_models.has(building_type):
		return _kaykit_faction_model(race, str(kaykit_models[building_type]))
	# Safe role-neutral fallback for future/unknown presentation types.
	return _kaykit_faction_model(race, "building_home_A")


static func _kaykit_faction_model(race: String, model_name: String) -> String:
	var faction_color := _race_color(race)
	return KAYKIT_BUILDINGS_ROOT + faction_color + "/" + model_name + "_" + faction_color + ".gltf"


static func patrol_character_model(race: String) -> String:
	var character := "Knight"
	match race.to_upper():
		"ORC": character = "Barbarian"
		"ELF": character = "Rogue"
		_: character = "Knight"
	return KAYKIT_ADVENTURERS_ROOT + character + ".glb"


static func _race_color(race: String) -> String:
	match race.to_upper():
		"ELF": return "green"
		"ORC": return "yellow"
		"DWARF": return "red"
		_: return "blue"


static func is_race_painted_model(path: String) -> bool:
	return path.begins_with(KAYKIT_BUILDINGS_ROOT) and ("/blue/" in path or "/green/" in path or "/red/" in path or "/yellow/" in path)

static func is_orc_yellow_model(path: String) -> bool:
	return path.begins_with(KAYKIT_BUILDINGS_ROOT) and "/yellow/" in path


static func is_kaykit_building_model(path: String) -> bool:
	return path.begins_with(KAYKIT_BUILDINGS_ROOT)


## Prefer the offline-optimized copy when it is imported and its geometry payload
## is smaller. External textures are deliberately excluded from the comparison:
## optimized glTFs continue referencing those shared source images.
static func _normalized_manifest_relative_path(path: String) -> String:
	var normalized := path.replace("\\", "/").trim_prefix("res://")
	if normalized.is_empty() or normalized.begins_with("/") or normalized.contains(":"):
		return ""
	for segment in normalized.split("/", false):
		if segment == ".." or segment == ".":
			return ""
	return normalized


static func _optimized_asset_records() -> Dictionary:
	if _optimized_asset_manifest_loaded:
		return _optimized_asset_manifest_records
	_optimized_asset_manifest_loaded = true
	var manifest_file := FileAccess.open(OPTIMIZED_ASSET_MANIFEST, FileAccess.READ)
	if manifest_file == null:
		push_warning("No se pudo abrir el manifiesto de modelos optimizados en runtime.")
		return _optimized_asset_manifest_records
	var manifest_value: Variant = JSON.parse_string(manifest_file.get_as_text())
	if not manifest_value is Dictionary:
		push_warning("El manifiesto de modelos optimizados no contiene un objeto válido.")
		return _optimized_asset_manifest_records
	var assets_value: Variant = (manifest_value as Dictionary).get("assets", null)
	if not assets_value is Array:
		push_warning("El manifiesto de modelos optimizados no contiene una lista de modelos.")
		return _optimized_asset_manifest_records
	var optimized_prefix := OPTIMIZED_ASSET_ROOT.trim_prefix("res://")
	for asset_value in assets_value as Array:
		if not asset_value is Dictionary:
			continue
		var asset: Dictionary = asset_value
		var source_relative := _normalized_manifest_relative_path(str(asset.get("source", "")))
		if source_relative.begins_with("assets/3d/"):
			source_relative = source_relative.trim_prefix("assets/3d/")
		if source_relative.is_empty():
			continue
		var optimized_relative := _normalized_manifest_relative_path(str(asset.get("optimized", "")))
		if not optimized_relative.begins_with(optimized_prefix):
			continue
		var source_path := "res://assets/3d/" + source_relative
		var optimized_path := "res://" + optimized_relative
		_optimized_asset_manifest_records[source_path] = {
			"optimizedPath": optimized_path,
			"optimizedFiles": asset.get("optimizedFiles", [])
		}
	return _optimized_asset_manifest_records


static func _optimized_manifest_images_available(asset_record: Dictionary) -> bool:
	var optimized_files: Variant = asset_record.get("optimizedFiles", null)
	if not optimized_files is Array or (optimized_files as Array).is_empty():
		return false
	for file_value in optimized_files as Array:
		if not file_value is Dictionary:
			return false
		var relative_path := _normalized_manifest_relative_path(str((file_value as Dictionary).get("path", "")))
		if relative_path.is_empty():
			return false
		if relative_path.begins_with(OPTIMIZED_ASSET_ROOT.trim_prefix("res://")):
			continue
		var extension := relative_path.get_extension().to_lower()
		if extension in ["png", "jpg", "jpeg", "webp", "ktx", "ktx2"]:
			# In exported games Godot resolves the source URI through its .import
			# remap to the packed GPU texture; the original image file is absent.
			if not ResourceLoader.exists("res://" + relative_path):
				return false
	return true


## In optimized Android/Web exports source GLTF files are intentionally omitted.
## Resolve through the packaged manifest and Godot's imported-scene remap instead
## of parsing the raw GLTF document with FileAccess.
static func optimized_runtime_model(path: String) -> String:
	if _optimized_model_path_cache.has(path):
		return str(_optimized_model_path_cache[path])
	const source_prefix := "res://assets/3d/"
	if not path.begins_with(source_prefix):
		return path
	var relative_path := path.trim_prefix(source_prefix)
	var extension := relative_path.get_extension().to_lower()
	if extension not in ["glb", "gltf"]:
		return path
	if OS.has_feature(OPTIMIZED_EXPORT_FEATURE):
		var asset_record: Dictionary = _optimized_asset_records().get(path, {})
		var optimized_path := str(asset_record.get("optimizedPath", ""))
		if optimized_path.is_empty() or not ResourceLoader.exists(optimized_path):
			push_warning("No hay una escena optimizada exportada para: " + path)
			_optimized_model_path_cache[path] = ""
			return ""
		if not _optimized_manifest_images_available(asset_record):
			push_warning("Falta una textura importada requerida por el modelo optimizado: " + path)
			_optimized_model_path_cache[path] = ""
			return ""
		_optimized_model_path_cache[path] = optimized_path
		return optimized_path
	var optimized_name := relative_path.get_basename() + ".opt." + extension
	var optimized_relative := relative_path.get_base_dir().path_join(optimized_name) if relative_path.get_base_dir() != "." else optimized_name
	var optimized_path := OPTIMIZED_ASSET_ROOT.path_join(optimized_relative)
	if not ResourceLoader.exists(optimized_path):
		return path
	if not _model_images_preserved(path, optimized_path):
		return path
	if not _model_external_images_available(path) or not _model_external_images_available(optimized_path):
		return path
	var source_payload := _model_geometry_payload_size(path)
	var optimized_payload := _model_geometry_payload_size(optimized_path)
	if source_payload > 0 and optimized_payload > 0 and optimized_payload < source_payload:
		_optimized_model_path_cache[path] = optimized_path
		return optimized_path
	_optimized_model_path_cache[path] = path
	return path

static func _model_geometry_payload_size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return -1
	var size := file.get_length()
	if path.get_extension().to_lower() != "gltf":
		return int(size)
	var document: Variant = _model_document(path)
	if not document is Dictionary:
		return -1
	var seen_buffers: Dictionary = {}
	for buffer_value in document.get("buffers", []):
		if not buffer_value is Dictionary:
			continue
		var uri := str(buffer_value.get("uri", ""))
		if uri.is_empty() or uri.begins_with("data:"):
			continue
		if uri.contains("://"):
			return -1
		var relative_uri := uri.split("?", false)[0].split("#", false)[0].uri_decode()
		var buffer_path := path.get_base_dir().path_join(relative_uri)
		if seen_buffers.has(buffer_path):
			continue
		seen_buffers[buffer_path] = true
		var buffer_file := FileAccess.open(buffer_path, FileAccess.READ)
		if buffer_file == null:
			return -1
		size += buffer_file.get_length()
	return int(size)


static func _model_external_images_available(path: String) -> bool:
	var document: Variant = _model_document(path)
	if not document is Dictionary:
		return false
	for image_value in document.get("images", []):
		if not image_value is Dictionary:
			continue
		var uri := str(image_value.get("uri", ""))
		if uri.is_empty() or uri.begins_with("data:"):
			continue
		if uri.contains("://"):
			return false
		var relative_uri := uri.split("?", false)[0].split("#", false)[0].uri_decode()
		var image_path := path.get_base_dir().path_join(relative_uri)
		# Exported Godot resources may resolve through an imported texture remap;
		# check ResourceLoader as well as the source file system path.
		if not FileAccess.file_exists(image_path) and not ResourceLoader.exists(image_path):
			return false
	return true


static func _model_images_preserved(source_path: String, optimized_path: String) -> bool:
	var source_document: Variant = _model_document(source_path)
	var optimized_document: Variant = _model_document(optimized_path)
	if not source_document is Dictionary or not optimized_document is Dictionary:
		return false
	var source_images: Array = (source_document as Dictionary).get("images", [])
	var optimized_images: Array = (optimized_document as Dictionary).get("images", [])
	return source_images.size() == optimized_images.size()


static func _model_document(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	if path.get_extension().to_lower() == "gltf":
		return JSON.parse_string(file.get_as_text())
	if file.get_length() < 20 or file.get_32() != 0x46546c67 or file.get_32() != 2:
		return null
	var json_length := file.get_32()
	if file.get_32() != 0x4e4f534a or json_length <= 0 or json_length > file.get_length() - file.get_position():
		return null
	var json_text := file.get_buffer(json_length).get_string_from_utf8().strip_edges()
	return JSON.parse_string(json_text)

static func resolve_selection(selection: Dictionary) -> String:
	var asset_path := str(selection.get("assetPath", ""))
	if _is_village_asset_path(asset_path):
		var resolved_path := optimized_runtime_model(asset_path)
		if not resolved_path.is_empty() and ResourceLoader.exists(resolved_path):
			return resolved_path
		if not OS.has_feature(OPTIMIZED_EXPORT_FEATURE) and ResourceLoader.exists(asset_path):
			return asset_path
	var asset_id := str(selection.get("assetId", ""))
	if asset_id.begins_with("runtime:etheria-village/" + KAYKIT_PACK + "/"):
		var kaykit_path := KAYKIT_ROOT + asset_id.trim_prefix("runtime:etheria-village/" + KAYKIT_PACK + "/")
		var kaykit_runtime_path := optimized_runtime_model(kaykit_path)
		if not kaykit_runtime_path.is_empty() and ResourceLoader.exists(kaykit_runtime_path):
			return kaykit_runtime_path
		if not OS.has_feature(OPTIMIZED_EXPORT_FEATURE) and ResourceLoader.exists(kaykit_path):
			return kaykit_path
	var parts := asset_id.split("/", false, 1)
	if parts.size() == 2 and parts[0].begins_with("source:"):
		var pack := parts[0].trim_prefix("source:")
		var source_relative := str(parts[1])
		var candidate := _local_path_for_source(pack, source_relative)
		var candidate_runtime := optimized_runtime_model(candidate) if not candidate.is_empty() else ""
		if not candidate_runtime.is_empty() and ResourceLoader.exists(candidate_runtime):
			return candidate_runtime
		if not OS.has_feature(OPTIMIZED_EXPORT_FEATURE) and not candidate.is_empty() and ResourceLoader.exists(candidate):
			return candidate
	if asset_id.begins_with("runtime:etheria-village-voxel/"):
		var runtime_path := ROOT + asset_id.trim_prefix("runtime:etheria-village-voxel/")
		var optimized_voxel_path := optimized_runtime_model(runtime_path)
		if not optimized_voxel_path.is_empty() and ResourceLoader.exists(optimized_voxel_path):
			return optimized_voxel_path
		if not OS.has_feature(OPTIMIZED_EXPORT_FEATURE) and ResourceLoader.exists(runtime_path):
			return runtime_path
	return ""

static func selection_for_path(path: String) -> Dictionary:
	var runtime_path := optimized_runtime_model(path)
	var available := ResourceLoader.exists(path) or (OS.has_feature(OPTIMIZED_EXPORT_FEATURE) and not runtime_path.is_empty() and ResourceLoader.exists(runtime_path))
	if path.begins_with(KAYKIT_ADVENTURERS_ROOT) and available:
		var relative_path := path.trim_prefix(KAYKIT_ADVENTURERS_ROOT)
		var runtime_key := KAYKIT_ADVENTURERS_PACK + "/" + relative_path
		return {
			"assetId": "runtime:etheria-village/" + runtime_key,
			"assetPath": path,
			"name": path.get_file().get_basename().replace("_", " ").replace("-", " "),
			"url": _runtime_file_url(runtime_key),
			"resourceBaseUrl": _runtime_file_url(KAYKIT_ADVENTURERS_PACK + "/"),
			"format": "GLB",
			"origin": "En juego",
			"license": "CC0-1.0"
		}
	if path.begins_with(KAYKIT_ROOT) and available:
		var relative_path := path.trim_prefix(KAYKIT_ROOT)
		var runtime_key := KAYKIT_PACK + "/" + relative_path
		var file_url := _runtime_file_url(runtime_key)
		var base_url := _runtime_file_url(runtime_key.get_base_dir() + "/")
		return {
			"assetId": "runtime:etheria-village/" + runtime_key,
			"assetPath": path,
			"name": path.get_file().get_basename().replace("_", " ").replace("-", " "),
			"url": file_url,
			"resourceBaseUrl": base_url,
			"format": "GLB" if path.to_lower().ends_with(".glb") else "GLTF",
			"origin": "En juego",
			"license": "CC0-1.0"
		}
	var source := _source_reference_for_path(path)
	if source.is_empty() or not available:
		return {}
	var pack_id := str(source.pack)
	var relative_path := str(source.path)
	var file_url := _source_file_url(pack_id, relative_path)
	var base_relative := relative_path.get_base_dir()
	var base_url := _source_file_url(pack_id, base_relative + "/")
	var display_name := path.get_file().get_basename().replace("_", " ").replace("-", " ")
	return {
		"assetId": "source:%s/%s" % [pack_id, relative_path],
		"assetPath": path,
		"name": display_name,
		"url": file_url,
		"resourceBaseUrl": base_url,
		"format": "GLB" if path.to_lower().ends_with(".glb") else "GLTF",
		"origin": "Pack local",
		"license": "CC0-1.0"
	}

static func is_building_model(path: String) -> bool:
	var inside_village_pack := _is_village_asset_path(path)
	if not inside_village_pack or not (path.to_lower().ends_with(".glb") or path.to_lower().ends_with(".gltf")):
		return false
	var runtime_path := optimized_runtime_model(path)
	return ResourceLoader.exists(path) or (OS.has_feature(OPTIMIZED_EXPORT_FEATURE) and not runtime_path.is_empty() and ResourceLoader.exists(runtime_path))

static func _is_village_asset_path(path: String) -> bool:
	return path.begins_with(ROOT) or path.begins_with(KAYKIT_ROOT) or path.begins_with(KAYKIT_ADVENTURERS_ROOT) or path.begins_with(QUATERNIUS_MEDIEVAL_ROOT) or path.begins_with(QUATERNIUS_NATURE_ROOT) or path.begins_with(QUATERNIUS_VILLAGE_ROOT) or path.begins_with(KENNEY_FANTASY_ROOT)

static func building_catalog() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if OS.has_feature(OPTIMIZED_EXPORT_FEATURE):
		var manifest_file := FileAccess.open(OPTIMIZED_ASSET_MANIFEST, FileAccess.READ)
		if manifest_file != null:
			var manifest_value: Variant = JSON.parse_string(manifest_file.get_as_text())
			if manifest_value is Dictionary:
				var asset_values: Variant = (manifest_value as Dictionary).get("assets", [])
				if asset_values is Array:
					for asset_value in asset_values as Array:
						if not asset_value is Dictionary:
							continue
						var source_relative := str((asset_value as Dictionary).get("source", "")).replace("\\", "/").trim_prefix("res://")
						if source_relative.begins_with("assets/3d/"):
							source_relative = source_relative.trim_prefix("assets/3d/")
						if source_relative.is_empty() or source_relative.begins_with("/") or source_relative.contains("../"):
							continue
						var item := selection_for_path("res://assets/3d/" + source_relative)
						if not item.is_empty():
							item["category"] = _category_for_path("res://assets/3d/" + source_relative)
							result.append(item)
		else:
			push_warning("No se pudo abrir el catálogo optimizado de modelos.")
	else:
		for directory in [FELIX_ROOT, DUNGEON_ROOT, VOX_ROOT, KAYKIT_ROOT + "gltf/", KAYKIT_ADVENTURERS_ROOT, QUATERNIUS_MEDIEVAL_ROOT, QUATERNIUS_NATURE_ROOT, QUATERNIUS_VILLAGE_ROOT, KENNEY_FANTASY_ROOT]:
			_collect_models(directory, result)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var category_order := {"Edificios": 0, "Personajes": 1, "Terreno": 2, "Naturaleza": 3, "Objetos": 4}
		var category_a := int(category_order.get(str(a.get("category", "Objetos")), 3))
		var category_b := int(category_order.get(str(b.get("category", "Objetos")), 3))
		if category_a != category_b:
			return category_a < category_b
		return str(a.get("name", "")).to_lower() < str(b.get("name", "")).to_lower()
	)
	return result

static func _collect_models(directory: String, output: Array[Dictionary]) -> void:
	var handle := DirAccess.open(directory)
	if handle == null:
		return
	handle.list_dir_begin()
	var entry := handle.get_next()
	while not entry.is_empty():
		var full_path := directory.path_join(entry)
		if handle.current_is_dir():
			_collect_models(full_path + "/", output)
		elif entry.to_lower().ends_with(".glb") or entry.to_lower().ends_with(".gltf"):
			var item := selection_for_path(full_path)
			if not item.is_empty():
				item["category"] = _category_for_path(full_path)
				output.append(item)
		entry = handle.get_next()
	handle.list_dir_end()

static func decoration_path(asset: String, object_id: String = "", race: String = "HUMAN") -> String:
	if asset == "banner":
		match race.to_upper():
			"ELF": return FELIX_ROOT + "Flags And Banners/Banners/Simple_Banner_Green.glb"
			"ORC": return KAYKIT_ROOT + "gltf/decoration/props/flag_yellow.gltf"
			"DWARF": return FELIX_ROOT + "Flags And Banners/Banners/Simple_Banner_Red.glb"
			_: return FELIX_ROOT + "Flags And Banners/Banners/Simple_Banner_Blue.glb"
	if asset in ["tree", "bush", "garden", "tree_round"]:
		var variant: int = absi(hash(object_id))
		match asset:
			"tree": return QUATERNIUS_NATURE_ROOT + "CommonTree_%d.gltf" % (1 + variant % 3)
			"tree_round": return QUATERNIUS_NATURE_ROOT + "CommonTree_%d.gltf" % (1 + variant % 3)
			"bush": return QUATERNIUS_NATURE_ROOT + ("Bush_Common_Flowers.gltf" if variant % 2 == 1 else "Bush_Common.gltf")
			"garden": return QUATERNIUS_NATURE_ROOT + "Bush_Common_Flowers.gltf"
	return str(DECORATION_ASSETS.get(asset, QUATERNIUS_NATURE_ROOT + "CommonTree_1.gltf"))

static func lamp_path(kind: String = "ground") -> String:
	return str(LAMP_ASSETS.get(kind, LAMP_ASSETS["ground"]))

static func wall_straight() -> String:
	return QUATERNIUS_VILLAGE_ROOT + "Wall_UnevenBrick_Straight.gltf"

static func wall_gate() -> String:
	return QUATERNIUS_VILLAGE_ROOT + "Wall_UnevenBrick_Door_Round.gltf"

static func wall_corner() -> String:
	return FELIX_ROOT + "Walls/Wall_L_Ext.glb"

static func village_wall_straight() -> String:
	return QUATERNIUS_MEDIEVAL_ROOT + "Wall_Plaster_Straight.gltf"

static func village_wall_door() -> String:
	return QUATERNIUS_MEDIEVAL_ROOT + "Wall_Plaster_Door_Round.gltf"

static func village_wall_window() -> String:
	return QUATERNIUS_MEDIEVAL_ROOT + "Wall_Plaster_Window_Wide_Round.gltf"

static func village_roof(size: String = "small") -> String:
	return QUATERNIUS_MEDIEVAL_ROOT + ("Roof_RoundTiles_6x6.gltf" if size == "large" else "Roof_RoundTiles_4x4.gltf")

static func village_tower_roof() -> String:
	return QUATERNIUS_MEDIEVAL_ROOT + "Roof_Tower_RoundTiles.gltf"

static func quarry_rock(index: int = 0) -> String:
	var rock_name := "Rock_Medium_1.gltf" if posmod(index, 2) == 0 else "Rock_Medium_2.gltf"
	return QUATERNIUS_NATURE_ROOT + rock_name

static func plaza_floor(material_kind: String = "stone") -> String:
	var filename := "Floor_UnevenBrick.gltf"
	match material_kind.to_lower():
		"brick": filename = "Floor_Brick.gltf"
		"red_brick": filename = "Floor_RedBrick.gltf"
		"wood": filename = "Floor_WoodDark.gltf"
	return QUATERNIUS_MEDIEVAL_ROOT + filename

static func castle_tower() -> String:
	return FELIX_ROOT + "Towers/Tower_Simple.glb"

static func _source_reference_for_path(path: String) -> Dictionary:
	if path.begins_with(KENNEY_FANTASY_ROOT):
		return {"pack": KENNEY_FANTASY_PACK, "path": KENNEY_FANTASY_SOURCE_PREFIX + path.trim_prefix(KENNEY_FANTASY_ROOT)}
	if path.begins_with(KAYKIT_ROOT):
		return {"pack": KAYKIT_PACK, "path": "gltf/" + path.trim_prefix(KAYKIT_ROOT)}
	if path.begins_with(FELIX_ROOT):
		return {"pack": FELIX_PACK, "path": "extracted/Medieval Assets/GTLF/" + path.trim_prefix(FELIX_ROOT)}
	if path.begins_with(DUNGEON_ROOT):
		return {"pack": DUNGEON_PACK, "path": "extracted/Dungeon Voxel Assets/GLFT/" + path.trim_prefix(DUNGEON_ROOT)}
	if path.begins_with(VOX_ROOT + "dhil/"):
		return {"pack": DHIL_PACK, "path": "converted/dhil/" + path.trim_prefix(VOX_ROOT + "dhil/")}
	if path.begins_with(VOX_ROOT + "padadu/"):
		return {"pack": PADADU_PACK, "path": "converted/padadu/" + path.trim_prefix(VOX_ROOT + "padadu/")}
	if path.begins_with(QUATERNIUS_MEDIEVAL_ROOT):
		return {"pack": QUATERNIUS_PACK, "path": QUATERNIUS_MEDIEVAL_SOURCE_PREFIX + path.trim_prefix(QUATERNIUS_MEDIEVAL_ROOT)}
	if path.begins_with(QUATERNIUS_NATURE_ROOT):
		return {"pack": QUATERNIUS_PACK, "path": QUATERNIUS_NATURE_SOURCE_PREFIX + path.trim_prefix(QUATERNIUS_NATURE_ROOT)}
	if path.begins_with(QUATERNIUS_VILLAGE_ROOT):
		return {"pack": QUATERNIUS_PACK, "path": QUATERNIUS_MEDIEVAL_SOURCE_PREFIX + path.trim_prefix(QUATERNIUS_VILLAGE_ROOT)}
	return {}

static func _local_path_for_source(pack: String, source_relative: String) -> String:
	if pack == KENNEY_FANTASY_PACK:
		return KENNEY_FANTASY_ROOT + source_relative.trim_prefix(KENNEY_FANTASY_SOURCE_PREFIX) if source_relative.begins_with(KENNEY_FANTASY_SOURCE_PREFIX) else ""
	if pack == KAYKIT_PACK:
		var marker := "gltf/"
		return KAYKIT_ROOT + source_relative.trim_prefix(marker) if source_relative.begins_with(marker) else ""
	if pack == FELIX_PACK:
		var marker := "extracted/Medieval Assets/GTLF/"
		return FELIX_ROOT + source_relative.trim_prefix(marker) if source_relative.begins_with(marker) else ""
	if pack == DUNGEON_PACK:
		var marker := "extracted/Dungeon Voxel Assets/GLFT/"
		return DUNGEON_ROOT + source_relative.trim_prefix(marker) if source_relative.begins_with(marker) else ""
	if pack == DHIL_PACK:
		var marker := "converted/dhil/"
		return VOX_ROOT + "dhil/" + source_relative.trim_prefix(marker) if source_relative.begins_with(marker) else ""
	if pack == PADADU_PACK:
		var marker := "converted/padadu/"
		return VOX_ROOT + "padadu/" + source_relative.trim_prefix(marker) if source_relative.begins_with(marker) else ""
	if pack == QUATERNIUS_PACK:
		if source_relative.begins_with(QUATERNIUS_MEDIEVAL_SOURCE_PREFIX):
			var relative_path := source_relative.trim_prefix(QUATERNIUS_MEDIEVAL_SOURCE_PREFIX)
			var village_wall_path := QUATERNIUS_VILLAGE_ROOT + relative_path
			return village_wall_path if ResourceLoader.exists(village_wall_path) else QUATERNIUS_MEDIEVAL_ROOT + relative_path
		if source_relative.begins_with(QUATERNIUS_NATURE_SOURCE_PREFIX):
			return QUATERNIUS_NATURE_ROOT + source_relative.trim_prefix(QUATERNIUS_NATURE_SOURCE_PREFIX)
	return ""

static func _source_file_url(pack: String, relative_path: String) -> String:
	var key := "source/%s/%s" % [pack, relative_path]
	var encoded_parts: PackedStringArray = []
	for segment in key.split("/", false):
		encoded_parts.append(segment.uri_encode())
	return "/api/dev/3d-assets?file=" + "/".join(encoded_parts)

static func _runtime_file_url(relative_path: String) -> String:
	var encoded_parts: PackedStringArray = []
	for segment in relative_path.split("/", false):
		encoded_parts.append(segment.uri_encode())
	var url := "/assets/village/" + "/".join(encoded_parts)
	return url + "/" if relative_path.ends_with("/") else url

static func _category_for_path(path: String) -> String:
	var value := path.to_lower()
	if "/kaykit-adventurers/" in value:
		return "Personajes"
	if "/kenney-fantasy-town/" in value:
		if "tree" in value or "hedge" in value:
			return "Naturaleza"
		if "stall" in value:
			return "Edificios"
	if "/quaternius-medieval-village/" in value:
		return "Terreno"
	if "/houses/" in value or "/towers/" in value or "/shops/" in value or "/farm/" in value or "/medieval_house/" in value or "/buildings/" in value:
		return "Edificios"
	if "/walls/" in value or "/floor/" in value or "/bridges/" in value or "/terrain/" in value or "floor_" in value or "wall_" in value or "roof_" in value:
		return "Terreno"
	if "/nature/" in value or "tree_" in value or "tree-" in value or "bush_" in value or "rock_" in value or "grass_" in value or "hedge" in value:
		return "Naturaleza"
	return "Objetos"
