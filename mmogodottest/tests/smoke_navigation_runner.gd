extends Node

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	EtheriaAPI.base_url = "http://127.0.0.1:1"
	EtheriaAPI.session_cookie = ""
	if not EtheriaAPI.should_restore_session(true) or EtheriaAPI.should_restore_session(false):
		push_error("Session restoration did not distinguish browser-managed cookies from an empty native session.")
		get_tree().quit(1)
		return
	EtheriaAPI.session_cookie = "etheria_session=smoke"
	if not EtheriaAPI.should_restore_session(false):
		push_error("Native session restoration did not use the saved session cookie.")
		get_tree().quit(1)
		return
	EtheriaAPI.session_cookie = ""
	if not EtheriaAPI.should_retry_request(HTTPClient.METHOD_GET, HTTPRequest.RESULT_TIMEOUT, 0, 0, 2):
		push_error("A timed-out safe GET should be retried.")
		get_tree().quit(1)
		return
	if not EtheriaAPI.should_retry_request(HTTPClient.METHOD_GET, HTTPRequest.RESULT_SUCCESS, 503, 0, 2):
		push_error("A transient server error on a safe GET should be retried.")
		get_tree().quit(1)
		return
	if EtheriaAPI.should_retry_request(HTTPClient.METHOD_GET, HTTPRequest.RESULT_SUCCESS, 401, 0, 2):
		push_error("An authentication error should not be retried.")
		get_tree().quit(1)
		return
	if EtheriaAPI.should_retry_request(HTTPClient.METHOD_GET, HTTPRequest.RESULT_SUCCESS, 429, 0, 2):
		push_error("A rate-limited GET should wait for an explicit numeric Retry-After before retrying.")
		get_tree().quit(1)
		return
	if not EtheriaAPI.should_retry_request(HTTPClient.METHOD_GET, HTTPRequest.RESULT_SUCCESS, 429, 0, 2, true):
		push_error("A rate-limited GET with an explicit Retry-After should be eligible for a bounded retry.")
		get_tree().quit(1)
		return
	if EtheriaAPI.should_retry_request(HTTPClient.METHOD_POST, HTTPRequest.RESULT_TIMEOUT, 0, 0, 2):
		push_error("A mutating request must not be retried automatically.")
		get_tree().quit(1)
		return
	if EtheriaAPI.should_retry_request(HTTPClient.METHOD_GET, HTTPRequest.RESULT_TIMEOUT, 0, 2, 2):
		push_error("A safe GET must stop after its configured retry budget.")
		get_tree().quit(1)
		return
	var crest_config := {"shape": "heater", "primaryColor": "#24472e", "secondaryColor": "#be9a42", "symbol": "wolf", "pattern": "quartered"}
	var crest := EtheriaHeraldry.emblem_texture(crest_config, "smoke-user", "shield", 128)
	var banner := EtheriaHeraldry.emblem_texture(crest_config, "smoke-user", "city-banner", 128)
	if crest == null or banner == null or crest.get_width() != 128 or banner.get_width() != 128:
		push_error("Heraldry renderer did not create shield and city banner textures.")
		get_tree().quit(1)
		return
	var app_scene := load("res://app/app.tscn") as PackedScene
	if app_scene == null:
		push_error("Application scene could not be loaded.")
		get_tree().quit(1)
		return
	var app := app_scene.instantiate()
	get_tree().root.add_child(app)
	var unit_requirements := {"CAVALRY": "HORSE_BREEDING", "SIEGE": "SIEGE_ENGINEERING", "CROSSBOWMAN": "REINFORCED_BOWS", "CATAPULT": "SIEGE_ENGINEERING"}
	var unit_catalog := {}
	for unit_type in ["WARRIOR", "ARCHER", "PIKEMAN", "CROSSBOWMAN", "CAVALRY", "SPY", "SIEGE", "CATAPULT"]:
		var required_tech: Variant = unit_requirements.get(unit_type, null)
		var stats := {"attack": 18, "defense": 15, "hp": 120, "speed": 160, "carry": 20, "armorPenetration": 0}
		unit_catalog[unit_type] = {
			"type": unit_type, "unlocked": required_tech == null, "requiredTechId": required_tech,
			"stats": stats, "costPerUnit": {"gold": 20, "wood": 30, "stone": 0, "food": 10, "gems": 0},
			"baseTrainingTimeSeconds": 30
		}
	var city := {
		"id": "smoke-city", "worldId": "smoke-world", "userId": "smoke-user", "name": "Aldea de prueba", "race": "HUMAN",
		"resources": {"gold": 300, "wood": 250, "stone": 125, "food": 420, "gems": 4},
		"maxGold": 1000, "maxWood": 1000, "maxStone": 600, "maxFood": 800,
		"production": {"goldPerHour": 25, "woodPerHour": 30, "stonePerHour": 8, "foodPerHour": 40},
		"buildings": [
			{"id": "smoke-building", "type": "TOWN_HALL", "level": 2, "positionX": 10, "positionY": 10},
			{"id": "smoke-mine", "type": "GOLD_MINE", "level": 1, "positionX": 5, "positionY": 0}
		],
		"buildingAvailability": [
			{"type": "TOWN_HALL", "status": "BUILT", "state": "OPERATIONAL", "lifecycle": "BUILT", "buildingId": "smoke-building", "level": 2},
			{"type": "GOLD_MINE", "status": "UPGRADING", "state": "UPGRADING", "lifecycle": "BUILT", "buildingId": "smoke-mine", "level": 1, "targetLevel": 2},
			{"type": "LUMBER_MILL", "status": "BLOCKED", "state": "UNBUILT", "lifecycle": "UNBUILT", "reason": "NO_SPACE", "suggestedPosition": null},
			{"type": "QUARRY", "status": "AVAILABLE", "state": "UNBUILT", "lifecycle": "UNBUILT", "reason": null, "cost": {"gold": 10, "wood": 10, "stone": 10, "food": 10, "gems": 0}, "suggestedPosition": {"x": 0, "y": 0}}
		],
		"buildQueues": [{"id": "smoke-queue", "buildingId": "smoke-mine", "buildingType": "GOLD_MINE", "targetLevel": 2, "completesAt": "2099-10-09T02:00:00Z", "isComplete": false}],
		"units": [{"id": "smoke-unit", "type": "WARRIOR", "count": 34}, {"id": "smoke-spy", "type": "SPY", "count": 3}],
		"unitCatalog": unit_catalog,
		"trainingQueues": []
	}
	var snapshot := {
		"city": city,
		"researchQueue": [],
		"techs": {
			"techs": [
				{"techId": "COLLECTION_EFFICIENT_I", "name": "Recolección eficiente I", "description": "Mejora la producción.", "category": "ECONOMY", "currentLevel": 0, "maxLevel": 3, "prerequisites": [], "effects": [], "nextLevelCost": {"gold": 100, "wood": 20, "stone": 0, "food": 10}, "nextLevelTime": 120, "canResearch": true, "researchBlockedReason": null},
				{"techId": "COLLECTION_EFFICIENT_II", "name": "Recolección eficiente II", "description": "Continúa la mejora.", "category": "ECONOMY", "currentLevel": 0, "maxLevel": 3, "prerequisites": ["COLLECTION_EFFICIENT_I"], "effects": [], "nextLevelCost": {"gold": 200}, "nextLevelTime": 240, "canResearch": false, "researchBlockedReason": "PREREQUISITE_MISSING"}
			],
			"researchQueue": [{"id": "smoke-research", "techId": "WARTIME_ECONOMY", "targetLevel": 1, "completesAt": "2099-10-09T02:00:00Z", "isComplete": false}]
		}
	}
	app.set("_player", {"id": "smoke-user", "name": "Smoke"})
	app.set("_active_city_id", "smoke-city")
	app.set("_active_world_id", "smoke-world")
	app.set("_pending_snapshot", snapshot)
	app.set("_pending_layout", {})
	var banned_copy := str(app.call("_format_error", {"error": "banned", "reason": "Revisión de prueba", "bannedUntil": null}, "fallback"))
	if not banned_copy.contains("suspendida") or not banned_copy.contains("Revisión de prueba"):
		push_error("Banned-account response was not converted into a readable explanation.")
		get_tree().quit(1)
		return
	app.call("_show_world_select", [{
		"id": "smoke-world", "slug": "smoke", "name": "Reino de prueba",
		"description": "Un mundo persistente para validar la selección.", "status": "ACTIVE",
		"playerCount": 12, "sortOrder": 0, "currentSeason": "WINTER"
	}])
	var auth_screen := app.get("_auth_screen") as Control
	if auth_screen == null or not auth_screen.has_signal("auth_submitted") or not auth_screen.has_signal("world_bootstrap_requested") or not auth_screen.is_connected("auth_submitted", Callable(app, "_submit_auth")) or not auth_screen.is_connected("world_bootstrap_requested", Callable(app, "_confirm_world_and_race")):
		push_error("AuthScreen is not wired to the application API coordinator.")
		get_tree().quit(1)
		return
	var world_detail := auth_screen.call("get_world_detail_label") as Label if auth_screen != null else null
	if world_detail == null or not world_detail.text.contains("12 ciudades") or not world_detail.text.contains("Invierno") or not world_detail.text.contains("mundo persistente"):
		push_error("World selection did not show its API description, city population and current season.")
		get_tree().quit(1)
		return
	app.call("_show_game", snapshot, {})
	await get_tree().process_frame
	await get_tree().process_frame
	var game_shell := app.get("_game_shell") as Control
	if game_shell == null or game_shell.get_node_or_null("WorldLayer/ViewportHost/GameViewport/SceneSlot") == null or game_shell.get_node_or_null("HudLayer/VillageHUD") == null or game_shell.get_node_or_null("ModalLayer") == null:
		push_error("The reusable game shell is missing its renderer, HUD or modal layer.")
		get_tree().quit(1)
		return
	var quarry_marker := game_shell.find_child("Edificio · Cantera · AVAILABLE", true, false) as Node3D
	if quarry_marker == null:
		push_error("The village did not render an available unbuilt quarry from the server snapshot.")
		get_tree().quit(1)
		return
	var quarry_data: Dictionary = (quarry_marker.get_node("SelectionArea") as StaticBody3D).get_meta("building_data", {})
	app.call("_on_building_selected", quarry_data, false)
	var unbuilt_panel := app.get("_building_panel") as Control
	var construction_options := unbuilt_panel.find_child("UnbuiltConstructionOptions", true, false) as Button if unbuilt_panel != null else null
	if construction_options == null:
		push_error("Selecting an unbuilt building did not open its construction information panel.")
		get_tree().quit(1)
		return
	construction_options.emit_signal("pressed")
	await get_tree().process_frame
	var city_overview := app.get("_building_panel") as Control
	var available_construction := _find_label_with_text(city_overview, "Cantera · No construido · Disponible")
	var blocked_construction := _find_label_with_text(city_overview, "Aserradero · No construido · Bloqueado: Sin espacio libre")
	if available_construction == null or blocked_construction == null:
		if city_overview != null:
			for label_value in city_overview.find_children("*", "Label", true, false):
				print("Construction overview label: ", (label_value as Label).text)
		push_error("The unbuilt building panel did not route into the existing available/blocked construction controls.")
		get_tree().quit(1)
		return
	app.call("_clear_building_selection")
	await get_tree().process_frame
	var map_button := game_shell.find_child("HUD · map", true, false) as Button
	if map_button == null:
		push_error("The map HUD button is missing from the running game shell.")
		get_tree().quit(1)
		return
	var map_click := InputEventMouseButton.new()
	map_click.button_index = MOUSE_BUTTON_LEFT
	map_click.button_mask = MOUSE_BUTTON_MASK_LEFT
	map_click.pressed = true
	map_click.position = map_button.get_global_rect().get_center()
	get_viewport().push_input(map_click, true)
	map_click = map_click.duplicate() as InputEventMouseButton
	map_click.pressed = false
	map_click.button_mask = 0
	get_viewport().push_input(map_click, true)
	await get_tree().process_frame
	if str(game_shell.call("get_view_mode")) != "world_map":
		push_error("A real pointer click did not activate the map HUD button through the layered game viewport.")
		get_tree().quit(1)
		return
	var village_button := game_shell.find_child("HUD · village", true, false) as Button
	var village_click := InputEventMouseButton.new()
	village_click.button_index = MOUSE_BUTTON_LEFT
	village_click.button_mask = MOUSE_BUTTON_MASK_LEFT
	village_click.pressed = true
	village_click.position = village_button.get_global_rect().get_center()
	get_viewport().push_input(village_click, true)
	village_click = village_click.duplicate() as InputEventMouseButton
	village_click.pressed = false
	village_click.button_mask = 0
	get_viewport().push_input(village_click, true)
	await get_tree().process_frame
	if str(game_shell.call("get_view_mode")) != "village":
		push_error("A real pointer click did not return from the map to the village HUD button.")
		get_tree().quit(1)
		return
	var viewport := app.get("_game_viewport") as SubViewport
	if viewport == null or viewport.get_child_count() != 1 or str(viewport.get_child(0).name) != "SceneSlot":
		push_error("The game viewport does not contain the persistent SceneSlot layer.")
		get_tree().quit(1)
		return
	var scene_slot := viewport.get_child(0) as Node3D
	if scene_slot.get_child_count() != 1:
		push_error("Village view was not mounted in the game SceneSlot.")
		get_tree().quit(1)
		return
	app.call("_open_city_overview")
	await get_tree().process_frame
	var overview := app.get("_building_panel") as PanelContainer
	if overview == null:
		push_error("City tab did not open the city overview panel.")
		get_tree().quit(1)
		return
	var city_queue_timer := overview.find_child("Actualización de colas de ciudad", true, false) as Timer
	if city_queue_timer == null or city_queue_timer.is_stopped() or not overview.is_connected("queue_refresh_requested", Callable(app, "_refresh_city_overview_queues")):
		push_error("City queues did not start their server-clock countdown and refresh hook.")
		get_tree().quit(1)
		return
	var city_clock_offset := float(overview.get("_clock_offset_seconds"))
	overview.set("_completion_refresh_grace_msec", 0)
	overview.set("_clock_offset_seconds", 4000000000.0)
	overview.queue_refresh_requested.disconnect(Callable(app, "_refresh_city_overview_queues"))
	overview.call("_update_queue_countdowns")
	var city_expiry_requested_server_check := bool(overview.get("_queue_refresh_pending"))
	overview.queue_refresh_requested.connect(Callable(app, "_refresh_city_overview_queues"))
	overview.set("_clock_offset_seconds", city_clock_offset)
	overview.call("resume_queue_clock")
	if not city_expiry_requested_server_check:
		push_error("City countdown expiry did not request a server confirmation.")
		get_tree().quit(1)
		return
	var labels := overview.find_children("*", "Label", true, false)
	var buttons := overview.find_children("*", "Button", true, false)
	var portrait_nodes := overview.find_children("Retrato *", "TextureRect", true, false)
	var has_resources := false
	var has_building := false
	var has_blocked_building := false
	var has_available_building := false
	var has_operational_building := false
	var has_upgrading_building := false
	var has_build_cost_position := false
	for label_variant in labels:
		var label := label_variant as Label
		if label.text == "RECURSOS Y PRODUCCIÓN": has_resources = true
		if label.text.contains("Ayuntamiento · Nv 2"): has_building = true
		if label.text.contains("Aserradero · No construido · Bloqueado: Sin espacio libre"): has_blocked_building = true
		if label.text.contains("Cantera · No construido · Disponible"): has_available_building = true
		if label.text.contains("Ayuntamiento · Nv 2 · Operativo"): has_operational_building = true
		if label.text.contains("Mina de oro · Nv 1 · En mejora a Nv 2"): has_upgrading_building = true
		if label.text.contains("Costo: Oro 10") and label.text.contains("Posición sugerida: 0, 0"): has_build_cost_position = true
	var has_manage_button := false
	var has_cancel_button := false
	var has_unit_count := false
	var open_recruit_button: Button
	var build_button: Button
	var portraits_loaded := portrait_nodes.size() == 8
	for portrait_variant in portrait_nodes:
		if (portrait_variant as TextureRect).texture == null: portraits_loaded = false
	for button_variant in buttons:
		var button := button_variant as Button
		if button.text == "Gestionar": has_manage_button = true
		if button.text == "Cancelar": has_cancel_button = true
		if button.text == "Abrir reclutamiento de tropas": open_recruit_button = button
		if button.text == "Construir": build_button = button
	for label_variant in labels:
		if (label_variant as Label).text.contains("Guerrero · 34"): has_unit_count = true
	if not has_resources or not has_building or not has_blocked_building or not has_available_building or not has_operational_building or not has_upgrading_building or not has_build_cost_position or not has_manage_button or not has_cancel_button or open_recruit_button == null or build_button == null or not has_unit_count or not portraits_loaded:
		push_error("City overview is missing resources, authoritative building states/cost/position, unit portraits/counts, construction, training entry or queue controls (resources=%s building=%s blocked=%s available=%s operational=%s upgrading=%s cost_position=%s manage=%s cancel=%s recruit_entry=%s build=%s unit_count=%s portraits=%s)." % [str(has_resources), str(has_building), str(has_blocked_building), str(has_available_building), str(has_operational_building), str(has_upgrading_building), str(has_build_cost_position), str(has_manage_button), str(has_cancel_button), str(open_recruit_button != null), str(build_button != null), str(has_unit_count), str(portraits_loaded)])
		get_tree().quit(1)
		return
	build_button.pressed.emit()
	var actions: Dictionary = app.get("_request_actions")
	var build_create_sent := false
	for action_variant in actions.values():
		if str(action_variant) == "build_create": build_create_sent = true
	if not build_create_sent:
		push_error("Building creation did not reach its city API request handler.")
		get_tree().quit(1)
		return
	open_recruit_button.pressed.emit()
	await get_tree().process_frame
	var recruit_panel := app.get("_building_panel") as PanelContainer
	if recruit_panel == null or not recruit_panel.has_signal("training_requested") or not recruit_panel.is_connected("training_requested", Callable(app, "_request_unit_training")):
		push_error("City overview did not open the troop recruitment modal with its API action connected.")
		get_tree().quit(1)
		return
	var train_button := recruit_panel.find_child("Reclutar · WARRIOR", true, false) as Button
	var locked_unit_button := recruit_panel.find_child("Reclutar · CROSSBOWMAN", true, false) as Button
	var server_stats_visible := false
	for label_variant in recruit_panel.find_children("Stats · *", "Label", true, false):
		if (label_variant as Label).text.contains("ATQ 18 · DEF 15 · PV 120"):
			server_stats_visible = true
	if train_button == null or train_button.disabled or locked_unit_button == null or not locked_unit_button.disabled or not server_stats_visible:
		push_error("Recruitment must display server unit stats, allow baseline units and keep technology-locked units disabled.")
		get_tree().quit(1)
		return
	train_button.pressed.emit()
	actions = app.get("_request_actions")
	var training_sent := false
	for action_variant in actions.values():
		if str(action_variant) == "train": training_sent = true
	if not training_sent:
		push_error("Troop training did not reach its city API request handler.")
		get_tree().quit(1)
		return
	app.call("_set_game_view", "world_map")
	await get_tree().process_frame
	await get_tree().process_frame
	scene_slot = viewport.get_child(0) as Node3D
	if scene_slot.get_child_count() != 1 or str(scene_slot.get_child(0).name) != "WorldMap3D":
		var mounted_names := PackedStringArray()
		for mounted_child in scene_slot.get_children(): mounted_names.append(str(mounted_child.name))
		push_error("Map tab did not switch the SceneSlot to WorldMap3D (mode=%s child_count=%d children=%s)." % [str(app.get("_view_mode")), scene_slot.get_child_count(), ",".join(mounted_names)])
		get_tree().quit(1)
		return
	var world_map := scene_slot.get_child(0)
	if str(world_map.get("_world_id")) != "smoke-world" or str(world_map.get("_city_id")) != "smoke-city":
		push_error("Map scene did not receive the active world and city IDs.")
		get_tree().quit(1)
		return
	world_map.set("_cities", [{"id": "smoke-map-city", "userId": "smoke-user", "worldId": "smoke-world", "name": "Ciudad con estandarte", "race": "HUMAN", "posX": 0, "posY": 0, "heraldry": crest_config}])
	world_map.call("_build_city_markers")
	var city_banner := world_map.find_child("Estandarte de ciudad", true, false) as Sprite3D
	if city_banner == null or city_banner.texture == null:
		push_error("World map city marker did not render its heraldic banner.")
		get_tree().quit(1)
		return
	var snapshot_timer := app.get("_snapshot_refresh_timer") as Timer
	var movement_timer := world_map.find_child("Actualizar viewport estratégico", true, false) as Timer
	if not world_map.has_method("_refresh_movements") or snapshot_timer == null or snapshot_timer.is_stopped() or movement_timer == null or movement_timer.is_stopped():
		push_error("Refresh timers failed: map method=%s, city timer=%s, movement timer=%s" % [str(world_map.has_method("_refresh_movements")), str(snapshot_timer != null and not snapshot_timer.is_stopped()), str(movement_timer != null and not movement_timer.is_stopped())])
		get_tree().quit(1)
		return
	app.call("_show_game", snapshot, {})
	await get_tree().process_frame
	await get_tree().process_frame
	viewport = app.get("_game_viewport") as SubViewport
	scene_slot = viewport.get_child(0) as Node3D
	world_map = scene_slot.get_child(0)
	if str(app.get("_view_mode")) != "world_map" or str(world_map.name) != "WorldMap3D":
		push_error("Refreshing the city snapshot unexpectedly switched the player away from the world map.")
		get_tree().quit(1)
		return
	app.call("_on_map_entity_selected", {"kind": "camp", "id": "smoke-camp", "name": "Guarida de prueba", "level": 2, "archetype": "RAIDERS", "estimatedPower": 150})
	await get_tree().process_frame
	var camp_panel := app.get("_building_panel") as PanelContainer
	if camp_panel == null or not camp_panel.has_method("set_camp_detail") or not camp_panel.is_connected("attack_requested", Callable(app, "_request_barbarian_attack")) or not camp_panel.is_connected("scout_requested", Callable(app, "_request_barbarian_scout")):
		push_error("Selecting a camp did not open its interactive barbarian panel.")
		get_tree().quit(1)
		return
	camp_panel.call("set_camp_detail", {"camp": {"id": "smoke-camp", "name": "Guarida de prueba", "level": 2, "archetype": "RAIDERS"}, "army": {"units": {"WARRIOR": 15}, "power": 150}, "estimatedReward": {"gold": 20, "wood": 10, "stone": 5, "food": 15}})
	app.call("_request_barbarian_attack", "smoke-camp", [{"type": "WARRIOR", "count": 2}])
	var camp_actions: Dictionary = app.get("_request_actions")
	if not camp_actions.values().has("attack_camp:smoke-camp"):
		push_error("Barbarian attack did not reach the server API request handler.")
		get_tree().quit(1)
		return
	var camp_scout_button: Button
	for button_variant in camp_panel.find_children("*", "Button", true, false):
		var button := button_variant as Button
		if button.text == "Reconocer · 1 espía" and not button.disabled: camp_scout_button = button
	if camp_scout_button == null:
		push_error("Camp panel did not expose scouting when the city has a spy.")
		get_tree().quit(1)
		return
	camp_scout_button.pressed.emit()
	var camp_scout_requested := false
	for request_action in (app.get("_request_actions") as Dictionary).values():
		if str(request_action).begins_with("scout_camp:") and str(request_action).ends_with(":smoke-camp"): camp_scout_requested = true
	if not camp_scout_requested:
		push_error("Camp reconnaissance did not reach the authenticated world scout route.")
		get_tree().quit(1)
		return
	app.call("_open_research_panel")
	await get_tree().process_frame
	var research_panel := app.get("_building_panel") as PanelContainer
	if research_panel == null or not research_panel.has_method("configure") or not research_panel.is_connected("research_requested", Callable(app, "_start_research")) or not research_panel.is_connected("queue_cancel_requested", Callable(app, "_cancel_research_queue")):
		push_error("Research tab did not open with its server actions connected.")
		get_tree().quit(1)
		return
	var research_queue_timer := research_panel.find_child("Actualización de cola de investigación", true, false) as Timer
	if research_queue_timer == null or research_queue_timer.is_stopped() or not research_panel.is_connected("queue_refresh_requested", Callable(app, "_refresh_research_panel_queues")):
		push_error("Research queue did not start its server-clock countdown and refresh hook.")
		get_tree().quit(1)
		return
	var research_clock_offset := float(research_panel.get("_clock_offset_seconds"))
	research_panel.set("_completion_refresh_grace_msec", 0)
	research_panel.set("_clock_offset_seconds", 4000000000.0)
	research_panel.queue_refresh_requested.disconnect(Callable(app, "_refresh_research_panel_queues"))
	research_panel.call("_update_queue_countdowns")
	var research_expiry_requested_server_check := bool(research_panel.get("_queue_refresh_pending"))
	research_panel.queue_refresh_requested.connect(Callable(app, "_refresh_research_panel_queues"))
	research_panel.set("_clock_offset_seconds", research_clock_offset)
	research_panel.call("resume_queue_clock")
	if not research_expiry_requested_server_check:
		push_error("Research countdown expiry did not request a server confirmation.")
		get_tree().quit(1)
		return
	app.call("_start_research", "COLLECTION_EFFICIENT_I")
	app.call("_cancel_research_queue", "smoke-research")
	var research_actions: Dictionary = app.get("_request_actions")
	var research_sent := false
	var research_cancel_sent := false
	for action_variant in research_actions.values():
		var action_kind := str(action_variant)
		if action_kind == "research": research_sent = true
		if action_kind.begins_with("cancel_research:"): research_cancel_sent = true
	if not research_sent or not research_cancel_sent:
		push_error("Research start/cancel actions did not reach the server API request handlers.")
		get_tree().quit(1)
		return
	var research_buttons := research_panel.find_children("*", "Button", true, false)
	var can_start_research := false
	for button_variant in research_buttons:
		if (button_variant as Button).text == "Investigar nivel 1" and not (button_variant as Button).disabled:
			can_start_research = true
	if not can_start_research:
		push_error("Research UI did not expose a server-approved technology for the next level.")
		get_tree().quit(1)
		return
	app.call("_open_market_panel")
	await get_tree().process_frame
	var market_panel := app.get("_building_panel") as PanelContainer
	var market_controller: Node = app.get("_market_controller")
	if market_panel == null or market_controller == null or not market_panel.has_method("set_offers") or not market_panel.has_method("set_cities") or not market_panel.has_method("set_movements") or not market_panel.is_connected("create_offer_requested", Callable(market_controller, "create_offer")) or not market_panel.is_connected("accept_offer_requested", Callable(market_controller, "accept_offer")) or not market_panel.is_connected("send_caravan_requested", Callable(market_controller, "send_caravan")):
		push_error("Market tab did not open with create/accept actions connected.")
		get_tree().quit(1)
		return
	market_panel.call("set_offers", {"offers": [{"id": "smoke-offer", "creatorCityId": "other-city", "giveResource": "wood", "giveAmount": 120, "wantResource": "gold", "wantAmount": 90, "status": "OPEN", "expiresAt": "2026-10-10T02:00:00Z"}]})
	market_panel.call("set_cities", {"cities": [{"id": "smoke-city", "name": "Aldea propia"}, {"id": "other-city", "name": "Ciudad destino"}]})
	market_panel.call("set_movements", {"movements": [{"id": "smoke-caravan", "type": "TRADE", "status": "MARCHING", "from": {"name": "Aldea propia"}, "to": {"name": "Ciudad destino"}, "arrivesAt": "2026-10-10T02:00:00Z"}]})
	market_controller.call("create_offer", {"cityId": "smoke-city", "giveResource": "wood", "giveAmount": 120, "wantResource": "gold", "wantAmount": 90})
	market_controller.call("accept_offer", "smoke-offer")
	market_controller.call("send_caravan", {"recipientCityId": "other-city", "resources": {"gold": 0, "wood": 40, "stone": 0, "food": 0, "gems": 0}})
	var market_actions: Dictionary = market_controller.get("_request_actions")
	var market_list_requested := false
	for request_action in market_actions.values():
		if str(request_action).begins_with("market_list:"): market_list_requested = true
	if not market_actions.values().has("market_create") or not market_actions.values().has("market_accept:smoke-offer") or not market_actions.values().has("caravan_send") or not market_list_requested:
		push_error("Market listing/create/accept/caravan dispatch did not reach the server API request handlers.")
		get_tree().quit(1)
		return
	app.call("_open_alliance_panel")
	await get_tree().process_frame
	var alliance_panel := app.get("_building_panel") as PanelContainer
	var alliance_controller: Node = app.get("_alliance_controller")
	if alliance_panel == null or alliance_controller == null or not alliance_panel.has_method("set_dashboard") or not alliance_panel.is_connected("create_requested", Callable(alliance_controller, "create_alliance")) or not alliance_panel.is_connected("join_requested", Callable(alliance_controller, "join_alliance")) or not alliance_panel.is_connected("contribute_requested", Callable(alliance_controller, "contribute_objective")):
		push_error("Alliance tab did not open with create, join, and objective actions connected.")
		get_tree().quit(1)
		return
	alliance_panel.call("set_dashboard", {"gate": {"allowed": true}, "membership": null, "alliances": [{"id": "smoke-alliance", "name": "Alianza de prueba", "tag": "TST"}]})
	alliance_controller.call("create_alliance", {"name": "Alianza smoke", "tag": "SMK"})
	var alliance_actions: Dictionary = alliance_controller.get("_request_actions")
	var alliance_create_requested := false
	for request_action in alliance_actions.values():
		if str(request_action).begins_with("alliance_action:") and str(request_action).ends_with(":create"): alliance_create_requested = true
	if not alliance_create_requested:
		push_error("Alliance creation did not reach its world-scoped server API handler.")
		get_tree().quit(1)
		return
	alliance_panel.call("set_dashboard", {
		"gate": {"allowed": true},
		"membership": {"id": "smoke-membership", "allianceId": "smoke-alliance", "worldId": "smoke-world", "role": "LEADER", "alliance": {"id": "smoke-alliance", "name": "Alianza de prueba", "tag": "TST", "publicIntro": "Presentación", "forumText": "Foro", "honorScore": 100, "heraldry": {"shape": "heater", "pattern": "diagonal", "symbol": "wolf", "primaryColor": "#24472e", "secondaryColor": "#be9a42"}}},
		"alliances": [{"id": "smoke-alliance", "name": "Alianza de prueba", "tag": "TST"}, {"id": "other-alliance", "name": "Otra alianza", "tag": "OTH"}],
		"members": [{"id": "smoke-membership", "userId": "smoke-user", "role": "LEADER"}, {"id": "smoke-member", "userId": "another-user", "role": "MEMBER"}],
		"diplomacy": [], "events": [], "effects": [],
		"objectives": [{"id": "smoke-objective", "title": "Almacén compartido", "summary": "Objetivo de prueba.", "target": {"gold": 800, "wood": 800, "stone": 600, "food": 800}, "progress": {"gold": 0, "wood": 0, "stone": 0, "food": 0}, "status": "ACTIVE"}]
	})
	var alliance_buttons := alliance_panel.find_children("*", "Button", true, false)
	var heraldry_button: Button
	var contribution_button: Button
	for button_variant in alliance_buttons:
		var alliance_button := button_variant as Button
		if alliance_button.text == "Guardar estandarte": heraldry_button = alliance_button
		if alliance_button.text == "Aportar": contribution_button = alliance_button
	if heraldry_button == null or contribution_button == null:
		push_error("Alliance member view did not render heraldry and objective controls.")
		get_tree().quit(1)
		return
	heraldry_button.pressed.emit()
	contribution_button.pressed.emit()
	var alliance_update_actions: Dictionary = alliance_controller.get("_request_actions")
	var heraldry_update_requested := false
	var contribution_requested := false
	for request_action in alliance_update_actions.values():
		if str(request_action).begins_with("alliance_action:") and str(request_action).ends_with(":update"): heraldry_update_requested = true
		if str(request_action).begins_with("alliance_action:") and str(request_action).ends_with(":contribute"): contribution_requested = true
	if not heraldry_update_requested or not contribution_requested:
		push_error("Alliance heraldry/objective actions did not reach the world-scoped server API handlers.")
		get_tree().quit(1)
		return
	app.call("_open_social_panel", "chat")
	await get_tree().process_frame
	await get_tree().process_frame
	var social_panel := app.get("_building_panel") as PanelContainer
	var social_controller := app.get("_social_controller") as Node
	if social_panel == null or social_controller == null or not social_panel.has_method("set_chat_messages") or not social_panel.has_method("set_mail_data") or not social_panel.has_method("set_blocks") or not social_panel.is_connected("chat_send_requested", Callable(social_controller, "send_chat")) or not social_panel.is_connected("mail_send_requested", Callable(social_controller, "send_mail")):
		push_error("Community panel did not open with chat, mail and block actions connected.")
		get_tree().quit(1)
		return
	social_panel.call("set_chat_messages", {"allianceId": null, "messages": [{"id": "smoke-chat", "senderUserId": "other-user", "senderName": "Otra persona", "message": "Mensaje de prueba", "createdAt": "2026-10-09T02:00:00Z"}]})
	social_panel.call("set_cities", {"cities": [{"id": "smoke-city", "userId": "smoke-user", "name": "Aldea propia"}, {"id": "other-city", "userId": "other-user", "name": "Ciudad destino"}]})
	app.call("_load_social_chat", "GLOBAL")
	app.call("_send_social_chat", {"channel": "GLOBAL", "message": "Hola mundo"})
	social_panel.call("_set_mode", "mail")
	social_panel.call("set_mail_data", {"inbox": [{"id": "smoke-mail", "senderUserId": "other-user", "subject": "Hola", "body": "Correo de prueba", "createdAt": "2026-10-09T02:00:00Z", "readAt": null}], "sent": [], "unreadCount": 1})
	app.call("_send_social_mail", {"recipientCityId": "other-city", "subject": "Hola", "body": "Mensaje de prueba"})
	app.call("_mark_social_mail_read", "smoke-mail")
	social_panel.call("_set_mode", "blocked")
	social_panel.call("set_blocks", {"blocks": [{"blockedUserId": "other-user", "blockedName": "Otra persona"}]})
	app.call("_load_social_blocks")
	app.call("_block_social_user", "other-user")
	app.call("_unblock_social_user", "other-user")
	var social_actions: Dictionary = social_controller.get("_request_actions")
	var social_chat_load_requested := false
	for request_action in social_actions.values():
		if str(request_action).begins_with("social_chat:"): social_chat_load_requested = true
	if not social_chat_load_requested or not social_actions.values().has("social_send_chat:" + str(social_panel.get_instance_id())) or not social_actions.values().has("social_send_mail:" + str(social_panel.get_instance_id())) or not social_actions.values().has("social_mail_read:" + str(social_panel.get_instance_id()) + ":smoke-mail") or not social_actions.values().has("social_block:" + str(social_panel.get_instance_id()) + ":other-user") or not social_actions.values().has("social_unblock:" + str(social_panel.get_instance_id()) + ":other-user"):
		push_error("Chat/mail/read/block/unblock actions did not reach the existing API request handlers.")
		get_tree().quit(1)
		return
	app.call("_open_rankings_panel")
	await get_tree().process_frame
	await get_tree().process_frame
	var rankings_panel := app.get("_building_panel") as PanelContainer
	var profile_controller: Node = app.get("_profile_controller")
	if rankings_panel == null or profile_controller == null or not rankings_panel.has_method("set_rankings") or not rankings_panel.has_method("set_my_rank") or not rankings_panel.is_connected("rankings_refresh_requested", Callable(profile_controller, "load_rankings")):
		push_error("Rankings did not open with its world/category request connected.")
		get_tree().quit(1)
		return
	rankings_panel.call("set_rankings", {"worldId": "smoke-world", "category": "power", "total": 1, "rankings": [{"rank": 1, "userId": "smoke-user", "playerName": "Smoke", "cityId": "other-city", "cityCount": 1, "heraldry": {"symbol": "wolf"}, "power": 500, "primaryValue": 500, "isMe": true, "stats": {"pvpWins": 2, "pveWins": 3}}]})
	rankings_panel.call("set_my_rank", {"rank": 1, "value": 500, "power": 500, "total": 1})
	profile_controller.call("load_rankings", "military")
	var ranking_actions: Dictionary = profile_controller.get("_request_actions")
	var ranking_list_requested := false
	var ranking_me_requested := false
	for request_action in ranking_actions.values():
		if str(request_action).begins_with("rankings_list:"): ranking_list_requested = true
		if str(request_action).begins_with("rankings_me:"): ranking_me_requested = true
	if not ranking_list_requested or not ranking_me_requested:
		push_error("World category and personal rankings did not reach the API request handlers.")
		get_tree().quit(1)
		return
	var profile_button: Button
	for button_variant in rankings_panel.find_children("*", "Button", true, false):
		if (button_variant as Button).text == "Perfil": profile_button = button_variant
	if profile_button == null:
		push_error("Ranking rows with a city did not expose the public profile action.")
		get_tree().quit(1)
		return
	profile_button.pressed.emit()
	await get_tree().process_frame
	var profile_panel := app.get("_building_panel") as PanelContainer
	if profile_panel == null or not profile_panel.has_method("set_profile"):
		push_error("Opening a ranked player did not load the public profile panel.")
		get_tree().quit(1)
		return
	profile_panel.call("set_profile", {"id": "other-city", "playerId": "other-user", "playerName": "Otra persona", "cityName": "Ciudad destino", "race": "ELF", "power": 320, "rank": 2, "heraldry": {"symbol": "wolf", "primaryColor": "#24472e", "secondaryColor": "#be9a42"}, "worldStats": {"pvpWins": 1, "citiesFounded": 1}})
	var profile_crest_found := false
	for texture_variant in profile_panel.find_children("*", "TextureRect", true, false):
		var profile_texture := texture_variant as TextureRect
		if profile_texture.texture != null and profile_texture.custom_minimum_size.x >= 58.0: profile_crest_found = true
	if not profile_crest_found:
		push_error("Public player profile did not render the full heraldic shield.")
		get_tree().quit(1)
		return
	var profile_actions: Dictionary = profile_controller.get("_request_actions")
	var public_profile_requested := false
	for request_action in profile_actions.values():
		if str(request_action).begins_with("public_profile:"): public_profile_requested = true
	if not public_profile_requested:
		push_error("Public profile did not use the same-world API read route.")
		get_tree().quit(1)
		return
	app.call("_open_alerts_panel", "notifications")
	await get_tree().process_frame
	await get_tree().process_frame
	var alerts_panel := app.get("_building_panel") as PanelContainer
	var alerts_controller: Node = app.get("_alerts_controller")
	if alerts_panel == null or alerts_controller == null or not alerts_panel.has_method("set_notifications") or not alerts_panel.has_method("set_reports") or not alerts_panel.has_method("set_barbarian_alerts") or not alerts_panel.has_method("set_winter_pressure") or not alerts_panel.is_connected("notification_read_requested", Callable(alerts_controller, "mark_notification_read")) or not alerts_panel.is_connected("report_read_requested", Callable(alerts_controller, "mark_report_read")) or not alerts_panel.is_connected("barbarian_alert_read_requested", Callable(alerts_controller, "mark_barbarian_alert_read")):
		push_error("Notifications, reports, barbarian alerts and winter panel did not open with their server actions connected.")
		get_tree().quit(1)
		return
	alerts_panel.call("set_notifications", {"notifications": [{"id": "smoke-notification", "type": "BATTLE_RESULT", "title": "Resultado", "body": "Notificación de prueba", "read": false, "createdAt": "2026-10-09T02:00:00Z"}]})
	alerts_panel.call("set_reports", {"reports": [{"id": "smoke-report", "type": "MARKET", "title": "Mercado", "summary": "Informe de prueba", "readAt": null, "createdAt": "2026-10-09T02:00:00Z"}], "unreadCount": 1})
	alerts_panel.call("set_barbarian_alerts", {"alerts": [{"id": "smoke-barbarian-alert", "campName": "Campamento rival", "archetype": "RAIDERS", "estimatedPower": 220, "arrivesAt": "2026-10-09T03:00:00Z", "warnedAt": "2026-10-09T02:00:00Z", "read": false}]})
	alerts_panel.call("set_winter_pressure", {"currentSeason": "WINTER", "isWinter": true, "zone": {"name": "Tierras del norte", "intensity": 1.2}, "hourlyConsumption": 25, "netFoodPerHour": -5, "hoursUntilStarvation": 42, "currentFood": 400, "minimumReserve": 100})
	alerts_controller.call("load_reports")
	alerts_controller.call("load_barbarian_alerts")
	alerts_controller.call("load_winter_pressure")
	alerts_controller.call("mark_notification_read", "smoke-notification")
	alerts_controller.call("mark_all_notifications_read")
	alerts_controller.call("mark_report_read", "smoke-report")
	alerts_controller.call("mark_barbarian_alert_read", "smoke-barbarian-alert")
	var alerts_actions: Dictionary = alerts_controller.get("_request_actions")
	var alerts_load_requested := false
	for request_action in alerts_actions.values():
		if str(request_action).begins_with("alerts_notifications:") or str(request_action).begins_with("alerts_reports:"): alerts_load_requested = true
	if not alerts_load_requested or not alerts_actions.values().has("alerts_notification_read:" + str(alerts_panel.get_instance_id()) + ":smoke-notification") or not alerts_actions.values().has("alerts_notifications_read_all:" + str(alerts_panel.get_instance_id())) or not alerts_actions.values().has("alerts_report_read:" + str(alerts_panel.get_instance_id()) + ":smoke-report") or not alerts_actions.values().has("alerts_barbarian_read:" + str(alerts_panel.get_instance_id()) + ":smoke-barbarian-alert"):
		push_error("Notification, report or barbarian alert read actions did not reach the existing API request handlers.")
		get_tree().quit(1)
		return
	app.call("_open_progression_panel", "quests")
	await get_tree().process_frame
	await get_tree().process_frame
	var progression_panel := app.get("_building_panel") as PanelContainer
	var quest_controller: Node = app.get("_quest_controller")
	if progression_panel == null or quest_controller == null or not progression_panel.has_method("set_quests") or not progression_panel.has_method("set_daily_quests") or not progression_panel.has_method("set_achievements") or not progression_panel.is_connected("claim_requested", Callable(quest_controller, "claim_reward")):
		push_error("Progression did not open with quests, daily quests, achievements and claim actions connected.")
		get_tree().quit(1)
		return
	progression_panel.call("set_quests", {"quests": [{"id": "smoke-quest", "questId": "upgrade_building", "titleKey": "play.quests.upgrade.title", "summaryKey": "play.quests.upgrade.summary", "target": 1, "progress": 1, "status": "CLAIMABLE", "reward": {"gold": 80}}]})
	progression_panel.call("set_daily_quests", {"quests": [{"id": "smoke-daily", "questId": "dq_train_units", "titleKey": "play.dailyQuests.templates.trainUnits.title", "summaryKey": "play.dailyQuests.templates.trainUnits.summary", "target": 20, "progress": 20, "status": "CLAIMABLE", "reward": {"wood": 300}}], "nextReset": "2026-10-10T00:00:00Z"})
	progression_panel.call("set_achievements", {"achievements": [{"key": "first_building", "title": "Constructor", "summary": "Mejora tu primer edificio", "points": 10, "unlocked": true}]})
	quest_controller.call("claim_reward", "quests", "smoke-quest")
	quest_controller.call("claim_reward", "daily", "smoke-daily")
	var progression_actions: Dictionary = quest_controller.get("_request_actions")
	if not progression_actions.values().has("progression_claim:" + str(progression_panel.get_instance_id()) + ":quests:smoke-quest") or not progression_actions.values().has("progression_claim:" + str(progression_panel.get_instance_id()) + ":daily:smoke-daily"):
		push_error("Quest and daily reward claims did not reach their API routes.")
		get_tree().quit(1)
		return
	app.call("_open_tutorial_panel")
	await get_tree().process_frame
	await get_tree().process_frame
	var tutorial_panel := app.get("_building_panel") as PanelContainer
	if tutorial_panel == null or quest_controller == null or not tutorial_panel.has_method("set_step") or not tutorial_panel.is_connected("advance_requested", Callable(quest_controller, "advance_tutorial")) or not tutorial_panel.is_connected("complete_requested", Callable(quest_controller, "complete_tutorial")):
		push_error("Tutorial did not open with persisted progress controls connected.")
		get_tree().quit(1)
		return
	tutorial_panel.call("set_step", {"step": 1})
	quest_controller.call("advance_tutorial")
	quest_controller.call("complete_tutorial")
	var tutorial_actions: Dictionary = quest_controller.get("_request_actions")
	if not tutorial_actions.values().has("tutorial_step:" + str(tutorial_panel.get_instance_id())) or not tutorial_actions.values().has("tutorial_advance:" + str(tutorial_panel.get_instance_id())) or not tutorial_actions.values().has("tutorial_complete:" + str(tutorial_panel.get_instance_id())):
		push_error("Tutorial read/advance/complete actions did not reach API routes.")
		get_tree().quit(1)
		return
	app.call("_open_world_events_panel", "events")
	await get_tree().process_frame
	await get_tree().process_frame
	var world_events_panel := app.get("_building_panel") as PanelContainer
	if world_events_panel == null or not world_events_panel.has_method("set_events") or not world_events_panel.has_method("set_wonder") or not world_events_panel.is_connected("load_requested", Callable(app, "_load_world_section")) or not world_events_panel.is_connected("wonder_attack_requested", Callable(app, "_attack_wonder")):
		push_error("World events/wonder panel did not open with its API actions connected.")
		get_tree().quit(1)
		return
	world_events_panel.call("set_events", {"current": {"id": "smoke-event", "name": "Cosecha abundante", "summary": "Producción aumentada."}, "today": null, "schedule": [{"id": "smoke-event", "dayOfWeek": 5, "name": "Cosecha abundante", "summary": "Producción aumentada."}]})
	world_events_panel.call("set_wonder", {"wonder": {"holderAllianceName": "Alianza de prueba", "holderCityName": "Ciudad central", "daysControlled": 2, "daysToWin": 7}})
	app.call("_load_world_section", "wonder")
	app.call("_attack_wonder", [{"type": "WARRIOR", "count": 2}])
	var world_actions: Dictionary = app.get("_request_actions")
	if not world_actions.values().has("wonder_attack:" + str(world_events_panel.get_instance_id())) or not world_actions.values().has("world_wonder:" + str(world_events_panel.get_instance_id())):
		push_error("Wonder state/attack actions did not reach the existing API handlers.")
		get_tree().quit(1)
		return
	app.call("_open_operations_panel", "attack")
	await get_tree().process_frame
	await get_tree().process_frame
	var operations_panel := app.get("_building_panel") as PanelContainer
	var operations_controller: Node = app.get("_operations_controller")
	if operations_panel == null or operations_controller == null or not operations_panel.has_method("set_cities") or not operations_panel.has_method("set_camps") or not operations_panel.has_method("set_rallies") or not operations_panel.has_method("set_missions") or not operations_panel.is_connected("operation_requested", Callable(operations_controller, "send_city_operation")) or not operations_panel.is_connected("rally_join_requested", Callable(operations_controller, "join_rally")) or not operations_panel.is_connected("rally_cancel_requested", Callable(operations_controller, "cancel_rally")):
		push_error("Military operations panel did not open with attack, scout, espionage and rally actions connected.")
		get_tree().quit(1)
		return
	operations_panel.call("set_cities", {"cities": [{"id": "smoke-city", "userId": "smoke-user", "name": "Aldea propia"}, {"id": "target-city", "userId": "enemy-user", "name": "Ciudad rival", "power": 240}]})
	operations_panel.call("set_camps", {"worldId": "smoke-world", "barbarianCamps": [{"id": "target-camp", "name": "Campamento rival", "level": 2, "status": "ACTIVE", "estimatedPower": 150}]})
	operations_panel.call("_submit_operation", "attack")
	operations_panel.call("_select_section", "scout")
	operations_panel.call("set_cities", {"cities": [{"id": "smoke-city", "userId": "smoke-user", "name": "Aldea propia"}, {"id": "target-city", "userId": "enemy-user", "name": "Ciudad rival", "power": 240}]})
	var emitted_operations: Array[Dictionary] = []
	operations_panel.operation_requested.connect(func(operation: String, payload: Dictionary) -> void: emitted_operations.append({"operation": operation, "payload": payload}))
	var target_picker := operations_panel.get("_target_picker") as OptionButton
	var camp_target_index := -1
	for index in range(target_picker.item_count):
		var target: Variant = target_picker.get_item_metadata(index)
		if target is Dictionary and str(target.get("type", "")) == "BARBARIAN_CAMP": camp_target_index = index
	if camp_target_index < 0:
		push_error("Scout target picker did not offer the same-world barbarian camp.")
		get_tree().quit(1)
		return
	operations_panel.call("_on_target_selected", camp_target_index)
	operations_panel.call("_submit_operation", "scout")
	var camp_scout_payload_found := false
	for emitted in emitted_operations:
		if str(emitted.get("operation", "")) == "scout" and str((emitted.get("payload", {}) as Dictionary).get("targetType", "")) == "BARBARIAN_CAMP" and str((emitted.get("payload", {}) as Dictionary).get("targetId", "")) == "target-camp": camp_scout_payload_found = true
	if not camp_scout_payload_found:
		push_error("Operations camp reconnaissance did not submit the typed camp target to the API signal.")
		get_tree().quit(1)
		return
	operations_panel.call("_select_section", "espionage")
	operations_panel.call("set_missions", {"missions": [{"id": "smoke-mission", "targetCityId": "target-city", "status": "SUCCESS", "arrivesAt": "2026-10-09T03:00:00Z", "result": {"resources": {"gold": 500}, "units": {"WARRIOR": 10}}}]})
	operations_panel.call("_submit_operation", "espionage")
	operations_panel.call("_select_section", "rally")
	operations_panel.call("set_rallies", {"rallies": [{"id": "smoke-rally", "targetCityId": "target-city", "launchAt": "2026-10-09T03:00:00Z"}]})
	target_picker = operations_panel.get("_target_picker") as OptionButton
	camp_target_index = -1
	for index in range(target_picker.item_count):
		var target: Variant = target_picker.get_item_metadata(index)
		if target is Dictionary and str(target.get("type", "")) == "BARBARIAN_CAMP": camp_target_index = index
	if camp_target_index < 0:
		push_error("Alliance rally target picker did not offer the active barbarian camp.")
		get_tree().quit(1)
		return
	operations_panel.call("_on_target_selected", camp_target_index)
	var camp_rally_button := operations_panel.find_child("CreateRallyButton", true, false) as Button
	if camp_rally_button == null or camp_rally_button.text != "Crear rally contra este campamento":
		push_error("Rally action label did not follow the selected camp target.")
		get_tree().quit(1)
		return
	operations_panel.call("_submit_operation", "rally_create")
	var camp_rally_payload_found := false
	for emitted in emitted_operations:
		if str(emitted.get("operation", "")) == "rally_create" and str((emitted.get("payload", {}) as Dictionary).get("targetCampId", "")) == "target-camp" and not (emitted.get("payload", {}) as Dictionary).has("targetCityId"): camp_rally_payload_found = true
	if not camp_rally_payload_found:
		push_error("Alliance rally against a camp did not submit targetCampId exclusively.")
		get_tree().quit(1)
		return
	operations_controller.call("join_rally", "smoke-rally", [{"type": "WARRIOR", "count": 2}])
	operations_controller.call("cancel_rally", "smoke-rally")
	var operation_actions: Dictionary = operations_controller.get("_request_actions")
	var city_targets_loaded := false
	for request_action in operation_actions.values():
		if str(request_action).begins_with("operations_targets:"): city_targets_loaded = true
	if not city_targets_loaded or not operation_actions.values().has("operation_attack:" + str(operations_panel.get_instance_id())) or not operation_actions.values().has("operation_scout:" + str(operations_panel.get_instance_id())) or not operation_actions.values().has("operation_espionage:" + str(operations_panel.get_instance_id())) or not operation_actions.values().has("operation_rally_create:" + str(operations_panel.get_instance_id())):
		push_error("Attack, scouting, espionage or rally creation did not reach its existing API endpoint.")
		get_tree().quit(1)
		return
	var rally_join_requested := false
	for request_action in operation_actions.values():
		if str(request_action).begins_with("operation_rally_join:" + str(operations_panel.get_instance_id()) + ":smoke-rally"): rally_join_requested = true
	if not rally_join_requested:
		push_error("Joining an alliance rally did not reach its API endpoint.")
		get_tree().quit(1)
		return
	var rally_cancel_requested := false
	for request_action in operation_actions.values():
		if str(request_action).begins_with("operation_rally_cancel:" + str(operations_panel.get_instance_id()) + ":smoke-rally"): rally_cancel_requested = true
	if not rally_cancel_requested:
		push_error("Cancelling an owned alliance rally did not reach its API endpoint.")
		get_tree().quit(1)
		return
	app.call("_open_settings_panel")
	await get_tree().process_frame
	var settings_panel := app.get("_building_panel") as PanelContainer
	if settings_panel == null or AudioServer.get_bus_index("Ambient") < 0 or AudioServer.get_bus_index("Combat") < 0:
		push_error("Audio settings did not open or the separated audio buses were not initialized.")
		get_tree().quit(1)
		return
	var player_heraldry_button: Button
	for button_variant in settings_panel.find_children("*", "Button", true, false):
		if (button_variant as Button).text == "Editar escudo del jugador": player_heraldry_button = button_variant
	if player_heraldry_button == null:
		push_error("Settings did not expose the player heraldry editor.")
		get_tree().quit(1)
		return
	player_heraldry_button.pressed.emit()
	await get_tree().process_frame
	var heraldry_panel := app.get("_building_panel") as PanelContainer
	if heraldry_panel == null or not heraldry_panel.has_method("set_saved") or not heraldry_panel.is_connected("save_requested", Callable(app, "_save_player_heraldry")):
		push_error("Player heraldry editor did not open with its persistence action connected.")
		get_tree().quit(1)
		return
	var shield_preview := heraldry_panel.get("_shield_preview") as TextureRect
	var city_banner_preview := heraldry_panel.get("_banner_preview") as TextureRect
	if shield_preview == null or shield_preview.texture == null or city_banner_preview == null or city_banner_preview.texture == null:
		push_error("Player heraldry editor did not render the profile shield and city banner previews.")
		get_tree().quit(1)
		return
	heraldry_panel.call("_submit")
	var heraldry_actions: Dictionary = app.get("_request_actions")
	var heraldry_request_id := -1
	for request_id_variant in heraldry_actions:
		if str(heraldry_actions[request_id_variant]) == "player_heraldry_save": heraldry_request_id = int(request_id_variant)
	if heraldry_request_id < 0:
		push_error("Saving player heraldry did not call the existing authenticated API action.")
		get_tree().quit(1)
		return
	app.call("_on_api_completed", heraldry_request_id, HTTPRequest.RESULT_SUCCESS, 200, {"user": {"id": "smoke-user", "heraldry": crest_config}}, PackedStringArray())
	if (app.get("_player") as Dictionary).get("heraldry") != crest_config:
		push_error("Successful API response did not update the active account heraldry.")
		get_tree().quit(1)
		return
	app.call("_set_game_view", "village")
	await get_tree().process_frame
	scene_slot = viewport.get_child(0) as Node3D
	if scene_slot.get_child_count() != 1 or scene_slot.get_child(0).get_script() == null:
		push_error("Village tab did not switch back to its 3D scene.")
		get_tree().quit(1)
		return
	print("Navigation smoke OK: village → City/recruit → WorldMap/barbarian attack/scout → PvP/city and camp scout/espionage/city and camp rallies → Research → Market/caravan → Alliances → Chat/mail/blocks → Rankings/profiles → Alerts/reports/barbarian warnings/winter → Quests/dailies/achievements → Tutorial → World events/wonder → Audio/heraldry editor and API save → village.")
	app.queue_free()
	await get_tree().process_frame
	get_tree().quit()

func _find_label_with_text(root: Node, expected: String) -> Label:
	if root == null:
		return null
	for value in root.find_children("*", "Label", true, false):
		var label := value as Label
		if label != null and label.text == expected:
			return label
	return null
