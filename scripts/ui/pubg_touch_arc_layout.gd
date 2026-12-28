class_name PubgTouchArcLayout
extends RefCounted

## One thumb arc and one utility row, for either hand. The large action rests
## in the corner, three quiet ones ring it, and the next ring out holds the
## second action, the reload of a drawn gun and the crafted lamps. A slot never
## moves when a flashlight upgrade is crafted; the two large actions trade
## places only when a weapon is drawn or put away.
## One picture for every control (tools/gen_hud_etch.py): a flat disc of smoked glass in a hairline of pale metal.
const TERMINAL_LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
const ATLAS := preload("res://assets/textures/ui_craft/touch_aaa/hud_etch_atlas.webp")

const SAFE_MARGIN_X: float = 24.0
const SAFE_MARGIN_Y: float = 20.0
const MIN_GAP_PX: float = 12.0
## Bounding squares, not discs, take the finger: 10 px keeps two of them apart after rounding.
const ARC_GAP: float = 10.0
const COMPACT_WIDTH: float = 900.0
const COMPACT_SAFE_MARGIN_X: float = 16.0
const COMPACT_MIN_GAP_PX: float = 8.0
const COMPACT_ARC_GAP: float = 8.3  # places are rounded to whole pixels, and 8 must stay 8
const COMPACT_SLOT_GAP: float = 8.0
const COMPACT_JOYSTICK_SIDE: float = 180.0
const COMPACT_LIFT: float = 14.0  # the trigger stands this much over the floor, off the stock of a shouldered gun
const WIDE_JOYSTICK_SIDE: float = 200.0

## The utility row in design units: the melee cell and up to six quick slots, with the bag over the first cell.
const ROW_SLOTS: int = 7
const SLOT_SIZE := Vector2(48.0, 56.0)
const SLOT_GAP: float = 8.0
const BAG_SIDE: float = 56.0

const COL_TEXT_SUB := Color("#d8d5cc")
const COL_TEXT_HOT := Color("#f2c977")
const REST := Color(1.0, 1.0, 1.0, 0.94)
## Under the thumb the glass clears and the rim turns bright; the trigger answers in ember. Nothing grows, so no gap closes.
const LIT := Color(1.12, 1.12, 1.12)
const PRESSED := Color("#cfc8ba", 0.34)
const PRESSED_RIM := Color("#f4efe4", 0.95)
const EMBER := Color("#d2521c", 0.46)
const EMBER_RIM := Color("#ffa25c", 0.95)
const RIM_INSET: float = 0.055  # the glass ends this share of the key inside its square

const CELL_PX: float = 128.0
const CELL_COLUMNS: int = 8
## The highest a third button of the right column may reach on a small phone: the card with the task ends above it.
const COLUMN_TOP: float = 0.367
## How far the card with the task reaches in from the right on such a phone, in its own pixels, with a gap.
const CARD_SIDE: float = 152.0
const CELLS: Array[StringName] = [&"BtnAttack", &"BtnInteract", &"BtnStealth", &"BtnSprint", &"BtnFlash", &"BtnUV", &"BtnStrobe", &"BtnInventory",
	&"BtnPause", &"LogToggle", &"BtnMelee", &"BtnDodge", &"BtnReload", &"BtnJump", &"BtnWheel", &"BtnWorkbench", &"MapButton", &"Slot", &"SlotHeld", &"BtnFlashOn",
	&"Item_pistol", &"Item_rifle", &"Item_shotgun", &"Item_flashlight", &"Item_battery", &"Item_battery_l2", &"Item_medkit", &"Item_molotov",
	&"Item_firework", &"Item_noise_bomb", &"Item_serum", &"Item_lockpick", &"Item_makeshift_lamp", &"Item_repair_kit", &"Item_rag_cloth", &"Item_scrap", &"Item_melee", &"Vital_health", &"Vital_charge", &"Vital_breath", &"Vital_ammo"]
## No key round these: the picture fills the square that takes the finger.
const BARE: Array[StringName] = [&"BtnInventory", &"BtnPause", &"LogToggle", &"MapButton"]

const HIDDEN_CLUTTER: Array[String] = [
	"BtnWheel", "BtnWorkbench",
	"BtnJump", "BtnMelee", "BtnDodge", "MapButton",
]

static var _faces: Dictionary = {}


static func clear_cache() -> void:
	_faces.clear()


static func face(node_name: StringName) -> AtlasTexture:
	var index := CELLS.find(node_name)
	if index < 0:
		return null
	if not _faces.has(node_name):
		var cell := AtlasTexture.new()
		cell.atlas = ATLAS
		cell.region = Rect2(Vector2(index % CELL_COLUMNS, floorf(float(index) / CELL_COLUMNS)) * CELL_PX, Vector2.ONE * CELL_PX)
		if String(node_name).begins_with("Vital_"):
			cell.region = cell.region.grow(-6.0)
		elif node_name in BARE:
			cell.region = cell.region.grow(-22.0)
		elif node_name in [&"Slot", &"SlotHeld"] or String(node_name).begins_with("Item_"):  # two pixels to a unit of the slot
			cell.region = cell.region.grow_individual(-16.0, -8.0, -16.0, -8.0)
		_faces[node_name] = cell
	return _faces[node_name]


