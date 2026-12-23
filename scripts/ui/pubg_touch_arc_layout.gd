class_name PubgTouchArcLayout
extends RefCounted

## One thumb arc and one utility row, for either hand. The large action rests
## in the corner, three quiet ones ring it, and the next ring out holds the
## second action and the crafted lamps. A slot never moves when a flashlight
## upgrade is crafted; the two large actions trade places only when a weapon
## is drawn or put away.
const TOUCH_AAA_DIR: String = "res://assets/textures/ui_craft/touch_aaa"

const SAFE_MARGIN_X: float = 24.0
const SAFE_MARGIN_Y: float = 20.0
const MIN_GAP_PX: float = 12.0
## Bounding squares, not discs, take the finger: 10 px keeps two of them apart after rounding.
const ARC_GAP: float = 10.0

## The utility row in design units: up to six quick slots and the bag docked to their right.
const ROW_SLOTS: int = 6
const SLOT_SIZE := Vector2(48.0, 56.0)
const SLOT_GAP: float = 8.0
const BAG_SIDE: float = 56.0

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


## Two ranks: the action under the thumb wears a warm brass ring, everything
## around it is smoked glass with a hairline, so the street shows through.
static func _make_circle_plate(pressed: bool, primary: bool, pad_px: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if pressed:
		sb.bg_color = Color("#513718", 0.90)
		sb.shadow_size = 9
		sb.shadow_color = Color(COL_AMBER, 0.36)
	elif primary:
		sb.bg_color = Color("#1d1710", 0.80)
		sb.shadow_size = 6
		sb.shadow_color = Color(COL_AMBER, 0.14)
	else:
		sb.bg_color = Color(COL_BG_DEEP, 0.58)
	sb.border_color = COL_AMBER if (pressed or primary) else Color(COL_BRONZE, 0.55)
	sb.set_border_width_all(3 if primary else (2 if pressed else 1))
	sb.set_corner_radius_all(160)
	sb.corner_detail = 16
	sb.content_margin_left = pad_px
	sb.content_margin_top = pad_px
	sb.content_margin_right = pad_px
	sb.content_margin_bottom = pad_px
	return sb


## The bag is one more cell of the utility row, so it wears the slot's plate.
static func _make_dock_plate(pressed: bool, pad_px: float) -> StyleBoxFlat:
	var sb := MinimalNoSlopHud.make_hotbar_slot(pressed)
	sb.bg_color = Color("#513718", 0.90) if pressed else ThemeProvider.COLOR_BG_PANEL
	if not pressed:
		sb.border_color = Color(COL_BRONZE, 0.70)
	sb.set_content_margin_all(pad_px)
	return sb


static func _style_touch_button(btn: Control, node_name: String, tier: String, diameter: float) -> void:
	if not (btn is BaseButton):
		return
	var b: BaseButton = btn as BaseButton
	# Keep simultaneous thumbs from taking focus away from each other.
	b.focus_mode = Control.FOCUS_ACCESSIBILITY
	InputService.guard_button(b, true)
	var is_primary: bool = tier == "primary"
	var is_dock: bool = tier == "dock"
	var pad_px: float = roundf(diameter * (0.20 if is_primary or is_dock else 0.16))

	var normal_box: StyleBox = _make_dock_plate(false, pad_px) if is_dock else _make_circle_plate(false, is_primary, pad_px)
	var pressed_box: StyleBox = _make_dock_plate(true, pad_px) if is_dock else _make_circle_plate(true, is_primary, pad_px)
	if node_name in ["BtnFlash", "BtnStrobe", "BtnUV"]:  # their cost is written under the glyph
		for plate: StyleBox in [normal_box, pressed_box]:
			plate.content_margin_top = roundf(diameter * 0.12)
			plate.content_margin_bottom = roundf(diameter * 0.42)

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
			button.add_theme_constant_override("icon_max_width", roundi(diameter - pad_px * 2.0))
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
	slot: Rect2,
	tier: String
) -> void:
	var ctrl: Control = _find_ctrl(hud_root, node_name)
	if ctrl == null:
		return
	# A dormant action is laid out as well: it fades in where it will be used.
	_style_touch_button(ctrl, node_name, tier, slot.size.x)
	_place_rect(ctrl, slot.position, slot.size, viewport_size, hud_root)
	ctrl.global_position += Vector2(report["origin"])
	if not ctrl.visible:
		return
	var r := ctrl.get_global_rect()
	for prev: Rect2 in placed_rects:
		if r.grow(8.0).intersects(prev):
			report["overlaps"] = int(report["overlaps"]) + 1
	placed_rects.append(r)
	(report["rects"] as Dictionary)[node_name] = r
	report["placed"] = int(report["placed"]) + 1


