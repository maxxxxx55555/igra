extends Node3D
class_name HidingSpot

## S2.3 hiding spot: locker / dumpster / car / crate / bush / dark corner (GDD §7). Player enters with
## interact, monsters lose track while occupied. Builds its own mesh + body when the
## scene has no children (DistrictLoot spawns bare nodes).

@export var spot_type: String = "locker"
@export var capacity: int = 1
## Monsters within this radius can still spot the player entering.
@export var enter_radius: float = 2.0
## Where the player steps out: the unit direction from the spot toward the street.
@export var exit_dir: Vector3 = Vector3(0.0, 0.0, 1.0)

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
const _Meshes := preload("res://scripts/art/hiding_meshes.gd")
const _OPEN_SFX := preload("res://assets/audio/sfx/interact/cabinet_open.ogg")
const _CLOSE_SFX := preload("res://assets/audio/sfx/interact/cabinet_close.ogg")
## The shells with a lid or a door creak; a bush or a dark corner takes the player in silently.
const _CREAKING: Array[String] = ["locker", "dumpster", "car", "crate"]

const TYPE_SIZES := {
	"locker":   Vector3(0.9, 2.0, 0.7),
	"dumpster": Vector3(1.8, 1.2, 1.0),
	"car":      Vector3(4.2, 1.4, 2.0),
	"crate":    Vector3(1.2, 1.2, 1.2),
	"bush":     Vector3(1.6, 1.1, 1.0),
	"dark_corner": Vector3(1.6, 2.2, 0.5),
}
const TYPE_COLORS := {
	"locker":   Color(0.22, 0.26, 0.30),
	"dumpster": Color(0.18, 0.28, 0.22),
	"car":      Color(0.24, 0.22, 0.26),
	"crate":    Color(0.30, 0.24, 0.16),
	"bush":     Color(0.09, 0.16, 0.12),
	"dark_corner": Color(0.043, 0.059, 0.078),
}

var _last_interaction: int = -1
var _occupied: bool = false
var _occupant: Node3D = null

func _ready() -> void:
	add_to_group("hiding_spot")
	add_to_group("interactable")
	if get_child_count() == 0:
		_build_visual()

## Procedural body so spots are visible and block movement without art assets: a mesh of parts (hiding_meshes.gd) over the box that is the collider.
func _build_visual() -> void:
	var kind: String = spot_type if TYPE_SIZES.has(spot_type) else "locker"
	var size: Vector3 = TYPE_SIZES[kind]

	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	var mesh: ArrayMesh = _Meshes.mesh_for(kind)
	mi.mesh = mesh
	if int(SettingsManager.get_setting("graphics_tier", 2)) <= 2:
		mi.visibility_range_end = 21.0
		mi.visibility_range_end_margin = 1.5
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var materials: Array[Material] = _Meshes.materials_for(kind, TYPE_COLORS[kind])
	for s in mesh.get_surface_count():
		mi.set_surface_override_material(s, materials[s])
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = "Body"
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = Vector3(0, size.y * 0.5, 0)
	body.add_child(cs)
	add_child(body)

func can_enter() -> bool:
	return not _occupied and _Guard.live(self, GameManager.player)

func enter(player: Node3D) -> bool:
	if not can_enter() or player != GameManager.player or player.get("_in_hiding") == true:
		return false
	_occupied = true
	_occupant = player
	player.tree_exiting.connect(_release, CONNECT_ONE_SHOT)
	EventBus.game_state_changed.connect(_on_state_changed)
	# The player stands inside the spot's own collider while hidden: let it through.
	var body := get_node_or_null("Body") as CollisionObject3D
	if body != null and player is PhysicsBody3D:
		(player as PhysicsBody3D).add_collision_exception_with(body)
	_creak(_OPEN_SFX)
	_Guard.pulse(player)
	return true

func _creak(stream: AudioStream) -> void:
	if spot_type in _CREAKING:
		AudioManager.play_sound_3d(stream, global_position, -6.0, &"Environment")

func exit(step_out: bool = true) -> void:
	var player := _occupant
	_occupied = false
	_occupant = null
	if EventBus.game_state_changed.is_connected(_on_state_changed):
		EventBus.game_state_changed.disconnect(_on_state_changed)
	if not is_instance_valid(player):
		return
	if player.tree_exiting.is_connected(_release):
		player.tree_exiting.disconnect(_release)
	var body := get_node_or_null("Body") as CollisionObject3D
	if body != null and player is PhysicsBody3D:
		(player as PhysicsBody3D).remove_collision_exception_with(body)
	if not step_out or not _Guard.live(self, player):
		return
	_creak(_CLOSE_SFX)
	_Guard.pulse(player)
	var half_depth: float = (TYPE_SIZES.get(spot_type, TYPE_SIZES["locker"]) as Vector3).z * 0.5
	var out := global_position + exit_dir.normalized() * (half_depth + 0.9)
	player.global_position = Vector3(out.x, player.global_position.y, out.z)

func is_occupied() -> bool:
	return _occupied

## Укрытие всегда принимает нажатие: занятое собой — чтобы выйти.
## Без этого Interactor скрывал подсказку, как только игрок залезал внутрь,
## и выбраться можно было только через старую ветку опроса клавиши.
func can_interact() -> bool:
	var actor := GameManager.player
	if not _Guard.live(self, actor):
		return false
	return _occupant == actor if _occupied else actor.get("_in_hiding") != true

func interact(player: Node) -> void:
	if not can_interact() or player != GameManager.player or not player.has_method("toggle_hiding"):
		return
	if _last_interaction == Engine.get_process_frames():
		return
	_last_interaction = Engine.get_process_frames()
	player.call("toggle_hiding", self)

func _on_state_changed(_state: int) -> void:
	if not GameManager.is_playing() and not GameManager.is_paused():
		_release()

func _release() -> void:
	if is_instance_valid(_occupant) and _occupant.get("_hiding_spot") == self and _occupant.has_method("_exit_hiding"):
		_occupant.call("_exit_hiding", false)
	if _occupied:
		exit(false)

func _exit_tree() -> void:
	_release()
	_last_interaction = -1

func interact_prompt() -> String:
	if _occupied:
		return LocalizationManager.t("PROMPT_LEAVE_HIDE")
	return LocalizationManager.t("PROMPT_HIDE")
