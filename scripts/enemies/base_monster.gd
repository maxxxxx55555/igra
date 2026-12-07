class_name BaseMonster
extends CharacterBody3D

const _HIT_SFX := preload("res://assets/audio/sfx/sfx_hit.ogg")
const _ROSTER := preload("res://data/balance/enemy_stats.tres")
const _Rig := preload("res://scripts/enemies/monster_rig.gd")
## A hit of this share of the hit points staggers a monster: its next attack waits STAGGER_SEC (A5).
const HEAVY_HIT: float = 0.3
const STAGGER_SEC: float = 0.25
const MELEE_RECOVERY: float = 0.18
const MAX_MELEE_DAMAGE: float = 200.0
## What a dead body keeps lying there after it has fallen; the low tier frees it as soon as it is down.
const CORPSE_LINGER: float = 1.5
## A warm two-point catchlight that only shows while the flashlight actually
## reaches the head: a silhouette in the beam reads as a creature, not a dark
## cut-out. Unshaded + emissive so it survives the night grade without adding
## a Light3D to the four-slot budget.
const EYE_GLINT_COLOR: Color = Color("#c9b88a")
const EYE_GLINT_ENERGY: float = 0.08

enum State { IDLE, PATROL, INVESTIGATE, CHASE, ATTACK, FLEE, STUN, DEAD, SHATTER_LAMP }

@export var monster_id: StringName = &"base_monster"
@export var max_hp: float = 50.0
@export var speed: float = 2.0
@export var chase_speed: float = 3.0
@export var attack_damage: float = 10.0
@export var attack_cooldown: float = 1.5
@export var attack_range: float = 1.5
@export var detect_range: float = 10.0
@export var vision_range: float = 10.0
@export var vision_angle: float = 90.0
@export var peripheral_range: float = 0.0
@export var peripheral_angle: float = 0.0
@export var noise_threshold: float = 0.3
@export var patrol_radius: float = 5.0
@export var armor: float = 0.0
@export var light_damage_per_sec: float = 0.0
@export var stun_duration: float = 2.0
@export var flee_duration: float = 3.0
@export var light_flee: bool = true

var ai_state: State = State.IDLE
var hp: float = 0.0
var _hp_initialized: bool = false
var _ng_scaled: bool = false
var player_ref: Node3D = null
var attack_timer: float = 0.0
var _nav_agent: NavigationAgent3D
var _detect_area: Area3D
var _idle_timer: float = 0.0
var _base_speed: float = 5.0
var _stun_timer: float = 0.0
var _flee_timer: float = 0.0
var _investigate_timer: float = 0.0
var _investigate_point: Vector3 = Vector3.ZERO
## GDD.md:214-215 (S04): after losing the player a monster searches for
## 10 s within 5 m of the last known point (was 5 s standing on the point).
const SEARCH_TIME: float = 10.0
const SEARCH_RADIUS: float = 5.0

## The difficulty (SettingsManager.DIFFICULTY_PRESETS) shortens the search of Easy and lengthens it on Hard.
func _search_time() -> float:
	return SEARCH_TIME * SettingsManager.difficulty_scale("search")
var _search_center: Vector3 = Vector3.INF
var _player_hiding: bool = false
var _death_timer: float = 0.0
var _rage_active: bool = false
var _rage_timer: float = 0.0
var _slow_active: bool = false
var _vision_lost_timer: float = 0.0
var _light_exposure_timer: float = 0.0
var _is_in_flashlight: bool = false
## HorrorTensionDirector district mutators / grid-surge climax. Default 1.0
## keeps every pre-existing caller and tool scene unchanged.
var tension_speed_mult: float = 1.0
var tension_hearing_mult: float = 1.0
var _tension_stuck_sec: float = 0.0
var _tension_last_pos: Vector3 = Vector3.INF
## In the player's beam at any distance (the HUD may name it); _is_in_flashlight is the same inside the detect radius only.
var _seen_in_beam: bool = false
var _net_active: bool = false

## Сеть активна только при реальном подключении к пиру.
## Без этой проверки одиночная игра считает себя сетевой (OfflineMultiplayerPeer)
## и шлёт RPC самой себе.
func _is_networked() -> bool:
	if multiplayer == null:
		return false
	var peer := multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		return false
	return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

var _remote_pos: Vector3 = Vector3.ZERO
var _remote_rot: float = 0.0
var _net_sync_timer: float = 0.0
var _telegraph: MonsterTelegraph = null
var _recovery_left: float = 0.0
var _lunge_left: float = 0.0
var _lunge_velocity: Vector3 = Vector3.ZERO
var _lunge_scale: float = 1.0
var _lunge_hit: bool = false
const LUNGE_IMPACT: float = 0.05
var _motion_guard: AntiTunnelCollisionGuard = null
var _sight_ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _strike_ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _beam_ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _beam_holder_rid: RID
var _recycle: Callable
var _spawn_layer: int
var _spawn_mask: int
var _spawn_rotation: Vector3
var _spawn_detect_monitoring: bool
var _visibility_enabler: Node
var _visibility_process_mode: ProcessMode = Node.PROCESS_MODE_INHERIT
var _parked: bool = false
var _rig: Node = null
var _eye_glints: Array[MeshInstance3D] = []
var _glint_mat: StandardMaterial3D = null
var _glint_was_seen: bool = false

# --- status effects (P7-data2) ---
var _status_node: Node = null

## Параметры статусов, которые монстр накладывает при попадании (inflicts ростера).
const _STATUS_PARAMS: Dictionary = {
	EnemyRosterData.Status.BLEED: {"duration": 4.0, "dps": 2.0},
	EnemyRosterData.Status.BURN: {"duration": 3.0, "dps": 3.0},
	EnemyRosterData.Status.POISON: {"duration": 5.0, "dps": 1.5},
	EnemyRosterData.Status.SLOW: {"duration": 2.0, "power": 0.5},
	EnemyRosterData.Status.STUN: {"duration": 1.5},
	EnemyRosterData.Status.FEAR: {"duration": 3.0},
}

## Публичный вход для статусов НА монстра (оружие, стробоскоп, UV).
func apply_status(status: int, duration: float, dps: float = 0.0, power: float = 0.0) -> void:
	if _status_node:
		_status_node.apply(status, duration, dps, power)

## Накладывает на цель статусы из поля inflicts ростера (если цель их поддерживает).
func _inflict_statuses(target: Node) -> void:
	var inf: Array = roster_entry.get("inflicts", [])
	if inf.is_empty() or not is_instance_valid(target) or target.is_queued_for_deletion() or not target.has_method("apply_status"):
		return
	for s in inf:
		var p: Dictionary = _STATUS_PARAMS.get(int(s), {"duration": 2.0})
		if not is_instance_valid(target) or target.is_queued_for_deletion():
			return
		target.apply_status(int(s), float(p.get("duration", 2.0)), float(p.get("dps", 0.0)), float(p.get("power", 0.0)))

## GDD 6.2 group behaviour: Hounds and Hunters shout when they first see the player; the allies inside the radius
## come to the spot, each from wherever it stands (no scripted pincer).
const PACK_CALLERS: Array[StringName] = [&"hound", &"hunter"]
const PACK_CALL_RANGE: float = 15.0
## Every other monster (the boss excepted) calls its neighbours too, from a shorter distance: they come to the spot as they would to a noise.
const ALERT_RANGE: float = 8.0
var _react_timer: float = 0.0

