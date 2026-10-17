extends Button

const UI_THEME := preload("res://shared/ui/theme/etheria_ui_theme.gd")

func _ready() -> void:
	add_theme_stylebox_override("normal", UI_THEME.button_style(false))
	add_theme_stylebox_override("hover", UI_THEME.button_style(true))
	add_theme_stylebox_override("pressed", UI_THEME.button_style(true))
	add_theme_stylebox_override("focus", UI_THEME.button_style(true))
	add_theme_stylebox_override("disabled", UI_THEME.button_style(false))
	custom_minimum_size.y = maxf(custom_minimum_size.y, 38.0)