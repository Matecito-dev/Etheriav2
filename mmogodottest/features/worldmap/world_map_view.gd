extends Node3D

signal entity_selected(entity: Dictionary)
signal selection_cleared
signal map_status_changed(message: String, is_error: bool)

const TERRAIN_BUILDER := preload("res://features/worldmap/terrain/world_map_chunk_builder.gd")
const WORLD_MAP_CAMERA_SCENE := preload("res://features/worldmap/camera/world_map_camera.tscn")
const WORLD_MAP_WEATHER_SCENE := preload("res://features/worldmap/weather/world_map_weather.tscn")
const WORLD_MAP_VEGETATION_SCENE := preload("res://features/worldmap/vegetation/world_map_vegetation.tscn")
const WORLD_MAP_ROADS_SCENE := preload("res://features/worldmap/roads/world_map_roads.tscn")
const WORLD_MAP_ENTITIES_SCENE := preload("res://features/worldmap/entities/world_map_entities.tscn")
const WORLD_MAP_POINTS_SCENE := preload("res://features/worldmap/points/world_map_points.tscn")
const WORLD_MAP_CHUNK_MANAGER_SCENE := preload("res://features/worldmap/terrain/world_map_chunk_manager.tscn")
const VOXEL_ASSETS := preload("res://features/buildings/voxel_asset_registry.gd")
const WORLD_MAP_DATA_SOURCE := preload("res://features/worldmap/shared/world_map_data_source.gd")
var _world_id := ""
var _city_id := ""
var _home_city: Dictionary = {}
var _map_config: Dictionary = {}
var _world_design_visual: Dictionary = {}
var _season := "SPRING"
var _server_clock_offset_seconds := 0.0
var _terrain: Dictionary = {}
var _cities: Array = []
var _camps: Array = []
var _movements: Array = []
var _roads: Array = []
var _regions: Array = []
var _region_map: Dictionary = {}
var _region_ids := PackedByteArray()
var _pois: Array = []
var _decorations: Array = []
var _pending_requests: Dictionary = {}
var _terrain_chunk_queue: Array[Dictionary] = []
var _terrain_chunk_inflight: Dictionary = {}
var _received: Dictionary = {}
var _weather_component: Node3D
var _camera: Camera3D
var _environment: Environment
var _sky_rig: Node
var _sky_dome: Node
var _time_of_day: Node
var _terrain_root: Node3D
var _water_root: Node3D
var _entity_root: Node3D
var _points_component: Node3D
var _vegetation_component: Node3D
var _roads_component: Node3D
var _entities_component: Node3D
var _sun: DirectionalLight3D
var _moon: DirectionalLight3D
var _chunk_manager: Node3D
var _road_root: Node3D
var _poi_root: Node3D
var _decoration_root: Node3D
var _zoom := 0.16
const WORLD_MAP_MAX_ZOOM_OUT := 0.085
const WORLD_MAP_MAX_ZOOM_IN := 0.9
var _zoom_min := WORLD_MAP_MAX_ZOOM_OUT
var _zoom_max := WORLD_MAP_MAX_ZOOM_IN
var _map_camera_initialized := false
var _camera_size := 4500.0
var _camera_target := Vector3.ZERO
var _pointer_dragging := false
var _pointer_start := Vector2.ZERO
var _last_pointer := Vector2.ZERO
var _drag_distance := 0.0
var _touches: Dictionary = {}
var _touch_moved: Dictionary = {}
var _touch_pending_pan: Dictionary = {}
var _last_pinch := 0.0
var _touch_gesture_pinching := false
var _water_clock := 0.0
var _performance_metrics_clock := 0.0
var _graphics_quality := "medium"
var _local_world_draft: Dictionary = {}
var _local_world_draft_loaded := false
var _local_world_draft_active := false
var _aoi_debounce_timer: Timer
var _stream_rebuild_timer: Timer
var _last_aoi_key := ""
var _clusters: Array = []
var _has_initial_render := false
var _aoi_request_serial := 0
var _aoi_bounds: Dictionary = {}
var _map_tools_layer: CanvasLayer
var _map_tools_panel: PanelContainer
var _map_tools_toggle: Button
var _map_search_edit: LineEdit
var _map_tools_scroll: ScrollContainer
var _map_search_results: VBoxContainer
var _map_favorites_container: VBoxContainer
var _map_tools_status: Label
var _map_favorites_requested := false
var _map_layer_buttons: Dictionary = {}
var _last_selected_map_target: Dictionary = {}

func setup(world_id: String, city_id: String, home_city: Dictionary, season_state: Dictionary = {}) -> void:
	_world_id = world_id
	_city_id = city_id
	_home_city = home_city.duplicate(true)
	_season = str(season_state.get("currentSeason", "SPRING")).to_upper()

func _ready() -> void:
	_build_scene()
	_build_map_tools()
	if is_instance_valid(_chunk_manager):
		_chunk_manager.call("start_worker")
	_load_world_data()
	var movement_timer := Timer.new()
	movement_timer.name = "Actualizar viewport estratégico"
	movement_timer.wait_time = 15.0
	movement_timer.one_shot = false
	movement_timer.timeout.connect(func() -> void: _request_visible_aoi(true))
	add_child(movement_timer)
	movement_timer.start()
	_aoi_debounce_timer = Timer.new()
	_aoi_debounce_timer.one_shot = true
	_aoi_debounce_timer.wait_time = 0.45
	_aoi_debounce_timer.timeout.connect(func() -> void: _request_visible_aoi(true))
	add_child(_aoi_debounce_timer)
	_stream_rebuild_timer = Timer.new()
	_stream_rebuild_timer.one_shot = true
	_stream_rebuild_timer.wait_time = 0.45
	_stream_rebuild_timer.timeout.connect(_rebuild_stream_dependent_layers)
	add_child(_stream_rebuild_timer)
	if is_instance_valid(EtheriaRealtime):
		if not EtheriaRealtime.map_snapshot_required.is_connected(_on_map_snapshot_required):
			EtheriaRealtime.map_snapshot_required.connect(_on_map_snapshot_required)
		if not EtheriaRealtime.event_received.is_connected(_on_realtime_event):
			EtheriaRealtime.event_received.connect(_on_realtime_event)
	if is_instance_valid(EtheriaGraphics) and not EtheriaGraphics.quality_changed.is_connected(_on_graphics_quality_changed):
		EtheriaGraphics.quality_changed.connect(_on_graphics_quality_changed)
	if is_instance_valid(EtheriaAudio) and not EtheriaAudio.preferences_changed.is_connected(_on_audio_preferences_changed):
		EtheriaAudio.preferences_changed.connect(_on_audio_preferences_changed)
	map_status_changed.emit("Cargando terreno 3D del mundo…", false)

func _exit_tree() -> void:
	_cancel_terrain_chunk_requests(true)
	_cancel_aoi_requests()
	if is_instance_valid(_vegetation_component):
		_vegetation_component.call("clear")
	if is_instance_valid(EtheriaAudio):
		EtheriaAudio.stop_ambience(self)
		if EtheriaAudio.preferences_changed.is_connected(_on_audio_preferences_changed):
			EtheriaAudio.preferences_changed.disconnect(_on_audio_preferences_changed)
	if is_instance_valid(EtheriaGraphics) and EtheriaGraphics.quality_changed.is_connected(_on_graphics_quality_changed):
		EtheriaGraphics.quality_changed.disconnect(_on_graphics_quality_changed)
	if is_instance_valid(_chunk_manager):
		_chunk_manager.call("stop_worker")
	if is_instance_valid(EtheriaAPI) and EtheriaAPI.request_completed.is_connected(_on_request_completed):
		EtheriaAPI.request_completed.disconnect(_on_request_completed)
	if is_instance_valid(EtheriaRealtime):
		if EtheriaRealtime.map_snapshot_required.is_connected(_on_map_snapshot_required): EtheriaRealtime.map_snapshot_required.disconnect(_on_map_snapshot_required)
		if EtheriaRealtime.event_received.is_connected(_on_realtime_event): EtheriaRealtime.event_received.disconnect(_on_realtime_event)

