@tool
extends VBoxContainer

const ROOT_SCRIPT := preload("res://addons/etheria_world_designer/world_map_authoring_root.gd")
const DRAFT_STORE := preload("res://addons/etheria_world_designer/world_map_draft_store.gd")
const PRESETS := ["CLASSIC", "HIGHLANDS", "GREAT_PLAINS", "FROZEN_NORTH", "DRYLANDS", "BROKEN_KINGDOMS", "ANCIENT_WORLD"]
const TOOLS := ["select", "terrain_raise", "terrain_lower", "terrain_smooth", "terrain_flatten", "terrain_restore", "biome", "river", "lake", "road", "region", "poi", "decoration", "prefab", "eraser"]
const TOOL_LABELS := ["Seleccionar / mover", "Elevar terreno", "Hundir terreno", "Suavizar terreno", "Aplanar", "Restaurar altura", "Pintar bioma", "Pintar río", "Pintar lago", "Editar camino", "Pintar región", "Colocar POI", "Colocar decoración", "Colocar prefab", "Borrar objeto"]

var _plugin: EditorPlugin
var _root: WorldMapAuthoringRoot
var _api_url: LineEdit
var _admin_secret: LineEdit
var _world_picker: OptionButton
var _seed: SpinBox
var _preset: OptionButton
var _tool: OptionButton
var _radius: SpinBox
var _strength: SpinBox
var _biome: OptionButton
var _poi_type: OptionButton
var _decoration: OptionButton
var _road_kind: OptionButton
var _strategic_road: CheckBox
var _snap_enabled: CheckBox
var _snap_cells: SpinBox
var _region_id: SpinBox
var _region_name: LineEdit
var _prefab_name: LineEdit
var _prefab_picker: OptionButton
var _ambient: SpinBox
var _day_hour: HSlider
var _f5_preview: CheckBox
var _status: RichTextLabel
var _inspector: VBoxContainer
var _inspect_x: SpinBox
var _inspect_y: SpinBox
var _inspect_scale: SpinBox
var _inspect_rotation: SpinBox
var _save_timer: Timer
var _requests: Dictionary = {}
var _load_generation := 0
var _pending_world: Dictionary = {}
var _layer_data: Dictionary = {}
var _local_draft: Dictionary = {}

func configure(plugin: EditorPlugin) -> void:
	_plugin = plugin
	_build_ui()

