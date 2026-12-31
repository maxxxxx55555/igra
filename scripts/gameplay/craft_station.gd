extends Node3D
## S8 workbench in the world (GDD §9): interact opens the workbench screen (ui/workbench.gd), where every
## recipe lives (crafting/workbench_logic.gd). The portable workbench, an ability crafted from its blueprint,
## opens the same screen anywhere with the "workbench" key (player_3d.gd).

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
const SIZE := Vector3(1.4, 1.0, 0.8)
const _Props := preload("res://scripts/art/prop_meshes.gd")
const _OPEN_SFX := preload("res://assets/audio/sfx/interact/workbench_open.ogg")

func _ready() -> void:
	add_to_group("interactable")
	var mesh := MeshInstance3D.new()
	_Props.dress(mesh, "workbench")
	add_child(mesh)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = SIZE
	shape.shape = box_shape
	shape.position = Vector3(0.0, SIZE.y * 0.5, 0.0)
	body.add_child(shape)
	add_child(body)

func can_interact() -> bool:
	if not is_inside_tree() or is_queued_for_deletion() or get_tree().paused:
		return false
	var player := GameManager.player
	# A standalone scene can advertise its capability before a world exists.
	# This never grants permission to open the screen.
	if player == null and get_parent_node_3d() == null:
		return GameManager.is_menu()
	return _can_open(player)

func _can_open(player: Node) -> bool:
	return _Guard.live(self, player) and not UIManager.is_hud_blocked()

func interact(player: Node) -> bool:
	if not _can_open(player):
		return false
	_Guard.pulse(player)
	AudioManager.play_sound_3d(_OPEN_SFX, global_position, -6.0, &"Environment")
	UIManager.open(&"workbench")
	return true

func interact_prompt() -> String:
	return LocalizationManager.t("PROMPT_WORKBENCH")