func _build_scene() -> void:
	var quality := EtheriaGraphics.get_quality() if is_instance_valid(EtheriaGraphics) else "medium"
	_graphics_quality = quality
	var environment_root := get_node_or_null("EnvironmentRoot") as Node3D
	if environment_root == null:
		environment_root = Node3D.new()
		environment_root.name = "EnvironmentRoot"
		add_child(environment_root)
	var sky_setup: Dictionary = EtheriaWorldTime.create_sky_rig(environment_root, "Cielo y hora compartida · WorldMap", false, 0.62, 0.34)
	_sky_rig = sky_setup.get("rig") as Node
	_environment = sky_setup.get("environment") as Environment
	_sun = sky_setup.get("sun") as DirectionalLight3D
	_moon = sky_setup.get("moon") as DirectionalLight3D
	_sky_dome = sky_setup.get("sky") as Node
	_time_of_day = sky_setup.get("time") as Node
	if _sun != null:
		_sun.shadow_enabled = quality != "low"
		_sun.directional_shadow_max_distance = 7000.0 if quality == "high" else 2800.0
		_sun.shadow_opacity = 0.58
	if _environment != null:
		_environment.fog_enabled = false
		_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		# The shared sky rig is tuned for the village's bright, saturated buildings.
		# World terrain uses darker biome colors, so give the map its own exposure.
		_environment.tonemap_exposure = 1.14
		_environment.ambient_light_color = Color("#fff4dc")
		_environment.ambient_light_energy = 1.35
	_camera = WORLD_MAP_CAMERA_SCENE.instantiate() as Camera3D
	var camera_root := get_node_or_null("CameraRoot") as Node3D
	if camera_root == null:
		camera_root = Node3D.new()
		camera_root.name = "CameraRoot"
		add_child(camera_root)
	camera_root.add_child(_camera)
	_terrain_root = get_node_or_null("TerrainRoot") as Node3D
	_water_root = get_node_or_null("WaterRoot") as Node3D
	_road_root = get_node_or_null("RoadsRoot") as Node3D
	_poi_root = get_node_or_null("POIRoot") as Node3D
	_decoration_root = get_node_or_null("DecorationRoot") as Node3D
	_entity_root = get_node_or_null("EntityRoot") as Node3D
	var weather_root := get_node_or_null("WeatherRoot") as Node3D
	if weather_root == null:
		weather_root = Node3D.new()
		weather_root.name = "WeatherRoot"
		add_child(weather_root)
	_weather_component = weather_root.get_node_or_null("Clima WorldMap") as Node3D
	if _weather_component == null:
		_weather_component = WORLD_MAP_WEATHER_SCENE.instantiate() as Node3D
		weather_root.add_child(_weather_component)
	_weather_component.connect("weather_status_changed", Callable(self, "_on_weather_status_changed"))
	_weather_component.call("configure", _world_id, _season, _graphics_quality)
	for required_root in [_terrain_root, _water_root, _road_root, _poi_root, _decoration_root, _entity_root]:
		if required_root == null:
			push_error("La escena WorldMap no contiene todas las raíces de renderizado requeridas.")
			return
	_terrain_root.name = "Chunks de WorldTerrain V3"
	_chunk_manager = _terrain_root.get_node_or_null("Gestor de chunks") as Node3D
	if _chunk_manager == null:
		_chunk_manager = WORLD_MAP_CHUNK_MANAGER_SCENE.instantiate() as Node3D
		_terrain_root.add_child(_chunk_manager)
	_water_root.name = "Rios y lagos"
	_road_root.name = "Caminos del mundo"
	_roads_component = _road_root.get_node_or_null("Rutas del mundo") as Node3D
	if _roads_component == null:
		_roads_component = WORLD_MAP_ROADS_SCENE.instantiate() as Node3D
		_road_root.add_child(_roads_component)
	_poi_root.name = "Regiones y puntos de interes"
	_points_component = _poi_root.get_node_or_null("Regiones y POI") as Node3D
	if _points_component == null:
		_points_component = WORLD_MAP_POINTS_SCENE.instantiate() as Node3D
		_poi_root.add_child(_points_component)
	if not _points_component.is_connected("entity_selected", Callable(self, "_on_entity_selected")):
		_points_component.connect("entity_selected", Callable(self, "_on_entity_selected"))
	_decoration_root.name = "Vegetacion y rocas"
	_vegetation_component = _decoration_root.get_node_or_null("Vegetacion procedural") as Node3D
	if _vegetation_component == null:
		_vegetation_component = WORLD_MAP_VEGETATION_SCENE.instantiate() as Node3D
		_decoration_root.add_child(_vegetation_component)
	_entity_root.name = "Ciudades, barbaros y movimientos"
	_entities_component = _entity_root.get_node_or_null("Entidades estrategicas") as Node3D
	if _entities_component == null:
		_entities_component = WORLD_MAP_ENTITIES_SCENE.instantiate() as Node3D
		_entity_root.add_child(_entities_component)
	_entities_component.call("configure", _city_id, _camera, Callable(self, "_height_at_world"), _roads_component)
	_entities_component.connect("entity_selected", Callable(self, "_on_entity_selected"))
	_entities_component.connect("selection_cleared", Callable(self, "_on_entity_selection_cleared"))
	_chunk_manager.call("configure", _camera, _terrain_root, _water_root, _weather_component, _graphics_quality, _terrain)
	if not _chunk_manager.is_connected("chunk_requested", Callable(self, "_on_terrain_chunk_requested")):
		_chunk_manager.connect("chunk_requested", Callable(self, "_on_terrain_chunk_requested"))
	if not _chunk_manager.is_connected("terrain_chunk_ready", Callable(self, "_on_terrain_chunk_ready")):
		_chunk_manager.connect("terrain_chunk_ready", Callable(self, "_on_terrain_chunk_ready"))
	_update_camera()
	_weather_component.call("set_context", _weather_context())
	_weather_component.call("apply_day_night", EtheriaWorldTime.get_hour(), 0.0, 0.0)

func _on_graphics_quality_changed(_quality: String) -> void:
	_graphics_quality = _quality
	if is_instance_valid(_weather_component):
		_weather_component.call("set_graphics_quality", _quality)
	if is_instance_valid(_chunk_manager):
		_chunk_manager.call("set_graphics_quality", _quality)
	if is_instance_valid(_vegetation_component):
		_vegetation_component.call("clear")
	_build_decorations(true)
	_update_visible_chunks(true)

func _load_world_data() -> void:
	if not EtheriaAPI.request_completed.is_connected(_on_request_completed):
		EtheriaAPI.request_completed.connect(_on_request_completed)
	var suffix := "?worldId=" + _world_id.uri_encode()
	_request("config", "/world/config" + suffix)
	if _is_local_world_draft_enabled():
		_request("terrain", "/world/terrain-3d" + suffix, true)
	else:
		_request("terrain_manifest", "/world/terrain/manifest" + suffix)
	_request_visible_aoi(true)

func _is_local_world_draft_enabled() -> bool:
	if not OS.is_debug_build() or _world_id.is_empty(): return false
	var enabled_file := FileAccess.open("user://world_drafts/%s/f5.enabled" % _world_id.validate_filename(), FileAccess.READ)
	if enabled_file == null: return false
	var enabled := enabled_file.get_as_text().strip_edges().to_lower() == "true"
	enabled_file.close()
	return enabled

func _request(action: String, path: String, binary: bool = false) -> void:
	var request_id := EtheriaAPI.request_binary(path) if binary else EtheriaAPI.request_json(path)
	_pending_requests[request_id] = action

func _request_map_search() -> void:
	if not is_instance_valid(_map_search_edit): return
	var query := _map_search_edit.text.strip_edges()
	if query.length() < 2:
		_set_map_tools_status("Escribí una ciudad, alianza o coordenada X, Y.")
		return
	var path := "/world/map/search?worldId=%s&q=%s" % [_world_id.uri_encode(), query.uri_encode()]
	_request("map_search", path)
	_set_map_tools_status("Buscando en este mundo…")

func _request_map_favorites() -> void:
	if _world_id.is_empty() or not is_instance_valid(EtheriaAPI): return
	_map_favorites_requested = true
	_request("map_favorites", "/world/map/favorites?worldId=" + _world_id.uri_encode())

func _save_map_center_favorite() -> void:
	var payload := {
		"worldId": _world_id,
		"kind": "COORDINATE",
		"x": snappedf(_camera_target.x, 0.1),
		"y": snappedf(_camera_target.z, 0.1),
		"label": "Centro %.0f, %.0f" % [_camera_target.x, _camera_target.z],
	}
	var request_id := EtheriaAPI.request_json("/world/map/favorites", HTTPClient.METHOD_POST, payload)
	_pending_requests[request_id] = "map_favorite_saved"
	_set_map_tools_status("Guardando coordenada…")

func _save_selected_map_favorite() -> void:
	var kind := str(_last_selected_map_target.get("kind", ""))
	if kind not in ["city", "poi"]:
		_set_map_tools_status("Buscá una ciudad o un POI antes de guardar la selección.")
		return
	var payload := {
		"worldId": _world_id,
		"kind": kind.to_upper(),
		"targetId": str(_last_selected_map_target.get("id", "")),
		"label": str(_last_selected_map_target.get("name", "Favorito")),
	}
	var request_id := EtheriaAPI.request_json("/world/map/favorites", HTTPClient.METHOD_POST, payload)
	_pending_requests[request_id] = "map_favorite_saved"
	_set_map_tools_status("Guardando selección…")

func _delete_map_favorite(favorite_id: String) -> void:
	var path := "/world/map/favorites/%s?worldId=%s" % [favorite_id.uri_encode(), _world_id.uri_encode()]
	var request_id := EtheriaAPI.request_json(path, HTTPClient.METHOD_DELETE)
	_pending_requests[request_id] = "map_favorite_deleted"

