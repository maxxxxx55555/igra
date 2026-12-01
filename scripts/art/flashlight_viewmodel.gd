extends Node3D
class_name FlashlightViewmodel

## Restrained FPP Held-Item Rig Wrapper (Pack 2A Extra).
## Player sees ONLY what is currently held in their hands (flashlight tube or wiping rag).

const _HANDS_RIG := preload("res://scripts/overhaul/FirstPersonHandsRig.gd")

var _player: Node3D = null
var _rig: Node3D = null


func setup(player_node: Node3D) -> void:
	_player = player_node
	name = "FlashlightViewmodel"
	visible = true
	set_process(false)
	if _player == null or not is_instance_valid(_player):
		return
	var existing := _player.get_node_or_null("FirstPersonHandsRig") as Node3D
	if existing != null:
		_rig = existing
		return
	_rig = _HANDS_RIG.new() as Node3D
	if _rig != null:
		_player.add_child(_rig)
		_rig.call("setup", _player)
