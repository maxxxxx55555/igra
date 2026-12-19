class_name StatusEffects
extends Node

## P7-data2 · минимальный движок статусов. Держит на мобе active-эффекты:
## dot (BLEED/BURN/POISON), SLOW (множитель скорости), STUN (стоп действий), FEAR (отступление).
## Канон: docs/GDD.md §6 (SS. inflicts). После окончания эффекта — 2 s иммунитет к тому же статусу.

const Status := EnemyRosterData.Status
const TICK: float = 1.0
const IMMUNITY: float = 2.0

## {int: {"t": float, "dps": float, "power": float}}
var active: Dictionary = {}
var _immune: Dictionary = {}
var _expired: Array[int] = []
var _recovered: Array[int] = []
const DOT_TYPES: Array[int] = [Status.BLEED, Status.BURN, Status.POISON]
var _tick_timer: float = 0.0
var mob: CharacterBody3D = null

## Хост может быть монстром (BaseMonster, есть ai_state/stun()/_trigger_flee())
## или игроком (CharacterBody3D без этих членов) — обращаемся к ним через
## duck typing, чтобы один и тот же движок статусов работал на обоих.
func _is_dead() -> bool:
	return not is_instance_valid(mob) or mob.is_queued_for_deletion() or GameManager.is_dead() or ("ai_state" in mob and mob.ai_state == BaseMonster.State.DEAD)

func apply(status: int, duration: float, dps: float = 0.0, power: float = 0.0) -> void:
	if _is_dead() or (is_inside_tree() and get_tree().paused):
		return
	if not is_finite(duration) or duration <= 0.0 or not is_finite(dps) or not is_finite(power):
		return
	if _immune.get(status, 0.0) > 0.0:
		return
	if active.has(status):
		var e: Dictionary = active[status]
		e["t"] = maxf(float(e["t"]), duration)
		e["dps"] = maxf(float(e["dps"]), dps)
		e["power"] = maxf(float(e["power"]), power)
		e["max"] = maxf(float(e.get("max", 0.0)), float(e["t"]))
	else:
		active[status] = {"t": duration, "dps": dps, "power": power, "max": duration}
	_apply_now(status)

func is_active(status: int) -> bool:
	return active.has(status)

func speed_multiplier() -> float:
	if active.has(Status.STUN):
		return 0.0
	if active.has(Status.SLOW):
		return maxf(0.1, 1.0 - float(active[Status.SLOW]["power"]))
	return 1.0

func _physics_process(delta: float) -> void:
	if mob == null or _is_dead():
		return
	if active.is_empty():
		return
	_tick_timer += delta
	_expired.clear()
	for s: int in active:
		active[s]["t"] = float(active[s]["t"]) - delta
		if float(active[s]["t"]) <= 0.0:
			_expired.append(s)
	if _tick_timer >= TICK:
		_tick_timer -= TICK
		for s in DOT_TYPES:
			if _is_dead():
				return
			if active.has(s):
				var dmg: float = float(active[s]["dps"])
				if dmg > 0.0:
					# N037: a DoT tick on the player is not a monster hit - no hurt sound,
					# no regen reset, no mercy window (the player's apply_dot path).
					if mob.has_method("apply_dot"):
						mob.apply_dot(dmg, _dot_damage_type(s))
					else:
						mob.take_damage(dmg, Vector3.ZERO, _dot_damage_type(s))
	for s in _expired:
		# A damage callback can refresh or remove a status on this tick.
		if active.has(s) and float(active[s]["t"]) <= 0.0:
			_expire(s)

func _process(delta: float) -> void:
	if _immune.is_empty():
		return
	_recovered.clear()
	for s: int in _immune:
		_immune[s] = float(_immune[s]) - delta
		if float(_immune[s]) <= 0.0:
			_recovered.append(s)
	for s in _recovered:
		_immune.erase(s)

func _dot_damage_type(s: int) -> int:
	match s:
		Status.BURN: return EnemyRosterData.DamageType.FIRE
		Status.POISON: return EnemyRosterData.DamageType.POISON
		_: return EnemyRosterData.DamageType.BLUNT

func _expire(s: int) -> void:
	active.erase(s)
	_immune[s] = IMMUNITY
	if mob == null:
		return
	if not ("ai_state" in mob):
		return
	match s:
		Status.STUN:
			if mob.ai_state == BaseMonster.State.STUN:
				mob._change_state(BaseMonster.State.PATROL)
		Status.FEAR:
			if mob.ai_state == BaseMonster.State.FLEE:
				mob._change_state(BaseMonster.State.PATROL)

func _apply_now(s: int) -> void:
	if mob == null or _is_dead():
		return
	match s:
		Status.STUN:
			if mob.has_method("stun"):
				mob.stun(float(active[s]["t"]))
		Status.FEAR:
			if mob.has_method("_trigger_flee"):
				mob._trigger_flee()
