extends Area2D

var _targets: Array[Node] = []

func _ready() -> void:
	monitoring = true
	body_entered.connect(_on_entered)
	body_exited.connect(_on_exited)
	area_entered.connect(_on_area_entered)
	area_exited.connect(_on_area_exited)
func _on_entered(body: Node) -> void:
	_try_set(body)
func _on_exited(body: Node) -> void:
	_try_clear(body)
func _on_area_entered(area: Area2D) -> void:
	_try_set(area)
func _on_area_exited(area: Area2D) -> void:
	_try_clear(area)
func _try_set(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_in_group(&"interactable") or _targets.has(node):
		return
	_targets.append(node)
	var player: Node = _get_player()
	if is_instance_valid(player):
		player.call(&"set_interact_target", node)

func _try_clear(node: Node) -> void:
	if not _targets.has(node):
		return
	_targets.erase(node)
	while not _targets.is_empty() and not is_instance_valid(_targets.back()):
		_targets.pop_back()
	var player: Node = _get_player()
	if is_instance_valid(player):
		player.call(&"set_interact_target", _targets.back() if not _targets.is_empty() else null)

func _get_player() -> Node:
	var player: Node = get_parent()
	return player if is_instance_valid(player) and player.has_method(&"set_interact_target") else null
