extends CharacterBody3D

signal melee_started

enum State { IDLE, WALK, RUN, STEALTH, CROUCH }

@export var stats: Resource
@export var flashlight_stats: Resource
@export var enable_shadows: bool = true
@export var enable_dust: bool = true
@export var enable_human_body: bool = true
@export var enable_walk_sway: bool = true
@export var enable_footstep_dust: bool = true
@export var enable_step_sound: bool = true
@export var cone_force_off: bool = false
var _battery_cap_key: StringName
@export var battery_max: float = 100.0:
	get:
		return battery_max if _battery_cap_key == &"" else maxf(1.0, SecurityVault.get_guarded_float(_battery_cap_key, battery_max))
	set(value):
		if is_finite(value) and value > 0.0:
			# Reading the property back in its own setter runs the getter, which still answers with the old cap.
			var cap := minf(value, 1000.0)
			battery_max = cap
			if _battery_cap_key != &"":
				SecurityVault.set_guarded_float(_battery_cap_key, cap)
@export var jump_velocity: float = 4.5
@export var coyote_time: float = 0.1
@export var jump_buffer_time: float = 0.1
@export var mouse_sens: float = 0.003
## Over the middle of the body, which rests 0.81 m above the ground: the eye of someone 1.8 m tall.
@export var fps_eye_height: float = 0.89

## One real spot and shadow map. Normal visibility follows its soft footprint;
## UV and overdrive use only the original, upgradeable core.
const FLASHLIGHT_COLOR: Color = Color(1.0, 0.886, 0.69, 1.0)  # warm tungsten #ffe2b0 core
const PATRON_FLASHLIGHT_COLOR: Color = Color("#f0c46c")
const _LampResponse := preload("res://scripts/player/flashlight.gd")
const FLASHLIGHT_ANGLE: float = 26.0
const FLASHLIGHT_FOCUS_SCALE: float = 0.58
const FLASHLIGHT_SPILL_DEG: float = 10.0
const FLASHLIGHT_UPGRADE_SHARE: float = 0.4  # a rank of 10 widens the beam by 4 degrees: still a beam at rank five
const FLASHLIGHT_MAX_ANGLE: float = 46.0  # 26 + five ranks
const FLASHLIGHT_RANGE: float = 34.0
const FLASHLIGHT_ENERGY: float = 13.0
## A hot centre and broad penumbra on receivers only. Other lights and the
## sky keep their own luminance outside the spot. The larger the number, the more the edge melts: at 1.5 it was still a drawn circle.
const FLASHLIGHT_ACROSS: float = 3.0
const FLASHLIGHT_ACROSS_FOCUSED: float = 2.2
## The loss with distance. Two is a bare bulb; a reflector holds its throw better.
const FLASHLIGHT_ALONG: float = 0.50
const _CONTACT_TICK := preload("res://assets/audio/craft/sfx_ui_hover_tick.ogg")
const _UV_DISCHARGE := preload("res://assets/audio/sfx/interact/cable_connect.ogg")
const _STROBE_DISCHARGE := preload("res://assets/audio/sfx/interact/fuse_insert.ogg")
const _CONTACT_GAP_MS := 1400

var current_state: State = State.IDLE
var _hp_key := StringName("runtime_player_hp_%d" % get_instance_id())
var hp: float:
	get: return SecurityVault.get_guarded_float(_hp_key, 100.0)
	set(value):
		if is_finite(value):
			SecurityVault.set_guarded_float(_hp_key, clampf(value, 0.0, stats.max_hp if stats != null and stats.max_hp > 0.0 else 100.0))
## 3.12/6.5: BLEED/BURN/POISON/SLOW/STUN на игроке — тот же движок, что и на монстрах
## (см. base_monster.gd), _inflict_statuses() раньше был no-op без этого метода.
var status_fx: Node = null
var _stamina_key := StringName("runtime_player_stamina_%d" % get_instance_id())
var stamina: float:
	get: return SecurityVault.get_guarded_float(_stamina_key, 100.0)
	set(value):
		if is_finite(value):
			SecurityVault.set_guarded_float(_stamina_key, clampf(value, 0.0, stats.stamina_max if stats else 100.0))
## v10 N032: at 0 the sprint is over until a quarter of the bar is back (it refilled in the same frame and the player ran on at 96 % of full speed for as long as Shift was held).
var _winded: bool = false
const RUN_RESUME_FRACTION: float = 0.25
var _battery_key := StringName("runtime_player_battery_%d" % get_instance_id())
var battery: float:
	get: return SecurityVault.get_guarded_float(_battery_key, 100.0)
	set(value):
		if is_finite(value):
			SecurityVault.set_guarded_float(_battery_key, clampf(value, 0.0, maxf(0.001, battery_max)))
var _collision_guard: AntiTunnelCollisionGuard = null
var look_dir: Vector3 = Vector3.FORWARD
var _beam_ramp: float = 1.0
var _beam_trail := Vector2.ZERO
var _beam_sway := Vector2.ZERO
# Net input, not camera bob, recoil, checkpoint pose or wrist sway.
var _sweep_look := Vector2.ZERO
var _sweep_walk := 0.0
var _swept_beam := false
var _breath_phase := 0.0
var _normal_beam_angle: float = FLASHLIGHT_ANGLE
var _beam_core_angle: float = FLASHLIGHT_ANGLE
var flashlight_enabled: bool = true
var gameplay_active: bool = false
var noise_level: float = 0.0
var can_move: bool = false
var _walk_t: float = 0.0
var _footstep_dust_node: GPUParticles3D = null
# One audible contact per camera bob cycle (4 radians per metre).
const STRIDE_M := TAU / 4.0
var _step_distance := 0.0
var _braking_speed := 0.0
const PULSE_COOLDOWN_MS := 45
const FULL_FIRST_MS := 18
const FULL_GAP_MS := 110
const FULL_SECOND_MS := 28

var _last_pulse_frame := -1
var _next_pulse_us := 0
var _pending_pulse_ms := 0
var _full_tail_pending := false
var _hit_pending := false
var _next_heartbeat_ms := 0
var _next_empty_light_ms := 0
var cone_add_ok: bool = false
var cone_amber_ok: bool = false
var visibility: float = 1.0
var _combo_timer: float = 0.0
var _combo_count: int = 0
var _dodge_cooldown: float = 0.0
var _iframes: float = 0.0
var _melee_query: PhysicsShapeQueryParameters3D = null
var _can_attack: bool = true
var _weapons: WeaponManager
var _attack_phase: String = "none" # "windup", "active", "recovery"
## Номер удара текущего замаха (0..2). Раньше индекс COMBO_DATA вычислялся
## в трёх местах по-разному, из-за чего восстановление бралось от следующего
## удара, а урон — от предыдущего.
var _attack_idx: int = 0
var _attack_timer: float = 0.0
var _hit_registered: bool = false
var _stun_timer: float = 0.0
## Winnability: mercy i-frames после любого попадания (см. take_damage).
var _damage_grace_timer: float = 0.0
const _DAMAGE_GRACE_SEC: float = 0.8
## The most one hit takes at Normal (GDD 5.3); Hard and the New Game+ level raise it (DIFFICULTY_PRESETS, NewGamePlus).
# Cycle 53 Hardcore survival cap: careless player dies in 2-3 hits on Normal, 1-2 hits on Hard.
const HIT_CAP: float = 38.0
var _combo_break: bool = false
var _chain_landed: bool = false
var _light_died: bool = false
var _tap_age: float = 99.0
var _tap_dir: Vector2 = Vector2.ZERO
var _tap_held: bool = false
var _dash_timer: float = 0.0
var _dash_dir: Vector3 = Vector3.ZERO
var _crouch_held: bool = false
var _crouch_timer: float = 0.0
var _hiding_spot: Node3D = null
var _in_hiding: bool = false
var _before_hiding := Vector3.ZERO
var _motion_noise_left := 0.0
var _last_motion_radius := 0.0
var _footstep_system: Node = null
const INTERACTOR_SCRIPT: Script = preload("res://scripts/player/interactor.gd")
var _interactor: Node = null

## GDD 5.1: Jab 8 / Cross 12 / Slam 20. They were 14 / 21 / 35 (x1.75) as a reserve for the bot's Architect fight, back
## when only the Architect could be hit; with the swing landing on every monster the bot wins at these values too.
const COMBO_DATA: Array = [
	{ "windup": 0.25, "active": 0.15, "recovery": 0.15, "dmg": 8, "stam": 5, "knockback": 1.0 },
	{ "windup": 0.30, "active": 0.15, "recovery": 0.15, "dmg": 12, "stam": 5, "knockback": 1.0 },
	{ "windup": 0.45, "active": 0.20, "recovery": 0.20, "dmg": 20, "stam": 8, "knockback": 1.5 }
]
const COMBO_WINDOW: float = 1.2
const DODGE_COST: float = 24.0
const DODGE_COOLDOWN: float = 1.05
const DODGE_IFRAMES: float = 0.35
## GDD 5.2: the dodge is a dash of about 3 m in 0.2 s on top of the invulnerability.
const DODGE_DASH_SEC: float = 0.2
const DODGE_DASH_SPEED: float = 15.0
## A double tap is the same direction pressed again, after a release, within this many seconds of the first press.
const DODGE_TAP_WINDOW: float = 0.35
const CROUCH_SPEED_MULT: float = 0.4
const CROUCH_NOISE_MULT: float = 0.3
const CROUCH_VISIBILITY_MULT: float = 0.5
## GDD §2.4: crouching shrinks the capsule to 1.2 m and drops the eye; standing up needs the headroom above.
const STAND_CAPSULE_HEIGHT: float = 1.6
const CROUCH_CAPSULE_HEIGHT: float = 1.2
const CROUCH_EYE_DROP: float = 0.4
## The torch is held this far under the eye, standing or crouched, so that shadows rise behind what it lights.
const TORCH_BELOW_EYE: float = 0.25
const STAND_CLEARANCE: float = 0.05
const EYE_LERP_SPEED: float = 12.0
var _crouching: bool = false
## Settings > Crouch Input: how long the stealth key is held before the crouch, and the other two choices.
const CROUCH_HOLD_SEC: float = 0.5
## Walking feel: the speed is reached in ACCEL_SEC and given up in DECEL_SEC (docs/MOVEMENT_FEEL.md).
const ACCEL_SEC: float = 0.12
const DECEL_SEC: float = 0.08
const CROUCH_INPUT_BUTTON: int = 1
const CROUCH_INPUT_DISABLED: int = 2
## GDD 2.2, touch: a quick swipe down in the look zone toggles the crouch.
const SWIPE_CROUCH_MIN_PX: float = 160.0
const SWIPE_CROUCH_MAX_MS: int = 300
const SWIPE_CROUCH_SLANT: float = 0.5
var _crouch_toggled: bool = false
var _resume_crouch := false
var _swipe_start: Dictionary = {}
var _stand_eye_height: float = 0.89
## GDD §7 / S02, relative to walking with the flashlight on (the shipped baseline, 1.0): the light off halves
## how far monsters notice the player (the GDD's "+100% in the flashlight cone" read from the other side, so the
## balance the bot was tuned on stays put), running adds 20%, crouching halves, hiding is 0.
const VISIBILITY_FLASHLIGHT_OFF: float = 0.5
const VISIBILITY_RUN: float = 1.2

## Базовый расход батареи: полного заряда хватает на 7.5 минут света —
## достаточно, чтобы дойти до финальной ночи и пережить бой с Архитектором
## с одной-двумя подзарядками (раньше 5 минут не дотягивали до босса:
## фонарь гас посреди фазы, где свет — условие урона).
# Cycle 53 Hardcore: 37% faster sustained beam drain (~277 s full charge) rewards dark stealth!
const BATTERY_DRAIN_PER_SEC: float = 0.36
## A32 offline safe-zone: a restored streetlight recharges the light and the
## traveller's warmth. No network call, no bonus service, no item required.
const OFFLINE_RECHARGE_PER_SEC: float = 100.0 / 180.0
const OFFLINE_WARMTH_PER_SEC: float = 3.0
## A purchased rank extends the emergency reserve without replacing medkits.
const _BASE_HP_REGEN_PER_SEC: float = 0.18
const _REGEN_DELAY_SEC: float = 25.0
var _since_hurt: float = 99.0

var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _was_on_floor: bool = true
## FINAL HARDENING PASS (2026-09-12): last position where is_on_floor()
## was true. No recovery existed anywhere for a player who falls out of
## the world (a procedural-geometry gap, a physics glitch) - found via
## the autoplay bot genuinely falling through the school district's floor
## and free-falling forever with no way back. Real players have the exact
## same exposure; this was never a test-only gap.
var _last_grounded_pos: Vector3 = Vector3.ZERO
var _airborne_sec: float = 0.0
var _landing_drop := 0.0
## A real jump/fall off a ledge is well under this; only a hole with
## nothing to land on keeps is_on_floor() false this long. Time-based
## rather than an absolute Y threshold - it catches a hole at ANY depth
## (a shallow dip is just as much a softlock as a deep pit) without
## having to guess a "how deep is too deep" number per district.
const MAX_AIRBORNE_SEC: float = 3.0
var _pitch: float = 0.0
var _fps_cam: Camera3D = null
var _net_active: bool = false
var _remote_pos: Vector3 = Vector3.ZERO
var _remote_rot: float = 0.0

@onready var pivot: Node3D = $ModelPivot
@onready var backpack_node := $ModelPivot.get_node_or_null("Backpack") as Node3D
@onready var flashlight_pivot: Node3D = $ModelPivot/FlashlightPivot
@onready var flashlight: SpotLight3D = $ModelPivot/FlashlightPivot/Flashlight
var _actual_planar_speed: float = 0.0
var _last_set_vel: Vector3 = Vector3.ZERO
var _travel_hold: float = 0.0
var _headroom_query: PhysicsShapeQueryParameters3D = null
var _actual_moved: bool = false
var _last_travel: float = 0.0
var _headroom_shape: CapsuleShape3D = null
var _near_spill: SpotLight3D = null
@onready var cone: MeshInstance3D = $ModelPivot/FlashlightPivot/ConeMesh
@onready var dust: GPUParticles3D = $ModelPivot/FlashlightPivot/Dust
@onready var body_mesh: MeshInstance3D = $ModelPivot/BodyMesh
@onready var human_body: Node3D = $ModelPivot/HumanBody
@onready var torso: MeshInstance3D = $ModelPivot/HumanBody/Torso
@onready var left_arm: MeshInstance3D = $ModelPivot/HumanBody/LeftArm
@onready var right_arm: MeshInstance3D = $ModelPivot/HumanBody/RightArm
@onready var left_leg: MeshInstance3D = $ModelPivot/HumanBody/LeftLeg
@onready var right_leg: MeshInstance3D = $ModelPivot/HumanBody/RightLeg

## Камера внутри конуса? Тогда конус превращается в засвет во весь экран.
## Проверяем геометрией, а не флагом: не зависит от порядка инициализации камеры.
func _is_fps_view() -> bool:
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp else null
	if cam == null:
		return false
	var flag: Variant = cam.get("fps_mode")
	if flag is bool and bool(flag):
		return true
	return cam.global_position.distance_to(global_position) < 2.8

func _setup_cone(force_off: bool) -> void:
	cone.visible = not force_off
	if force_off:
		cone_add_ok = false
		cone_amber_ok = false
		return
	# Was an inline hand-rolled shader string (axial fade only); the art pass's
	# flashlight_cone.gdshader is the same technique with added rim falloff
	# and flicker, so it replaces it here instead of living unused on disk.
	var shader_res: Shader = load("res://assets/shaders/flashlight_cone.gdshader")
	var code := shader_res.code
	var sm := ShaderMaterial.new()
	sm.shader = shader_res
	if cone.mesh is CylinderMesh:
		sm.set_shader_parameter(&"cylinder_height", (cone.mesh as CylinderMesh).height)
	cone.set_surface_override_material(0, sm)
	cone_add_ok = true
	cone_amber_ok = code.contains("blend_add") and code.contains("unshaded") and not ("vec3(1,1,1)" in code or "vec3(1.0, 1.0, 1.0)" in code or "vec3(0.8" in code)
	if not cone_amber_ok:
		cone.visible = false
	# Dust/haze inside flashlight cone: GPUParticles3D with CONE emission, unshaded alpha quads
	dust.emitting = true
	dust.amount = 40
	dust.lifetime = 1.5
	dust.local_coords = true
	var dm := ParticleProcessMaterial.new()
	dm.color = Color(1.0, 0.93, 0.85, 0.20)
	dm.direction = Vector3(0, 0, -1)
	dm.spread = 25.0
	dm.initial_velocity_min = 0.0
	dm.initial_velocity_max = 0.2
	dm.scale_min = 0.02
	dm.scale_max = 0.06
	dm.gravity = Vector3.ZERO
	dm.lifetime_randomness = 0.4
	dust.process_material = dm
	var dust_mesh := QuadMesh.new()
	dust_mesh.size = Vector2(0.08, 0.08)
	var dust_mat := StandardMaterial3D.new()
	dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dust_mat.albedo_color = Color(1.0, 1.0, 0.95, 0.20)
	dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES  # BILLBOARD_ENABLED dropped the particle scale: 8 cm squares by the hand, pale 100 px blocks in the lower right
	# a speck within a metre of the camera is a pale block however small it is: the motes start by the hand
	dust_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	dust_mat.distance_fade_min_distance = 0.8
	dust_mat.distance_fade_max_distance = 1.5
	dust_mesh.material = dust_mat
	dust.draw_pass_1 = dust_mesh
	var log_code := code.replace("\n", " ")




