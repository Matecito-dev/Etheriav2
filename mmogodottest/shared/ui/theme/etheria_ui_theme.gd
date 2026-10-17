extends RefCounted

# A single palette is shared by the game HUD, chat and every player modal.
const TEXT := Color("#f2e9d6")
const MUTED := Color("#aebbb5")
const GOLD := Color("#efca78")
const GREEN := Color("#78d3a8")
const DANGER := Color("#e88978")

static func panel_style(kind: String = "modal") -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	match kind:
		"resources":
			style.bg_color = Color("#0d1519", 0.96)
			style.border_color = Color("#9a7945")
			style.set_corner_radius_all(7)
			style.content_margin_left = 5
			style.content_margin_right = 5
			style.content_margin_top = 4
			style.content_margin_bottom = 4
		"hud":
			style.bg_color = Color("#0b1216", 0.95)
			style.border_color = Color("#ad8a50")
			style.set_corner_radius_all(12)
			style.content_margin_left = 0
			style.content_margin_right = 0
			style.content_margin_top = 0
			style.content_margin_bottom = 0
		"card":
			style.bg_color = Color("#111c21", 0.98)
			style.border_color = Color("#78643f")
			style.set_corner_radius_all(10)
			style.content_margin_left = 9
			style.content_margin_right = 9
			style.content_margin_top = 7
			style.content_margin_bottom = 7
		"drawer":
			style.bg_color = Color("#0b1317", 0.995)
			style.border_color = Color("#c09a58")
			style.set_corner_radius_all(13)
			style.content_margin_left = 2
			style.content_margin_right = 2
			style.content_margin_top = 2
			style.content_margin_bottom = 2
		_:
			style.bg_color = Color("#111d23", 0.99)
			style.border_color = Color("#c7a66b")
			style.set_corner_radius_all(15)
			style.content_margin_left = 15
			style.content_margin_right = 15
			style.content_margin_top = 12
			style.content_margin_bottom = 13
	style.set_border_width_all(2 if kind in ["modal", "drawer"] else 1)
	style.shadow_color = Color("#02070a", 0.64)
	style.shadow_size = 12 if kind == "modal" else 9 if kind == "drawer" else 5
	return style

static func button_style(pressed: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#493923") if pressed else Color("#151f23")
	style.border_color = Color("#efca78") if pressed else Color("#806941")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	return style

static func nav_button_style(active: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#47371f", 0.99) if active else Color("#11191c", 0.97)
	style.border_color = Color("#f0cd79") if active else Color("#816a43", 0.82)
	style.set_border_width_all(1)
	style.border_width_bottom = 3 if active else 1
	style.set_corner_radius_all(9)
	style.shadow_color = Color("#02070a", 0.54)
	style.shadow_size = 5 if active else 2
	style.content_margin_left = 3
	style.content_margin_right = 3
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	return style

static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.set_stylebox("panel", "PanelContainer", panel_style("card"))
	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_color", "RichTextLabel", TEXT)
	for kind in ["Button", "OptionButton", "MenuButton"]:
		theme.set_stylebox("normal", kind, button_style())
		theme.set_stylebox("hover", kind, button_style(true))
		theme.set_stylebox("pressed", kind, button_style(true))
		theme.set_stylebox("focus", kind, button_style(true))
		theme.set_stylebox("disabled", kind, button_style())
		theme.set_color("font_color", kind, TEXT)
		theme.set_color("font_hover_color", kind, Color("#fff4dc"))
		theme.set_color("font_pressed_color", kind, Color.WHITE)
		theme.set_color("font_disabled_color", kind, Color("#72817a"))
	var field := StyleBoxFlat.new()
	field.bg_color = Color("#0c1a20")
	field.border_color = Color("#647a72")
	field.set_border_width_all(1)
	field.set_corner_radius_all(7)
	field.content_margin_left = 10
	field.content_margin_right = 10
	field.content_margin_top = 7
	field.content_margin_bottom = 7
	for kind in ["LineEdit", "TextEdit", "SpinBox"]:
		theme.set_stylebox("normal", kind, field)
		theme.set_stylebox("focus", kind, field)
		theme.set_color("font_color", kind, TEXT)
		theme.set_color("font_placeholder_color", kind, MUTED)
	var separator := StyleBoxFlat.new()
	separator.bg_color = Color("#65776b", 0.55)
	separator.content_margin_top = 1
	separator.content_margin_bottom = 1
	theme.set_stylebox("separator", "HSeparator", separator)
	var progress_bg := panel_style("card")
	progress_bg.set_content_margin_all(0)
	var progress_fill := StyleBoxFlat.new()
	progress_fill.bg_color = GREEN
	progress_fill.set_corner_radius_all(5)
	theme.set_stylebox("background", "ProgressBar", progress_bg)
	theme.set_stylebox("fill", "ProgressBar", progress_fill)
	return theme

static func style_modal(panel: PanelContainer) -> void:
	panel.add_theme_stylebox_override("panel", panel_style("modal"))
	panel.theme = make_theme()
	# Existing gameplay panels build their own content. Normalize the heading
	# after it is built, without changing each panel's signals or controls.
	if panel.get_child_count() == 0:
		return
	var content := panel.get_child(0)
	if content is VBoxContainer and content.get_child_count() > 0:
		var heading := content.get_child(0)
		if heading is HBoxContainer:
			for item in heading.get_children():
				if item is Label:
					item.add_theme_color_override("font_color", GOLD)
					item.add_theme_font_size_override("font_size", 18)
					break

