extends Control

const HUD_SCENE := preload("res://features/village/ui/village_hud.tscn")

var _status: Label

func _ready() -> void:
	var background := ColorRect.new()
	background.color = Color("#142821")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var hud := HUD_SCENE.instantiate() as Control
	hud.name = "HUD del juego"
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	hud.call("configure", {
		"name": "Puerto de Roble",
		"worldId": "Mundo de laboratorio",
		"resources": {"gold": 2450, "wood": 1860, "stone": 1290, "food": 2130, "gems": 0},
		"production": {"goldPerHour": 114, "woodPerHour": 114, "stonePerHour": 80, "foodPerHour": 87}
	}, {"id": "hud-preview", "name": "Comandante de prueba", "heraldry": {}}, "Mundo de laboratorio")
	hud.connect("destination_requested", _on_destination_requested)
	_status = Label.new()
	_status.position = Vector2(16, 116)
	_status.size = Vector2(320, 28)
	_status.add_theme_color_override("font_color", Color("#f0ddb0"))
	_status.add_theme_font_size_override("font_size", 12)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_status)
	_status.text = "Laboratorio de HUD · usa el botón «Más» para revisar los accesos."

func _on_destination_requested(destination_id: String) -> void:
	if is_instance_valid(_status):
		_status.text = "Acceso seleccionado: " + destination_id
