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
const COMPACT_WIDTH: float = 900.0
const COMPACT_SAFE_MARGIN_X: float = 16.0
const COMPACT_MIN_GAP_PX: float = 8.0
const COMPACT_ARC_GAP: float = 8.0
const COMPACT_SLOT_GAP: float = 2.0
const COMPACT_JOYSTICK_SIDE: float = 180.0
const WIDE_JOYSTICK_SIDE: float = 200.0

## The utility row in design units: up to six quick slots and the bag docked to their right.
const ROW_SLOTS: int = 6
const SLOT_SIZE := Vector2(48.0, 56.0)
const SLOT_GAP: float = 8.0
const BAG_SIDE: float = 56.0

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

## The plate canvas is 128 px and the brass rim 112 of them: the outer 8 px hold the contact shadow and
## the glow of a press, so a plate is drawn that much past the square that takes the finger.
const PLATE_BLEED: float = 8.0 / 112.0
## The scuffed iron of the quick slots, which the bag docks to.
const DOCK_PLATE: String = "res://assets/textures/ui_craft/quickslot_craft_72.webp"
## Lit from inside while the thumb is on it.
const DOCK_PRESSED := Color(4.0, 2.7, 1.5)
## Where a glyph sits on its 128 px canvas; anything not named here keeps a 24 px margin.
const GLYPH_FRAME: Dictionary = {
	"icon_touch_attack.webp": Rect2(16.0, 16.0, 96.0, 96.0),
	"icon_touch_flash.webp": Rect2(20.0, 38.0, 88.0, 52.0),
	"icon_touch_inventory.webp": Rect2(12.0, 12.0, 104.0, 104.0),
}
## The two crafted lamps are flat line art; they are struck in relief when they come into use.
const LINE_GLYPHS: Array[String] = ["icon_touch_uv.webp", "icon_touch_strobe.webp"]

static var _tex_cache: Dictionary = {}


static func clear_cache() -> void:
	_tex_cache.clear()


static func _load_tex(filename: String, in_use: bool = true) -> Texture2D:
	var path: String = TOUCH_AAA_DIR.path_join(filename)
	var struck: bool = in_use and filename in LINE_GLYPHS
	var key: String = path + ("#relief" if struck else "")
	if _tex_cache.has(key):
		var cached: Variant = _tex_cache[key]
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
			crop.atlas = _strike(icon) if struck else icon
			crop.region = GLYPH_FRAME.get(filename, Rect2(24.0, 24.0, 80.0, 80.0))
			icon = crop
		_tex_cache[key] = icon
		return icon
	return null


## Relief for flat line art, from whole-image copies only: a soft shadow, a dark lower edge, a bright
## upper lip and the face between them, so it sits on the plate like the sculpted glyphs do.
static func _strike(flat: Texture2D) -> Texture2D:
	var face := flat.get_image()
	if face == null or face.is_empty():
		return flat
	face.convert(Image.FORMAT_RGBA8)
	var side := face.get_size()
	var bounds := Rect2i(Vector2i.ZERO, side)
	var blur := Vector2i(Vector2(side) * 0.25)
	var shadow := face.duplicate() as Image
	shadow.adjust_bcs(0.0, 1.0, 1.0)
	shadow.resize(blur.x, blur.y, Image.INTERPOLATE_BILINEAR)
	shadow.resize(side.x, side.y, Image.INTERPOLATE_CUBIC)
	var edge := face.duplicate() as Image
	edge.adjust_bcs(0.34, 1.0, 1.0)
	var lip := face.duplicate() as Image
	lip.adjust_bcs(1.12, 1.0, 0.7)
	face.adjust_bcs(0.84, 1.0, 0.9)
	var relief := Image.create_empty(side.x, side.y, false, Image.FORMAT_RGBA8)
	for layer: Array in [[shadow, 3], [shadow, 2], [edge, 2], [edge, 1], [lip, -1], [face, 0]]:
		relief.blend_rect(layer[0], bounds, Vector2i(0, layer[1]))
	return ImageTexture.create_from_image(relief)


static func _plate(path: String) -> Texture2D:
	if not _tex_cache.has(path):
		_tex_cache[path] = load(path)
	return _tex_cache[path]


