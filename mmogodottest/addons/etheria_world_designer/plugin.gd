@tool
extends EditorPlugin

const DOCK_SCRIPT := preload("res://addons/etheria_world_designer/world_designer_dock.gd")
const AUTHORING_SCENE := "res://addons/etheria_world_designer/world_map_authoring.tscn"

var _dock: EditorDock
var _content: Control
var _active_root: WorldMapAuthoringRoot
var _stroke_before: Dictionary = {}
var _stroke_tool := ""
var _moving_selection := false
var _selection_start := Vector3.ZERO
var _last_camera: Camera3D

func _enter_tree() -> void:
	set_process(true)
	_dock = EditorDock.new()
	_dock.title = "World Designer"
	_dock.default_slot = EditorDock.DOCK_SLOT_RIGHT_UL
	_dock.available_layouts = EditorDock.DOCK_LAYOUT_VERTICAL | EditorDock.DOCK_LAYOUT_FLOATING
	var scroll := ScrollContainer.new()
	scroll.name = "EtheriaWorldDesignerDock"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var dock_content := DOCK_SCRIPT.new() as VBoxContainer
	dock_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(dock_content)
	_dock.add_child(scroll)
	_content = dock_content
	add_dock(_dock)
	_content.call("configure", self)

func _exit_tree() -> void:
	if _active_root != null and is_instance_valid(_active_root) and is_instance_valid(_active_root.get_node_or_null("TerrainRoot/WorldTerrain V3 · chunks 64")):
		_active_root.get_node("TerrainRoot/WorldTerrain V3 · chunks 64").call("stop_worker")
	if _dock != null:
		remove_dock(_dock)
		_dock.queue_free()
	_dock = null
	_content = null
	_active_root = null

func _process(_delta: float) -> void:
	var edited := EditorInterface.get_edited_scene_root()
	if edited is WorldMapAuthoringRoot:
		if _active_root != edited:
			_active_root = edited
			_content.call("set_active_root", _active_root)
		var camera := EditorInterface.get_editor_viewport_3d(0).get_camera_3d()
		if camera != _last_camera:
			_last_camera = camera
			_active_root.bind_editor_camera(camera)
	elif _active_root != null:
		_active_root = null
		_content.call("set_active_root", null)

func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if not is_instance_valid(_active_root) or _active_root.terrain.is_empty():
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var tool := _active_root.tool_id
	if event is InputEventKey and event.pressed and not event.echo:
		if event.ctrl_pressed and event.keycode == KEY_D:
			var before := _active_root.get_document()
			if _active_root.duplicate_selected(): record_document_change(_active_root, before, _active_root.get_document(), "Duplicar objeto del mundo")
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if event.keycode in [KEY_DELETE, KEY_BACKSPACE]:
			var before := _active_root.get_document()
			if _active_root.delete_selected(): record_document_change(_active_root, before, _active_root.get_document(), "Borrar objeto del mundo")
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if event.keycode == KEY_ESCAPE and tool == "road":
			finish_pending_road_action()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and tool == "road":
			finish_pending_road_action()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_stroke_tool = tool
			if tool != "road" or _stroke_before.is_empty(): _stroke_before = _active_root.get_document()
			var point: Variant = _active_root.authoring_world_point(camera, event.position)
			if point is Vector3:
				if tool == "select":
					var selection := _active_root.select_object_at(point, event.shift_pressed)
					_moving_selection = not selection.is_empty()
					_selection_start = point
					if is_instance_valid(_content): _content.call("refresh_inspector")
				elif tool == "eraser":
					_active_root.select_object_at(point)
					_active_root.delete_selected()
				else:
					_active_root.authoring_place_at(point)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		else:
			if tool == "select" and _moving_selection:
				var release_point: Variant = _active_root.authoring_world_point(camera, event.position)
				if release_point is Vector3 and release_point.distance_to(_selection_start) > 30.0: _active_root.move_selected_to(release_point)
			_finish_stroke("Editar " + _stroke_tool)
			_moving_selection = false
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if _stroke_tool == "select" and _moving_selection:
			var point: Variant = _active_root.authoring_world_point(camera, event.position)
			if point is Vector3: _active_root.preview_selected_move_to(point)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if _stroke_tool.begins_with("terrain_") or _stroke_tool in ["biome", "river", "lake", "region"]:
			var point: Variant = _active_root.authoring_world_point(camera, event.position)
			if point is Vector3:
				var cell := WorldMapCoordinateMapper.world_to_cell(point, _active_root.terrain)
				if cell != _active_root._last_cursor_cell: _active_root.authoring_place_at(point)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS

func _finish_stroke(action_name: String) -> void:
	if _stroke_tool == "road":
		if is_instance_valid(_active_root): _active_root.end_stroke()
		_stroke_tool = ""
		return
	if is_instance_valid(_active_root):
		_active_root.end_stroke()
		var after := _active_root.get_document()
		record_document_change(_active_root, _stroke_before, after, action_name)
	_stroke_before = {}
	_stroke_tool = ""

func finish_pending_road_action() -> void:
	if not is_instance_valid(_active_root): return
	_active_root.finish_road_segment()
	if not _stroke_before.is_empty():
		_active_root.end_stroke()
		record_document_change(_active_root, _stroke_before, _active_root.get_document(), "Editar camino")
	_stroke_before = {}
	_stroke_tool = ""

func open_authoring_scene() -> void:
	EditorInterface.open_scene_from_path(AUTHORING_SCENE)

func record_document_change(root: WorldMapAuthoringRoot, before: Dictionary, after: Dictionary, action_name: String) -> void:
	if not is_instance_valid(root) or JSON.stringify(before) == JSON.stringify(after): return
	var undo_redo := get_undo_redo()
	undo_redo.create_action(action_name, UndoRedo.MERGE_DISABLE, root)
	undo_redo.add_do_method(root, "set_document", after)
	undo_redo.add_undo_method(root, "set_document", before)
	undo_redo.commit_action(false)