func _build_ui() -> void:
	if get_child_count() > 0: return
	var title := Label.new(); title.text = "ETHERIA · WORLD DESIGNER"; title.add_theme_font_size_override("font_size", 16); add_child(title)
	var tip := Label.new(); tip.text = "Autoría local del World Map V3. El juego sigue leyendo el mundo activo."; tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; add_child(tip)
	var open_button := Button.new(); open_button.text = "Abrir viewport 3D del World Map"; open_button.pressed.connect(func(): _plugin.call("open_authoring_scene")); add_child(open_button)
	_add_separator()
	_api_url = _line_edit(str(ProjectSettings.get_setting("etheria/api_base_url", "http://127.0.0.1:4000")), "API base URL"); add_child(_api_url)
	var admin_secret := OS.get_environment("ETHERIA_ADMIN_SECRET")
	if admin_secret.is_empty(): admin_secret = DRAFT_STORE.load_admin_secret()
	_admin_secret = _line_edit(admin_secret, "X-Admin-Secret (local)"); _admin_secret.secret = true
	var secret_row := HBoxContainer.new(); add_child(secret_row)
	_admin_secret.size_flags_horizontal = Control.SIZE_EXPAND_FILL; secret_row.add_child(_admin_secret)
	var save_secret := Button.new(); save_secret.text = "Guardar clave"; save_secret.tooltip_text = "Guardar la clave del administrador solo en user:// de esta PC."; save_secret.pressed.connect(_save_admin_secret); secret_row.add_child(save_secret)
	var worlds_row := HBoxContainer.new(); add_child(worlds_row)
	_world_picker = OptionButton.new(); _world_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL; worlds_row.add_child(_world_picker)
	var refresh_worlds := Button.new(); refresh_worlds.text = "↻"; refresh_worlds.tooltip_text = "Cargar mundos desde la API"; refresh_worlds.pressed.connect(_load_worlds); worlds_row.add_child(refresh_worlds)
	var load_world := Button.new(); load_world.text = "Cargar mundo"; load_world.pressed.connect(_load_selected_world); add_child(load_world)
	_add_separator()
	var generator_title := Label.new(); generator_title.text = "GENERADOR WORLD TERRAIN V3"; add_child(generator_title)
	var generator_row := HBoxContainer.new(); add_child(generator_row)
	_seed = SpinBox.new(); _seed.min_value = 0; _seed.max_value = 4_294_967_295.0; _seed.step = 1; _seed.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _seed.prefix = "Seed "; generator_row.add_child(_seed)
	_preset = OptionButton.new()
	for item in PRESETS: _preset.add_item(item)
	generator_row.add_child(_preset)
	var preview := Button.new(); preview.text = "Generar preview"; preview.pressed.connect(_request_preview); add_child(preview)
	_add_separator()
	var tool_title := Label.new(); tool_title.text = "HERRAMIENTAS"; add_child(tool_title)
	_tool = OptionButton.new()
	for index in range(TOOLS.size()): _tool.add_item(TOOL_LABELS[index], index)
	_tool.item_selected.connect(_tool_changed); add_child(_tool)
	var brush_row := HBoxContainer.new(); add_child(brush_row)
	_radius = SpinBox.new(); _radius.min_value = 1; _radius.max_value = 80; _radius.value = 5; _radius.prefix = "Radio "; brush_row.add_child(_radius)
	_strength = SpinBox.new(); _strength.min_value = 0.1; _strength.max_value = 20; _strength.step = 0.5; _strength.value = 2; _strength.prefix = "Fuerza "; brush_row.add_child(_strength)
	_biome = OptionButton.new()
	for code in ["Pradera", "Bosque", "Montaña", "Agua", "Camino", "Costa", "Desierto", "Pantano", "Tundra", "Colinas", "Selva", "Sabana", "Taiga"]: _biome.add_item(code)
	add_child(_biome)
	_poi_type = OptionButton.new()
	for code in ["RUINS", "MOUNTAIN_PASS", "RIVER_CROSSING", "FERTILE_VALLEY", "NATURAL_HARBOR", "RESOURCE_DEPOSIT"]: _poi_type.add_item(code)
	add_child(_poi_type)
	_decoration = OptionButton.new()
	for code in ["pine", "broadleaf", "rock", "bush", "grass"]: _decoration.add_item(code)
	add_child(_decoration)
	var road_row := HBoxContainer.new(); add_child(road_row)
	_road_kind = OptionButton.new(); _road_kind.add_item("SENDERO", 0); _road_kind.add_item("CAMINO REAL", 1); road_row.add_child(_road_kind)
	_strategic_road = CheckBox.new(); _strategic_road.text = "Ruta estratégica"; _strategic_road.tooltip_text = "Cambia reglas de movimiento. Desactivado crea una ruta solo visual."; road_row.add_child(_strategic_road)
	var snap_row := HBoxContainer.new(); add_child(snap_row)
	_snap_enabled = CheckBox.new(); _snap_enabled.text = "Ajustar a cuadrícula"; _snap_enabled.button_pressed = true; _snap_enabled.toggled.connect(_apply_snap); snap_row.add_child(_snap_enabled)
	_snap_cells = SpinBox.new(); _snap_cells.min_value = 1; _snap_cells.max_value = 64; _snap_cells.value = 1; _snap_cells.prefix = "Cada celdas "; _snap_cells.value_changed.connect(func(_v: float): _apply_snap(_snap_enabled.button_pressed)); snap_row.add_child(_snap_cells)
	var road_hint := Label.new(); road_hint.text = "Camino: clic para añadir puntos · Enter o Esc termina el trazo"; road_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; add_child(road_hint)
	var region_row := HBoxContainer.new(); add_child(region_row)
	_region_id = SpinBox.new(); _region_id.min_value = 0; _region_id.max_value = 254; _region_id.value = 1; _region_id.prefix = "Región ID "; region_row.add_child(_region_id)
	_region_name = _line_edit("Nueva región", "Nombre de región"); region_row.add_child(_region_name)
	var undo_row := HBoxContainer.new(); add_child(undo_row)
	var undo_button := Button.new(); undo_button.text = "Deshacer"; undo_button.pressed.connect(func(): _plugin.get_undo_redo().undo()); undo_row.add_child(undo_button)
	var redo_button := Button.new(); redo_button.text = "Rehacer"; redo_button.pressed.connect(func(): _plugin.get_undo_redo().redo()); undo_row.add_child(redo_button)
	var delete_button := Button.new(); delete_button.text = "Borrar seleccionado"; delete_button.pressed.connect(_delete_selected); undo_row.add_child(delete_button)
	_add_separator()
	var prefab_title := Label.new(); prefab_title.text = "PREFABS LOCALES · RUTAS Y DECORACIÓN"; add_child(prefab_title)
	_prefab_name = _line_edit("", "Nombre del prefab"); add_child(_prefab_name)
	var prefab_save := Button.new(); prefab_save.text = "Guardar selección como prefab"; prefab_save.pressed.connect(_save_prefab); add_child(prefab_save)
	var prefab_row := HBoxContainer.new(); add_child(prefab_row)
	_prefab_picker = OptionButton.new(); _prefab_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL; prefab_row.add_child(_prefab_picker)
	var prefab_refresh := Button.new(); prefab_refresh.text = "↻"; prefab_refresh.pressed.connect(_reload_prefabs); prefab_row.add_child(prefab_refresh)
	var prefab_place := Button.new(); prefab_place.text = "Elegir prefab y colocar"; prefab_place.pressed.connect(_place_prefab); add_child(prefab_place)
	_add_separator()
	var layers_title := Label.new(); layers_title.text = "CAPAS"; add_child(layers_title)
	for layer in ["terrain", "water", "roads", "movements", "regions", "pois", "decorations", "cities", "camps"]:
		var check := CheckBox.new(); check.text = layer.capitalize(); check.button_pressed = true; check.toggled.connect(func(value: bool): _set_layer(layer, value)); add_child(check)
	_add_separator()
	var lighting_title := Label.new(); lighting_title.text = "PRESENTACIÓN"; add_child(lighting_title)
	_day_hour = HSlider.new(); _day_hour.min_value = 0; _day_hour.max_value = 24; _day_hour.step = 0.25; _day_hour.value = 12; _day_hour.tooltip_text = "Hora visual del preview"; _day_hour.value_changed.connect(_apply_lighting); add_child(_day_hour)
	_ambient = SpinBox.new(); _ambient.min_value = 0.1; _ambient.max_value = 3; _ambient.step = 0.1; _ambient.value = 1.2; _ambient.prefix = "Luz ambiente "; _ambient.value_changed.connect(func(_v: float): _apply_lighting(_day_hour.value)); add_child(_ambient)
	_add_separator()
	var inspector_title := Label.new(); inspector_title.text = "INSPECTOR DEL OBJETO"; add_child(inspector_title)
	_inspector = VBoxContainer.new(); add_child(_inspector)
	_inspect_x = SpinBox.new(); _inspect_x.min_value = -100000; _inspect_x.max_value = 100000; _inspect_x.step = 10; _inspect_x.prefix = "X "; _inspector.add_child(_inspect_x)
	_inspect_y = SpinBox.new(); _inspect_y.min_value = -100000; _inspect_y.max_value = 100000; _inspect_y.step = 10; _inspect_y.prefix = "Y "; _inspector.add_child(_inspect_y)
	_inspect_scale = SpinBox.new(); _inspect_scale.min_value = 0.1; _inspect_scale.max_value = 10; _inspect_scale.step = 0.1; _inspect_scale.value = 1; _inspect_scale.prefix = "Escala "; _inspector.add_child(_inspect_scale)
	_inspect_rotation = SpinBox.new(); _inspect_rotation.min_value = -360; _inspect_rotation.max_value = 360; _inspect_rotation.step = 5; _inspect_rotation.prefix = "Rotación ° "; _inspector.add_child(_inspect_rotation)
	var transform_button := Button.new(); transform_button.text = "Aplicar transformación"; transform_button.pressed.connect(_apply_inspector); _inspector.add_child(transform_button)
	var refresh_inspector := Button.new(); refresh_inspector.text = "Leer selección"; refresh_inspector.pressed.connect(_refresh_inspector); _inspector.add_child(refresh_inspector)
	var rebase_button := Button.new(); rebase_button.text = "Rebasar borrador en mundo cargado"; rebase_button.tooltip_text = "Actualiza la huella base local; después valida y aplica."; rebase_button.pressed.connect(_rebase_draft); add_child(rebase_button)
	_add_separator()
	var actions_title := Label.new(); actions_title.text = "BORRADOR Y MUNDO ACTIVO"; add_child(actions_title)
	_f5_preview = CheckBox.new(); _f5_preview.text = "Usar borrador local al ejecutar F5 (solo debug)"; _f5_preview.toggled.connect(_toggle_f5); add_child(_f5_preview)
	var save_button := Button.new(); save_button.text = "Guardar borrador en esta PC"; save_button.pressed.connect(_save_local); add_child(save_button)
	var validate_button := Button.new(); validate_button.text = "Validar contra el servidor"; validate_button.pressed.connect(_validate); add_child(validate_button)
	var apply_button := Button.new(); apply_button.text = "Aplicar al mundo activo"; apply_button.pressed.connect(_apply_world); add_child(apply_button)
	var restore_button := Button.new(); restore_button.text = "Recuperar última copia técnica"; restore_button.pressed.connect(_restore_backup); add_child(restore_button)
	_status = RichTextLabel.new(); _status.fit_content = true; _status.scroll_active = true; _status.custom_minimum_size.y = 110; add_child(_status)
	_save_timer = Timer.new(); _save_timer.one_shot = true; _save_timer.wait_time = 0.75; _save_timer.timeout.connect(_save_local); add_child(_save_timer)
	_load_worlds()

