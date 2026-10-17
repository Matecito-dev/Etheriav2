extends Node

const SURFACE_MATERIALS := preload("res://shared/materials/etheria_surface_materials.gd")

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var village_ground_low: ShaderMaterial = SURFACE_MATERIALS.make_village_ground_material("low")
	var village_ground_high: ShaderMaterial = SURFACE_MATERIALS.make_village_ground_material("high")
	var village_road_low: ShaderMaterial = SURFACE_MATERIALS.make_road_pattern_material("cobble", "low")
	var village_road_high: ShaderMaterial = SURFACE_MATERIALS.make_road_pattern_material("wood", "high")
	if village_ground_low.shader.resource_path != "res://shared/shaders/village_ground_lite.gdshader":
		push_error("The low village profile did not select the lightweight ground shader.")
		get_tree().quit(1)
		return
	if village_ground_high.shader.resource_path != "res://shared/shaders/village_ground.gdshader" or village_road_high.shader.resource_path != "res://shared/shaders/village_road.gdshader":
		push_error("The high village profile did not select its PBR surface shaders.")
		get_tree().quit(1)
		return
	if village_road_low.shader.resource_path != "res://shared/shaders/village_road_lite.gdshader":
		push_error("The low village profile did not select the lightweight road shader.")
		get_tree().quit(1)
		return
	if village_ground_high.get_shader_parameter("rock_albedo") == null or village_road_high.get_shader_parameter("wood_albedo") == null:
		push_error("Village PBR did not load the rock/wood asset maps.")
		get_tree().quit(1)
		return
	for surface_kind in ["grass", "rock", "dirt", "snow", "wood", "stone", "cobble"]:
		var surface_material: StandardMaterial3D = SURFACE_MATERIALS.make_pbr_surface_material(surface_kind, "high")
		if surface_material.albedo_texture == null or surface_material.normal_texture == null or surface_material.roughness_texture == null:
			push_error("The shared PBR surface registry is missing maps for %s." % surface_kind)
			get_tree().quit(1)
			return
	var original_quality := EtheriaGraphics.get_quality()
	if EtheriaGraphics.get_nature_limit() != (60 if original_quality == "low" else (120 if original_quality == "medium" else 180)):
		push_error("The active graphics preset returned an inconsistent nature-detail budget.")
		get_tree().quit(1)
		return
	var test_config_path := "user://etheria_graphics_smoke.cfg"
	EtheriaGraphics.set("_config_path", test_config_path)
	var test_light := DirectionalLight3D.new()
	test_light.shadow_enabled = true
	get_tree().root.add_child(test_light)
	if not EtheriaGraphics.set_quality("low"):
		push_error("Graphics settings rejected the low preset.")
		get_tree().quit(1)
		return
	if EtheriaGraphics.get_quality() != "low" or Engine.max_fps != 30 or test_light.shadow_enabled or not is_equal_approx(EtheriaGraphics.get_render_scale(), 0.5):
		push_error("The low graphics preset did not reduce the frame cap and disable shadows.")
		get_tree().quit(1)
		return
	if not EtheriaGraphics.set_quality("high"):
		push_error("Graphics settings rejected the high preset.")
		get_tree().quit(1)
		return
	if EtheriaGraphics.get_quality() != "high" or Engine.max_fps != 120 or not test_light.shadow_enabled or test_light.directional_shadow_max_distance < 90.0 or not is_equal_approx(EtheriaGraphics.get_render_scale(), 1.0):
		push_error("The high graphics preset did not restore full-distance shadows.")
		get_tree().quit(1)
		return
	if not EtheriaGraphics.set_quality("medium") or Engine.max_fps != 60 or not test_light.shadow_enabled or test_light.directional_shadow_max_distance >= 90.0:
		push_error("The medium graphics preset did not cap FPS and reduce shadow distance.")
		get_tree().quit(1)
		return
	if EtheriaGraphics.set_quality("ultra") or EtheriaGraphics.get_quality() != "medium":
		push_error("An unknown graphics preset changed the active quality.")
		get_tree().quit(1)
		return
	var settings_scene := load("res://features/app/ui/settings_panel.tscn") as PackedScene
	if settings_scene == null:
		push_error("The settings panel scene could not be loaded.")
		get_tree().quit(1)
		return
	var settings_panel := settings_scene.instantiate() as PanelContainer
	get_tree().root.add_child(settings_panel)
	await get_tree().process_frame
	var selector := settings_panel.get("_quality_selector") as OptionButton
	if selector == null or selector.item_count != 3:
		push_error("The settings UI did not expose the three graphics presets.")
		get_tree().quit(1)
		return
	selector.select(0)
	selector.item_selected.emit(0)
	if EtheriaGraphics.get_quality() != "low":
		push_error("Changing the graphics option in Settings did not apply the low preset.")
		get_tree().quit(1)
		return
	EtheriaGraphics.set_quality(original_quality)
	settings_panel.queue_free()
	await get_tree().process_frame
	var saved_config := ConfigFile.new()
	if saved_config.load(test_config_path) != OK or str(saved_config.get_value("graphics", "quality", "")) != original_quality:
		push_error("The selected graphics preset was not persisted to the local config.")
		get_tree().quit(1)
		return
	test_light.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_config_path))
	print("Graphics settings smoke OK: persisted presets, FPS caps, shadow quality, detail budgets and invalid-value handling.")
	get_tree().quit()
