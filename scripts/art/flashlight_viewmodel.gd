extends Node3D
class_name FlashlightViewmodel

## Clean unobstructed FPP lens mode (v2.0 Anti-Slop).
## Removes the blocky low-poly cylinder stick so the player sees the dark wet post-Soviet
## street, volumetric flashlight cone, dust motes, and silhouettes cleanly while saving 2 draw calls.

var _player: Node3D = null


func setup(player_node: Node3D) -> void:
	_player = player_node
	name = "FlashlightViewmodel"
	visible = false
	set_process(false)