func _line_edit(value: String, placeholder: String) -> LineEdit:
	var input := LineEdit.new(); input.text = value; input.placeholder_text = placeholder; return input

func _add_separator() -> void:
	var line := HSeparator.new(); add_child(line)

func set_active_root(root: Node) -> void:
	_root = root as WorldMapAuthoringRoot
	if not is_instance_valid(_root): return
	if not _root.document_changed.is_connected(_on_document_changed): _root.document_changed.connect(_on_document_changed)
	if not _root.editor_status.is_connected(_show_status): _root.editor_status.connect(_show_status)
	var camera := EditorInterface.get_editor_viewport_3d(0).get_camera_3d()
	_root.bind_editor_camera(camera)
	_root.set_snap(_snap_enabled.button_pressed, int(_snap_cells.value))
	_reload_prefabs()
	_f5_preview.button_pressed = DRAFT_STORE.is_f5_enabled(_root.world_id)
	_sync_controls()
	if _root.world_id.is_empty() and _world_picker.item_count > 0:
		call_deferred("_load_selected_world")

func _secret_headers(json_body: bool = false) -> PackedStringArray:
	var headers := PackedStringArray(["X-Admin-Secret: " + _admin_secret_value()])
	if json_body: headers.append("Content-Type: application/json")
	return headers

