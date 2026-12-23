extends RefCounted

# Drawing on the grid itself keeps paths below its children and inside the
# scroll clip, even while switching tabs or resizing localized descriptions.
static func attach(grid: GridContainer) -> void:
	grid.draw.connect(_draw_paths.bind(grid))
	grid.sort_children.connect(grid.queue_redraw)
	grid.queue_redraw()

static func _draw_paths(grid: GridContainer) -> void:
	var cards := {}
	for child in grid.get_children():
		if child is SkillButton:
			cards[String(child._skill_id)] = child
	for card: SkillButton in cards.values():
		for required in card._skill_data.get("requires", []):
			var source := cards.get(String(required)) as SkillButton
			if source != null:
				_connect_cards(grid, source.get_rect(), card.get_rect())

static func _connect_cards(grid: GridContainer, source: Rect2, target: Rect2) -> void:
	var start := source.get_center()
	var finish := target.get_center()
	if is_equal_approx(source.position.y, target.position.y):
		start.x = source.end.x
		finish.x = target.position.x
		if finish.x - start.x <= grid.get_theme_constant("h_separation") + 1:
			_segment(grid, start, finish)
			return
		# Skip intervening siblings via the gutter above this row.
		start = Vector2(source.get_center().x, source.position.y)
		finish = Vector2(target.get_center().x, target.position.y)
	else:
		start.y = source.end.y
		finish.y = target.position.y
	var lane := start.y + (finish.y - start.y) * 0.5 if finish.y > start.y else start.y - 6.0
	var left := Vector2(start.x, lane)
	var right := Vector2(finish.x, lane)
	_segment(grid, start, left)
	_segment(grid, left, right)
	_segment(grid, right, finish)

static func _segment(grid: GridContainer, a: Vector2, b: Vector2) -> void:
	if not a.is_equal_approx(b):
		grid.draw_line(a, b, ThemeProvider.COLOR_AMBER, 2.0, true)