func _build_map_tools() -> void:
	if is_instance_valid(_map_tools_layer): return
	_map_tools_layer = CanvasLayer.new()
	_map_tools_layer.name = "Herramientas del mapa estratégico"
	_map_tools_layer.layer = 18
	add_child(_map_tools_layer)
	var overlay := Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_tools_layer.add_child(overlay)
	_map_tools_toggle = Button.new()
	_map_tools_toggle.text = "⌖  Explorar mapa"
	_map_tools_toggle.position = Vector2(14, 108)
	_map_tools_toggle.custom_minimum_size = Vector2(166, 40)
	_map_tools_toggle.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_tools_toggle.pressed.connect(_toggle_map_tools)
	overlay.add_child(_map_tools_toggle)
	_map_tools_panel = PanelContainer.new()
	_map_tools_panel.position = Vector2(14, 154)
	_map_tools_panel.visible = false
	_map_tools_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.035, 0.075, 0.067, 0.97)
	panel_style.border_color = Color("#9e7940")
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(9)
	panel_style.content_margin_left = 10
	panel_style.content_margin_right = 10
	panel_style.content_margin_top = 8
	panel_style.content_margin_bottom = 8
	_map_tools_panel.add_theme_stylebox_override("panel", panel_style)
	overlay.add_child(_map_tools_panel)
	_map_tools_scroll = ScrollContainer.new()
	_map_tools_scroll.name = "Contenido desplazable"
	_map_tools_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_map_tools_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_map_tools_panel.add_child(_map_tools_scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 6)
	_map_tools_scroll.add_child(content)
	var heading := Label.new()
	heading.text = "WORLD MAP · BÚSQUEDA Y CAPAS"
	heading.add_theme_color_override("font_color", Color("#e5c77d"))
	content.add_child(heading)
	var search_row := HBoxContainer.new()
	content.add_child(search_row)
	_map_search_edit = LineEdit.new()
	_map_search_edit.placeholder_text = "Ciudad, alianza o X, Y"
	_map_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_search_edit.text_submitted.connect(func(_text: String) -> void: _request_map_search())
	search_row.add_child(_map_search_edit)
	var search_button := Button.new()
	search_button.text = "Ir"
	search_button.pressed.connect(_request_map_search)
	search_row.add_child(search_button)
	_map_tools_status = Label.new()
	_map_tools_status.text = "Buscá ubicaciones públicas de este mundo."
	_map_tools_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_tools_status.add_theme_color_override("font_color", Color("#c9d0bf"))
	content.add_child(_map_tools_status)
	_map_search_results = VBoxContainer.new()
	_map_search_results.add_theme_constant_override("separation", 2)
	content.add_child(_map_search_results)
	var favorite_header := HBoxContainer.new()
	var favorite_title := Label.new()
	favorite_title.text = "Favoritos del mundo"
	favorite_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	favorite_header.add_child(favorite_title)
	var save_center := Button.new()
	save_center.text = "★ Guardar centro"
	save_center.pressed.connect(_save_map_center_favorite)
	favorite_header.add_child(save_center)
	content.add_child(favorite_header)
	var save_selected := Button.new()
	save_selected.text = "★ Guardar ciudad o POI seleccionado"
	save_selected.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_selected.pressed.connect(_save_selected_map_favorite)
	content.add_child(save_selected)
	_map_favorites_container = VBoxContainer.new()
	_map_favorites_container.add_theme_constant_override("separation", 2)
	content.add_child(_map_favorites_container)
	var layers_title := Label.new()
	layers_title.text = "Capas"
	layers_title.add_theme_color_override("font_color", Color("#e5c77d"))
	content.add_child(layers_title)
	var layer_grid := GridContainer.new()
	layer_grid.columns = 2
	layer_grid.add_theme_constant_override("h_separation", 8)
	layer_grid.add_theme_constant_override("v_separation", 0)
	content.add_child(layer_grid)
	var specs := [
		["Ciudades", "cities"], ["Campamentos", "camps"], ["Alianzas", "alliances"],
		["Caminos", "roads"], ["POI", "pois"], ["Regiones", "regions"],
		["Marchas", "movements"], ["Mis marchas", "own_movements"], ["Otras marchas", "visible_movements"], ["Decoración", "decorations"],
	]
	for spec in specs:
		var checkbox := CheckButton.new()
		checkbox.text = str(spec[0])
		checkbox.button_pressed = true
		checkbox.toggled.connect(_on_map_layer_toggled.bind(str(spec[1])))
		layer_grid.add_child(checkbox)
		_map_layer_buttons[str(spec[1])] = checkbox
	get_viewport().size_changed.connect(_fit_map_tools)
	_fit_map_tools()

func _fit_map_tools() -> void:
	if not is_instance_valid(_map_tools_panel) or not is_instance_valid(_map_tools_toggle): return
	var viewport_size := get_viewport().get_visible_rect().size
	var viewport_width := viewport_size.x
	var width := maxf(180.0, minf(350.0, viewport_width - 28.0))
	var panel_y := _map_tools_toggle.position.y + maxf(_map_tools_toggle.size.y, 40.0) + 6.0
	var panel_height := maxf(150.0, minf(620.0, viewport_size.y - panel_y - 120.0))
	_map_tools_panel.position = Vector2(_map_tools_toggle.position.x, panel_y)
	_map_tools_panel.size = Vector2(width, panel_height)

func _toggle_map_tools() -> void:
	_map_tools_panel.visible = not _map_tools_panel.visible
	_map_tools_toggle.text = "⌖  Ocultar mapa" if _map_tools_panel.visible else "⌖  Explorar mapa"
	if _map_tools_panel.visible and not _map_favorites_requested:
		_request_map_favorites()
	_fit_map_tools()

func _on_map_layer_toggled(is_visible: bool, layer: String) -> void:
	match layer:
		"cities", "camps", "alliances", "movements", "own_movements", "visible_movements":
			if is_instance_valid(_entities_component): _entities_component.call("set_layer_visible", layer, is_visible)
			if layer in ["movements", "own_movements", "visible_movements"] and is_instance_valid(_roads_component):
				_roads_component.call("set_layer_visible", layer, is_visible)
				if layer != "movements": _roads_component.call("set_layer_visible", "movements", true)
		"roads":
			if is_instance_valid(_roads_component): _roads_component.call("set_layer_visible", layer, is_visible)
		"pois", "regions":
			if is_instance_valid(_points_component): _points_component.call("set_layer_visible", layer, is_visible)
		"decorations":
			if is_instance_valid(_decoration_root): _decoration_root.visible = is_visible

func _set_map_tools_status(message: String) -> void:
	if is_instance_valid(_map_tools_status): _map_tools_status.text = message

func _render_map_search_results(results: Array) -> void:
	for child in _map_search_results.get_children():
		_map_search_results.remove_child(child)
		child.queue_free()
	for item_variant in results.slice(0, 8):
		if not item_variant is Dictionary: continue
		var item: Dictionary = item_variant
		var button := Button.new()
		var kind := str(item.get("kind", ""))
		var prefix := "Ciudad" if kind == "city" else "Alianza" if kind == "alliance" else "POI" if kind == "poi" else "Coordenada"
		button.text = "%s · %s" % [prefix, str(item.get("name", "Ubicación"))]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(_focus_map_search_result.bind(item.duplicate(true)))
		_map_search_results.add_child(button)
	if results.is_empty(): _set_map_tools_status("No hay resultados en este mundo.")
	else: _set_map_tools_status("%d ubicaciones encontradas." % results.size())

func _focus_map_search_result(item: Dictionary) -> void:
	var x := float(item.get("x", 0.0))
	var y := float(item.get("y", 0.0))
	_camera_target = Vector3(x, _height_at_world(x, y), y)
	_zoom = maxf(_zoom, 0.18)
	_update_camera()
	_update_visible_chunks(true)
	_request_visible_aoi(true)
	var kind := str(item.get("kind", ""))
	var alliance: Dictionary = item.get("alliance", {}) if item.get("alliance", {}) is Dictionary else {}
	if kind in ["city", "poi"]:
		_last_selected_map_target = {"kind": kind, "id": str(item.get("id", "")), "name": str(item.get("name", ""))}
	if kind in ["city", "poi", "alliance"]:
		_on_entity_selected({
			"kind": kind, "id": item.get("id", ""), "name": item.get("name", ""),
			"posX": x, "posY": y, "race": item.get("race"), "power": item.get("power"),
			"alliance": alliance, "allianceId": alliance.get("id", ""),
			"allianceName": alliance.get("name", ""), "allianceTag": alliance.get("tag", ""),
			"tag": item.get("tag"), "type": item.get("type"),
		})
	_set_map_tools_status("Centrado en %s." % str(item.get("name", "la ubicación")))


func focus_coordinate(x: float, y: float) -> void:
	_focus_map_search_result({"kind": "coordinate", "name": "Ubicación compartida", "x": x, "y": y})

