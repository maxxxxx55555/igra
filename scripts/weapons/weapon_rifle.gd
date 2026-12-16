extends WeaponBase
class_name WeaponRifle

const SHOOT := preload("res://assets/audio/sfx/weapons/rifle_fire.ogg")
const RELOAD := preload("res://assets/audio/sfx/weapons/rifle_reload.ogg")

func _ready() -> void:
	weapon_name = "Rifle"
	damage = 14.0
	fire_rate = 0.12
	max_ammo = 30
	reload_time = 2.2
	spread = 0.012
	recoil = 0.35
	automatic = true
	prop_impulse = 18.0
	hit_pulse_ms = 12
	flash_sec = 0.039
	bloom_recovery = 0.25
	fire_sound = SHOOT
	reload_sound = RELOAD
	super._ready()
