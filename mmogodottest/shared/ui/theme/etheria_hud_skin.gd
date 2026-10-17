@tool
extends Resource
class_name EtheriaHudSkin

@export_group("Marcos de interfaz")
@export var topnav_frame: Texture2D = preload("res://assets/ui/etheria/frames/etheria_iron_panel.svg")
@export var queue_frame: Texture2D = preload("res://assets/ui/etheria/frames/etheria_iron_panel.svg")
@export var bottomnav_frame: Texture2D = preload("res://assets/ui/etheria/frames/etheria_iron_panel.svg")
@export var resource_frame: Texture2D
@export var popup_frame: Texture2D = preload("res://assets/ui/etheria/frames/etheria_iron_panel.svg")
@export var side_rail_frame: Texture2D
@export var navigation_idle_frame: Texture2D = preload("res://assets/ui/etheria/frames/etheria_button_idle.svg")
@export var navigation_active_frame: Texture2D = preload("res://assets/ui/etheria/frames/etheria_button_active.svg")
@export var floating_button_frame: Texture2D = preload("res://assets/ui/etheria/frames/etheria_button_idle.svg")
@export var floating_button_active_frame: Texture2D = preload("res://assets/ui/etheria/frames/etheria_button_active.svg")

@export_group("Iconos de recursos")
@export var icon_gold: Texture2D = preload("res://assets/ui/etheria/icons/gohud/game/coins.svg")
@export var icon_wood: Texture2D = preload("res://assets/ui/etheria/icons/gohud/game/wood.svg")
@export var icon_stone: Texture2D = preload("res://assets/ui/etheria/icons/gohud/game/ore.svg")
@export var icon_food: Texture2D = preload("res://assets/ui/etheria/icons/gohud/game/wheat.svg")
@export var icon_gems: Texture2D = preload("res://assets/ui/etheria/icons/gohud/game/gem.svg")

@export_group("Iconos de navegación")
@export var icon_player_banner: Texture2D
@export var icon_nav_village: Texture2D = preload("res://assets/ui/etheria/icons/gohud/medieval/flag.svg")
@export var icon_nav_map: Texture2D = preload("res://assets/ui/etheria/icons/gohud/medieval/map.svg")
@export var icon_nav_alliance: Texture2D = preload("res://assets/ui/etheria/icons/gohud/medieval/shield.svg")
@export var icon_nav_mail: Texture2D = preload("res://assets/ui/etheria/icons/gohud/library/mail.svg")
@export var icon_nav_more: Texture2D = preload("res://assets/ui/etheria/icons/gohud/default/grid.svg")
@export var icon_rail_season: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/delapouite/calendar.svg")
@export var icon_rail_events: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/delapouite/calendar.svg")
@export var icon_rail_quests: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/delapouite/checklist.svg")
@export var icon_rail_ranking: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/delapouite/trophy-cup.svg")
@export var icon_rail_reports: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/lorc/scroll-unfurled.svg")
@export var icon_action_marches: Texture2D = preload("res://assets/ui/etheria/icons/gohud/game/swords.svg")
@export var icon_action_alerts: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/lorc/ringing-bell.svg")
@export var icon_action_center: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/lorc/compass.svg")
@export var icon_more_research: Texture2D = preload("res://assets/ui/etheria/icons/gohud/medieval/book.svg")
@export var icon_more_chat: Texture2D = preload("res://assets/ui/etheria/icons/gohud/default/chat.svg")
@export var icon_more_market: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/lorc/scales.svg")
@export var icon_more_daily: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/delapouite/calendar.svg")
@export var icon_more_achievements: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/skoll/achievement.svg")
@export var icon_more_feed: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/lorc/scroll-unfurled.svg")
@export var icon_more_wonder: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/delapouite/church.svg")
@export var icon_more_tutorial: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/lorc/open-book.svg")
@export var icon_more_settings: Texture2D = preload("res://assets/ui/etheria/icons/kenney/gear.png")
@export var icon_more_logout: Texture2D = preload("res://assets/ui/etheria/icons/kenney/exit.png")
@export var icon_action_research: Texture2D = preload("res://assets/ui/etheria/icons/gohud/medieval/book.svg")
@export var icon_action_training: Texture2D = preload("res://assets/ui/etheria/icons/gohud/medieval/sword.svg")
@export var icon_action_trade: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/lorc/trade.svg")
@export var icon_action_spy: Texture2D = preload("res://assets/ui/etheria/icons/game-icons/delapouite/spy.svg")
@export_group("Iconos de colas")
@export var icon_queue_build: Texture2D = preload("res://assets/ui/etheria/icons/gohud/game/house.svg")
@export var icon_queue_research: Texture2D = preload("res://assets/ui/etheria/icons/gohud/medieval/book.svg")
@export var icon_queue_training: Texture2D = preload("res://assets/ui/etheria/icons/gohud/medieval/sword.svg")
@export_group("Tipografía")
@export var font_override: Font
@export var heading_font_override: Font = preload("res://assets/ui/etheria/fonts/cinzel/Cinzel-Regular.ttf")