## Two ranks of the same machined key: spun gunmetal under smoked glass in a worn brass bezel. The action
## under the thumb has the broad bezel with its index cuts, the ring around it the thin blackened one.
static func _make_circle_plate(pressed: bool, primary: bool, diameter: float, pad_px: float) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = _plate(TOUCH_AAA_DIR.path_join("plate_%s_%s.webp" % ["primary" if primary else "arc", "pressed" if pressed else "normal"]))
	sb.set_expand_margin_all(diameter * PLATE_BLEED)
	sb.set_content_margin_all(pad_px)
	return sb


## The bag is one more cell of the utility row, so it wears the slot's plate.
static func _make_dock_plate(pressed: bool, pad_px: float) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = _plate(DOCK_PLATE)
	sb.set_texture_margin_all(12.0)
	sb.set_content_margin_all(pad_px)
	if pressed:
		sb.modulate_color = DOCK_PRESSED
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
	var pad_px: float = roundf(diameter * (0.18 if is_primary else (0.07 if is_dock else 0.14)))

	var normal_box: StyleBox = _make_dock_plate(false, pad_px) if is_dock else _make_circle_plate(false, is_primary, diameter, pad_px)
	var pressed_box: StyleBox = _make_dock_plate(true, pad_px) if is_dock else _make_circle_plate(true, is_primary, diameter, pad_px)
	if node_name in ["BtnFlash", "BtnStrobe", "BtnUV"]:  # their cost is written under the glyph
		for plate: StyleBox in [normal_box, pressed_box]:
			plate.content_margin_top = roundf(diameter * 0.12)
			plate.content_margin_bottom = roundf(diameter * 0.42)
	# The key travels one pixel under the thumb; the square that takes the finger stays where it is.
	pressed_box.content_margin_top += 1.0
	pressed_box.content_margin_bottom -= 1.0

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
		var icon_tex: Texture2D = _load_tex(icon_file, b.visible) if not icon_file.is_empty() else null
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


static func _place_rect(ctrl: Control, global_pos: Vector2, sz: Vector2, vp: Vector2, hud_root: Node, safe_x: float = SAFE_MARGIN_X) -> Rect2:
	_unclip_ancestors(ctrl, hud_root)
	var clamped_x: float = clampf(global_pos.x, safe_x, maxf(safe_x, vp.x - safe_x - sz.x))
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
	tier: String,
	safe_x: float = SAFE_MARGIN_X
) -> void:
	var ctrl: Control = _find_ctrl(hud_root, node_name)
	if ctrl == null:
		return
	# A dormant action is laid out as well: it fades in where it will be used.
	_style_touch_button(ctrl, node_name, tier, slot.size.x)
	_place_rect(ctrl, slot.position, slot.size, viewport_size, hud_root, safe_x)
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


static func is_compact(view: Vector2) -> bool:
	return view.x < COMPACT_WIDTH


## The canvas is stretched to 1280x720 or more, so a small window never looks narrow from inside it. This is how many canvas
## units one of its pixels takes when the window is compact, and 1 when it is not: the layout is solved in pixels and scaled back.
static func compact_zoom(view: Vector2, unit: float) -> float:
	return unit if unit > 1.0 and is_compact(view / unit) else 1.0


static func joystick_side(view: Vector2, viewport: Viewport) -> float:
	var zoom := compact_zoom(view, preload("res://scripts/ui/terminal_layout.gd").sheet_scale(viewport))
	return COMPACT_JOYSTICK_SIDE * zoom if is_compact(view / zoom) else WIDE_JOYSTICK_SIDE


static func _metrics(view: Vector2) -> Dictionary:
	var compact := is_compact(view)
	return {
		"compact": compact,
		"safe_x": COMPACT_SAFE_MARGIN_X if compact else SAFE_MARGIN_X,
		"min_gap": COMPACT_MIN_GAP_PX if compact else MIN_GAP_PX,
		"arc_gap": COMPACT_ARC_GAP if compact else ARC_GAP,
		"slot_gap": COMPACT_SLOT_GAP if compact else SLOT_GAP,
	}


## The width of `count` quick slots with the bag docked after them.
static func row_width(count: int, unit: float, slot_gap: float = SLOT_GAP) -> float:
	return (count * (SLOT_SIZE.x + slot_gap) + BAG_SIDE) * unit


