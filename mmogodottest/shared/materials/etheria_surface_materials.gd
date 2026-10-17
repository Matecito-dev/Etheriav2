extends RefCounted

const VILLAGE_GROUND_SHADER := preload("res://shared/shaders/village_ground.gdshader")
const VILLAGE_GROUND_LITE_SHADER := preload("res://shared/shaders/village_ground_lite.gdshader")
const VILLAGE_ROAD_SHADER := preload("res://shared/shaders/village_road.gdshader")
const VILLAGE_ROAD_LITE_SHADER := preload("res://shared/shaders/village_road_lite.gdshader")
const FOLIAGE_WIND_SHADER := preload("res://shared/shaders/foliage_wind.gdshader")

const GRASS_ROOT := "res://assets/materials/polyhaven/grass_ground/grass_ground_"
const ROCK_ROOT := "res://assets/materials/polyhaven/dry_ground_rocks/dry_ground_rocks_"
const EARTH_ROOT := "res://assets/materials/polyhaven/dirt_floor/dirt_floor_"
const SNOW_ROOT := "res://assets/materials/polyhaven/snow_02/snow_02_"
const COBBLE_ROOT := "res://assets/materials/polyhaven/cobblestone_floor_001/cobblestone_floor_001_"
const STONE_ROOT := "res://assets/materials/polyhaven/old_stone_wall_02/old_stone_wall_02_"
const WOOD_ROOT := "res://assets/materials/polyhaven/fine_grained_wood/fine_grained_wood_"
const GRASS_ALBEDO := preload("res://assets/materials/polyhaven/grass_ground/grass_ground_diff_1k.jpg")
const GRASS_ROUGHNESS := preload("res://assets/materials/polyhaven/grass_ground/grass_ground_rough_1k.jpg")

static func make_village_ground_material(quality: String = "medium") -> ShaderMaterial:
	var normalized_quality := _quality_name(quality)
	var material := ShaderMaterial.new()
	var lite := normalized_quality == "low"
	material.shader = VILLAGE_GROUND_LITE_SHADER if lite else VILLAGE_GROUND_SHADER
	if lite:
		_set_albedo(material, "grass", GRASS_ROOT)
		_set_albedo(material, "earth", EARTH_ROOT)
		_set_albedo(material, "stone", STONE_ROOT)
		_set_albedo(material, "rock", ROCK_ROOT)
	else:
		_set_pbr_group(material, "grass", GRASS_ROOT, true)
		_set_pbr_group(material, "earth", EARTH_ROOT)
		_set_pbr_group(material, "stone", STONE_ROOT)
		_set_pbr_group(material, "rock", ROCK_ROOT)
	material.set_shader_parameter("cloud_strength", 0.025 if lite else 0.045 if normalized_quality == "medium" else 0.06)
	material.set_shader_parameter("ground_detail_strength", 0.12 if lite else 0.18 if normalized_quality == "medium" else 0.26)
	if not lite:
		material.set_shader_parameter("normal_strength", 0.0 if normalized_quality == "low" else 0.055 if normalized_quality == "medium" else 0.095)
	return material

static func make_pbr_surface_material(kind: String, quality: String = "medium", tint: Color = Color.WHITE) -> StandardMaterial3D:
	var normalized_quality := _quality_name(quality)
	var root := _surface_root_for(kind)
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.albedo_texture = _load_map(root, _albedo_suffix_for(kind))
	material.roughness = 0.98 if normalized_quality == "low" else 0.93
	material.metallic = 0.0
	if normalized_quality != "low":
		material.normal_enabled = true
		material.normal_texture = _load_map(root, "nor_gl")
		material.normal_scale = 0.025 if normalized_quality == "medium" else 0.045
		material.roughness_texture = _load_map(root, "rough")
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

static func make_road_material(kind: String, quality: String = "medium") -> StandardMaterial3D:
	var material := make_pbr_surface_material(kind, quality, _road_tint(kind))
	material.uv1_scale = Vector3(2.0, 2.0, 1.0)
	return material

static func make_road_pattern_material(kind: String, quality: String = "medium") -> ShaderMaterial:
	var normalized_quality := _quality_name(quality)
	var material := ShaderMaterial.new()
	var lite := normalized_quality == "low"
	material.shader = VILLAGE_ROAD_LITE_SHADER if lite else VILLAGE_ROAD_SHADER
	material.set_shader_parameter("road_color", _road_tint(kind))
	material.set_shader_parameter("road_style", _road_style(kind))
	if lite:
		_set_albedo(material, "earth", EARTH_ROOT)
		_set_albedo(material, "cobble", COBBLE_ROOT)
		_set_albedo(material, "wood", WOOD_ROOT, "col")
	else:
		_set_pbr_group(material, "earth", EARTH_ROOT)
		_set_pbr_group(material, "cobble", COBBLE_ROOT)
		_set_pbr_group(material, "wood", WOOD_ROOT, false, "col")
		material.set_shader_parameter("normal_strength", 0.0 if normalized_quality == "medium" else 0.075)
	material.set_shader_parameter("texture_detail_strength", 0.14 if lite else 0.31 if normalized_quality == "medium" else 0.44)
	return material

static func make_wall_footing_material(quality: String = "medium") -> StandardMaterial3D:
	var material := make_road_material("stone", quality)
	material.albedo_color = Color("#b4aa91")
	material.uv1_scale = Vector3(3.0, 3.0, 1.0)
	return material

