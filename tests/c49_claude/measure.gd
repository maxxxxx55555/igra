extends RefCounted
## What a finger and an eye meet on the visible page, in canvas pixels of the 720-high canvas.
## Only what is really on the page counts: a row scrolled out of its list is neither read nor pressed.


static func sweep(root: Node) -> Dictionary:
	var out := {"min_text": 999.0, "min_text_at": "", "min_touch": 999.0, "min_touch_at": "", "cut": [], "over": [], "outside": [], "texts": {}}
	var page := (root as Window).get_visible_rect()
	var keys: Array[Control] = []
	for node: Node in root.find_children("*", "Control", true, false):
		var item := node as Control
		if not item.is_visible_in_tree() or not item.is_inside_tree() or shade(item) < 0.35:
			continue
		var rect := item.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, item.size)
		var seen := window_of(item, page)
		if not rect.intersects(seen) or rect.intersection(seen).get_area() < rect.get_area() * 0.6:
			continue
		var words := ""
		if item is Label:
			words = (item as Label).text
		elif item is Button:
			words = (item as Button).text
		elif item is RichTextLabel:
			words = (item as RichTextLabel).get_parsed_text()
		if words.strip_edges() != "" and ink(item) > 0.01:
			var size_ := px(item)
			out.texts[roundi(size_)] = int(out.texts.get(roundi(size_), 0)) + 1
			if size_ < out.min_text:
				out.min_text = size_
				out.min_text_at = "%s '%s'" % [item.name, words.left(24)]
			if is_cut(item):
				(out.cut as Array).append("%s '%s'" % [item.name, words.left(32)])
			if not page.grow(1.0).encloses(seen(item)):  # the next row of a list may wait below
				(out.outside as Array).append("%s '%s'" % [item.name, words.left(32)])
		if item is BaseButton and item.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			keys.append(item)
			var least := minf(rect.size.x, rect.size.y)
			if least < out.min_touch:
				out.min_touch = least
				out.min_touch_at = "%s '%s'" % [item.name, words.left(24)]
	for i in keys.size():
		var a := seen(keys[i])
		for j in range(i + 1, keys.size()):
			if keys[i].is_ancestor_of(keys[j]) or keys[j].is_ancestor_of(keys[i]) or layer_of(keys[i]) != layer_of(keys[j]) or keys[i].get_viewport() != keys[j].get_viewport():
				continue
			var b := seen(keys[j])
			if a.grow(-1.0).intersects(b.grow(-1.0)):
				(out.over as Array).append("%s x %s" % [keys[i].name, keys[j].name])
	return out


## What a list shows of a key: a finger cannot reach the part that is scrolled out.
static func seen(item: Control) -> Rect2:
	return window_of(item, item.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, item.size))


static func px(item: Control) -> float:
	var key := &"normal_font_size" if item is RichTextLabel else &"font_size"
	# Large text enlarges the whole canvas on top of its own units.
	return item.get_theme_font_size(key) * item.get_global_transform_with_canvas().get_scale().y * item.get_window().content_scale_factor


static func ink(item: Control) -> float:
	return item.get_theme_color(&"default_color" if item is RichTextLabel else &"font_color").a


static func shade(item: CanvasItem) -> float:
	var alpha := item.self_modulate.a
	var at: Node = item
	while at is CanvasItem:
		alpha *= (at as CanvasItem).modulate.a
		at = at.get_parent()
	return alpha


static func layer_of(item: Node) -> CanvasLayer:
	var at := item.get_parent()
	while at != null and not at is CanvasLayer:
		at = at.get_parent()
	return at as CanvasLayer


## The part of the page that the scrolling lists round the item leave open.
static func window_of(item: Control, page: Rect2) -> Rect2:
	var open := page
	var at := item.get_parent()
	while at != null:
		if at is Control and ((at as Control).clip_contents or at is ScrollContainer):
			open = open.intersection((at as Control).get_global_transform_with_canvas() * Rect2(Vector2.ZERO, (at as Control).size))
		at = at.get_parent()
	return open


## A caption that does not fit its own box, or a word broken in the middle by the wrap.
static func is_cut(item: Control) -> bool:
	if item is Label:
		var label := item as Label
		if label.autowrap_mode == TextServer.AUTOWRAP_OFF:
			return (label.clip_text or label.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING) and widest(label, label.text) > label.size.x + 1.0
		return label.get_visible_line_count() < label.get_line_count() or longest(label, label.text) > label.size.x + 1.0
	if item is Button:
		var button := item as Button
		var box := button.get_theme_stylebox(&"normal")
		var room := button.size.x - box.get_minimum_size().x
		var words := button.atr(button.text)  # a scene may hold the key of the words
		return (longest(button, words) if button.autowrap_mode != TextServer.AUTOWRAP_OFF else widest(button, words)) > room + 1.0
	return false


static func widest(item: Control, words: String) -> float:
	var font := item.get_theme_font(&"font")
	var size_ := item.get_theme_font_size(&"font_size")
	var best := 0.0
	for line in words.split("\n"):
		best = maxf(best, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size_).x)
	return best


static func longest(item: Control, words: String) -> float:
	var best := 0.0
	for word in words.replace("\n", " ").split(" ", false):
		best = maxf(best, widest(item, word))
	return best