## The geometry of both hands in safe-area coordinates: the diameters of the three ranks, the reach of
## the ring around the anchor and the two cells of the utility row. The anchor is the large button in
## the corner on the right, and the joystick itself in One-Handed Mode.
static func solve(view: Vector2, unit: float, button_scale: float, left: bool, joystick_end: float, shown: int = ROW_SLOTS) -> Dictionary:
	var m := _metrics(view)
	var compact: bool = bool(m["compact"])
	var safe_x: float = float(m["safe_x"])
	var min_gap: float = float(m["min_gap"])
	var arc_gap: float = float(m["arc_gap"])
	var slot_gap: float = float(m["slot_gap"])
	var density := clampf(minf(view.y / 720.0, view.x / 1280.0), 0.78, 1.25)
	var least := maxf(56.0, ceilf(maxf(48.0 * unit, UiScale.min_touch())))
	var low := Vector3(least, least * 1.34, maxf(72.0, least * 1.15))  # ring, corner, second action
	var want := (Vector3(64.0, 92.0, 78.0) * density * button_scale).max(low)
	var row_full := row_width(ROW_SLOTS, unit, slot_gap)
	var effective_joy_end := minf(joystick_end, COMPACT_JOYSTICK_SIDE) if compact else joystick_end
	var joystick := maxf(0.0, effective_joy_end - safe_x) * 0.5
	# What the arc may take: beside the full row slid all the way to the other side.
	var room := view.x - safe_x - min_gap - row_full
	room = minf(room, view.x * 0.5) if left else room - effective_joy_end - min_gap
	var side := Vector3.ZERO
	var near := 0.0
	var reach := 0.0
	for step: int in 11:
		var size_ := low.lerp(want, 1.0 - step * 0.1)
		side = Vector3(_even(size_.x), _even(size_.y), _even(size_.z))
		near = (joystick if left else side.y * 0.5) + side.x * 0.5 + arc_gap
		var inner := safe_x + joystick if left else side.y * 0.5
		var outer := side.x * 0.5 + (arc_gap + side.y if left else 0.0)
		reach = near * sqrt(2.0)
		if inner + reach + outer <= room:
			break
		# On the narrowest screens the ring flattens before anything goes under the floor.
		if step == 10:
			reach = clampf(room - inner - outer, near, reach)
	var center := view.x * 0.5
	if left:
		var edge := safe_x + joystick + reach + side.x * 0.5 + arc_gap + side.y
		center = maxf(center, edge + min_gap + row_full * 0.5)
	elif compact:
		# On compact phones keep the 6-slot utility row anchored left next to the joystick so the
		# right-hand thumb cluster and first-person weapons retain maximum clearance.
		center = effective_joy_end + min_gap + row_full * 0.5
	else:
		var edge := view.x - safe_x - side.y * 0.5 - reach - side.x * 0.5
		center = maxf(minf(center, edge - min_gap - row_full * 0.5), effective_joy_end + min_gap + row_full * 0.5)
	var row := Vector2(roundf(center - row_width(shown, unit, slot_gap) * 0.5), roundf(view.y - SAFE_MARGIN_Y - SLOT_SIZE.y * unit))
	var bar := Rect2(row, Vector2(shown * (SLOT_SIZE.x + slot_gap) - slot_gap, SLOT_SIZE.y) * unit)
	return {
		"side": side, "near": near, "reach": reach, "joystick": joystick, "bar": bar,
		"bag": Rect2(ceilf(bar.end.x + slot_gap * unit), row.y, ceilf(BAG_SIDE * unit), ceilf(BAG_SIDE * unit)),
		"safe_x": safe_x, "arc_gap": arc_gap, "slot_gap": slot_gap, "compact": compact,
	}


static func _even(value: float) -> float:
	return ceilf(value * 0.5) * 2.0


