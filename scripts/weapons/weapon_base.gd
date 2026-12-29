extends Node3D
class_name WeaponBase

signal fired
signal reloaded
signal ammo_changed(current: int, max: int)

@export var weapon_name: StringName = &""
@export var damage: float = 25.0
@export var fire_rate: float = 0.15
@export var shot_range: float = 50.0
@export var max_ammo: int = 30
@export var reload_time: float = 2.0
@export var spread: float = 0.02
@export var recoil: float = 0.5
## Shots that leave the barrel per trigger pull (the shotgun's pellets), each doing `damage`.
@export var pellets: int = 1
## Holding the trigger keeps firing (the rifle).
@export var automatic: bool = false
@export var muzzle_flash_scene: PackedScene
@export var fire_sound: AudioStream
@export var reload_sound: AudioStream

## How far a shot is heard (EventBus.noise_emitted): monsters inside it come to investigate.
const NOISE_RADIUS: float = 22.0

var _magazine_id := ""
var _draw_left := 0.0
var _next_shot_tick := 0
var _draw_tick := 0
var _reload_tick := 0
var _base_interval := 0.0
var _base_reload := 0.0
var current_ammo: int = 30:
	get:
		return current_ammo if _magazine_id.is_empty() else ProgressTracker.magazine(_magazine_id)
	set(value):
		var rounds := clampi(value, 0, maxi(0, max_ammo))
		if _magazine_id.is_empty():
			current_ammo = rounds
		else:
			ProgressTracker.set_magazine(_magazine_id, rounds)
## WeaponManager: keeps the reserve every weapon draws from (GDD §18: universal ammo).
var manager: Node = null
var _fire_timer: float = 0.0
const _Pool := preload("res://scripts/effects/vfx_pool.gd")
const _Cases := preload("res://scripts/effects/shell_eject.gd")
const PUMP_EJECT_SEC := 0.245
var flash_sec := 0.055
var bloom_recovery := 0.2
var _bloom := 0.0
var _case_delay := 0.0
var muzzle_local := Vector3(0.0, 0.03, -0.33)
var _reloading: bool = false
var _reload_timer: float = 0.0
var _reload_duration: float = 0.0
var _owner: Node3D = null
var prop_impulse := 19.0
var hit_pulse_ms := 16
const HIT_TICK := preload("res://assets/audio/craft/sfx_ui_hover_tick.ogg")
const CRITICAL_TICK := preload("res://assets/audio/craft/sfx_ui_confirm_click.ogg")
var _confirmed := false
var _critical := false
var _pellet_crit := false
var _impact := WowDirector.Impact.NONE
var _contact := Vector3.ZERO

func _ready() -> void:
	current_ammo = max_ammo
	if manager != null:
		_magazine_id = String(weapon_name).to_lower()
		_base_interval = fire_rate
		_base_reload = reload_time
		visibility_changed.connect(_on_draw_changed)
		EventBus.district_entered.connect(_warm_effects, CONNECT_DEFERRED)
		EventBus.inventory_notice.connect(_on_notice)
		EventBus.settings_changed.connect(_on_effect_setting, CONNECT_DEFERRED)
		_warm_effects.call_deferred()
	ammo_changed.emit(current_ammo, max_ammo)

func _warm_effects(_district: StringName = &"") -> void:
	if is_inside_tree() and not is_queued_for_deletion():
		_Pool.warm(get_tree())
		_Cases.warm(get_tree())


func _on_effect_setting(key: String, value: Variant) -> void:
	if key == "effects" or (key in ["reduce_camera_motion", "reduce_ui_motion", "reduce_flash"] and not bool(value)):
		_warm_effects()


# The manager owns the rate-limited empty sound and consumes the trigger
# before fire(). Follow its notice so held fire cannot retrigger every tick.
func _on_notice(message: String) -> void:
	if current_ammo == 0 and visible and manager.get_current_weapon() == self and message == LocalizationManager.t("WEAPON_NO_AMMO"):
		manager._motion.dry_click()


## Keep the range property readable by the weapon comparison UI and older scenes.
func _get(property: StringName) -> Variant:
	if property == &"range":
		return shot_range
	return null