## GDD 7: a noise (a shot, a shout, a run) inside its radius sends a monster that has not seen the player to the spot.
func _on_noise_emitted(pos: Vector2, radius: float) -> void:
	if _parked or (ai_state != State.IDLE and ai_state != State.PATROL and ai_state != State.INVESTIGATE):
		return
	var heard: float = radius * NewGamePlus.get_modifier_multiplier("hunter_hearing")
	if Vector2(global_position.x, global_position.z).distance_to(pos) <= heard:
		_enter_investigate_at(Vector3(pos.x, global_position.y, pos.y))

func _ready() -> void:
	_apply_roster_stats()
	_apply_ng_scaling()
	_ensure_hp()
	EventBus.noise_emitted.connect(_on_noise_emitted)
	_nav_agent = get_node_or_null("NavigationAgent3D")
	if not _nav_agent:
		_nav_agent = NavigationAgent3D.new()
		_nav_agent.name = "NavigationAgent3D"
		add_child(_nav_agent)
	_nav_agent.path_desired_distance = 1.0
	_nav_agent.target_desired_distance = 1.5
	_detect_area = get_node_or_null("DetectArea")
	if not _detect_area:
		_detect_area = Area3D.new()
		_detect_area.name = "DetectArea"
		var col := CollisionShape3D.new()
		var shape := SphereShape3D.new()
		shape.radius = detect_range
		col.shape = shape
		_detect_area.add_child(col)
		add_child(_detect_area)
	_detect_area.body_entered.connect(_on_detect_body_entered)
	_detect_area.body_exited.connect(_on_detect_body_exited)
	# GAME_AUDIT P1: hiding_spot.gd blocks the initial spotting raycast, but
	# nothing told an already-CHASE/ATTACK monster the player went hidden -
	# it kept pathing to and hitting the exact hiding position. Real LOS
	# would be the correct model; this is the reuse-before-write version of
	# "the monster loses the player" using the signal that already exists.
	EventBus.player_hiding_changed.connect(_on_player_hiding_changed)
	var hider: Node = get_tree().get_first_node_in_group("player")
	_player_hiding = hider != null and hider.get("_in_hiding") == true
	add_to_group("enemies")
	add_to_group("monsters")
	_status_node = load("res://scripts/enemies/status_effects.gd").new()
	_status_node.mob = self
	add_child(_status_node)
	# ВАЖНО: multiplayer_peer != null истинно и в одиночной игре — там висит
	# OfflineMultiplayerPeer. С таким «активным» _net_active _sync_broadcast()
	# слал .rpc() каждые 0.1 с на каждого монстра, то есть RPC самому себе.
	_net_active = _is_networked()
	if _net_active:
		set_multiplayer_authority(1)
	_telegraph = get_node_or_null("MonsterTelegraph") as MonsterTelegraph
	if _telegraph == null:
		_telegraph = MonsterTelegraph.new()
		_telegraph.name = "MonsterTelegraph"
		add_child(_telegraph)
	_build_visual()
	_sight_ray.exclude = [get_rid()]
	_strike_ray.exclude = [get_rid()]
	_strike_ray.collision_mask = 1
	if monster_id == &"hound" or monster_id == &"hunter" or monster_id == &"shadow" \
			or monster_id == &"crawler" or monster_id == &"brute":
		_motion_guard = AntiTunnelCollisionGuard.new()
		_motion_guard.auto_harden_world_on_ready = false
		add_child(_motion_guard)
	_spawn_layer = collision_layer
	_spawn_mask = collision_mask
	_spawn_rotation = rotation
	_spawn_detect_monitoring = _detect_area.monitoring
	_visibility_enabler = get_node_or_null("VisibilityEnabler")
	if is_instance_valid(_visibility_enabler):
		_visibility_process_mode = _visibility_enabler.process_mode

func _build_visual() -> void:
	if get_node_or_null("VisualRoot"):
		return
	_rig = _Rig.new()
	_rig.build(self, monster_id)
	_build_eye_glint()

## One shared tiny sphere and one shared material per monster; hidden until the
## beam reaches the head, so it costs no draw call in an empty frame.
func _build_eye_glint() -> void:
	var head: MeshInstance3D = _rig.get("_head") as MeshInstance3D
	if head == null:
		return
	_glint_mat = StandardMaterial3D.new()
	_glint_mat.albedo_color = EYE_GLINT_COLOR
	_glint_mat.emission_enabled = true
	_glint_mat.emission = EYE_GLINT_COLOR
	_glint_mat.emission_energy_multiplier = EYE_GLINT_ENERGY
	_glint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var sphere := SphereMesh.new()
	sphere.radius = 0.026
	sphere.height = 0.052
	sphere.radial_segments = 6
	sphere.rings = 4
	for side in [-1.0, 1.0]:
		var mi := MeshInstance3D.new()
		mi.name = "EyeGlint"
		mi.mesh = sphere
		mi.material_override = _glint_mat
		mi.position = Vector3(side * 0.11, 0.04, -0.26)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		head.add_child(mi)
		_eye_glints.append(mi)

func _set_eye_glint(on: bool) -> void:
	if on == _glint_was_seen:
		return
	_glint_was_seen = on
	for mi in _eye_glints:
		if is_instance_valid(mi):
			mi.visible = on
	if _rig != null:
		var mat := _rig.get("_mat") as StandardMaterial3D
		if mat != null:
			mat.rim = 0.52 if on else 0.30
			mat.rim_tint = 0.60 if on else 0.40

## Применяет канон-статы из data/balance/enemy_stats.tres по monster_id.
## Наследники задают monster_id (либо ai_id который мапится через
## EnemyRosterData.AI_TO_ROSTER). Нечисловые поля (поведение, сопротивления,
## weak_spot) остаются в `roster_entry` для внешних систем (loot, encyclopedia).
var roster_entry: Dictionary = {}

func _apply_roster_stats() -> void:
	roster_entry = _ROSTER.get_entry_for_ai(monster_id)
	if roster_entry.is_empty():
		return
	max_hp = float(roster_entry.get("hp", max_hp))
	attack_damage = float(roster_entry.get("damage", attack_damage))
	armor = float(roster_entry.get("armor", armor)) / 100.0
	var spd: float = float(roster_entry.get("speed", 0.0))
	if spd > 0.0:
		_base_speed = spd
		chase_speed = spd
		speed = spd
	attack_range = float(roster_entry.get("attack_range", attack_range))
	detect_range = float(roster_entry.get("detect_range", detect_range))
	vision_range = maxf(vision_range, detect_range)

## hp инициализируется здесь, а не только в _ready(): монстр попадает в группы
## ещё до входа в дерево, и урон, прилетевший раньше _ready(), бил по hp = 0
## (мгновенная смерть), после чего _ready() воскрешал труп на полном здоровье.
func _ensure_hp() -> void:
	if _hp_initialized:
		return
	_hp_initialized = true
	hp = max_hp

## Вызывается до _ensure_hp(), чтобы hp сразу считался от отмасштабированного
## max_hp. Раньше шёл через call_deferred и накручивал множители повторно.
func _apply_ng_scaling() -> void:
	if _ng_scaled:
		return
	_ng_scaled = true
	# The difficulty pick (SettingsManager.DIFFICULTY_PRESETS) scales what a monster has and deals; Normal is the game as tuned.
	max_hp *= SettingsManager.difficulty_scale("monster_hp")
	attack_damage *= SettingsManager.difficulty_scale("monster_damage")
	var ngp := get_node_or_null("/root/NewGamePlus")
	if ngp == null or not ngp.is_ng_plus_active():
		return
	var m_hp: float = ngp.get_enemy_hp_multiplier()
	var m_dmg: float = ngp.get_enemy_damage_multiplier()
	if m_hp != 1.0:
		max_hp *= m_hp
	if m_dmg != 1.0:
		attack_damage *= m_dmg

