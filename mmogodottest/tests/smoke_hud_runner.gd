extends Node

const AUTH_SCREEN := preload("res://app/auth_screen.gd")
const AUTH_SCREEN_SCENE := preload("res://app/auth_screen.tscn")
const DISPLAY_SAFE_AREA := preload("res://shared/ui/display_safe_area.gd")

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var viewport_width := int(ProjectSettings.get_setting("display/window/size/viewport_width", 0))
	var viewport_height := int(ProjectSettings.get_setting("display/window/size/viewport_height", 0))
	var handheld_orientation := int(ProjectSettings.get_setting("display/window/handheld/orientation", -1))
	var stretch_aspect := str(ProjectSettings.get_setting("display/window/stretch/aspect", ""))
	if viewport_width != 720 or viewport_height != 1280 or handheld_orientation != 1 or stretch_aspect != "expand":
		_fail("The Godot client must use its 720x1280 portrait reference, portrait handheld orientation and expand scaling.")
		return
	var packed := load("res://features/village/ui/village_hud.tscn") as PackedScene
	if packed == null:
		_fail("The reusable village HUD scene could not be loaded.")
		return
	var hud := packed.instantiate() as Control
	hud.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	get_tree().root.add_child(hud)
	hud.size = Vector2(390, 844)
	var requested := [""]
	hud.connect("destination_requested", func(id: String): requested[0] = id)
	hud.call("configure", {
		"name": "Ciudad de prueba", "worldId": "smoke-world",
		"resources": {"gold": 1234, "wood": 900, "stone": 800, "food": 700, "gems": 0},
		"production": {"goldPerHour": 40, "woodPerHour": 30, "stonePerHour": 20, "foodPerHour": 10}
	}, {"id": "smoke-player", "name": "Comandante", "heraldry": {}}, "smoke-world")
	await get_tree().process_frame
	if hud.find_child("Escudo del jugador", true, false) == null or hud.find_child("Bandera de la ciudad", true, false) == null:
		_fail("The HUD should show the player shield and city banner.")
		return
	for button_name in ["HUD · village", "HUD · map", "HUD · troops", "HUD · mail", "HUD · quests", "HUD · more"]:
		if hud.find_child(button_name, true, false) == null:
			_fail("The bottom navigation is missing " + button_name + ".")
			return
	var nav := hud.find_child("Navegación principal", true, false) as Control
	if nav == null or nav.position.y < 0.0 or nav.position.y + nav.size.y > hud.size.y:
		_fail("The mobile HUD navigation escaped its viewport bounds.")
		return
	var gold_chip := hud.find_child("Oro", true, false)
	var gold_amount: Label = gold_chip.call("get_amount_label") if gold_chip != null else null
	if gold_amount == null or gold_amount.text != "1.2K":
		_fail("The shared HUD did not format the initial resource snapshot.")
		return
	hud.call("update_resources", {"resources": {"gold": 2222}, "production": {"goldPerHour": 50}})
	if gold_amount.text != "2.2K":
		_fail("Resource updates did not reach the extracted HUD component.")
		return
	var map_button := hud.find_child("HUD · map", true, false) as Button
	map_button.pressed.emit()
	if str(requested[0]) != "map":
		_fail("The HUD did not emit the selected destination to the app coordinator.")
		return
	var more_button := hud.find_child("HUD · more", true, false) as Button
	more_button.pressed.emit()
	if not bool(hud.call("has_more_open")):
		_fail("The HUD did not open its secondary navigation panel.")
		return
	hud.call("toggle_more")
	hud.call("set_notice", "Vista de prueba", false)
	var notice := hud.find_child("Avisos de juego", true, false) as Label
	if notice == null or not notice.visible or notice.text != "Vista de prueba":
		_fail("The HUD status message is not visible or not configurable.")
		return
	for viewport_size in [Vector2(360, 640), Vector2(390, 844), Vector2(412, 915), Vector2(720, 1280), Vector2(1280, 720)]:
		hud.size = viewport_size
		hud.call("layout_hud")
		nav = hud.find_child("Navegación principal", true, false) as Control
		if nav == null or nav.position.x < 0.0 or nav.position.y < 0.0 or nav.position.x + nav.size.x > viewport_size.x or nav.position.y + nav.size.y > viewport_size.y:
			var button_metrics := PackedStringArray()
			for button_value in nav.find_children("HUD ·*", "Button", true, false):
				var button := button_value as Button
				button_metrics.append("%s size=%s min=%s" % [str(button.name), str(button.size), str(button.get_combined_minimum_size())])
			_fail("The bottom navigation escaped %dx%d: position=%s size=%s min=%s buttons=%s." % [int(viewport_size.x), int(viewport_size.y), str(nav.position), str(nav.size), str(nav.get_combined_minimum_size()), "; ".join(button_metrics)])
			return
		for button_variant in nav.find_children("HUD ·*", "Button", true, false):
			var nav_button := button_variant as Button
			if nav_button.size.y < 44.0:
				_fail("A touch navigation target fell below 44 px at %dx%d." % [int(viewport_size.x), int(viewport_size.y)])
				return
	hud.size = Vector2(390, 844)
	hud.call("layout_hud", Vector4(10, 30, 10, 28))
	nav = hud.find_child("Navegación principal", true, false) as Control
	var identity := hud.find_child("Identidad de ciudad", true, false) as Control
	if identity.position.x < 18.0 or identity.position.y < 37.0 or nav.position.x < 18.0 or nav.position.y + nav.size.y > 816.0:
		_fail("The mobile HUD overlapped a simulated notch or bottom system-navigation safe area.")
		return
	for keyboard_case in [
		{"viewport": Vector2(390, 844), "safe": Vector4(0, 46, 0, 34), "screen": Vector2(390, 844), "keyboard": 320.0},
		{"viewport": Vector2(360, 640), "safe": Vector4(0, 24, 0, 18), "screen": Vector2(360, 640), "keyboard": 420.0}
	]:
		var viewport: Vector2 = keyboard_case.viewport
		var insets: Vector4 = keyboard_case.safe
		var keyboard_height: float = keyboard_case.keyboard
		var panel_rect: Rect2 = AUTH_SCREEN.calculate_panel_rect(viewport, 500.0, insets, keyboard_case.screen, keyboard_height, true)
		var effective_bottom := maxf(insets.w, minf(viewport.y * 0.65, keyboard_height * viewport.y / keyboard_case.screen.y))
		if panel_rect.position.y < insets.y or panel_rect.end.y > viewport.y - effective_bottom:
			_fail("The authentication form extends behind the safe area or virtual keyboard at %dx%d." % [int(viewport.x), int(viewport.y)])
			return
	var logical_safe := DISPLAY_SAFE_AREA.css_insets_to_control(Vector2(720, 1280), Vector2(390, 844), Vector4(8, 24, 8, 34))
	var web_stretch_scale := minf(390.0 / 720.0, 844.0 / 1280.0)
	if not is_equal_approx(logical_safe.x * web_stretch_scale, 8.0) or not is_equal_approx(logical_safe.y * web_stretch_scale, 24.0) or not is_equal_approx(logical_safe.z * web_stretch_scale, 8.0) or not is_equal_approx(logical_safe.w * web_stretch_scale, 34.0):
		_fail("Browser CSS safe-area insets were not converted into the portrait viewport's uniform canvas scale.")
		return
	var auth := AUTH_SCREEN_SCENE.instantiate() as Control
	auth.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	get_tree().root.add_child(auth)
	auth.size = Vector2(390, 844)
	auth.call("show_auth")
	await get_tree().process_frame
	await get_tree().process_frame
	auth.call("layout_panel")
	var auth_panel := auth.get_node("CenterContainer/AuthPanel") as PanelContainer
	var auth_content := auth.get_node("CenterContainer/AuthPanel/Margin/FormScroll/Content") as Control
	if auth_panel.size.x < 280.0 or auth_panel.position.x < 0.0 or auth_panel.position.x + auth_panel.size.x > auth.size.x:
		_fail("The actual authentication panel is clipped at a 390x844 viewport: position=%s size=%s." % [str(auth_panel.position), str(auth_panel.size)])
		return
	if auth_content.size.x < auth_panel.size.x * 0.7:
		_fail("Authentication fields did not expand with their panel: content=%f panel=%f." % [auth_content.size.x, auth_panel.size.x])
		return
	auth.queue_free()
	hud.size = Vector2(1280, 720)
	hud.call("layout_hud")
	var resource_rate := gold_chip.call("get_rate_label") as Label
	if resource_rate == null or not resource_rate.visible:
		_fail("Desktop layout should display resource production rates.")
		return
	print("Village HUD smoke OK: mobile/desktop layout, simulated safe areas, virtual-keyboard form bounds, heraldry, resources, navigation and notices.")
	hud.queue_free()
	await get_tree().process_frame
	get_tree().quit()

func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
