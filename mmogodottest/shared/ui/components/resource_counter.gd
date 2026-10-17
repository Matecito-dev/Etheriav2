@tool
extends PanelContainer

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")
const HUD_SKIN := preload("res://assets/layout/etheria_hud_skin.tres")

@onready var _icon: TextureRect = get_node("Margin/Content/Icon") as TextureRect
@onready var _amount: Label = get_node("Margin/Content/Values/Amount") as Label
@onready var _rate: Label = get_node("Margin/Content/Values/Rate") as Label
var _resource_title := "Recurso"

func _ready() -> void:
	add_theme_stylebox_override("panel", HUD_SKIN.panel_style("resource"))
	if _icon != null:
		_icon.custom_minimum_size = Vector2(16.0, 16.0) * float(HUD_SKIN.icon_scale)
		_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _amount != null:
		_amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_amount.add_theme_color_override("font_color", HUD_SKIN.text_color)
		_amount.add_theme_font_size_override("font_size", roundi(12.0 * float(HUD_SKIN.font_scale)))
	if _rate != null:
		_rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_rate.add_theme_color_override("font_color", UI_THEME.GREEN)
		_rate.add_theme_font_size_override("font_size", roundi(9.0 * float(HUD_SKIN.font_scale)))

func configure(title: String, icon_source: Variant, amount: String, rate: String, tint: Color, current_amount: int = 0, capacity: int = 0) -> void:
	_resource_title = title
	var icon := get_node_or_null("Margin/Content/Icon") as TextureRect
	var title_label := get_node_or_null("Margin/Content/Values/Title") as Label
	var amount_label := get_node_or_null("Margin/Content/Values/Amount") as Label
	var rate_label := get_node_or_null("Margin/Content/Values/Rate") as Label
	if title_label != null:
		title_label.text = title
		title_label.add_theme_color_override("font_color", UI_THEME.MUTED)
		title_label.add_theme_font_size_override("font_size", roundi(8.0 * float(HUD_SKIN.font_scale)))
	if icon != null:
		if icon_source is Texture2D:
			icon.texture = icon_source
		else:
			var icon_path := str(icon_source)
			icon.texture = load(icon_path) as Texture2D if ResourceLoader.exists(icon_path) else null
		icon.modulate = tint
	update_values(amount, rate, current_amount, capacity)

func update_values(amount: String, rate: String, current_amount: int, capacity: int) -> void:
	if _amount != null:
		_amount.text = amount
	var full := capacity > 0 and current_amount >= capacity
	if _rate != null:
		_rate.text = "LLENO" if full else rate
		_rate.visible = true
		_rate.add_theme_color_override("font_color", UI_THEME.DANGER if full else UI_THEME.GREEN if not rate.begins_with("—") else UI_THEME.MUTED)
	tooltip_text = "%s · %s" % [_resource_title, "Almacén lleno (%s/%s)" % [amount, _format_number(capacity)] if full else "%s · %s/%s" % [rate, amount, _format_number(capacity)] if capacity > 0 else rate]

func _format_number(value: int) -> String:
	if absf(float(value)) < 1000.0:
		return str(value)
	return "%.1fK" % (float(value) / 1000.0)

func get_amount_label() -> Label:
	return _amount

func get_rate_label() -> Label:
	return _rate