## Winnability: если Архитектор и игрок разошлись дальше 15 м (бот после
## сталк-наджа/доджа ушёл за пределы арены и кружит), бой сам себя не
## починит — босс в P2/P3 к игроку не телепортируется. Возвращаем босса к
## игроку, как это делает его же P1-телепорт.
var _boss_far_timer: float = 0.0
## Measured rescue threshold (see the comment on its use below): a real
## chase-pathing dip ran Y -1 -> -33 over ~90s, so any vertical separation
## this large is never legitimate gameplay.
const _Y_DIP_TELEPORT: float = 3.0

func _boss_keep_near_player(delta: float) -> void:
	if not is_in_group("boss") or ai_state == State.DEAD:
		return
	if not player_ref or not is_instance_valid(player_ref):
		# player_ref ставится только DetectArea: если бот улетел за её
		# радиус, босс терял игрока навсегда. Добираем ссылку по группе.
		player_ref = get_tree().get_first_node_in_group("player")
	if not player_ref or not is_instance_valid(player_ref):
		return
	# Boss-phase softlock (IDEAL_GAP_REPORT #2): measured via 2026-09-20
	# autoplay logs — P2/P3 chase pathing occasionally dips the boss below
	# the arena floor (Y -1 -> -33 over ~90s in one real run), and 3D
	# distance alone missed it: a fallen boss can still read as "close"
	# while actually unhittable, so the 10m/1.5s far-timer never fired.
	# Vertical separation is never legitimate gameplay, so it's corrected
	# immediately instead of waiting on the horizontal-wander grace period.
	if absf(global_position.y - player_ref.global_position.y) > _Y_DIP_TELEPORT and has_method("_teleport_near_player"):
		_boss_far_timer = 0.0
		call("_teleport_near_player")
		return
	if global_position.distance_to(player_ref.global_position) > 10.0:
		_boss_far_timer += delta
		if _boss_far_timer >= 1.5 and has_method("_teleport_near_player"):
			_boss_far_timer = 0.0
			call("_teleport_near_player")
	else:
		_boss_far_timer = 0.0

func _physics_process(delta: float) -> void:
	delta = AntiTunnelCollisionGuard.safe_delta(delta)
	if delta <= 0.0 or _parked:
		return
	if not is_instance_valid(player_ref) or player_ref.is_queued_for_deletion():
		player_ref = null
	_boss_keep_near_player(delta)
	_update_anim(delta)
	if _net_active:
		if not is_multiplayer_authority():
			_sync_remote(delta)
			velocity = Vector3.ZERO
			_move_body(delta)
			return
		_sync_broadcast(delta)
	if _hit_flash_left > 0.0:
		_hit_flash_left -= delta
		if _hit_flash_left <= 0.0:
			_clear_hit_flash()
	_stagger_left = maxf(0.0, _stagger_left - delta)
	_recovery_left = maxf(0.0, _recovery_left - delta)
	attack_timer = maxf(0.0, attack_timer - delta)
	if ai_state == State.DEAD:
		_state_dead(delta)
		return
	_update_light_exposure(delta)
	if ai_state == State.DEAD or is_queued_for_deletion():
		return
	_update_timers(delta)
	if _lunge_left > 0.0 and _can_deal_damage():
		velocity = _lunge_velocity
		_move_body(minf(_lunge_left, delta))
		if not _lunge_hit:
			_lunge_hit = _strike_player(attack_damage * _lunge_scale, attack_range + 0.5)
		_lunge_left = maxf(0.0, _lunge_left - delta)
		if _lunge_left <= 0.0:
			_begin_recovery()
		return
	if (_recovery_left > 0.0 or _stagger_left > 0.0) and ai_state != State.STUN:
		velocity.x = 0.0
		velocity.z = 0.0
	else:
		_tick_ai(delta)
	_apply_knockback(delta)
	_move_body(delta)


func _move_body(delta: float) -> void:
	if is_instance_valid(_motion_guard):
		_motion_guard.move_guarded(self, velocity, delta)
	else:
		if not velocity.is_finite():
			velocity = Vector3.ZERO
		move_and_slide()


## The hook ANIMATION_GUIDE.md section 4 names. The body is procedural (monster_rig.gd): it needs the speed, the vector to the player while the monster is aware of
## it and not chasing, and the start of the last telegraph cue; no skeleton and no clip.
func _update_anim(delta: float) -> void:
	if _rig == null:
		return
	var heading := Vector3.ZERO
	var unaware: bool = ai_state == State.IDLE or ai_state == State.PATROL or ai_state == State.INVESTIGATE
	if unaware and player_ref and is_instance_valid(player_ref):
		heading = player_ref.global_position - global_position
	_rig.update(delta, ai_state == State.DEAD, Vector2(velocity.x, velocity.z).length(), heading, _telegraph.last_cue_msec if _telegraph else -1, _telegraph.last_cue_windup if _telegraph else _Rig.WINDUP)

## GDD §5.1: Slam (3rd melee combo hit) carries 1.5m knockback, and a
## backstab checks the target's facing — player_3d.gd's _on_attack_hit()
## already computed both and called these via has_method(), but neither
## existed anywhere, so knockback/backstab silently never fired.
var _knockback_vel: Vector3 = Vector3.ZERO
var _stagger_left: float = 0.0
var _knockback_timer: float = 0.0
const _KNOCKBACK_DECAY: float = 6.0

func apply_knockback(impulse: Vector3) -> void:
	if ai_state == State.DEAD or not impulse.is_finite():
		return
	# Босс почти неподъёмный: полное отключение отброса ломало повторные
	# срабатывания AttackArea (босс стоял в боксе, а урон не проходил),
	# а полный отброс уносил Архитектора за пределы арены. Оставляем 15%
	# импульса — лёгкий джиттер, который ЧЕЙЗ босса мгновенно компенсирует.
	if is_in_group("boss"):
		impulse *= 0.15
	_interrupt_attack()
	_knockback_vel = (_knockback_vel + impulse.limit_length(60.0)).limit_length(60.0)
	_knockback_timer = 0.25

func get_facing_dir() -> Vector3:
	return -global_transform.basis.z

## Adds decaying knockback on top of whatever the AI state set this frame
## (_move_to() overwrites velocity.x/z directly, so this must run after
## _tick_ai() and before move_and_slide(), not inside movement itself).
func _apply_knockback(delta: float) -> void:
	if _knockback_timer <= 0.0:
		return
	_knockback_timer -= delta
	velocity += _knockback_vel
	_knockback_vel = _knockback_vel.move_toward(Vector3.ZERO, _KNOCKBACK_DECAY * delta)

func _tick_ai(delta: float) -> void:
	match ai_state:
		State.IDLE: _state_idle(delta)
		State.PATROL: _state_patrol(delta)
		State.INVESTIGATE: _state_investigate(delta)
		State.CHASE: _state_chase(delta)
		State.ATTACK: _state_attack(delta)
		State.FLEE: _state_flee(delta)
		State.STUN: _state_stun(delta)
		State.DEAD: _state_dead(delta)