func _admin_secret_value() -> String:
	var value := _admin_secret.text.strip_edges() if is_instance_valid(_admin_secret) else ""
	if value.is_empty(): value = OS.get_environment("ETHERIA_ADMIN_SECRET").strip_edges()
	if value.is_empty(): value = DRAFT_STORE.load_admin_secret()
	if value.is_empty() and is_instance_valid(_admin_secret):
		_admin_secret.text = ""
	elif is_instance_valid(_admin_secret):
		_admin_secret.text = value
	return value

func _save_admin_secret() -> void:
	var secret := _admin_secret.text.strip_edges()
	if secret.is_empty(): _show_status("Ingresa primero la clave administrativa.", true); return
	var error := DRAFT_STORE.save_admin_secret(secret)
	_show_status("Clave guardada en el perfil local de Godot." if error == OK else "No se pudo guardar la clave local: %s" % error_string(error), error != OK)

func _request(task: String, path: String, method: int = HTTPClient.METHOD_GET, body: String = "", admin: bool = true) -> void:
	if task.begins_with("preview:"):
		for request_id in _requests.keys():
			var previous: HTTPRequest = _requests[request_id]
			if is_instance_valid(previous) and str(previous.get_meta("task", "")).begins_with("preview:"):
				previous.cancel_request(); previous.queue_free(); _requests.erase(request_id)
	if admin and _admin_secret_value().is_empty():
		_show_status("Configura ETHERIA_ADMIN_SECRET en el entorno antes de usar rutas administrativas.", true); return
	var http := HTTPRequest.new(); http.timeout = 180.0; http.body_size_limit = 32 * 1024 * 1024; http.accept_gzip = true
	add_child(http)
	http.set_meta("task", task); http.set_meta("generation", _load_generation)
	_requests[http.get_instance_id()] = http
	http.request_completed.connect(_on_http_completed.bind(http))
	var headers := _secret_headers(method != HTTPClient.METHOD_GET) if admin else PackedStringArray()
	var error := http.request(_api_url.text.trim_suffix("/") + path, headers, method, body)
	if error != OK:
		_requests.erase(http.get_instance_id()); http.queue_free(); _show_status("No se pudo iniciar la solicitud HTTP: %s" % error_string(error), true)

