@tool
extends Button

const HUD_SKIN := preload("res://assets/layout/etheria_hud_skin.tres")

@onready var _icon: TextureRect = get_node("Content/Icon") as TextureRect
@onready var _caption: Label = get_node("Content/Caption") as Label
@onready var _content: VBoxContainer = get_node("Content") as VBoxContainer

func configure(label_text: String, icon_source: Variant, icon_size: int = 22, tint: Color = Color("#f1d18a"), show_caption: bool = true) -> void:
	var content := get_node_or_null("Content") as VBoxContainer
	var icon := get_node_or_null("Content/Icon") as TextureRect
	var caption := get_node_or_null("Content/Caption") as Label
	if icon == null or caption == null or content == null:
		return
	icon.custom_minimum_size = Vector2(icon_size, icon_size)
	if icon_source is Texture2D:
		icon.texture = icon_source
	else:
		var icon_path := str(icon_source)
		icon.texture = load(icon_path) as Texture2D if ResourceLoader.exists(icon_path) else null
	icon.modulate = tint
	caption.text = label_text
	caption.visible = show_caption and not label_text.is_empty()
	caption.add_theme_color_override("font_color", HUD_SKIN.text_color)
	caption.add_theme_font_size_override("font_size", roundi(float(11 if icon_size >= 24 else 10) * float(HUD_SKIN.font_scale)))
	content.add_theme_constant_override("separation", 1)

func _ready() -> void:
	if _content != null:
		_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_content.alignment = BoxContainer.ALIGNMENT_CENTER
	if _icon != null:
		_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _caption != null:
		_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_caption.clip_text = true