func _update_timers(delta: float) -> void:
	if _stun_timer > 0.0:
		_stun_timer -= delta
		if _stun_timer <= 0.0:
			_stun_timer = 0.0
			if player_ref and is_instance_valid(player_ref):
				_change_state(State.CHASE)
			else:
				_change_state(State.PATROL)
		return
	if _flee_timer > 0.0:
		_flee_timer -= delta
		if _flee_timer <= 0.0:
			_flee_timer = 0.0
			if player_ref and is_instance_valid(player_ref):
				_investigate_point = player_ref.global_position
				_investigate_timer = _search_time()
				_search_center = _investigate_point
				_change_state(State.INVESTIGATE)
			else:
				_change_state(State.PATROL)
		return
	if _investigate_timer > 0.0:
		_investigate_timer -= delta
		if _investigate_timer <= 0.0:
			_change_state(State.PATROL)
		return
	if _rage_timer > 0.0:
		_rage_timer -= delta
		if _rage_timer <= 0.0:
			_rage_active = false
	if _slow_active and not _is_in_flashlight:
		_slow_active = false

func _update_light_exposure(delta: float) -> void:
	var near: bool = player_ref != null and is_instance_valid(player_ref)
	var p := player_ref if near else get_tree().get_first_node_in_group("player") as Node3D
	var fl: SpotLight3D = p.get_node_or_null("ModelPivot/FlashlightPivot/Flashlight") if p != null else null
	if not fl or not fl.visible or fl.light_energy <= 0.1:
		_is_in_flashlight = false
		_seen_in_beam = false
		_set_eye_glint(false)
		_handle_light_reaction(delta)
		return
	# the beam must reach the monster, point at it (its cone) and not be shaded by a wall; the bots aim by yaw since rc14
	var to_monster: Vector3 = global_position + Vector3(0.0, 1.0, 0.0) - fl.global_position
	var dist_sq: float = to_monster.length_squared()
	var in_cone: bool = dist_sq < fl.spot_range * fl.spot_range and (-fl.global_transform.basis.z).angle_to(to_monster) <= deg_to_rad(fl.spot_angle)
	if not in_cone:
		_seen_in_beam = false
	elif dist_sq <= 9.0 or ((Engine.get_physics_frames() + int(get_instance_id() & 3)) & 3) == 0:
		_seen_in_beam = _beam_reaches(fl.global_position, to_monster, p)
	_is_in_flashlight = _seen_in_beam and near
	_set_eye_glint(_seen_in_beam and ai_state != State.DEAD)
	_handle_light_reaction(delta)

## Nothing but this monster between the lens and its body.
func _beam_reaches(from: Vector3, to_monster: Vector3, holder: Node3D) -> bool:
	if not is_inside_tree() or not is_instance_valid(get_world_3d()):
		return false
	_beam_ray.from = from
	_beam_ray.to = from + to_monster
	var holder_rid: RID = (holder as CollisionObject3D).get_rid() if holder is CollisionObject3D else RID()
	if holder_rid != _beam_holder_rid:
		_beam_holder_rid = holder_rid
		_beam_ray.exclude = [holder_rid] if holder_rid.is_valid() else []
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(_beam_ray)
	return hit.is_empty() or hit.collider == self

func _handle_light_reaction(delta: float) -> void:
	if not _is_in_flashlight:
		_light_exposure_timer = 0.0
		return
	_light_exposure_timer += delta
	if light_damage_per_sec > 0.0 and _light_exposure_timer >= 1.0:
		_light_exposure_timer = 0.0
		take_damage(light_damage_per_sec, Vector3.ZERO, EnemyRosterData.DamageType.FIRE)

func _is_in_light() -> bool:
	return _is_in_flashlight

## Whether the player can see this monster right now: on camera, lit (the flashlight's beam or a lit pool that actually
## reaches it unshaded), with a clear eye line. The reticle, the enemy bar, the auto-aim, the damage numbers and the hit
## marker all ask it, so none of them reveals what the dark or a wall hides (the owner's rules of 2026-11-05).
func is_perceptible() -> bool:
	if not is_inside_tree() or not is_instance_valid(get_world_3d()):
		return false
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var chest := global_position + Vector3(0.0, 1.0, 0.0)
	if not cam.is_position_in_frustum(chest):
		return false
	if not _seen_in_beam and not _lit_pool_reaches(chest):
		return false
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(cam.global_position, chest))
	return hit.is_empty() or hit.collider == self

## A lit pool counts only when a light that actually renders reaches the monster unshaded: the grid's radial sum lights
## through walls, so each contributing light is ray-tested to this instance, not just its species or cell.
func _lit_pool_reaches(chest: Vector3) -> bool:
	if not is_inside_tree() or not is_instance_valid(get_world_3d()):
		return false
	for light in LightGrid.visible_lights_at(global_position, LIT_POOL):
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(light.global_position, chest))
		if hit.is_empty() or hit.collider == self:
			return true
	return false

func _state_idle(delta: float) -> void:
	velocity = Vector3.ZERO
	_idle_timer -= delta
	if _idle_timer <= 0.0:
		_idle_timer = randf_range(1.0, 4.0)
		var target := _pick_patrol_target()
		_set_nav_target(target)
		_change_state(State.PATROL)

func _state_patrol(delta: float) -> void:
	if _nav_agent and _nav_agent.is_navigation_finished():
		_idle_timer = randf_range(2.0, 5.0)
		_change_state(State.IDLE)
		return
	_move_to(_base_speed * 0.3)
	_detect_ambient()

func _state_investigate(delta: float) -> void:
	_set_nav_target(_investigate_point)
	# GAME_AUDIT/arena design audit P1: this used to re-arm the timer to a
	# flat 5.0 every tick once arrived (nav finished), which permanently
	# beat _update_timers()'s decrement - the monster reached the last-known
	# point and then searched forever, never falling back to PATROL. Arrival
	# now just means "stand here and keep watching/listening"
	# (_detect_ambient() below still runs) while the rank-scaled timer set by
	# _enter_investigate_at()/other entry points counts down normally.
	_move_to(_base_speed * 0.6)
	# Arrived: pick the next spot inside the search radius instead of
	# standing on the last known point for the whole search.
	if _search_center.is_finite() and global_position.distance_to(_investigate_point) < 1.0:
		var a := randf() * TAU
		var r := randf_range(1.5, SEARCH_RADIUS)
		_investigate_point = _search_center + Vector3(cos(a), 0.0, sin(a)) * r
	_detect_ambient()

func _state_chase(delta: float) -> void:
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	if _player_hiding:
		_enter_investigate_at(player_ref.global_position)
		return
	if _react_timer > 0.0:
		_react_timer -= delta
		velocity = Vector3.ZERO
		return
	_set_nav_target(player_ref.global_position)
	var dist := global_position.distance_to(player_ref.global_position)
	if dist <= attack_range and attack_timer <= 0.0:
		_change_state(State.ATTACK)
		return
	var spd: float = chase_speed
	if _slow_active:
		spd *= 0.5
	if _status_node:
		spd *= _status_node.speed_multiplier()
	if _rage_active:
		spd *= 1.3
	_move_to(spd)

