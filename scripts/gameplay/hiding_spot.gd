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
var _entered_at := 0
var _scan_left := 0.0
var _close := false
var _breath: AudioStreamPlayer
var _exhale_left := 0.0
var _arrival := Vector3.ZERO

func _ready() -> void:
	set_physics_process(false)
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
	_arrival = player.global_position
	_entered_at = Time.get_ticks_msec()
	_scan_left = 0.0
	_close = false
	set_physics_process(true)
	InputService.interact_requested.connect(_quick_exit)
	EventBus.player_died.connect(_release)
	player.tree_exiting.connect(_release, CONNECT_ONE_SHOT)
	EventBus.game_state_changed.connect(_on_state_changed)
	# The player stands inside the spot's own collider while hidden: let it through.
	var body := get_node_or_null("Body") as CollisionObject3D
	if body != null and player is PhysicsBody3D:
		(player as PhysicsBody3D).add_collision_exception_with(body)
	# The player moves to the shelter centre immediately after enter().
	player.reset_physics_interpolation.call_deferred()
	_creak(_OPEN_SFX)
	_Guard.pulse(player)
	return true

func _quick_exit() -> void:
	# Interactor discards a second tap for 180 ms. Accept a distinct edge
	# in that window only for the occupied cover, never a duplicate touch.
	var elapsed := Time.get_ticks_msec() - _entered_at
	if elapsed < 75 or elapsed >= Interactor.INTERACT_DEBOUNCE_MSEC:
		return
	if _occupied and is_instance_valid(_occupant) and not UIManager.is_hud_blocked():
		interact(_occupant)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_occupant) or _occupant.get("_hiding_spot") != self:
		_release()
		return
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = 0.15
		var near := _threat_near()
		if near and not _close:
			_exhale()
		_close = near
	if _exhale_left > 0.0:
		_exhale_left = maxf(0.0, _exhale_left - delta)
		if _exhale_left <= 0.0 or AudioManager._low_hp or AudioManager.is_suspended():
			_silence()
		else:
			var gain := smoothstep(0.0, 0.66, _exhale_left) * smoothstep(0.0, 0.18, 1.95 - _exhale_left)
			_breath.volume_db = -17.0 + linear_to_db(maxf(0.001, gain))


func _threat_near() -> bool:
	# A wider release radius prevents another gasp at every patrol turn.
	var radius := 5.5 if _close else 3.8
	for mob in get_tree().get_nodes_in_group(&"monsters"):
		if not mob is BaseMonster or mob.is_queued_for_deletion() or not mob.is_visible_in_tree():
			continue
		if mob.ai_state != BaseMonster.State.DEAD and mob.global_position.distance_squared_to(global_position) <= radius * radius:
			return true
	return false


func _exhale() -> void:
	if _exhale_left > 0.0 or AudioManager._low_hp or not AudioManager.has_voice_room():
		return
	if not is_instance_valid(_breath):
		_breath = AudioStreamPlayer.new()
		_breath.bus = &"Combat"
		_breath.stream = AudioManager.BREATH_SFX
		add_child(_breath)
	_exhale_left = 1.95
	_breath.volume_db = -60.0
	_breath.play()


func _silence() -> void:
	_exhale_left = 0.0
	if is_instance_valid(_breath):
		_breath.stop()


func _creak(stream: AudioStream) -> void:
	if spot_type in _CREAKING:
		AudioManager.play_sound_3d(stream, global_position, -6.0, &"Environment")

func exit(step_out: bool = true) -> void:
	var player := _occupant
	_occupied = false
	_occupant = null
	set_physics_process(false)
	_silence()
	if InputService.interact_requested.is_connected(_quick_exit):
		InputService.interact_requested.disconnect(_quick_exit)
	if EventBus.player_died.is_connected(_release):
		EventBus.player_died.disconnect(_release)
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
	player.global_position = _step_out(player)
	player.reset_physics_interpolation()
	if player is CharacterBody3D:
		player.velocity = Vector3.ZERO


func _step_out(player: Node3D) -> Vector3:
	if not player is CharacterBody3D:
		return _arrival
	var space := get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.33
	capsule.height = 1.60
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.exclude = [player.get_rid()]
	query.collision_mask = 1
	var ray := PhysicsRayQueryParameters3D.create(global_position, _arrival, 1, query.exclude)
	var half: Vector3 = TYPE_SIZES.get(spot_type, TYPE_SIZES["locker"]) * 0.5
	var forward := Vector3(exit_dir.x, 0.0, exit_dir.z).normalized()
	if forward.is_zero_approx():
		forward = Vector3.BACK
	# Try the street, then the shoulders. A blocked doorway must not
	# place the capsule in a wall, on a car roof, or above a shaft.
	for angle: float in [0.0, 0.48, -0.48, PI * 0.5, -PI * 0.5]:
		var dir := forward.rotated(Vector3.UP, angle)
		var extent := (global_basis.inverse() * dir).abs().dot(half)
		var at := global_position + dir * (extent + 0.82)
		ray.from = at + Vector3.UP * 1.25
		ray.to = at - Vector3.UP * 0.6
		var floor_hit := space.intersect_ray(ray)
		if floor_hit.is_empty() or floor_hit.collider.is_in_group(&"well_enemy_cap"):
			continue
		if floor_hit.normal.y < 0.75 or floor_hit.position.y > global_position.y + 0.35:
			continue
		at.y = floor_hit.position.y + 0.84
		query.transform = Transform3D(Basis.IDENTITY, at)
		if space.intersect_shape(query, 1).is_empty():
			return at
	# The entry was already reachable. Do not throw the player through
	# the far side of the structure just to manufacture an exit.
	return _arrival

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
	# Removing and remounting an occupied prop must not put a solid box
	# around the actor. Never undo a teleport to a different location.
	if is_instance_valid(_occupant) and _occupant.is_inside_tree() and _occupant.get("_hiding_spot") == self:
		var offset := _occupant.global_position - global_position
		if Vector2(offset.x, offset.z).length_squared() < 0.01 and _arrival.is_finite():
			_occupant.global_position = _arrival
			_occupant.reset_physics_interpolation()
	_release()
	_last_interaction = -1

func interact_prompt() -> String:
	if _occupied:
		return LocalizationManager.t("PROMPT_LEAVE_HIDE")
	return LocalizationManager.t("PROMPT_HIDE")
