extends RefCounted
class_name EtheriaDisplaySafeArea

## Converts the platform safe rectangle into the local coordinates of a Control.
## Vector4 components are ordered left, top, right, bottom.
static func insets_for(control: Control) -> Vector4:
	if not is_instance_valid(control) or control.size.x <= 0.0 or control.size.y <= 0.0:
		return Vector4.ZERO
	if OS.has_feature("web"):
		return _browser_css_insets(control.size)
	var screen_size := DisplayServer.screen_get_size()
	if screen_size.x <= 0 or screen_size.y <= 0:
		return Vector4.ZERO
	var safe_rect := DisplayServer.get_display_safe_area()
	if safe_rect.size.x <= 0 or safe_rect.size.y <= 0:
		return Vector4.ZERO
	return Vector4(
		control.size.x * float(safe_rect.position.x) / float(screen_size.x),
		control.size.y * float(safe_rect.position.y) / float(screen_size.y),
		control.size.x * float(screen_size.x - safe_rect.end.x) / float(screen_size.x),
		control.size.y * float(screen_size.y - safe_rect.end.y) / float(screen_size.y)
	)


static func css_insets_to_control(control_size: Vector2, css_view_size: Vector2, css_insets: Vector4) -> Vector4:
	if control_size.x <= 0.0 or control_size.y <= 0.0 or css_view_size.x <= 0.0 or css_view_size.y <= 0.0:
		return Vector4.ZERO
	# With stretch/aspect="expand", one CSS pixel maps through the uniform
	# scale that fits the logical viewport; the extra axis extends the canvas.
	var scale := minf(css_view_size.x / control_size.x, css_view_size.y / control_size.y)
	if scale <= 0.0:
		return Vector4.ZERO
	return css_insets / scale


static func _browser_css_insets(control_size: Vector2) -> Vector4:
	var payload: Variant = JavaScriptBridge.eval("""
		(function () {
			const probe = document.createElement('div');
			probe.style.cssText = 'position:fixed;visibility:hidden;pointer-events:none;'
				+ 'padding-top:env(safe-area-inset-top);padding-right:env(safe-area-inset-right);'
				+ 'padding-bottom:env(safe-area-inset-bottom);padding-left:env(safe-area-inset-left);';
			document.documentElement.appendChild(probe);
			const style = window.getComputedStyle(probe);
			const result = JSON.stringify([
				window.innerWidth || document.documentElement.clientWidth,
				window.innerHeight || document.documentElement.clientHeight,
				parseFloat(style.paddingLeft) || 0,
				parseFloat(style.paddingTop) || 0,
				parseFloat(style.paddingRight) || 0,
				parseFloat(style.paddingBottom) || 0
			]);
			probe.remove();
			return result;
		})()
	""", true)
	var values: Variant = JSON.parse_string(str(payload))
	if not values is Array or values.size() < 6:
		return Vector4.ZERO
	var css_view_size := Vector2(float(values[0]), float(values[1]))
	var css_insets := Vector4(float(values[2]), float(values[3]), float(values[4]), float(values[5]))
	return css_insets_to_control(control_size, css_view_size, css_insets)