func _state_attack(delta: float) -> void:
	if _telegraph.is_pending():
		return
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	if _player_hiding:
		_enter_investigate_at(player_ref.global_position)
		return
	var dist := global_position.distance_to(player_ref.global_position)
	if dist > attack_range:
		_change_state(State.CHASE)
		return
	if attack_timer <= 0.0:
		_perform_attack()
		attack_timer = attack_cooldown

func _state_flee(delta: float) -> void:
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	var flee_dir := (global_position - player_ref.global_position).normalized()
	_set_nav_target(global_position + flee_dir * 15.0)
	_move_to(_base_speed * 1.2)

func _state_stun(delta: float) -> void:
	velocity = Vector3.ZERO

func _state_dead(delta: float) -> void:
	velocity = Vector3.ZERO
	_death_timer -= delta
	if _death_timer <= 0.0:
		if _recycle.is_valid():
			_recycle.call(self)
		else:
			queue_free()

func park_for_reuse() -> void:
	if _parked:
		return
	_parked = true
	_interrupt_attack()
	_clear_hit_flash()
	_status_node.clear()
	player_ref = null
	remove_from_group(&"enemies")
	remove_from_group(&"monsters")
	_detect_area.monitoring = false
	collision_layer = 0
	collision_mask = 0
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED


func reactivate_at(pos: Vector3) -> void:
	if not _parked:
		return
	global_position = pos
	rotation = _spawn_rotation
	hp = max_hp
	ai_state = State.IDLE
	velocity = Vector3.ZERO
	_idle_timer = 0.0
	_death_timer = 0.0
	_stun_timer = 0.0
	_flee_timer = 0.0
	_investigate_timer = 0.0
	_search_center = Vector3.INF
	_stagger_left = 0.0
	_recovery_left = 0.0
	_knockback_timer = 0.0
	_knockback_vel = Vector3.ZERO
	_react_timer = 0.0
	_rage_active = false
	_rage_timer = 0.0
	_slow_active = false
	_vision_lost_timer = 0.0
	_light_exposure_timer = 0.0
	_is_in_flashlight = false
	_seen_in_beam = false
	_set_eye_glint(false)
	_tension_stuck_sec = 0.0
	_tension_last_pos = Vector3.INF
	_cue_cooldown.clear()
	var player: Node = get_tree().get_first_node_in_group(&"player")
	_player_hiding = is_instance_valid(player) and player.get(&"_in_hiding") == true
	_status_node.clear()
	_reset_enemy_runtime()
	if is_instance_valid(_rig):
		_rig.reset_posture()
	collision_layer = _spawn_layer
	collision_mask = _spawn_mask
	add_to_group(&"enemies")
	add_to_group(&"monsters")
	_parked = false
	_detect_area.monitoring = _spawn_detect_monitoring
	process_mode = Node.PROCESS_MODE_INHERIT
	set_physics_process(true)
	visible = true
	if is_instance_valid(_visibility_enabler):
		_visibility_enabler.process_mode = _visibility_process_mode
		_visibility_enabler.call(&"_refresh")


func _reset_enemy_runtime() -> void:
	_set_nav_target(global_position)


func _detect_ambient() -> void:
	if player_ref and is_instance_valid(player_ref):
		var noise_val: float = 0.0
		if player_ref.has_method("get_noise_level"):
			noise_val = player_ref.get_noise_level()
		if noise_val * maxf(0.1, tension_hearing_mult) > noise_threshold and noise_val > 0.0:
			_enter_investigate_at(player_ref.global_position)
		if _can_see_player():
			_change_state(State.CHASE)

## Shared by "heard a noise" (_detect_ambient) and "lost the hidden player"
## (_state_chase): go search the last known point instead of tracking blind.
func _enter_investigate_at(pos: Vector3) -> void:
	_investigate_point = pos
	# PLAN.md Stage 3: Stealth skill "cold_trail" (0.2/level, max 2) -
	# shortens how long enemies keep searching after losing the player.
	var cold_trail_lvl: int = SkillTreeManager.get_skill_level(&"cold_trail") if SkillTreeManager else 0
	_investigate_timer = _search_time() * (1.0 - 0.2 * cold_trail_lvl)
	_search_center = pos
	_change_state(State.INVESTIGATE)

func _on_player_hiding_changed(hiding: bool) -> void:
	_player_hiding = hiding

func _perform_attack() -> void:
	if not player_ref or not is_instance_valid(player_ref) or not player_ref.has_method("take_damage"):
		return
	if _telegraph:
		_telegraph.warn(_deal_damage, MonsterTelegraph.WARN_DURATION)
	else:
		_deal_damage()

func _can_deal_damage() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and not GameManager.is_dead() and ai_state != State.DEAD and ai_state != State.STUN and _knockback_timer <= 0.0 and _stagger_left <= 0.0

func _deal_damage() -> void:
	_begin_recovery()
	_strike_player(attack_damage, attack_range + 0.5)


func _begin_recovery(duration: float = MELEE_RECOVERY) -> void:
	_recovery_left = duration
	velocity.x = 0.0
	velocity.z = 0.0


func _warn_lunge(speed_mps: float, damage_scale: float = 1.0, windup: float = 0.12) -> void:
	if not is_instance_valid(player_ref) or _player_hiding or not _can_deal_damage():
		return
	var direction: Vector3 = player_ref.global_position - global_position
	direction.y = 0.0
	_lunge_velocity = direction.normalized() * speed_mps
	_lunge_scale = damage_scale
	_change_state(State.ATTACK)
	attack_timer = attack_cooldown
	_telegraph.warn(_start_lunge, windup)


func _start_lunge() -> void:
	if ai_state != State.ATTACK or not _can_deal_damage():
		return
	_lunge_left = LUNGE_IMPACT
	_lunge_hit = false


func _interrupt_attack() -> void:
	_lunge_left = 0.0
	if is_instance_valid(_telegraph):
		_telegraph.cancel_flash()
	attack_timer = 0.0


func _strike_player(amount: float, reach: float) -> bool:
	var target: Node3D = player_ref
	if not _can_deal_damage() or _player_hiding or not is_instance_valid(target) \
			or target.is_queued_for_deletion() or not target.has_method(&"take_damage"):
		return false
	if not target.global_position.is_finite() or not is_finite(amount) or amount <= 0.0 or not is_finite(reach) \
			or global_position.distance_squared_to(target.global_position) > reach * reach:
		return false
	_strike_ray.from = global_position + Vector3.UP * 0.6
	_strike_ray.to = target.global_position + Vector3.UP * 0.6
	if not get_world_3d().direct_space_state.intersect_ray(_strike_ray).is_empty():
		return false
	var damage: float = clampf(amount, 0.0, MAX_MELEE_DAMAGE)
	target.call(&"take_damage", damage, global_position)
	_inflict_statuses(target)
	EventBus.enemy_attack.emit(int(damage))
	return true