static func apply_building_surface_finish(root: Node, building_type: String) -> void:
	var normalized_type := building_type.to_upper()
	if normalized_type not in ["TOWN_HALL", "BARRACKS"]:
		return
	var meshes: Array[MeshInstance3D] = []
	if root is MeshInstance3D:
		meshes.append(root as MeshInstance3D)
	for candidate in root.find_children("*", "MeshInstance3D", true, false):
		meshes.append(candidate as MeshInstance3D)
	for mesh_instance in meshes:
		if mesh_instance.mesh == null:
			continue
		for surface in range(mesh_instance.mesh.get_surface_count()):
			var source := mesh_instance.get_active_material(surface) as StandardMaterial3D
			if source == null:
				continue
			var material := source.duplicate() as StandardMaterial3D
			# Keep KayKit's color atlas intact; its models are already voxel-shaped.
			# Raising roughness removes the toy-like plastic sheen without remapping UVs.
			material.roughness = maxf(material.roughness, 0.78 if normalized_type == "BARRACKS" else 0.82)
			material.metallic = minf(material.metallic, 0.02)
			mesh_instance.set_surface_override_material(surface, material)

static func make_foliage_wind_material(source: Material, strength: float) -> ShaderMaterial:
	var source_standard := source as StandardMaterial3D
	if source_standard == null or source_standard.albedo_texture == null:
		return null
	var material := ShaderMaterial.new()
	material.shader = FOLIAGE_WIND_SHADER
	material.set_shader_parameter("albedo_texture", source_standard.albedo_texture)
	material.set_shader_parameter("base_color", source_standard.albedo_color)
	material.set_shader_parameter("base_roughness", source_standard.roughness)
	material.set_shader_parameter("wind_strength", strength)
	if strength > 0.015 and source_standard.normal_enabled and source_standard.normal_texture != null:
		material.set_shader_parameter("normal_texture", source_standard.normal_texture)
		material.set_shader_parameter("normal_strength", source_standard.normal_scale)
	else:
		material.set_shader_parameter("normal_texture", _neutral_normal())
		material.set_shader_parameter("normal_strength", 0.0)
	return material

static func windify_mesh(mesh: Mesh, strength: float) -> void:
	if mesh == null:
		return
	for surface in range(mesh.get_surface_count()):
		var source := mesh.surface_get_material(surface)
		var wind_material := make_foliage_wind_material(source, strength)
		if wind_material != null:
			mesh.surface_set_material(surface, wind_material)

static func apply_wind_to_model(root: Node, strength: float) -> void:
	var meshes: Array[MeshInstance3D] = []
	if root is MeshInstance3D:
		meshes.append(root as MeshInstance3D)
	for candidate in root.find_children("*", "MeshInstance3D", true, false):
		meshes.append(candidate as MeshInstance3D)
	for mesh_instance in meshes:
		if mesh_instance.mesh == null:
			continue
		var mesh := mesh_instance.mesh.duplicate() as Mesh
		windify_mesh(mesh, strength)
		mesh_instance.mesh = mesh

static func _set_albedo(material: ShaderMaterial, prefix: String, root: String, suffix: String = "diff") -> void:
	material.set_shader_parameter(prefix + "_albedo", _load_map(root, suffix))

static func _set_pbr_group(material: ShaderMaterial, prefix: String, root: String, include_ao: bool = false, albedo_suffix: String = "diff") -> void:
	material.set_shader_parameter(prefix + "_albedo", _load_map(root, albedo_suffix))
	material.set_shader_parameter(prefix + "_normal", _load_map(root, "nor_gl"))
	material.set_shader_parameter(prefix + "_roughness", _load_map(root, "rough"))
	if include_ao:
		material.set_shader_parameter(prefix + "_ao", _load_map(root, "ao"))

static func _surface_root_for(kind: String) -> String:
	match kind:
		"grass":
			return GRASS_ROOT
		"wood":
			return WOOD_ROOT
		"stone":
			return STONE_ROOT
		"dirt":
			return EARTH_ROOT
		"cobble":
			return COBBLE_ROOT
		"rock":
			return ROCK_ROOT
		"snow":
			return SNOW_ROOT
		_:
			return EARTH_ROOT

static func _albedo_suffix_for(kind: String) -> String:
	return "col" if kind == "wood" else "diff"

static func _road_tint(kind: String) -> Color:
	match kind:
		"dirt":
			return Color("#a48a63")
		"stone":
			return Color("#b0a58f")
		"wood":
			return Color("#92704c")
		"cobble":
			return Color("#a99c84")
		_:
			return Color("#a78b63")

static func _road_style(kind: String) -> int:
	match kind:
		"dirt":
			return 0
		"stone":
			return 2
		"wood":
			return 3
		_:
			return 1

static func _load_map(root: String, suffix: String) -> Texture2D:
	var path := root + suffix + "_1k.jpg"
	return load(path) as Texture2D if ResourceLoader.exists(path) else null

static func _quality_name(quality: String) -> String:
	var normalized := quality.to_lower()
	return normalized if normalized in ["low", "medium", "high"] else "medium"

static func _neutral_normal() -> Texture2D:
	var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.set_pixel(0, 0, Color(0.5, 0.5, 1.0, 1.0))
	return ImageTexture.create_from_image(image)
