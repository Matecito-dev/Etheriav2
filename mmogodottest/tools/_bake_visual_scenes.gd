extends SceneTree

const HUD_SCENE := "res://features/village/ui/village_hud.tscn"
const CHAT_SCENE := "res://features/chat/ui/chat_drawer.tscn"
const HUD_OUTPUT := "res://features/village/ui/_hud_baked_source.tscn"
const CHAT_OUTPUT := "res://features/chat/ui/_chat_baked_source.tscn"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var hud_pack := load(HUD_SCENE) as PackedScene
	var hud := hud_pack.instantiate() as Control
	root.add_child(hud)
	await process_frame
	hud.call("configure", {
		"id": "etheria-editor-fixture-city", "name": "Puerto de Roble", "worldId": "Mundo de muestra",
		"resources": {"gold": 2450, "wood": 1860, "stone": 1290, "food": 2130, "gems": 18},
		"storage": {"maxGold": 8000, "maxWood": 8000, "maxStone": 7000, "maxFood": 9000},
		"production": {"goldPerHour": 114, "woodPerHour": 114, "stonePerHour": 80, "foodPerHour": 87}
	}, {"id": "etheria-editor-fixture-player", "name": "Comandante de prueba", "heraldry": {}}, "Mundo de muestra", {
		"city": {
			"buildQueues": [{"id":"build","buildingType":"QUARRY","targetLevel":3,"startedAt":"2026-10-12T10:00:00Z","completesAt":"2026-10-12T13:00:00Z"}],
			"researchQueue": [{"id":"research","techId":"Masonry","targetLevel":2,"startedAt":"2026-10-12T10:00:00Z","completesAt":"2026-10-12T14:00:00Z"}],
			"trainingQueues": [{"id":"training","unitType":"WARRIOR","count":12,"startedAt":"2026-10-12T10:00:00Z","completesAt":"2026-10-12T11:00:00Z"}]
		}
	})
	await process_frame
	_stamp_hud(hud)
	if not _save_packed(hud, HUD_OUTPUT):
		quit(1)
	var chat_pack := load(CHAT_SCENE) as PackedScene
	var chat := chat_pack.instantiate() as Control
	root.add_child(chat)
	await process_frame
	chat.call("configure", "preview-world", "preview-player", true)
	chat.call("set_alliance_permissions", "preview-alliance", true)
	chat.call("set_unread_counts", {"globalChat": 12, "allianceChat": 0, "privateChat": 1})
	chat.call("_select_channel", "ALLIANCE")
	_stamp_chat(chat)
	chat.call("open_drawer")
	await process_frame
	if not _save_packed(chat, CHAT_OUTPUT):
		quit(1)
	quit(0)

func _save_packed(scene_root: Node, output_path: String) -> bool:
	_persist_root_callbacks(scene_root, scene_root)
	_set_owner(scene_root, scene_root)
	var packed := PackedScene.new()
	var pack_error := packed.pack(scene_root)
	if pack_error != OK:
		push_error("No se pudo empaquetar %s: %s" % [output_path, error_string(pack_error)])
		return false
	var save_error := ResourceSaver.save(packed, output_path)
	if save_error != OK:
		push_error("No se pudo guardar %s: %s" % [output_path, error_string(save_error)])
		return false
	var reloaded := (load(output_path) as PackedScene).instantiate()
	print("BAKED ", output_path, " nodes=", _count_nodes(scene_root), " persisted_callbacks=", _count_root_callbacks(reloaded, reloaded))
	reloaded.free()
	return true

func _set_owner(node: Node, scene_root: Node) -> void:
	for child in node.get_children():
		if child.owner == null and child != scene_root:
			child.owner = scene_root
		_set_owner(child, scene_root)

