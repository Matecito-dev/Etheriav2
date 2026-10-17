@tool
extends PanelContainer

signal reaction_requested(message_id: String, reaction: String)
signal pin_requested(message_id: String, pin: bool)
signal report_requested(message_id: String, reason: String)
signal block_requested(user_id: String)
signal coordinate_focus_requested(world_id: String, x: float, y: float)
signal shared_report_requested(grant_id: String)

const CINZEL_FONT := preload("res://assets/ui/etheria/fonts/cinzel/Cinzel-Regular.ttf")

@onready var _emblem: TextureRect = %Heraldry
@onready var _sender: Label = %Sender
@onready var _time: Label = %Time
@onready var _body: Label = %Body
@onready var _activity: Label = %ActivityType
@onready var _reference: Button = %SharedReference
@onready var _actions: HBoxContainer = %Actions
@onready var _pin: Button = %PinMessage
@onready var _moderation: MenuButton = %Moderation

var _message_id := ""
var _sender_id := ""
var _reference_data: Dictionary = {}
var _world_id := ""

func configure(message: Dictionary, current_user_id: String, channel: String, can_pin: bool, emblem: Texture2D, panel_style: StyleBox, world_id: String = "") -> void:
	_message_id = str(message.get("id", ""))
	_sender_id = str(message.get("senderUserId", ""))
	_world_id = world_id
	var kind := str(message.get("messageKind", "TEXT"))
	add_theme_stylebox_override("panel", panel_style)
	_emblem.texture = emblem
	_sender.text = str(message.get("senderName", "Comandante"))
	_sender.add_theme_color_override("font_color", Color("#a8d5b2") if kind == "SYSTEM" else Color("#efd28b"))
	_sender.add_theme_font_override("font", CINZEL_FONT)
	_time.text = _time_label(str(message.get("createdAt", "")))
	_body.text = str(message.get("message", ""))
	_activity.visible = kind == "SYSTEM"
	_reference_data = message.get("sharedReference", {}) if message.get("sharedReference", {}) is Dictionary else {}
	_reference.visible = kind in ["COORDINATE", "REPORT"]
	_reference.text = "⌖ Ver en el mapa" if kind == "COORDINATE" else "Abrir informe compartido"
	_reference.pressed.connect(_open_reference.bind(kind))
	_pin.visible = channel == "ALLIANCE" and can_pin and kind != "SYSTEM"
	_pin.text = "Quitar fijado" if bool(message.get("pinned", false)) else "Fijar"
	_pin.pressed.connect(pin_requested.emit.bind(_message_id, not bool(message.get("pinned", false))))
	var reaction_values: Array = message.get("reactions", []) if message.get("reactions", []) is Array else []
	var reaction_names: Array[String] = ["👍", "❤️", "⚔️", "🛡️"]
	for index in range(reaction_names.size()):
		var reaction: String = reaction_names[index]
		var button := _actions.get_child(index) as Button
		var reaction_data: Dictionary = {}
		for entry in reaction_values:
			if entry is Dictionary and str(entry.get("reaction", "")) == reaction:
				reaction_data = entry
				break
		button.text = reaction + (" %d" % int(reaction_data.get("count", 0)) if int(reaction_data.get("count", 0)) > 0 else "")
		button.pressed.connect(reaction_requested.emit.bind(_message_id, reaction))
	_pin.get_parent().move_child(_pin, _actions.get_child_count() - 2)
	var menu := _moderation.get_popup()
	menu.clear()
	menu.add_item("Bloquear jugador", 1)
	menu.add_separator()
	menu.add_item("Denunciar spam", 2)
	menu.add_item("Denunciar acoso", 3)
	menu.add_item("Denunciar odio", 4)
	menu.add_item("Denunciar exploit", 5)
	menu.add_item("Otra denuncia", 6)
	menu.id_pressed.connect(_on_moderation_action)
	_moderation.visible = _sender_id != current_user_id and kind != "SYSTEM"

func _open_reference(kind: String) -> void:
	if kind == "COORDINATE":
		coordinate_focus_requested.emit(str(_reference_data.get("worldId", _world_id)), float(_reference_data.get("x", 0.0)), float(_reference_data.get("y", 0.0)))
	elif kind == "REPORT":
		shared_report_requested.emit(str(_reference_data.get("grantId", "")))

func _on_moderation_action(item_id: int) -> void:
	if item_id == 1:
		block_requested.emit(_sender_id)
	else:
		var reasons := {2: "SPAM", 3: "HARASSMENT", 4: "HATE", 5: "EXPLOIT", 6: "OTHER"}
		report_requested.emit(_message_id, str(reasons.get(item_id, "OTHER")))

func _time_label(value: String) -> String:
	if value.is_empty():
		return ""
	var parsed := Time.get_datetime_dict_from_datetime_string(value, true)
	return "%02d:%02d" % [int(parsed.get("hour", 0)), int(parsed.get("minute", 0))]