func _ready() -> void:
	stats = stats.duplicate()
	stats.bind_health(get_instance_id())
	var capacity := battery_max
	_battery_cap_key = StringName("runtime_player_battery_max_%d" % get_instance_id())
	SecurityVault.set_guarded_float(_battery_cap_key, capacity)
	set_process(false) # The unscaled haptic clock only runs between beats.
	process_mode = Node.PROCESS_MODE_INHERIT
	can_move = true

	gameplay_active = true
	add_to_group("player")
	# The scene's capsule is a shared sub-resource: crouching edits this player's own copy.
	var body_shape := $CollisionShape3D as CollisionShape3D
	body_shape.shape = body_shape.shape.duplicate()
	_headroom_query = null
	_headroom_shape = null
	status_fx = load("res://scripts/enemies/status_effects.gd").new()
	status_fx.mob = self
	add_child(status_fx)
	# BREAK_REPORT B16: multiplayer_peer != null is true even offline - the
	# default OfflineMultiplayerPeer sits there always. inventory_manager.gd
	# and base_monster.gd already exclude it; this copied the check before
	# they were fixed. Without this, single-player treated itself as
	# networked: authority RPC'd _sync_broadcast every physics frame (RPC on
	# yourself), non-authority lerped toward a never-updated ZERO and never
	# moved locally at all.
	var peer := multiplayer.multiplayer_peer if multiplayer != null else null
	_net_active = peer != null and not peer is OfflineMultiplayerPeer
	# Static audit 2026-09-08: SkillTreeManager.load_data() (called during
	# SaveSystem's data-parse phase, before this node exists) could never
	# actually apply "push once" skill effects (max_health, stamina_boost,
	# battery_capacity, move_speed, inventory_space, light_radius) - every
	# Continue silently reset them to unboosted base. Reapply here, once,
	# before stats/hp/stamina/battery below read their now-correct values.
	flashlight.light_color = PATRON_FLASHLIGHT_COLOR if (BillingService != null and BillingService.is_patron()) else FLASHLIGHT_COLOR
	_flashlight_color = flashlight.light_color
	flashlight.spot_angle = FLASHLIGHT_ANGLE
	flashlight.spot_range = FLASHLIGHT_RANGE
	# Cycle 53: Short-range wide near-field spill illuminates feet when pitching down (-75..-85 deg);
	# strictly hidden & 0.0 energy whenever flashlight is off so DARK_0px = 0 / 360,000 holds.
	if _near_spill == null and flashlight_pivot != null:
		_near_spill = SpotLight3D.new()
		_near_spill.name = "NearFootSpill"
		_near_spill.position = Vector3(0.0, 0.14, 0.05)
		_near_spill.spot_angle = 86.0
		_near_spill.spot_angle_attenuation = 0.65
		_near_spill.spot_attenuation = 1.15
		_near_spill.spot_range = 4.6
		_near_spill.light_color = flashlight.light_color
		_near_spill.light_energy = 1.8
		_near_spill.light_cull_mask = 1
		_near_spill.shadow_enabled = false
		_near_spill.visible = flashlight_enabled and battery > 0.0
		flashlight_pivot.add_child(_near_spill)
	if BillingService != null and not BillingService.entitlements_changed.is_connected(refresh_shop_flashlight_upgrades):
		BillingService.entitlements_changed.connect(refresh_shop_flashlight_upgrades)
	if SkillTreeManager:
		SkillTreeManager.reapply_all_effects()
	# Flashlight upgrades were only applied at purchase, so every respawn or
	# Continue dropped them (C8 round 2). Same reapply as the skills above.
	var fl_up := get_node_or_null("/root/FlashlightUpgradeManager")
	if fl_up:
		apply_flashlight_upgrades(fl_up.to_dict())
	else:
		refresh_shop_flashlight_upgrades()
	var mh = stats.max_hp if (stats and stats.max_hp > 0) else 100.0
	hp = float(mh)
	stamina = stats.stamina_max
	_winded = false
	battery = float(battery_max)
	if _collision_guard == null:
		_collision_guard = AntiTunnelCollisionGuard.new()
		_collision_guard.name = "AntiTunnelCollisionGuard"
		_collision_guard.max_delta_sec = 0.05
		_collision_guard.max_substep_distance_m = 0.15
		_collision_guard.min_safe_margin_m = 0.045
		add_child(_collision_guard)

	ShadowAndRestorationRig.configure_mobile_shadows(flashlight, null)
	refresh_flashlight_range()
	_beam_core_angle = _normal_beam_angle
	refresh_flashlight_optics()
	_update_flashlight_shadows("shadows", SettingsManager.get_setting("shadows", 2))
	EventBus.settings_changed.connect(_update_flashlight_shadows)
	dust.emitting = enable_dust
	pivot.rotation.y = 0.0
	_setup_cone(cone_force_off)
	if get_node_or_null("FlashlightViewmodel") == null:
		var fl_vm := FlashlightViewmodel.new()
		fl_vm.setup(self)
		add_child(fl_vm)
	body_mesh.visible = not enable_human_body
	if human_body:
		# Cycle 53: Never flash 3rd-person placeholder legs in front of local FPS camera on frame 1 or -76 deg pitch.
		human_body.visible = enable_human_body and _net_active and not is_multiplayer_authority()
	_footstep_dust_node = GPUParticles3D.new()
	_footstep_dust_node.name = "FootstepDust"
	_footstep_dust_node.emitting = false
	_footstep_dust_node.amount = 12
	_footstep_dust_node.lifetime = 0.8
	_footstep_dust_node.one_shot = true
	_footstep_dust_node.explosiveness = 0.5
	_footstep_dust_node.position = Vector3(0, 0.05, 0)
	var fdm = ParticleProcessMaterial.new()
	fdm.color = Color(0.412, 0.384, 0.345)
	fdm.particle_flag_align_y = false
	fdm.direction = Vector3(0, 1, 0)
	fdm.spread = 45.0
	fdm.gravity = Vector3(0, -0.5, 0)
	fdm.initial_velocity_min = 0.1
	fdm.initial_velocity_max = 0.4
	fdm.scale_min = 0.02
	fdm.scale_max = 0.06
	fdm.lifetime_randomness = 0.3
	_footstep_dust_node.process_material = fdm
	var fd_quad := QuadMesh.new()
	fd_quad.size = Vector2(0.08, 0.08)
	var fd_mat := StandardMaterial3D.new()
	fd_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fd_mat.disable_fog = true  # fog on an additive quad lights its whole square, not just the glow
	fd_mat.vertex_color_use_as_albedo = true
	fd_quad.material = fd_mat
	_footstep_dust_node.draw_pass_1 = fd_quad
	add_child(_footstep_dust_node)

	# Footstep system
	var fs_script: Script = load("res://scripts/systems/footstep_system.gd")
	if fs_script:
		var fs_instance: Node = fs_script.new()
		fs_instance.name = "FootstepSystem"
		fs_instance.set_player(self)
		add_child(fs_instance)
		_footstep_system = fs_instance

	EventBus.player_health_changed.emit(1.0)
	EventBus.player_stamina_changed.emit(1.0)
	EventBus.player_battery_changed.emit(1.0)
	# listeners (the daily "dark segment") assumed the light started off; it starts on
	_publish_flashlight_state()
	_reset_beam_sweep()
	EventBus.game_started.connect(_on_game_started)
	EventBus.district_entered.connect(_reset_beam_sweep.unbind(1))
	EventBus.district_entered.connect(_queue_supply_cache)
	EventBus.game_state_changed.connect(_cancel_pulses.unbind(1))
	EventBus.district_entered.connect(_on_district_arrived)
	EventBus.player_died.connect(_cancel_pulses)
	EventBus.game_over.connect(_reset_combat_state)
	EventBus.settings_changed.connect(_on_haptics_setting)
	EventBus.item_picked_up.connect(_pickup_pulse)
	EventBus.streetlight_activated.connect(_lamp_pulse)
	EventBus.puzzle_solved.connect(_switch_pulse)
	EventBus.light_disrupted.connect(_on_surge)
	Wave2Flow.relay_collected.connect(_relay_pulse)
	Wave2Flow.fusebox_repaired.connect(_fusebox_pulse)
	_weapons = WeaponManager.new()
	_weapons.name = "WeaponManager"
	add_child(_weapons)
	var isv := get_node_or_null("/root/InputService")
	if isv:
		isv.attack_requested.connect(_on_attack_input)
		isv.jump_requested.connect(_buffer_jump)
		isv.flashlight_requested.connect(toggle_flashlight)
		isv.dodge_requested.connect(_handle_dodge)
		isv.strobe_requested.connect(func() -> void: trigger_strobe())
	# Взаимодействие с миром. До этого клавиша interact умела только осмотр
	# и вход в укрытие: рубильники районов, генераторы и двери, у которых
	# есть interact(), не вызывались ниоткуда — район нельзя было запитать.
	_interactor = INTERACTOR_SCRIPT.new()
	_interactor.setup(self, flashlight_pivot)
	add_child(_interactor)
	var gm := get_node_or_null("/root/GameManager")
	call_deferred("_resolve_camera")
	if gm and gm.has_method("is_playing") and gm.is_playing():
		call_deferred("_on_game_started")

func _update_flashlight_shadows(key: String, value: Variant) -> void:
	if key != "shadows" and key != "graphics_tier":
		return
	var quality := int(value) if key == "shadows" else int(SettingsManager.get_setting("shadows", 2))
	var tier := int(value) if key == "graphics_tier" else int(SettingsManager.get_setting("graphics_tier", 2))
	# PERF-P1-01: Honor explicit Shadows=Off on Android so players can disable real-time torch shadows.
	flashlight.shadow_enabled = enable_shadows and quality > 0
	# Keep solid architecture and actors. A second pass over the entire
	# skyline and pole batches is reserved for desktop Ultra.
	flashlight.shadow_caster_mask = ShadowAndRestorationRig.ALL_CASTER_LAYERS if quality >= 2 and tier > 2 else ShadowAndRestorationRig.WORLD_CASTER_LAYER


func _buffer_jump() -> void:
	_jump_buffer_timer = jump_buffer_time

## Teleports back to the last known grounded position if the player ends
## up below the world (a hole in generated street geometry, a physics
## fling) - no legitimate district floor sits anywhere near this deep.
## Zero cost when nothing is wrong (one float compare per physics frame).
func _check_fall_recovery() -> void:
	# A legacy checkpoint may be at the bottom of a now-relocated shaft.
	# Legitimate exploration is explicitly owned by the well; an orphaned
	# underground floor must never become its own recovery target.
	if global_position.y < -2.0 and not bool(get_meta(&"inside_well", false)):
		var target := _last_grounded_pos
		if not target.is_finite() or target == Vector3.ZERO or target.y < 0.0:
			target = preload("res://scripts/world/world_runtime.gd").PLAYER_SPAWN_POS
		global_position = target
		velocity = Vector3.ZERO
		reset_physics_interpolation()
		mark_spawn_as_grounded(target)
		return
	if _airborne_sec < MAX_AIRBORNE_SEC:
		return
	if _last_grounded_pos == Vector3.ZERO:
		return  # never grounded yet this run - nothing safe to return to
	global_position = _last_grounded_pos
	velocity = Vector3.ZERO
	_airborne_sec = 0.0

## BREAK_REPORT B15: WorldRuntime calls this right after placing the player
## for a new district, marking that spawn as a safe fall-recovery target
## immediately. Previously _last_grounded_pos only armed once is_on_floor()
## had actually been true at least once this run, so a hitch between
## add_child and street_builder.gd's deferred road-collision build had zero
## safety net - exactly the frame(s) most exposed to falling through floor
## that doesn't exist yet.
func mark_spawn_as_grounded(pos: Vector3) -> void:
	if _in_hiding:
		_exit_hiding(false)
	_stun_timer = 0.0
	_last_grounded_pos = pos
	_airborne_sec = 0.0
	_landing_drop = 0.0
	velocity = Vector3.ZERO
	_dash_timer = 0.0
	_jump_buffer_timer = 0.0
	_sync_beam_aim()
	reset_physics_interpolation()

func checkpoint_position() -> Vector3:
	# The collision exception only exists while the locker is occupied.
	return _before_hiding if _in_hiding else global_position

func checkpoint_pose() -> Dictionary:
	return {"yaw": rotation.y, "pitch": _pitch, "beam_on": flashlight_enabled,
		"depleted": _light_died, "crouched": _crouching, "winded": _winded}

func restore_checkpoint_pose(pose: Dictionary) -> void:
	rotation.y = float(pose.get("yaw", rotation.y))
	_pitch = float(pose.get("pitch", _pitch))
	_reset_beam_sweep()
	_winded = bool(pose.get("winded", false)) and stamina < stats.stamina_max * RUN_RESUME_FRACTION
	# Resume the posture, never the held input. A fresh movement command
	# can stand us up only if there is room for the full capsule.
	_resume_crouch = bool(pose.get("crouched", false))
	_crouch_toggled = false
	_clear_touch_state()
	_update_crouch_body(1.0)
	var requested := bool(pose.get("beam_on", true))
	flashlight_enabled = requested and battery > 0.0
	_light_died = battery <= 0.0 and (requested or bool(pose.get("depleted", false)))
	_beam_ramp = 1.0 if flashlight_enabled else 0.0
	_apply_flashlight_visuals(flashlight_enabled)
	_publish_flashlight_state()
	reset_physics_interpolation()

## Камера ищется отдельно от старта игры: направление движения считается от её
## базиса, поэтому до первого game_started ссылка тоже обязана быть валидной.
func _resolve_camera() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if is_instance_valid(_fps_cam) and _fps_cam.is_inside_tree() and not _fps_cam.is_queued_for_deletion():
		return
	var tree := get_tree()
	var cam := get_viewport().get_camera_3d()
	if cam == null and tree.root != null:
		cam = tree.root.get_node_or_null("Main3D/Camera3D") as Camera3D
	if cam == null and tree.current_scene != null and not tree.current_scene.is_queued_for_deletion():
		cam = tree.current_scene.find_child("Camera3D", true, false) as Camera3D
	_fps_cam = cam
	if _fps_cam != null and _fps_cam.has_method("set_fps"):
		_fps_cam.set_fps(true)

var _fight_district: StringName

## A street announces itself again every time its trigger is touched. Only another street ends the fight: otherwise a step
## across the trigger put out a fire, broke a combo and stopped the player dead.
func _on_district_arrived(id: StringName) -> void:
	if id != _fight_district:
		_fight_district = id
		_reset_combat_state()


func _reset_combat_state() -> void:
	_cancel_pulses()
	_clear_touch_state()
	velocity = Vector3.ZERO
	_stun_timer = 0.0
	_dash_timer = 0.0
	_attack_phase = "none"
	_attack_timer = 0.0
	_combo_count = 0
	_combo_timer = 0.0
	_chain_landed = false
	if is_instance_valid(status_fx):
		status_fx.active.clear()
		status_fx._immune.clear()
		status_fx._tick_timer = 0.0


func _on_game_started() -> void:
	_light_input_seen = false
	_cancel_pulses()
	if _net_active and not is_multiplayer_authority():
		return
	gameplay_active = true
	_resolve_camera()
	_reset_beam_sweep()
	# Режимом курсора владеет InputService (он же вернёт захват после паузы).
	InputService.refresh_mouse_mode()

## Обзор. Мышь — на десктопе (при захваченном курсоре), палец — на Android.
## Тач-зона обзора: правее JOY_ZONE_RATIO, чтобы не спорить с виртуальным
## джойстиком слева. Раньше любой тап в этой зоне ещё и бил — из-за этого
## поворот камеры сам себя превращал в атаку; удар теперь только по кнопке.
const JOY_ZONE_RATIO: float = 0.35
const TOUCH_LOOK_SENS: float = 0.004
## GDD 2.2 (CT7), touch: two fingers that land together in the look zone pinch the camera zoom instead of turning the
## view. The second finger has to land within PINCH_PAIR_MS of the first, so a finger resting on a HUD button while
## the other one looks around never becomes a zoom; a third finger, or lifting one, ends the pinch.
const PINCH_PAIR_MS: int = 250
var _touch_pos: Dictionary = {}
var _pinch_dist: float = 0.0
## The one finger that owns the look: claimed on a press in the look zone that no touch control sits under, and
## released on lift/cancel. A second finger dragging over HUD buttons never steers the camera.
var _look_touch_index: int = -1
var _touch_aim_scale := 1.0
var _aim_sample_left := 0.0

func _input(event: InputEvent) -> void:
	if not gameplay_active or UIManager.is_hud_blocked():
		_clear_touch_state()
		return
	if _net_active and not is_multiplayer_authority():
		return
	# GUI buttons can consume a real first press before InputService's
	# _unhandled_input sees it. Never treat an automatic state sync as a tap.
	if not _light_input_seen and event.is_pressed() and not event.is_echo() and GameManager.is_playing():
		_light_input_seen = true
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var sens: float = mouse_sens * float(SettingsManager.get_setting("sensitivity", 1.0))
		_apply_look(-event.relative.x * sens, -event.relative.y * sens)
	elif event is InputEventMagnifyGesture:
		_zoom_camera((event as InputEventMagnifyGesture).factor)
	elif event is InputEventScreenTouch:
		# One hit test per press for all three trackers. Always deliver releases,
		# including a finger that ends on a button or outside the viewport.
		if event.pressed and not event.canceled and (_pinch_dist > 0.0 or not _world_gesture_finger(event)):
			return
		_track_look_ownership(event)
		_track_swipe(event)
		_track_pinch(event)
	elif event is InputEventScreenDrag:
		if _pinch_drag(event):
			return
		if event.index != _look_touch_index or UIManager.is_hud_blocked():
			return
		var touch_mult: float = SettingsManager.get_touch_sensitivity() if SettingsManager != null else 1.0
		touch_mult *= _touch_aim_scale
		_apply_look(-event.relative.x * TOUCH_LOOK_SENS * touch_mult, -event.relative.y * TOUCH_LOOK_SENS * touch_mult)

## Sample perception in physics only, at most 20 Hz per active look finger.
## Friction scales the thumb delta and never moves a stationary camera.
func _sample_touch_aim(delta: float) -> void:
	if _look_touch_index < 0 or _pinch_dist > 0.0 or not gameplay_active or not is_instance_valid(_fps_cam):
		_touch_aim_scale = 1.0
		_aim_sample_left = 0.0
		return
	_aim_sample_left -= delta
	if _aim_sample_left > 0.0:
		return
	_aim_sample_left = 0.05
	var gun := _weapons.get_current_weapon() if is_instance_valid(_weapons) else null
	_touch_aim_scale = gun.touch_look_scale(_fps_cam.global_position, -_fps_cam.global_basis.z) if gun != null else 1.0


