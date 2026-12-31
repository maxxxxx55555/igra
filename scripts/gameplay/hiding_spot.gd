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
var _watch: Array[BaseMonster] = []
var _exit_at := Vector3.INF
var _exit_blocked := false
var _egress_actor: CharacterBody3D
var _egress_time_left: float = 0.0
var _egress_locked: bool = false
var _home := &""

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
	_clear_egress()
	_occupied = true
	_exit_blocked = false
	_home = StringName(DistrictManager.current_district)
	for mob in get_tree().get_nodes_in_group(&"monsters"):
		_watch_mob(mob)
	EventBus.enemy_spawned.connect(_watch_mob)
	EventBus.district_entered.connect(_on_district)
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
	if not _occupied:
		# P1-A3-07: Retain shell-only collision exception & movement lock until egress tween finishes
		# and the standing capsule clears the shelter (safety deadline prevents stale lock).
		if not is_instance_valid(_egress_actor) or not _egress_actor.is_inside_tree():
			_clear_egress()
			return
		_egress_time_left -= delta
		if (_egress_time_left <= 0.0 and _outside_shell(_egress_actor)) or (_egress_locked and _egress_time_left <= -0.25):
			_clear_egress()
		elif not _egress_locked and _outside_shell(_egress_actor):
			_clear_egress()
		return
	if GameManager.is_paused() or get_tree().paused:
		return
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
	for mob in _watch:
		if mob.is_queued_for_deletion() or not mob.is_visible_in_tree():
			continue
		if mob.ai_state != BaseMonster.State.DEAD and mob.global_position.distance_squared_to(global_position) <= radius * radius:
			return true
	return false


func _watch_mob(mob: Node3D) -> void:
	if mob is BaseMonster and not _watch.has(mob):
		_watch.append(mob)
		mob.tree_exiting.connect(_unwatch_mob.bind(mob), CONNECT_ONE_SHOT)


func _unwatch_mob(mob: BaseMonster) -> void:
	_watch.erase(mob)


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
	var destination := _exit_at
	_exit_at = Vector3.INF
	var centered := false
	if is_instance_valid(player) and player.is_inside_tree() and is_inside_tree():
		var offset := player.global_position - global_position
		centered = Vector2(offset.x, offset.z).length_squared() < 0.01
		# Never undo a teleport already applied by a district swap or respawn.
		if not destination.is_finite() and (step_out or centered):
			destination = _step_out(player)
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
	if EventBus.enemy_spawned.is_connected(_watch_mob):
		EventBus.enemy_spawned.disconnect(_watch_mob)
	if EventBus.district_entered.is_connected(_on_district):
		EventBus.district_entered.disconnect(_on_district)
	for mob in _watch:
		var callback := _unwatch_mob.bind(mob)
		if mob.tree_exiting.is_connected(callback):
			mob.tree_exiting.disconnect(callback)
	_watch.clear()
	if not is_instance_valid(player):
		return
	if player.tree_exiting.is_connected(_release):
		player.tree_exiting.disconnect(_release)
	var tweening_out := false
	if destination.is_finite() and (step_out or centered):
		var quiet_exit := bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false))
		if quiet_exit or not step_out or not player.is_physics_processing() or not is_inside_tree():
			player.global_position = destination
			player.reset_physics_interpolation()
		else:
			# P1-A3-07: Smooth 0.20s collision-checked egress; retain shell exception & lock until cleared.
			if player.has_method("_cancel_hide_tween"):
				player.call("_cancel_hide_tween")
			var tw := player.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tw.tween_property(player, "global_position", destination, 0.20).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.finished.connect(func() -> void:
				if is_instance_valid(_egress_actor) and _egress_actor == player and _outside_shell(_egress_actor):
					_clear_egress(), CONNECT_ONE_SHOT)
			if "_hide_tween" in player:
				player.set("_hide_tween", tw)
			tweening_out = true
		if player is CharacterBody3D:
			player.velocity = Vector3.ZERO
	if (tweening_out or (centered and not destination.is_finite())) and player is CharacterBody3D:
		_egress_actor = player
		_egress_locked = tweening_out
		_egress_time_left = 0.20 if tweening_out else 0.0
		if tweening_out and "can_move" in player:
			player.set("can_move", false)
		set_physics_process(true)
	else:
		_remove_exception(player)
	if step_out and _Guard.live(self, player):
		_creak(_CLOSE_SFX)
		_Guard.pulse(player)


