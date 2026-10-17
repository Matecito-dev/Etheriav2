@tool
extends Node3D

@export_range(0.0, 24.0, 0.25) var preview_hour := 12.0:
	set(value):
		preview_hour = fposmod(value, 24.0)
		_apply_hour()

@export var follow_shared_clock := false
@export_enum("Sin nubes:none", "Ligero:low", "Completo:high") var cloud_profile := "high"

var _sky_rig: Node
var _last_hour := -1.0
var _clock_accumulator := 0.0

func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if not is_instance_valid(EtheriaWorldTime):
		push_error("EtheriaSkyPreview requiere el autoload EtheriaWorldTime.")
		return
	var setup: Dictionary = EtheriaWorldTime.create_sky_rig(self, "EtheriaSkyPreviewRig", true, 0.72, 0.44, cloud_profile)
	_sky_rig = setup.get("rig") as Node
	_apply_hour()

func _process(delta: float) -> void:
	if _sky_rig == null or not is_instance_valid(_sky_rig):
		return
	_clock_accumulator += delta
	if _clock_accumulator < 1.0:
		return
	_clock_accumulator = 0.0
	_apply_hour()

func set_preview_hour(hour: float) -> void:
	follow_shared_clock = false
	preview_hour = fposmod(hour, 24.0)
	_apply_hour()

func use_shared_clock() -> void:
	follow_shared_clock = true
	_apply_hour()

func _apply_hour() -> void:
	if Engine.is_editor_hint() or _sky_rig == null or not is_instance_valid(_sky_rig):
		return
	var hour := float(EtheriaWorldTime.get_hour()) if follow_shared_clock else preview_hour
	if is_equal_approx(hour, _last_hour):
		return
	_last_hour = hour
	EtheriaWorldTime.apply_hour_to_rig(_sky_rig, hour)
