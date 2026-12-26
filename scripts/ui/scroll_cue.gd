extends Node2D
## "There is more below": a soft fade with a small chevron on the bottom edge of a scroll area, gone at the end of the list.
## A Node2D is not sorted by the ScrollContainer, is clipped with it and draws over its rows.

const FADE := 30.0


static func attach(scroll: ScrollContainer) -> void:
	var cue := new()
	cue.name = &"ScrollCue"
	scroll.add_child(cue)
	var bar := scroll.get_v_scroll_bar()
	bar.changed.connect(cue.queue_redraw)
	bar.value_changed.connect(cue.queue_redraw.unbind(1))
	scroll.resized.connect(cue.queue_redraw)


func _draw() -> void:
	var scroll := get_parent() as ScrollContainer
	if scroll == null:
		return
	var bar := scroll.get_v_scroll_bar()
	if bar.max_value - bar.page - bar.value < 4.0:
		return
	var right := scroll.size.x - bar.size.x
	var low := scroll.size.y
	var clear := Color(ThemeProvider.COLOR_BG_DARK, 0.0)
	var dark := Color(ThemeProvider.COLOR_BG_DARK, 0.92)
	draw_polygon(
		PackedVector2Array([Vector2(0.0, low - FADE), Vector2(right, low - FADE), Vector2(right, low), Vector2(0.0, low)]),
		PackedColorArray([clear, clear, dark, dark]))
	var tip := Vector2(right * 0.5, low - 5.0)
	draw_polyline(PackedVector2Array([tip + Vector2(-9.0, -7.0), tip, tip + Vector2(9.0, -7.0)]), ThemeProvider.COLOR_SODIUM, 2.0, true)
