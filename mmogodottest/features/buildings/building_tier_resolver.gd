class_name BuildingTierResolver
extends RefCounted

## Converts the server-confirmed building level into one of the five bundled
## visual tiers. Progression rules remain owned by the API.

static func resolve_level(level: int) -> int:
	return clampi(floori(float(maxi(level, 1) - 1) / 5.0) + 1, 1, 5)


static func resolve_state(level: int, build_queue: Dictionary = {}, availability: Dictionary = {}) -> String:
	if not build_queue.is_empty():
		var target_level := int(build_queue.get("targetLevel", level + 1))
		var action := str(build_queue.get("kind", build_queue.get("action", ""))).to_upper()
		return "UNDER_CONSTRUCTION" if target_level <= 1 or action == "BUILD" else "UPGRADING"
	if level > 0:
		return "OPERATIONAL"
	var availability_status := str(availability.get("status", availability.get("state", ""))).to_upper()
	if availability_status == "AVAILABLE":
		return "AVAILABLE"
	if availability_status == "BLOCKED":
		return "BLOCKED"
	return "UNBUILT"
