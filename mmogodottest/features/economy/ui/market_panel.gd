extends PanelContainer

signal closed
signal create_offer_requested(payload: Dictionary)
signal accept_offer_requested(offer_id: String)
signal send_caravan_requested(payload: Dictionary)

const RESOURCE_NAMES := {"gold": "Oro", "wood": "Madera", "stone": "Piedra", "food": "Alimento"}
const TRADE_RESOURCES := ["gold", "wood", "stone", "food", "gems"]
const TRADE_RESOURCE_NAMES := {"gold": "Oro", "wood": "Madera", "stone": "Piedra", "food": "Alimento", "gems": "Gemas"}

var _city_id := ""
var _clock_offset_seconds := 0.0
var _offers: Array = []
var _cities: Array = []
var _movements: Array = []
var _balances: Dictionary = {}
var _offers_list: VBoxContainer
var _movements_list: VBoxContainer
var _status: Label
var _caravan_status: Label
var _city_picker: OptionButton
var _caravan_amounts: Dictionary = {}
var _give_resource: OptionButton
var _give_amount: SpinBox
var _want_resource: OptionButton
var _want_amount: SpinBox

func configure(snapshot: Dictionary, clock_offset_seconds: float) -> void:
	_clock_offset_seconds = clock_offset_seconds
	var city: Dictionary = snapshot.get("city", {}) if snapshot.get("city", {}) is Dictionary else {}
	_city_id = str(city.get("id", ""))
	var resources: Dictionary = city.get("resources", {}) if city.get("resources", {}) is Dictionary else {}
	_balances = resources.duplicate(true)
	for resource in TRADE_RESOURCES:
		if not _balances.has(resource):
			_balances[resource] = city.get(resource, 0)
	_build_ui()

func set_cities(data: Dictionary) -> void:
	var entries: Variant = data.get("cities", [])
	_cities = entries if entries is Array else []
	_render_city_picker()

func set_movements(data: Dictionary) -> void:
	var entries: Variant = data.get("movements", [])
	_movements = entries if entries is Array else []
	_render_movements()

func set_offers(data: Dictionary) -> void:
	var entries: Variant = data.get("offers", [])
	_offers = entries if entries is Array else []
	_render_offers()
	if is_instance_valid(_status):
		_status.text = "%d ofertas abiertas en este mundo." % _offers.size()
		_status.add_theme_color_override("font_color", Color("#aeb6a9"))

func set_error(message: String) -> void:
	if is_instance_valid(_status):
		_status.text = message
		_status.add_theme_color_override("font_color", Color("#ff9d82"))

func _build_ui() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.055, 0.05, 0.97)
	style.border_color = Color("#a98239")
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	add_theme_stylebox_override("panel", style)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	var heading := HBoxContainer.new()
	root.add_child(heading)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(32, 32)
	icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var icon_path := "res://assets/ui/etheria/icons/game-icons/delapouite/shop.svg"
	if ResourceLoader.exists(icon_path): icon.texture = load(icon_path) as Texture2D
	heading.add_child(icon)
	var title := Label.new()
	title.text = "MERCADO DEL MUNDO"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("#f0d390"))
	title.add_theme_font_size_override("font_size", 18)
	heading.add_child(title)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(func() -> void: closed.emit())
	heading.add_child(close)
	var body_scroll := ScrollContainer.new()
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(body_scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 7)
	body_scroll.add_child(body)
	_status = Label.new()
	_status.text = "Cargando ofertas del mundo…"
	_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	body.add_child(_status)
	var offer_title := Label.new()
	offer_title.text = "CREAR OFERTA"
	offer_title.add_theme_color_override("font_color", Color("#d3b464"))
	body.add_child(offer_title)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 5)
	body.add_child(form)
	var give_row := _trade_row(form, "Ofrezco")
	_give_resource = give_row["resource"]
	_give_amount = give_row["amount"]
	var want_row := _trade_row(form, "Quiero")
	_want_resource = want_row["resource"]
	_want_amount = want_row["amount"]
	var create := Button.new()
	create.text = "Publicar oferta"
	create.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create.pressed.connect(_submit_offer)
	body.add_child(create)
	var fee_note := Label.new()
	fee_note.text = "La comisión, los requisitos y la entrega los valida el servidor."
	fee_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fee_note.add_theme_color_override("font_color", Color("#aeb6a9"))
	body.add_child(fee_note)
	var offers_title := Label.new()
	offers_title.text = "OFERTAS ABIERTAS"
	offers_title.add_theme_color_override("font_color", Color("#d3b464"))
	body.add_child(offers_title)
	_offers_list = VBoxContainer.new()
	_offers_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offers_list.add_theme_constant_override("separation", 4)
	body.add_child(_offers_list)
	_add_caravan_form(body)
	var movements_title := Label.new()
	movements_title.text = "CARAVANAS EN CAMINO"
	movements_title.add_theme_color_override("font_color", Color("#d3b464"))
	body.add_child(movements_title)
	_movements_list = VBoxContainer.new()
	_movements_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_movements_list.add_theme_constant_override("separation", 4)
	body.add_child(_movements_list)
	_render_offers()
	_render_city_picker()
	_render_movements()

