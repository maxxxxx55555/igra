extends WeaponBase

const SHOOT := preload("res://assets/audio/sfx/weapons/pistol_fire.ogg")
const RELOAD := preload("res://assets/audio/sfx/weapons/pistol_reload.ogg")

func _ready() -> void:
	weapon_name = "Pistol"
	damage = 25.0
	fire_rate = 0.3
	max_ammo = 12
	reload_time = 1.2
	spread = 0.015
	recoil = 0.45
	prop_impulse = 24.0
	hit_pulse_ms = 17
	flash_sec = 0.052
	bloom_recovery = 0.34
	fire_sound = SHOOT
	reload_sound = RELOAD
	super._ready()
