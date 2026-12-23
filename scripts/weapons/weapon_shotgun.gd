extends WeaponBase
class_name WeaponShotgun

const SHOOT := preload("res://assets/audio/sfx/weapons/shotgun_fire.ogg")
const RELOAD := preload("res://assets/audio/sfx/weapons/shotgun_reload.ogg")

func _ready() -> void:
	weapon_name = "Shotgun"
	damage = 8.0
	pellets = 5
	fire_rate = 0.9
	max_ammo = 6
	reload_time = 2.4
	spread = 0.09
	recoil = 1.0
	shot_range = 18.0
	prop_impulse = 46.0
	hit_pulse_ms = 26
	flash_sec = 0.074
	bloom_recovery = 0.68
	fire_sound = SHOOT
	reload_sound = RELOAD
	super._ready()
