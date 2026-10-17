@tool
extends Control

## Scene-based HUD preview. Open village_hud_preview.tscn in the regular 2D editor.
## It uses the production HUD with local sample data and never contacts the API.

const HUD_SCENE := preload("res://features/village/ui/village_hud.tscn")

@export var preview_resolution := Vector2i(390, 844):
	set(value):
		preview_resolution = Vector2i(maxi(320, value.x), maxi(640, value.y))
		_apply_preview_resolution()

@export var show_chat_preview := true:
	set(value):
		show_chat_preview = value
		if is_inside_tree():
			_build_preview()

@export var sample_city_name := "Puerto de Roble":
	set(value):
		sample_city_name = value
		if is_instance_valid(_hud):
			_build_preview()

var _hud: Control
var _chat: Control

func _ready() -> void:
	_apply_preview_resolution()
	_build_preview()

func _apply_preview_resolution() -> void:
	var preview_size := Vector2(preview_resolution)
	custom_minimum_size = preview_size
	size = preview_size
	if is_instance_valid(_hud):
		_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		if _hud.has_method("layout_hud"):
			_hud.call_deferred("layout_hud")

func _build_preview() -> void:
	if not is_inside_tree():
		return
	for child in get_children():
		if child.name == "Chat · contenido de muestra":
			_chat = child as Control
			continue
		remove_child(child)
		child.queue_free()
	var backdrop := ColorRect.new()
	backdrop.name = "Fondo de previsualización"
	backdrop.color = Color("#324b35")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	_hud = HUD_SCENE.instantiate() as Control
	_hud.name = "HUD de producción"
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_hud)
	var now := Time.get_unix_time_from_system()
	var city := {
		"id": "hud-preview-city",
		"name": sample_city_name,
		"worldId": "Vista previa local",
		"resources": {"gold": 2450, "wood": 1860, "stone": 1290, "food": 2130, "gems": 18},
		"storage": {"maxGold": 8000, "maxWood": 8000, "maxStone": 7000, "maxFood": 9000},
		"production": {"goldPerHour": 114, "woodPerHour": 114, "stonePerHour": 80, "foodPerHour": 87}
	}
	var player := {"id": "hud-preview-player", "name": "Comandante de prueba", "heraldry": {}}
	var snapshot := {
		"city": {
			"buildQueues": [{"id": "preview-build", "buildingType": "QUARRY", "targetLevel": 3, "startedAt": Time.get_datetime_string_from_unix_time(int(now - 900.0)), "completesAt": Time.get_datetime_string_from_unix_time(int(now + 2700.0))}],
			"researchQueue": [{"id": "preview-research", "techId": "Masonry", "targetLevel": 2, "startedAt": Time.get_datetime_string_from_unix_time(int(now - 1500.0)), "completesAt": Time.get_datetime_string_from_unix_time(int(now + 3900.0))}],
			"trainingQueues": [{"id": "preview-training", "unitType": "WARRIOR", "count": 12, "startedAt": Time.get_datetime_string_from_unix_time(int(now - 300.0)), "completesAt": Time.get_datetime_string_from_unix_time(int(now + 1200.0))}]
		}
	}
	_hud.call("configure", city, player, "Vista previa", snapshot)
	_hud.call("set_active_view", "village")
	if is_instance_valid(_chat):
		move_child(_chat, get_child_count() - 1)
		_chat.visible = show_chat_preview
		if show_chat_preview:
			_build_chat_preview(_chat)


func _build_chat_preview(chat: Control) -> void:
	chat.call("configure", "preview-world", "preview-player", true)
	chat.call("set_alliance_permissions", "preview-alliance", true)
	chat.call("set_unread_counts", {"globalChat": 12, "allianceChat": 0, "privateChat": 1})
	chat.call("_select_channel", "ALLIANCE")
	chat.call("set_pins", {
		"allianceId": "preview-alliance",
		"canPin": true,
		"pins": [{"message": {
			"id": "preview-announcement",
			"senderName": "Consejo de Etheria",
			"message": "Mañana iniciamos la campaña contra los Señores de la Bruma. Reúnanse a las 20:00."
		}}]
	})
	chat.call("set_messages", {"messages": [
		{
			"id": "preview-message-1",
			"senderUserId": "preview-valeria",
			"senderName": "Valeria",
			"message": "Ya terminé la muralla al 16. ¿Alguien necesita refuerzos?",
			"createdAt": "2026-10-12T11:03:00Z",
			"reactions": [{"reaction": "👍", "count": 4}]
		},
		{
			"id": "preview-message-2",
			"senderUserId": "preview-thorgar",
			"senderName": "Thorgar",
			"message": "Necesito ayuda con los bárbaros del norte (K:132 X:445). Son nivel 25.",
			"createdAt": "2026-10-12T11:12:00Z",
			"reactions": [{"reaction": "⚔️", "count": 2}]
		},
		{
			"id": "preview-message-3",
			"senderUserId": "preview-lyrien",
			"senderName": "Lyrien",
			"message": "En camino, envío 2 marchas. Llegan en 3 minutos.",
			"createdAt": "2026-10-12T11:15:00Z",
			"reactions": [{"reaction": "🛡️", "count": 1}]
		},
		{
			"id": "preview-message-4",
			"senderUserId": "preview-darian",
			"senderName": "Darian",
			"message": "Excelente equipo. La alianza cada vez más fuerte.",
			"createdAt": "2026-10-12T11:28:00Z",
			"reactions": [{"reaction": "👍", "count": 3}]
		},
		{
			"id": "preview-message-5",
			"senderUserId": "preview-seraphine",
			"senderName": "Seraphine",
			"message": "Recordad completar las misiones del evento, dan muy buenas recompensas.",
			"createdAt": "2026-10-12T11:34:00Z",
			"reactions": [{"reaction": "❤️", "count": 1}]
		}
	], "hasMore": false, "allianceId": "preview-alliance"})
	chat.call("open_drawer")