func _add_caravan_form(parent: VBoxContainer) -> void:
	var title := Label.new()
	title.text = "ENVIAR CARAVANA"
	title.add_theme_color_override("font_color", Color("#d3b464"))
	parent.add_child(title)
	_city_picker = OptionButton.new()
	_city_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(_city_picker)
	_caravan_amounts.clear()
	for resource in TRADE_RESOURCES:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		parent.add_child(row)
		var label := _new_label(str(TRADE_RESOURCE_NAMES[resource]), row)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var amount := SpinBox.new()
		amount.min_value = 0
		amount.max_value = maxf(0.0, float(_balances.get(resource, 0)))
		amount.step = 1
		amount.value = 0
		amount.custom_minimum_size.x = 120
		row.add_child(amount)
		_caravan_amounts[resource] = amount
	_caravan_status = Label.new()
	_caravan_status.text = "Las ciudades y recursos se validan en el servidor."
	_caravan_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caravan_status.add_theme_color_override("font_color", Color("#aeb6a9"))
	parent.add_child(_caravan_status)
	var send_button := Button.new()
	send_button.text = "Enviar recursos"
	send_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	send_button.pressed.connect(_submit_caravan)
	parent.add_child(send_button)

func _render_city_picker() -> void:
	if not is_instance_valid(_city_picker): return
	_city_picker.clear()
	var count := 0
	for city_variant in _cities:
		if not city_variant is Dictionary: continue
		var city: Dictionary = city_variant
		var id := str(city.get("id", ""))
		if id.is_empty() or id == _city_id: continue
		_city_picker.add_item(str(city.get("name", "Ciudad")))
		_city_picker.set_item_metadata(_city_picker.item_count - 1, id)
		count += 1
	_city_picker.disabled = count == 0
	if count == 0:
		_city_picker.add_item("No hay otras ciudades en este mundo")
		if is_instance_valid(_caravan_status):
			_caravan_status.text = "No hay destinos disponibles en este mundo."
			_caravan_status.add_theme_color_override("font_color", Color("#aeb6a9"))

func _render_movements() -> void:
	if not is_instance_valid(_movements_list): return
	for child in _movements_list.get_children(): child.queue_free()
	var count := 0
	for movement_variant in _movements:
		if not movement_variant is Dictionary: continue
		var movement: Dictionary = movement_variant
		if str(movement.get("type", "")) != "TRADE": continue
		var from: Dictionary = movement.get("from", {}) if movement.get("from", {}) is Dictionary else {}
		var to: Dictionary = movement.get("to", {}) if movement.get("to", {}) is Dictionary else {}
		var row := Label.new()
		row.text = "%s → %s · %s" % [str(from.get("name", "Origen")), str(to.get("name", "Destino")), _movement_eta(movement)]
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_theme_color_override("font_color", Color("#e9e1cf"))
		_movements_list.add_child(row)
		count += 1
	if count == 0:
		var empty := Label.new()
		empty.text = "No hay caravanas activas en este mundo."
		empty.add_theme_color_override("font_color", Color("#aeb6a9"))
		_movements_list.add_child(empty)

func _movement_eta(movement: Dictionary) -> String:
	if str(movement.get("status", "")) == "RETURNING": return "entregada · caravana de regreso"
	var arrival := str(movement.get("arrivesAt", ""))
	if arrival.is_empty(): return "en tránsito"
	var target := float(Time.get_unix_time_from_datetime_string(arrival))
	var now := float(Time.get_unix_time_from_system()) + _clock_offset_seconds
	var seconds := maxi(0, roundi(target - now))
	if seconds >= 3600: return "llega en %dh %02dm" % [seconds / 3600, (seconds % 3600) / 60]
	return "llega en %dm" % maxi(1, seconds / 60)

