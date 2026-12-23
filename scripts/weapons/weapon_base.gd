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

var current_ammo: int = 30:
	set(value):
		current_ammo = clampi(value, 0, maxi(0, max_ammo))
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
var _confirmed := false
var _impact := WowDirector.Impact.NONE
var _contact := Vector3.ZERO

func _ready() -> void:
	current_ammo = max_ammo
	if manager != null:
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

func can_fire() -> bool:
	return is_inside_tree() and not get_tree().paused and not GameManager.is_dead() and not _reloading and current_ammo > 0 and _fire_timer <= 0.0

func fire(from_pos: Vector3, direction: Vector3) -> bool:
	if not can_fire() or get_world_3d() == null or not from_pos.is_finite() or not direction.is_finite() or direction.is_zero_approx():
		return false

	_fire_timer = fire_rate * _fire_rate_multiplier()
	current_ammo -= 1
	ammo_changed.emit(current_ammo, max_ammo)
	_confirmed = false
	_impact = WowDirector.Impact.NONE
	direction = _apply_auto_aim(from_pos, direction)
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
		var world := get_tree().current_scene
		if world != null and is_instance_valid(_owner) and _owner == GameManager.player:
			var shake := world.get_node_or_null("ScreenShake")
			if shake != null and shake.has_method("blast"):
				shake.blast()

	# Sound
	if fire_sound:
		AudioManager.play_sound_3d(fire_sound, from_pos)
	if _owner != null and _owner.is_in_group("player"):
		EventBus.noise_emitted.emit(Vector2(_owner.global_position.x, _owner.global_position.z), NOISE_RADIUS)

	# Visual recoil
	if _owner and _owner.has_method("apply_recoil") and not bool(SettingsManager.get_setting("reduce_flash", false)):
		_owner.apply_recoil(recoil)

	if _confirmed and is_instance_valid(_owner) and _owner.has_method("confirm_weapon_hit"):
		_owner.confirm_weapon_hit(hit_pulse_ms)
		if _impact != WowDirector.Impact.NONE and _owner == GameManager.player:
			WowDirector.combat_impact(_impact, _contact)
	fired.emit()
	# A hit is a one-shot flash. Restore the normal aim state after firing.
	if EventBus.has_signal(&"crosshair_state_changed"):
		EventBus.crosshair_state_changed.emit(&"default")
	return true

## One ray from the camera: the first body it meets that can take damage is hurt (GDD §18 range 50 m).
func _hitscan(from_pos: Vector3, dir: Vector3, dmg: float, tip: Vector3) -> void:
	if not is_inside_tree() or get_world_3d() == null:
		return
	var query := PhysicsRayQueryParameters3D.create(from_pos, from_pos + dir * shot_range)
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
		var before := float(target.get("hp")) if visible_hit and "hp" in target else 0.0
		var monster := target as BaseMonster
		var head := false
		if before > 0.0 and monster != null:
			head = monster.receive_shot(dmg, from_pos, end)
		else:
			target.take_damage(dmg, from_pos, EnemyRosterData.DamageType.BULLET)
		var after := float(target.get("hp")) if before > 0.0 and is_instance_valid(target) else 0.0
		if not visible_hit or before <= after:
			return
		_confirmed = true
		var accent := WowDirector.Impact.NONE
		if after <= 0.0:
			accent = WowDirector.Impact.KILL
		elif head:
			accent = WowDirector.Impact.HEAD
		elif is_instance_valid(monster) and before - after >= monster.max_hp * BaseMonster.HEAVY_HIT:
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
	if _reloading or current_ammo >= max_ammo or not is_inside_tree() or get_tree().paused or GameManager.is_dead():
		return false
	if manager != null and int(manager.call("reserve")) <= 0:
		return false

	_reload_duration = reload_time * _reload_time_multiplier() * (TACTICAL_RELOAD if current_ammo > 0 else 1.0)
	if not is_finite(_reload_duration) or _reload_duration < 0.0:
		return false
	_reloading = true
	_reload_timer = _reload_duration

	if reload_sound:
		AudioManager.play_sound_3d(reload_sound, global_position)

	reloaded.emit()
	return true

