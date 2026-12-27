extends RefCounted
## Check real hit boxes after Container layout, including the tabs Godot owns.
## Scroll content must become reachable, not all fit in the initial scroll position.
signal _scroll_applied

var bounds := Rect2(0, 0, 1600, 720)
var overlaps := 0
var clipped := 0
const MIN_SIDE := 48.0
var controls := 0
var labels := 0
var errors := {}
var _key := RegEx.new()

func _init() -> void:
	_key.compile("\\b[A-Z][A-Z0-9]*(_[A-Z0-9]+)+\\b")

func inspect(root: Control, context: String, require_controls: bool = true) -> void:
	if not is_instance_valid(root) or not root.is_visible_in_tree():
		errors[context + " not visible"] = true
		return
	var before := controls
	# Compare controls in the same frame, before scrolling any rows into view.
	var targets: Dictionary = {}
	for node in root.find_children("*", "Control", true, false):
		var control := node as Control
		if not control.is_visible_in_tree() or control.is_queued_for_deletion():
			continue
		var site := "%s/%s" % [context, _path(root, control)]
		if control is Label or control is RichTextLabel or control is Button:
			# Workbench uses Godot's automatic translation; .text stores the key.
			var value := control.atr(str(control.get("text")))
			_text(site, value)
			_fit(control, site, value)
		if control is TabBar:
			_tabs(control as TabBar, site)
			_overlap(control, site, targets)
		elif control is BaseButton or control is Slider or control is LineEdit or control is TextEdit or control is SpinBox:
			if control.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				_overlap(control, site, targets)
	for control: Control in targets:
		if not control is TabBar:
			await _control(control, targets[control])
	if require_controls and controls == before:
		errors[context + " no interactive controls"] = true

func _overlap(control: Control, site: String, targets: Dictionary) -> void:
	var rect := _visible_box(control)
	for other: Control in targets:
		if not other.is_ancestor_of(control) and rect.intersects(_visible_box(other)):
			errors[site + " overlaps"] = targets[other]
			overlaps += 1
	targets[control] = site

func _visible_box(control: Control) -> Rect2:
	var rect := control.get_global_rect()
	var parent := control.get_parent_control()
	while parent != null:
		if parent.clip_contents:
			rect = rect.intersection(parent.get_global_rect())
		parent = parent.get_parent_control()
	return rect

func _fit(control: Control, site: String, value: String) -> void:
	if value.is_empty():
		return
	var label := control as Label
	var button := control as Button
	var rich := control as RichTextLabel
	var cut := false
	if rich:
		cut = not rich.scroll_active and rich.get_content_height() > ceili(rich.size.y)
	elif label and label.autowrap_mode != TextServer.AUTOWRAP_OFF:
		cut = label.get_visible_line_count() < label.get_line_count()
	elif label or (button and button.autowrap_mode == TextServer.AUTOWRAP_OFF):
		var font := control.get_theme_font("font")
		var size := control.get_theme_font_size("font_size")
		var available := control.size
		if button:
			available -= button.get_theme_stylebox("normal").get_minimum_size()
		var needed := font.get_multiline_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
		cut = needed.x > ceilf(available.x) or needed.y > ceilf(available.y)
	if cut:
		errors[site + " clipped " + str(control.size)] = value.left(84)
		clipped += 1

func _path(root: Control, control: Control) -> String:
	var parts := PackedStringArray()
	var node: Node = control
	while node != root:
		# Auto-generated names contain process-global counters. Use child
		# indices instead so the same defect has the same ID in each cycle.
		var label := String(node.name)
		parts.insert(0, "%s[%d]" % [node.get_class(), node.get_index(true)] if label.begins_with("@") else label)
		node = node.get_parent()
	return "/".join(parts)

func _text(site: String, value: String) -> void:
	labels += 1
	var trimmed := value.strip_edges()
	if trimmed.to_lower() in ["null", "<null>", "(null)", "nil"] or _key.search(trimmed) != null:
		errors[site + " unresolved label:"] = trimmed

func _tabs(strip: TabBar, site: String) -> void:
	for i in strip.tab_count:
		if not strip.is_tab_hidden(i):
			_text(site, strip.atr(strip.get_tab_title(i)))
			_box(site + "/tab%d" % i, strip.get_global_transform_with_canvas() * Rect2(strip.get_tab_rect(i)))

func _control(control: Control, site: String) -> void:
	var parent := control.get_parent()
	while parent != null and not parent is ScrollContainer:
		parent = parent.get_parent()
	var scroller := parent as ScrollContainer
	var rect := control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)
	if scroller != null and not scroller.get_global_rect().encloses(rect):
		# Align a new row with the top of the viewport. Following controls
		# in the same band then share this layout pass.
		var view := scroller.get_global_rect()
		var offset := rect.position.y - view.position.y
		if rect.end.y > view.end.y and offset > 0 and rect.position.x >= view.position.x and rect.end.x <= view.end.x:
			scroller.scroll_vertical += floori(offset / scroller.get_global_transform_with_canvas().get_scale().y)  # the list scrolls in its own units, and a sheet may be drawn larger
		else:
			scroller.ensure_control_visible(control)
		# Resume after the queued Container sort, before the next draw.
		_scroll_applied.emit.call_deferred()
		await _scroll_applied
		if not is_instance_valid(control) or not is_instance_valid(scroller):
			errors[site + " freed during scroll"] = true
			return
		rect = control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)
		if not scroller.get_global_rect().encloses(rect):
			errors[site + " unreachable scroll target"] = rect
	_box(site, rect)

func _box(site: String, rect: Rect2) -> void:
	controls += 1
	if rect.size.x < MIN_SIDE or rect.size.y < MIN_SIDE or not bounds.encloses(rect):
		errors[site] = rect
