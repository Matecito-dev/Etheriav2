@tool
class_name BuildingAnchor3D
extends Marker3D

## Authored scene anchor for a real Etheria building slot. Player progress and
## building levels remain in the server snapshot; this node stores placement.
@export var stable_id := ""
@export_enum("TOWN_HALL", "BARRACKS", "FARM", "QUARRY", "GOLD_MINE", "STABLE", "ALLIANCE_CENTER", "LIBRARY", "STORAGE", "LUMBER_MILL", "MARKET", "TOWER") var building_type := "TOWN_HALL"
@export var slot_key := "10:10"


func _ready() -> void:
	add_to_group("etheria_building_anchors")
	set_meta("building_anchor_id", stable_id)
	set_meta("etheria_building_type", building_type)
	set_meta("etheria_position_key", slot_key)