func _can_see_player() -> bool:
	if not player_ref or not is_instance_valid(player_ref):
		return false
	# Модификатор NG+ "ghost": Crawlers полностью игнорируют игрока.
	if monster_id == &"crawler" and NewGamePlus.get_modifier_toggle("crawlers_ignore"):
		return false
	var ranges := _sight_ranges()
	var vrange := ranges.x
	var prange := ranges.y
	var dist := global_position.distance_to(player_ref.global_position)
	if dist > vrange:
		# Check peripheral vision
		if prange > 0.0 and dist <= prange:
			var dir_to := (player_ref.global_position - global_position).normalized()
			var forward := -global_transform.basis.z.normalized()
			var angle := acos(clampf(dir_to.dot(forward), -1.0, 1.0))
			if angle <= deg_to_rad(peripheral_angle):
				return _check_line_of_sight()
		return false
	var dir_to := (player_ref.global_position - global_position).normalized()
	var forward := -global_transform.basis.z.normalized()
	var angle := acos(clampf(dir_to.dot(forward), -1.0, 1.0))
	if angle > deg_to_rad(vision_angle * 0.5):
		# Check peripheral vision
		if prange > 0.0 and dist <= prange and angle <= deg_to_rad(peripheral_angle * 0.5):
			return _check_line_of_sight()
		return false
	return _check_line_of_sight()

## GDD §7 / S02: without a light in a dark district a monster notices the player from 3 m at most.
const DARK_SIGHT_CAP: float = 3.0
## The light grid's brightness that counts as standing in a lamp's pool: a dim lamp of the partial stage still lights its own cell.
const LIT_POOL: float = 0.12

## Vision and peripheral range after the player's visibility and the low_profile skill.
func _sight_ranges() -> Vector2:
	var vrange := vision_range
	var prange := peripheral_range
	var acquiring: bool = ai_state in [State.IDLE, State.PATROL, State.INVESTIGATE]
	var light_off: bool = player_ref.get("flashlight_enabled") == false
	# docs/DESIGN_AUDIT_ARENA.md P2 low_profile: -10%/level to both sight
	# ranges, avoidance only. Acquire-states only (not an active CHASE),
	# player must be sneaking with the flashlight off, boss excluded.
	if not is_in_group("boss") and acquiring and player_ref.has_method("is_sneaking") \
			and player_ref.is_sneaking() and light_off:
		var lp_lvl: int = SkillTreeManager.get_skill_level(&"low_profile") if SkillTreeManager else 0
		var mult := 1.0 - 0.10 * lp_lvl
		vrange *= mult
		prange *= mult
	if player_ref.has_method("get_visibility_scale"):
		var vis: float = player_ref.get_visibility_scale()
		vrange *= vis
		prange *= vis
		# the dark hides a player whose own light is off, but not one who stands in the pool of a lit lamp
		if acquiring and light_off and PowerGrid.get_stage(StringName(DistrictManager.current_district)) < DistrictData.Stage.STREETS \
				and not LightGrid.is_lit(player_ref.global_position, LIT_POOL):
			vrange = minf(vrange, DARK_SIGHT_CAP)
			prange = minf(prange, DARK_SIGHT_CAP)
	return Vector2(vrange, prange)

func _check_line_of_sight() -> bool:
	if not is_inside_tree() or not is_instance_valid(player_ref) or not player_ref.global_position.is_finite():
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	_sight_ray.from = global_position + Vector3.UP
	_sight_ray.to = player_ref.global_position + Vector3.UP
	var result: Dictionary = space.intersect_ray(_sight_ray)
	return not result.is_empty() and result.get("collider") == player_ref

func _move_to(spd: float) -> void:
	if not is_instance_valid(_nav_agent) or not _nav_agent.is_inside_tree() or not is_finite(spd):
		return
	spd *= clampf(tension_speed_mult, 0.5, 2.0)
	var next_pos := _nav_agent.get_next_path_position()
	var dir := (next_pos - global_position).normalized()
	dir.y = 0.0
	## Corner unstick: a stalker pinned against a building wall used to keep
	## pushing into it forever. After ~0.8 s of no displacement, slide along
	## the wall for a moment, then resume the nav path.
	if (ai_state == State.CHASE or ai_state == State.FLEE) and dir.length_squared() > 0.001:
		if _tension_last_pos.is_finite() and global_position.distance_to(_tension_last_pos) < 0.02:
			_tension_stuck_sec += get_physics_process_delta_time()
			if _tension_stuck_sec > 0.8:
				var side := Vector3(-dir.z, 0.0, dir.x) * (1.0 if fmod(_tension_stuck_sec, 1.6) < 0.8 else -1.0)
				dir = (dir + side * 0.75).normalized()
				_tension_stuck_sec = 0.4
		else:
			_tension_stuck_sec = 0.0
		_tension_last_pos = global_position
	if dir.length_squared() < 0.001:
		# Winnability: нав-путь не находится (цель вне навмеша — например,
		# игрок прижат к стене арены в бою с Архитектором). Раньше монстр
		# в этом случае замирал навсегда; теперь, если цель дальше 1.5 м,
		# идём к ней напрямик.
		if global_position.distance_to(_nav_agent.target_position) > 1.5:
			var straight := (_nav_agent.target_position - global_position).normalized()
			straight.y = 0.0
			velocity.x = straight.x * spd
			velocity.z = straight.z * spd
			if is_on_floor():
				velocity.y = 0.0
			else:
				velocity.y += get_gravity().y * get_physics_process_delta_time()
			_look_at_smooth(straight)
		return
	velocity.x = dir.x * spd
	velocity.z = dir.z * spd
	## move_and_slide() doesn't zero velocity.y on landing by itself (the
	## standard CharacterBody3D gotcha) — this kept adding gravity every
	## call with nothing ever resetting it. Harmless for a short chase, but
	## the boss's P2 phase can chase invisibly for a long stretch: measured,
	## velocity.y grew enough over ~30s to tunnel through the floor and free
	## -fall forever (2026-09-14 boss chase logs, Y went 1 -> -166 in 25s).
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y += get_gravity().y * get_physics_process_delta_time()
	_look_at_smooth(dir)

## atan2(-x, -z) turns -Z (the vision forward, line 543) toward dir; the old
## atan2(x, -z) faced the X-mirrored direction, so a monster walking sideways
## looked away from where it went (rc14).
func _look_at_smooth(dir: Vector3) -> void:
	if not dir.is_finite() or Vector2(dir.x, dir.z).is_zero_approx():
		return
	var target_angle: float = atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, target_angle, 10.0 * get_physics_process_delta_time())

func _pick_patrol_target() -> Vector3:
	return global_position + Vector3(randf_range(-patrol_radius, patrol_radius), 0, randf_range(-patrol_radius, patrol_radius))

func _set_nav_target(pos: Vector3) -> void:
	if is_instance_valid(_nav_agent) and _nav_agent.is_inside_tree() and pos.is_finite():
		_nav_agent.target_position = pos

func set_nav_target(pos: Vector3) -> void:
	_set_nav_target(pos)

func _on_detect_body_entered(body: Node3D) -> void:
	if not _parked and is_instance_valid(body) and body.is_in_group(&"player"):
		player_ref = body as Node3D
		if ai_state == State.IDLE or ai_state == State.PATROL:
			if _can_see_player():
				_change_state(State.CHASE)
			else:
				_investigate_point = body.global_position
				_investigate_timer = _search_time()
				_search_center = _investigate_point
				_change_state(State.INVESTIGATE)

func _on_detect_body_exited(body: Node3D) -> void:
	if is_instance_valid(body) and body == player_ref:
		player_ref = null
		if ai_state == State.CHASE or ai_state == State.ATTACK:
			_enter_investigate_at(body.global_position)