func _stamp_hud(hud: Control) -> void:
	var names := {
		"_topnav_panel":"TopNav", "_topnav_content":"TopNavContent", "_identity_panel":"CityIdentity",
		"_identity_margin":"IdentityMargin", "_resource_panel":"ResourcesPanel", "_resource_margin":"ResourcesMargin",
		"_resource_row":"ResourceRow", "_world_status_panel":"QueueStrip", "_world_status_row":"QueueRow",
		"_notice":"GameNotice", "_nav_panel":"BottomNav", "_more_panel":"MorePanel", "_activity_panel":"ActivityPanel",
		"_side_rail_panel":"SideRail", "_side_rail_scroll":"SideRailScroll", "_side_rail_items":"SideRailItems",
		"_season_button":"SeasonButton", "_season_caption":"SeasonCaption", "_season_panel":"SeasonPanel",
		"_season_effects_label":"SeasonEffects", "_activity_button":"ActivityButton", "_activity_list":"ActivityList",
		"_city_title_label":"CityName", "_player_crest":"PlayerBanner"
	}
	for property_name in names:
		var node := hud.get(property_name) as Node
		if is_instance_valid(node):
			node.name = str(names[property_name])
			if node is Control:
				(node as Control).unique_name_in_owner = true
	var counters: Array = hud.get("_resource_counters")
	var resource_names := ["Gold", "Wood", "Stone", "Food", "Gems"]
	for index in range(mini(counters.size(), resource_names.size())):
		var counter := counters[index] as Node
		counter.name = "Resource_" + resource_names[index]
		counter.unique_name_in_owner = true
	var queue_buttons: Array = hud.get("_queue_strip_buttons")
	for button in queue_buttons:
		button.name = "Queue_" + str(button.name).trim_prefix("Abrir cola · ")
		button.unique_name_in_owner = true
	for child in hud.get_children():
		var name_label := _find_label_with_text(child, "Comandante de prueba")
		if is_instance_valid(name_label):
			name_label.name = "PlayerName"
			name_label.unique_name_in_owner = true
			break

func _stamp_chat(chat: Control) -> void:
	var names := {
		"_drawer":"ChatPanel", "_drawer_margin":"ChatMargin", "_drawer_handle":"ChatHandle",
		"_drawer_handle_icon":"ChatHandleIcon", "_drawer_handle_badge":"UnreadBadge", "_drawer_handle_count":"UnreadCount",
		"_header_status":"ConnectionStatus", "_header_title":"ChatTitle", "_channel_tabs":"ChannelTabs",
		"_conversation_row":"ConversationRow", "_conversation_picker":"ConversationPicker", "_player_picker":"PlayerPicker",
		"_open_conversation_button":"OpenConversation", "_pin_banner":"PinBanner", "_pin_list":"PinList",
		"_list_scroll":"MessageScroll", "_message_list":"MessageList", "_message_status":"MessageStatus",
		"_blocks_list":"BlocksList", "_composer":"Composer", "_send_button":"SendButton",
		"_notice":"ChatNotice", "_older_button":"OlderButton", "_report_picker":"ReportPicker"
	}
	for property_name in names:
		var node := chat.get(property_name) as Node
		if is_instance_valid(node):
			node.name = str(names[property_name])
			if node is Control:
				(node as Control).unique_name_in_owner = true
	for channel in ["GLOBAL", "ALLIANCE", "PRIVATE"]:
		var tabs: Dictionary = chat.get("_channel_buttons")
		if tabs.has(channel):
			var button := tabs[channel] as Control
			button.name = "Channel_" + channel
			button.unique_name_in_owner = true
func _descendants(node: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child in node.get_children():
		result.append(child)
		result.append_array(_descendants(child))
	return result

func _find_label_with_text(node: Node, value: String) -> Label:
	for child in node.get_children():
		if child is Label and (child as Label).text == value:
			return child as Label
		var nested := _find_label_with_text(child, value)
		if is_instance_valid(nested):
			return nested
	return null

func _persist_root_callbacks(node: Node, scene_root: Node) -> void:
	for signal_info in node.get_signal_list():
		var signal_name := str(signal_info.get("name", ""))
		for connection in node.get_signal_connection_list(signal_name):
			var callback: Callable = connection.get("callable", Callable())
			if callback.get_object() != scene_root or str(callback.get_method()).begins_with("<anonymous"):
				continue
			var flags := int(connection.get("flags", 0))
			node.disconnect(signal_name, callback)
			node.connect(signal_name, callback, flags | Object.CONNECT_PERSIST)
	for child in node.get_children():
		_persist_root_callbacks(child, scene_root)

func _count_root_callbacks(node: Node, scene_root: Node) -> int:
	var count := 0
	for signal_info in node.get_signal_list():
		for connection in node.get_signal_connection_list(str(signal_info.get("name", ""))):
			var callback: Callable = connection.get("callable", Callable())
			if callback.get_object() == scene_root:
				count += 1
	for child in node.get_children():
		count += _count_root_callbacks(child, scene_root)
	return count

func _count_nodes(node: Node) -> int:
	var count := 1
	for child in node.get_children():
		count += _count_nodes(child)
	return count