## _input runs before GUI input, so the claim is geometric: a press under any visible touch control belongs to that
## control, not to the look. Release and cancel (also a release outside the zone) clear the ownership by index.
func _track_look_ownership(event: InputEventScreenTouch) -> void:
	if not event.pressed or event.canceled:
		if event.index == _look_touch_index:
			_look_touch_index = -1
		return
	if _look_touch_index == -1:
		_look_touch_index = event.index
		_touch_aim_scale = 1.0
		_aim_sample_left = 0.0

## Whether a visible, touch-handling Control sits under the point: buttons, scrollers, and anything with a gui_input
## handler (the joystick, the quick slots). Plain backdrops that merely stop the mouse are not touch controls.
func _touch_on_control(pos: Vector2) -> bool:
	for node: Node in get_tree().root.find_children("*", "Control", true, false):
		var c := node as Control
		if not c.is_visible_in_tree() or c.mouse_filter != Control.MOUSE_FILTER_STOP:
			continue
		if not c.get_global_rect().has_point(pos):
			continue
		if c is BaseButton or c is ScrollContainer or c.has_method("_gui_input") or c.gui_input.has_connections():
			return true
	return false

## A finger eligible for world gestures (look / swipe / pinch): not under a HUD
## control, not blocked, and in the right (look) half of the screen. The left
## zone is the virtual joystick. Classifying ownership once here keeps HUD-origin
## presses out of swipe/pinch, so they can no longer form a look-zone pinch or a
## crouch toggle. (GAMEPLAY_AUDIT P1: HUD touches still entered pinch/swipe.)
func _world_gesture_finger(event: InputEventScreenTouch) -> bool:
	if event.position.x < get_viewport().get_visible_rect().size.x * JOY_ZONE_RATIO:
		return false
	return not _touch_on_control(event.position)

## Clears all in-flight touch/gesture state. Called on focus loss, pause/modal
## transitions and player deactivation so no held movement/fire/look survives a
## resume or a returned-to-menu (GAMEPLAY_AUDIT P1: clear gesture state on focus
## loss, pause/modal transitions and player deactivation).
func _clear_touch_state() -> void:
	_touch_pos.clear()
	_swipe_start.clear()
	_look_touch_index = -1
	_pinch_dist = 0.0
	_tap_age = 99.0
	_tap_held = false
	_jump_buffer_timer = 0.0
	_crouch_held = false
	_crouch_timer = 0.0

func _track_swipe(event: InputEventScreenTouch) -> void:
	if event.canceled:
		_swipe_start.erase(event.index)
		return
	if event.pressed:
		_swipe_start[event.index] = {"pos": event.position, "ms": Time.get_ticks_msec()}
		return
	if not _swipe_start.has(event.index):
		return
	var start: Dictionary = _swipe_start[event.index]
	_swipe_start.erase(event.index)
	var swipe: Vector2 = event.position - start["pos"]
	if int(SettingsManager.get_setting("crouch_input", 0)) == CROUCH_INPUT_DISABLED:
		return
	var height := get_viewport().get_visible_rect().size.y
	var threshold := clampf(height * 0.23, 96.0, SWIPE_CROUCH_MIN_PX)
	if swipe.y >= threshold and absf(swipe.x) <= swipe.y * SWIPE_CROUCH_SLANT \
			and Time.get_ticks_msec() - int(start["ms"]) <= SWIPE_CROUCH_MAX_MS:
		_crouch_toggled = not _crouch_toggled
		_pulse(10)

## Follows every finger down in the look zone; the moment the second one lands together with the first, the pair
## is a pinch and neither of them is a crouch swipe any more.
func _track_pinch(event: InputEventScreenTouch) -> void:
	if not event.pressed or event.canceled:
		if _touch_pos.erase(event.index):
			if _pinch_dist > 0.0 and _look_touch_index < 0 and _touch_pos.size() == 1:
				_look_touch_index = int(_touch_pos.keys()[0])
			_pinch_dist = 0.0
		return
	_pinch_dist = 0.0
	_touch_pos[event.index] = event.position
	if _touch_pos.size() != 2:
		return
	for finger: int in _touch_pos:
		if finger == event.index or not _swipe_start.has(finger):
			continue
		if Time.get_ticks_msec() - int(_swipe_start[finger]["ms"]) > PINCH_PAIR_MS:
			return
		_pinch_dist = event.position.distance_to(_touch_pos[finger])
		_swipe_start.erase(finger)
		_swipe_start.erase(event.index)
		return

## Moves a finger of the look zone and, in a pinch, zooms by how much the pair spread or closed since the last
## drag; true while the drag belongs to a pinch, so the look does not turn with it.
func _pinch_drag(event: InputEventScreenDrag) -> bool:
	if not _touch_pos.has(event.index):
		return false
	_touch_pos[event.index] = event.position
	if _pinch_dist <= 0.0:
		return false
	for finger: int in _touch_pos:
		if finger != event.index:
			var dist := event.position.distance_to(_touch_pos[finger])
			if dist > 0.0:
				_zoom_camera(dist / _pinch_dist)
				_pinch_dist = dist
			return true
	return false

func _zoom_camera(mult: float) -> void:
	if GameManager.is_playing() and is_instance_valid(_fps_cam) and _fps_cam.has_method("zoom_by"):
		_fps_cam.zoom_by(mult)

## GOLD MASTER v4: Invert Look flips only the vertical (pitch) axis — the
## conventional meaning of "invert look", not left/right.
func has_swept_beam() -> bool:
	return _swept_beam


func _reset_beam_sweep() -> void:
	_sweep_look = Vector2.ZERO
	_sweep_walk = 0.0
	_swept_beam = false
	_beam_trail = Vector2.ZERO
	_beam_sway = Vector2.ZERO
	flashlight.rotation = Vector3.ZERO
	_sync_beam_aim()


func _sync_beam_aim() -> void:
	if is_instance_valid(_fps_cam) and _fps_cam.has_method("set_pitch"):
		_fps_cam.set_pitch(_pitch)
	if is_instance_valid(flashlight_pivot) and flashlight_pivot.is_inside_tree():
		flashlight_pivot.global_rotation = Vector3(_pitch, global_rotation.y, 0.0)


func _apply_look(yaw_delta: float, pitch_delta: float) -> void:
	rotation.y += yaw_delta
	if SettingsManager != null and SettingsManager.is_look_inverted():
		pitch_delta = -pitch_delta
	var old_pitch := _pitch
	_pitch = clampf(_pitch + pitch_delta, -1.5, 1.5)
	if not _swept_beam and GameManager.is_playing() and not get_tree().paused:
		_sweep_look += Vector2(yaw_delta, _pitch - old_pitch)
		_swept_beam = _sweep_look.length_squared() >= Vector2(0.08, 0.0).length_squared()
	# Aim and interaction stay exact. Only the projected spot trails the wrist.
	if flashlight_enabled and not _ViewMotion.calm():
		_beam_trail = (_beam_trail - Vector2(pitch_delta, yaw_delta) * 0.16).limit_length(0.021)
	_sync_beam_aim()

# Use the speed at release for braking. A run used to coast longer than a walk;
# a direct stick reversal now spends the first part of its turn braking, too.
func _ease_stride(current: Vector2, target: Vector2, delta: float) -> Vector2:
	var speed := current.length()
	var desired := target.length()
	if desired < speed or current.dot(target) < 0.0:
		_braking_speed = maxf(_braking_speed, speed)
		return current.move_toward(target, _braking_speed * delta / DECEL_SEC)
	_braking_speed = 0.0
	return current.move_toward(target, desired * delta / ACCEL_SEC)


func _tick_regeneration(delta: float, health: float, maximum: float) -> void:
	# Charge only the fraction of this tick beyond the combat delay.
	_since_hurt += delta
	if _since_hurt <= _REGEN_DELAY_SEC or health <= 0.0:
		return
	if health >= maximum * 0.25:
		return
	var rank: int = SkillTreeManager.get_skill_level(&"health_regen")
	var ceiling := maximum * minf(0.25, 0.22 + 0.015 * rank)
	var elapsed := minf(delta, _since_hurt - _REGEN_DELAY_SEC)
	if health < ceiling and MetaLoop.mult("regen") > 0.0:
		heal(minf(ceiling - health, _BASE_HP_REGEN_PER_SEC * elapsed))


func _physics_process(delta: float) -> void:
	delta = clampf(delta, 0.0, 0.05) if is_finite(delta) else 0.0
	if get_tree().paused:
		return
	if _net_active:
		if not is_multiplayer_authority():
			_sync_remote(delta)
			return
		_sync_broadcast()
	if GameManager.is_playing():
		var health := hp
		if health <= 0.0 and gameplay_active:
			_die()
			return
		var maximum: float = stats.max_hp
		if health > 0.0 and health < maximum * AudioManager.LOW_HP_THRESHOLD:
			_heartbeat(health / maximum, Time.get_ticks_msec())
		_tick_regeneration(delta, health, maximum)
	_sample_touch_aim(delta)
	# A stun must count down even on frames where movement is blocked.
	# Keep it independent of the locker / scripted movement lock.
	if _in_hiding and (not is_instance_valid(_hiding_spot) or not _hiding_spot.is_inside_tree() or _hiding_spot.is_queued_for_deletion()):
		_exit_hiding(false)
	if _dodge_cooldown > 0.0:
		_dodge_cooldown -= delta
	if _strobe_cooldown > 0.0:
		_strobe_cooldown -= delta
	if _iframes > 0.0:
		_iframes -= delta
	if _damage_grace_timer > 0.0:
		_damage_grace_timer -= delta
	_stun_timer = maxf(0.0, _stun_timer - delta)
	visibility = get_visibility_scale()
	# the held mouse button fires only while the mouse is captured (a touch never captures it, and the first finger's touches are
	# emulated clicks); on a phone the attack button's own hold fires (InputService.attack_held)
	if gameplay_active and ((Input.is_action_pressed("attack") and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED) or InputService.attack_held):
		_hold_fire()
	_tick_uv(delta)
	if not can_move or _stun_timer > 0.0:
		noise_level = 0.0
		_last_motion_radius = 0.0
		_actual_planar_speed = 0.0
		_travel_hold = 0.0
		_actual_moved = false
		_dash_timer = 0.0
		velocity = Vector3.ZERO
		_safe_move(delta)
		return
	# a dead player (or one behind the victory screen) is not at the controls
	var dir_2d: Vector2 = InputService.get_move_dir() if gameplay_active else Vector2.ZERO
	_track_dodge_tap(dir_2d, delta)
	var dir: Vector3 = _view_dir(dir_2d)
	var moving: bool = dir.length_squared() > 0.0001
	var desired: State = State.IDLE

	# Handle crouch input (long press on stealth key)
	if moving:
		_resume_crouch = false
	if InputService.is_stealth_just_pressed():
		_resume_crouch = false
		_crouch_held = true
		_crouch_timer = 0.0
	if InputService.is_stealth_held():
		_crouch_timer += delta
	if InputService.is_stealth_just_released():
		_crouch_held = false
		_crouch_timer = 0.0
	_update_crouch_body(delta)

	if moving:
		if _in_hiding:
			desired = State.CROUCH
		elif _crouching:
			desired = State.CROUCH
		elif InputService.is_stealth_toggled():
			desired = State.STEALTH
		elif InputService.is_run_held(_pinch_dist > 0.0) and _can_run():
			desired = State.RUN
		else:
			desired = State.WALK

	if desired == State.RUN and not _can_run():
		desired = State.WALK

	if desired != current_state:
		change_state(desired)

	var speed: float = _speed_for(current_state)
	var im := InventoryManager
	var weight_ratio := 0.0
	if im:
		var cap = im.stats.get("capacity_kg") if im.stats else 40.0
		weight_ratio = clampf(im.current_weight / float(cap), 0.0, 1.0)
	var overload_noise_penalty := 0.3 if weight_ratio > 0.875 else 0.0
	var speed_noise := 0.0
	match current_state:
		State.STEALTH: speed_noise = 0.3
		State.WALK: speed_noise = 0.4
		State.RUN: speed_noise = 0.8
		State.CROUCH: speed_noise = 0.4 * CROUCH_NOISE_MULT  # GDD.md:69 (G07): walk noise x0.3
		_: speed_noise = 0.0
	# PLAN.md Stage 3 / GAME_AUDIT/arena design audit P1: silent_steps only
	# ever discounted noise_radius below, which feeds EventBus.noise_emitted
	# - a signal with zero listeners repo-wide. The value monsters actually
	# read is noise_level (base_monster.gd get_noise_level()), which never
	# got the skill's reduction. Apply it here instead, to speed_noise only
	# (an overloaded backpack still jingles regardless of footwork).
	var stealth_lvl: int = SkillTreeManager.get_skill_level(&"silent_steps") if SkillTreeManager else 0
	speed_noise *= (1.0 - 0.15 * stealth_lvl) * MetaLoop.mult("noise")
	var noise_radius: float = 0.0
	match current_state:
		State.STEALTH: noise_radius = 1.0
		State.WALK: noise_radius = 3.0
		State.RUN: noise_radius = 8.0
		State.CROUCH: noise_radius = 0.5
		_: noise_radius = 0.0
	var weight_speed_mult := 1.0 - weight_ratio * 0.5
	var crouch_speed_mult := CROUCH_SPEED_MULT if current_state == State.CROUCH else 1.0
	var final_speed: float = speed * weight_speed_mult * crouch_speed_mult
	# Preserve the virtual stick's throw: feathering it should not snap to a full walk.
	var planar := dir.normalized() * final_speed * minf(1.0, dir_2d.length()) if moving else Vector3.ZERO
	if _dash_timer > 0.0:
		_dash_timer -= delta
		planar = _dash_dir * DODGE_DASH_SPEED
	if _dash_timer <= 0.0 and is_on_floor():
		var eased := _ease_stride(Vector2(velocity.x, velocity.z), Vector2(planar.x, planar.z), delta)
		velocity = Vector3(eased.x, velocity.y, eased.y)
	else:
		velocity = Vector3(planar.x, velocity.y, planar.z)
	if is_on_floor():
		_coyote_timer = coyote_time
		_was_on_floor = true
		if global_position.y >= 0.0 and not bool(get_meta(&"inside_well", false)):
			_last_grounded_pos = global_position
		_airborne_sec = 0.0
	else:
		_coyote_timer -= delta
		_airborne_sec += delta
	if Input.is_action_just_pressed("jump"):
		_jump_buffer_timer = jump_buffer_time
	else:
		_jump_buffer_timer -= delta
	if _jump_buffer_timer > 0.0 and _coyote_timer > 0.0:
		velocity.y = jump_velocity
		_crouch_toggled = false
		ProgressTracker.jumps += 1
		_coyote_timer = 0.0
		_jump_buffer_timer = 0.0
	velocity += get_gravity() * delta
	var stride_start := global_position
	var intended_travel := Vector2(velocity.x, velocity.z).length() * delta
	_safe_move(delta)
	var travel := 0.0
	var raw_horiz := 0.0
	var displacement := global_position - stride_start
	raw_horiz = Vector2(displacement.x, displacement.z).length()
	if is_on_floor():
		# The guard can call move_and_slide several times. Count the full
		# stride, but never a recovery teleport or a push from a wall.
		travel = minf(intended_travel, raw_horiz)
		if not _swept_beam and moving and GameManager.is_playing() and not UIManager.is_hud_blocked():
			_sweep_walk += clampf(displacement.dot(dir.normalized()), 0.0, travel)
			_swept_beam = _sweep_walk >= 0.5
		ProgressTracker.distance += travel
	# PHYS-P1-04: Measure post-solve planar speed so wall-running emits 0 phantom noise/dust/full run drain.
	_last_travel = travel
	_last_set_vel = velocity
	_actual_planar_speed = travel / maxf(delta, 0.0001)
	if _actual_planar_speed > 0.25:
		_travel_hold = 0.05
	else:
		_travel_hold = 0.0
	_actual_moved = moving and (_actual_planar_speed > 0.25 or _travel_hold > 0.0)
	if _actual_moved:
		noise_level = speed_noise + overload_noise_penalty
	else:
		noise_level = 0.0
	_motion_noise_left -= delta
	if _actual_moved and noise_radius > 0.0 and (_motion_noise_left <= 0.0 or noise_radius > _last_motion_radius):
		_motion_noise_left = 0.1
		EventBus.noise_emitted.emit(Vector2(global_position.x, global_position.z), noise_radius)
	_last_motion_radius = noise_radius if _actual_moved else 0.0
	_check_fall_recovery()

	var in_fps := _is_fps_view()
	if moving:
		# В FPS-виде поворотом владеет обзор (мышь/палец); доворачивать корпус к
		# направлению движения нужно только в виде от третьего лица.
		if not in_fps:
			var target_angle: float = atan2(-dir.x, -dir.z)
			# Winnability: мягче доворачиваем корпус (12 -> 2 рад/с) — иначе
			# доворот пересиливал ввод обзора (мышь/_apply_look), и в бою с
			# Архитектором фонарь с хитбоксом уезжали в сторону от цели.
			rotation.y = lerp_angle(rotation.y, target_angle, 2.0 * delta)
		pivot.rotation.y = 0.0
		look_dir = Vector3(dir.x, 0, dir.z).normalized()
		_walk_t += travel * 0.5
		if enable_walk_sway and not in_fps:
			var sway := sin(_walk_t * 8.0) * 0.04
			torso.rotation.z = sway
			left_arm.rotation.x = sin(_walk_t * 8.0) * 0.15
			right_arm.rotation.x = sin(_walk_t * 8.0 + PI) * 0.15
			left_leg.rotation.x = sin(_walk_t * 8.0 + PI) * 0.1
			right_leg.rotation.x = sin(_walk_t * 8.0) * 0.1
	else:
		_walk_t = 0.0
		if enable_walk_sway and not in_fps:
			torso.rotation.z = 0.0
			left_arm.rotation.x = 0.0
			right_arm.rotation.x = 0.0
			left_leg.rotation.x = 0.0
			right_leg.rotation.x = 0.0
	if _fps_cam and is_instance_valid(_fps_cam):
		if _fps_cam.has_method("set_pitch"):
			_fps_cam.set_pitch(_pitch)
		if _fps_cam.has_method("set_running"):
			_fps_cam.set_running(current_state == State.RUN)
	# Один пивот для света, конуса, пыли и «фонаря в руке» — иначе они смотрят врозь.
	flashlight_pivot.global_rotation = Vector3(_pitch, global_rotation.y, 0.0)
	human_body.visible = enable_human_body and not in_fps
	if backpack_node != null:
		backpack_node.visible = false

	# A hidden, switched-off beam must not flash back into existence during
	# the last frames of its fade (or reveal unlit cells on the map).
	_beam_ramp = move_toward(_beam_ramp, 1.0 if flashlight_enabled else 0.0, delta * 14.0)
	flashlight.visible = _beam_ramp > 0.0 and (flashlight_enabled or flashlight.visible)
	if not flashlight.visible and is_instance_valid(_near_spill):
		_near_spill.visible = false
		_near_spill.light_energy = 0.0
	var beam_target := _normal_beam_angle * (FLASHLIGHT_FOCUS_SCALE if is_beam_focused() else 1.0)
	if not is_equal_approx(_beam_core_angle, beam_target):
		var angle := lerpf(_beam_core_angle, beam_target, 1.0 - exp(-22.0 * delta))
		_beam_core_angle = beam_target if is_equal_approx(angle, beam_target) else angle
		refresh_flashlight_optics()
	_settle_beam(delta, travel, in_fps)
	_update_flashlight_near_field(delta)
	_update_low_battery_flicker()
	# Конус — вид от третьего лица; из глаз он превращается в засвет во весь экран.
	cone.visible = flashlight_enabled and cone_amber_ok and not in_fps
	dust.emitting = flashlight_enabled

	if _actual_moved and enable_footstep_dust and _footstep_dust_node:
		if not _footstep_dust_node.emitting:
			_footstep_dust_node.emitting = true
	elif _footstep_dust_node:
		_footstep_dust_node.emitting = false

	if _actual_moved and enable_step_sound and is_on_floor():
		_step_distance += travel
		if _step_distance >= STRIDE_M:
			_step_distance = fmod(_step_distance, STRIDE_M)
			_emit_footstep(weight_ratio)
	else:
		_step_distance = STRIDE_M * 0.5

	_update_stamina(delta, weight_ratio, _actual_moved)
	_update_battery(delta)

	_tick_attack(delta)
	if _combo_timer > 0.0:
		_combo_timer -= delta
	else:
		if _combo_count > 0 and not _chain_landed:
			EventBus.combo_chain_broken.emit()
		_combo_count = 0
		_combo_break = false
		_chain_landed = false