func _set(property: StringName, value: Variant) -> bool:
	if property != &"range":
		return false
	shot_range = float(value)
	return true

func set_shooter(shooter: Node3D) -> void:
	_owner = shooter

func _on_draw_changed() -> void:
	if visible and is_instance_valid(manager):
		_draw_left = 0.15 if _magazine_id == "pistol" else (0.22 if _magazine_id == "shotgun" else 0.18)
		_draw_tick = Engine.get_physics_frames() + ceili(_draw_left * Engine.physics_ticks_per_second)
		# Switching weapons cannot shorten the previous shot's recovery.
		_next_shot_tick = maxi(_next_shot_tick, int(manager.get_meta(&"next_shot_tick", 0)))
	else:
		_cancel_reload()


func _cancel_reload() -> void:
	_reloading = false
	_reload_timer = 0.0


func _usable() -> bool:
	if not is_inside_tree() or is_queued_for_deletion() or get_tree().paused or GameManager.is_dead() or GameManager.is_win():
		return false
	if _magazine_id.is_empty():
		return manager == null
	if fire_rate != _base_interval or reload_time != _base_reload:
		fire_rate = _base_interval
		reload_time = _base_reload
		IntegrityGuard.flag("ammo", "weapon timing changed")
		return false
	return GameManager.is_playing() and visible and is_instance_valid(manager) and manager.get_current_weapon() == self \
		and _draw_left <= 0.0 and Engine.get_physics_frames() >= _draw_tick \
		and is_instance_valid(_owner) and _owner.is_inside_tree() and not _owner.is_queued_for_deletion() \
		and (not "hp" in _owner or _owner.hp > 0.0)


func can_fire() -> bool:
	return _usable() and not _reloading and current_ammo > 0 and _fire_timer <= 0.0 and Engine.get_physics_frames() >= _next_shot_tick


func fire(from_pos: Vector3, direction: Vector3) -> bool:
	if not can_fire() or get_world_3d() == null or not from_pos.is_finite() or not direction.is_finite() or direction.is_zero_approx():
		return false

	var interval := fire_rate * _fire_rate_multiplier()
	if not is_finite(interval) or interval <= 0.0:
		return false
	_fire_timer = interval
	_next_shot_tick = Engine.get_physics_frames() + maxi(1, ceili(interval * Engine.physics_ticks_per_second))
	if manager != null:
		manager.set_meta(&"next_shot_tick", _next_shot_tick)
	current_ammo -= 1
	ammo_changed.emit(current_ammo, max_ammo)
	_confirmed = false
	_critical = false
	_impact = WowDirector.Impact.NONE
	direction = _apply_auto_aim(from_pos, direction.normalized())
	# Only the artwork starts at the visible tip. The existing camera query
	# owns every impact, pellet and impulse, including the miss direction.
	var tip := to_global(muzzle_local) if manager != null else from_pos + direction * 0.42
	for i in pellets:
		_hitscan(from_pos, _spread_direction(direction), _effective_damage(), tip)

	# Cosmetic bloom only. Keep every pellet's spread and RNG sequence intact.
	if not bool(SettingsManager.get_setting("reduce_flash", false)):
		var scene := muzzle_flash_scene if muzzle_flash_scene != null else _Pool.MUZZLE
		var flash := _Pool.spawn(scene, tip, get_tree(), direction) as VFXBurst
		if flash != null:
			flash.lifetime = flash_sec
			var material := flash.process_material as ParticleProcessMaterial
			material.spread = flash.spread_deg * (1.0 + 0.35 * smoothstep(0.0, 1.0, _bloom))
	_bloom = 1.0
	if pellets == 1:
		_eject_case()
	else:
		_case_delay = PUMP_EJECT_SEC
	if is_instance_valid(_owner) and _owner == GameManager.player:
		var shake := WowDirector._screen_shake()
		if shake != null:
			if pellets > 1 and shake.has_method("blast"):
				shake.blast()
			elif shake.has_method("add_trauma"):
				shake.add_trauma(0.08 if automatic else 0.13)
		if _owner.has_method("weapon_fired"):
			_owner.weapon_fired(22 if pellets > 1 else (9 if automatic else 13))

	# Sound
	if fire_sound:
		AudioManager.play_sound_3d(fire_sound, from_pos)
	if _owner != null and _owner.is_in_group("player"):
		AudioManager.duck_for_shot()
		AudioManager.echo_shot(fire_sound)
		EventBus.noise_emitted.emit(Vector2(_owner.global_position.x, _owner.global_position.z), NOISE_RADIUS)

	# Visual recoil
	if _owner and _owner.has_method("apply_recoil") and not bool(SettingsManager.get_setting("reduce_flash", false)):
		_owner.apply_recoil(recoil)

	if _confirmed and is_instance_valid(_owner) and _owner.has_method("confirm_weapon_hit"):
		_owner.confirm_weapon_hit(mini(32, hit_pulse_ms + 6) if _critical else hit_pulse_ms)
		if _owner == GameManager.player:
			# One quiet, centred transient over the target's positional reaction,
			# regardless of pellet count. Hidden contacts never reach this path.
			AudioManager.play_sfx(CRITICAL_TICK if _critical else HIT_TICK, -13.0 if _critical else -18.0, &"Combat")
			if _critical:
				EventBus.crosshair_state_changed.emit(&"critical")
			if _impact != WowDirector.Impact.NONE:
				WowDirector.combat_impact(_impact, _contact)
	fired.emit()
	# A hit is a one-shot flash. Restore the normal aim state after firing.
	if EventBus.has_signal(&"crosshair_state_changed"):
		EventBus.crosshair_state_changed.emit(&"default")
	return true

