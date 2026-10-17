extends PanelContainer

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")

@onready var _label: Label = get_node("Margin/Label") as Label

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UI_THEME.panel_style("card"))
	hide()

func set_text(value: String) -> void:
	if _label != null:
		_label.text = value

func show_for(control: Control, value: String, offset: Vector2 = Vector2(12.0, 18.0)) -> void:
	if control == null:
		return
	set_text(value)
	global_position = control.get_global_rect().position + offset
	show()