extends ColorRect

signal dismissed

func _ready() -> void:
	color = Color(0.015, 0.035, 0.045, 0.68)
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		dismissed.emit()
		accept_event()
	elif event is InputEventScreenTouch and event.pressed:
		dismissed.emit()
		accept_event()
