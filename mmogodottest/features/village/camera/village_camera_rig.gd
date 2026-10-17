@tool
extends Camera3D

const MIN_ZOOM := 0.58
const MAX_ZOOM := 1.0
const DEFAULT_ZOOM := 0.96
# Lower elevation opens the view toward the horizon without introducing a
# free orbit. The portrait framing uses the same slightly more oblique angle.
const LANDSCAPE_CAMERA_OFFSET := Vector3(0.0, 22.0, 34.0)
const PORTRAIT_CAMERA_OFFSET := Vector3(15.0, 25.0, 0.0)

var _world_width := 42.64
var _world_depth := 26.9
var _camera_focus := Vector3.ZERO
var _base_camera_size := 30.0
var _zoom_factor := DEFAULT_ZOOM
var _safe_top := 0.0
var _safe_bottom := 0.0
var _safe_focus_offset := Vector3.ZERO


func configure(world_width: float, world_depth: float) -> void:
	_world_width = maxf(1.0, world_width)
	_world_depth = maxf(1.0, world_depth)


func get_zoom_factor() -> float:
	return _zoom_factor


func set_zoom_factor(value: float) -> void:
	_zoom_factor = clampf(value, MIN_ZOOM, MAX_ZOOM)
	fit_to_village()


func set_safe_frame(top_inset: float, bottom_inset: float) -> void:
	_safe_top = maxf(0.0, top_inset)
	_safe_bottom = maxf(0.0, bottom_inset)
	fit_to_village()


func focus_on(world_position: Vector3, zoom_factor: float = 0.76, screen_y_ratio: float = 0.5) -> void:
	_camera_focus = Vector3(world_position.x, 0.0, world_position.z)
	_zoom_factor = clampf(zoom_factor, MIN_ZOOM, MAX_ZOOM)
	fit_to_village()
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.y <= 0.0:
		return
	var safe_center_y := (viewport_size.y + _safe_top - _safe_bottom) * 0.5
	var target_y := clampf(screen_y_ratio * viewport_size.y, _safe_top + 12.0, viewport_size.y - _safe_bottom - 12.0)
	var vertical_shift := (safe_center_y - target_y) * size / viewport_size.y / _camera_elevation_sine()
	if _is_portrait():
		_camera_focus.x -= vertical_shift
	else:
		_camera_focus.z += vertical_shift
	_clamp_camera_focus()
	_apply_camera_pose()


func recenter() -> void:
	_camera_focus = Vector3.ZERO
	_zoom_factor = DEFAULT_ZOOM
	fit_to_village()


func pan_screen_delta(delta: Vector2) -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var pixels := maxf(1.0, viewport_size.y)
	var world_per_pixel := size / pixels
	var elevation_sine := _camera_elevation_sine()
	if _is_portrait():
		# The portrait camera looks along world X, so its horizontal screen axis
		# follows world Z and its vertical ground axis follows world X.
		_camera_focus.z += delta.x * world_per_pixel
		_camera_focus.x += delta.y * world_per_pixel / elevation_sine
	else:
		_camera_focus.x -= delta.x * world_per_pixel
		_camera_focus.z -= delta.y * world_per_pixel / elevation_sine
	_clamp_camera_focus()
	_apply_camera_pose()


func fit_to_village() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.y <= 0.0:
		return
	var aspect := viewport_size.x / viewport_size.y
	var safe_height := maxf(1.0, viewport_size.y - _safe_top - _safe_bottom)
	var safe_fraction := clampf(safe_height / viewport_size.y, 0.4, 1.0)
	if _is_portrait():
		_base_camera_size = maxf(_world_depth / maxf(aspect, 0.35), _world_width * _camera_elevation_sine()) / safe_fraction * 1.04
	else:
		_base_camera_size = maxf(_world_width / maxf(aspect, 0.35), _world_depth * _camera_elevation_sine()) / safe_fraction * 1.05
	_zoom_factor = clampf(_zoom_factor, MIN_ZOOM, MAX_ZOOM)
	size = _base_camera_size * _zoom_factor
	_update_safe_focus_offset(viewport_size)
	_clamp_camera_focus()
	_apply_camera_pose()


func terrain_extent_multiplier() -> int:
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.y <= 0.0:
		viewport_size = Vector2(1280.0, 720.0)
	var aspect := maxf(0.35, viewport_size.x / viewport_size.y)
	var elevation_sine := _camera_elevation_sine()
	var safe_fraction := clampf((viewport_size.y - _safe_top - _safe_bottom) / viewport_size.y, 0.4, 1.0)
	var horizontal_coverage: float
	var vertical_coverage: float
	if _is_portrait():
		var portrait_size := maxf(_world_depth / aspect, _world_width * elevation_sine) / safe_fraction * 1.04
		horizontal_coverage = portrait_size * aspect / _world_depth
		vertical_coverage = portrait_size / elevation_sine / _world_width
	else:
		var landscape_size := maxf(_world_width / aspect, _world_depth * elevation_sine) / safe_fraction * 1.05
		horizontal_coverage = landscape_size * aspect / _world_width
		vertical_coverage = landscape_size / elevation_sine / _world_depth
	# Keep ground under the view after the SubViewport changes orientation or size.
	return clampi(maxi(4, ceili(maxf(horizontal_coverage, vertical_coverage) + 0.25)), 4, 6)


func _camera_elevation_sine() -> float:
	var offset := _camera_offset()
	return clampf(offset.y / Vector2(offset.y, Vector2(offset.x, offset.z).length()).length(), 0.1, 1.0)


func _clamp_camera_focus() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.y <= 0.0:
		return
	var aspect := viewport_size.x / viewport_size.y
	var half_view_horizontal := size * aspect * 0.5
	var half_view_vertical := size / _camera_elevation_sine() * 0.5
	var max_focus_x: float
	var max_focus_z: float
	if _is_portrait():
		max_focus_x = maxf(0.0, _world_width * 0.5 - half_view_vertical)
		max_focus_z = maxf(0.0, _world_depth * 0.5 - half_view_horizontal)
	else:
		max_focus_x = maxf(0.0, _world_width * 0.5 - half_view_horizontal)
		max_focus_z = maxf(0.0, _world_depth * 0.5 - half_view_vertical)
	_camera_focus.x = clampf(_camera_focus.x, -max_focus_x - _safe_focus_offset.x, max_focus_x - _safe_focus_offset.x)
	_camera_focus.z = clampf(_camera_focus.z, -max_focus_z - _safe_focus_offset.z, max_focus_z - _safe_focus_offset.z)


func _apply_camera_pose() -> void:
	var focus := _camera_focus + _safe_focus_offset
	position = focus + _camera_offset()
	look_at(focus, Vector3.UP)


func _is_portrait() -> bool:
	var viewport_size := get_viewport().get_visible_rect().size
	return viewport_size.y > viewport_size.x


func _camera_offset() -> Vector3:
	return PORTRAIT_CAMERA_OFFSET if _is_portrait() else LANDSCAPE_CAMERA_OFFSET


func _update_safe_focus_offset(viewport_size: Vector2) -> void:
	_safe_focus_offset = Vector3.ZERO
	if viewport_size.y <= 0.0:
		return
	var screen_shift := (_safe_top - _safe_bottom) * 0.5 * size / viewport_size.y
	var ground_shift := screen_shift / _camera_elevation_sine()
	if _is_portrait():
		_safe_focus_offset.x = ground_shift
	else:
		_safe_focus_offset.z = -ground_shift