func compute_velocity(dir_2d: Vector2, state: State = State.WALK) -> Vector3:
	var dir: Vector3 = Vector3(dir_2d.x, 0, dir_2d.y)
	if dir.length_squared() < 0.0001:
		return Vector3.ZERO
	var spd: float = _speed_for(state)
	return dir.normalized() * spd

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if _footstep_dust_node and is_instance_valid(_footstep_dust_node):
			_footstep_dust_node.queue_free()
	elif what in [NOTIFICATION_PAUSED, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST]:
		_cancel_pulses()
		_clear_touch_state()

func _speed_for(state: State) -> float:
	var base: float
	match state:
		State.RUN: base = stats.run_speed
		State.STEALTH:
			base = stats.stealth_speed
			# docs/DESIGN_AUDIT_ARENA.md P2 quiet_pace: +10%/level, STEALTH only,
			# applied once before status/weight modifiers below.
			var quiet_lvl: int = SkillTreeManager.get_skill_level(&"quiet_pace") if SkillTreeManager else 0
			base *= 1.0 + 0.10 * quiet_lvl
		State.WALK: base = stats.walk_speed
		State.CROUCH: base = stats.walk_speed
		_: base = 0.0
	return base * (status_fx.speed_multiplier() if status_fx else 1.0)

## docs/DESIGN_AUDIT_ARENA.md P2 low_profile: base_monster.gd reads this to
## gate the sight-range reduction (sneaking + flashlight off only).
func is_sneaking() -> bool:
	return _crouching or current_state == State.STEALTH or current_state == State.CROUCH

## Settings > Crouch Input: Long Press (hold the key), Button (crouch while it is down), Disabled; a swipe down also toggles it.
func _crouch_wanted() -> bool:
	var mode := int(SettingsManager.get_setting("crouch_input", 0))
	if mode == CROUCH_INPUT_DISABLED:
		return false
	return _resume_crouch or _crouch_toggled or (_crouch_held and (mode == CROUCH_INPUT_BUTTON or _crouch_timer > CROUCH_HOLD_SEC))

## The body follows the crouch key: the capsule shrinks with its feet on the ground, the eye lowers smoothly, and
## a low ceiling keeps the player crouched until there is room to stand.
func _update_crouch_body(delta: float) -> void:
	var want := _crouch_wanted()
	if want != _crouching and (want or _has_headroom()):
		_crouching = want
		var shape := ($CollisionShape3D as CollisionShape3D)
		var height := CROUCH_CAPSULE_HEIGHT if _crouching else STAND_CAPSULE_HEIGHT
		(shape.shape as CapsuleShape3D).height = height
		shape.position.y = -(STAND_CAPSULE_HEIGHT - height) * 0.5
	_resolve_camera()
	if _fps_cam != null and "fps_eye_height" in _fps_cam:
		if _landing_drop > 0.0:
			_landing_drop = move_toward(_landing_drop, 0.0, delta * 0.55)
			if _ViewMotion.calm():
				_landing_drop = 0.0
		var eye := _stand_eye_height - (CROUCH_EYE_DROP if _crouching else 0.0) - _landing_drop
		_fps_cam.fps_eye_height = lerpf(_fps_cam.fps_eye_height, eye, clampf(EYE_LERP_SPEED * delta, 0.0, 1.0))
		flashlight_pivot.position.y = _fps_cam.fps_eye_height - TORCH_BELOW_EYE
		# In a shaft the wall is an arm away and a lamp held at the side lights the corner: there it shines from the eye.
		var to_eye := Vector3(-flashlight_pivot.position.x, TORCH_BELOW_EYE, 0.0) if get_meta(&"inside_well", false) else Vector3.ZERO
		flashlight.position = flashlight.position.lerp(to_eye, clampf(EYE_LERP_SPEED * delta, 0.0, 1.0))

## Full standing-capsule clearance check (excludes own RID) so off-axis low canopies never clip on stand-up.
func _has_headroom() -> bool:
	var cs_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	var rad := 0.33
	if cs_node != null and cs_node.shape is CapsuleShape3D:
		rad = maxf(0.08, (cs_node.shape as CapsuleShape3D).radius - 0.02)
	if _headroom_query == null or _headroom_shape == null:
		_headroom_shape = CapsuleShape3D.new()
		_headroom_query = PhysicsShapeQueryParameters3D.new()
		_headroom_query.shape = _headroom_shape
		_headroom_query.collision_mask = 1
		_headroom_query.exclude = [get_rid()]
	_headroom_shape.radius = rad
	_headroom_shape.height = maxf(rad * 2.0 + 0.05, STAND_CAPSULE_HEIGHT - 0.25 + STAND_CLEARANCE)
	_headroom_query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3.UP * (0.125 + STAND_CLEARANCE * 0.5))
	return get_world_3d().direct_space_state.intersect_shape(_headroom_query, 1).is_empty()

# The model and beam follow the same feet. Blocking against a wall adds no sway.
func view_stride() -> Vector3:
	var vel_override := Vector2(velocity.x - _last_set_vel.x, velocity.z - _last_set_vel.z).length_squared() > 0.04
	var raw_speed := Vector2(velocity.x, velocity.z).length() if vel_override else _actual_planar_speed
	var speed := raw_speed if is_on_floor() else 0.0
	return Vector3(_walk_t * 8.0, clampf(speed / 4.0, 0.0, 1.0), 1.0 if (current_state == State.RUN and _actual_moved) else 0.0)


func _settle_beam(delta: float, travel: float, first_person: bool) -> void:
	if not first_person or not flashlight_enabled or _ViewMotion.calm() or _uv_on:
		_beam_trail = Vector2.ZERO
		_beam_sway = Vector2.ZERO
		flashlight.rotation = Vector3.ZERO
		return
	# One stride every 4 radians/metre, breathing at the camera's 1.6 rad/s.
	# Use real ground travel so pressing against a wall does not pump the light.
	_breath_phase = fmod(_breath_phase + delta * 1.6, TAU)
	var step := _walk_t * 8.0
	var weight := clampf(travel / maxf(0.001, delta * 4.0), 0.0, 1.0)
	var sway := Vector2(sin(step) * 0.0045, sin(step * 0.5) * 0.0055) * weight
	sway.x += sin(_breath_phase) * 0.0022
	_beam_sway = _beam_sway.lerp(sway, 1.0 - exp(-delta * 19.0))
	_beam_trail *= exp(-delta * 17.0)
	var offset := (_beam_sway + _beam_trail) * (0.35 if is_beam_focused() else 1.0)
	flashlight.rotation = Vector3(offset.x, offset.y, 0.0)


## Reapply on mode/angle changes only. During focus, fade the spill
## continuously with the same easing as the core instead of snapping.
func refresh_flashlight_optics() -> void:
	var focus := _normal_beam_angle * FLASHLIGHT_FOCUS_SCALE
	var spread := 0.0 if _uv_on else smoothstep(focus, _normal_beam_angle, _beam_core_angle)
	# Compress the remaining margin as the core is upgraded. Every rank
	# remains visibly wider without crossing the spot shadow projection limit.
	var margin := clampf((FLASHLIGHT_MAX_ANGLE - _normal_beam_angle) / (FLASHLIGHT_MAX_ANGLE - FLASHLIGHT_ANGLE), 0.0, 1.0)
	flashlight.spot_angle = _beam_core_angle + FLASHLIGHT_SPILL_DEG * margin * spread
	flashlight.spot_angle_attenuation = lerpf(FLASHLIGHT_ACROSS_FOCUSED, FLASHLIGHT_ACROSS, spread)
	flashlight.spot_attenuation = FLASHLIGHT_ALONG


func is_beam_focused() -> bool:
	return flashlight_enabled and HorrorTension.get_flashlight_beam_multiplier() > 1.0

## The HUD and enemy sight sensors use the same signature.
func get_visibility_scale() -> float:
	if _in_hiding:
		return 0.0
	var v: float = 1.0
	if not flashlight_enabled:
		v *= VISIBILITY_FLASHLIGHT_OFF
	elif is_beam_focused():
		v *= 1.4
	if current_state == State.RUN:
		v *= VISIBILITY_RUN
	elif _crouching or current_state == State.CROUCH:
		v *= CROUCH_VISIBILITY_MULT
	return v

## Публичный вход для статусов НА игрока (укус, коготь, ожог) — см. base_monster.gd.
func apply_status(status: int, duration: float, dps: float = 0.0, power: float = 0.0) -> void:
	if status_fx:
		status_fx.apply(status, duration, dps, power)

func change_state(new_state: State) -> void:
	if new_state == current_state:
		return
	_exit_state(current_state)
	current_state = new_state
	_enter_state(current_state)

func _exit_state(s: State) -> void:
	match s:
		State.STEALTH:
			EventBus.player_stealth_changed.emit(false)

func _enter_state(s: State) -> void:
	match s:
		State.STEALTH:
			EventBus.player_stealth_changed.emit(true)

func _can_run() -> bool:
	return stamina > 0.0 and not _winded

func _update_stamina(delta: float, weight_ratio: float = 0.0, moving_sprint: bool = true) -> void:
	var prev := stamina
	var maximum: float = stats.stamina_max
	var remaining := prev
	if current_state == State.RUN and moving_sprint:
		var drain_mult := 1.0 + weight_ratio * 0.5
		remaining = maxf(0.0, prev - stats.stamina_drain_per_sec * drain_mult * delta)
	elif prev == maximum and not _winded:
		return
	else:
		remaining = minf(maximum, prev + stats.stamina_regen_per_sec * 0.88 * MetaLoop.mult("stamina_regen") * delta)
	if remaining != prev:
		stamina = remaining
	if stamina <= 0.0:
		_winded = true
	elif _winded and remaining >= maximum * RUN_RESUME_FRACTION:
		_winded = false
	if remaining != prev and (absf(remaining - prev) > 0.01 or remaining == 0.0 or remaining == maximum):
		EventBus.player_stamina_changed.emit(remaining / maxf(maximum, 0.001))


var _last_battery_ratio: float = -1.0

func _report_battery_drain(charge: float, capacity: float) -> void:
	var ratio := charge / maxf(capacity, 0.001)
	if absf(ratio - _last_battery_ratio) >= 0.001 or (ratio != _last_battery_ratio and (ratio == 0.0 or ratio == 1.0)):
		_last_battery_ratio = ratio
		EventBus.player_battery_changed.emit(ratio)

func _update_battery(delta: float) -> void:
	# E13: a screen over the world (inventory, map, journal, workbench) does not stop it, so the light keeps burning
	# behind it; only a state that stops the world (menu, pause, death, victory) holds the battery.
	if not gameplay_active or get_tree().paused or not GameManager.is_playing():
		return
	if LightGrid.is_lit(global_position, 0.3):
		var old_charge := battery
		var capacity := battery_max
		var new_charge := clampf(old_charge + OFFLINE_RECHARGE_PER_SEC * delta, 0.0, capacity)
		if new_charge != old_charge:
			battery = new_charge
		if GameplayDirector != null:
			GameplayDirector.warmth = clampf(GameplayDirector.warmth + OFFLINE_WARMTH_PER_SEC * delta, 0.0, 100.0)
		_report_battery_drain(new_charge, capacity)
		_sync_battery_power(new_charge)
		return
	if not flashlight_enabled:
		return
	# Модификатор NG+ "long_night": battery 0.8 = на 20% меньше света с
	# элемента, то есть ручка делит запас, а значит умножает расход.
	var batt_mult: float = NewGamePlus.get_modifier_multiplier("battery")
	var drain: float = BATTERY_DRAIN_PER_SEC / batt_mult if batt_mult > 0.0 else BATTERY_DRAIN_PER_SEC
	drain *= SettingsManager.difficulty_scale("battery_drain")
	drain *= 1.0 - _flashlight_drain_cut
	drain *= _shop_flashlight_drain_mult() * MetaLoop.mult("battery")
	if is_beam_focused():
		drain *= 2.0
	if _uv_on:
		drain *= UV_BATTERY_DRAIN_MULT * MetaLoop.mult("uv_drain")
	var charge_limit := battery_max
	var remaining := clampf(battery - drain * delta, 0.0, charge_limit)
	battery = remaining
	_report_battery_drain(remaining, charge_limit)
	_sync_battery_power(remaining)

func _apply_flashlight_visuals(on: bool, sync_rig: bool = true) -> void:
	if is_instance_valid(flashlight):
		flashlight.visible = on
	if is_instance_valid(dust):
		dust.emitting = on
	if is_instance_valid(cone) and not on:
		cone.visible = false
	if is_instance_valid(_near_spill):
		_near_spill.visible = on and battery > 0.0 and _beam_ramp > 0.01
		if not _near_spill.visible:
			_near_spill.light_energy = 0.0
	if sync_rig and not on and is_inside_tree():
		var hands := get_tree().root.find_child("FirstPersonHandsRig", true, false)
		if hands != null and hands.has_method("sync_blackout_now"):
			hands.call("sync_blackout_now")
		for e: Node in get_tree().get_nodes_in_group("enemies"):
			if is_instance_valid(e) and "_rig" in e:
				var er: Variant = e.get("_rig")
				if er != null and er.has_method("sync_blackout_now"):
					er.call("sync_blackout_now", true)

func _sync_battery_power(charge: float = battery) -> void:
	# A recharge is not a tap: it must never arm Overdrive, vibrate the
	# phone or override an intentional switch-off.
	if _light_died and charge > 0.0:
		_light_died = false
		flashlight_enabled = true
		_beam_ramp = 1.0
		_apply_flashlight_visuals(true)
		_publish_flashlight_state()
	elif charge <= 0.0 and flashlight_enabled:
		flashlight_enabled = false
		_light_died = true
		_beam_ramp = 0.0
		_apply_flashlight_visuals(false)
		_publish_flashlight_state()
	elif charge <= 0.0 and is_instance_valid(_near_spill):
		_near_spill.visible = false
		_near_spill.light_energy = 0.0

# One shared motor. Incidental feedback yields to a pending network signature.
func _can_pulse() -> bool:
	return OS.has_feature("mobile") and SettingsManager.haptics_enabled() \
		and self == GameManager.player and gameplay_active and GameManager.is_playing() \
		and is_inside_tree() and not is_queued_for_deletion() and not get_tree().paused


func _pulse(milliseconds: int) -> void:
	if _pending_pulse_ms == 0 and _can_pulse():
		_try_pulse(milliseconds)


func _try_pulse(milliseconds: int, gap_ms: int = 0) -> bool:
	var frame := Engine.get_process_frames()
	if frame == _last_pulse_frame or Time.get_ticks_usec() < _next_pulse_us:
		return false
	_last_pulse_frame = frame
	Input.vibrate_handheld(milliseconds)
	_next_pulse_us = Time.get_ticks_usec() + 1000 * maxi(PULSE_COOLDOWN_MS, milliseconds + gap_ms)
	return true


func _priority_pulse(milliseconds: int, full: bool = false) -> void:
	# Hurt and network cues outrank hit taps. FULL wins even if the lamp is still queued.
	if not _can_pulse() or (_pending_pulse_ms > 0 and not _hit_pending and not full):
		return
	_hit_pending = false
	_pending_pulse_ms = milliseconds
	_full_tail_pending = full
	set_process(true)
	_advance_pulses()