func _submit_caravan() -> void:
	if not is_instance_valid(_city_picker) or _city_picker.disabled:
		set_caravan_error("No hay una ciudad destino disponible.")
		return
	var recipient_id := str(_city_picker.get_item_metadata(_city_picker.selected))
	var resources := {}
	var total := 0
	for resource in TRADE_RESOURCES:
		var amount_control: SpinBox = _caravan_amounts.get(resource)
		var amount := int(amount_control.value) if is_instance_valid(amount_control) else 0
		resources[resource] = amount
		total += amount
	if recipient_id.is_empty() or total < 1:
		set_caravan_error("Elige una ciudad y al menos un recurso para enviar.")
		return
	send_caravan_requested.emit({"recipientCityId": recipient_id, "resources": resources})

func set_caravan_error(message: String) -> void:
	if not is_instance_valid(_caravan_status): return
	_caravan_status.text = message
	_caravan_status.add_theme_color_override("font_color", Color("#ff9d82"))

func _resource_picker(parent: Control) -> OptionButton:
	var picker := OptionButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for resource in RESOURCE_NAMES:
		picker.add_item(RESOURCE_NAMES[resource])
		picker.set_item_metadata(picker.item_count - 1, resource)
	parent.add_child(picker)
	return picker

func _amount_picker(parent: Control) -> SpinBox:
	var amount := SpinBox.new()
	amount.min_value = 1
	amount.max_value = 999999999
	amount.step = 1
	amount.value = 100
	amount.custom_minimum_size.x = 130
	parent.add_child(amount)
	return amount

func _trade_row(parent: VBoxContainer, title: String) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	parent.add_child(row)
	var label := _new_label(title, row)
	label.custom_minimum_size.x = 64
	var picker := _resource_picker(row)
	var amount := _amount_picker(row)
	return {"resource": picker, "amount": amount}

func _submit_offer() -> void:
	var give_resource := str(_give_resource.get_item_metadata(_give_resource.selected))
	var want_resource := str(_want_resource.get_item_metadata(_want_resource.selected))
	if give_resource == want_resource:
		set_error("El recurso ofrecido y el solicitado deben ser distintos.")
		return
	create_offer_requested.emit({
		"cityId": _city_id,
		"giveResource": give_resource,
		"giveAmount": int(_give_amount.value),
		"wantResource": want_resource,
		"wantAmount": int(_want_amount.value),
	})

func _render_offers() -> void:
	if not is_instance_valid(_offers_list): return
	for child in _offers_list.get_children(): child.queue_free()
	var visible_count := 0
	for offer_variant in _offers:
		if not offer_variant is Dictionary: continue
		var offer: Dictionary = offer_variant
		if str(offer.get("status", "OPEN")) != "OPEN": continue
		var row := HBoxContainer.new()
		_offers_list.add_child(row)
		var label := Label.new()
		label.text = "%s ofrece %s %s · pide %s %s · vence %s" % [
			str(offer.get("creatorCityId", "Ciudad")).left(8),
			_format_number(offer.get("giveAmount", 0)),
		str(RESOURCE_NAMES.get(str(offer.get("giveResource", "")), str(offer.get("giveResource", "")))),
			_format_number(offer.get("wantAmount", 0)),
		str(RESOURCE_NAMES.get(str(offer.get("wantResource", "")), str(offer.get("wantResource", "")))),
		_format_expiration(str(offer.get("expiresAt", ""))),
		]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_color_override("font_color", Color("#e9e1cf"))
		row.add_child(label)
		var accept := Button.new()
		accept.text = "Aceptar"
		accept.disabled = str(offer.get("creatorCityId", "")) == _city_id
		accept.pressed.connect(_emit_accept.bind(str(offer.get("id", ""))))
		row.add_child(accept)
		visible_count += 1
	if visible_count == 0:
		var empty := Label.new()
		empty.text = "No hay ofertas abiertas ahora."
		empty.add_theme_color_override("font_color", Color("#aeb6a9"))
		_offers_list.add_child(empty)

func _emit_accept(offer_id: String) -> void:
	accept_offer_requested.emit(offer_id)

func _new_label(text_value: String, parent: Control) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_color_override("font_color", Color("#d9d0bc"))
	parent.add_child(label)
	return label

func _format_number(value: Variant) -> String:
	return String.num_int64(int(value)) if value is int or value is float else str(value)

func _format_expiration(timestamp: String) -> String:
	if timestamp.is_empty(): return "—"
	var seconds := maxi(0, roundi(float(Time.get_unix_time_from_datetime_string(timestamp)) - (float(Time.get_unix_time_from_system()) + _clock_offset_seconds)))
	if seconds < 3600: return "%d min" % (seconds / 60)
	return "%d h" % (seconds / 3600)
