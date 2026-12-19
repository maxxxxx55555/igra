extends Node
## Screen roots and their decorative backdrops may stretch. Embedded widgets keep their own layout.
signal insets_changed

var _last_insets := Vector4.ZERO

func _ready() -> void:
	# Android can move system bars or reverse landscape without a size change.
	if OS.has_feature("mobile"):
		var timer := Timer.new()
		timer.process_mode = Node.PROCESS_MODE_ALWAYS
		timer.ignore_time_scale = true
		timer.wait_time = 0.25
		timer.timeout.connect(_check_insets)
		add_child(timer)
		timer.start()
		_check_insets()
	get_tree().node_added.connect(_on_node_added)

func _check_insets() -> void:
	var current := UiScale.insets(get_viewport().get_visible_rect().size)
	if current != _last_insets:
		_last_insets = current
		insets_changed.emit()

func _on_node_added(node: Node) -> void:
	if not node is Control:
		return
	if node is ScrollContainer:
		node.get_v_scroll_bar().custom_minimum_size.x = maxf(48.0, node.get_v_scroll_bar().custom_minimum_size.x)
		node.get_h_scroll_bar().custom_minimum_size.y = maxf(48.0, node.get_h_scroll_bar().custom_minimum_size.y)
	var parent := node.get_parent()
	if node.scene_file_path.begins_with("res://scenes/ui/") and not parent is Container:
		if parent is Window or parent is CanvasLayer or node.anchor_right == 1.0 and node.anchor_bottom == 1.0:
			node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	elif (node is TextureRect or node is ColorRect) and parent != null:
		if not parent.scene_file_path.begins_with("res://scenes/ui/"):
			return
		if node.name not in [&"BG", &"Background", &"Backdrop", &"KeyArt", &"Flicker", &"FadeRect"] and not (node.anchor_right == 1.0 and node.anchor_bottom == 1.0):
			return
		node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		if node is TextureRect:
			node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