func _remove_exception(player: Node3D) -> void:
	var body := get_node_or_null(^"Body") as CollisionObject3D
	if body != null and player is PhysicsBody3D:
		player.remove_collision_exception_with(body)


func _clear_egress() -> void:
	var restore := _egress_locked
	var actor := _egress_actor
	_egress_actor = null
	_egress_locked = false
	_egress_time_left = 0.0
	if is_instance_valid(actor):
		_remove_exception(actor)
		if restore and actor.get("_in_hiding") != true and "can_move" in actor and actor.get("gameplay_active") == true:
			actor.set("can_move", true)
	if not _occupied:
		set_physics_process(false)


func _outside_shell(actor: CharacterBody3D) -> bool:
	var local := to_local(actor.global_position).abs()
	var half: Vector3 = TYPE_SIZES.get(spot_type, TYPE_SIZES["locker"]) * 0.5
	var cs := actor.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	var radius := (cs.shape as CapsuleShape3D).radius if cs != null and cs.shape is CapsuleShape3D else 0.4
	return local.x > half.x + radius + actor.safe_margin or local.z > half.z + radius + actor.safe_margin


func _step_out(player: Node3D) -> Vector3:
	var cs := player.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	if not player is CharacterBody3D or cs == null or not cs.is_inside_tree() or not cs.shape is CapsuleShape3D:
		return Vector3.INF
	var my_body := get_node_or_null(^"Body") as CollisionObject3D
	var without_player: Array[RID] = [player.get_rid()]
	var through_shell: Array[RID] = [player.get_rid()]
	if my_body != null:
		through_shell.append(my_body.get_rid())
	var capsule := cs.shape as CapsuleShape3D
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.margin = 0.015
	query.collision_mask = player.collision_mask
	var ray := PhysicsRayQueryParameters3D.create(global_position, _arrival, query.collision_mask, without_player)
	var half: Vector3 = TYPE_SIZES.get(spot_type, TYPE_SIZES["locker"]) * 0.5
	var forward := Vector3(exit_dir.x, 0.0, exit_dir.z).normalized()
	if forward.is_zero_approx():
		forward = Vector3.BACK
	var space := get_world_3d().direct_space_state
	var pose := cs.global_transform
	var offset := cs.global_position - player.global_position
	# Endpoints AND the swept capsule must be clear, including the original
	# approach: a chaser or moving prop can take its place after entry.
	for index in 13:
		var at := _arrival
		if index != 3:
			var spoke := index if index < 3 else index - 1
			var sign_x := 1.0 if spoke % 2 != 0 else -1.0
			var angle := ceilf(spoke * 0.5) * TAU / 12.0 * sign_x
			var dir := forward.rotated(Vector3.UP, angle)
			var extent := (global_basis.inverse() * dir).abs().dot(half)
			at = global_position + dir * (extent + 0.82)
		if not at.is_finite():
			continue
		ray.from = Vector3(at.x, global_position.y + 1.25, at.z)
		ray.to = Vector3(at.x, global_position.y - 0.6, at.z)
		var floor_hit := space.intersect_ray(ray)
		if floor_hit.is_empty() or floor_hit.collider == my_body or floor_hit.collider.is_in_group(&"well_enemy_cap"):
			continue
		if floor_hit.normal.y < 0.75 or floor_hit.position.y > global_position.y + 0.35:
			continue
		at.y = floor_hit.position.y + capsule.height * 0.5 + player.safe_margin - offset.y
		query.exclude = without_player
		query.motion = Vector3.ZERO
		pose.origin = at + offset
		query.transform = pose
		if not space.intersect_shape(query, 1).is_empty():
			continue
		query.exclude = through_shell
		pose.origin = Vector3(global_position.x, at.y, global_position.z) + offset
		query.transform = pose
		if not space.intersect_shape(query, 1).is_empty():
			continue
		query.motion = at + offset - pose.origin
		if space.cast_motion(query)[0] >= 0.9999:
			return at
	return Vector3.INF