func take_damage(amount: float, src_pos: Vector3 = Vector3.ZERO, type: EnemyRosterData.DamageType = EnemyRosterData.DamageType.BULLET) -> void:
	# Paused is not a defence here: the controlled game test damages a monster while the
	# tree is paused, and real combat never calls this from a paused tick anyway.
	if _parked or not is_inside_tree() or not is_finite(amount) or amount <= 0.0:
		return
	if _net_active and not is_multiplayer_authority():

		_request_damage.rpc_id(1, amount, int(type))
		return
	_ensure_hp()
	if ai_state == State.DEAD or hp <= 0.0:
		return
	var mult: float = 1.0
	if roster_entry.has("resistances"):
		var res: Dictionary = roster_entry["resistances"]
		mult = float(res.get(int(type), 1.0))
	var reduced: float = clampf(amount, 0.0, 1000000.0) * mult * clampf(1.0 - armor, 0.0, 1.0)
	if not is_finite(reduced) or reduced <= 0.0:
		return
	hp = maxf(0.0, hp - reduced)
	_hit_feedback(reduced, src_pos)

	if player_ref and is_instance_valid(player_ref):
		if ai_state in [State.IDLE, State.PATROL, State.INVESTIGATE]:
			_change_state(State.CHASE)
	if hp <= 0.0:
		_die()

## What a landed hit shows and plays: the damage number, the sound, the flash, the flinch, the stagger of a heavy hit, the hit-stop of a boss, the sparks and the blood, the hit marker of the crosshair. The Architect
## answers his own take_damage and called none of it (v10 N059: a bullet on the final boss gave one sound and took hit points off).
func _hit_feedback(reduced: float, src_pos: Vector3) -> void:
	EventBus.enemy_damaged.emit(self, reduced)
	AudioManager.play_sound_3d(_HIT_SFX, global_position, -6.0)
	# The locating visuals (flash, sparks, blood, crosshair hit) only show for a monster the player can actually see;
	# blind fire and damage-over-time on a hidden target keep the sound and the physics but leak no position.
	var seen := is_perceptible()
	if seen:
		_hit_flash()
	if _rig:
		_rig.flinch(src_pos)
	if reduced >= max_hp * HEAVY_HIT:
		_stagger_left = STAGGER_SEC
		_interrupt_attack()
		attack_timer = maxf(attack_timer, STAGGER_SEC)
	if reduced >= max_hp * HEAVY_HIT and is_in_group("boss"):
		WowDirector.hit_stop(55.0)
	if seen:
		_spawn_vfx(_VFX_HIT, global_position + Vector3(0, 1.0, 0))
		_spawn_vfx(_VFX_BLOOD_HIT, global_position + Vector3(0, 1.0, 0), (global_position - src_pos).normalized() if src_pos != Vector3.ZERO else Vector3.ZERO)
		EventBus.crosshair_state_changed.emit(&"hit")

const _HIT_FLASH_COLOR := Color("#c9a24a")
const _HIT_FLASH_SEC: float = 0.1

var _hit_flash_left: float = 0.0
var _hit_flash_meshes: Array[MeshInstance3D] = []

func _hit_flash() -> void:
	if bool(SettingsManager.get_setting("reduce_flash", false)):
		return
	var visual: Node = get_node_or_null("VisualRoot")
	if not is_instance_valid(visual):
		return
	_clear_hit_flash()
	_hit_flash_left = _HIT_FLASH_SEC
	for node: Node in visual.find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = node as MeshInstance3D
		if mesh.material_override == null or (is_instance_valid(_telegraph) and _telegraph.is_flashing(mesh)):
			continue
		var mat: StandardMaterial3D = mesh.material_override.duplicate() as StandardMaterial3D
		if mat == null:
			continue
		mesh.set_meta(&"hit_flash_orig", mesh.material_override)
		mat.albedo_color = mat.albedo_color.lerp(_HIT_FLASH_COLOR, 0.12)
		mat.emission_enabled = false
		mesh.material_override = mat
		_hit_flash_meshes.append(mesh)

func _clear_hit_flash() -> void:
	_hit_flash_left = 0.0
	for mesh: MeshInstance3D in _hit_flash_meshes:
		if is_instance_valid(mesh) and mesh.has_meta(&"hit_flash_orig"):
			mesh.material_override = mesh.get_meta(&"hit_flash_orig") as Material
			mesh.remove_meta(&"hit_flash_orig")
	_hit_flash_meshes.clear()


@rpc("any_peer", "reliable")
func _request_damage(amount: float, type: int = int(EnemyRosterData.DamageType.BULLET)) -> void:
	if _net_active and not is_multiplayer_authority():
		return
	take_damage(clampf(amount, 0.0, 200.0), Vector3.ZERO, type as EnemyRosterData.DamageType)

func stun(duration: float = 2.0) -> void:
	if ai_state == State.DEAD or not is_finite(duration) or duration <= 0.0:
		return
	_stun_timer = maxf(_stun_timer, duration)
	_flee_timer = 0.0
	_investigate_timer = 0.0
	_change_state(State.STUN)


## Overdrive Pulse: the amber burst both stuns and physically pushes back
## stalkers inside the 9.5 m radius (HorrorTensionDirector signal).
func apply_light_stagger(duration: float, origin: Vector3) -> void:
	if ai_state == State.DEAD or not is_finite(duration) or duration <= 0.0 or not origin.is_finite():
		return
	stun(maxf(0.05, duration))
	var away: Vector3 = global_position - origin
	away.y = 0.0
	if away.length_squared() < 0.04:
		away = Vector3(cos(randf() * TAU), 0.0, sin(randf() * TAU))
	velocity = away.normalized() * maxf(chase_speed, speed) * 1.4


func retreat_from_light(origin: Vector3, duration: float) -> void:
	if ai_state == State.DEAD or not is_finite(duration) or duration <= 0.0 or not origin.is_finite():
		return
	apply_light_stagger(maxf(0.1, duration * 0.5), origin)
	_flee_timer = maxf(_flee_timer, duration)
	_change_state(State.FLEE)


func _trigger_flee() -> void:
	if flee_duration <= 0.0 or ai_state == State.FLEE or ai_state == State.DEAD or ai_state == State.STUN:
		return
	_change_state(State.FLEE)
	_flee_timer = flee_duration

func _die() -> void:
	if ai_state == State.DEAD:
		return
	_change_state(State.DEAD)
	if is_instance_valid(_visibility_enabler):
		_visibility_enabler.process_mode = Node.PROCESS_MODE_DISABLED
		process_mode = Node.PROCESS_MODE_INHERIT
		set_physics_process(true)
	_death_timer = _Rig.COLLAPSE_SEC + (0.0 if int(SettingsManager.get_setting("graphics_tier", 2)) == 0 else CORPSE_LINGER)
	EventBus.enemy_killed.emit(monster_id)
	EventBus.enemy_died.emit(global_position)
	# BREAK_REPORT B8: this emitted EventBus's own (now-removed) coins_changed
	# signal directly instead of calling CoinWallet.add() - the roll never reached the real wallet
	# at all (shop/quests use CoinWallet, so kills paid nothing spendable),
	# and the HUD (listening to this same wrong signal) displayed the raw
	# per-kill roll as if it were the total balance.
	# Модификаторы с ручкой "rewards" (Sprint) масштабируют выплату монет.
	CoinWallet.add(int(round(randi_range(5, 15) * NewGamePlus.get_modifier_multiplier("rewards"))))
	_death_effect()
	_maybe_drop_loot()

