@tool
extends EditorPlugin

const DOCK_SCENE := preload("res://features/village/authoring/village_editor_dock.tscn")
const AUTHORING_SCENE := "res://features/village/authoring/village_authoring.tscn"

var _dock: EditorDock
var _content: Control
var _active_root: Node
var _stroke_before: Dictionary = {}
var _stroke_tool := ""

func _enter_tree() -> void:
	set_process(true)
	_dock = EditorDock.new()
	_dock.title = "Etheria Studio"
	_dock.default_slot = EditorDock.DOCK_SLOT_RIGHT_UL
	_dock.available_layouts = EditorDock.DOCK_LAYOUT_VERTICAL | EditorDock.DOCK_LAYOUT_FLOATING
	_content = DOCK_SCENE.instantiate() as Control
	_dock.add_child(_content)
	add_dock(_dock)
	_content.call("configure", self)

func _exit_tree() -> void:
	if _dock != null:
		remove_dock(_dock)
		_dock.queue_free()
		_dock = null
		_content = null
	_active_root = null

func _handles(object: Object) -> bool:
	return object is Node and object.has_method("get_layout_data") and object.has_method("authoring_place_at")

func _edit(object: Object) -> void:
	_active_root = object as Node
	if is_instance_valid(_content):
		_content.call("set_active_root", _active_root)

func _make_visible(visible: bool) -> void:
	if _dock != null and visible:
		_dock.open()

func _process(_delta: float) -> void:
	if is_instance_valid(_content) and not is_instance_valid(_active_root):
		var edited := EditorInterface.get_edited_scene_root()
		if _handles(edited):
			_active_root = edited
			_content.call("set_active_root", _active_root)

func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if not is_instance_valid(_active_root) or not _active_root.has_method("get_active_tool"):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var tool := str(_active_root.call("get_active_tool"))
	if event is InputEventKey and event.pressed and not event.echo:
		if event.ctrl_pressed and event.keycode == KEY_D:
			var duplicate_before: Dictionary = _active_root.call("get_layout_data", true)
			if bool(_active_root.call("duplicate_selected")):
				var duplicate_after: Dictionary = _active_root.call("get_layout_data", true)
				record_layout_change(_active_root, duplicate_before, duplicate_after, "Duplicar selección", str(_active_root.call("get_layout_path")))
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if event.keycode in [KEY_DELETE, KEY_BACKSPACE]:
			var delete_before: Dictionary = _active_root.call("get_layout_data", true)
			if bool(_active_root.call("delete_selected")):
				var delete_after: Dictionary = _active_root.call("get_layout_data", true)
				record_layout_change(_active_root, delete_before, delete_after, "Borrar selección", str(_active_root.call("get_layout_path")))
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if tool == "road" and event.keycode == KEY_ESCAPE:
			_active_root.call("cancel_road_segment")
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if tool == "select" and event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			var nudge := 1.0 if event.shift_pressed else 0.25
			var delta := Vector3.ZERO
			match event.keycode:
				KEY_LEFT: delta.x = -nudge
				KEY_RIGHT: delta.x = nudge
				KEY_UP: delta.z = -nudge
				KEY_DOWN: delta.z = nudge
			var move_before: Dictionary = _active_root.call("get_layout_data", true)
			if bool(_active_root.call("move_selected_by", delta)):
				var move_after: Dictionary = _active_root.call("get_layout_data", true)
				record_layout_change(_active_root, move_before, move_after, "Mover selección", str(_active_root.call("get_layout_path")))
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if tool == "select":
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_stroke_tool = tool
			_stroke_before = _active_root.call("get_layout_data", true)
			var point: Variant = _active_root.call("authoring_world_point", camera, event.position)
			if point is Vector3:
				if tool == "eraser":
					_active_root.call("authoring_erase_at", point)
				else:
					_active_root.call("authoring_place_at", point)
				if not tool.begins_with("terrain_") and tool != "road":
					_finish_tool_action("Colocar " + tool)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		else:
			_finish_tool_action("Editar " + _stroke_tool)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _stroke_tool.begins_with("terrain_"):
		var ground_point: Variant = _active_root.call("authoring_world_point", camera, event.position)
		if ground_point is Vector3:
			_active_root.call("authoring_place_at", ground_point)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not _stroke_tool.is_empty():
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS

func _finish_tool_action(action_name: String) -> void:
	if _stroke_before.is_empty() or not is_instance_valid(_active_root):
		_stroke_before = {}
		_stroke_tool = ""
		return
	var after: Dictionary = _active_root.call("get_layout_data", true)
	if VillageLayoutCodec.hash(after) != VillageLayoutCodec.hash(_stroke_before):
		var undo_redo := get_undo_redo()
		undo_redo.create_action(action_name, UndoRedo.MERGE_DISABLE, _active_root)
		undo_redo.add_do_method(_active_root, "set_layout_data", after, _active_root.call("get_layout_path"))
		undo_redo.add_undo_method(_active_root, "set_layout_data", _stroke_before, _active_root.call("get_layout_path"))
		undo_redo.commit_action(false)
	_stroke_before = {}
	_stroke_tool = ""

func open_authoring_scene() -> void:
	EditorInterface.open_scene_from_path(AUTHORING_SCENE)

func open_canonical_scene(scene_path: String) -> void:
	if not ResourceLoader.exists(scene_path):
		push_warning("Etheria Studio: no existe la escena %s" % scene_path)
		return
	EditorInterface.open_scene_from_path(scene_path)

func save_active_scene() -> Error:
	return EditorInterface.save_scene()

func apply_layout_with_undo(root: Node, layout: Dictionary, source_path: String, action_name: String) -> void:
	if not is_instance_valid(root) or not root.has_method("set_layout_data"):
		return
	var before: Dictionary = root.call("get_layout_data", true)
	var after := layout.duplicate(true)
	record_layout_change(root, before, after, action_name, source_path)
	root.call("set_layout_data", after, source_path)

func record_layout_change(root: Node, before: Dictionary, after: Dictionary, action_name: String, source_path: String = "") -> void:
	if not is_instance_valid(root) or VillageLayoutCodec.hash(before) == VillageLayoutCodec.hash(after):
		return
	var undo_redo := get_undo_redo()
	undo_redo.create_action(action_name, UndoRedo.MERGE_DISABLE, root)
	undo_redo.add_do_method(root, "set_layout_data", after, source_path)
	undo_redo.add_undo_method(root, "set_layout_data", before, source_path)
	undo_redo.commit_action(false)