func _process(_delta: float) -> void:
	_advance_pulses()


# Retry a busy first slot. FULL's 110 ms of silence start AFTER its first
# 18 ms pulse, independent of hit-stop, slow motion and render frame rate.
func _advance_pulses() -> void:
	if not _can_pulse() or _pending_pulse_ms == 0:
		_cancel_pulses()
	elif _try_pulse(_pending_pulse_ms, FULL_GAP_MS if _full_tail_pending else 0):
		if _full_tail_pending:
			_pending_pulse_ms = FULL_SECOND_MS
			_full_tail_pending = false
		else:
			_cancel_pulses()


func _on_haptics_setting(key: String, value: Variant) -> void:
	if key == "haptics" and not value:
		_cancel_pulses()


func _cancel_pulses() -> void:
	set_process(false)
	_pending_pulse_ms = 0
	_full_tail_pending = false
	_hit_pending = false


func _heartbeat(ratio: float, now_ms: int) -> void:
	if ratio <= 0.0 or ratio >= AudioManager.LOW_HP_THRESHOLD or now_ms < _next_heartbeat_ms:
		return
	_next_heartbeat_ms = now_ms + int(lerpf(980.0, 1450.0, ratio / AudioManager.LOW_HP_THRESHOLD))
	if _since_hurt >= 0.3 and not InputService.attack_held:
		_pulse(8)


func _pickup_pulse(_id: StringName, _amount: int) -> void:
	if not UIManager.is_hud_blocked():
		_pulse(14)


func _relay_pulse() -> void:
	# The fourth coil also ignites the street. Reserve that beat for the lamp.
	if Wave2Flow.parts_collected() != 4:
		_priority_pulse(18)


func _lamp_pulse(_id: String) -> void:
	_priority_pulse(38)


func _switch_pulse(_id: StringName, _district: StringName) -> void:
	_pulse(28)


func _fusebox_pulse(_district_index: int) -> void:
	_priority_pulse(FULL_FIRST_MS, true)


func _light_audio_ready() -> bool:
	return gameplay_active and GameManager.is_playing() and not get_tree().paused \
		and (_light_input_seen or InputService.has_player_acted()) \
		and AudioManager.is_unlocked() and AudioManager.has_voice_room()


func _publish_flashlight_state(switch_pressed: bool = false) -> void:
	# Keep the HUD, hand rig and challenges synchronized on spawn, restore and
	# battery changes. Only a real switch press belongs to the shared click
	# listener; it already owns both shipped samples and the capped SFX pool.
	var state := EventBus.flashlight_state_changed
	var click := AudioManager._on_flashlight_toggled
	var quiet := (not switch_pressed or not _light_audio_ready()) and state.is_connected(click)
	if quiet:
		state.disconnect(click)
	state.emit(flashlight_enabled)
	if quiet and not state.is_connected(click) and AudioManager.is_inside_tree():
		state.connect(click)


func toggle_flashlight() -> void:
	if battery <= 0.0:
		var was_on := flashlight_enabled
		flashlight_enabled = false
		_beam_ramp = 0.0
		_apply_flashlight_visuals(false)
		if was_on:
			_publish_flashlight_state()
		var now := Time.get_ticks_msec()
		if gameplay_active and GameManager.is_playing() and now >= _next_empty_light_ms:
			_next_empty_light_ms = now + 2400
			EventBus.inventory_notice.emit(LocalizationManager.t("HUD_BATTERY_LOW"))
			_pulse(24)
		return
	_light_died = false
	flashlight_enabled = not flashlight_enabled
	var tactile_ms := 12
	## Same physical button, double tap: Overdrive Pulse. No new HUD control,
	## real 18% battery cost + 4 s dim, so the risk/reward dilemma is live.
	var tension := get_node_or_null("/root/HorrorTension")
	if tension != null:
		var result: Dictionary = tension.call("register_flashlight_tap", global_position, battery)
		if bool(result.get("triggered", false)):
			flashlight_enabled = true
			tactile_ms = 32
			consume_battery(float(result.get("battery_cost", 0.0)))
			EventBus.inventory_notice.emit(LocalizationManager.t("HUD_OVERDRIVE_READY"))
	if not flashlight_enabled:
		_beam_ramp = 0.0
	_apply_flashlight_visuals(flashlight_enabled)
	_publish_flashlight_state(true)
	_pulse(tactile_ms)

func get_noise_level() -> float:
	return noise_level

func take_damage(amount: float, _src_pos: Vector3 = Vector3.ZERO, _type: EnemyRosterData.DamageType = EnemyRosterData.DamageType.BLUNT) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	if _net_active and not is_multiplayer_authority():
		# Урон по puppet-копии: переслать владельцу, локально не применять
		# (иначе HP затрётся синком, а HUD/game_over сработают на чужой машине).
		_request_player_damage.rpc_id(get_multiplayer_authority(), clampf(amount, 0.0, 200.0))
		return
	## _iframes counted down since dodge granted it but nothing ever read it
	## back — dodging through an attack never actually avoided the hit.
	## Found chasing the boss fight: revive_player() dropped the player back
	## in front of the Architect at half HP with no grace window, so the
	## very next energy ball (every ~2-3s) killed them again — a loop that
	## ate the whole 240s deadline. grant_iframes() below feeds both cases.
	if _iframes > 0.0 or GameManager.is_win() or hp <= 0.0:  # a dead player is not killed a second time (deaths were counted per hit)
		return
	# Winnability: «mercy i-frames» — после попадания 0.8 с неуязвимости.
	# В P3 Архитектора милли + луч + сферы + тени били по 3-4 хита в секунду
	# (до 48 урона/с), и никакой реген не спасал от мгновенной смерти.
	# Separate mechanism from _iframes above: this one triggers automatically
	# on every hit taken, where _iframes is only granted by dodge/revive.
	if _damage_grace_timer > 0.0:
		return
	_since_hurt = 0.0
	_damage_grace_timer = _DAMAGE_GRACE_SEC
	_note_attacker(_src_pos)
	# Winnability: кап одиночного удара. В бою с Архитектором связка
	# «милли 40 + сферы по 20» без уклонений уходила в спираль смертей;
	# 12 урона за хит оставляет давление, но даёт шанс выстоять вплотную.
	amount = minf(amount, HIT_CAP * SettingsManager.difficulty_scale("damage_cap") * NewGamePlus.get_enemy_damage_multiplier()) / SettingsManager.difficulty_scale("player_hp")  # Easy: 50% more health, as damage taken
	hp = clampf(hp - amount, 0.0, stats.max_hp)
	AudioManager.play_sound_3d(preload("res://assets/audio/sfx/sfx_hurt.ogg"), global_position, -4.0)
	EventBus.player_health_changed.emit(hp / stats.max_hp)
	if _src_pos != Vector3.ZERO:
		EventBus.player_damage_direction.emit(amount, _src_pos)  # 3.15 — индикатор направления урона
	EventBus.player_damaged.emit(amount)
	_priority_pulse(55)

	if hp <= 0.0:
		_die()


func _die() -> void:
	gameplay_active = false
	_clear_touch_state()
	EventBus.game_over.emit()


## The nearest monster to where the hit came from is the cause shown if this was the last one.
const ATTACKER_REACH: float = 4.0

func _note_attacker(src_pos: Vector3) -> void:
	if src_pos == Vector3.ZERO:
		return
	var nearest: Node3D = null
	for m in get_tree().get_nodes_in_group("monsters"):
		if nearest == null or m.global_position.distance_to(src_pos) < nearest.global_position.distance_to(src_pos):
			nearest = m
	if nearest != null and nearest.global_position.distance_to(src_pos) <= ATTACKER_REACH and "monster_id" in nearest:
		ProgressTracker.last_hit_by = nearest.monster_id

@rpc("any_peer", "reliable")
func _request_player_damage(amount: float) -> void:
	if not is_multiplayer_authority():
		return
	if multiplayer.get_remote_sender_id() != 1:
		return # урон транслирует только сервер
	take_damage(clampf(amount, 0.0, 200.0), Vector3.ZERO, EnemyRosterData.DamageType.BLUNT)

func heal(amount: float) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	if _net_active and not is_multiplayer_authority():
		return # puppet не лечим: владелец лечится на своей машине, hp придёт синком
	hp = clampf(hp + amount, 0.0, stats.max_hp)
	EventBus.player_health_changed.emit(hp / stats.max_hp)

const _EffectPool := preload("res://scripts/effects/vfx_pool.gd")
const _ViewMotion := preload("res://scripts/weapons/viewmodel_motion.gd")
const _PICKUP_MESHES := preload("res://scripts/art/pickup_meshes.gd")

func _safe_move(delta: float) -> void:
	var incoming := velocity
	var horiz := Vector3(incoming.x, 0.0, incoming.z)
	safe_margin = maxf(safe_margin, 0.045)
	if (collision_mask & 1) == 0:
		collision_mask |= 1
	# P1-A3-05: True swept up-forward-down capsule step-up with exact ray floor height (<= 0.24 m).
	# Fixes 44/60 curb stalls caused by rounded capsule bottom hitting 90-degree curb corners (normal.y ~ 0.63).
	var was_floor := is_on_floor()
	var step_dist := horiz.length() * maxf(delta, 1.0 / 60.0)
	if was_floor and horiz.length_squared() > 0.04 and step_dist > 0.001:
		var fwd_dir := horiz.normalized()
		var step_hit := KinematicCollision3D.new()
		# Pass explicit safe_margin so test_move matches move_and_slide() stop distance (fixes school/industrial curb dead-zone!).
		if test_move(global_transform, fwd_dir * maxf(step_dist, 0.10), step_hit, safe_margin) and step_hit.get_normal().y < 0.72:
			var max_step := 0.24
			if not test_move(global_transform, Vector3.UP * max_step, null, safe_margin):
				var lifted := global_transform
				lifted.origin.y += max_step
				var adv_probe := fwd_dir * maxf(step_dist, 0.14)
				if not test_move(lifted, adv_probe, null, safe_margin):
					var cs_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
					var cap_half := 0.8
					var cs_center_y := global_position.y
					if cs_node != null and cs_node.shape is CapsuleShape3D:
						cap_half = (cs_node.shape as CapsuleShape3D).height * 0.5
						cs_center_y = cs_node.global_position.y
					var feet_y := cs_center_y - cap_half
					var hit_pt := step_hit.get_position()
					var ray_xz := Vector2(hit_pt.x, hit_pt.z) + Vector2(fwd_dir.x, fwd_dir.z) * 0.08
					var ray := PhysicsRayQueryParameters3D.create(
						Vector3(ray_xz.x, feet_y + max_step + 0.06, ray_xz.y),
						Vector3(ray_xz.x, feet_y - 0.05, ray_xz.y),
						1,
						[get_rid()]
					)
					var rh := get_world_3d().direct_space_state.intersect_ray(ray)
					if not rh.is_empty() and (rh["normal"] as Vector3).y >= 0.72:
						var rise := (rh["position"] as Vector3).y - feet_y
						if rise >= 0.015 and rise <= max_step:
							var lift_exact := rise + 0.015
							if not test_move(global_transform, Vector3.UP * lift_exact, null, safe_margin):
								global_position.y += lift_exact
								var carry := fwd_dir * maxf(step_dist, 0.06)
								if not test_move(global_transform, carry, null, safe_margin):
									global_position += carry
	if _collision_guard != null and is_instance_valid(_collision_guard):
		_collision_guard.move_guarded(self, velocity, delta)
	else:
		move_and_slide()
	# Single unified landing dip (<= 0.08 m, <= 0.20 s) is owned by camera_follow_3d.gd.
	_landing_drop = 0.0
	incoming.y = 0.0
	if incoming.length_squared() < 0.25:
		return
	for i in get_slide_collision_count():
		var slide := get_slide_collision(i)
		var other := slide.get_collider() as RigidBody3D
		if other != null and other.is_in_group(&"physics_props"):
			var normal := slide.get_normal()
			normal.y = 0.0
			if normal.length_squared() > 0.25:
				normal = normal.normalized()
				other.nudge(-normal * maxf(0.0, -incoming.dot(normal)))

func get_battery() -> float:
	return battery

func consume_battery(amount: float) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	battery = clampf(battery - amount, 0.0, battery_max)
	EventBus.player_battery_changed.emit(battery / battery_max)
	_sync_battery_power()

func add_battery(amount: float) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	battery = clampf(battery + amount, 0.0, battery_max)
	EventBus.player_battery_changed.emit(battery / battery_max)
	_sync_battery_power()

## Use is dispatched once by the inventory, before it releases the reserved
## copy. The post-commit signal is feedback, not a second gameplay handler.
func try_use_inventory_item(data: ItemData) -> bool:
	if not gameplay_active or not is_inside_tree() or is_queued_for_deletion() or not GameManager.is_playing() or get_tree().paused:
		return false
	if _net_active and not is_multiplayer_authority():
		return false
	match data.id:
		&"lockpick":
			return not _in_hiding and not get_meta(&"inside_well", false) and _pick_supply_lock()
		&"noise_bomb":
			return not _in_hiding and not get_meta(&"inside_well", false) and _throw_noise_bomb()
		&"firework", &"molotov":
			return not _in_hiding and not get_meta(&"inside_well", false) and _throw_tactical_item(data.id)
		&"makeshift_lamp":
			return not _in_hiding and not get_meta(&"inside_well", false) and _place_lamp()
		&"rag_cloth":
			var wiper := get_tree().get_first_node_in_group(&"lens_wiper") as RainLensWipeDirector
			return wiper != null and wiper.start_wipe()
		&"serum":
			if stats == null or hp <= 0.0 or hp >= float(stats.max_hp):
				return false
			hp = float(stats.max_hp)
			return true
	if not is_finite(data.effect_value) or data.effect_value <= 0.0:
		return false
	match data.effect:
		ItemData.Effect.HEAL:
			var before := hp
			if stats == null or before <= 0.0 or before >= float(stats.max_hp):
				return false
			hp = before + data.effect_value
			return hp > before
		ItemData.Effect.RECHARGE:
			var before := battery
			if before >= battery_max:
				return false
			battery = before + data.effect_value
			return battery > before
		ItemData.Effect.CAPACITY:
			var before := ProgressTracker.battery_bonus
			ProgressTracker.raise_battery_bonus(data.effect_value / 100.0)
			return ProgressTracker.battery_bonus > before
	return false


func publish_inventory_item_use(data: ItemData) -> void:
	# The HUD has just received item_consumed, allowing it to compare its
	# displayed pre-heal HP before the normal meter change.
	var hands := get_tree().root.find_child("FirstPersonHandsRig", true, false)
	if hands != null and hands.has_method("trigger_use_gesture") and data.id not in [&"firework", &"molotov", &"rag_cloth"]:
		# P2-04.09: Distinct brief consumable gestures per category.
		var gest_kind: StringName = &"use"
		var gest_dur := 0.28
		if data.id == &"serum":
			gest_kind = &"serum"
			gest_dur = 0.34
		elif data.effect == ItemData.Effect.HEAL:
			gest_kind = &"medkit"
			gest_dur = 0.38
		elif data.effect in [ItemData.Effect.RECHARGE, ItemData.Effect.CAPACITY]:
			gest_kind = &"battery"
			gest_dur = 0.30
		hands.call("trigger_use_gesture", gest_kind, gest_dur)
	match data.effect:
		ItemData.Effect.HEAL:
			EventBus.player_health_changed.emit(hp / stats.max_hp)
			var heal_sfx := "res://assets/audio/sfx/ui_heal_soft.ogg"
			if ResourceLoader.exists(heal_sfx):
				AudioManager.play_sfx(load(heal_sfx) as AudioStream, -10.0)
		ItemData.Effect.RECHARGE:
			EventBus.player_battery_changed.emit(battery / battery_max)
			_sync_battery_power()
			# P2-04.09: Dedicated battery click foley (no longer reusing strobe discharge).
			var bat_sfx := "res://assets/audio/sfx/sfx_flashlight_on.ogg"
			if ResourceLoader.exists(bat_sfx):
				AudioManager.play_sfx(load(bat_sfx) as AudioStream, -11.0)
			else:
				AudioManager.play_sfx(AudioManager.FLASHLIGHT_ON_SFX, -11.0)
		ItemData.Effect.CAPACITY:
			refresh_battery_max()
			EventBus.inventory_notice.emit(LocalizationManager.tf("CAPACITY_UP", [int(data.effect_value)]))
			AudioManager.play_sfx(_UV_DISCHARGE, -10.0)


const _LOCK_DOOR := preload("res://scripts/gameplay/door.gd")
const _LOCK_RANGE: float = 3.2
const _CACHE_SITES := {
	&"suburbs": Vector2(-12.0, -5.4),
	&"police": Vector2(-3.2, -5.4),
	&"industrial": Vector2(-13.5, -5.4),
}