func _render_map_favorites(favorites: Array) -> void:
	for child in _map_favorites_container.get_children():
		_map_favorites_container.remove_child(child)
		child.queue_free()
	for item_variant in favorites.slice(0, 100):
		if not item_variant is Dictionary: continue
		var item: Dictionary = item_variant
		var row := HBoxContainer.new()
		var focus_button := Button.new()
		focus_button.text = "★ " + str(item.get("label", "Favorito"))
		focus_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		focus_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		focus_button.pressed.connect(_focus_map_search_result.bind({"kind": str(item.get("kind", "coordinate")).to_lower(), "id": item.get("targetId", item.get("id", "")), "name": item.get("label", "Favorito"), "x": item.get("x", 0), "y": item.get("y", 0)}))
		row.add_child(focus_button)
		var remove_button := Button.new()
		remove_button.text = "×"
		remove_button.pressed.connect(_delete_map_favorite.bind(str(item.get("id", ""))))
		row.add_child(remove_button)
		_map_favorites_container.add_child(row)
	if favorites.is_empty():
		var empty := Label.new()
		empty.text = "Todavía no guardaste ubicaciones."
		_map_favorites_container.add_child(empty)

func _refresh_movements() -> void:
	_request_visible_aoi(true)

func _request_visible_aoi(force: bool = false) -> void:
	if _world_id.is_empty() or _city_id.is_empty(): return
	var width := float(_map_config.get("width", 80000.0))
	var height := float(_map_config.get("height", 80000.0))
	var viewport_size := get_viewport().get_visible_rect().size
	var half_x := minf(width * 0.5, _camera_size * viewport_size.x / maxf(viewport_size.y, 1.0) * 0.86)
	var half_y := minf(height * 0.5, _camera_size * 0.82)
	var min_x := clampf(_camera_target.x - half_x, -width * 0.5, width * 0.5)
	var max_x := clampf(_camera_target.x + half_x, -width * 0.5, width * 0.5)
	var min_y := clampf(_camera_target.z - half_y, -height * 0.5, height * 0.5)
	var max_y := clampf(_camera_target.z + half_y, -height * 0.5, height * 0.5)
	var key := "%.0f:%.0f:%.0f:%.0f:%.3f" % [min_x, min_y, max_x, max_y, _zoom]
	if not force and key == _last_aoi_key: return
	_last_aoi_key = key
	var bounds := "&minX=%.1f&minY=%.1f&maxX=%.1f&maxY=%.1f&zoom=%.4f" % [min_x, min_y, max_x, max_y, _zoom]
	_aoi_bounds = {"minX": min_x, "minY": min_y, "maxX": max_x, "maxY": max_y}
	_aoi_request_serial += 1
	_cancel_aoi_requests()
	var serial := _aoi_request_serial
	var city_query := "?worldId=%s&cityId=%s%s" % [_world_id.uri_encode(), _city_id.uri_encode(), bounds]
	var layer_query := "?worldId=%s%s" % [_world_id.uri_encode(), bounds]
	_request("world_map:%d" % serial, "/city/world-map/viewport" + city_query)
	_request("layers_viewport:%d" % serial, "/world/layers/viewport" + layer_query)

func _on_map_snapshot_required(world_id: String, _reason: String) -> void:
	if world_id == _world_id:
		_request_visible_aoi(true)

func _on_realtime_event(event: Dictionary) -> void:
	if str(event.get("worldId", "")) == _world_id and not str(event.get("regionKey", "")).is_empty():
		if is_instance_valid(_aoi_debounce_timer): _aoi_debounce_timer.start()

func _on_terrain_chunk_requested(cx: int, cy: int, lod: int) -> void:
	var key := "%d:%d:%d" % [cx, cy, lod]
	if _terrain_chunk_inflight.has(key): return
	for queued in _terrain_chunk_queue:
		if str(queued.get("request_key", "")) == key: return
	var path := "/world/terrain/chunks/%d/%d?worldId=%s&lod=%d&version=%s" % [cx, cy, _world_id.uri_encode(), lod, str(_terrain.get("version", "")).uri_encode()]
	_terrain_chunk_queue.append({"request_key": key, "key": "%d:%d" % [cx, cy], "cx": cx, "cy": cy, "lod": lod, "path": path})
	call_deferred("_pump_terrain_chunk_requests")

func _terrain_request_limit() -> int:
	if _graphics_quality == "low": return 4
	if OS.has_feature("android") or OS.has_feature("web") or OS.has_feature("web_android"):
		return 6
	return 10

func _pump_terrain_chunk_requests() -> void:
	if not is_instance_valid(EtheriaAPI) or not _terrain.get("streaming", false): return
	while _terrain_chunk_inflight.size() < _terrain_request_limit() and not _terrain_chunk_queue.is_empty():
		var job: Dictionary = _terrain_chunk_queue.pop_front()
		var key := str(job.get("key", ""))
		var visible: Dictionary = _chunk_manager.call("get_visible_chunk_keys") if is_instance_valid(_chunk_manager) else {}
		var desired_lod: int = int(_chunk_manager.call("get_active_lod_step")) if is_instance_valid(_chunk_manager) else 0
		if key.is_empty() or not visible is Dictionary or not visible.has(key) or int(job.get("lod", 0)) != desired_lod:
			if is_instance_valid(_chunk_manager): _chunk_manager.call("fail_stream_chunk", int(job.get("cx", -1)), int(job.get("cy", -1)), int(job.get("lod", 0)))
			continue
		var request_id := EtheriaAPI.request_binary(str(job.get("path", "")))
		var request_key := str(job.get("request_key", ""))
		_pending_requests[request_id] = "terrain_chunk:%s" % request_key
		_terrain_chunk_inflight[request_key] = request_id

func _sync_terrain_chunk_requests() -> void:
	var visible: Dictionary = _chunk_manager.call("get_visible_chunk_keys") if is_instance_valid(_chunk_manager) else {}
	var retained: Array[Dictionary] = []
	var desired_lod := int(_chunk_manager.call("get_active_lod_step")) if is_instance_valid(_chunk_manager) else 0
	for job in _terrain_chunk_queue:
		var key := str(job.get("key", ""))
		if visible.has(key) and int(job.get("lod", 0)) == desired_lod:
			retained.append(job)
		elif is_instance_valid(_chunk_manager):
			_chunk_manager.call("fail_stream_chunk", int(job.get("cx", -1)), int(job.get("cy", -1)), int(job.get("lod", 0)))
	_terrain_chunk_queue = retained
	for key_variant in _terrain_chunk_inflight.keys():
		var request_key := str(key_variant)
		var parts := request_key.split(":")
		if parts.size() != 3: continue
		var key := "%s:%s" % [parts[0], parts[1]]
		if visible.has(key) and int(parts[2]) == desired_lod: continue
		var request_id := int(_terrain_chunk_inflight[request_key])
		_terrain_chunk_inflight.erase(request_key)
		_pending_requests.erase(request_id)
		EtheriaAPI.cancel_request(request_id)
		if is_instance_valid(_chunk_manager):
			_chunk_manager.call("fail_stream_chunk", int(parts[0]), int(parts[1]), int(parts[2]))
	_pump_terrain_chunk_requests()

func _cancel_terrain_chunk_requests(clear_manager: bool) -> void:
	_terrain_chunk_queue.clear()
	for key_variant in _terrain_chunk_inflight.keys():
		var request_key := str(key_variant)
		var request_id := int(_terrain_chunk_inflight[request_key])
		_pending_requests.erase(request_id)
		if is_instance_valid(EtheriaAPI): EtheriaAPI.cancel_request(request_id)
		if clear_manager and is_instance_valid(_chunk_manager):
			var coords := request_key.split(":")
			if coords.size() == 3: _chunk_manager.call("fail_stream_chunk", int(coords[0]), int(coords[1]), int(coords[2]))
	_terrain_chunk_inflight.clear()

func _cancel_aoi_requests() -> void:
	for request_id_variant in _pending_requests.keys():
		var request_id := int(request_id_variant)
		var action := str(_pending_requests[request_id_variant])
		if action.begins_with("world_map:") or action.begins_with("layers_viewport:"):
			_pending_requests.erase(request_id)
			if is_instance_valid(EtheriaAPI): EtheriaAPI.cancel_request(request_id)

func _on_terrain_chunk_ready(_cx: int, _cy: int) -> void:
	if is_instance_valid(_stream_rebuild_timer): _stream_rebuild_timer.start()

func _rebuild_stream_dependent_layers() -> void:
	if not _terrain.get("streaming", false): return
	# Entity positions and AOI membership do not change when a terrain mesh is
	# integrated. Rebuild only the static geometry that samples terrain height.
	if is_instance_valid(_entities_component):
		_entities_component.call("refresh_terrain_heights")
	_build_roads()
	_build_region_labels()
	_build_region_borders(true)
	_build_pois()
	_build_decorations(true)

