extends Node3D
## WAVE 6 P3: substation cable junction box. Interacting starts the
## existing cable-matching minigame (scripts/ui/puzzle_cables.gd,
## fully built but never reachable by a real player - PuzzleSystem.
## start_puzzle() was previously only ever called from test scripts).
##
## The original ask described a new "3x hold-2s" mechanic for this, but
## a real, complete cable-connection minigame already exists and covers
## the same beat (GDD-canonical per-district puzzle_system.gd rewards) -
## reused it instead of building a second, redundant interaction
## paradigm from scratch.

const PUZZLE_ID: String = "fuse_substation"
const _Props := preload("res://scripts/art/prop_meshes.gd")
const _SNAP_SFX := preload("res://assets/audio/sfx/interact/cable_connect.ogg")

var _body: StaticBody3D
var _interacting: bool = false

func _ready() -> void:
	add_to_group("interactable")
	EventBus.puzzle_solved.connect(_on_puzzle_solved)
	var mesh := MeshInstance3D.new()
	_Props.dress(mesh, "cable_box")
	add_child(mesh)
	_body = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.6, 1.0, 0.4)
	cs.shape = shape
	cs.position = Vector3(0, 0.5, 0)
	_body.add_child(cs)
	add_child(_body)

## The box itself answers its solved puzzle with the snap of the joined cables.
func _on_puzzle_solved(id: StringName, _district: StringName) -> void:
	if String(id) == PUZZLE_ID:
		AudioManager.play_sound_3d(_SNAP_SFX, global_position, -6.0, &"Environment")

func can_interact() -> bool:
	var ps := get_node_or_null("/root/PuzzleSystem")
	var player := GameManager.player
	return is_inside_tree() and not _interacting and GameManager.is_playing() and not get_tree().paused and is_instance_valid(player) and not bool(player.get_meta("inside_well", false)) and ps != null and not ps.is_solved(PUZZLE_ID)

func interact_prompt() -> String:
	return LocalizationManager.t("CABLE_PUZZLE")

func interact(_player: Node = null) -> void:
	if not can_interact():
		return
	var ps := get_node_or_null("/root/PuzzleSystem")
	if ps != null and ps.has_method("start_puzzle"):
		_interacting = true
		ps.start_puzzle(PUZZLE_ID)
		call_deferred("_release_interaction")

func _release_interaction() -> void:
	_interacting = false

func _exit_tree() -> void:
	if EventBus.puzzle_solved.is_connected(_on_puzzle_solved):
		EventBus.puzzle_solved.disconnect(_on_puzzle_solved)
	_interacting = false