## Optional caches sit off the route and never gate relays, plot locks or
## exits. Opening and collecting are separate; a full pack can return later.
class LockedSupply extends Node3D:
	const GROUP := &"pickable_supply_lock"
	const REWARD_SCENE := preload("res://scenes/pickups/item_pickup_3d.tscn")
	const OPEN_SOUND := preload("res://assets/audio/sfx/interact/door_open_metal.ogg")

	var district_key := ""
	var opened := false
	var _lid: MeshInstance3D

	func _ready() -> void:
		add_to_group(GROUP)
		var case_material := StandardMaterial3D.new()
		case_material.albedo_color = Color("#334654")
		case_material.metallic = 0.55
		case_material.roughness = 0.55
		_box(Vector3(0.65, 0.25, 0.43), Vector3.UP * 0.125, case_material)
		_lid = _box(Vector3(0.68, 0.065, 0.46), Vector3.UP * 0.28, case_material)
		var brass := StandardMaterial3D.new()
		brass.albedo_color = Color("#b99659")
		brass.metallic = 0.65
		_box(Vector3(0.11, 0.065, 0.035), Vector3(0.0, 0.235, 0.231), brass)
		if ProgressTracker.is_loot_taken(district_key + ":open"):
			_open(false)
		else:
			add_to_group(&"interactable")

	func _box(size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
		var box := BoxMesh.new()
		box.size = size
		var piece := MeshInstance3D.new()
		piece.mesh = box
		piece.material_override = material
		piece.position = at
		add_child(piece)
		return piece

	func can_interact() -> bool:
		return not opened and not is_queued_for_deletion() and GameManager.is_playing()

	func interact_prompt() -> String:
		return LocalizationManager.tf("NEED_ITEM", [LocalizationManager.t("ITEM_LOCKPICK")])

	func interact(_actor: Node = null) -> bool:
		if can_interact():
			EventBus.inventory_notice.emit(interact_prompt())
		return false

	func pick() -> bool:
		if not can_interact():
			return false
		ProgressTracker.mark_loot_taken(district_key + ":open")
		_open(true)
		return true

	func _open(feedback: bool) -> void:
		opened = true
		if is_in_group(&"interactable"):
			remove_from_group(&"interactable")
		# Raised lid makes the cache state legible even with Reduce Motion (150 ms hinge ease when motion allowed).
		var calm_lid := bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false))
		if feedback and not calm_lid and is_inside_tree():
			var ltw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			ltw.parallel().tween_property(_lid, "position", Vector3(0.0, 0.43, -0.13), 0.15)
			ltw.parallel().tween_property(_lid, "rotation:x", 0.92, 0.15)
		else:
			_lid.position = Vector3(0.0, 0.43, -0.13)
			_lid.rotation.x = 0.92
		if not ProgressTracker.is_loot_taken(district_key + ":loot"):
			var loot := REWARD_SCENE.instantiate() as ItemPickup3D
			loot.item_id = &"battery"
			loot.amount = 1
			loot.loot_key = district_key + ":loot"
			loot.position = Vector3(0.0, 0.39, 0.10)
			add_child(loot)
		if feedback:
			AudioManager.play_sound_3d(OPEN_SOUND, global_position, -5.0, &"Environment")
			EventBus.inventory_notice.emit(LocalizationManager.tf("TOAST_UNLOCKED", [LocalizationManager.t("ITEM_BATTERY")]))


func _queue_supply_cache(id: StringName) -> void:
	if _CACHE_SITES.has(id):
		_place_supply_cache.call_deferred(id)


func _place_supply_cache(id: StringName) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or String(id) != DistrictManager.current_district:
		return
	var tree := get_tree()
	if not is_instance_valid(tree):
		return
	await tree.physics_frame
	if not is_instance_valid(tree) or not is_inside_tree() or is_queued_for_deletion():
		return
	await tree.physics_frame
	if not is_instance_valid(tree) or not is_inside_tree() or is_queued_for_deletion() or String(id) != DistrictManager.current_district or GameManager.player != self:
		return
	var district := _action_district()
	if district == null or district.has_node(^"LockpickSupplyCache"):
		return
	var site: Vector2 = _CACHE_SITES[id]
	for drift: float in [0.0, 0.7, -0.7, 1.4]:
		var at := district.to_global(Vector3(site.x + drift, 0.0, site.y))
		var ground := _item_ground(at + 1.0 * Vector3.UP, at - 0.3 * Vector3.UP)
		if not ground.is_finite() or ground.y - district.global_position.y > 0.32:
			continue
		var cache := LockedSupply.new()
		cache.name = "LockpickSupplyCache"
		cache.district_key = "%s:lockpick_cache" % id
		cache.position = district.to_local(ground + 0.025 * Vector3.UP)
		district.add_child(cache)
		return


func _pick_supply_lock() -> bool:
	var nearest: LockedSupply
	var best := _LOCK_RANGE * _LOCK_RANGE
	for node in get_tree().get_nodes_in_group(LockedSupply.GROUP):
		var cache := node as LockedSupply
		if cache == null or not cache.can_interact() or cache.get_world_3d() != get_world_3d():
			continue
		var distance := global_position.distance_squared_to(cache.global_position)
		if distance <= best and _action_clear(cache):
			nearest = cache
			best = distance
	if nearest != null:
		return nearest.pick()
	# Ordinary keyed doors use their existing hinge, sound and open state.
	# Never treat a fusebox, district gate or visibility-gated secret as a lock.
	var eye := get_viewport().get_camera_3d()
	if eye == null:
		return false
	var forward := -eye.global_basis.z
	var ray := PhysicsRayQueryParameters3D.create(eye.global_position, eye.global_position + forward * _LOCK_RANGE, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var door: Node3D = hit.get("collider")
	if not is_instance_valid(door) or door.is_queued_for_deletion() or door.get_script() != _LOCK_DOOR:
		return false
	if global_position.distance_squared_to(door.global_position) > _LOCK_RANGE * _LOCK_RANGE:
		return false
	if bool(door.get("is_open")) or String(door.get("required_key")).is_empty():
		return false
	door.call(&"_open")
	return bool(door.get("is_open"))


const NOISE_BOMB := preload("res://scripts/gameplay/noise_bomb.gd")


func _throw_noise_bomb() -> bool:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene) or scene.is_queued_for_deletion():
		return false
	var camera := get_viewport().get_camera_3d()
	var aim := -camera.global_basis.z if camera != null else -global_basis.z
	var bomb: RigidBody3D = NOISE_BOMB.new()
	var start := flashlight_pivot.global_position + aim * 0.6
	scene.add_child(bomb)
	if not is_instance_valid(bomb) or not bomb.is_inside_tree() or scene.is_queued_for_deletion() or bomb.is_queued_for_deletion():
		if is_instance_valid(bomb):
			bomb.queue_free()
		return false
	bomb.call(&"launch", start, aim)
	return true


func _action_district() -> Node3D:
	# The local player can be under MultiplayerManager/Players even in the
	# offline build. Find its own world's runtime, not an arbitrary scene.
	var branch := get_parent()
	while branch != null:
		var runtime := branch.get_node_or_null(^"WorldRuntime")
		if is_instance_valid(runtime):
			var district := runtime.get("_district_root") as Node3D
			if is_instance_valid(district) and district.is_inside_tree() and not district.is_queued_for_deletion():
				return district
			return null
		branch = branch.get_parent()
	return null


func _item_ground(from: Vector3, to: Vector3) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or (hit.normal as Vector3).y < 0.75:
		return Vector3.INF
	return hit.position


func _place_lamp() -> bool:
	var district := _action_district()
	if district == null:
		return false
	var ahead := global_position - 0.9 * global_basis.z
	var spot := _item_ground(ahead + 0.6 * Vector3.UP, ahead - 1.8 * Vector3.UP)
	if not spot.is_finite():
		spot = _item_ground(global_position + 0.25 * Vector3.UP, global_position - 1.8 * Vector3.UP)
	if not spot.is_finite():
		return false
	var lamp := PlacedLamp.new()
	district.add_child(lamp)
	lamp.global_position = spot
	lamp.kindle()
	return true


## The lamp from the workbench: a small warm pool for a minute. It counts as light for the creatures, like a street lamp.
class PlacedLamp extends Node3D:
	const _PICKUP := _PICKUP_MESHES
	const BURN_SEC := 60.0
	const FADE_SEC := 6.0
	const ENERGY := 1.5
	const RANGE_M := 7.5

	var _left := BURN_SEC
	var _light: OmniLight3D

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_PAUSABLE
		var body := MeshInstance3D.new()
		body.mesh = _PICKUP.mesh_for(&"makeshift_lamp")
		var coats := _PICKUP.materials_for(&"makeshift_lamp")
		for i in mini(coats.size(), body.mesh.get_surface_count()):
			body.set_surface_override_material(i, coats[i])
		body.position.y = -body.mesh.get_aabb().position.y
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(body)
		_light = OmniLight3D.new()
		_light.position.y = 0.55
		_light.omni_range = RANGE_M
		_light.omni_attenuation = 1.3
		_light.light_color = Color("#f0b46a")
		_light.light_energy = ENERGY
		_light.light_indirect_energy = 0.0
		_light.shadow_enabled = false
		_light.add_to_group(&"open_fire")
		add_child(_light)
		EventBus.game_loaded.connect(queue_free)

	func kindle() -> void:
		LightGrid.register_light(_light)

	func _process(delta: float) -> void:
		_left -= delta
		_light.light_energy = ENERGY * clampf(_left / FADE_SEC, 0.0, 1.0)
		if _left <= 0.0:
			queue_free()


func _throw_tactical_item(id: StringName) -> bool:
	var district := _action_district()
	var eye := get_viewport().get_camera_3d()
	if district == null or eye == null:
		return false
	var effect_name: StringName = &"FireworkThrow" if id == &"firework" else &"MolotovThrow"
	if district.has_node(NodePath(effect_name)) or not SecurityVault.throw_ready(id):
		return false
	var forward := -eye.global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.001:
		forward = -global_basis.z
	forward = forward.normalized()
	var from := global_position + 0.25 * Vector3.UP + 0.42 * forward
	var landing := Vector3.INF
	for distance: float in [5.5, 5.0, 4.5, 4.0]:
		var xz := global_position + distance * forward
		var floor_at := _item_ground(xz + 0.25 * Vector3.UP, xz - 1.8 * Vector3.UP)
		if not floor_at.is_finite():
			continue
		var trace := PhysicsRayQueryParameters3D.create(from, floor_at + 0.20 * Vector3.UP, 1, [get_rid()])
		trace.hit_from_inside = true
		if get_world_3d().direct_space_state.intersect_ray(trace).is_empty():
			landing = floor_at + 0.055 * Vector3.UP
			break
	if not landing.is_finite() or not SecurityVault.begin_throw_cooldown(id):
		return false
	# All failure paths precede the durable cooldown reservation. No awaits
	# between reserve and launch; the already-live district owns the effect.
	var gesture_kind: StringName = &"throw_firework" if id == &"firework" else &"throw_molotov"
	var hands := get_tree().root.find_child("FirstPersonHandsRig", true, false)
	if hands != null and hands.has_method("trigger_use_gesture"):
		hands.call("trigger_use_gesture", gesture_kind, 0.24)
	# CMB-05: Sync projectile release to 110 ms windup apex (instant under Reduce Motion, rollback-safe on pause/death/switch).
	var calm_throw := bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false))
	var launch := func() -> void:
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(district) or not district.is_inside_tree():
			return
		if not GameManager.is_playing() or get_tree().paused or hp <= 0.0:
			return
		if district.has_node(NodePath(effect_name)):
			return
		var effect := TacticalThrow.new()
		effect.name = effect_name
		effect.configure(id, from, landing, bool(SettingsManager.get_setting("reduce_flash", false)))
		district.add_child(effect)
	if calm_throw or not is_physics_processing():
		launch.call()
	else:
		get_tree().create_timer(0.11, false).timeout.connect(launch, CONNECT_ONE_SHOT)
	return true


class TacticalThrow extends Node3D:
	const FLIGHT_SEC := 0.34
	const POOL_SEC := 5.0
	const POOL_RADIUS := 3.2
	const POOL_TICK := 0.50
	const POOL_HIT := 6.0
	var _pool_radius := POOL_RADIUS
	const FLARE_SEC := 1.2
	const LURE_M := 24.0
	const _CRACK := preload("res://assets/audio/sfx/shot_heavy.ogg")
	const _SIZZLE := _UV_DISCHARGE
	const _EMBER := preload("res://assets/textures/fx/ember.webp")
	const _PICKUPS := _PICKUP_MESHES

	var _from: Vector3
	var _landing: Vector3
	var _flare := false
	var _calm := false
	var _age := 0.0
	var _landed := false
	var _pulse := 0
	var _light: OmniLight3D
	var _casing: MeshInstance3D
	var _ember_material: StandardMaterial3D

	func configure(id: StringName, origin: Vector3, target: Vector3, calm: bool) -> void:
		_from = origin
		_landing = target
		_flare = id == &"firework"
		_calm = calm

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_PAUSABLE
		global_position = _from
		# P1-04.06: Reuse authentic firework rocket / Molotov bottle+rag pickup meshes in flight.
		var throw_id: StringName = &"firework" if _flare else &"molotov"
		_casing = MeshInstance3D.new()
		_casing.mesh = _PICKUPS.mesh_for(throw_id)
		var mats: Array[Material] = _PICKUPS.materials_for(throw_id)
		for s in _casing.mesh.get_surface_count():
			_casing.set_surface_override_material(s, mats[s])
		_casing.scale = Vector3.ONE * 1.15
		_casing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_casing)
		EventBus.game_state_changed.connect(_on_game_state)
		EventBus.game_loaded.connect(queue_free)

	func _on_game_state(_state: int) -> void:
		if GameManager.is_dead() or GameManager.is_win() or GameManager.is_menu():
			queue_free()

	func _physics_process(delta: float) -> void:
		if not GameManager.is_playing() or is_queued_for_deletion():
			return
		_age += delta
		if not _landed:
			var t := minf(_age / FLIGHT_SEC, 1.0)
			global_position = _from.lerp(_landing, t) + Vector3.UP * sin(PI * t) * 0.72
			_casing.rotation.x = 8.2 * t
			if t >= 1.0:
				_age -= FLIGHT_SEC
				_burst()
			return
		var duration := FLARE_SEC if _flare else POOL_SEC
		var fade := 1.0 - smoothstep(duration * 0.62, duration, _age)
		var pulse := 0.88 + 0.12 * sin(_age * 19.0)
		_light.light_energy = (0.52 if _calm else 1.25) * fade * pulse
		_ember_material.albedo_color.a = (0.58 if _calm else 0.84) * fade * (0.90 + 0.10 * pulse)
		if _flare:
			if _pulse == 0 and _age >= 0.22:
				_pulse = 1
				AudioManager.play_sound_3d(_SIZZLE, _landing, -12.0, &"Environment")
		else:
			var due := mini(int(floorf((_age + 0.0001) / POOL_TICK)), int(POOL_SEC / POOL_TICK))
			while _pulse < due and not is_queued_for_deletion():
				_pulse += 1
				_burn()
		if _age >= duration:
			queue_free()

	func _burst() -> void:
		_landed = true
		_casing.hide()
		_casing.queue_free()
		_light = OmniLight3D.new()
		_light.position.y = 0.38
		_pool_radius = POOL_RADIUS * MetaLoop.mult("fire_radius")
		_light.omni_range = 3.7 if _flare else _pool_radius + 0.35
		_light.omni_attenuation = 1.5
		_light.light_color = Color("#e8b77a") if _flare else Color("#ec8649")
		_light.light_energy = 0.52 if _calm else 1.25
		_light.light_indirect_energy = 0.0
		_light.shadow_enabled = false
		_light.add_to_group(&"open_fire")
		add_child(_light)
		_embers()
		AudioManager.play_sound_3d(_CRACK if _flare else _SIZZLE, _landing, -8.0, &"Environment")
		if _flare:
			EventBus.noise_emitted.emit(Vector2(_landing.x, _landing.z), LURE_M)

	func _embers() -> void:
		# VIS-P1-03: Grounded flame tongues + scorch base pool rooted on asphalt (zero floating dot grid).
		_ember_material = StandardMaterial3D.new()
		_ember_material.albedo_texture = _EMBER
		_ember_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ember_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ember_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_ember_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_ember_material.albedo_color = Color(1.0, 0.58, 0.24, 0.58 if _calm else 0.84)
		var pool_mesh := QuadMesh.new()
		pool_mesh.size = Vector2.ONE * (0.55 if _flare else _pool_radius * 1.65)
		pool_mesh.orientation = PlaneMesh.FACE_Y
		var pool_mat := StandardMaterial3D.new()
		pool_mat.albedo_texture = _EMBER
		pool_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pool_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pool_mat.albedo_color = Color(0.95, 0.36, 0.08, 0.42 if _calm else 0.62)
		pool_mesh.material = pool_mat
		var base_pool := MeshInstance3D.new()
		base_pool.mesh = pool_mesh
		base_pool.position.y = 0.035
		base_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(base_pool)
		var tongue := QuadMesh.new()
		tongue.size = Vector2(0.18, 0.32) if _flare else Vector2(0.46, 0.56)
		tongue.material = _ember_material
		var flames := MultiMesh.new()
		flames.transform_format = MultiMesh.TRANSFORM_3D
		flames.mesh = tongue
		flames.instance_count = 6 if _flare else 12
		for i in flames.instance_count:
			var angle := float(i) * 2.39996
			var dist := sqrt(float(i) / maxf(1.0, float(flames.instance_count - 1)))
			var r := dist * (0.28 if _flare else _pool_radius * 0.68)
			var h_scale := lerpf(1.15, 0.52, dist) * (0.9 + 0.2 * float(i % 3))
			var w_scale := lerpf(1.05, 0.72, dist)
			var b := Basis(Vector3.UP, angle + 0.4 * float(i % 2)).scaled(Vector3(w_scale, h_scale, w_scale))
			var y := 0.02 + tongue.size.y * 0.45 * h_scale
			flames.set_instance_transform(i, Transform3D(b, Vector3(cos(angle) * r, y, sin(angle) * r)))
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = flames
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(batch)

	func _burn() -> void:
		var space := get_world_3d().direct_space_state
		for actor in get_tree().get_nodes_in_group(&"monsters"):
			var mob := actor as BaseMonster
			if not is_instance_valid(mob) or not mob.is_inside_tree() or mob.is_queued_for_deletion() or mob.ai_state == BaseMonster.State.DEAD:
				continue
			if mob.get_world_3d() != get_world_3d():
				continue
			var offset := mob.global_position - _landing
			if absf(offset.y) > 1.65 or Vector2(offset.x, offset.z).length_squared() > _pool_radius * _pool_radius:
				continue
			var ray := PhysicsRayQueryParameters3D.create(_landing + Vector3.UP * 0.3, mob.global_position, 1)
			ray.hit_from_inside = true
			var wall := space.intersect_ray(ray)
			if wall.is_empty() or wall.collider == mob:
				mob.take_damage(POOL_HIT, _landing, EnemyRosterData.DamageType.FIRE)
				if MetaLoop.worn("brass_lighter"):
					mob.apply_light_stagger(0.35, _landing)