## The whole control is its icon, rim included, so neighbours on the glass go out in one batch. The square that takes the finger is the
## button itself and is never drawn.
static func etch(b: BaseButton, node_name: StringName, diameter: float = 0.0) -> void:
	var none := StyleBoxFlat.new()  # the quiet, frameless control of the theme
	none.draw_center = false
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		b.add_theme_stylebox_override(state, none)
	if diameter > 0.0 and node_name not in BARE:
		var glow := StyleBoxFlat.new()
		var trigger := node_name == &"BtnAttack"
		glow.bg_color = EMBER if trigger else PRESSED
		glow.border_color = EMBER_RIM if trigger else PRESSED_RIM
		glow.set_border_width_all(2)
		glow.set_corner_radius_all(floori(diameter * (0.5 - RIM_INSET)) - 2)  # at half and over, the soft edge draws the middle twice
		glow.corner_detail = 16
		glow.set_expand_margin_all(-diameter * RIM_INSET)  # on the hairline of the key itself
		b.add_theme_stylebox_override(&"pressed", glow)
		b.add_theme_stylebox_override(&"hover_pressed", glow)
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = COL_TEXT_HOT
	ring.set_border_width_all(1)
	ring.set_corner_radius_all(4)
	b.add_theme_stylebox_override("focus", ring if b.focus_mode == Control.FOCUS_ALL else none)
	b.add_theme_color_override("icon_normal_color", REST)
	b.add_theme_color_override("icon_hover_color", REST)
	b.add_theme_color_override("icon_focus_color", REST)
	b.add_theme_color_override("icon_disabled_color", Color(REST, 0.30))
	b.add_theme_color_override("icon_pressed_color", LIT)
	b.add_theme_color_override("icon_hover_pressed_color", LIT)
	if b is Button:
		var button := b as Button
		button.icon = face(node_name)
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 0)
		button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS  # a hairline must not break up on a small screen
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER


static func _style_touch_button(btn: Control, node_name: String, _tier: String, diameter: float) -> void:
	if not (btn is BaseButton):
		return
	var b: BaseButton = btn as BaseButton
	# Keep simultaneous thumbs from taking focus away from each other.
	b.focus_mode = Control.FOCUS_ACCESSIBILITY
	InputService.guard_button(b, true)
	etch(b, StringName(node_name), diameter)
	if b is Button:
		var button: Button = b as Button
		for state: String in ["font_color", "font_hover_color", "font_focus_color"]:
			button.add_theme_color_override(state, Color(COL_TEXT_SUB, 0.0))
		button.add_theme_color_override("font_pressed_color", Color(COL_TEXT_HOT, 0.0))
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


## C50-UI-26: Owner-mandated Minimal PUBG-style mobile HUD (default 0).
static func is_minimal() -> bool:
	return int(SettingsManager.get_setting("hud_layout", 0)) == 0


## The canvas is stretched to 1280x720 or more, so a small window never looks narrow from inside it. This is how many canvas
## units one of its pixels takes when the window is compact, and 1 when it is not: the layout is solved in pixels and scaled back.
static func compact_zoom(view: Vector2, unit: float) -> float:
	return unit if unit > 1.0 and is_compact(view / unit) else 1.0


static func joystick_side(view: Vector2, viewport: Viewport) -> float:
	var zoom := compact_zoom(view, TERMINAL_LAYOUT.sheet_scale(viewport))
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


