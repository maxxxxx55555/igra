extends RefCounted
## Check real hit boxes after Container layout, including the tabs Godot owns.
## Scroll content must become reachable, not all fit in the initial scroll position.
signal _scroll_applied

const BOUNDS := Rect2(0, 0, 1600, 720)
const MIN_SIDE := 48.0
var controls := 0
var labels := 0
var errors := {}
var _key := RegEx.new()

func _init() -> void:
	_key.compile("^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+$")

func inspect(root: Control, context: String, require_controls: bool = true) -> void:
	if not is_instance_valid(root) or not root.is_visible_in_tree():
		errors[context + " not visible"] = true
		return
	var before := controls
	for node in root.find_children("*", "Control", true, false):
		var control := node as Control
		if not control.is_visible_in_tree() or control.is_queued_for_deletion():
			continue
		var site := "%s/%s" % [context, _path(root, control)]
		if control is Label or control is RichTextLabel or control is Button:
			# Workbench uses Godot's automatic translation; .text stores the key.
			_text(site, control.atr(str(control.get("text"))))
		if control is TabBar:
			_tabs(control as TabBar, site)
		elif control is BaseButton or control is Slider or control is LineEdit or control is TextEdit or control is SpinBox:
			if control.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				await _control(control, site)
	if require_controls and controls == before:
		errors[context + " no interactive controls"] = true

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
			scroller.scroll_vertical += floori(offset)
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
	if rect.size.x < MIN_SIDE or rect.size.y < MIN_SIDE or not BOUNDS.encloses(rect):
		errors[site] = rect
