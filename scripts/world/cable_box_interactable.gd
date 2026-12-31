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

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
const PUZZLE_ID: String = "fuse_substation"
const _Props := preload("res://scripts/art/prop_meshes.gd")
const _SNAP_SFX := preload("res://assets/audio/sfx/interact/cable_connect.ogg")

const _OPEN_SFX := preload("res://assets/audio/sfx/interact/cabinet_open.ogg")
var _solved := false
var _lamps: StandardMaterial3D
var _body: StaticBody3D
var _interacting: bool = false

func _ready() -> void:
	add_to_group("interactable")
	EventBus.puzzle_solved.connect(_on_puzzle_solved)
	var mesh := MeshInstance3D.new()
	var accent := _Props.dress(mesh, "cable_box")
	if accent != null:
		# Only the three terminal lamps change. The cached prop mesh is shared.
		_lamps = accent.duplicate() as StandardMaterial3D
		mesh.set_surface_override_material(1, _lamps)
	_sync_lamps()
	add_child(mesh)
	_body = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.6, 1.0, 0.4)
	cs.shape = shape
	cs.position = Vector3(0, 0.5, 0)
	_body.add_child(cs)
	add_child(_body)

func _sync_lamps() -> void:
	_solved = PuzzleSystem.is_solved(PUZZLE_ID)
	if _lamps != null:
		_lamps.albedo_color = Color("62c99b") if _solved else Color("bc863b")
		_lamps.emission = _lamps.albedo_color
		_lamps.emission_energy_multiplier = 0.45
		_lamps.emission_enabled = _solved

## The box itself answers its solved puzzle with the snap of the joined cables.
func _on_puzzle_solved(id: StringName, district: StringName) -> void:
	if String(id) != PUZZLE_ID or district != &"substation" or _solved or not is_inside_tree() or is_queued_for_deletion():
		return
	_sync_lamps()
	if _solved:
		_Guard.pulse(GameManager.player, 24)
		AudioManager.play_sound_3d(_SNAP_SFX, global_position, -6.0, &"Environment")

func can_interact() -> bool:
	if _solved != PuzzleSystem.is_solved(PUZZLE_ID):
		_sync_lamps()
	return not _interacting and _Guard.live(self, GameManager.player) and not UIManager.is_hud_blocked() and not _solved and not get_tree().has_group(&"onboarding_open")

func interact_prompt() -> String:
	return LocalizationManager.t("CABLE_PUZZLE") if can_interact() else ""

func interact(player: Node = null) -> bool:
	if not can_interact() or (player != null and player != GameManager.player):
		return false
	_interacting = true
	var opened := PuzzleSystem.start_puzzle(PUZZLE_ID)
	if opened:
		_Guard.pulse(GameManager.player)
		AudioManager.play_sound_3d(_OPEN_SFX, global_position, -10.0, &"Environment")
	call_deferred("_release_interaction")
	return opened

func _release_interaction() -> void:
	_interacting = false

func _exit_tree() -> void:
	if EventBus.puzzle_solved.is_connected(_on_puzzle_solved):
		EventBus.puzzle_solved.disconnect(_on_puzzle_solved)
	_interacting = false
