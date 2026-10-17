extends PanelContainer

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")

@onready var _content: VBoxContainer = get_node("Margin/Content") as VBoxContainer

func _ready() -> void:
	add_theme_stylebox_override("panel", UI_THEME.panel_style("card"))

func get_content_root() -> VBoxContainer:
	return _content