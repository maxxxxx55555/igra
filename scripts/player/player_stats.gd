class_name PlayerStats
extends Resource
@export var walk_speed: float = 3.0
@export var run_speed: float = 4.8
@export var stealth_speed: float = 1.6
var _stamina_key: StringName
@export var stamina_max: float = 100.0:
	get:
		return stamina_max if _stamina_key == &"" else maxf(1.0, SecurityVault.get_guarded_float(_stamina_key, stamina_max))
	set(value):
		if is_finite(value) and value > 0.0:
			# Reading the property back in its own setter runs the getter, which still answers with the old cap.
			var cap := minf(value, 1000.0)
			stamina_max = cap
			if _stamina_key != &"":
				SecurityVault.set_guarded_float(_stamina_key, cap)
@export var stamina_drain_per_sec: float = 22.0
@export var stamina_regen_per_sec: float = 14.0
@export var noise_idle: float = 0.0
@export var noise_walk: float = 120.0
@export var noise_run: float = 260.0
@export var noise_stealth: float = 40.0
@export var noise_emit_interval: float = 0.25
@export var weight_speed_mult: float = 1.0
var _hp_key: StringName
@export var max_hp: float = 100.0:
	get:
		return max_hp if _hp_key == &"" else maxf(1.0, SecurityVault.get_guarded_float(_hp_key, max_hp))
	set(value):
		if is_finite(value) and value > 0.0:
			var cap := minf(value, 1000.0)
			max_hp = cap
			if _hp_key != &"":
				SecurityVault.set_guarded_float(_hp_key, cap)


func bind_health(player_id: int) -> void:
	var initial := max_hp
	var endurance := stamina_max
	_hp_key = StringName("runtime_player_max_hp_%d" % player_id)
	SecurityVault.set_guarded_float(_hp_key, initial)
	_stamina_key = StringName("runtime_player_stamina_max_%d" % player_id)
	SecurityVault.set_guarded_float(_stamina_key, endurance)