## The width of `count` quick slots and one more cell.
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
	# C50-UI-26: >= 51 px pre-pulse floor so pressed targets stay >= 48 physical px everywhere.
	var least := maxf(56.0, ceilf(maxf(51.0 * unit, UiScale.min_touch())))
	var low := Vector3(least, least * 1.34, maxf(72.0, least * 1.15))  # ring, corner, second action
	var want := (Vector3(80.0, 110.0, 88.0) * density * button_scale).max(low)
	var row_full := row_width(1 if is_minimal() else (ROW_SLOTS - 1), unit, slot_gap)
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
	else:
		# The utility row stands next to the joystick, so that the right-hand thumb cluster and the
		# first-person weapons keep the most room.
		center = effective_joy_end + min_gap + row_full * 0.5
	# The row starts at one place and the bag stands over its first cell, so neither moves when an item is found. A bag at the end
	# of the row would also push the gun out under the keys: the hands keep clear of it (weapon_manager.gd, _watch_slots).
	var row := Vector2(roundf(center - row_full * 0.5), roundf(view.y - SAFE_MARGIN_Y - SLOT_SIZE.y * unit))
	var bar := Rect2(row, Vector2(shown * (SLOT_SIZE.x + slot_gap) - slot_gap, SLOT_SIZE.y) * unit)
	var bag_side := ceilf(BAG_SIDE * unit)
	return {
		"side": side, "near": near, "reach": reach, "joystick": joystick, "bar": bar,
		"bag": Rect2(row.x, floorf(row.y - min_gap - bag_side), bag_side, bag_side),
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
		# One row over the torch and the second action, so that a low screen has room for all three.
		var row := -maxf(near + next, above + (side.z + ring) * 0.5 + arc_gap)
		out["BtnReload"] = [hub + Vector2(near, row), ring]
		out["BtnUV"] = [hub + Vector2(near + next, row), ring]
		out["BtnStrobe"] = [hub + Vector2(near + next * 2.0, row), ring]
		# Both stay hidden on a phone, but whatever shows them finds them under the same thumb.
		out["BtnWheel"] = [hub + Vector2(near, row - next), ring]
		out["BtnJump"] = [hub + Vector2(near + next, row - next), ring]
		return out
	var rest := view - Vector2(safe_x, SAFE_MARGIN_Y) - Vector2.ONE * side.y * 0.5
	var apex := (ring + side.z) * 0.5 + arc_gap
	var second_pos := rest + Vector2(-maxf(near, apex), -near - apex)
	var small := bool(plan.get("compact", false))
	var rise := minf(reach, near + COMPACT_LIFT) if small else reach
	out[first] = [rest - Vector2(0.0, rise - near if small else 0.0), side.y]
	# A 20:9 phone is too low for a third button of the column under the card with the task.
	var tall := rest.y - rise - next - ring * 0.5 > view.y * COLUMN_TOP
	var fourth := rest.y - rise - next * 2.0 - ring * 0.5 > view.y * COLUMN_TOP
	var reload := rest + Vector2(0.0, -rise - next)
	if small:  # beside the torch where the column has it, over the torch where it has not
		reload = rest + Vector2(-next, -rise - next if tall else -near - next)
	if small and armed:
		# Lift and tuck contextual BtnInteract slightly along the upper-right thumb arc on
		# compact phones so it clears the shoulder-raised rifle/shotgun trigger glove and plate bleed.
		second_pos += Vector2(-8.0, -34.0)
		# There is no height for it under the card with the task: it stands beside the card.
		second_pos.x = minf(second_pos.x, minf(view.x - CARD_SIDE, reload.x - ring * 0.5 - arc_gap) - side.z * 0.5)
	out[second] = [second_pos, side.z]
	out["BtnSprint"] = [rest + Vector2(-reach, 0.0), ring]
	out["BtnFlash"] = [rest + Vector2(-near, -near), ring]
	out["BtnStealth"] = [rest + Vector2(0.0, -rise), ring]
	out["BtnReload"] = [reload, ring]
	out["BtnUV"] = [rest + Vector2(-near - next, -next), ring]
	out["BtnStrobe"] = [rest + (Vector2(0.0, -rise - next * 2.0) if fourth else Vector2(-near - next * 2.0, -next)), ring]
	if small:
		# A long gun lies right across the cells of the runner and, at 16:9, of the torch. Both stand over it: the runner beside the
		# eye, the torch over the eye where the column has the height. The lamps, which few have, take the cells on the gun.
		if tall:
			out["BtnFlash"] = [rest + Vector2(0.0, -rise - next), ring]
			out["BtnSprint"] = [rest + Vector2(-next, -rise), ring]
			out["BtnStrobe"] = [rest + Vector2(-near - next, -next), ring]
		else:
			out["BtnSprint"] = [rest + Vector2(-near - next, -near), ring]
			out["BtnStrobe"] = [rest + Vector2(-near - next * 2.0, -near), ring]
		out["BtnUV"] = [rest + Vector2(-reach - 10.0, (side.y - ring) * 0.5), ring]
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
	var minimal := is_minimal()
	var uv := _find_ctrl(hud_root, "BtnUV")
	var strobe := _find_ctrl(hud_root, "BtnStrobe")
	var sprint := _find_ctrl(hud_root, "BtnSprint")
	if uv != null:
		uv.visible = (not minimal) and ProgressTracker.has_crafted("uv_flashlight")
	if strobe != null:
		strobe.visible = (not minimal) and ProgressTracker.has_crafted("strobe_flashlight")
	if sprint != null:
		# C50-UI-26: Keep Sprint reachable in MINIMAL when auto_sprint is OFF.
		sprint.visible = (not minimal) or (not bool(SettingsManager.get_setting("auto_sprint", true)))

	var unit := TERMINAL_LAYOUT.sheet_scale(hud_root.get_viewport()) if hud_root.is_inside_tree() else 1.0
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
