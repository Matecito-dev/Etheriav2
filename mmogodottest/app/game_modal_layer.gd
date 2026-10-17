extends Control

const DISPLAY_SAFE_AREA := preload("res://shared/ui/display_safe_area.gd")
const MODAL_PANEL_STYLE: StyleBox = preload("res://shared/ui/theme/etheria_modal_panel.tres")


func _ready() -> void:
	child_entered_tree.connect(_on_child_entered_tree)
	resized.connect(_layout_registered_modals)
	call_deferred("_layout_registered_modals")


func _on_child_entered_tree(node: Node) -> void:
	if node is Control and node.has_meta("etheria_game_modal"):
		call_deferred("_prepare_and_layout_modal", node)


func register_modal(modal: Control) -> void:
	if not is_instance_valid(modal):
		return
	modal.set_meta("etheria_game_modal", true)
	# Feature panels own their internal scrolling; register their outer sheet only.
	call_deferred("_layout_modal", modal)


func _layout_registered_modals() -> void:
	for child in get_children():
		if child is Control and child.has_meta("etheria_game_modal"):
			_layout_modal(child as Control)


func _prepare_and_layout_modal(modal: Control) -> void:
	if not is_instance_valid(modal) or not modal.is_inside_tree():
		return
	if modal is PanelContainer and not modal.has_meta("etheria_custom_modal_frame"):
		(modal as PanelContainer).add_theme_stylebox_override("panel", MODAL_PANEL_STYLE)
	_ensure_scrollable_content(modal)
	_layout_modal(modal)


func _layout_modal(modal: Control) -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var safe := DISPLAY_SAFE_AREA.insets_for(self)
	var left := safe.x + 8.0
	var right := size.x - safe.z - 8.0
	if size.y > size.x:
		var top := maxf(safe.y + 56.0, size.y * 0.27)
		var bottom := size.y - safe.w - 8.0
		modal.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		modal.position = Vector2(left, top)
		modal.size = Vector2(maxf(1.0, right - left), maxf(1.0, bottom - top))
	else:
		var width := minf(620.0, maxf(390.0, (right - left) * 0.52))
		width = minf(width, right - left)
		var height := maxf(1.0, size.y - safe.y - safe.w - 16.0)
		modal.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		modal.position = Vector2(right - width, safe.y + 8.0)
		modal.size = Vector2(maxf(1.0, width), maxf(1.0, height))


func _ensure_scrollable_content(modal: Control) -> void:
	if not modal is PanelContainer or modal.get_child_count() != 1:
		return
	var content := modal.get_child(0) as Control
	if content == null or content is ScrollContainer:
		return
	modal.remove_child(content)
	var scroll := ScrollContainer.new()
	scroll.name = "Contenido desplazable"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal.add_child(scroll)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