func _unhandled_input(event: InputEvent) -> void:
	if _net_active and not is_multiplayer_authority():
		return
	if event.is_action_pressed("attack") and event.device != InputEvent.DEVICE_ID_EMULATION:  # a tap on the look zone is not a shot
		_on_attack_input()
	if event.is_action_pressed("melee"):
		trigger_melee()
	if event.is_action_pressed("reload") and is_instance_valid(_weapons):
		_weapons.reload()
	if event.is_action_pressed("uv_toggle"):
		toggle_uv()
	if event.is_action_pressed("workbench"):
		_toggle_portable_workbench()
	if event.is_action_pressed("flashlight_toggle"):
		toggle_flashlight()
	if event.is_action_pressed("strobe"):
		trigger_strobe()

## GDD §3.1 — стробоскоп: STUN всем врагам в конусе фонаря на 1.5 с, кд 10 с.
## Требует включённого фонаря и заряда батареи.
const STROBE_COOLDOWN: float = 10.0
const STROBE_STUN: float = 1.5
const STROBE_RANGE: float = 12.0
const STROBE_HALF_ANGLE: float = 0.45  # radians, ~26° от оси = конус 52° (it was multiplied by PI: a 162° cone)
const STROBE_BATTERY_COST: float = 5.0

var _strobe_cooldown: float = 0.0

func trigger_strobe() -> bool:
	if _strobe_cooldown > 0.0 or not gameplay_active:
		return false
	if not ProgressTracker.has_crafted("strobe_flashlight"):
		EventBus.inventory_notice.emit(LocalizationManager.t("STROBE_NEEDS_BLUEPRINT"))
		return false
	if not flashlight_enabled or battery < STROBE_BATTERY_COST:
		EventBus.inventory_notice.emit(LocalizationManager.t("STROBE_NO_POWER"))
		return false
	_strobe_cooldown = STROBE_COOLDOWN
	consume_battery(STROBE_BATTERY_COST)
	if _light_audio_ready():
		AudioManager.play_sfx(_STROBE_DISCHARGE, -9.0, &"Environment")
	var hits: int = 0
	for m in _monsters_in_cone(STROBE_RANGE, cos(STROBE_HALF_ANGLE)):
		if m.has_method("stun"):
			m.call("stun", STROBE_STUN)
			hits += 1
	_strobe_effects()
	EventBus.noise_emitted.emit(Vector2(global_position.x, global_position.z), 4.0)
	if hits > 0:
		EventBus.inventory_notice.emit(LocalizationManager.t("STROBE_HIT"))
	return true

## QA_SWARM_FINDINGS.md P0 (accessibility): this used to rapid-cycle light_energy
## 3x at ~10Hz with no accessibility gate at all - wow_director.gd's one-shot
## story flash already respects reduce_flash, this player-triggerable ability
## didn't. The stun itself (trigger_strobe, above) is unaffected - only the
## visual flicker is reduced to a single gentle pulse.
## Monsters within `range_m` of the player and no further than `min_dot` (a cosine) off where the light points.
func _monsters_in_cone(range_m: float, min_dot: float) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var origin: Vector3 = flashlight_pivot.global_position
	var forward: Vector3 = -flashlight_pivot.global_transform.basis.z
	for m in get_tree().get_nodes_in_group("monsters"):
		if not (m is Node3D) or not is_instance_valid(m):
			continue
		var to_target: Vector3 = (m as Node3D).global_position - origin
		if to_target.length_squared() <= range_m * range_m and forward.normalized().dot(to_target.normalized()) >= min_dot and _action_clear(m):
			out.append(m as Node3D)
	return out

## GDD §9: the ultraviolet flashlight, crafted at the workbench: 5 damage a second to everything in the cone,
## for half as much again battery.
const UV_DPS: float = 5.0
const UV_TICK_SEC: float = 0.25
const UV_RANGE: float = 12.0
const UV_BATTERY_DRAIN_MULT: float = 1.5
const UV_LIGHT_COLOR := Color(0.62, 0.56, 0.82)
var _uv_on: bool = false
var _uv_tick: float = 0.0
var _flashlight_color: Color = Color.WHITE
var _default_flashlight_color := FLASHLIGHT_COLOR

func is_uv_on() -> bool:
	return _uv_on

func set_uv_mode(on: bool) -> bool:
	if on and not ProgressTracker.has_crafted("uv_flashlight"):
		EventBus.inventory_notice.emit(LocalizationManager.t("UV_NEEDS_BLUEPRINT"))
		return false
	var target := on and flashlight_enabled
	var changed := target != _uv_on
	_set_uv(target)
	if changed:
		EventBus.inventory_notice.emit(LocalizationManager.t("UV_ON" if _uv_on else "UV_OFF"))
	return _uv_on == on

func toggle_uv() -> void:
	if not ProgressTracker.has_crafted("uv_flashlight"):
		EventBus.inventory_notice.emit(LocalizationManager.t("UV_NEEDS_BLUEPRINT"))
		return
	_set_uv(not _uv_on and flashlight_enabled)
	EventBus.inventory_notice.emit(LocalizationManager.t("UV_ON" if _uv_on else "UV_OFF"))

func _set_uv(on: bool) -> void:
	if on == _uv_on:
		return
	_uv_on = on
	refresh_flashlight_optics()
	if on:
		_flashlight_color = flashlight.light_color
		if _light_audio_ready():
			AudioManager.play_sfx(_UV_DISCHARGE, -11.0, &"Environment")
	flashlight.light_color = UV_LIGHT_COLOR if on else _flashlight_color

func _tick_uv(delta: float) -> void:
	if not _uv_on:
		return
	if not flashlight_enabled:
		_set_uv(false)
		return
	_uv_tick -= delta
	if _uv_tick > 0.0:
		return
	_uv_tick = UV_TICK_SEC
	for m in _monsters_in_cone(UV_RANGE, cos(deg_to_rad(_beam_core_angle))):
		if m.has_method("take_damage"):
			m.call("take_damage", UV_DPS * UV_TICK_SEC, global_position, EnemyRosterData.DamageType.ELECTRIC)

## The portable workbench (a crafted ability) opens the workbench screen anywhere.
func _toggle_portable_workbench() -> void:
	if not gameplay_active or not ProgressTracker.has_crafted("portable_workbench"):
		EventBus.inventory_notice.emit(LocalizationManager.t("WORKBENCH_NEEDS_BLUEPRINT"))
	elif UIManager.is_hud_blocked():
		UIManager.close(&"workbench")
	else:
		UIManager.open(&"workbench")

var _strobe_scale: float = 1.0
var _strobe_tween: Tween
## A power surge pulls the beam down at once and lets it climb back over a second and a half: one dip, no flicker.
const SURGE_DIP := 0.25
const SURGE_SEC := 1.5
var _surge_scale: float = 1.0
var _surge_tween: Tween

func _on_surge() -> void:
	if not flashlight_enabled:
		return
	if _surge_tween != null and _surge_tween.is_valid():
		_surge_tween.kill()
	_surge_scale = SURGE_DIP
	_surge_tween = create_tween()
	_surge_tween.tween_property(self, "_surge_scale", 1.0, SURGE_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

func _strobe_flash() -> void:
	if _strobe_tween != null and _strobe_tween.is_valid():
		_strobe_tween.kill()
	_strobe_scale = 1.0
	_strobe_tween = create_tween()
	var tw := _strobe_tween
	if SettingsManager != null and bool(SettingsManager.get_setting("reduce_flash", false)):
		tw.tween_property(self, "_strobe_scale", 1.6, 0.12)
		tw.tween_property(self, "_strobe_scale", 1.0, 0.2)
		return
	for i in 3:
		tw.tween_property(self, "_strobe_scale", 3.0, 0.05)
		tw.tween_property(self, "_strobe_scale", 0.2, 0.05)
	tw.tween_property(self, "_strobe_scale", 1.0, 0.1)


## Holstering exposes the existing animated torch and glove, including when
## the battery is exhausted. No ammo, inventory item or unlock is consumed.
func is_melee_equipped() -> bool:
	return is_instance_valid(_weapons) and not _weapons.has_weapon_equipped()


func equip_melee_slot() -> bool:
	if not is_instance_valid(_weapons) or (_net_active and not is_multiplayer_authority()):
		return false
	if _weapons.has_weapon_equipped():
		_weapons.holster()
	return is_melee_equipped()


func trigger_primary_interact() -> void:
	if gameplay_active and GameManager.is_playing() and (not _net_active or is_multiplayer_authority()):
		InputService.request_interact()


func trigger_melee() -> bool:
	if _attack_phase != "none":
		return false
	_handle_attack()
	return _attack_phase == "windup"


func _on_attack_input() -> void:
	if not is_instance_valid(_weapons) or _attack_phase != "none":
		return
	var weapon := _weapons.get_current_weapon()
	# P1-04.03: Empty mag with reserve ammo triggers reload (same policy as _hold_fire); melee only when truly empty/unarmed.
	if weapon == null or (weapon.current_ammo <= 0 and _weapons.reserve() <= 0 and not weapon.is_reloading()):
		trigger_melee()
	elif gameplay_active and _stun_timer <= 0.0:
		_weapons.fire()


## An automatic weapon keeps firing while the button is held.
func _hold_fire() -> void:
	if _attack_phase != "none" or not is_instance_valid(_weapons):
		return
	var weapon := _weapons.get_current_weapon()
	if weapon == null or _stun_timer > 0.0:
		return
	if weapon.current_ammo <= 0 and _weapons.reserve() <= 0 and not weapon.is_reloading():
		trigger_melee()
	elif weapon.automatic:
		_weapons.fire()


func _handle_attack() -> void:
	if _stun_timer > 0.0 or not _can_attack or not gameplay_active or not can_move:
		return
	if not is_inside_tree() or get_tree().paused or not GameManager.is_playing() or hp <= 0.0:
		return
	var next_idx: int = 0 if (_combo_break or _combo_timer <= 0.0 or _combo_count >= COMBO_DATA.size()) else _combo_count
	if stamina < COMBO_DATA[next_idx]["stam"]:
		return
	if _attack_phase != "none" or not equip_melee_slot():
		return
	_hit_registered = false
	if _combo_break or _combo_timer <= 0.0 or _combo_count >= COMBO_DATA.size():
		# Сброс: серия прервана, окно истекло или связка из трёх ударов
		# доиграна — следующий замах снова начинается с лёгкого удара.
		_combo_count = 0
		_combo_break = false
	_attack_idx = _combo_count
	var cd: Dictionary = COMBO_DATA[_attack_idx]
	stamina -= cd["stam"]
	_attack_phase = "windup"
	_attack_timer = cd["windup"]
	_combo_timer = COMBO_WINDOW
	_since_hurt = 0.0
	_pulse(25)
	melee_started.emit()


func _tick_attack(delta: float) -> void:
	if _attack_phase == "none":
		return
	_attack_timer -= delta
	var cd2: Dictionary = COMBO_DATA[_attack_idx]
	match _attack_phase:
		"windup":
			if _attack_timer <= 0.0:
				_attack_phase = "active"
				_attack_timer = cd2["active"]
				_combo_count += 1
				_play_melee_sfx("sfx_melee_whoosh.ogg", -9.0)

		"active":
			_swing_hits()
			if _attack_timer <= 0.0 or _hit_registered:
				_attack_phase = "recovery"
				_attack_timer = cd2["recovery"]

		"recovery":
			if _attack_timer <= 0.0:
				_attack_phase = "none"


## Every physics tick of a swing's active phase: a 2.7 m sphere around the player is tested against the world and the monsters
## (layers 1 and 2); the nearest body that can take damage is hit. It is a query, not an Area3D: an area reports only the layers of its mask, which was layer 1 alone, so
## no swing ever landed on a monster, and it reports only after its pairs update. The street's own bodies come back in the
## same list, so the cap is high: a low one cut the monsters off.
const MELEE_REACH: float = 2.7
const MELEE_MASK: int = 1 | 2
const MELEE_MAX_RESULTS: int = 64

var _action_ray := PhysicsRayQueryParameters3D.new()

func _action_clear(target: Node3D) -> bool:
	if not target.is_inside_tree() or target.is_queued_for_deletion() or target.get_world_3d() != get_world_3d():
		return false
	if not _action_ray.hit_from_inside:
		_action_ray.collision_mask = 1
		_action_ray.hit_from_inside = true
		_action_ray.exclude = [get_rid()]
	_action_ray.from = global_position + Vector3.UP * 0.3
	_action_ray.to = target.global_position + Vector3.UP * 0.15
	var hit := get_world_3d().direct_space_state.intersect_ray(_action_ray)
	return hit.is_empty() or hit.collider == target

func _swing_hits() -> void:
	if _melee_query == null:
		var reach := SphereShape3D.new()
		reach.radius = MELEE_REACH
		_melee_query = PhysicsShapeQueryParameters3D.new()
		_melee_query.shape = reach
		_melee_query.collision_mask = MELEE_MASK
		_melee_query.exclude = [get_rid()]
	_melee_query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0.0, 0.2, 0.0))
	var nearest: Node3D = null
	var prop: RigidBody3D
	var closest := INF
	var aim_fwd := -global_basis.z
	aim_fwd.y = 0.0
	if aim_fwd.length_squared() < 0.0001:
		aim_fwd = Vector3.FORWARD
	else:
		aim_fwd = aim_fwd.normalized()
	var nearest_dist := INF
	for hit in get_world_3d().direct_space_state.intersect_shape(_melee_query, MELEE_MAX_RESULTS):
		var body := hit["collider"] as Node3D
		if body == null:
			continue
		var to_target := body.global_position - global_position
		var dist_sq := to_target.length_squared()
		var flat := Vector3(to_target.x, 0.0, to_target.z)
		# P1-04.02: Enforce forward melee arc consistently for both enemies and props (never hit behind player).
		var in_arc := flat.length_squared() < 0.04 or aim_fwd.dot(flat.normalized()) > 0.25
		if not in_arc:
			continue
		if body is RigidBody3D and body.is_in_group(&"physics_props"):
			if dist_sq < closest and _action_clear(body):
				prop = body
				closest = dist_sq
			continue
		if body.has_method("take_damage") and dist_sq < nearest_dist and _action_clear(body):
			nearest = body
			nearest_dist = dist_sq
	if nearest != null:
		var enemy := nearest as BaseMonster
		var before := enemy.hp if enemy != null else 0.0
		_on_attack_hit(nearest)
		if is_instance_valid(enemy) and enemy.hp < before:
			# Existing heavy impacts own their dip. WowDirector guards against
			# stacking and respects reduced time effects.
			WowDirector.hit_stop(50.0, 0.32)
			apply_recoil(0.42 + 0.12 * _attack_idx)
			confirm_weapon_hit(22)
	elif prop != null and _attack_phase == "active" and not _hit_registered:
		_hit_registered = true
		var push := prop.global_position - global_position
		push.y = 0.0
		prop.strike((push.normalized() + Vector3.UP * 0.15) * 32.0, prop.global_position + Vector3.UP * 0.24)
		_EffectPool.contact(prop, -1, prop.global_position + Vector3.UP * 0.24, -push.normalized())
		_play_melee_sfx("sfx_melee_hit_metal.ogg", -7.0)
		_pulse(16)

func _play_melee_sfx(filename: String, vol_db: float) -> void:
	# AUD-P1-03: Organic melee swing whoosh and iron/flesh contact foley.
	var path := "res://assets/audio/sfx/" + filename
	if not ResourceLoader.exists(path):
		return
	var stream := load(path) as AudioStream
	if stream != null and is_instance_valid(AudioManager):
		AudioManager.play_sound_3d(stream, global_position, vol_db, &"Combat")

func _on_attack_hit(body: Node) -> void:
	if _attack_phase != "active":
		return
	# a swing must never be spent on the player's own body (the query excludes it; the check stays for direct callers)
	if body == self or _hit_registered or not body.has_method("take_damage"):
		return
	_hit_registered = true
	if _attack_idx == COMBO_DATA.size() - 1:
		_chain_landed = true
		EventBus.combo_chain_landed.emit()
	var cd3: Dictionary = COMBO_DATA[_attack_idx]
	var bonus: float = 0.0
	if flashlight_enabled:
		bonus = 0.25
	var from_behind: float = 1.0
	if body.has_method("get_facing_dir"):
		var to_attacker: Vector3 = (global_position - body.global_position).normalized()
		var facing: Vector3 = body.get_facing_dir()
		if to_attacker.dot(facing) < -0.7:
			from_behind = 1.5
	var final_dmg: float = cd3["dmg"] * (1.0 + bonus) * from_behind * NewGamePlus.get_player_damage_multiplier()
	body.take_damage(final_dmg, global_position, EnemyRosterData.DamageType.BLUNT)
	_play_melee_sfx("sfx_melee_hit_flesh.ogg", -6.0)
	if cd3["knockback"] > 0.0 and body is Node3D:
		var kb_dir: Vector3 = (body.global_position - global_position).normalized()
		kb_dir.y = 0.0
		if body.has_method("apply_knockback"):
			body.apply_knockback(kb_dir * cd3["knockback"])
			if MetaLoop.worn("cloth_tape"):
				stamina = minf(stats.stamina_max, stamina + MetaLoop.PIPE_REFUND)


func weapon_fired(milliseconds: int) -> void:
	_since_hurt = 0.0
	_pulse(milliseconds)


func confirm_weapon_hit(milliseconds: int) -> void:
	# Fire and contact share a frame. Give the motor a separate beat after
	# the shot, bounded to one pending pulse even on a shotgun blast.
	if _pending_pulse_ms == 0 and _can_pulse():
		_hit_pending = true
		_pending_pulse_ms = milliseconds
		set_process(true)


func weapon_reloaded() -> void:
	_pulse(14)


## Camera kick follows the shot, without changing the aim used by the ray.
func apply_recoil(amount: float) -> void:
	if not _ViewMotion.calm() and _fps_cam and is_instance_valid(_fps_cam) and _fps_cam.has_method("kick"):
		_fps_cam.kick(amount)

func grant_iframes(duration: float) -> void:
	_iframes = maxf(_iframes, duration)

