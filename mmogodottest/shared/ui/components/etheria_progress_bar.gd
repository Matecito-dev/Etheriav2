extends ProgressBar

@export var fill_color := Color("#d3a94e")
@export var track_color := Color("#182820")

func _ready() -> void:
	show_percentage = false
	_apply_style()

func configure(current: float, total: float, color: Color = Color("#d3a94e")) -> void:
	max_value = maxf(total, 1.0)
	value = clampf(current, 0.0, max_value)
	fill_color = color
	if is_node_ready():
		_apply_style()

func _apply_style() -> void:
	var background := StyleBoxFlat.new()
	background.bg_color = track_color
	background.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(4)
	add_theme_stylebox_override("background", background)
	add_theme_stylebox_override("fill", fill)