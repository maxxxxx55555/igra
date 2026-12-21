class_name Wave2ComfortableHud
extends Node

## The HUD owns the touch arc, left-handed layout and user scaling. Keep the hotbar
## above the light dock and use the same safe rectangle as the map and action buttons.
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
	var bar_size := bar.get_combined_minimum_size().max(Vector2(348, 56))
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(hud.get_viewport())
	var center := (canvas.x + inset.x - inset.z) * 0.5
	var clearance := 24.0
	# The director also sits under plain CanvasLayers in the QA scenes; only the
	# HUD itself implements has_touch_ui().
	if hud.has_method("has_touch_ui") and bool(hud.call("has_touch_ui")):
		# Leave room for all four dock targets below the six quick slots.
		clearance += maxf(56.0, roundf(canvas.y / 720.0 * 54.0)) + 20.0
		var stick := hud.get_node("BottomLeft") as Control
		center += PubgTouchArcLayout.hotbar_shift(unit, bool(hud.call("_one_handed")), stick.get_global_rect().end.x - inset.x)
	bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	bar.size = bar_size
	bar.scale = Vector2.ONE * unit
	bar.position = Vector2(center - bar_size.x * unit * 0.5, canvas.y - inset.w - clearance - bar_size.y * unit)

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