func apply_stun(duration: float = 0.3) -> void:
	if _attack_phase == "windup":
		_combo_break = true
		_attack_phase = "none"
		_attack_timer = 0.0
	if is_finite(duration):
		_stun_timer = maxf(_stun_timer, duration)


## Keys or stick (x right, y back) turned into a world direction relative to where the view looks.
func _view_dir(dir_2d: Vector2) -> Vector3:
	if not is_instance_valid(_fps_cam):
		_resolve_camera()
	if _fps_cam and is_instance_valid(_fps_cam):
		var fbasis := _fps_cam.global_transform.basis
		var fwd := -fbasis.z
		var right := fbasis.x
		fwd.y = 0.0
		right.y = 0.0
		return fwd.normalized() * (-dir_2d.y) + right.normalized() * dir_2d.x
	return Vector3(dir_2d.x, 0.0, dir_2d.y)

func _track_dodge_tap(dir_2d: Vector2, delta: float) -> void:
	_tap_age += delta
	var held := dir_2d.length_squared() > 0.1
	if held and not _tap_held:
		if _tap_age < DODGE_TAP_WINDOW and dir_2d.dot(_tap_dir) > 0.6:
			InputService.request_dodge(dir_2d)
			_tap_age = 99.0
		else:
			_tap_age = 0.0
			_tap_dir = dir_2d
	_tap_held = held

func _handle_dodge(dir: Vector2) -> void:
	if _dodge_cooldown > 0.0 or _stun_timer > 0.0 or not gameplay_active or not can_move or _in_hiding:
		return
	if get_meta(&"inside_well", false):
		return
	if stamina < DODGE_COST:
		return
	stamina -= DODGE_COST
	_dodge_cooldown = DODGE_COOLDOWN
	_iframes = DODGE_IFRAMES
	var d := _view_dir(dir).normalized()
	if d.length_squared() < 0.01:
		d = look_dir
	_dash_dir = d
	_dash_timer = DODGE_DASH_SEC
	EventBus.noise_emitted.emit(Vector2(global_position.x, global_position.z), 3.0)
	EventBus.player_stamina_changed.emit(stamina / stats.stamina_max)

func _sync_remote(delta: float) -> void:
	global_position = global_position.lerp(_remote_pos, minf(1.0, delta * 12.0))
	rotation.y = lerp_angle(rotation.y, _remote_rot, delta * 12.0)
	velocity = Vector3.ZERO

func _sync_broadcast() -> void:
	if not _net_active or not is_multiplayer_authority():
		return
	var mh: float = stats.max_hp if (stats and stats.max_hp > 0) else 100.0
	_sync_transform.rpc(global_position, rotation.y, hp / mh, battery / maxf(0.001, battery_max), flashlight_enabled)

@rpc("any_peer", "unreliable")
func _sync_transform(pos: Vector3, rot: float, hp_ratio: float = -1.0, battery_ratio: float = -1.0, fl: bool = true) -> void:
	if is_multiplayer_authority():
		return
	_remote_pos = pos
	_remote_rot = rot
	if hp_ratio >= 0.0:
		var mh: float = stats.max_hp if (stats and stats.max_hp > 0) else 100.0
		hp = hp_ratio * mh
	if battery_ratio >= 0.0:
		battery = battery_ratio * battery_max
	flashlight_enabled = fl
	_apply_flashlight_visuals(fl, false)

func _emit_footstep(weight_ratio: float) -> void:
	if _footstep_system == null or not is_instance_valid(_footstep_system):
		return
	var cap: float = 40.0
	var im := get_node_or_null("/root/InventoryManager")
	if im and im.stats:
		cap = float(im.stats.get("capacity_kg"))
	_footstep_system.play_step(current_state, _speed_for(current_state), weight_ratio * cap)

## Укрытие переключает Interactor через hiding_spot.interact(). Раньше клавишу
## опрашивали здесь напрямую, из-за чего один и тот же нажатый interact мог
## одновременно и спрятать игрока, и сработать по другому объекту.
func toggle_hiding(spot: Node3D) -> void:
	if not gameplay_active:
		return
	if _in_hiding:
		_exit_hiding()
	else:
		_enter_hiding(spot)

var _hide_tween: Tween = null
const HIDE_TRANSITION_SEC: float = 0.22

func _cancel_hide_tween() -> void:
	if _hide_tween != null and _hide_tween.is_valid():
		_hide_tween.kill()
	_hide_tween = null

func _enter_hiding(spot: Node3D) -> void:
	if spot == null or not is_instance_valid(spot):
		return
	if spot.has_method("enter") and not spot.call("enter", self):
		return
	_cancel_hide_tween()
	_before_hiding = global_position
	_hiding_spot = spot
	_in_hiding = true
	can_move = false
	_dash_timer = 0.0
	velocity = Vector3.ZERO
	var target_pos := Vector3(spot.global_position.x, global_position.y, spot.global_position.z)
	var quiet := bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false))
	# P1-A3-07: Smooth 0.22s approach into shelter instead of 1-frame snap.
	if quiet or not is_physics_processing() or not is_inside_tree():
		global_position = target_pos
	else:
		_hide_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_hide_tween.tween_property(self, "global_position", target_pos, HIDE_TRANSITION_SEC).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	visibility = 0.0
	EventBus.player_hiding_changed.emit(true)

func _exit_hiding(step_out: bool = true) -> void:
	_cancel_hide_tween()
	var egress_active := false
	if is_instance_valid(_hiding_spot):
		if _hiding_spot is HidingSpot:
			_hiding_spot.exit(step_out and _hiding_spot.is_inside_tree())
			egress_active = _hiding_spot._egress_actor == self
		elif step_out and _hiding_spot.is_inside_tree() and _hiding_spot.has_method("exit"):
			_hiding_spot.call("exit")
	_in_hiding = false
	_dash_timer = 0.0
	# P1-A3-07: Keep movement locked while the 0.20 s egress tween clears the shell.
	can_move = not egress_active
	visibility = 1.0
	EventBus.player_hiding_changed.emit(false)
	_hiding_spot = null

## Range comes from two independent sources (blueprint-bought flashlight
## upgrades here, the skill-tree's "light_radius" skill) - _upgrade_range_bonus
## caches the former so _refresh_flashlight_range() can recompute the sum
## whenever either one changes, instead of one call overwriting the other.
var _upgrade_range_bonus: float = 0.0
## The hand rig reads these nominal values to normalize its lens and dust.
## Its legacy mount/reparent writes must not recalibrate the actual light.
var _scene_flashlight_energy: float = FLASHLIGHT_ENERGY
var _scene_flashlight_range: float = FLASHLIGHT_RANGE

var _near_ray := PhysicsRayQueryParameters3D.new()
var _near_excluded: Array[RID] = []
var _near_exclusions_left: float = 0.0
var _near_field_scale: float = 1.0
var _near_target := 1.0
var _near_direction := Vector3.ZERO
var _near_left := 0.0
var _held_flicker_scale: float = 1.0
var _contact_ready_ms := 0
var _light_input_seen := false

static func near_field_multiplier(distance_m: float) -> float:
	# Cycle 53: 0.56 floor keeps close asphalt under steep downward pitch clearly lit without white blowout.
	return lerpf(0.56, 1.0, smoothstep(0.0, 2.2, distance_m))

## The eye narrows in front of a surface that throws the beam straight back. Without it the middle of the pool burns out to white and all of
## the falloff is squeezed into a hard ring; beyond this reach the beam has its whole power.
const DAZZLE_REACH_M := 9.0

static func dazzle_multiplier(distance_m: float) -> float:
	return lerpf(0.40, 1.0, smoothstep(1.0, DAZZLE_REACH_M, distance_m))

func _update_flashlight_near_field(delta: float) -> void:
	if not flashlight_enabled:
		_near_left = 0.0
		return
	var camera := get_viewport().get_camera_3d()
	var origin := camera.global_position if camera != null else flashlight.global_position
	var forward := -camera.global_basis.z if camera != null else -flashlight.global_basis.z
	_near_left -= delta
	_near_exclusions_left -= delta
	if _near_exclusions_left <= 0.0:
		_near_exclusions_left = 0.25
		_near_excluded.clear()
		_near_excluded.append(get_rid())
		if get_tree().has_group(&"well_enemy_cap"):
			for cap: CollisionObject3D in get_tree().get_nodes_in_group(&"well_enemy_cap"):
				_near_excluded.append(cap.get_rid())
		_near_ray.collision_mask = 1
		_near_ray.exclude = _near_excluded
	# Keep turns and approaches responsive, but do not re-query a still
	# camera 60 times a second. Smooth the exposure every physics frame.
	if _near_left <= 0.0 or _near_ray.from.distance_squared_to(origin) > 0.12 * 0.12 or forward.dot(_near_direction) < 0.999:
		_near_left = 0.10 if OS.has_feature("android") else 0.05
		_near_direction = forward
		_near_ray.from = origin
		_near_ray.to = origin + forward * DAZZLE_REACH_M
		var hit := get_world_3d().direct_space_state.intersect_ray(_near_ray)
		var reach := origin.distance_to(hit.position) if not hit.is_empty() else DAZZLE_REACH_M
		_near_target = near_field_multiplier(reach) * dazzle_multiplier(reach)
	_near_field_scale = lerpf(_near_field_scale, _near_target, 1.0 - exp(-delta * (32.0 if _near_target < _near_field_scale else 8.0)))

func _update_low_battery_flicker() -> void:
	if flashlight_stats == null:
		return
	if _base_flashlight_energy < 0.0:
		_base_flashlight_energy = flashlight.light_energy
	# A hidden spot has no rendered reach. Retain its nominal energy, just
	# like a culled lamp, so restoring visibility never exposes a black beam.
	if not flashlight_enabled and not flashlight.visible:
		_flicker_next_msec = 0
		_flickering = false
		_held_flicker_scale = 1.0
		if is_instance_valid(_near_spill):
			_near_spill.visible = false
			_near_spill.light_energy = 0.0
		if flashlight.light_energy != _base_flashlight_energy:
			flashlight.light_energy = _base_flashlight_energy
		return
	var fraction := battery / maxf(battery_max, 0.001)
	var low := flashlight_enabled and fraction < _LampResponse.WARNING_FRACTION
	if low and not _low_battery_warned and _light_audio_ready():
		AudioManager.play_sfx(preload("res://assets/audio/sfx/ui_error.ogg"), -8.0)
	# Don't replay the warning every time a nearly empty torch is toggled.
	_low_battery_warned = low or (_low_battery_warned and fraction < _LampResponse.WARNING_FRACTION)
	var beam := HorrorTension.get_flashlight_beam_multiplier()
	var flicker: bool = low \
		and not _flashlight_stability_maxed \
		and not bool(SettingsManager.get_setting("reduce_flash", false))
	if flicker:
		_flickering = true
		var now: int = Time.get_ticks_msec()
		if now >= _flicker_next_msec:
			_flicker_next_msec = now + FLICKER_HOLD_MSEC
			var previous := _held_flicker_scale
			_held_flicker_scale = _LampResponse.warning_scale(fraction, now)
			if previous - _held_flicker_scale > 0.016 and now >= _contact_ready_ms and _light_audio_ready():
				_contact_ready_ms = now + _CONTACT_GAP_MS
				AudioManager.play_sfx(_CONTACT_TICK, -24.0, &"Environment")
	else:
		_flicker_next_msec = 0
		_flickering = false
		_held_flicker_scale = 1.0
	var energy: float = _base_flashlight_energy * beam * _beam_ramp * _held_flicker_scale * _near_field_scale * _strobe_scale * _surge_scale
	if not is_equal_approx(flashlight.light_energy, energy):
		flashlight.light_energy = energy
	if is_instance_valid(_near_spill):
		var spill_on := flashlight_enabled and flashlight.visible and battery > 0.0 and _beam_ramp > 0.01
		_near_spill.visible = spill_on
		_near_spill.light_color = flashlight.light_color
		_near_spill.light_energy = (1.95 * beam * _beam_ramp * _held_flicker_scale) if spill_on else 0.0

func _shop_flashlight_brightness_mult() -> float:
	if UpgradeSystem != null and UpgradeSystem.is_applied(&"upgrade_flashlight_brightness"):
		return 1.25
	return 1.0

func _shop_flashlight_drain_mult() -> float:
	if UpgradeSystem != null and UpgradeSystem.is_applied(&"upgrade_flashlight_battery"):
		return 0.60
	return 1.0

func refresh_shop_flashlight_upgrades() -> void:
	if flashlight == null:
		return
	_scene_flashlight_energy = FLASHLIGHT_ENERGY
	_base_flashlight_energy = _scene_flashlight_energy * (1.0 + _flashlight_brightness_bonus) * _shop_flashlight_brightness_mult()
	refresh_flashlight_optics()
	flashlight.light_energy = _base_flashlight_energy
	# Entitlement changes and optics initialization both come through here.
	# Keep the return colour current even while UV is active.
	_flashlight_color = (PATRON_FLASHLIGHT_COLOR if BillingService != null and BillingService.is_patron() else _default_flashlight_color) * MetaLoop.tint_color()
	if not _uv_on:
		flashlight.light_color = _flashlight_color

func apply_flashlight_upgrades(levels: Dictionary) -> void:
	if not levels:
		return
	var fl_up := get_node_or_null("/root/FlashlightUpgradeManager")
	if not fl_up:
		return
	_flashlight_brightness_bonus = fl_up.get_bonus("brightness")
	var s_bonus: float = fl_up.get_bonus("stability")
	var a_bonus: float = fl_up.get_bonus("angle")
	var bat_bonus: float = fl_up.get_bonus("battery")
	_upgrade_range_bonus = fl_up.get_bonus("range")
	_normal_beam_angle = FLASHLIGHT_ANGLE + a_bonus * FLASHLIGHT_UPGRADE_SHARE
	_beam_core_angle = _normal_beam_angle
	refresh_flashlight_optics()
	_flashlight_battery_bonus = bat_bonus
	_flashlight_drain_cut = s_bonus
	_flashlight_stability_maxed = fl_up.get_level("stability") >= fl_up.get_max_level()
	refresh_shop_flashlight_upgrades()
	refresh_battery_max()
	refresh_flashlight_range()

## GAME_AUDIT/arena design audit P5: battery_max used to be set incrementally
## from two places (this upgrade bonus here, "+= 25" per skill rank in
## skill_tree_manager.gd) - whichever wrote last silently discarded the
## other's contribution. Recomputed from scratch from both live sources
## every time either changes, so order no longer matters.
var _flashlight_battery_bonus: float = 0.0
## GDD.md:79 (G12b): flicker below the low-battery threshold, cleared by the
## max-level Stability upgrade (L5).
var _flashlight_stability_maxed: bool = false
## GDD.md:88-93: Stability L1-L5 = -10%..-50% battery drain.
var _flashlight_drain_cut: float = 0.0
var _flashlight_brightness_bonus: float = 0.0
var _base_flashlight_energy: float = -1.0
var _flickering: bool = false
var _low_battery_warned: bool = false
## v10 N034: the swing of the low-battery light was drawn on every physics frame (60 a second on the default settings); the light now changes at most three times a second (WCAG 2.3.1, docs/GAMEFEEL_SPEC.md).
const FLICKER_HOLD_MSEC: int = _LampResponse.HOLD_MS
var _flicker_next_msec: int = 0
const BATTERY_PER_SKILL_LVL: float = 25.0

func refresh_battery_max() -> void:
	var skill_lvl: int = SkillTreeManager.get_skill_level(&"battery_capacity") if SkillTreeManager else 0
	battery_max = 100.0 * (1.0 + _flashlight_battery_bonus + ProgressTracker.battery_bonus) + BATTERY_PER_SKILL_LVL * skill_lvl
	battery = minf(battery, battery_max)
	EventBus.player_battery_changed.emit(battery / battery_max)

## Static audit 2026-09-08: "light_radius" skill was purchasable but nothing
## ever read it. Called from apply_flashlight_upgrades() above and from
## SkillTreeManager when light_radius is unlocked, so whichever source
## changes last still sees the other's contribution.
func refresh_flashlight_range() -> void:
	var skill_lvl: int = SkillTreeManager.get_skill_level(&"light_radius") if SkillTreeManager else 0
	_scene_flashlight_range = FLASHLIGHT_RANGE
	flashlight.spot_range = _scene_flashlight_range * (1.0 + 0.2 * skill_lvl) + _upgrade_range_bonus

## The flash of the strobe flashlight and its sparks in front of the lens (scenes/vfx/vfx_strobe.tscn, W7); the sparks are not made with Reduce Flash.
func _strobe_effects() -> void:
	_strobe_flash()
	if not bool(SettingsManager.get_setting("reduce_flash", false)):
		_EffectPool.spawn(preload("res://scenes/vfx/vfx_strobe.tscn"), flashlight.global_position - flashlight.global_transform.basis.z * 0.6, get_tree())

## N037: a damage-over-time tick is not a monster hit: it takes its health without
## the hurt sound, the direction indicator, the phone vibration or
## the 0.8 s mercy window, and a tick that falls inside an open window is not swallowed.
func apply_dot(amount: float, _type: EnemyRosterData.DamageType = EnemyRosterData.DamageType.BLUNT) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	if _net_active and not is_multiplayer_authority():
		return
	if hp <= 0.0 or GameManager.is_win():
		return
	_since_hurt = 0.0
	hp = clampf(hp - amount / SettingsManager.difficulty_scale("player_hp"), 0.0, stats.max_hp)
	EventBus.player_health_changed.emit(hp / stats.max_hp)
	if hp <= 0.0:
		_die()


func _exit_tree() -> void:
	_cancel_pulses()
	_cancel_hide_tween()
	if is_instance_valid(BillingService) and BillingService.entitlements_changed.is_connected(refresh_shop_flashlight_upgrades):
		BillingService.entitlements_changed.disconnect(refresh_shop_flashlight_upgrades)
	if not is_instance_valid(SecurityVault):
		return
	for key in ["hp", "max_hp", "stamina", "stamina_max", "battery", "battery_max"]:
		SecurityVault.forget_runtime_guard(StringName("runtime_player_%s_%d" % [key, get_instance_id()]))