func _load_worlds() -> void:
	_request("worlds", "/world/admin/authoring/worlds", HTTPClient.METHOD_GET, "", true)

func _load_selected_world() -> void:
	var selected := _world_picker.get_selected_id()
	if selected < 0: _show_status("Selecciona un mundo primero.", true); return
	var world_id := str(_world_picker.get_item_metadata(selected))
	if world_id.is_empty(): _show_status("El mundo seleccionado no tiene ID.", true); return
	_load_generation += 1
	for request_id in _requests.keys():
		var http: HTTPRequest = _requests[request_id]
		if is_instance_valid(http) and int(http.get_meta("generation", -1)) != _load_generation:
			http.cancel_request(); http.queue_free(); _requests.erase(request_id)
	_pending_world = {"id": world_id, "parts": {}}
	_local_draft = DRAFT_STORE.load_draft(world_id)
	_request("snapshot", "/world/admin/authoring/%s" % world_id.uri_encode())
	_request("roads", "/world/roads?worldId=%s" % world_id.uri_encode(), HTTPClient.METHOD_GET, "", false)
	_request("regions", "/world/regions?worldId=%s" % world_id.uri_encode(), HTTPClient.METHOD_GET, "", false)
	_request("region_map", "/world/region-map?worldId=%s" % world_id.uri_encode(), HTTPClient.METHOD_GET, "", false)
	_request("points", "/world/points-of-interest?worldId=%s" % world_id.uri_encode(), HTTPClient.METHOD_GET, "", false)
	_show_status("Cargando configuración, EWM3 y capas…", false)