# If an obstruction permanently sealed every nearby route, a second deliberate
# exit press can recover at the district arrival. Test the real capsule and
# floor here too. Never use an unchecked saved coordinate or a shaft cover.
func _recovery_step(actor: CharacterBody3D) -> Vector3:
	var cs := actor.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	if cs == null or not cs.shape is CapsuleShape3D:
		return Vector3.INF
	var spawn := preload("res://scripts/world/world_runtime.gd").PLAYER_SPAWN_POS
	var district := get_parent_node_3d()
	while district != null and not district.has_node(^"StreetBuilder"):
		district = district.get_parent_node_3d()
	if district != null:
		var marker := district.get_node_or_null(^"PlayerSpawn") as Node3D
		spawn = marker.global_position if marker != null else district.to_global(spawn)
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = cs.shape
	query.collision_mask = actor.collision_mask
	query.margin = 0.015
	query.exclude = [actor.get_rid()]
	var ray := PhysicsRayQueryParameters3D.create(spawn, spawn, query.collision_mask, query.exclude)
	var capsule := cs.shape as CapsuleShape3D
	var offset := cs.global_position - actor.global_position
	for index in 5:
		var at := spawn
		if index > 0:
			at += Vector3.BACK.rotated(Vector3.UP, PI * 0.5 * (index - 1)) * 1.4
		ray.from = at + Vector3.UP * 0.2
		ray.to = at - Vector3.UP * 1.8
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or hit.normal.y < 0.75 or hit.collider.is_in_group(&"well_enemy_cap"):
			continue
		if hit.position.y > spawn.y - capsule.height * 0.5 + 0.20:
			continue
		at.y = hit.position.y + capsule.height * 0.5 + actor.safe_margin - offset.y
		query.transform = Transform3D(cs.global_basis, at + offset)
		if space.intersect_shape(query, 1).is_empty():
			return at
	return Vector3.INF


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

func interact(player: Node) -> bool:
	if not can_interact() or player != GameManager.player or not player.has_method("toggle_hiding"):
		return false
	if _last_interaction == Engine.get_process_frames():
		return false
	_last_interaction = Engine.get_process_frames()
	if _occupied:
		_exit_at = _step_out(_occupant)
		if not _exit_at.is_finite() and _exit_blocked and _occupant is CharacterBody3D:
			_exit_at = _recovery_step(_occupant)
		if not _exit_at.is_finite():
			_exit_blocked = true
			_Guard.pulse(_occupant)
			return false
	var was_hiding := bool(player.get("_in_hiding"))
	player.call("toggle_hiding", self)
	return bool(player.get("_in_hiding")) != was_hiding

func _on_district(id: StringName) -> void:
	if id != _home:
		_release()


func _on_state_changed(_state: int) -> void:
	if GameManager.is_paused():
		_silence()
	if not GameManager.is_playing() and not GameManager.is_paused():
		_release()

func _release() -> void:
	if is_instance_valid(_occupant) and _occupant.get("_hiding_spot") == self and _occupant.has_method("_exit_hiding"):
		_occupant.call("_exit_hiding", false)
	if _occupied:
		exit(false)

func _exit_tree() -> void:
	_release()
	_clear_egress()
	_last_interaction = -1

func interact_prompt() -> String:
	if _occupied:
		return LocalizationManager.t("PROMPT_LEAVE_HIDE")
	return LocalizationManager.t("PROMPT_HIDE")
