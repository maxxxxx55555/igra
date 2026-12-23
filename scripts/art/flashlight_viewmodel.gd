extends Node3D
class_name FlashlightViewmodel

## The player owns this wrapper. The held-item rig migrates to Camera3D,
## so it may no longer be a direct child on a repeat setup.
const _HANDS_RIG := preload("res://scripts/overhaul/FirstPersonHandsRig.gd")
const _MIST_FLICKER := 0.025

var _rig: Node3D


func setup(player_node: Node3D) -> void:
	if not is_instance_valid(player_node):
		return
	name = "FlashlightViewmodel"
	if not is_instance_valid(_rig):
		_rig = player_node.find_child("FirstPersonHandsRig", true, false) as Node3D
	if not is_instance_valid(_rig):
		_rig = _HANDS_RIG.new()
		player_node.add_child(_rig)
		_rig.call("setup", player_node)
	_apply_comfort()


# District loading can reparent the player. _ready fires only once,
# whereas the matching exit disconnects on every move.
func _enter_tree() -> void:
	if not EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.connect(_on_setting)
	_apply_comfort()


func _on_setting(key: String, _value: Variant) -> void:
	if key == "reduce_flash" or key == "reduce_ui_motion" or key == "reduce_camera_motion":
		_apply_comfort()


func _apply_comfort() -> void:
	if not is_instance_valid(_rig):
		return
	var cone := _rig.get_node_or_null(^"HeldFlashlight/BeamCone") as MeshInstance3D
	if cone == null or not cone.material_override is ShaderMaterial:
		return
	var mat := cone.material_override as ShaderMaterial
	var still := bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false))
	var steady := still or bool(SettingsManager.get_setting("reduce_flash", false))
	mat.set_shader_parameter(&"flicker", 0.0 if steady else _MIST_FLICKER)
	mat.set_shader_parameter(&"mist_motion", 0.0 if still else 1.0)


func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.disconnect(_on_setting)