func _on_http_completed(result: int, status_code: int, _headers: PackedStringArray, body: PackedByteArray, http: HTTPRequest) -> void:
	var id := http.get_instance_id()
	_requests.erase(id)
	var task := str(http.get_meta("task", "")); var generation := int(http.get_meta("generation", -1)); http.queue_free()
	if generation != _load_generation and task != "worlds": return
	if result != HTTPRequest.RESULT_SUCCESS or status_code < 200 or status_code >= 300:
		var message := body.get_string_from_utf8()
		_show_status("%s falló (HTTP %d): %s" % [task, status_code, message.left(300)], true); return
	if task == "worlds":
		var parsed_worlds: Variant = JSON.parse_string(body.get_string_from_utf8())
		_world_picker.clear()
		var first_active := -1
		if parsed_worlds is Dictionary:
			for world in parsed_worlds.get("worlds", []):
				_world_picker.add_item("%s · %s" % [world.get("name", world.get("slug", "World")), world.get("status", "")])
				_world_picker.set_item_metadata(_world_picker.item_count - 1, world.get("id", ""))
				if first_active < 0 and str(world.get("status", "")).to_upper() == "ACTIVE": first_active = _world_picker.item_count - 1
		if _world_picker.item_count > 0:
			_world_picker.select(first_active if first_active >= 0 else 0)
			if is_instance_valid(_root) and _root.world_id.is_empty(): call_deferred("_load_selected_world")
		return
	if task.begins_with("preview:"):
		if is_instance_valid(_root):
			var compressed := body
			DRAFT_STORE.save_preview(_root.world_id, compressed)
			_root.configure_preview(compressed)
		return
	if task == "validate" or task == "apply" or task == "restore":
		var action_data: Variant = JSON.parse_string(body.get_string_from_utf8())
		if action_data is Dictionary and task == "validate":
			var lines: PackedStringArray = []
			for diagnostic in action_data.get("diagnostics", []): lines.append("%s · %s" % [diagnostic.get("severity", "info"), diagnostic.get("message", "")])
			_show_status("Validación %s\n%s" % ["correcta" if action_data.get("valid", false) else "con errores", "\n".join(lines)], not bool(action_data.get("valid", false)))
		elif action_data is Dictionary and task == "apply":
			if action_data.get("ok", false) and is_instance_valid(_root):
				_root.active_hash = str(action_data.get("activeHash", "")); _root.base_hash = str(action_data.get("baseHash", _root.base_hash))
				var draft := _root.get_document(); draft.baseHash = _root.base_hash; _root.set_document(draft); _save_local()
				_show_status("Aplicado al mundo activo. Las próximas cargas de /play reciben este mapa. Copia técnica creada en el servidor.", false)
		elif action_data is Dictionary:
			_show_status("Copia técnica restaurada. Recarga el World Map para reflejarla.", false); _load_selected_world()
		return
	if task == "snapshot":
		_pending_world.snapshot = JSON.parse_string(body.get_string_from_utf8())
	elif task == "roads":
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8()); _pending_world.parts.roads = parsed.get("roads", []) if parsed is Dictionary else []
	elif task == "regions":
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8()); _pending_world.parts.regions = parsed.get("regions", []) if parsed is Dictionary else []
	elif task == "region_map":
		_pending_world.parts.regionMap = JSON.parse_string(body.get_string_from_utf8())
	elif task == "points":
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8()); _pending_world.parts.pois = parsed.get("pois", []) if parsed is Dictionary else []; _pending_world.parts.decorations = parsed.get("decorations", []) if parsed is Dictionary else []
	elif task == "base":
		_pending_world.parts.base = body
		DRAFT_STORE.save_preview(_pending_world.id, body)
		_finish_world_load()
	if task == "snapshot" and _pending_world.has("snapshot"):
		var snapshot: Dictionary = _pending_world.snapshot
		var map: Dictionary = snapshot.get("config", {}).get("map", {})
		var local_generator: Dictionary = _local_draft.get("generator", {})
		var seed := int(local_generator.get("seed", map.get("terrainSeed", 1337)))
		var preset := str(local_generator.get("preset", map.get("terrainPreset", "CLASSIC")))
		_seed.value = seed; _select_option_value(_preset, preset)
		var preview_body := {"worldId": _pending_world.id, "seed": seed, "preset": preset}
		if not _local_draft.is_empty(): preview_body["draft"] = _local_draft
		_request("base", "/world/admin/authoring/preview", HTTPClient.METHOD_POST, JSON.stringify(preview_body), true)
	if _pending_world.has("parts") and _pending_world.parts.has("base"):
		_finish_world_load()