func _on_request_completed(request_id: int, result: int, status_code: int, data: Variant, headers: PackedStringArray) -> void:
	if not _pending_requests.has(request_id):
		return
	var action := str(_pending_requests[request_id])
	_pending_requests.erase(request_id)
	if action.begins_with("terrain_chunk:"):
		var request_key := action.trim_prefix("terrain_chunk:")
		_terrain_chunk_inflight.erase(request_key)
		_pump_terrain_chunk_requests()
	if action.begins_with("world_map:") or action.begins_with("layers_viewport:"):
		var action_parts := action.split(":")
		if action_parts.size() != 2 or int(action_parts[1]) != _aoi_request_serial: return
		action = "world_map" if action_parts[0] == "world_map" else "layers_viewport"
	var server_time_header := _response_header(headers, "X-Etheria-Server-Time")
	var server_time := float(Time.get_unix_time_from_datetime_string(server_time_header)) if not server_time_header.is_empty() else 0.0
	var server_local_time := _response_header(headers, "X-Etheria-Server-Local-Time")
	var server_time_zone := _response_header(headers, "X-Etheria-Server-Timezone")
	var server_offset_minutes := int(_response_header(headers, "X-Etheria-Server-UTC-Offset-Minutes"))
	if server_time <= 0.0:
		server_time = _parse_http_date(_response_header(headers, "Date"))
	if server_time > 0.0:
		_server_clock_offset_seconds = server_time - float(Time.get_unix_time_from_system())
		EtheriaWorldTime.sync_server_unix(server_time, server_local_time, server_time_zone, server_offset_minutes)
	if result != HTTPRequest.RESULT_SUCCESS or status_code < 200 or status_code >= 300:
		if action.begins_with("terrain_chunk:"):
			var coords := action.trim_prefix("terrain_chunk:").split(":")
			if coords.size() == 3 and is_instance_valid(_chunk_manager): _chunk_manager.call("fail_stream_chunk", int(coords[0]), int(coords[1]), int(coords[2]))
			if status_code == 409: _request("terrain_manifest", "/world/terrain/manifest?worldId=" + _world_id.uri_encode())
		elif action in ["terrain", "terrain_manifest", "world_map"]:
			map_status_changed.emit("No se pudo cargar " + ("el terreno" if action.begins_with("terrain") else "las ciudades") + " (HTTP " + str(status_code) + ").", true)
		elif action.begins_with("map_"):
			if action == "map_favorites": _map_favorites_requested = false
			var message := str(data.get("error", "No se pudo completar la operación del mapa.")) if data is Dictionary else "No se pudo completar la operación del mapa."
			_set_map_tools_status(message)
		return
	if action.begins_with("terrain_chunk:"):
		if data is PackedByteArray:
			var coords := action.trim_prefix("terrain_chunk:").split(":")
			var decode_started_usec := Time.get_ticks_usec()
			var chunk := WORLD_MAP_DATA_SOURCE.decode_ewc1(data, _response_header(headers, "X-Etheria-Terrain-Version"))
			var diagnostics := get_node_or_null("/root/EtheriaPerformance") if is_inside_tree() else null
			if diagnostics != null:
				diagnostics.call("record_timing", "worldmap.ewc1_decode", float(Time.get_ticks_usec() - decode_started_usec) / 1000.0, {"bytes": data.size()})
			if coords.size() == 3 and not chunk.is_empty() and int(chunk.get("lod_hint", 0)) == int(coords[2]) and is_instance_valid(_chunk_manager):
				_chunk_manager.call("receive_stream_chunk", int(coords[0]), int(coords[1]), chunk)
			else:
				if coords.size() == 3 and is_instance_valid(_chunk_manager): _chunk_manager.call("fail_stream_chunk", int(coords[0]), int(coords[1]), int(coords[2]))
				map_status_changed.emit("No se pudo decodificar un chunk de terreno EWC1.", true)
		return
	match action:
		"config":
			if data is Dictionary:
				_map_config = data.get("map", {}) if data.get("map", {}) is Dictionary else {}
				var world_design: Dictionary = data.get("worldDesign", {}) if data.get("worldDesign", {}) is Dictionary else {}
				_world_design_visual = world_design.get("visual", {}) if world_design.get("visual", {}) is Dictionary else {}
				_apply_map_config()
				_apply_world_design_visibility()
				_request_visible_aoi(true)
		"terrain_manifest":
			if data is Dictionary:
				_cancel_terrain_chunk_requests(true)
				_terrain = {
					"cols": int(data.get("cols", 0)), "rows": int(data.get("rows", 0)),
					"width": float(data.get("width", 0.0)), "height": float(data.get("height", 0.0)),
					"seed": int(data.get("seed", 0)), "version": str(data.get("terrainVersion", "")),
					"streaming": true, "cells": PackedByteArray(), "heights": PackedByteArray(),
					"river_flow": PackedByteArray(), "lake_mask": PackedByteArray(), "moisture": PackedByteArray(),
				}
				_chunk_manager.call("set_stream_manifest", data)
				_received["terrain"] = true
				_apply_local_world_draft()
				_try_start_render()
		"terrain":
			if data is PackedByteArray:
				if _decode_terrain(data):
					_try_start_render()
			else:
				map_status_changed.emit("La API no devolvió el terreno binario EWM3.", true)
		"world_map":
			if data is Dictionary:
				_map_config = data.get("map", _map_config) if data.get("map", _map_config) is Dictionary else _map_config
				_cities = data.get("cities", []) if data.get("cities", []) is Array else []
				_camps = data.get("barbarianCamps", []) if data.get("barbarianCamps", []) is Array else []
				_clusters = data.get("clusters", []) if data.get("clusters", []) is Array else []
				_movements = data.get("movements", []) if data.get("movements", []) is Array else []
				_received["world_map"] = true
				if is_instance_valid(EtheriaRealtime):
					var bounds := _realtime_subscription_bounds()
					EtheriaRealtime.subscribe_map_area(
						_world_id,
						float(bounds.get("minX", -40000.0)), float(bounds.get("minY", -40000.0)),
						float(bounds.get("maxX", 40000.0)), float(bounds.get("maxY", 40000.0)),
						_zoom, str(data.get("entityRevision", "0"))
					)
				_apply_map_config()
				_try_start_render()
				if not _map_favorites_requested: _request_map_favorites()
		"layers_viewport":
			if data is Dictionary:
				_roads = data.get("roads", []) if data.get("roads", []) is Array else []
				_regions = data.get("regions", []) if data.get("regions", []) is Array else []
				_pois = data.get("pois", []) if data.get("pois", []) is Array else []
				_decorations = data.get("decorations", []) if data.get("decorations", []) is Array else []
				var region_map: Dictionary = data.get("regionMap", {}) if data.get("regionMap", {}) is Dictionary else {}
				_region_map = region_map
				_region_ids = Marshalls.base64_to_raw(str(region_map.get("ids", "")))
				_build_roads()
				_build_region_labels()
				_build_region_borders(true)
				_build_pois()
				_build_decorations(true)
		"movements":
			if data is Dictionary:
				_movements = data.get("movements", []) if data.get("movements", []) is Array else []
				_received["movements"] = true
				if not _cities.is_empty(): _build_movements()
		"roads":
			if data is Dictionary:
				_roads = data.get("roads", []) if data.get("roads", []) is Array else []
				_received["roads"] = true
				_build_roads()
		"regions":
			if data is Dictionary:
				_regions = data.get("regions", []) if data.get("regions", []) is Array else []
				_build_region_labels()
		"pois":
			if data is Dictionary:
				_pois = data.get("pois", []) if data.get("pois", []) is Array else []
				_decorations = data.get("decorations", []) if data.get("decorations", []) is Array else []
				_build_pois()
				_build_decorations()
		"region_map":
			if data is Dictionary:
				var region_map: Dictionary = data.get("regionMap", data) if data.get("regionMap", data) is Dictionary else {}
				_region_map = region_map
				_region_ids = Marshalls.base64_to_raw(str(region_map.get("ids", "")))
				_received["region_map"] = not _region_ids.is_empty()
				_build_region_borders(true)
		"map_search":
			if data is Dictionary:
				_render_map_search_results(data.get("results", []) if data.get("results", []) is Array else [])
		"map_favorites":
			if data is Dictionary:
				_render_map_favorites(data.get("favorites", []) if data.get("favorites", []) is Array else [])
		"map_favorite_saved":
			_set_map_tools_status("Favorito guardado en este mundo.")
			_request_map_favorites()
		"map_favorite_deleted":
			_set_map_tools_status("Favorito eliminado.")
			_request_map_favorites()
	if _local_world_draft_active:
		_apply_local_draft_layers()

