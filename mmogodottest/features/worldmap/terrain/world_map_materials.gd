extends RefCounted

const TERRAIN_SHADER := preload("res://features/worldmap/terrain/world_terrain.gdshader")
const TERRAIN_LITE_SHADER := preload("res://features/worldmap/terrain/world_terrain_lite.gdshader")
const WATER_SHADER := preload("res://features/worldmap/water/world_water.gdshader")
const GRASS_ROOT := "res://assets/materials/polyhaven/grass_ground/grass_ground_"
const ROCK_ROOT := "res://assets/materials/polyhaven/dry_ground_rocks/dry_ground_rocks_"
const EARTH_ROOT := "res://assets/materials/polyhaven/dirt_floor/dirt_floor_"
const SNOW_ROOT := "res://assets/materials/polyhaven/snow_02/snow_02_"
const COBBLE_ROOT := "res://assets/materials/polyhaven/cobblestone_floor_001/cobblestone_floor_001_"
const STONE_ROOT := "res://assets/materials/polyhaven/old_stone_wall_02/old_stone_wall_02_"
const WOOD_ROOT := "res://assets/materials/polyhaven/fine_grained_wood/fine_grained_wood_"

static func make_terrain_material(quality: String = "medium") -> ShaderMaterial:
	var normalized_quality := _quality_name(quality)
	var material := ShaderMaterial.new()
	var is_lite := normalized_quality == "low"
	material.shader = TERRAIN_LITE_SHADER if is_lite else TERRAIN_SHADER
	if is_lite:
		_set_albedo(material, "grass", GRASS_ROOT)
		_set_albedo(material, "rock", ROCK_ROOT)
		_set_albedo(material, "earth", EARTH_ROOT)
		_set_albedo(material, "snow", SNOW_ROOT)
		_set_albedo(material, "cobble", COBBLE_ROOT)
	else:
		_set_pbr_group(material, "grass", GRASS_ROOT, true)
		_set_pbr_group(material, "rock", ROCK_ROOT)
		_set_pbr_group(material, "earth", EARTH_ROOT)
		_set_pbr_group(material, "snow", SNOW_ROOT)
		_set_pbr_group(material, "cobble", COBBLE_ROOT)
	# Larger texel patterns stay stable at strategic zoom and read as hand-built
	# voxel surfaces; fine PBR detail fades back in only when the camera is close.
	material.set_shader_parameter("texture_scale", 0.026 if normalized_quality == "low" else 0.034 if normalized_quality == "medium" else 0.045)
	material.set_shader_parameter("shadow_strength", 0.07 if normalized_quality == "low" else 0.11 if normalized_quality == "medium" else 0.16)
	material.set_shader_parameter("voxel_edge_strength", 0.11 if normalized_quality == "low" else 0.16 if normalized_quality == "medium" else 0.21)
	material.set_shader_parameter("detail_near_distance", 4200.0 if normalized_quality == "low" else 6500.0 if normalized_quality == "medium" else 9000.0)
	if not is_lite:
		material.set_shader_parameter("normal_strength", 0.0 if normalized_quality == "low" else 0.075 if normalized_quality == "medium" else 0.13)
		material.set_shader_parameter("triplanar_strength", 0.0 if normalized_quality != "high" else 0.42)
	return material

static func make_water_material(quality: String = "medium") -> ShaderMaterial:
	var normalized_quality := _quality_name(quality)
	var material := ShaderMaterial.new()
	material.shader = WATER_SHADER
	material.set_shader_parameter("wave_height", 0.045 if normalized_quality == "low" else 0.13 if normalized_quality == "medium" else 0.22)
	material.set_shader_parameter("flow_speed", 0.38 if normalized_quality == "low" else 0.58 if normalized_quality == "medium" else 0.74)
	material.set_shader_parameter("foam_strength", 0.0 if normalized_quality == "low" else 0.045 if normalized_quality == "medium" else 0.10)
	return material

static func _set_albedo(material: ShaderMaterial, prefix: String, root: String, suffix: String = "diff") -> void:
	material.set_shader_parameter(prefix + "_albedo", _load_map(root, suffix))

static func _set_pbr_group(material: ShaderMaterial, prefix: String, root: String, include_ao: bool = false, albedo_suffix: String = "diff") -> void:
	material.set_shader_parameter(prefix + "_albedo", _load_map(root, albedo_suffix))
	material.set_shader_parameter(prefix + "_normal", _load_map(root, "nor_gl"))
	material.set_shader_parameter(prefix + "_roughness", _load_map(root, "rough"))
	if include_ao:
		material.set_shader_parameter(prefix + "_ao", _load_map(root, "ao"))

static func _load_map(root: String, suffix: String) -> Texture2D:
	var path := root + suffix + "_1k.jpg"
	return load(path) as Texture2D if ResourceLoader.exists(path) else null

static func _quality_name(quality: String) -> String:
	return quality.to_lower() if quality.to_lower() in ["low", "medium", "high"] else "medium"
