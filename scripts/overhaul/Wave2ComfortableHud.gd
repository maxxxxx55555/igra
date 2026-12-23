class_name Wave2ComfortableHud
extends Node

## The HUD owns the touch arc, left-handed layout and user scaling. The hotbar rests on
## the bottom edge, in the same safe rectangle as the map and the action buttons.
const REMOVE_TOKENS: Array[String] = ["wifi", "wi-fi", "bonusoffer", "bonus_offer", "debuglog", "btnlog", "logpanel"]

func _ready() -> void:
	var hud := get_parent()
	_purge_clutter_nodes(hud)
	get_viewport().size_changed.connect(apply_comfortable_layout)
	call_deferred("apply_comfortable_layout")

func apply_comfortable_layout() -> void:
	var canvas := get_viewport().get_visible_rect().size
	layout_in_safe_area(canvas, UiScale.insets(canvas))

func layout_in_safe_area(canvas: Vector2, inset: Vector4) -> void:
	fit_hotbar(get_parent(), canvas, inset)

static func fit_hotbar(hud: Node, canvas: Vector2, inset: Vector4) -> void:
	var bar := hud.get_node_or_null("BottomCenter") as HBoxContainer
	if bar == null:
		return
	bar.add_theme_constant_override("separation", 8)
	# The touch arc has already measured the row: the bag docks to its right end.
	var report: Variant = hud.get("_pubg_layout_report")
	if hud.has_method("has_touch_ui") and bool(hud.call("has_touch_ui")) and report is Dictionary and (report as Dictionary).has("bar"):
		var row: Rect2 = report["bar"]
		if row.has_area():
			var scale_ := row.size.y / PubgTouchArcLayout.SLOT_SIZE.y
			bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
			bar.size = row.size / scale_
			bar.scale = Vector2.ONE * scale_
			bar.position = row.position
			return
	var bar_size := bar.get_combined_minimum_size().max(Vector2(348, 56))
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(hud.get_viewport())
	var center := (canvas.x + inset.x - inset.z) * 0.5
	bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	bar.size = bar_size
	bar.scale = Vector2.ONE * unit
	bar.position = Vector2(center - bar_size.x * unit * 0.5, canvas.y - inset.w - 24.0 - bar_size.y * unit)

func _purge_clutter_nodes(root: Node) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if not is_instance_valid(cur):
			continue
		var ln: String = cur.name.to_lower()
		var is_clutter: bool = false
		for tok in REMOVE_TOKENS:
			if ln.contains(tok):
				is_clutter = true
				break
		if is_clutter and cur != root:
			if cur is CanvasItem:
				(cur as CanvasItem).visible = false
			if cur is Control:
				(cur as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
			continue
		for ch in cur.get_children():
			stack.append(ch)