func _apply_map_config() -> void:
	if _map_config.is_empty(): return
	var width := float(_map_config.get("width", 80000.0))
	var height := float(_map_config.get("height", 80000.0))
	_zoom_min = maxf(WORLD_MAP_MAX_ZOOM_OUT, float(_map_config.get("cameraMinZoom", WORLD_MAP_MAX_ZOOM_OUT)))
	_zoom_max = minf(WORLD_MAP_MAX_ZOOM_IN, float(_map_config.get("cameraMaxZoom", WORLD_MAP_MAX_ZOOM_IN)))
	_zoom_max = maxf(_zoom_min, _zoom_max)
	# Config is included in both the initial config response and every viewport
	# response. Reapplying its initial center/zoom on each response used to snap
	# the camera home after every pan, wheel zoom, pinch, or AOI refresh.
	if not _map_camera_initialized:
		_zoom = clampf(float(_map_config.get("cameraInitialZoom", 0.16)), _zoom_min, _zoom_max)
		if _terrain.is_empty():
			_camera_target = Vector3.ZERO
		else:
			var home_x := float(_home_city.get("posX", 0.0))
			var home_z := float(_home_city.get("posY", 0.0))
			_camera_target = Vector3(home_x, _height_at_world(home_x, home_z), home_z)
		_map_camera_initialized = true
	else:
		_zoom = clampf(_zoom, _zoom_min, _zoom_max)
	if _map_config.get("width") == null: _map_config["width"] = width
	if _map_config.get("height") == null: _map_config["height"] = height
	_update_camera()

func _apply_world_design_visibility() -> void:
	var visual: Variant = _local_world_draft.get("visual", {}) if _local_world_draft_active else _world_design_visual
	if not visual is Dictionary: visual = {}
	var layers: Dictionary = visual.get("layers", {}) if visual.get("layers", {}) is Dictionary else {}
	if is_instance_valid(_weather_component) and _weather_component.has_method("set_design_ambient_energy"):
		# Keep the authoritative server clock in control of day/night; only the editor's brightness scalar carries into play.
		_weather_component.call("set_design_ambient_energy", float(visual.get("ambientEnergy", 1.2)))
	var roots: Array = [["terrain", _terrain_root], ["water", _water_root], ["decorations", _decoration_root]]
	for pair in roots:
		var node := pair[1] as Node3D
		if is_instance_valid(node): node.visible = bool(layers.get(str(pair[0]), true))
	for layer_name in ["roads", "pois", "regions", "cities", "camps", "movements", "decorations"]:
		var layer_button := _map_layer_buttons.get(layer_name) as CheckButton
		if is_instance_valid(layer_button): layer_button.set_pressed_no_signal(bool(layers.get(layer_name, true)))
	if is_instance_valid(_roads_component):
		_roads_component.call("set_layer_visible", "roads", bool(layers.get("roads", true)))
		_roads_component.call("set_layer_visible", "movements", bool(layers.get("movements", true)))
	if is_instance_valid(_points_component):
		_points_component.call("set_layer_visible", "regions", bool(layers.get("regions", true)))
		_points_component.call("set_layer_visible", "pois", bool(layers.get("pois", true)))
	if is_instance_valid(_entities_component):
		for layer_name in ["cities", "camps", "movements"]:
			_entities_component.call("set_layer_visible", layer_name, bool(layers.get(layer_name, true)))

func _decode_terrain(compressed_or_raw: PackedByteArray) -> bool:
	var started_usec := Time.get_ticks_usec()
	var decoded := _decode_terrain_payload(compressed_or_raw)
	var diagnostics := get_node_or_null("/root/EtheriaPerformance") if is_inside_tree() else null
	if diagnostics != null:
		diagnostics.call("record_timing", "worldmap.ewm3_decode", float(Time.get_ticks_usec() - started_usec) / 1000.0, {"bytes": compressed_or_raw.size(), "ok": decoded})
	return decoded

func _decode_terrain_payload(compressed_or_raw: PackedByteArray) -> bool:
	var bytes := compressed_or_raw
	if bytes.size() >= 2 and bytes[0] == 0x1f and bytes[1] == 0x8b:
		bytes = bytes.decompress_dynamic(8 * 1024 * 1024, FileAccess.COMPRESSION_GZIP)
	if bytes.size() < 24:
		map_status_changed.emit("El paquete del terreno está incompleto.", true)
		return false
	if bytes.slice(0, 4).get_string_from_ascii() != "EWM3":
		map_status_changed.emit("El terreno recibido no tiene formato EWM3.", true)
		return false
	var cols := _read_u32_le(bytes, 4)
	var rows := _read_u32_le(bytes, 8)
	var required := 24 + cols * rows * 5
	if cols < 2 or rows < 2 or cols > 2048 or rows > 2048 or bytes.size() < required:
		map_status_changed.emit("Las dimensiones del terreno exceden el formato esperado.", true)
		return false
	var count := cols * rows
	var offset := 24
	_terrain = {
		"cols": cols, "rows": rows,
		"width": float(_read_u32_le(bytes, 12)), "height": float(_read_u32_le(bytes, 16)), "seed": _read_u32_le(bytes, 20),
		"cells": bytes.slice(offset, offset + count),
		"heights": bytes.slice(offset + count, offset + count * 2),
		"river_flow": bytes.slice(offset + count * 2, offset + count * 3),
		"lake_mask": bytes.slice(offset + count * 3, offset + count * 4),
		"moisture": bytes.slice(offset + count * 4, offset + count * 5)
	}
	if is_instance_valid(_chunk_manager):
		_chunk_manager.call("set_terrain", _terrain)
	_apply_local_world_draft()
	return true

func _apply_local_world_draft() -> void:
	if not OS.is_debug_build() or _world_id.is_empty():
		return
	var safe_world_id := _world_id.validate_filename()
	var root := "user://world_drafts/" + safe_world_id + "/"
	var enabled_file := FileAccess.open(root + "f5.enabled", FileAccess.READ)
	if enabled_file == null:
		return
	var enabled := enabled_file.get_as_text().strip_edges().to_lower() == "true"
	enabled_file.close()
	if not enabled:
		return
	if not _local_world_draft_loaded:
		var draft_file := FileAccess.open(root + "draft.json", FileAccess.READ)
		if draft_file == null:
			map_status_changed.emit("F5 local está activo, pero no hay borrador para este mundo.", true)
			return
		var parsed: Variant = JSON.parse_string(draft_file.get_as_text())
		draft_file.close()
		if not parsed is Dictionary or str(parsed.get("worldId", "")) != _world_id:
			map_status_changed.emit("El borrador F5 no pertenece al mundo activo.", true)
			return
		_local_world_draft = parsed
		_local_world_draft_loaded = true
		_local_world_draft_active = true
		var preview_file := FileAccess.open(root + "preview.ewm3.gz", FileAccess.READ)
		if preview_file != null:
			var preview := WORLD_MAP_DATA_SOURCE.decode_ewm3(preview_file.get_buffer(preview_file.get_length()))
			preview_file.close()
			if not preview.is_empty():
				_terrain = WORLD_MAP_DATA_SOURCE.apply_design(preview, _local_world_draft)
			elif not _local_world_draft.get("generator", {}).is_empty():
				map_status_changed.emit("No se pudo leer preview.ewm3.gz; se conservará el EWM3 activo y se aplicarán los parches locales.", true)
		_terrain = WORLD_MAP_DATA_SOURCE.apply_design(_terrain, _local_world_draft)
		if is_instance_valid(_chunk_manager):
			_chunk_manager.call("set_terrain", _terrain)
	if _local_world_draft_active:
		_apply_local_draft_layers()

func _apply_local_draft_layers() -> void:
	if not _local_world_draft_active or _local_world_draft.is_empty():
		return
	var roads: Dictionary = _local_world_draft.get("roads", {})
	_roads = (roads.get("strategic", []) as Array) + (roads.get("visual", []) as Array)
	_regions = _local_world_draft.get("regions", {}).get("items", [])
	_region_map = {"cols": _local_world_draft.get("regions", {}).get("cols", 0), "rows": _local_world_draft.get("regions", {}).get("rows", 0), "ids": _local_world_draft.get("regions", {}).get("cellIds", "")}
	_region_ids = Marshalls.base64_to_raw(str(_region_map.get("ids", "")))
	_pois = _local_world_draft.get("pois", [])
	_decorations = _local_world_draft.get("decorations", [])
	_build_roads()
	_build_region_labels()
	_build_region_borders(true)
	_build_pois()
	_build_decorations(true)

func _read_u32_le(bytes: PackedByteArray, offset: int) -> int:
	return int(bytes[offset]) | (int(bytes[offset + 1]) << 8) | (int(bytes[offset + 2]) << 16) | (int(bytes[offset + 3]) << 24)

func _try_start_render() -> void:
	if _terrain.is_empty() or not _received.get("world_map", false): return
	if not _has_initial_render and _cities.is_empty(): _cities = [_home_city]
	var own_found := false
	for city in _cities:
		if city is Dictionary and str(city.get("id", "")) == _city_id:
			_home_city = city
			own_found = true
			break
	# Overview responses intentionally return sector aggregates instead of every
	# city and camp. Keep the player's own city as an individual marker at every LOD.
	if not own_found and not _home_city.is_empty():
		_cities.push_front(_home_city)
	if _has_initial_render:
		_build_city_markers()
		_build_camp_markers()
	if not _has_initial_render:
		_camera_target = Vector3(float(_home_city.get("posX", 0.0)), _height_at_world(float(_home_city.get("posX", 0.0)), float(_home_city.get("posY", 0.0))), float(_home_city.get("posY", 0.0)))
		_update_camera()
		_update_visible_chunks(true)
		_build_city_markers()
		_build_camp_markers()
	if is_instance_valid(_entities_component) and _entities_component.has_method("build_clusters"):
		_entities_component.call("build_clusters", _clusters)
	_build_roads()
	_build_region_labels()
	_build_region_borders(true)
	_build_pois()
	_build_decorations()
	_build_movements()
	_apply_world_design_visibility()
	_weather_component.call("set_context", _weather_context())
	_weather_component.call("create_clouds")
	_has_initial_render = true
	map_status_changed.emit("WorldMap 3D · " + str(_cities.size()) + " ciudades · " + str(_camps.size()) + " campamentos", false)