## The width of `count` quick slots with the bag docked after them.
static func row_width(count: int, unit: float) -> float:
	return (count * (SLOT_SIZE.x + SLOT_GAP) + BAG_SIDE) * unit


## The geometry of both hands in safe-area coordinates: the diameters of the three ranks, the reach of
## the ring around the anchor and the two cells of the utility row. The anchor is the large button in
## the corner on the right, and the joystick itself in One-Handed Mode.
static func solve(view: Vector2, unit: float, button_scale: float, left: bool, joystick_end: float, shown: int = ROW_SLOTS) -> Dictionary:
	var density := clampf(minf(view.y / 720.0, view.x / 1280.0), 0.78, 1.25)
	var least := maxf(56.0, ceilf(maxf(48.0 * unit, UiScale.min_touch())))
	var low := Vector3(least, least * 1.34, maxf(72.0, least * 1.15))  # ring, corner, second action
	var want := (Vector3(64.0, 92.0, 78.0) * density * button_scale).max(low)
	var row_full := row_width(ROW_SLOTS, unit)
	var joystick := maxf(0.0, joystick_end - SAFE_MARGIN_X) * 0.5
	# What the arc may take: beside the full row slid all the way to the other side.
	var room := view.x - SAFE_MARGIN_X - MIN_GAP_PX - row_full
	room = minf(room, view.x * 0.5) if left else room - joystick_end - MIN_GAP_PX
	var side := Vector3.ZERO
	var near := 0.0
	var reach := 0.0
	for step: int in 11:
		var size_ := low.lerp(want, 1.0 - step * 0.1)
		side = Vector3(_even(size_.x), _even(size_.y), _even(size_.z))
		near = (joystick if left else side.y * 0.5) + side.x * 0.5 + ARC_GAP
		var inner := SAFE_MARGIN_X + joystick if left else side.y * 0.5
		var outer := side.x * 0.5 + (ARC_GAP + side.y if left else 0.0)
		reach = near * sqrt(2.0)
		if inner + reach + outer <= room:
			break
		# On the narrowest screens the ring flattens before anything goes under the floor.
		if step == 10:
			reach = clampf(room - inner - outer, near, reach)
	var center := view.x * 0.5
	if left:
		var edge := SAFE_MARGIN_X + joystick + reach + side.x * 0.5 + ARC_GAP + side.y
		center = maxf(center, edge + MIN_GAP_PX + row_full * 0.5)
	else:
		var edge := view.x - SAFE_MARGIN_X - side.y * 0.5 - reach - side.x * 0.5
		center = maxf(minf(center, edge - MIN_GAP_PX - row_full * 0.5), joystick_end + MIN_GAP_PX + row_full * 0.5)
	var row := Vector2(roundf(center - row_width(shown, unit) * 0.5), roundf(view.y - SAFE_MARGIN_Y - SLOT_SIZE.y * unit))
	var bar := Rect2(row, Vector2(shown * (SLOT_SIZE.x + SLOT_GAP) - SLOT_GAP, SLOT_SIZE.y) * unit)
	return {
		"side": side, "near": near, "reach": reach, "joystick": joystick, "bar": bar,
		"bag": Rect2(ceilf(bar.end.x + SLOT_GAP * unit), row.y, ceilf(BAG_SIDE * unit), ceilf(BAG_SIDE * unit)),
	}


static func _even(value: float) -> float:
	return ceilf(value * 0.5) * 2.0