## GDD §6.2: "Loot: 30% chance from a corpse". Every monster rolls; the Sharpshooter (roster flag loot_ammo) drops a box of
## rounds, the others a battery, a medkit or scrap.
const _ITEM_PICKUP := preload("res://scenes/pickups/item_pickup_3d.tscn")
const _AMMO_BOX := preload("res://scenes/pickups/ammo_pickup.tscn")
const LOOT_CHANCE: float = 0.3
const LOOT_TABLE: Array[StringName] = [&"battery", &"medkit", &"scrap", &"scrap"]
const _VFX_HIT := preload("res://scenes/vfx/vfx_hit_spark.tscn")
const _VFX_DEATH := preload("res://scenes/vfx/vfx_blood.tscn")
const _VFX_BLOOD_HIT := preload("res://scenes/vfx/vfx_blood_hit.tscn")

func _maybe_drop_loot() -> void:
	if randf() > LOOT_CHANCE * NewGamePlus.get_loot_chance_multiplier():
		return
	var at := floor_point()
	# Ammunition carriers (Sharpshooter) drop rounds, everything else a part or a supply.
	if bool(roster_entry.get("loot_ammo", false)):
		var box := _AMMO_BOX.instantiate() as Node3D
		get_parent().add_child(box)  # beside the monster, so the district that holds it frees the drop (CORRECTION_LOG 235)
		box.global_position = at
		return
	var pickup := _ITEM_PICKUP.instantiate()
	get_parent().add_child(pickup)
	pickup.global_position = at
	if pickup.has_method("set_item"):
		pickup.set_item(LOOT_TABLE[randi() % LOOT_TABLE.size()], 1)

## Where the monster stands: its capsule is centred on the origin, so a drop lies on the floor there and not at knee height (v10 N017).
func floor_point() -> Vector3:
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	var capsule: CapsuleShape3D = col.shape as CapsuleShape3D if col != null else null
	return global_position - Vector3(0.0, capsule.height * 0.5 if capsule != null else 0.0, 0.0)

func _death_effect() -> void:
	_spawn_vfx(_VFX_DEATH, global_position + Vector3(0, 1.0, 0))

func _spawn_vfx(scene: PackedScene, pos: Vector3, direction: Vector3 = Vector3.ZERO) -> void:
	preload("res://scripts/effects/vfx_pool.gd").spawn(scene, pos, get_tree(), direction)

func _trigger_death() -> void:
	_die()


func _change_state(new_state: State) -> void:
	if ai_state == State.DEAD:
		return
	var prev := ai_state
	ai_state = new_state
	if prev != new_state:
		if new_state == State.STUN or new_state == State.DEAD or new_state == State.FLEE \
				or prev == State.SHATTER_LAMP or (prev == State.ATTACK and is_instance_valid(_telegraph) and _telegraph.is_pending()):
			_interrupt_attack()
		if new_state != State.STUN:
			_stun_timer = 0.0
		if new_state != State.FLEE:
			_flee_timer = 0.0
		if new_state != State.INVESTIGATE:
			_investigate_timer = 0.0
		if new_state == State.ATTACK:
			# Winnability: гасим остаточную скорость при входе в атаку.
			# Иначе монстр (и Архитектор в P2, когда он стоит под фонарём
			# и призывает тени) продолжал скользить с последней скоростью
			# убегая за край арены — бой становился непроходимым.
			velocity = Vector3(0.0, velocity.y, 0.0)
		if new_state == State.CHASE:
			EventBus.player_detected.emit(monster_id)
			if ai_state != new_state or is_queued_for_deletion():
				return
			play_cue(&"chase")
			if not is_in_group("boss"):
				EventBus.noise_emitted.emit(Vector2(global_position.x, global_position.z), PACK_CALL_RANGE if monster_id in PACK_CALLERS else ALERT_RANGE)
				if prev in [State.IDLE, State.PATROL, State.INVESTIGATE]:
					_react_timer = SettingsManager.difficulty_scale("reaction_sec")  # Easy: it stands noticing first
		elif new_state == State.INVESTIGATE:
			play_cue(&"investigate")
		elif new_state == State.ATTACK:
			play_cue(&"attack")

## S9.3 monster audio cues. Subclasses set CUES via _set_cues() in _ready().
## Each entry: cue name -> {"file": String, "db": float, "range": float}
var _cues: Dictionary = {}
var _cue_cooldown: Dictionary = {}

func _set_cues(cues: Dictionary) -> void:
	_cues = cues

## The file of a cue: the OGG when the conversion shipped it, the WAV of a clip under half a second otherwise, "" when neither is there (the monster stays silent, as before).
static func cue_path(file: String) -> String:
	for ext: String in [".ogg", ".ogg"]:
		var path: String = "res://assets/audio/sfx/%s%s" % [file, ext]
		if ResourceLoader.exists(path):
			return path
	return ""

## Plays a positional cue if defined; throttled so chase re-entry cannot spam.
func play_cue(cue: StringName, min_interval: float = 2.0) -> void:
	if ai_state == State.DEAD or not _cues.has(cue):
		return
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	if now - float(_cue_cooldown.get(cue, -999.0)) < min_interval:
		return
	_cue_cooldown[cue] = now
	var data: Dictionary = _cues[cue]
	var path: String = cue_path(String(data.get("file", "")))
	if path.is_empty():
		return
	var am := get_node_or_null("/root/AudioManager")
	if am == null or not am.has_method("play_sound_3d"):
		return
	# play_sound_3d() frees its player on AudioStreamPlayer3D.finished — a
	# looping stream never fires that signal, so a couple of the cue WAVs
	# (baked with loop_mode=LOOP_FORWARD for use elsewhere) were leaking a
	# never-freed, forever-looping player every re-trigger. Cues here are
	# always one-shot stingers re-triggered by game logic, not stream loops.
	var stream: AudioStream = load(path)
	if stream is AudioStreamWAV and (stream as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED:
		stream = (stream as AudioStreamWAV).duplicate()
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
	am.play_sound_3d(stream, global_position, float(data.get("db", -6.0)))

## RESCUE WAVE P2.5: boss/mini-boss encounter-start one-shot (architect/
## tvar stings) — separate from play_cue() above since those are
## repeatable attack/hit/death/step cues on a fixed .wav-path convention,
## not a single intro stinger played once per encounter.
func _play_intro_sting(path: String, db: float = -2.0) -> void:
	if not ResourceLoader.exists(path):
		return
	var am := get_node_or_null("/root/AudioManager")
	if am == null or not am.has_method("play_sound_3d"):
		return
	am.play_sound_3d(load(path), global_position, db)

func _sync_broadcast(delta: float) -> void:
	_net_sync_timer -= delta
	if _net_sync_timer > 0.0:
		return
	_net_sync_timer = 0.1
	_sync_monster_state.rpc(global_position, rotation.y, ai_state, hp)

func _sync_remote(delta: float) -> void:
	global_position = global_position.lerp(_remote_pos, minf(1.0, delta * 12.0))
	rotation.y = lerp_angle(rotation.y, _remote_rot, delta * 12.0)

@rpc("authority", "unreliable")
func _sync_monster_state(pos: Vector3, rot: float, state: int, remote_hp: float) -> void:
	if is_multiplayer_authority() or not pos.is_finite() or not is_finite(rot) \
			or state < State.IDLE or state > State.SHATTER_LAMP:
		return
	_remote_pos = pos
	_remote_rot = rot
	ai_state = state as State
	if is_finite(remote_hp) and remote_hp >= 0.0:
		hp = clampf(remote_hp, 0.0, max_hp)