func _current_lod_step() -> int:
	return int(_chunk_manager.call("current_lod_step", _zoom)) if is_instance_valid(_chunk_manager) else 1

func _update_camera() -> void:
	if _camera == null: return
	_zoom = clampf(_zoom, _zoom_min, _zoom_max)
	var viewport_size := get_viewport().get_visible_rect().size
	var viewport_height := maxf(viewport_size.y, 480.0)
	_camera_size = viewport_height / maxf(_zoom, 0.001)
	_camera.size = _camera_size
	# Clamp before deriving the camera transform, otherwise the target was moved
	# to the map edge after the camera had already been positioned.
	_clamp_camera_target()
	_camera_target.y = _height_at_world(_camera_target.x, _camera_target.z)
	var distance := maxf(_camera_size * 1.55, 2500.0)
	_camera.position = _camera_target + Vector3(0, distance * 0.92, distance * 0.72)
	_camera.look_at(_camera_target, Vector3.UP)
	_camera.force_update_transform()
	_rescale_labels()
	_sync_water_ambience()

func _on_audio_preferences_changed(_preferences: Dictionary) -> void:
	_sync_water_ambience()

func _sync_water_ambience() -> void:
	if _terrain.is_empty():
		EtheriaAudio.set_water_ambience(self, false)
		return
	var cols := int(_terrain.get("cols", 0))
	var rows := int(_terrain.get("rows", 0))
	if cols < 2 or rows < 2:
		EtheriaAudio.set_water_ambience(self, false)
		return
	var width := float(_terrain.get("width", 0.0))
	var height := float(_terrain.get("height", 0.0))
	var cell_width := width / float(cols - 1)
	var cell_height := height / float(rows - 1)
	var center_col := roundi((_camera_target.x / width + 0.5) * float(cols - 1))
	var center_row := roundi((_camera_target.z / height + 0.5) * float(rows - 1))
	var radius := clampi(roundi(_camera_size * 0.42 / maxf(minf(cell_width, cell_height), 1.0)), 6, 80)
	var stride := maxi(1, int(radius / 16))
	var flows: PackedByteArray = _terrain.get("river_flow", PackedByteArray())
	var lakes: PackedByteArray = _terrain.get("lake_mask", PackedByteArray())
	var best_distance := INF
	var best_position := Vector3.ZERO
	for offset_row in range(-radius, radius + 1, stride):
		var row := clampi(center_row + offset_row, 0, rows - 1)
		for offset_col in range(-radius, radius + 1, stride):
			var col := clampi(center_col + offset_col, 0, cols - 1)
			var index := row * cols + col
			if index >= flows.size() or index >= lakes.size(): continue
			if lakes[index] != 1 and int(flows[index]) < 72: continue
			var distance := float(offset_col * offset_col + offset_row * offset_row)
			if distance >= best_distance: continue
			best_distance = distance
			var world_x := float(col) / float(cols - 1) * width - width * 0.5
			var world_z := float(row) / float(rows - 1) * height - height * 0.5
			best_position = Vector3(world_x, _height_at_world(world_x, world_z) + 4.0, world_z)
	EtheriaAudio.set_water_ambience(self, best_distance < INF, best_position)

func _rescale_labels() -> void:
	if is_instance_valid(_points_component):
		_points_component.call("rescale_labels", _zoom)
	if is_instance_valid(_entities_component):
		_entities_component.call("rescale_labels", _zoom)

func _clamp_camera_target() -> void:
	if _map_config.is_empty(): return
	var map_width := float(_map_config.get("width", 80000.0))
	var map_height := float(_map_config.get("height", 80000.0))
	var half_z := _camera_size * 0.60
	var half_x := _camera_size * get_viewport().get_visible_rect().size.x / maxf(get_viewport().get_visible_rect().size.y, 1.0) * 0.52
	_camera_target.x = clampf(_camera_target.x, minf(0.0, -map_width * 0.5 + half_x), maxf(0.0, map_width * 0.5 - half_x))
	_camera_target.z = clampf(_camera_target.z, minf(0.0, -map_height * 0.5 + half_z), maxf(0.0, map_height * 0.5 - half_z))

func _update_visible_chunks(force: bool = false) -> void:
	if _terrain.is_empty() or _camera == null or not is_instance_valid(_chunk_manager): return
	_update_entity_visibility()
	_chunk_manager.call("update_visible", _camera_target, _zoom, force)
	_sync_terrain_chunk_requests()
	_build_region_borders()
	_build_decorations()

func _realtime_subscription_bounds() -> Dictionary:
	var bounds: Dictionary = _aoi_bounds.duplicate()
	if bounds.is_empty(): return bounds
	var width := float(_map_config.get("width", 80000.0))
	var height := float(_map_config.get("height", 80000.0))
	var cols := maxi(int(_terrain.get("cols", 1200)), 2)
	var rows := maxi(int(_terrain.get("rows", 1200)), 2)
	var sector_width := width / float(cols - 1) * 64.0
	var sector_height := height / float(rows - 1) * 64.0
	var sectors_x := ceili((float(bounds.maxX) - float(bounds.minX)) / sector_width) + 1
	var sectors_y := ceili((float(bounds.maxY) - float(bounds.minY)) / sector_height) + 1
	if sectors_x * sectors_y <= 144: return bounds
	# Keep live AOI subscriptions under the server's 144-sector budget at
	# strategic zoom levels. The REST viewport still covers the full screen.
	var half_width := sector_width * 4.0
	var half_height := sector_height * 4.0
	return {
		"minX": clampf(_camera_target.x - half_width, -width * 0.5, width * 0.5),
		"minY": clampf(_camera_target.z - half_height, -height * 0.5, height * 0.5),
		"maxX": clampf(_camera_target.x + half_width, -width * 0.5, width * 0.5),
		"maxY": clampf(_camera_target.z + half_height, -height * 0.5, height * 0.5),
	}

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_pointer_dragging = true; _pointer_start = event.position; _last_pointer = event.position; _drag_distance = 0
			else:
				_pointer_dragging = false
				if _drag_distance < 8.0: _select_at(event.position)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(_zoom * 1.2)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(_zoom / 1.2)
	elif event is InputEventMouseMotion and _pointer_dragging:
		_drag_distance += event.relative.length()
		_pan(event.relative)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position; _touch_moved[event.index] = 0.0
			if _touches.size() == 2:
				_touch_gesture_pinching = true
				_touch_pending_pan.clear()
				var points: Array = _touches.values(); _last_pinch = points[0].distance_to(points[1])
		else:
			if not _touch_gesture_pinching and _touches.size() == 1 and float(_touch_moved.get(event.index, 0.0)) < 14.0: _select_at(event.position)
			_touches.erase(event.index); _touch_moved.erase(event.index); _touch_pending_pan.erase(event.index); _last_pinch = 0
			if _touches.is_empty(): _touch_gesture_pinching = false
	elif event is InputEventScreenDrag and _touches.has(event.index):
		var old_points: Array = _touches.values()
		var old_distance: float = old_points[0].distance_to(old_points[1]) if old_points.size() >= 2 else 0.0
		_touches[event.index] = event.position
		var new_points: Array = _touches.values()
		if new_points.size() >= 2:
			var new_distance: float = new_points[0].distance_to(new_points[1])
			if old_distance > 1 and new_distance > 1: _set_zoom(_zoom * new_distance / old_distance)
			_last_pinch = new_distance
		else:
			var moved_before := float(_touch_moved.get(event.index, 0.0))
			var pending_pan: Vector2 = _touch_pending_pan.get(event.index, Vector2.ZERO)
			var moved_after: float = moved_before + event.relative.length()
			_touch_moved[event.index] = moved_after
			if moved_after >= 14.0:
				_pan(pending_pan + event.relative if moved_before < 14.0 else event.relative)
				_touch_pending_pan.erase(event.index)
			else:
				_touch_pending_pan[event.index] = pending_pan + event.relative

