class_name RotterMonster
extends "res://scripts/enemies/base_monster.gd"

## GDD §6.2 Rotter: slow omnidirectional tank, inflicts POISON on melee hit
## (base _deal_damage + _inflict_statuses already cover this). Light changes pose, not speed.
var _spores: CPUParticles3D

func _init() -> void:
	monster_id = &"rotter"

func _ready() -> void:
	super._ready()
	light_damage_per_sec = 0.0
	stun_duration = 2.0
	flee_duration = 0.0
	vision_range = 5.0
	vision_angle = 360.0
	add_to_group("rotters")
	_set_cues({
		&"attack": {"file": "mon_rotter_attack", "db": -7.0},
		&"hit": {"file": "mon_rotter_hit", "db": -6.0},
		&"death": {"file": "mon_rotter_death", "db": -6.0},
		&"step": {"file": "mon_rotter_step", "db": -12.0},
	})


func _update_anim(delta: float) -> void:
	if _rig != null:
		_rig.shield_eyes(_is_in_flashlight, delta)
	super._update_anim(delta)


func _deal_damage() -> void:
	if _rig.hold_strike(_telegraph, _deal_damage):
		return
	if _can_strike() and global_position.distance_to(player_ref.global_position) <= attack_range + 0.5:
		_mist((player_ref.global_position - global_position).normalized() * 0.55)
	super._deal_damage()


func _death_effect() -> void:
	_mist(Vector3.ZERO)
	super._death_effect()


func _mist(offset: Vector3) -> void:
	if _spores == null:
		_spores = CPUParticles3D.new()
		_spores.name = "SporeMist"
		_spores.emitting = false
		_spores.one_shot = true
		_spores.local_coords = false
		_spores.amount = 9
		_spores.explosiveness = 0.86
		_spores.lifetime = 0.45
		_spores.direction = Vector3.UP
		_spores.initial_velocity_min = 0.38
		_spores.initial_velocity_max = 1.45
		_spores.spread = 100.0
		_spores.gravity = Vector3.UP * 0.25
		_spores.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var fade := Gradient.new()
		fade.colors = PackedColorArray([Color(0.5, 0.59, 0.23, 0.78), Color(0.32, 0.4, 0.18, 0.0)])
		_spores.color_ramp = fade
		var mist := StandardMaterial3D.new()
		mist.vertex_color_use_as_albedo = true
		mist.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mist.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mist.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mist.albedo_texture = preload("res://scripts/world/district_landmark.gd").glow_texture()
		var puff := QuadMesh.new()
		puff.size = Vector2(0.58, 0.58)
		puff.material = mist
		_spores.mesh = puff
		add_child(_spores)
	_spores.global_position = global_position + offset
	_spores.restart()
