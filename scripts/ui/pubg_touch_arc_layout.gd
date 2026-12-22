class_name PubgTouchArcLayout
extends RefCounted

## One grid for both hands. Stable primary slots never jump when a
## flashlight upgrade is crafted, restored or removed on a new run.
const TOUCH_AAA_DIR: String = "res://assets/textures/ui_craft/touch_aaa"

const SAFE_MARGIN_X: float = 24.0
const SAFE_MARGIN_Y: float = 20.0
const MIN_GAP_PX: float = 12.0
const DOCK_HALF_WIDTH := 192.0

const COL_BG := Color("#10151c")
const COL_BG_DEEP := Color("#070a0f")
const COL_BRONZE := ThemeProvider.COLOR_AMBER_DIM
const COL_AMBER := Color("#d99b38")
const COL_TEXT_SUB := Color("#e8ecef")
const COL_TEXT_HOT := Color("#f2c977")

const ICON_MAP: Dictionary = {
	"BtnAttack": "icon_touch_attack.webp",
	"BtnInteract": "icon_touch_interact.webp",
	"BtnMelee": "icon_touch_melee.webp",
	"BtnJump": "icon_touch_jump.webp",
	"BtnDodge": "icon_touch_dodge.webp",
	"BtnReload": "icon_touch_reload.webp",
	"BtnSprint": "icon_touch_sprint.webp",
	"BtnStealth": "icon_touch_stealth.webp",
	"BtnFlash": "icon_touch_flash.webp",
	"BtnUV": "icon_touch_uv.webp",
	"BtnStrobe": "icon_touch_strobe.webp",
	"BtnWheel": "icon_touch_wheel.webp",
	"BtnInventory": "icon_touch_inventory.webp",
	"BtnWorkbench": "icon_touch_workbench.webp",
	"MapButton": "icon_touch_map.webp",
}

const HIDDEN_CLUTTER: Array[String] = [
	"BtnWheel", "BtnWorkbench",
	"BtnJump", "BtnReload", "BtnMelee", "BtnDodge", "MapButton",
]

static var _tex_cache: Dictionary = {}


static func clear_cache() -> void:
	_tex_cache.clear()


static func _load_tex(filename: String) -> Texture2D:
	var path: String = TOUCH_AAA_DIR.path_join(filename)
	if _tex_cache.has(path):
		var cached: Variant = _tex_cache[path]
		if cached is Texture2D:
			return cached as Texture2D
	if not ResourceLoader.exists(path):
		var alt := path.replace(".webp", ".png")
		if not ResourceLoader.exists(alt):
			return null
		path = alt
	var res: Resource = ResourceLoader.load(path)
	if res is Texture2D:
		var icon := res as Texture2D
		# The authored icons include a transparent 128px staging canvas.
		# Frame the glyph optically; share the original texture and sampler.
		if icon.get_size() == Vector2(128, 128):
			var crop := AtlasTexture.new()
			crop.atlas = icon
			var pad := 16.0 if filename == "icon_touch_attack.webp" else 24.0
			crop.region = Rect2(Vector2.ZERO, icon.get_size()).grow(-pad)
			icon = crop
		_tex_cache[path] = icon
		return icon
	return null


