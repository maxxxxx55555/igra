extends RefCounted
## Touch slots follow measured labels and icon padding, including translated text.

const EDGE: float = 48.0
const GAP: float = 12.0
const SIDE_BUTTONS: Array[String] = ["BtnJump", "BtnFlash", "BtnStrobe", "BtnWheel", "BtnInventory", "BtnReload", "BtnMelee", "BtnUV", "BtnDodge", "BtnWorkbench"]

## QA override: TLS_FORCE_MOBILE_TOUCH=1 forces the phone HUD in a desktop
## window, so the 1600x720 touch audit can exercise the real arc layout.
static func is_mobile() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("android") \
		or (OS.is_debug_build() and OS.get_environment("TLS_FORCE_MOBILE_TOUCH") == "1")

static func pixel_ratio(viewport: Viewport) -> float:
	var window := viewport.get_window()
	# A headless DisplayServer starts at 64x64 regardless of the requested
	# logical canvas. Never inflate all targets by ten on the dummy window.
	if window.size.x < 320:
		return 1.0
	return maxf(float(window.size.x) / maxf(1.0, viewport.get_visible_rect().size.x), 0.1)

static func pause_extent(viewport: Viewport) -> float:
	return maxf(UiScale.min_touch(), maxf(56.0, ceilf(56.0 / pixel_ratio(viewport))))

## The radar sits left of Pause (Wave2ProgressionMap._layout_safe_area). The message log takes the free
## side of it, level with Pause; where the tutorial card (tutorial_system.gd prompt_width) reaches that
## far, the log steps down beside the radar's foot instead of under the card's Skip button.
static func log_rect(viewport: Viewport, inset: Vector4, side: float) -> Rect2:
	var view := viewport.get_visible_rect().size
	var radar := roundf(134.0 * clampf(view.y / 720.0, 0.78, 1.25))
	var radar_x := view.x - inset.z - 28.0 - pause_extent(viewport) - radar
	var at := Vector2(radar_x - 10.0 - side, inset.y + 12.0)
	var card := minf(clampf(view.x - inset.x - inset.z - 568.0, 320.0, 636.0), view.x - 24.0)
	if at.x < (view.x + inset.x - inset.z + card) * 0.5 + 8.0:
		at = Vector2(radar_x - 22.0 - side, inset.y + 18.0 + radar + 27.0 - side)
	return Rect2(at, Vector2.ONE * side)

static func safe_rect(viewport_size: Vector2, inset: Vector4) -> Rect2:
	var origin := Vector2(inset.x, inset.y)
	return Rect2(origin, viewport_size - origin - Vector2(inset.z, inset.w))

static func arrange(cluster: Control, row_limit: float, factor: float = 1.0) -> Vector2:
	var hud := cluster.get_parent()
	if hud != null and hud.has_method(&"_one_handed") and hud.has_method(&"has_touch_ui") and not bool(hud.call(&"has_touch_ui")):
		var vp := cluster.get_viewport().get_visible_rect().size
		var inset: Vector4 = hud.get(&"_safe_area_inset")
		var left: bool = bool(hud.call(&"_one_handed"))
		var limit := row_limit
		var half_width := 0.0
		if left:
			var safe := safe_rect(vp, inset)
			half_width = minf(vp.x * 0.5, safe.end.x) - safe.position.x
			limit = minf(limit, (half_width - 24.0) / factor - 200.0)
		var extent := _arrange_buttons(cluster, limit, factor)
		if left:
			var span := 200.0 + extent.x - EDGE
			factor = minf(factor, (half_width - 24.0) / span)
			extent = _arrange_buttons(cluster, limit, factor)
		for path: String in ["BottomLeft", "BottomRight"]:
			var cl := hud.get_node_or_null(path) as Control
			if cl != null:
				cl.pivot_offset = Vector2(0.0 if path == "BottomLeft" else cl.size.x, cl.size.y)
				cl.scale = Vector2(factor, factor)
		cluster.anchor_left = 0.0 if left else 1.0
		cluster.anchor_right = cluster.anchor_left
		cluster.offset_left = (200.0 + extent.x) * factor + 24.0 if left else 0.0
		cluster.offset_left += inset.x if left else -inset.z
		cluster.offset_right = cluster.offset_left
		var ammo := hud.get_node_or_null("AmmoCounter") as Control
		if ammo != null:
			var ammo_h: float = ammo.offset_bottom - ammo.offset_top
			ammo.offset_bottom = -(extent.y * factor + 16.0) - inset.w
			ammo.offset_top = ammo.offset_bottom - ammo_h
		return extent
	return _arrange_buttons(cluster, row_limit, factor)


static func _arrange_buttons(cluster: Control, row_limit: float, factor: float = 1.0) -> Vector2:
	var target := Vector2.ZERO
	if is_mobile():
		var scale_factor := maxf(0.1, factor)
		var touch_floor := maxf(UiScale.min_touch(), 56.0 / pixel_ratio(cluster.get_viewport()))
		target = Vector2.ONE * ceilf(touch_floor / scale_factor)
	var gap := maxf(GAP, ceilf(8.0 / maxf(0.1, factor)))
	var extent := Vector2.ZERO
	var right: float = EDGE
	var bottom_height: float = 0.0
	for name_: String in ["BtnAttack", "BtnSprint", "BtnStealth"]:
		var button := cluster.get_node_or_null(name_) as Button
		if button == null:
			continue
		var size_: Vector2 = button.get_combined_minimum_size().max(target)
		if name_ == "BtnAttack":
			size_ = size_.max(target * 72.0 / 56.0)
		_place(button, right, EDGE, size_)
		extent.x = maxf(extent.x, right + size_.x)
		bottom_height = maxf(bottom_height, size_.y)
		right += size_.x + gap
	var above: float = EDGE + bottom_height + 16.0
	var interact := cluster.get_node_or_null("BtnInteract") as Button
	if interact != null:
		var size_: Vector2 = interact.get_combined_minimum_size().max(target * 72.0 / 56.0)
		_place(interact, 60.0, above, size_)
		above += size_.y + 16.0
	extent.y = above
	row_limit = maxf(row_limit, extent.x)
	right = EDGE
	var row_height: float = 0.0
	for name_: String in SIDE_BUTTONS:
		var button := cluster.get_node_or_null(name_) as Button
		if button == null:
			continue
		var size_: Vector2 = button.get_combined_minimum_size().max(target)
		if right > EDGE and right + size_.x > row_limit:
			above += row_height + gap
			right = EDGE
			row_height = 0.0
		_place(button, right, above, size_)
		extent.x = maxf(extent.x, right + size_.x)
		extent.y = maxf(extent.y, above + size_.y)
		row_height = maxf(row_height, size_.y)
		right += size_.x + gap
	return extent

static func _place(button: Button, right: float, bottom: float, size_: Vector2) -> void:
	button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	button.offset_left = -right - size_.x
	button.offset_right = -right
	button.offset_top = -bottom - size_.y
	button.offset_bottom = -bottom