func _finish_world_load() -> void:
	if not _pending_world.has("snapshot") or not _pending_world.parts.has("base") or not _pending_world.parts.has("roads") or not _pending_world.parts.has("regions") or not _pending_world.parts.has("regionMap") or not _pending_world.parts.has("pois"):
		return
	var scene_root := EditorInterface.get_edited_scene_root()
	if not scene_root is WorldMapAuthoringRoot:
		_show_status("Abre la escena de autoría 3D antes de cargar un mundo.", true); return
	_root = scene_root
	_layer_data = _pending_world.parts
	_root.configure_world(_pending_world.snapshot, _pending_world.parts.base, _layer_data, EditorInterface.get_editor_viewport_3d(0).get_camera_3d())
	if not _local_draft.is_empty():
		_root.set_document(_local_draft)
		if str(_local_draft.get("baseHash", "")) == _root.base_hash:
			_show_status("Borrador local recuperado automáticamente.", false)
		else:
			_show_status("Borrador local recuperado, pero su base quedó desactualizada. El servidor impedirá aplicarlo hasta rebasarlo explícitamente.", true)
	_sync_controls()

func _request_preview() -> void:
	if not is_instance_valid(_root): _show_status("Carga un mundo primero.", true); return
	var seed_value := int(_seed.value); var preset := _preset.get_item_text(_preset.selected)
	_root.set_generator(seed_value, preset)
	_save_local()
	_request("preview:%s" % _root.world_id, "/world/admin/authoring/preview", HTTPClient.METHOD_POST, JSON.stringify({"worldId": _root.world_id, "draft": _root.get_document()}), true)

func _validate() -> void:
	if not is_instance_valid(_root): return
	_save_local(); _request("validate", "/world/admin/authoring/validate", HTTPClient.METHOD_POST, JSON.stringify({"draft": _root.get_document()}), true)

func _apply_world() -> void:
	if not is_instance_valid(_root): return
	_save_local(); _request("apply", "/world/admin/authoring/apply", HTTPClient.METHOD_POST, JSON.stringify({"draft": _root.get_document()}), true)

func _restore_backup() -> void:
	if not is_instance_valid(_root): return
	_request("restore", "/world/admin/authoring/restore/%s" % _root.world_id.uri_encode(), HTTPClient.METHOD_POST, "{}", true)

func _save_local() -> void:
	if not is_instance_valid(_root) or _root.world_id.is_empty(): return
	var error := DRAFT_STORE.save_draft(_root.world_id, _root.get_document())
	_show_status("Borrador local guardado." if error == OK else "No se pudo guardar el borrador local: %s" % error_string(error), error != OK)

func _toggle_f5(enabled: bool) -> void:
	if is_instance_valid(_root): DRAFT_STORE.set_f5_enabled(_root.world_id, enabled)

func _set_layer(layer: String, value: bool) -> void:
	if is_instance_valid(_root): _root.set_layer_visible(layer, value)

func _tool_changed(index: int) -> void:
	if not is_instance_valid(_root): return
	_plugin.call("finish_pending_road_action")
	_root.finish_road_segment()
	_root.tool_id = TOOLS[index]
	_root.brush_radius_cells = int(_radius.value)
	_root.brush_strength = _strength.value
	_root.active_biome = _biome.selected
	_root.active_poi_type = _poi_type.get_item_text(_poi_type.selected)
	_root.active_decoration_kind = _decoration.get_item_text(_decoration.selected)
	_root.road_kind = "KING'S_ROAD" if _road_kind.selected == 1 else "TRAIL"
	_root.strategic_road = _strategic_road.button_pressed
	_root.active_region_id = int(_region_id.value); _root.active_region_name = _region_name.text.strip_edges() if not _region_name.text.strip_edges().is_empty() else "Nueva región"
	_root.set_snap(_snap_enabled.button_pressed, int(_snap_cells.value))
	_root.end_stroke()

func _apply_snap(enabled: bool) -> void:
	if is_instance_valid(_root): _root.set_snap(enabled, int(_snap_cells.value))