## One ray from the camera: the first body it meets that can take damage is hurt (GDD §18 range 50 m).
func _hitscan(from_pos: Vector3, dir: Vector3, dmg: float, tip: Vector3) -> void:
	if not from_pos.is_finite() or not dir.is_finite() or not is_finite(dmg) or dmg <= 0.0:
		return
	if not is_inside_tree() or get_world_3d() == null:
		return
	var query := PhysicsRayQueryParameters3D.create(from_pos, from_pos + dir * shot_range)
	query.hit_from_inside = true
	if _owner is CollisionObject3D:
		query.exclude = [(_owner as CollisionObject3D).get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		_Pool.trace(get_tree(), from_pos, tip, query.to, pellets > 1)
		return
	var target := hit["collider"] as Object
	var visible_hit := is_instance_valid(target) and (not target.has_method("is_perceptible") or bool(target.call("is_perceptible")))
	# A hidden creature must not truncate the ribbon and disclose its range.
	var end: Vector3 = hit["position"] if visible_hit else query.to
	if (end - tip).dot(dir) > 0.0:
		_Pool.trace(get_tree(), from_pos, tip, end, pellets > 1)
	if visible_hit and target is CollisionObject3D and not target.has_method("take_damage"):
		_Pool.contact(target, int(hit["shape"]), end, hit["normal"])
	if target is RigidBody3D and target.is_in_group(&"physics_props"):
		target.strike(dir.normalized() * prop_impulse / maxi(pellets, 1), hit["position"])
	elif target != null and target.has_method("take_damage"):
		if target.is_queued_for_deletion() or ("hp" in target and float(target.hp) <= 0.0):
			return
		var before := float(target.get("hp")) if visible_hit and "hp" in target else 0.0
		var monster := target as BaseMonster
		var weak_hit := false
		if before > 0.0 and monster != null:
			weak_hit = monster.receive_shot(dmg, from_pos, end) or monster.roster_entry.get("weak_spot", "") == "bullet"
		else:
			target.take_damage(dmg, from_pos, EnemyRosterData.DamageType.BULLET)
		var after := float(target.get("hp")) if before > 0.0 and is_instance_valid(target) else 0.0
		if not visible_hit or before <= after:
			return
		_confirmed = true
		_critical = _critical or weak_hit or _pellet_crit
		var accent := WowDirector.Impact.NONE
		if after <= 0.0:
			accent = WowDirector.Impact.KILL
		elif weak_hit or _pellet_crit:
			accent = WowDirector.Impact.HEAD
		elif is_instance_valid(monster) and monster._stagger_frame == Engine.get_physics_frames():
			accent = WowDirector.Impact.STAGGER
		if accent > _impact:
			_impact = accent
			_contact = end

## A random direction inside a cone of half-angle `spread` (radians) around `dir`.
func _spread_direction(dir: Vector3) -> Vector3:
	if spread <= 0.0:
		return dir
	var up := Vector3.UP if absf(dir.normalized().y) < 0.99 else Vector3.FORWARD
	var aim := Basis.looking_at(dir, up)
	return (aim * Vector3(tan(randf_range(-spread, spread)), tan(randf_range(-spread, spread)), -1.0)).normalized()

func _eject_case() -> void:
	var profile := &"shotgun" if pellets > 1 else (&"rifle" if automatic else &"pistol")
	_Cases.eject(get_tree(), to_global(Vector3(0.04, 0.03, -0.19)), -global_basis.z, profile)


func cancel_case() -> void:
	_bloom = 0.0
	_case_delay = 0.0


func _exit_tree() -> void:
	_cancel_reload()
	if is_instance_valid(EventBus):
		if EventBus.district_entered.is_connected(_warm_effects):
			EventBus.district_entered.disconnect(_warm_effects)
		if EventBus.settings_changed.is_connected(_on_effect_setting):
			EventBus.settings_changed.disconnect(_on_effect_setting)
		if EventBus.inventory_notice.is_connected(_on_notice):
			EventBus.inventory_notice.disconnect(_on_notice)
	cancel_case()


## A reload with rounds still in the magazine (the round in the chamber stays) takes this share of the time of a reload from empty.
const TACTICAL_RELOAD: float = 0.8

func try_reload() -> bool:
	if _reloading or current_ammo >= max_ammo or not _usable():
		return false
	if manager != null and int(manager.call("reserve")) <= 0:
		return false

	_reload_duration = reload_time * _reload_time_multiplier() * (TACTICAL_RELOAD if current_ammo > 0 else 1.0)
	if not is_finite(_reload_duration) or _reload_duration <= 0.0:
		return false
	_reloading = true
	_reload_timer = _reload_duration
	_reload_tick = Engine.get_physics_frames() + ceili(_reload_duration * Engine.physics_ticks_per_second)

	if reload_sound:
		AudioManager.play_sound_3d(reload_sound, global_position)

	reloaded.emit()
	return true

## The cooldown and the reload tick with the physics step that polls the trigger, so the rate of fire no longer
## follows the frame rate (the pistol shot 3.00 / 3.16 / 3.50 times a second at 30 / 60 / 120 FPS).
func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or get_tree().paused:
		return
	delta = minf(delta, 0.05)
	_draw_left = maxf(0.0, _draw_left - delta)
	if _reloading and not _usable():
		_cancel_reload()
	if _bloom > 0.0:
		_bloom = move_toward(_bloom, 0.0, delta / bloom_recovery)
	if _case_delay > 0.0:
		_case_delay = maxf(0.0, _case_delay - delta)
		if _case_delay == 0.0 and is_visible_in_tree():
			_eject_case()
	if _fire_timer > 0.0:
		_fire_timer -= delta

	if _reloading:
		_reload_timer = maxf(0.0, _reload_timer - delta)
		if _reload_timer <= 0.0 and Engine.get_physics_frames() >= _reload_tick:
			_reloading = false
			var need := max_ammo - current_ammo
			var rounds := need if manager == null else int(manager.call("take_ammo", need))
			current_ammo += rounds
			if rounds > 0 and is_visible_in_tree() and is_instance_valid(_owner) and _owner.has_method("weapon_reloaded"):
				_owner.weapon_reloaded()
			ammo_changed.emit(current_ammo, max_ammo)

func get_ammo_ratio() -> float:
	return float(current_ammo) / maxi(1, max_ammo)

func is_reloading() -> bool:
	return _reloading

func get_reload_progress() -> float:
	if not _reloading or _reload_duration <= 0.0:
		return 1.0
	return 1.0 - (_reload_timer / _reload_duration)

## Filter by cone and range before doing the rendered-light and line-of-sight
## work in is_perceptible(). Neither friction nor shot bias tracks a hidden foe.
const _AUTO_AIM_CONE_DEG := 12.0
const _AIM_FALLBACK_HEIGHT := 1.0

func _assist_level() -> int:
	if not is_instance_valid(_owner) or not _owner.is_inside_tree() or not _owner.is_in_group("player"):
		return 0
	if not bool(SettingsManager.get_setting("auto_aim", false)):
		return 0
	return clampi(int(SettingsManager.get_setting("aim_assist", 2)), 0, 2)


func _assist_direction(from_pos: Vector3, forward: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var best_dot := cos(deg_to_rad(_AUTO_AIM_CONE_DEG))
	for e in _owner.get_tree().get_nodes_in_group("enemies"):
		if not e is Node3D or e.is_queued_for_deletion() or not e.is_visible_in_tree():
			continue
		if "ai_state" in e and int(e.ai_state) == BaseMonster.State.DEAD:
			continue
		var to_e := _aim_point(e) - from_pos
		var distance_sq := to_e.length_squared()
		if distance_sq > shot_range * shot_range or distance_sq < 0.0001:
			continue
		var toward := to_e.normalized()
		var alignment := forward.dot(toward)
		if alignment <= best_dot or (e.has_method("is_perceptible") and not e.is_perceptible()):
			continue
		best = toward
		best_dot = alignment
	return best


func touch_look_scale(from_pos: Vector3, forward: Vector3) -> float:
	var level := _assist_level()
	if level == 0:
		return 1.0
	var toward := _assist_direction(from_pos, forward)
	if toward.is_zero_approx():
		return 1.0
	var friction := 0.16 if level == 1 else 0.30
	return 1.0 - friction * (1.0 - smoothstep(1.0, 8.0, rad_to_deg(forward.angle_to(toward))))


func _apply_auto_aim(from_pos: Vector3, direction: Vector3) -> Vector3:
	var level := _assist_level()
	if level == 0:
		return direction
	var forward := direction.normalized()
	var toward := _assist_direction(from_pos, forward)
	if toward.is_zero_approx():
		return direction
	# Preserve fine aim near centre. Fade out at the cone boundary to avoid a snap.
	var angle := rad_to_deg(forward.angle_to(toward))
	var pull := (0.20 if level == 1 else 0.38) * smoothstep(0.6, 2.5, angle)
	pull *= 1.0 - smoothstep(6.0, _AUTO_AIM_CONE_DEG, angle)
	return forward.slerp(toward, pull).normalized()


func _aim_point(monster: Node3D) -> Vector3:
	var body := monster.get_node_or_null("CollisionShape3D") as Node3D
	return body.global_position if body != null else monster.global_position + Vector3.UP * _AIM_FALLBACK_HEIGHT

func _effective_damage() -> float:
	_pellet_crit = false
	if _owner == null or not _owner.is_in_group("player"):
		return damage
	var mult := 1.0
	mult += 0.1 * SkillTreeManager.get_skill_level(&"damage_boost_1")
	mult += 0.1 * SkillTreeManager.get_skill_level(&"damage_boost_2")
	var dmg := damage * mult * NewGamePlus.get_player_damage_multiplier()  # GDD 12.5: +10% per New Game+ level
	# Design decision (not in GDD): crit multiplier x2, since SKILL_TREES
	# only defines the per-level chance (5%/level, up to 15% at max).
	var chance := 0.05 * SkillTreeManager.get_skill_level(&"crit_chance")
	if MetaLoop.worn("camera_lens") and _owner.has_method("is_beam_focused") and _owner.is_beam_focused():
		chance += MetaLoop.LENS_CRIT
	if randf() < chance:
		_pellet_crit = true
		dmg *= 2.0
	return dmg

func _fire_rate_multiplier() -> float:
	if _owner == null or not _owner.is_in_group("player"):
		return 1.0
	return 1.0 - 0.15 * SkillTreeManager.get_skill_level(&"fire_rate")

func _reload_time_multiplier() -> float:
	if _owner == null or not _owner.is_in_group("player"):
		return 1.0
	return 1.0 - 0.25 * SkillTreeManager.get_skill_level(&"reload_speed")