## Every slot as a square around its centre. `armed` puts the attack in the corner; bare hands leave
## the corner to the thing in reach and keep the strike on the outer ring.
static func slots(view: Vector2, plan: Dictionary, left: bool, armed: bool) -> Dictionary:
	var side: Vector3 = plan["side"]
	var near: float = plan["near"]
	var reach: float = plan["reach"]
	var safe_x: float = float(plan.get("safe_x", SAFE_MARGIN_X))
	var arc_gap: float = float(plan.get("arc_gap", ARC_GAP))
	var ring := side.x
	var next := ring + arc_gap
	var first := "BtnAttack" if armed else "BtnInteract"
	var second := "BtnInteract" if armed else "BtnAttack"
	var out := {}
	if left:
		var joystick: float = plan["joystick"]
		var hub := Vector2(safe_x + joystick, view.y - 22.0 - joystick)
		var corner := Vector2(reach + ring * 0.5 + arc_gap + side.y * 0.5, 0.0)
		var above := maxf(near, (side.y + side.z) * 0.5 + arc_gap)
		out[first] = [hub + corner, side.y]
		out[second] = [hub + Vector2(near + ring * 0.5 + arc_gap + side.z * 0.5, -above), side.z]
		out["BtnSprint"] = [hub + Vector2(reach, 0.0), ring]
		out["BtnFlash"] = [hub + Vector2(near, -near), ring]
		out["BtnStealth"] = [hub + Vector2(0.0, -reach), ring]
		out["BtnUV"] = [hub + Vector2(near, -near - next), ring]
		out["BtnStrobe"] = [hub + Vector2(0.0, -reach - next), ring]
		out["BtnWheel"] = [hub + Vector2(near, -near - next * 2.0), ring]
		out["BtnJump"] = [hub + Vector2(0.0, -reach - next * 2.0), ring]
		return out
	var rest := view - Vector2(safe_x, SAFE_MARGIN_Y) - Vector2.ONE * side.y * 0.5
	var apex := (ring + side.z) * 0.5 + arc_gap
	out[first] = [rest, side.y]
	var second_pos := rest + Vector2(-maxf(near, apex), -near - apex)
	if bool(plan.get("compact", false)) and armed:
		# Lift and tuck contextual BtnInteract slightly along the upper-right thumb arc on
		# compact phones so it clears the shoulder-raised rifle/shotgun trigger glove and plate bleed.
		second_pos += Vector2(-8.0, -34.0)
	out[second] = [second_pos, side.z]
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
	var zoom := compact_zoom(viewport_size, unit)
	var view := viewport_size / zoom
	var plan := solve(view, unit / zoom, button_scale, left, joystick_end / zoom, _shown_slots(hud_root))
	var safe_x: float = float(plan.get("safe_x", SAFE_MARGIN_X)) * zoom
	var arc := slots(view, plan, left, armed)
	var placed_rects: Array[Rect2] = []
	for node_name: String in arc:
		var center: Vector2 = arc[node_name][0] * zoom
		var square := Vector2.ONE * float(arc[node_name][1]) * zoom
		var tier := "primary" if node_name in ["BtnAttack", "BtnInteract"] else "arc"
		_place_named(hud_root, viewport_size, placed_rects, report, node_name, Rect2(center - square * 0.5, square), tier, safe_x)
	_place_named(hud_root, viewport_size, placed_rects, report, "BtnInventory", Rect2(plan["bag"].position * zoom, plan["bag"].size * zoom), "dock", safe_x)
	var bar := Rect2(plan["bar"].position * zoom + origin, plan["bar"].size * zoom)
	report["bar"] = bar
	report["slot_gap"] = float(plan.get("slot_gap", SLOT_GAP))
	report["compact"] = bool(plan.get("compact", false))
	return report


## Apply the solved slot stride and frame width after Wave2ComfortableHud positions BottomCenter
## so compact 6-slot bars never expand back into the docked bag or right-hand thumb cluster.
static func apply_bar_spacing(hud_root: Node, report: Dictionary) -> void:
	if not is_instance_valid(hud_root) or not report.has("bar"):
		return
	var bar := hud_root.get_node_or_null("BottomCenter") as HBoxContainer
	if bar == null:
		return
	var row: Rect2 = report["bar"]
	if not row.has_area():
		return
	var gap := float(report.get("slot_gap", SLOT_GAP))
	var scale_ := row.size.y / SLOT_SIZE.y
	bar.add_theme_constant_override("separation", roundi(gap))
	bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	bar.size = row.size / scale_
	bar.scale = Vector2.ONE * scale_
	bar.position = row.position
	var border_size := Vector2(50.0, 50.0) if gap < 6.0 else Vector2(54.0, 54.0)
	for child: Node in bar.get_children():
		var border := child.get_node_or_null("Border") as Control
		if border != null:
			border.size = border_size
			border.position = Vector2(-1.0, -1.0)