func _save_prefab() -> void:
	if not is_instance_valid(_root): return
	var name := _prefab_name.text.strip_edges()
	var prefab := _root.export_selection_prefab()
	if name.is_empty() or prefab.is_empty(): _show_status("Selecciona decoración o camino y escribe un nombre para el prefab.", true); return
	var error := DRAFT_STORE.save_prefab(_root.world_id, name, prefab)
	if error != OK: _show_status("No se pudo guardar el prefab local: %s" % error_string(error), true); return
	_reload_prefabs(); _show_status("Prefab guardado localmente en esta PC.", false)

func _reload_prefabs() -> void:
	if not is_instance_valid(_prefab_picker): return
	_prefab_picker.clear()
	if not is_instance_valid(_root) or _root.world_id.is_empty(): return
	for name in DRAFT_STORE.list_prefabs(_root.world_id): _prefab_picker.add_item(name)

func _place_prefab() -> void:
	if not is_instance_valid(_root) or _prefab_picker.item_count == 0: _show_status("No hay prefabs locales para este mundo.", true); return
	var prefab_index := maxi(_prefab_picker.selected, 0)
	var prefab := DRAFT_STORE.load_prefab(_root.world_id, _prefab_picker.get_item_text(prefab_index))
	if prefab.is_empty(): _show_status("No se pudo leer el prefab seleccionado.", true); return
	_root.set_active_prefab(prefab)
	_select_option_value(_tool, "Colocar prefab")
	_show_status("Prefab activo. Haz clic en el terreno para colocarlo.", false)

func _apply_lighting(hour: float) -> void:
	if is_instance_valid(_root): _root.set_day_night(hour, _ambient.value)

func _delete_selected() -> void:
	if not is_instance_valid(_root): return
	var before := _root.get_document()
	if _root.delete_selected(): _plugin.call("record_document_change", _root, before, _root.get_document(), "Borrar objeto del mundo")

func _refresh_inspector() -> void:
	if not is_instance_valid(_root): return
	var selected := _root.selected_object()
	if selected.is_empty(): _show_status("No hay objeto editable seleccionado.", false); return
	_inspect_x.value = float(selected.get("x", 0)); _inspect_y.value = float(selected.get("y", 0)); _inspect_scale.value = float(selected.get("scale", 1)); _inspect_rotation.value = float(selected.get("rotation", 0))
	_show_status("Seleccionado: %s · %s" % [selected.get("name", selected.get("kind", "objeto")), selected.get("id", "")], false)

func _apply_inspector() -> void:
	if not is_instance_valid(_root): return
	var before := _root.get_document()
	if not _root.transform_selected(_inspect_x.value, _inspect_y.value, _inspect_scale.value, _inspect_rotation.value): return
	_plugin.call("record_document_change", _root, before, _root.get_document(), "Transformar objeto del mundo")

func _rebase_draft() -> void:
	if not is_instance_valid(_root): return
	var draft := _root.get_document()
	draft.baseHash = _root.base_hash
	_root.set_document(draft)
	_save_local()
	_show_status("Borrador rebasado sobre la huella del mundo cargado. Valídalo antes de aplicar.", false)

func _on_document_changed(_document: Dictionary) -> void:
	_save_timer.start()

func _sync_controls() -> void:
	if not is_instance_valid(_root): return
	var generator: Dictionary = _root.document.get("generator", {})
	_seed.value = int(generator.get("seed", 1337)); _select_option_value(_preset, str(generator.get("preset", "CLASSIC")))
	var visual: Dictionary = _root.document.get("visual", {})
	_day_hour.value = float(visual.get("dayHour", 12.0)); _ambient.value = float(visual.get("ambientEnergy", 1.2))

func _select_option_value(option: OptionButton, value: String) -> void:
	for index in range(option.item_count):
		if option.get_item_text(index) == value: option.select(index); return

func _show_status(message: String, is_error: bool = false) -> void:
	if not is_instance_valid(_status): return
	_status.clear(); _status.push_color(Color("#ef7f6c") if is_error else Color("#d4c18f")); _status.append_text(message); _status.pop()