static func _make_circle_plate(pressed: bool, primary: bool, pad_px: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#513718", 0.90) if pressed else Color(COL_BG_DEEP, 0.84)
	if pressed:
		sb.shadow_size = 7
		sb.shadow_color = Color(COL_AMBER, 0.36)
	sb.border_color = COL_AMBER if (pressed or primary) else Color(COL_BRONZE, 0.90)
	sb.set_border_width_all(2 if (pressed or primary) else 1)
	sb.set_corner_radius_all(80)
	sb.corner_detail = 12
	sb.content_margin_left = pad_px
	sb.content_margin_top = pad_px
	sb.content_margin_right = pad_px
	sb.content_margin_bottom = pad_px
	return sb


static func _style_touch_button(btn: Control, node_name: String, tier: String) -> void:
	if not (btn is BaseButton):
		return
	var b: BaseButton = btn as BaseButton
	# Keep simultaneous thumbs from taking focus away from each other.
	b.focus_mode = Control.FOCUS_ACCESSIBILITY
	InputService.guard_button(b, true)
	var is_primary: bool = (tier == "primary" or tier == "interact")
	var pad_px: float = 10.0 if is_primary else 8.0

	var normal_box: StyleBox = _make_circle_plate(false, is_primary, pad_px)
	var pressed_box: StyleBox = _make_circle_plate(true, true, pad_px)
	if node_name in ["BtnFlash", "BtnStrobe", "BtnUV"]:  # their cost is written under the glyph
		for plate: StyleBox in [normal_box, pressed_box]:
			plate.content_margin_top = 8.0
			plate.content_margin_bottom = 26.0

	b.add_theme_stylebox_override("normal", normal_box)
	b.add_theme_stylebox_override("hover", normal_box)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("disabled", normal_box)
	b.add_theme_stylebox_override("hover_pressed", pressed_box)
	b.add_theme_color_override("icon_normal_color", Color.WHITE)
	b.add_theme_color_override("icon_hover_color", Color.WHITE)
	b.add_theme_color_override("icon_pressed_color", COL_TEXT_HOT)
	b.add_theme_color_override("icon_hover_pressed_color", COL_TEXT_HOT)
	b.add_theme_stylebox_override("pressed", pressed_box)
	b.add_theme_color_override("font_color", COL_TEXT_SUB)
	b.add_theme_color_override("font_pressed_color", COL_TEXT_HOT)
	b.add_theme_color_override("font_hover_color", COL_TEXT_SUB)

	if b is Button:
		var button: Button = b as Button
		var icon_file: String = str(ICON_MAP.get(node_name, ""))
		var icon_tex: Texture2D = _load_tex(icon_file) if not icon_file.is_empty() else null
		if icon_tex != null:
			button.icon = icon_tex
			button.add_theme_constant_override("icon_max_width", 44)
			button.expand_icon = true
			button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
			button.add_theme_color_override("font_color", Color(COL_TEXT_SUB, 0.0))
			button.add_theme_color_override("font_hover_color", Color(COL_TEXT_SUB, 0.0))
			button.add_theme_color_override("font_pressed_color", Color(COL_TEXT_HOT, 0.0))
			button.add_theme_color_override("font_focus_color", Color(COL_TEXT_SUB, 0.0))
			button.clip_text = true
		for child: Node in button.get_children():
			if child is TextureRect or child is Panel or child is ColorRect:
				(child as Control).visible = false


static func _unclip_ancestors(ctrl: Control, stop_at: Node) -> void:
	var cur: Node = ctrl.get_parent()
	while cur != null and cur != stop_at:
		if cur is Control:
			(cur as Control).clip_contents = false
		cur = cur.get_parent()


static func _place_rect(ctrl: Control, global_pos: Vector2, sz: Vector2, vp: Vector2, hud_root: Node) -> Rect2:
	_unclip_ancestors(ctrl, hud_root)
	var clamped_x: float = clampf(global_pos.x, SAFE_MARGIN_X, maxf(SAFE_MARGIN_X, vp.x - SAFE_MARGIN_X - sz.x))
	var clamped_y: float = clampf(global_pos.y, SAFE_MARGIN_Y, maxf(SAFE_MARGIN_Y, vp.y - SAFE_MARGIN_Y - sz.y))
	var target_global := Vector2(roundf(clamped_x), roundf(clamped_y))

	ctrl.anchor_left = 0.0
	ctrl.anchor_top = 0.0
	ctrl.anchor_right = 0.0
	ctrl.anchor_bottom = 0.0
	ctrl.custom_minimum_size = sz
	ctrl.size = sz

	var parent_ctrl: Control = ctrl.get_parent() as Control
	if parent_ctrl != null:
		ctrl.position = target_global - parent_ctrl.get_global_rect().position
	else:
		ctrl.position = target_global
	return Rect2(target_global, sz)


static func _find_ctrl(root: Node, node_name: String) -> Control:
	var n: Node = root.find_child(node_name, true, false)
	if n is Control:
		return n as Control
	return null


static func _place_named(
	hud_root: Control,
	viewport_size: Vector2,
	placed_rects: Array[Rect2],
	report: Dictionary,
	node_name: String,
	pos: Vector2,
	sz: Vector2,
	tier: String
) -> void:
	var ctrl: Control = _find_ctrl(hud_root, node_name)
	if ctrl == null or not ctrl.visible:
		return
	_style_touch_button(ctrl, node_name, tier)
	var r: Rect2 = _place_rect(ctrl, pos, sz, viewport_size, hud_root)
	ctrl.global_position += Vector2(report["origin"])
	r = ctrl.get_global_rect()
	for prev: Rect2 in placed_rects:
		if r.grow(8.0).intersects(prev):
			report["overlaps"] = int(report["overlaps"]) + 1
	placed_rects.append(r)
	(report["rects"] as Dictionary)[node_name] = r
	report["placed"] = int(report["placed"]) + 1


static func hotbar_shift(unit: float, left: bool, joystick_end: float) -> float:
	return maxf(0.0, joystick_end - SAFE_MARGIN_X) * 0.5 if left and unit > 1.0 else 0.0


static func apply_layout(hud_root: Control, viewport_size: Vector2, origin := Vector2.ZERO, button_scale: float = 1.0, left: bool = false, joystick_end: float = 0.0) -> Dictionary:
	var report: Dictionary = {
		"origin": origin,
		"placed": 0,
		"overlaps": 0,
		"rects": {} as Dictionary,
	}
	if not is_instance_valid(hud_root):
		return report
	if viewport_size.x < 320.0 or viewport_size.y < 240.0:
		return report

	for cname: String in HIDDEN_CLUTTER:
		var hidden := _find_ctrl(hud_root, cname)
		if hidden != null:
			hidden.hide()
	var uv := _find_ctrl(hud_root, "BtnUV")
	var strobe := _find_ctrl(hud_root, "BtnStrobe")
	if uv != null:
		uv.visible = ProgressTracker.has_crafted("uv_flashlight")
	if strobe != null:
		strobe.visible = ProgressTracker.has_crafted("strobe_flashlight")

	# Reserve the six-slot dock and joystick first. Bound the pitch once:
	# independently clamping centres to the safe edge can stack two circles.
	var edge := maxf(SAFE_MARGIN_X, joystick_end + 16.0) if left else SAFE_MARGIN_X
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(hud_root.get_viewport()) if hud_root.is_inside_tree() else 1.0
	var dock_half := maxf(DOCK_HALF_WIDTH, (6.0 * 48.0 + 5.0 * 8.0) * unit * 0.5)
	var span := viewport_size.x * 0.5 + hotbar_shift(unit, left, joystick_end) - dock_half - edge - MIN_GAP_PX
	var scale := clampf(minf(viewport_size.y / 720.0, viewport_size.x / 1280.0), 0.78, 1.25)
	var minimum := maxf(56.0, ceilf(maxf(48.0 * unit, UiScale.min_touch())))
	# Reflow the eight live slots if safe insets and the density floor
	# leave too little width for three columns beside the joystick.
	var floor_pitch := minimum + MIN_GAP_PX
	var columns := 2 if span < 3.0 * floor_pitch else 3
	var rows := 4.0 if columns == 2 else 3.0
	var limit := floorf(minf(span / columns, (viewport_size.y - 280.0) / rows))
	var wanted := maxf(84.0, roundf(84.0 * scale * button_scale))
	var pitch := clampf(wanted, floor_pitch, maxf(floor_pitch, limit))
	var dir := 1.0 if left else -1.0
	var start := edge if left else viewport_size.x - edge
	var placed_rects: Array[Rect2] = []
	var slots := [
		"BtnInteract", "BtnAttack", "BtnInventory",
		"BtnStealth", "BtnFlash", "BtnSprint",
		"BtnStrobe", "BtnUV", "BtnWheel", "BtnJump",
	]
	for i: int in slots.size():
		var node_name: String = slots[i]
		var col := i % columns
		var row := floorf(float(i) / columns)
		var center := Vector2(start + dir * pitch * (col + 0.5), viewport_size.y - SAFE_MARGIN_Y - pitch * (row + 0.5))
		# Lift the inner slot of each row to follow the thumb sweep.
		center.y -= 6.0 * col
		var tier := "arc"
		var diameter := maxf(minimum, minf(pitch - 24.0, roundf(60.0 * scale * button_scale)))
		if node_name == "BtnInteract":
			tier = "interact"
			diameter = pitch - MIN_GAP_PX
		elif node_name == "BtnAttack":
			tier = "primary"
			diameter = maxf(minimum, minf(pitch - 18.0, roundf(66.0 * scale * button_scale)))
		var sz := Vector2.ONE * diameter
		var pos := center - sz * 0.5
		var ctrl := _find_ctrl(hud_root, node_name)
		if ctrl == null:
			continue
		# Keep alternate actions in their own hand's geometry even while dormant.
		if not ctrl.visible:
			if left:
				_place_rect(ctrl, pos, sz, viewport_size, hud_root)
				ctrl.global_position += origin
			continue
		_place_named(hud_root, viewport_size, placed_rects, report, node_name, pos, sz, tier)
	return report