## Every slot as a square around its centre. `armed` puts the attack in the corner; bare hands leave
## the corner to the thing in reach and keep the strike on the outer ring.
static func slots(view: Vector2, plan: Dictionary, left: bool, armed: bool) -> Dictionary:
	var side: Vector3 = plan["side"]
	var near: float = plan["near"]
	var reach: float = plan["reach"]
	var ring := side.x
	var next := ring + ARC_GAP
	var first := "BtnAttack" if armed else "BtnInteract"
	var second := "BtnInteract" if armed else "BtnAttack"
	var out := {}
	if left:
		var joystick: float = plan["joystick"]
		var hub := Vector2(SAFE_MARGIN_X + joystick, view.y - 22.0 - joystick)
		var corner := Vector2(reach + ring * 0.5 + ARC_GAP + side.y * 0.5, 0.0)
		var above := maxf(near, (side.y + side.z) * 0.5 + ARC_GAP)
		out[first] = [hub + corner, side.y]
		out[second] = [hub + Vector2(near + ring * 0.5 + ARC_GAP + side.z * 0.5, -above), side.z]
		out["BtnSprint"] = [hub + Vector2(reach, 0.0), ring]
		out["BtnFlash"] = [hub + Vector2(near, -near), ring]
		out["BtnStealth"] = [hub + Vector2(0.0, -reach), ring]
		out["BtnUV"] = [hub + Vector2(near, -near - next), ring]
		out["BtnStrobe"] = [hub + Vector2(0.0, -reach - next), ring]
		out["BtnWheel"] = [hub + Vector2(near, -near - next * 2.0), ring]
		out["BtnJump"] = [hub + Vector2(0.0, -reach - next * 2.0), ring]
		return out
	var rest := view - Vector2(SAFE_MARGIN_X, SAFE_MARGIN_Y) - Vector2.ONE * side.y * 0.5
	var apex := (ring + side.z) * 0.5 + ARC_GAP
	out[first] = [rest, side.y]
	out[second] = [rest + Vector2(-maxf(near, apex), -near - apex), side.z]
	out["BtnSprint"] = [rest + Vector2(-reach, 0.0), ring]
	out["BtnFlash"] = [rest + Vector2(-near, -near), ring]
	out["BtnStealth"] = [rest + Vector2(0.0, -reach), ring]
	out["BtnUV"] = [rest + Vector2(-near - next, -next), ring]
	out["BtnStrobe"] = [rest + Vector2(0.0, -reach - next), ring]
	return out


static func _shown_slots(hud_root: Control) -> int:
	var bar := hud_root.get_node_or_null("../BottomCenter")
	if bar == null:
		return ROW_SLOTS
	var count := 0
	for slot: Node in bar.get_children():
		if slot is Control and (slot as Control).visible:
			count += 1
	return clampi(count, 1, ROW_SLOTS)


static func apply_layout(hud_root: Control, viewport_size: Vector2, origin := Vector2.ZERO, button_scale: float = 1.0, left: bool = false, joystick_end: float = 0.0, armed: bool = true) -> Dictionary:
	var report: Dictionary = {
		"origin": origin,
		"placed": 0,
		"overlaps": 0,
		"rects": {} as Dictionary,
		"bar": Rect2(),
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

	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(hud_root.get_viewport()) if hud_root.is_inside_tree() else 1.0
	var plan := solve(viewport_size, unit, button_scale, left, joystick_end, _shown_slots(hud_root))
	var arc := slots(viewport_size, plan, left, armed)
	var placed_rects: Array[Rect2] = []
	for node_name: String in arc:
		var center: Vector2 = arc[node_name][0]
		var square := Vector2.ONE * float(arc[node_name][1])
		var tier := "primary" if node_name in ["BtnAttack", "BtnInteract"] else "arc"
		_place_named(hud_root, viewport_size, placed_rects, report, node_name, Rect2(center - square * 0.5, square), tier)
	_place_named(hud_root, viewport_size, placed_rects, report, "BtnInventory", plan["bag"], "dock")
	var bar: Rect2 = plan["bar"]
	bar.position += origin
	report["bar"] = bar
	return report
