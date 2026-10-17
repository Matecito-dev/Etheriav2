@tool
class_name VillageSceneBuilder
extends RefCounted

const VIEW_SCENE := "res://features/village/village_view.tscn"

static func instantiate_view(parent: Node, city: Dictionary, layout: Dictionary) -> Node3D:
	var packed := load(VIEW_SCENE) as PackedScene
	if packed == null:
		return null
	var view := packed.instantiate() as Node3D
	if view == null:
		return null
	view.call("setup", city.duplicate(true), layout.duplicate(true))
	parent.add_child(view)
	return view