func _pan(relative: Vector2) -> void:
	var scale := _camera_size / maxf(get_viewport().get_visible_rect().size.y, 1.0)
	# Convert screen drag to movement on the horizontal world plane. Screen Y grows
	# downwards, while Camera3D's up basis points upwards, so the vertical term has
	# the opposite sign from the horizontal drag term. Normalize the projected
	# basis vectors so the map follows the pointer at the same speed in both axes.
	var right := Vector3(_camera.global_basis.x.x, 0.0, _camera.global_basis.x.z)
	var up := Vector3(_camera.global_basis.y.x, 0.0, _camera.global_basis.y.z)
	var right_length_sq := maxf(right.length_squared(), 0.0001)
	var up_length_sq := maxf(up.length_squared(), 0.0001)
	var world_delta := -relative.x * right / right_length_sq + relative.y * up / up_length_sq
	_camera_target.x += world_delta.x * scale
	_camera_target.z += world_delta.z * scale
	_clamp_camera_target()
	_update_camera()
	_update_visible_chunks()
	if is_instance_valid(_aoi_debounce_timer): _aoi_debounce_timer.start()

func _set_zoom(value: float) -> void:
	_zoom = clampf(value, _zoom_min, _zoom_max)
	_update_camera()
	_update_visible_chunks()
	if is_instance_valid(_aoi_debounce_timer): _aoi_debounce_timer.start()

func _select_at(screen_position: Vector2) -> void:
	var selected := false
	if is_instance_valid(_entities_component):
		selected = bool(_entities_component.call("select_at", screen_position))
	if not selected and is_instance_valid(_points_component) and _points_component.has_method("select_at"):
		selected = bool(_points_component.call("select_at", screen_position, _camera))
	if not selected:
		_last_selected_map_target.clear()
		selection_cleared.emit()

func _update_entity_visibility() -> void:
	if is_instance_valid(_entities_component):
		_entities_component.call("update_visibility")

func _build_city_markers() -> void:
	if is_instance_valid(_entities_component):
		_entities_component.call("build_cities", _cities)

func _build_camp_markers() -> void:
	if is_instance_valid(_entities_component):
		_entities_component.call("build_camps", _camps)

func _build_movements() -> void:
	if is_instance_valid(_entities_component):
		_entities_component.call("build_movements", _movements)
func _process(delta: float) -> void:
	if _terrain.is_empty(): return
	_water_clock += delta
	if _water_clock > 0.5:
		_water_clock = 0.0
		_update_water_materials()
	_update_moving_units()
	_weather_component.call("set_context", _weather_context())
	_weather_component.call("update_weather", delta)
	_update_visible_chunks()
	_performance_metrics_clock += delta
	if _performance_metrics_clock >= 0.5:
		_performance_metrics_clock = 0.0
		_record_worldmap_metrics()

func _record_worldmap_metrics() -> void:
	var diagnostics := get_node_or_null("/root/EtheriaPerformance") if is_inside_tree() else null
	if diagnostics == null:
		return
	diagnostics.call("set_gauge", "worldmap.entities.cities", float(_cities.size()))
	diagnostics.call("set_gauge", "worldmap.entities.camps", float(_camps.size()))
	diagnostics.call("set_gauge", "worldmap.entities.movements", float(_movements.size()))
	diagnostics.call("set_gauge", "worldmap.terrain.chunk_requests_queued", float(_terrain_chunk_queue.size()))
	diagnostics.call("set_gauge", "worldmap.terrain.chunk_requests_inflight", float(_terrain_chunk_inflight.size()))
	diagnostics.call("set_gauge", "worldmap.camera.zoom", _zoom)
	diagnostics.call("set_gauge", "worldmap.camera.target_x", _camera_target.x)
	diagnostics.call("set_gauge", "worldmap.camera.target_y", _camera_target.z)
	if is_instance_valid(_chunk_manager):
		diagnostics.call("set_gauge", "worldmap.terrain.visible_chunks", float((_chunk_manager.call("get_visible_chunk_keys") as Dictionary).size()))
		diagnostics.call("set_gauge", "worldmap.terrain.integrated_chunks", float((_chunk_manager.call("get_chunk_nodes") as Dictionary).size()))
		diagnostics.call("set_gauge", "worldmap.terrain.active_lod", float(_chunk_manager.call("get_active_lod_step")))

func _update_water_materials() -> void:
	if is_instance_valid(_weather_component) and is_instance_valid(_chunk_manager):
		_weather_component.call("update_water_materials", _chunk_manager.call("get_chunk_nodes"))

func _update_moving_units() -> void:
	if is_instance_valid(_entities_component):
		_entities_component.call("update_moving_units")
func _build_roads() -> void:
	if is_instance_valid(_roads_component):
		_roads_component.call("set_roads", _roads, Callable(self, "_height_at_world"))

func _build_region_labels() -> void:
	if is_instance_valid(_points_component):
		_points_component.call("set_regions", _regions, Callable(self, "_height_at_world"))

func _build_pois() -> void:
	if is_instance_valid(_points_component):
		_points_component.call("set_points", _pois, Callable(self, "_height_at_world"))

func _build_decorations(force: bool = false) -> void:
	if not is_instance_valid(_vegetation_component): return
	var nature_limit := EtheriaGraphics.get_nature_limit() if is_instance_valid(EtheriaGraphics) else 180
	_vegetation_component.call(
		"update",
		_terrain,
		_decorations,
		Vector2(_camera_target.x, _camera_target.z),
		_zoom,
		_graphics_quality,
		nature_limit,
		Callable(self, "_height_at_world"),
		Callable(self, "_instantiate_asset"),
		force
	)
func _on_weather_status_changed(message: String, is_error: bool) -> void:
	map_status_changed.emit(message, is_error)

func _on_entity_selected(entity: Dictionary) -> void:
	if str(entity.get("kind", "")) == "cluster":
		_camera_target.x = float(entity.get("posX", _camera_target.x))
		_camera_target.z = float(entity.get("posY", _camera_target.z))
		_set_zoom(_zoom * 1.7)
		if is_instance_valid(_aoi_debounce_timer): _aoi_debounce_timer.start()
		entity_selected.emit(entity)
		return
	var kind := str(entity.get("kind", ""))
	if kind in ["city", "poi"]:
		_last_selected_map_target = {"kind": kind, "id": str(entity.get("id", "")), "name": str(entity.get("name", "Ubicación"))}
	else:
		_last_selected_map_target.clear()
	entity_selected.emit(entity)

func _on_entity_selection_cleared() -> void:
	_last_selected_map_target.clear()
	selection_cleared.emit()

func _weather_context() -> Dictionary:
	var cloud_shadows: Dictionary = _chunk_manager.call("get_cloud_shadow_materials") if is_instance_valid(_chunk_manager) else {}
	var chunks: Dictionary = _chunk_manager.call("get_chunk_nodes") if is_instance_valid(_chunk_manager) else {}
	var terrain_sampler := Callable()
	if is_instance_valid(_chunk_manager) and _chunk_manager.has_method("sample_terrain_at_world"):
		terrain_sampler = Callable(_chunk_manager, "sample_terrain_at_world")
	return {"world_id": _world_id, "season": _season, "terrain": _terrain, "terrain_sampler": terrain_sampler, "camera_target": _camera_target, "camera_basis": _camera.global_basis if is_instance_valid(_camera) else Basis.IDENTITY, "zoom": _zoom, "camera_size": _camera_size, "graphics_quality": _graphics_quality, "environment": _environment, "sky_rig": _sky_rig, "sun": _sun, "terrain_cloud_shadow_materials": cloud_shadows, "chunk_nodes": chunks}

func _parse_http_date(value: String) -> float:
	if value.is_empty(): return 0.0
	var comma := value.find(",")
	if comma < 0: return float(Time.get_unix_time_from_datetime_string(value))
	var parts := value.substr(comma + 1).strip_edges().split(" ", false)
	if parts.size() < 4: return 0.0
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var month := months.find(parts[1]) + 1
	if month <= 0: return 0.0
	var iso := "%s-%02d-%02dT%sZ" % [parts[2], month, int(parts[0]), parts[3]]
	return float(Time.get_unix_time_from_datetime_string(iso))

func _response_header(headers: PackedStringArray, header_name: String) -> String:
	for header in headers:
		var separator := header.find(":")
		if separator < 0: continue
		if header.substr(0, separator).strip_edges().to_lower() == header_name.to_lower():
			return header.substr(separator + 1).strip_edges()
	return ""

func _build_region_borders(force: bool = false) -> void:
	if not is_instance_valid(_points_component): return
	_points_component.call(
		"set_region_borders",
		_region_ids,
		_region_map,
		_terrain,
		Vector2(_camera_target.x, _camera_target.z),
		_camera_size,
		get_viewport().get_visible_rect().size,
		_zoom,
		Callable(self, "_height_at_world"),
		force
	)
func _instantiate_asset(path: String) -> Node3D:
	var runtime_path := VOXEL_ASSETS.optimized_runtime_model(path)
	if not ResourceLoader.exists(runtime_path): return null
	var scene := load(runtime_path) as PackedScene
	if scene == null: return null
	return scene.instantiate() as Node3D

func _height_at_world(x: float, z: float) -> float:
	if _terrain.is_empty(): return 0.0
	if is_instance_valid(_chunk_manager): return float(_chunk_manager.call("height_at_world", x, z))
	return 0.0