## The cooldown and the reload tick with the physics step that polls the trigger, so the rate of fire no longer
## follows the frame rate (the pistol shot 3.00 / 3.16 / 3.50 times a second at 30 / 60 / 120 FPS).
func _physics_process(delta: float) -> void:
	if _bloom > 0.0:
		_bloom = move_toward(_bloom, 0.0, delta / bloom_recovery)
	if _case_delay > 0.0:
		_case_delay = maxf(0.0, _case_delay - delta)
		if _case_delay == 0.0 and is_visible_in_tree():
			_eject_case()
	if _fire_timer > 0.0:
		_fire_timer -= delta

	if _reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_reloading = false
			var need := max_ammo - current_ammo
			current_ammo += need if manager == null else int(manager.call("take_ammo", need))
			ammo_changed.emit(current_ammo, max_ammo)

func get_ammo_ratio() -> float:
	return float(current_ammo) / maxi(1, max_ammo)

func is_reloading() -> bool:
	return _reloading

func get_reload_progress() -> float:
	if not _reloading or _reload_duration <= 0.0:
		return 1.0
	return 1.0 - (_reload_timer / _reload_duration)

## Static audit 2026-09-08: damage_boost_1/2, crit_chance, fire_rate and
## reload_speed were purchasable (real skill-point cost, shown as unlocked
## in the UI) but nothing in the game ever read them - buying them did
## nothing. Wired at the point each stat is actually used; only applies to
## the player's own weapon (an enemy could theoretically hold a WeaponBase
## too, and skills are player-only).
## GDD.md:378 (C03): auto-aim accessibility toggle. Off by default (only
## the player fires through this shared path - enemies don't use
## WeaponBase). Biases toward the nearest living enemy within a narrow
## cone rather than a hard snap, so it reads as assistance, not an aimbot.
const _AUTO_AIM_CONE_DEG: float = 12.0
## Aim at the middle of the monster's collider, not at the feet its origin stands on.
const _AIM_FALLBACK_HEIGHT: float = 1.0
func _apply_auto_aim(from_pos: Vector3, direction: Vector3) -> Vector3:
	if _owner == null or not _owner.is_in_group("player"):
		return direction
	if not bool(SettingsManager.get_setting("auto_aim", false)):
		return direction
	var best: Node3D = null
	var best_dot: float = cos(deg_to_rad(_AUTO_AIM_CONE_DEG))
	for e in _owner.get_tree().get_nodes_in_group("enemies"):
		if not (e is Node3D) or not is_instance_valid(e):
			continue
		if "ai_state" in e and int(e.ai_state) == BaseMonster.State.DEAD:
			continue
		if e.has_method("is_perceptible") and not e.is_perceptible():
			continue  # the aim does not bend toward a monster the dark hides
		var to_e: Vector3 = _aim_point(e as Node3D) - from_pos
		if to_e.length() > shot_range or to_e.length() < 0.01:
			continue
		var dot := direction.normalized().dot(to_e.normalized())
		if dot > best_dot:
			best_dot = dot
			best = e
	if best == null:
		return direction
	return (_aim_point(best) - from_pos).normalized()

func _aim_point(monster: Node3D) -> Vector3:
	var body := monster.get_node_or_null("CollisionShape3D") as Node3D
	return body.global_position if body != null else monster.global_position + Vector3.UP * _AIM_FALLBACK_HEIGHT

func _effective_damage() -> float:
	if _owner == null or not _owner.is_in_group("player"):
		return damage
	var mult := 1.0
	mult += 0.1 * SkillTreeManager.get_skill_level(&"damage_boost_1")
	mult += 0.1 * SkillTreeManager.get_skill_level(&"damage_boost_2")
	var dmg := damage * mult * NewGamePlus.get_player_damage_multiplier()  # GDD 12.5: +10% per New Game+ level
	# Design decision (not in GDD): crit multiplier x2, since SKILL_TREES
	# only defines the per-level chance (5%/level, up to 15% at max).
	if randf() < 0.05 * SkillTreeManager.get_skill_level(&"crit_chance"):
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