@export_group("Tamaño y proporciones")
@export_range(0.75, 1.35, 0.01) var ui_scale := 1.0
@export_range(48.0, 100.0, 1.0) var topnav_height := 88.0
@export_range(48.0, 100.0, 1.0) var queue_height := 72.0
@export_range(52.0, 100.0, 1.0) var bottomnav_height := 76.0
@export_range(0.75, 1.75, 0.05) var icon_scale := 1.1
@export_range(0.75, 1.5, 0.05) var font_scale := 1.0

@export_group("Color y opacidad")
@export var topnav_color := Color("#0b1216")
@export_range(0.15, 1.0, 0.01) var topnav_opacity := 0.94
@export var queue_color := Color("#090f12")
@export_range(0.15, 1.0, 0.01) var queue_opacity := 0.80
@export var queue_track_color := Color("#172326", 0.62)
@export var bottomnav_color := Color("#0b1115")
@export_range(0.15, 1.0, 0.01) var bottomnav_opacity := 0.96
@export var resource_color := Color("#101a1e")
@export_range(0.15, 1.0, 0.01) var resource_opacity := 0.72
@export var frame_border_color := Color("#bd9859")
@export var popup_color := Color("#0b1317")
@export_range(0.15, 1.0, 0.01) var popup_opacity := 0.98
@export var side_rail_color := Color("#101c22")
@export_range(0.15, 1.0, 0.01) var side_rail_opacity := 0.94
@export var side_rail_background_enabled := false
@export var navigation_active_color := Color("#463720", 0.98)
@export var navigation_idle_color := Color("#121b1f", 0.92)
@export var navigation_active_border_color := Color("#f0cd79")
@export var navigation_idle_border_color := Color("#8d744b", 0.62)
@export var accent_color := Color("#efca78")
@export var text_color := Color("#f2e9d6")
@export_range(0.0, 24.0, 1.0) var corner_radius := 10.0
@export_range(0.0, 64.0, 1.0) var nine_slice_margin := 14.0


func panel_style(kind: String) -> StyleBox:
	var texture := _frame_for(kind)
	if texture != null:
		var textured := StyleBoxTexture.new()
		textured.texture = texture
		textured.draw_center = true
		textured.texture_margin_left = nine_slice_margin
		textured.texture_margin_right = nine_slice_margin
		textured.texture_margin_top = nine_slice_margin
		textured.texture_margin_bottom = nine_slice_margin
		textured.modulate_color = Color(1.0, 1.0, 1.0, _opacity_for(kind))
		textured.set_content_margin_all(9.0)
		return textured

	var flat := StyleBoxFlat.new()
	var tint := _color_for(kind)
	flat.bg_color = Color(tint.r, tint.g, tint.b, _opacity_for(kind))
	flat.border_color = frame_border_color
	flat.set_border_width_all(1)
	flat.set_corner_radius_all(roundi(corner_radius))
	flat.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	flat.shadow_size = 4
	flat.shadow_offset = Vector2(0.0, 2.0)
	flat.set_content_margin_all(0.0)
	return flat


func navigation_style(active: bool) -> StyleBox:
	var frame := navigation_active_frame if active else navigation_idle_frame
	if frame != null:
		var textured := StyleBoxTexture.new()
		textured.texture = frame
		textured.draw_center = true
		textured.texture_margin_left = nine_slice_margin
		textured.texture_margin_right = nine_slice_margin
		textured.texture_margin_top = nine_slice_margin
		textured.texture_margin_bottom = nine_slice_margin
		textured.modulate_color = Color.WHITE
		textured.set_content_margin_all(3.0)
		return textured

	var style := StyleBoxFlat.new()
	style.bg_color = navigation_active_color if active else navigation_idle_color
	style.border_color = navigation_active_border_color if active else navigation_idle_border_color
	style.set_border_width_all(1)
	style.border_width_bottom = 3 if active else 1
	style.set_corner_radius_all(roundi(corner_radius))
	style.shadow_color = Color("#02080a", 0.52)
	style.shadow_size = 5 if active else 2
	style.shadow_offset = Vector2(0.0, 2.0)
	style.content_margin_left = 3.0
	style.content_margin_right = 3.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	return style


func _frame_for(kind: String) -> Texture2D:
	match kind:
		"topnav": return topnav_frame
		"queue": return queue_frame
		"bottomnav": return bottomnav_frame
		"resource": return resource_frame
		"popup": return popup_frame
		"rail": return side_rail_frame
	return null


func _color_for(kind: String) -> Color:
	match kind:
		"topnav": return topnav_color
		"queue": return queue_color
		"bottomnav": return bottomnav_color
		"resource": return resource_color
		"popup": return popup_color
		"rail": return side_rail_color
	return Color("#0c171d")


func _opacity_for(kind: String) -> float:
	match kind:
		"topnav": return topnav_opacity
		"queue": return queue_opacity
		"bottomnav": return bottomnav_opacity
		"resource": return resource_opacity
		"popup": return popup_opacity
		"rail": return side_rail_opacity
	return 0.94
