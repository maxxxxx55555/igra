class_name BaseMonster
extends CharacterBody3D

const _HIT_SFX := preload("res://assets/audio/sfx/sfx_hit.ogg")
const _ROSTER := preload("res://data/balance/enemy_stats.tres")
const _Rig := preload("res://scripts/enemies/monster_rig.gd")
## A hit of this share of the hit points staggers a monster: its next attack waits STAGGER_SEC (A5).
const HEAVY_HIT: float = 0.3
const STAGGER_SEC: float = 0.25
## What a dead body keeps lying there after it has fallen; the low tier frees it as soon as it is down.
const CORPSE_LINGER: float = 1.5
## Contact and its status payload share one short recovery window per target.
## No autoload, list of attackers or cross-scene timer survives a target.
const PACK_GRACE_MS := 480
const PACK_GRACE := &"enemy_contact_until_ms"
const _HEAVY_APPROACH := {&"brute": Vector3(0.82, 0.33, 5.8), &"destroyer": Vector3(0.70, 0.29, 5.5), &"tvar": Vector3(0.92, 0.36, 6.1)}
const _WATCHER_STARE_SEC := 0.74
const _WATCHER_ALERT_M := 14.0

enum State { IDLE, PATROL, INVESTIGATE, CHASE, ATTACK, FLEE, STUN, DEAD }

const SEARCH_STATES: Array[int] = [State.IDLE, State.PATROL, State.INVESTIGATE]
const COMBAT_STATES: Array[int] = [State.CHASE, State.ATTACK]
const INTERRUPT_STATES: Array[int] = [State.STUN, State.DEAD, State.FLEE]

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
## Where a beam has to land to light this body, in metres over its origin. A low body is missed by the height of a man.
var beam_height := 1.0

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
var _sweep_index := 0
var _sweep_turn := 0.0
var _rounding_corner := false
var _impact_hold := 0.0
var _flush_spot: HidingSpot
var _flush_left := 0.0
var _flush_beat: AudioStreamPlayer
var ambush_airborne := false
var _beam_pressure := 0.0
var _edge_dest := Vector3.INF
var _edge_left := 0.0
var _recoil := Vector3.ZERO
var _recoil_lock := 0.0
var _feedback_frame := -1
var _pellet_damage := 0.0
var _stagger_frame := -1
var _shot_point := Vector3.INF
const FLUSH_OWNER := &"witness_id"
const LOCKER_CREAK := preload("res://assets/audio/sfx/interact/cabinet_open.ogg")
const HEARTBEAT := preload("res://assets/audio/one_shots/heartbeat_low_loop.ogg")
const NOTICE_SEC := 0.42
var _notice_left := 0.0
var _player_hiding: bool = false
var _last_seen := Vector3.INF
var _contact_left := 0.0
var _tell_left := 0.0
var _patrol_left := 0.0
var _pending_curb_turn := Vector3.INF
var _lane_return := Vector3.INF
var _death_timer: float = 0.0
var _rage_active: bool = false
var _rage_timer: float = 0.0
var _slow_active: bool = false
var _light_exposure_timer: float = 0.0
var _is_in_flashlight: bool = false
## HorrorTensionDirector district mutators / grid-surge climax. Default 1.0
## keeps every pre-existing caller and tool scene unchanged.
var tension_speed_mult: float = 1.0
var tension_hearing_mult: float = 1.0
var _tension_stuck_sec: float = 0.0
var _tension_last_pos: Vector3 = Vector3.INF
var _sidestep_left := 0.0
var _sidestep_dir := Vector3.ZERO
var _sidestep_sign := 1.0
var _sight_ray := PhysicsRayQueryParameters3D.new()
var _eye_ray := PhysicsRayQueryParameters3D.new()
var _beam_ray := PhysicsRayQueryParameters3D.new()
var _beam_owner := RID()
var _contact_ray := PhysicsRayQueryParameters3D.new()
var _contact_owner := RID()
var _contact_excluded: Array[RID] = []
var _route_ray := PhysicsRayQueryParameters3D.new()
var _heavy_windup := 0.0
var _heavy_step := 0.0
var _heavy_ready := 0.0
var _heavy_heading := Vector3.ZERO
var _heavy_cue_ms := -1
var _watcher_stare := 0.0
var _watcher_release := 0.0
var _watcher_alerted := false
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
var _telegraph: Node = null
var _rig: Node = null
var _pose_elapsed := 0.0
var _eye_glints: MeshInstance3D
var _glint_anchor: MeshInstance3D
var _glint_mat: ShaderMaterial
var _glint_was_seen: bool = false

# --- status effects (P7-data2) ---
var _status_node: Node = null

## Параметры статусов, которые монстр накладывает при попадании (inflicts ростера).
const _STATUS_PARAMS: Dictionary = {
	EnemyRosterData.Status.BLEED: {"duration": 4.0, "dps": 2.0},
	EnemyRosterData.Status.BURN: {"duration": 3.0, "dps": 3.0},
	EnemyRosterData.Status.POISON: {"duration": 5.0, "dps": 1.5},
	EnemyRosterData.Status.SLOW: {"duration": 2.0, "power": 0.5},
	# Leave 0.2 s to move or dodge before the player's 0.8 s damage grace expires.
	EnemyRosterData.Status.STUN: {"duration": 0.6},
	EnemyRosterData.Status.FEAR: {"duration": 3.0},
}

## Публичный вход для статусов НА монстра (оружие, стробоскоп, UV).
func apply_status(status: int, duration: float, dps: float = 0.0, power: float = 0.0) -> void:
	if _status_node:
		_status_node.apply(status, duration, dps, power)

## Накладывает на цель статусы из поля inflicts ростера (если цель их поддерживает).
func _inflict_statuses(target: Node) -> void:
	if not is_instance_valid(target):
		return
	_mark_contact(target)
	if not target.has_method("apply_status") or not roster_entry.has("inflicts"):
		return
	const DEFAULT_PARAMS := {"duration": 2.0}
	for s in roster_entry["inflicts"]:
		if int(s) == EnemyRosterData.Status.STUN:
			var effects := target.get("status_fx") as StatusEffects
			if effects != null and effects.is_active(EnemyRosterData.Status.STUN):
				continue  # Let the active stun expire into its normal immunity.
		var p: Dictionary = _STATUS_PARAMS.get(int(s), DEFAULT_PARAMS)
		target.apply_status(int(s), float(p.get("duration", 2.0)), float(p.get("dps", 0.0)), float(p.get("power", 0.0)))

## Hounds and Hunters signal contact. Pack search targets still derive from the
## heard source, not from the live position of an unseen player.
const PACK_CALLERS: Array[StringName] = [&"hound", &"hunter"]
const PACK_CALL_RANGE: float = 15.0
## Every other monster (the boss excepted) calls its neighbours too, from a shorter distance: they come to the spot as they would to a noise.
const ALERT_RANGE: float = 8.0
var _react_timer: float = 0.0

## Store the impact, never the current position of whoever made the sound.
func _on_noise_emitted(pos: Vector2, radius: float, _intensity := 1.0, source_type := "generic") -> void:
	if ai_state not in SEARCH_STATES or is_instance_valid(_flush_spot) or _notice_left > 0.0 or ambush_airborne:
		return
	if not pos.is_finite() or not is_finite(radius) or radius <= 0.0 or not is_inside_tree() or is_queued_for_deletion():
		return
	if _ignores_player():
		return
	var stride := source_type == "stride"
	var alarm := _alarm_response(radius, stride)
	var heard := radius * _hearing_scale() * alarm
	if Vector2(global_position.x, global_position.z).distance_squared_to(pos) <= heard * heard:
		# A footstep should not overwrite the metallic impact two frames
		# later. Fresh loud events and confirmed sight can still supersede it.
		if _impact_hold > 0.0 and (stride or radius <= 8.0):
			return
		var impact := Vector3(pos.x, global_position.y, pos.y)
		if stride and ai_state == State.INVESTIGATE and _search_center.distance_squared_to(impact) < 0.8 * 0.8:
			return
		_enter_investigate_at(impact, alarm)
		_impact_hold = 1.65 if not stride and radius > 8.0 else 0.0


# Boost a sprint or metal report, not quiet feet or the hidden body.
func _alarm_response(radius: float, stride: bool) -> float:
	if radius < (9.0 if stride else 17.0):
		return 1.0
	var stage := PowerGrid.get_stage(StringName(DistrictManager.current_district))
	if stage >= DistrictData.Stage.STREETS:
		return 1.0
	var extra := SettingsManager.difficulty_scale("alarm_response") - 1.0
	return 1.0 + extra * (1.0 if stage == DistrictData.Stage.DARK else 0.5)


func _hearing_scale() -> float:
	var scale_ := clampf(tension_hearing_mult * SettingsManager.difficulty_scale("noise_reach"), 0.5, 1.9)
	# New Game+ Whisper dulls the Hunters only, as its card says.
	return scale_ * NewGamePlus.get_modifier_multiplier("hunter_hearing") * MetaLoop.mult("hunter_hearing") if monster_id == &"hunter" else scale_


## New Game+ Ghost: a Crawler takes no notice of the player, whatever it sees, hears or feels.
func _ignores_player() -> bool:
	return monster_id == &"crawler" and NewGamePlus.get_modifier_toggle("crawlers_ignore")


func _enter_tree() -> void:
	if not NoisePropagation.noise_detected.is_connected(_on_noise_emitted):
		NoisePropagation.noise_detected.connect(_on_noise_emitted)
	if not EventBus.player_hiding_changed.is_connected(_on_player_hiding_changed):
		EventBus.player_hiding_changed.connect(_on_player_hiding_changed)

static var _pack_members: Array[BaseMonster] = []

func _exit_tree() -> void:
	_pack_members.erase(self)
	if is_instance_valid(NoisePropagation) and NoisePropagation.noise_detected.is_connected(_on_noise_emitted):
		NoisePropagation.noise_detected.disconnect(_on_noise_emitted)
	if is_instance_valid(EventBus) and EventBus.player_hiding_changed.is_connected(_on_player_hiding_changed):
		EventBus.player_hiding_changed.disconnect(_on_player_hiding_changed)

func _ready() -> void:
	_sight_ray.exclude = [get_rid()]
	_sight_ray.hit_from_inside = true
	_route_ray.collision_mask = 1
	_route_ray.hit_from_inside = true
	_contact_ray.collision_mask = 1
	_contact_ray.hit_from_inside = true
	_contact_excluded.append(get_rid())
	_contact_ray.exclude = _contact_excluded
	_apply_roster_stats()
	if monster_id in PACK_CALLERS:
		_pack_members.append(self)
	_apply_ng_scaling()
	_ensure_hp()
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
	# Capture entry before a pursuer can lose contact with the hidden body.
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
	_telegraph = get_node_or_null("MonsterTelegraph")
	if _telegraph == null:
		_telegraph = load("res://scripts/enemies/monster_telegraph.gd").new()
		_telegraph.name = "MonsterTelegraph"
		add_child(_telegraph)
	# B-AUD-08: Distinct species-specific critical attack vocal bank across all 13 monsters (>= 400 ms cue).
	const WARN_SFX_BY_ID := {
		&"rotter": "res://assets/audio/sfx/mon_rotter_attack.ogg",
		&"crawler": "res://assets/audio/sfx/monster_crawler_scrape.ogg",
		&"hunter": "res://assets/audio/sfx/mon_hunter_roar.ogg",
		&"starukha": "res://assets/audio/sfx/mon_starukha_tell.ogg",
		&"hound": "res://assets/audio/sfx/mon_hound_attack.ogg",
		&"watcher": "res://assets/audio/sfx/mon_watcher_scream.ogg",
		&"sharpshooter": "res://assets/audio/sfx/mon_sniper_attack.ogg",
		&"destroyer": "res://assets/audio/sfx/monster_destroyer_hum.ogg",
		&"brute": "res://assets/audio/sfx/mon_brute_attack.ogg",
		&"burner": "res://assets/audio/sfx/mon_burner_attack.ogg",
		&"shadow": "res://assets/audio/sfx/monster_shadow_click.ogg",
		&"tvar": "res://assets/audio/sfx/mon_tvar_attack.ogg",
		&"boss": "res://assets/audio/sfx/mon_brute_attack.ogg",
	}
	var w_path: String = String(WARN_SFX_BY_ID.get(monster_id, ""))
	if not w_path.is_empty() and ResourceLoader.exists(w_path):
		_telegraph.warn_sfx_path = w_path
	_build_visual()
	child_entered_tree.connect(HorrorTension.on_monster_child_entered)

func _build_visual() -> void:
	if get_node_or_null("VisualRoot"):
		return
	_rig = _Rig.new()
	_rig.build(self, monster_id)
	_build_eye_glint()

## The head's topology determines position and count. One shaded surface
## follows the head even when the rest of the rig uses the distant pose.
func _build_eye_glint() -> void:
	var head := _rig._head as MeshInstance3D
	var lenses := _rig.eye_lenses() as Mesh
	if head == null or lenses == null:
		return
	_glint_anchor = head
	_eye_glints = MeshInstance3D.new()
	_eye_glints.name = "EyeGlint"
	_eye_glints.mesh = lenses
	_glint_mat = _Rig.eye_finish(monster_id)
	_eye_glints.material_override = _glint_mat
	_eye_glints.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_eye_glints.visible = false
	_rig._root.add_child(_eye_glints)

func _set_eye_glint(on: bool) -> void:
	if on == _glint_was_seen:
		return
	_glint_was_seen = on
	if is_instance_valid(_eye_glints):
		_eye_glints.visible = on
		if on:
			_eye_glints.global_transform = _glint_anchor.global_transform
	if _rig != null:
		var mat := _rig.get("_mat") as StandardMaterial3D
		if mat != null:
			mat.rim = MonsterOrganicMaterialPass.BEAM_RIM if on else MonsterOrganicMaterialPass.REST_RIM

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
	if not is_instance_valid(player_ref) or player_ref.is_queued_for_deletion() or not player_ref.is_inside_tree():
		player_ref = null
		return
	# Boss-phase softlock (IDEAL_GAP_REPORT #2): measured via 2026-09-20
	# autoplay logs — P2/P3 chase pathing occasionally dips the boss below
	# the arena floor (Y -1 -> -33 over ~90s in one real run), and 3D
	# distance alone missed it: a fallen boss can still read as "close"
	# while actually unhittable, so the 10m/1.5s far-timer never fired.
	# Vertical separation is never legitimate gameplay, so it's corrected
	# immediately instead of waiting on the horizontal-wander grace period.
	if _player_hiding or player_ref.get_meta("inside_well", false) or GameManager.is_dead() or GameManager.is_win():
		_boss_far_timer = 0.0
		return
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
	# VisibilityEnabler may wake a body mid-flight; the director owns its arc.
	if ambush_airborne:
		return
	delta = clampf(delta, 0.0, 0.05) if is_finite(delta) else 0.0
	if is_instance_valid(player_ref) and (not player_ref.is_inside_tree() or player_ref.is_queued_for_deletion()):
		_on_detect_body_exited(player_ref)
	_boss_keep_near_player(delta)
	_update_anim(delta)
	if _net_active:
		if not is_multiplayer_authority():
			_sync_remote(delta)
			velocity = Vector3.ZERO
			move_and_slide()
			return
		_sync_broadcast(delta)
	_stagger_left = maxf(0.0, _stagger_left - delta)
	attack_timer = maxf(0.0, attack_timer - delta)
	_recoil_lock = maxf(0.0, _recoil_lock - delta)
	_edge_left = maxf(0.0, _edge_left - delta)
	_impact_hold = maxf(0.0, _impact_hold - delta)
	_update_light_exposure(delta)
	if ai_state == State.DEAD:
		_state_dead(delta)
		_push_wound(delta)
		move_and_slide()
		return
	_update_timers(delta)
	if ai_state == State.PATROL and _pending_curb_turn.is_finite() and is_on_floor():
		_set_nav_target(_curb_turn(_pending_curb_turn))
		_pending_curb_turn = Vector3.INF
	_watch_the_lens(delta)
	_heavy_ready = maxf(0.0, _heavy_ready - delta)
	# Subclasses implement their own pursuit. Check cover before dispatch,
	# not just in the default monster's chase handler.
	if ai_state in COMBAT_STATES and not is_in_group("boss"):
		_track_contact(delta)
	if not _tick_notice(delta) and not _tick_flush(delta):
		if _stagger_left > 0.0:
			_finish_heavy_step()
			velocity.x = 0.0
			velocity.z = 0.0
		elif ai_state == State.CHASE and _react_timer > 0.0:
			_react_timer = maxf(0.0, _react_timer - delta)
			velocity = Vector3.ZERO
		elif not _heavy_pressure(delta):
			_space_pack_warnings()
			_tick_ai(delta)
	_push_wound(delta)
	_apply_knockback(delta)
	move_and_slide()

## The hook ANIMATION_GUIDE.md section 4 names. The body is procedural (monster_rig.gd): it needs the speed, the vector to the player while the monster is aware of
## it and not chasing, and the start of the last telegraph cue.
func _update_anim(delta: float) -> void:
	if _rig == null:
		return
	var heading := Vector3.ZERO
	var unaware: bool = ai_state == State.IDLE or ai_state == State.PATROL or ai_state == State.INVESTIGATE
	if ai_state == State.INVESTIGATE and _search_center.is_finite() and not _seen_in_beam:
		heading = _search_center - global_position
	elif (unaware or _seen_in_beam) and is_instance_valid(player_ref):
		heading = player_ref.global_position - global_position
	elif _seen_in_beam and is_instance_valid(_beam_holder):
		heading = _beam_holder.global_position - global_position
	# Pose LOD never throttles movement, combat, perception or the beam.
	var observer := get_viewport().get_camera_3d()
	var dist_sq := global_position.distance_squared_to(observer.global_position) if observer != null else 0.0
	var background := unaware and _notice_left <= 0.0 and not is_in_group("boss")
	var switched: bool = _rig.set_patrol_lod(background, dist_sq)
	if not switched and background and not _seen_in_beam and dist_sq > 36.0 * 36.0:
		_pose_elapsed += delta
		if _pose_elapsed < 0.05:
			return
		delta = _pose_elapsed
	_pose_elapsed = 0.0
	_rig.update(delta, ai_state == State.DEAD, Vector2(velocity.x, velocity.z).length(), heading, _telegraph.last_cue_msec if _telegraph else -1, _telegraph.last_cue_windup if _telegraph else _Rig.WINDUP)
	if _glint_was_seen and is_instance_valid(_eye_glints):
		_eye_glints.global_transform = _glint_anchor.global_transform

## GDD §5.1: Slam (3rd melee combo hit) carries 1.5m knockback, and a
## backstab checks the target's facing — player_3d.gd's _on_attack_hit()
## already computed both and called these via has_method(), but neither
## existed anywhere, so knockback/backstab silently never fired.
var _knockback_vel: Vector3 = Vector3.ZERO
var _stagger_left: float = 0.0
var _knockback_timer: float = 0.0
const _KNOCKBACK_DECAY: float = 6.0

func apply_knockback(impulse: Vector3) -> void:
	if not impulse.is_finite():
		return
	if ai_state == State.DEAD:
		return
	# Босс почти неподъёмный: полное отключение отброса ломало повторные
	# срабатывания AttackArea (босс стоял в боксе, а урон не проходил),
	# а полный отброс уносил Архитектора за пределы арены. Оставляем 15%
	# импульса — лёгкий джиттер, который ЧЕЙЗ босса мгновенно компенсирует.
	if is_in_group("boss"):
		impulse *= 0.15
	if _telegraph:
		_telegraph.cancel_flash()
	_knockback_vel += impulse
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
			if _present_target() and (is_in_group(&"boss") or _can_see_player()):
				_change_state(State.CHASE)
			elif _last_seen.is_finite() and not is_in_group(&"boss"):
				_enter_investigate_at(_last_seen)
			else:
				_change_state(State.PATROL)
		return
	if _flee_timer > 0.0:
		_flee_timer -= delta
		if _flee_timer <= 0.0:
			_flee_timer = 0.0
			if _last_seen.is_finite():
				_enter_investigate_at(_last_seen)
			else:
				_change_state(State.PATROL)
		return
	if ai_state == State.PATROL:
		_patrol_left -= delta
		# A patrol goal can be beyond a newly loaded collider. Retire it
		# early rather than walking into the same wall for the full 10 s.
		if global_position.distance_squared_to(_tension_last_pos) >= 0.01:
			_tension_last_pos = global_position
			_tension_stuck_sec = 0.0
		elif _notice_left <= 0.0:
			_tension_stuck_sec += delta
		if _patrol_left <= 0.0 or _tension_stuck_sec >= 1.2:
			_idle_timer = randf_range(0.5, 1.5)
			_change_state(State.IDLE)
	if ai_state == State.INVESTIGATE and _investigate_timer > 0.0:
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

var _beam_holder: Node3D
var _beam_light: SpotLight3D

func _update_light_exposure(delta: float) -> void:
	var near: bool = _present_target()
	var p := player_ref if near else _beam_holder
	if not is_instance_valid(p):
		if ((Engine.get_physics_frames() + get_instance_id()) & 7) != 0:
			_is_in_flashlight = false
			_seen_in_beam = false
			_set_eye_glint(false)
			return
		p = get_tree().get_first_node_in_group("player") as Node3D
	if is_instance_valid(p) and (p != _beam_holder or not is_instance_valid(_beam_light)):
		_beam_holder = p
		_beam_light = p.get_node_or_null("ModelPivot/FlashlightPivot/Flashlight")
	var fl := _beam_light
	if not is_instance_valid(fl) or not fl.is_inside_tree() or not fl.visible or fl.light_energy <= 0.1:
		var was_lit := _is_in_flashlight
		_is_in_flashlight = false
		if was_lit:
			_handle_light_reaction(delta)
		_seen_in_beam = false
		if _rig != null and _rig.has_method("sync_blackout_now"):
			_rig.sync_blackout_now(true)
		_set_eye_glint(_eyes_catch_lamps(p))
		return
	# the beam must reach the monster, point at it (its cone) and not be shaded by a wall; the bots aim by yaw since rc14
	var to_monster: Vector3 = global_position + Vector3(0.0, beam_height, 0.0) - fl.global_position
	var dist_sq: float = to_monster.length_squared()
	var in_cone: bool = dist_sq < fl.spot_range * fl.spot_range and (-fl.global_transform.basis.z).angle_to(to_monster) <= deg_to_rad(fl.spot_angle)
	if not in_cone:
		_seen_in_beam = false
	elif dist_sq <= 9.0 or ((Engine.get_physics_frames() + int(get_instance_id() & 3)) & 3) == 0:
		_seen_in_beam = _beam_reaches(fl.global_position, to_monster, p)
	_is_in_flashlight = _seen_in_beam and near
	_set_eye_glint(_seen_in_beam and ai_state != State.DEAD or _eyes_catch_lamps(p))
	_handle_light_reaction(delta)

## Under a burning street lamp the eyes are wet too. Only near by, where one point of light on them can be seen.
func _eyes_catch_lamps(viewer: Node3D) -> bool:
	return _rig != null and _rig._live and ai_state != State.DEAD and is_instance_valid(viewer) and global_position.distance_squared_to(viewer.global_position) < 144.0

## Nothing but this monster between the lens and its body.
func _beam_reaches(from: Vector3, to_monster: Vector3, holder: Node3D) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return false
	var rid := (holder as CollisionObject3D).get_rid() if holder is CollisionObject3D else RID()
	if rid != _beam_owner:
		_beam_owner = rid
		var excluded: Array[RID] = []
		if rid.is_valid():
			excluded.append(rid)
		_beam_ray.exclude = excluded
	_beam_ray.from = from
	_beam_ray.to = from + to_monster
	var hit := get_world_3d().direct_space_state.intersect_ray(_beam_ray)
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

# The attack callback may still be waiting on a scaled physics tween
# after its wall-clock windup. A cancelled cue, conversely, is no warning.
func has_attack_warning() -> bool:
	if ai_state == State.ATTACK or _notice_left > 0.0:
		return true
	if not is_instance_valid(_telegraph) or _telegraph.last_cue_msec < 0:
		return false
	return (_telegraph._attack_tween != null and _telegraph._attack_tween.is_running()) \
		or (_telegraph._flash_tween != null and _telegraph._flash_tween.is_running()) \
		or Time.get_ticks_msec() - _telegraph.last_cue_msec < 1000.0 * _telegraph.last_cue_windup


## Whether the player can see this monster right now: on camera, lit (the flashlight's beam or a lit pool that actually
## reaches it unshaded), with a clear eye line. The reticle, the enemy bar, the auto-aim, the damage numbers and the hit
## marker all ask it, so none of them reveals what the dark or a wall hides (the owner's rules of 2026-11-05).
var _perc_tick: int = -1
var _perc_key_cam: Vector3 = Vector3.INF
var _perc_key_basis: Basis = Basis.IDENTITY
var _perc_key_fov: float = -1.0
var _perc_key_target: Vector3 = Vector3.INF
var _perc_key_lit: bool = false
var _perc_key_lights: int = -1
var _perc_cached: bool = false

func invalidate_perceptibility() -> void:
	_perc_tick = -1

func is_perceptible() -> bool:
	if not is_inside_tree() or not is_visible_in_tree() or is_queued_for_deletion() or get_world_3d() == null:
		return false
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	# C-PERF-01: Cheap frustum check ALWAYS runs outside cache (fixes 1-tick stale result on 180 deg same-tick turn!).
	var chest := global_position + Vector3(0.0, beam_height, 0.0)
	if not cam.is_position_in_frustum(chest):
		return false
	# A toggle and a hit can arrive between two lighting updates.
	var in_beam := _seen_in_beam
	if in_beam and is_instance_valid(_beam_light):
		in_beam = _beam_light.is_visible_in_tree() and _beam_light.light_energy > 0.1
	var lights_here := LightGrid.visible_lights_at(global_position, LIT_POOL)
	var light_sig := lights_here.size()
	for l in lights_here:
		light_sig = light_sig * 31 + l.get_instance_id()
	var tick := Engine.get_physics_frames()
	var cam_basis := cam.global_basis
	if (tick == _perc_tick and in_beam == _perc_key_lit and light_sig == _perc_key_lights
		and cam.global_position.is_equal_approx(_perc_key_cam)
		and cam_basis.is_equal_approx(_perc_key_basis)
		and is_equal_approx(cam.fov, _perc_key_fov)
		and global_position.is_equal_approx(_perc_key_target)):
		return _perc_cached
	if not in_beam and not _lit_pool_reaches(chest):
		_perc_tick = tick
		_perc_key_cam = cam.global_position
		_perc_key_basis = cam_basis
		_perc_key_fov = cam.fov
		_perc_key_target = global_position
		_perc_key_lit = in_beam
		_perc_key_lights = light_sig
		_perc_cached = false
		return false
	_eye_ray.from = cam.global_position
	_eye_ray.to = chest
	var hit := get_world_3d().direct_space_state.intersect_ray(_eye_ray)
	_perc_tick = tick
	_perc_key_cam = cam.global_position
	_perc_key_basis = cam_basis
	_perc_key_fov = cam.fov
	_perc_key_target = global_position
	_perc_key_lit = in_beam
	_perc_key_lights = light_sig
	_perc_cached = hit.is_empty() or hit.collider == self
	return _perc_cached

## A lit pool counts only when a light that actually renders reaches the monster unshaded: the grid's radial sum lights
## through walls, so each contributing light is ray-tested to this instance, not just its species or cell.
func _lit_pool_reaches(chest: Vector3) -> bool:
	if not is_inside_tree() or get_world_3d() == null:
		return false
	for light in LightGrid.visible_lights_at(global_position, LIT_POOL):
		_eye_ray.from = light.global_position
		_eye_ray.to = chest
		var hit := get_world_3d().direct_space_state.intersect_ray(_eye_ray)
		if hit.is_empty() or hit.collider == self:
			return true
	return false

func _state_idle(delta: float) -> void:
	velocity = Vector3.ZERO
	_detect_ambient()
	if ai_state != State.IDLE or _notice_left > 0.0:
		return
	_idle_timer -= delta
	if _idle_timer <= 0.0:
		_idle_timer = randf_range(1.0, 4.0)
		var target := _pick_patrol_target()
		_set_nav_target(target)
		_change_state(State.PATROL)

# A leg belongs only to the opening patrol. The first sound, sighting,
# obstruction, light reaction or timeout releases the normal roaming AI.
func begin_patrol_lane(turn: Vector3) -> void:
	_change_state(State.PATROL)
	_lane_return = global_position
	_patrol_left = 60.0
	_pending_curb_turn = turn if monster_id == &"crawler" else Vector3.INF
	_set_nav_target(turn)


func _patrol_arrived() -> bool:
	if _lane_return.is_finite() and _nav_agent != null:
		if global_position.distance_squared_to(_nav_agent.target_position) <= 1.5 * 1.5:
			var turn := _lane_return
			_lane_return = _nav_agent.target_position
			_set_nav_target(turn)
		return false
	# An empty path also reports finished. Let _move_to try its direct
	# fallback (and stuck recovery) until the destination is really close.
	return _nav_agent != null and _nav_agent.is_navigation_finished() and global_position.distance_squared_to(_nav_agent.target_position) <= 1.5 * 1.5

func _state_patrol(delta: float) -> void:
	if _patrol_arrived():
		_idle_timer = randf_range(2.0, 5.0)
		_change_state(State.IDLE)
		return
	_move_to(_base_speed * 0.3)
	_detect_ambient()

func _state_investigate(delta: float) -> void:
	# On arrival, stop and listen, then alternate tightening and widening
	# arcs about the *same* impact. A sweep never restarts the search clock.
	_detect_ambient()
	if ai_state != State.INVESTIGATE or _notice_left > 0.0:
		return
	_set_nav_target(_investigate_point)
	var gap := _investigate_point - global_position
	gap.y = 0.0
	_sweep_turn -= delta
	if _sweep_turn > 0.0 and gap.length_squared() > 1.55 * 1.55:
		# Follow a blocking wall toward the last sound, never the unseen player.
		if not _rounding_corner and is_on_wall() and _sweep_index == 0:
			var side := Vector3.UP.cross(get_wall_normal()).normalized()
			if not side.is_zero_approx():
				if side.dot(gap) < 0.0:
					side = -side
				_rounding_corner = true
				_investigate_point = global_position + side * 3.6
				_sweep_turn = 2.6
				_set_nav_target(_investigate_point)
		_move_to(_base_speed * (0.80 if _sweep_index == 0 else 0.60), _rounding_corner)
		return
	velocity.x = 0.0
	velocity.z = 0.0
	if not _search_center.is_finite():
		return
	if _sweep_turn > 0.25:
		_sweep_turn = 0.25
	if _sweep_turn > 0.0:
		_look_at_smooth(gap)
		return
	if _rounding_corner:
		_rounding_corner = false
		_investigate_point = _search_center
		_sweep_turn = _investigate_timer
		return
	_sweep_index += 1
	var angle := float(get_instance_id() % 32) * TAU / 32.0 + float(_sweep_index) * 2.40
	var radius := 2.2 if (_sweep_index & 1) != 0 else SEARCH_RADIUS * 0.86
	_investigate_point = _search_center + Vector3(cos(angle), 0.0, sin(angle)) * radius
	_sweep_turn = 2.6


## A Shadow skirts the real cone instead of circling the player blindly.
## The same helper leaves the Watcher's straight gaze approach unchanged.
func _stalk_target() -> Vector3:
	var goal := player_ref.global_position
	if monster_id != &"shadow" or not _present_target():
		return goal
	var offset := (global_position - goal).slide(Vector3.UP)
	if offset.length_squared() <= pow(attack_range + 1.3, 2):
		return goal
	if _edge_left <= 0.0:
		_edge_left = 0.40
		_edge_dest = goal
		var lateral := player_ref.global_basis.x.slide(Vector3.UP).normalized()
		if is_instance_valid(_beam_light) and _beam_light.is_visible_in_tree() and _beam_light.light_energy > 0.1:
			lateral = _beam_light.global_basis.x.slide(Vector3.UP).normalized()
		if lateral.dot(offset) < 0.0:
			lateral = -lateral
		var away := offset.normalized() * minf(1.25, offset.length() * 0.22)
		for side: float in [1.0, -1.0]:
			var point := goal + lateral * side * minf(3.10, offset.length() * 0.55) + away
			if _usable_dark_step(point) and _outside_core(point):
				_edge_dest = point
				break
	return _edge_dest


func _outside_core(point: Vector3) -> bool:
	if not is_instance_valid(_beam_light) or not _beam_light.is_visible_in_tree() or _beam_light.light_energy <= 0.1:
		return true
	var to_point := point + Vector3.UP * 0.4 - _beam_light.global_position
	# Reserve the bright inner lane; the peripheral spill is a usable flank.
	return -_beam_light.global_basis.z.dot(to_point.normalized()) < 0.966


func _usable_dark_step(point: Vector3) -> bool:
	if not point.is_finite() or get_world_3d() == null or LightGrid.is_lit(point, 0.3):
		return false
	_sync_contact_exclusions()
	_route_ray.exclude = _contact_excluded
	var space := get_world_3d().direct_space_state
	_route_ray.from = global_position + Vector3.UP * 0.3
	_route_ray.to = point + Vector3.UP * 0.3
	if not space.intersect_ray(_route_ray).is_empty():
		return false
	_route_ray.from = point + Vector3.UP * 0.55
	_route_ray.to = point + Vector3.DOWN * 2.05
	var floor_hit := space.intersect_ray(_route_ray)
	return not floor_hit.is_empty() and (floor_hit.normal as Vector3).y >= 0.7


func _curb_turn(turn: Vector3) -> Vector3:
	if not is_inside_tree() or not turn.is_finite():
		return turn
	var away := (turn - global_position).slide(Vector3.UP)
	if away.length_squared() < 16.0:
		return turn
	var curb := Vector3.UP.cross(away.normalized()) * 1.25
	var actor := GameManager.player as Node3D
	for side: float in [1.0, -1.0]:
		var point := turn + side * curb
		if is_instance_valid(actor) and actor.is_inside_tree():
			var clear := Geometry3D.get_closest_point_to_segment(actor.global_position, global_position, point)
			if clear.distance_squared_to(actor.global_position) < 19.5 * 19.5:
				continue
		if _usable_dark_step(point):
			return point
	return turn


func _pack_approach(source: Vector3) -> Vector3:
	var to_source := (source - global_position).slide(Vector3.UP)
	if monster_id not in PACK_CALLERS or to_source.length_squared() < 4.8 * 4.8:
		return Vector3.INF
	var heading := to_source.normalized()
	# Hunter goes wider. Hound cuts the opposite corner from the same sound.
	var wide := monster_id == &"hunter"
	var side := Vector3.UP.cross(heading) * (2.9 if wide else -1.8)
	var front := heading * minf(to_source.length() * 0.52, 5.0 if wide else 3.4)
	for point: Vector3 in [global_position + front + side, global_position + front * 0.30 + side, global_position + front - side]:
		if _usable_dark_step(point):
			return point
	return Vector3.INF


func _space_pack_warnings() -> void:
	if monster_id not in PACK_CALLERS or ai_state != State.CHASE or attack_timer > 0.15 or not _present_target():
		return
	if global_position.distance_squared_to(player_ref.global_position) > 7.2 * 7.2 or _running_windup():
		return
	for peer in _pack_members:
		if not is_instance_valid(peer) or peer == self or peer.monster_id not in PACK_CALLERS or peer.player_ref != player_ref:
			continue
		if peer.ai_state in COMBAT_STATES and peer.is_inside_tree() and peer.is_physics_processing() and peer._running_windup() \
				and peer.global_position.distance_squared_to(global_position) <= 11.0 * 11.0:
			# Do not cut short a cue already issued; let this runner close distance
			# without starting another warning on top of its partner's windup.
			attack_timer = maxf(attack_timer, 0.32)
			return


func _running_windup() -> bool:
	if not is_instance_valid(_telegraph) or _telegraph.last_cue_msec < 0:
		return false
	return (_telegraph._attack_tween != null and _telegraph._attack_tween.is_running()) \
		or Time.get_ticks_msec() - _telegraph.last_cue_msec < 1000.0 * _telegraph.last_cue_windup


func _watch_the_lens(delta: float) -> void:
	if monster_id != &"watcher":
		return
	if not GameManager.is_playing() or ai_state == State.DEAD or not _present_target() or not _is_in_flashlight or _outside_core(global_position):
		_watcher_stare = 0.0
		_watcher_release += delta
		if _watcher_release >= 0.6:
			_watcher_alerted = false
		return
	_watcher_release = 0.0
	if _watcher_alerted:
		return
	_watcher_stare += delta
	if _watcher_stare >= _WATCHER_STARE_SEC:
		_watcher_alerted = true
		# The frozen body can call to its neighbours, but cannot skip its
		# existing warned gaze attack or deal contact damage here.
		play_cue(&"scream", 3.0)
		EventBus.noise_emitted.emit(Vector2(global_position.x, global_position.z), _WATCHER_ALERT_M)


func _heavy_pressure(delta: float) -> bool:
	if not _HEAVY_APPROACH.has(monster_id) or ai_state != State.CHASE:
		return false
	var profile: Vector3 = _HEAVY_APPROACH[monster_id]
	if _heavy_cue_ms >= 0:
		if not _target_clear() or not is_instance_valid(_telegraph) or _telegraph.last_cue_msec != _heavy_cue_ms:
			_finish_heavy_step()
			return false
		velocity.x = 0.0
		velocity.z = 0.0
		_look_at_smooth(_heavy_heading)
		_heavy_windup = maxf(0.0, _heavy_windup - delta)
		if _heavy_windup > 0.0 or not _Rig.warned(_heavy_cue_ms):
			return true
		if _heavy_step <= 0.0 or is_on_wall():
			_finish_heavy_step()
			return true
		_heavy_step -= delta
		velocity.x = _heavy_heading.x * profile.z
		velocity.z = _heavy_heading.z * profile.z
		velocity.y = 0.0 if is_on_floor() else velocity.y + get_gravity().y * delta
		return true
	if _heavy_ready > 0.0 or attack_timer > 0.0 or not _present_target() or not is_on_floor() or not is_instance_valid(_telegraph):
		return false
	var gap := (player_ref.global_position - global_position).slide(Vector3.UP)
	if gap.length_squared() < pow(attack_range + 0.75, 2) or gap.length_squared() > pow(attack_range + 3.2, 2) or not _can_strike():
		return false
	_heavy_heading = gap.normalized()
	_heavy_windup = profile.x
	_heavy_step = profile.y
	# Wounded Tvar closes more often without shortening its warning or speeding the strike.
	_heavy_ready = 5.4
	if monster_id == &"tvar" and hp <= max_hp * 0.5:
		_heavy_ready = 3.6 if hp <= max_hp * 0.25 else 4.2
		play_cue(&"growl", 3.0)
	velocity.x = 0.0
	velocity.z = 0.0
	_telegraph.cue(profile.x)
	_heavy_cue_ms = _telegraph.last_cue_msec
	return true


func _finish_heavy_step() -> void:
	if _heavy_cue_ms < 0:
		return
	if is_instance_valid(_telegraph) and _telegraph.last_cue_msec == _heavy_cue_ms:
		_telegraph.cancel_flash()
	_heavy_cue_ms = -1
	_heavy_step = 0.0
	_heavy_windup = 0.0
	attack_timer = maxf(attack_timer, 0.38 if monster_id == &"tvar" else 0.22)
	velocity.x = 0.0
	velocity.z = 0.0


## Light holds a brute back. On losing the beam it spends the pressure
## earned by that exposure in a short pursuit, not a repeated roar.
func _press_beam(delta: float) -> void:
	if ai_state in INTERRUPT_STATES:
		_beam_pressure = 0.0
		_slow_active = false
		return
	if _is_in_flashlight:
		if not _slow_active:
			play_cue(&"growl", 5.0)
		_slow_active = true
		_beam_pressure = minf(1.0, _beam_pressure + delta * 0.9)
	elif _slow_active:
		_slow_active = false
		_rage_active = true
		_rage_timer = 1.5 + _beam_pressure * 3.5
		_beam_pressure = 0.0


func _state_chase(delta: float) -> void:
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	if _player_hiding:
		_enter_investigate_at(player_ref.global_position)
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
		queue_free()

# Sight alone is not a detection. A player who breaks sight during the
# tell escapes without triggering combat music or alerting the pack.
func _tick_notice(delta: float) -> bool:
	if _notice_left <= 0.0:
		return false
	if _player_hiding or not _can_see_player():
		_notice_left = 0.0
		if _telegraph:
			_telegraph.cancel_flash()
		return false
	velocity.x = 0.0
	velocity.z = 0.0
	_notice_left = maxf(0.0, _notice_left - delta)
	if _notice_left <= 0.0:
		_change_state(State.CHASE)
	return true

func _detect_ambient(immediate: bool = false) -> void:
	if ambush_airborne or _player_hiding or _notice_left > 0.0:
		return
	if _present_target():
		if not immediate:
			var distance_sq := global_position.distance_squared_to(player_ref.global_position)
			var mask := 3 if distance_sq > 100.0 else (1 if distance_sq > 9.0 else 0)
			if ((Engine.get_physics_frames() + get_instance_id()) & mask) != 0:
				return
		var noise_val: float = 0.0
		if player_ref.has_method("get_noise_level"):
			noise_val = player_ref.get_noise_level()
		var hearing := _hearing_scale()
		# After acquisition only a fresh sound can move the search centre.
		# Never follow the current body between footsteps or past a decoy.
		if ai_state != State.INVESTIGATE and _impact_hold <= 0.0 and not _ignores_player() and noise_val * hearing > noise_threshold and noise_val > 0.0:
			var sprinting: bool = player_ref.get("_last_motion_radius") == 8.0
			var stride_reach := NoisePropagation.stride_radius(player_ref, noise_val, sprinting)
			var alarm := _alarm_response(stride_reach, true)
			var sound_reach := stride_reach * hearing * alarm
			if global_position.distance_squared_to(player_ref.global_position) <= sound_reach * sound_reach:
				_enter_investigate_at(player_ref.global_position, alarm)
		if _can_see_player():
			_last_seen = player_ref.global_position
			if is_in_group("boss"):
				_change_state(State.CHASE)
			else:
				_notice_left = NOTICE_SEC
				if _telegraph:
					_telegraph.cue(NOTICE_SEC, false)

## Shared by "heard a noise" (_detect_ambient) and "lost the hidden player"
## (_state_chase): go search the last known point instead of tracking blind.
func _enter_investigate_at(pos: Vector3, alarm: float = 1.0) -> void:
	_investigate_point = pos
	# PLAN.md Stage 3: Stealth skill "cold_trail" (0.2/level, max 2) -
	# shortens how long enemies keep searching after losing the player.
	var cold_trail_lvl: int = SkillTreeManager.get_skill_level(&"cold_trail") if SkillTreeManager else 0
	_investigate_timer = _search_time() * alarm * (1.0 - 0.2 * cold_trail_lvl)
	_rounding_corner = false
	_search_center = pos
	_sweep_index = 0
	_sweep_turn = _investigate_timer
	_change_state(State.INVESTIGATE)
	var waypoint := _pack_approach(pos)
	if waypoint.is_finite():
		_rounding_corner = true
		_investigate_point = waypoint
		_sweep_turn = minf(_sweep_turn, 2.6)
	_set_nav_target(_investigate_point)

func _on_player_hiding_changed(hiding: bool) -> void:
	_player_hiding = hiding
	_release_flush()
	if not hiding or ai_state in INTERRUPT_STATES or is_in_group("boss"):
		return
	if not is_instance_valid(player_ref) or not player_ref.is_inside_tree() or not player_ref.has_method(&"checkpoint_position"):
		return
	var spot := player_ref.get("_hiding_spot") as HidingSpot
	if not is_instance_valid(spot) or not spot.is_inside_tree() or not spot.is_occupied():
		return
	# The signal is emitted *after* the player moves inside a solid locker.
	# Test the approach they actually used, not a ray into the shell.
	var entry: Vector3 = player_ref.checkpoint_position()
	if not _witnessed_entry(entry):
		return
	if _telegraph:
		_telegraph.cancel_flash()
	_notice_left = 0.0
	_last_seen = entry
	_enter_investigate_at(entry)
	# A pack can search together, but only one witness can own the warning.
	if is_instance_id_valid(int(spot.get_meta(FLUSH_OWNER, 0))):
		return
	spot.set_meta(FLUSH_OWNER, get_instance_id())
	_flush_spot = spot


func _witnessed_entry(entry: Vector3) -> bool:
	if not entry.is_finite() or not is_inside_tree() or not GameManager.is_playing() or not is_physics_processing():
		return false
	if (_net_active and not is_multiplayer_authority()) or LightGrid.is_lit(entry, 0.3):
		return false
	var to_entry := entry - global_position
	var reach := maxf(vision_range, peripheral_range)
	if ai_state not in COMBAT_STATES and _notice_left <= 0.0:
		if player_ref.get("flashlight_enabled") == false:
			reach = minf(reach, DARK_SIGHT_CAP)
		if _ignores_player():
			return false
	to_entry.y = 0.0
	if to_entry.length_squared() > reach * reach:
		return false
	var fov := maxf(vision_angle, peripheral_angle if to_entry.length() <= peripheral_range else 0.0)
	if get_facing_dir().dot(to_entry.normalized()) < cos(deg_to_rad(0.5 * fov)):
		return false
	_sync_contact_exclusions()
	_contact_ray.from = global_position + Vector3.UP * 0.3
	_contact_ray.to = entry + Vector3.UP * 0.15
	return get_world_3d().direct_space_state.intersect_ray(_contact_ray).is_empty()


func _release_flush() -> void:
	if is_instance_valid(_flush_spot) and int(_flush_spot.get_meta(FLUSH_OWNER, 0)) == get_instance_id():
		_flush_spot.remove_meta(FLUSH_OWNER)
	_flush_spot = null
	_flush_left = 0.0
	_stop_flush_warning()


func _stop_flush_warning() -> void:
	if is_instance_valid(_flush_beat):
		_flush_beat.stop()
		_flush_beat.queue_free()
		_flush_beat = null


func _tick_flush(delta: float) -> bool:
	if not is_instance_valid(_flush_spot):
		if _flush_left > 0.0:
			_release_flush()
		return false
	if not _player_hiding or ai_state != State.INVESTIGATE or not GameManager.is_playing() or not is_instance_valid(player_ref) \
			or not player_ref.is_inside_tree() or not _flush_spot.is_inside_tree() or _flush_spot.is_queued_for_deletion() \
			or not _flush_spot.is_occupied() or player_ref.get("_hiding_spot") != _flush_spot or LightGrid.is_lit(_flush_spot.global_position, 0.3):
		_release_flush()
		return false
	# Only the witnessed locker may be the first solid object. Never
	# reach through a building or unhide a player from across a wall.
	var goal := _flush_spot.global_position
	goal.y = global_position.y
	_sync_contact_exclusions()
	_contact_ray.from = global_position
	_contact_ray.to = goal
	var obstruction := get_world_3d().direct_space_state.intersect_ray(_contact_ray)
	var clear := obstruction.is_empty() or _flush_spot.is_ancestor_of(obstruction.collider)
	var near := global_position.distance_squared_to(obstruction.get("position", goal)) <= 1.65 * 1.65
	if not clear or not near:
		if _flush_left > 0.0:
			_release_flush()
			return false
		_set_nav_target(goal if clear else _last_seen)
		# The centre of a solid locker is not a walkable navigation goal.
		# Take the last clear metres directly; the capsule still collides.
		_move_to(chase_speed * 0.80, clear and global_position.distance_squared_to(goal) <= 25.0)
		return true
	velocity = Vector3.ZERO
	_look_at_smooth(goal - global_position)
	if _flush_left <= 0.0:
		_flush_left = SettingsManager.difficulty_scale("flush_sec")
		AudioManager.play_sound_3d(LOCKER_CREAK, goal, -5.0, &"Environment")
		# The shared low-health stream loops. The warning is owned by this
		# witness and is cut on interruption, exit or expiry, not left in a pool.
		if AudioManager.has_voice_room():
			_flush_beat = AudioStreamPlayer.new()
			_flush_beat.stream = HEARTBEAT
			_flush_beat.bus = &"Combat"
			_flush_beat.volume_db = -8.0
			add_child(_flush_beat)
			_flush_beat.play()
		return true
	_flush_left -= delta
	if _flush_left <= 0.0:
		var spot := _flush_spot
		_release_flush()
		attack_timer = maxf(attack_timer, 1.0)
		player_ref.toggle_hiding(spot)
		if not _player_hiding and player_ref.has_method(&"grant_iframes"):
			player_ref.grant_iframes(0.75)
	return true


## A clear ray does not guarantee that a whole capsule fits at its end.
## Snap to the walkable surface when grounded, then reject side overlaps.
func _teleport_landing(candidate: Vector3) -> Vector3:
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null or not col.shape is CapsuleShape3D or not is_inside_tree():
		return Vector3.INF
	var space := get_world_3d().direct_space_state
	_sync_contact_exclusions()
	_contact_ray.from = candidate
	_contact_ray.to = candidate + Vector3.DOWN * 2.0
	var hit := space.intersect_ray(_contact_ray)
	if not hit.is_empty():
		if hit.normal.y < 0.7:
			return Vector3.INF
		candidate.y = hit.position.y + 0.5 * (col.shape as CapsuleShape3D).height - col.position.y + safe_margin
	elif player_ref is CharacterBody3D and (player_ref as CharacterBody3D).is_on_floor():
		return Vector3.INF
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = col.shape
	query.transform = Transform3D(global_basis, candidate) * col.transform
	query.collision_mask = 1
	query.exclude = _contact_excluded
	return candidate if space.intersect_shape(query, 1).is_empty() else Vector3.INF


func _sync_contact_exclusions() -> void:
	# Collision RIDs can change on respawn. Do not retain the old player.
	var rid := (player_ref as CollisionObject3D).get_rid() if is_instance_valid(player_ref) and player_ref is CollisionObject3D else RID()
	if rid == _contact_owner:
		return
	_contact_owner = rid
	_contact_excluded.resize(1)
	if rid.is_valid():
		_contact_excluded.append(rid)
	_contact_ray.exclude = _contact_excluded


func _present_target() -> bool:
	return not _player_hiding and is_inside_tree() and is_instance_valid(player_ref) \
		and player_ref.is_inside_tree() and not player_ref.is_queued_for_deletion() \
		and not player_ref.get_meta(&"inside_well", false) and player_ref.get_world_3d() == get_world_3d()


func _target_clear() -> bool:
	if not _present_target() or get_world_3d() == null:
		return false
	_sync_contact_exclusions()
	_contact_ray.from = global_position + Vector3.UP * 0.3
	_contact_ray.to = player_ref.global_position + Vector3.UP * 0.15
	return get_world_3d().direct_space_state.intersect_ray(_contact_ray).is_empty()


func _track_contact(delta: float) -> void:
	_contact_left -= delta
	_tell_left = maxf(0.0, _tell_left - delta)
	if _contact_left > 0.0 and not _player_hiding and is_instance_valid(player_ref):
		return
	_contact_left = 0.12
	if _target_clear():
		_last_seen = player_ref.global_position
		if _tell_left == 0.0 and ai_state == State.CHASE and _stagger_left <= 0.0:
			if monster_id == &"burner" and global_position.distance_squared_to(_last_seen) <= 100.0:
				_tell_left = 4.0
				AudioManager.play_sound_3d(preload("res://assets/audio/ambience/district_details/industrial_pipe_hiss.ogg"),
					global_position, -10.0, &"Combat", Vector2(0.04, 0.58), 1.12)
			elif monster_id == &"shadow" and "_teleport_cooldown" in self and global_position.distance_squared_to(_last_seen) > 4.5 * 4.5:
				var remaining := float(get("_teleport_cooldown"))
				if remaining > 0.0 and remaining <= 0.42:
					_tell_left = 1.0
					AudioManager.play_sound_3d(preload("res://assets/audio/sfx/monster_shadow_click.ogg"),
						global_position, -9.0, &"Combat", Vector2(0.024, 0.16), 0.78)
		return
	if _telegraph:
		_telegraph.cancel_flash()
	velocity.x = 0.0
	velocity.z = 0.0
	if _last_seen.is_finite():
		_enter_investigate_at(_last_seen)
	else:
		_change_state(State.IDLE)


func _can_strike() -> bool:
	# Re-test on impact: a wall or a hiding place reached during the cue
	# buys safety, even if the next perception tick has not run yet.
	if not _can_deal_damage() or not _contact_open(player_ref):
		return false
	if player_ref == GameManager.player and not is_in_group(&"boss") and LightGrid.is_lit(player_ref.global_position, 0.3):
		return false
	return _target_clear()


static func _contact_open(target: Node) -> bool:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return false
	if Time.get_ticks_msec() < int(target.get_meta(PACK_GRACE, 0)):
		return false
	# The live player can reject HP loss while dodging or in its longer
	# mercy window. Do not deliver a bypassing status or hit notification.
	return not (("_iframes" in target and float(target.get("_iframes")) > 0.0) or ("_damage_grace_timer" in target and float(target.get("_damage_grace_timer")) > 0.0))


static func _mark_contact(target: Node) -> void:
	target.set_meta(PACK_GRACE, Time.get_ticks_msec() + PACK_GRACE_MS)


func _perform_attack() -> void:
	if not player_ref or not is_instance_valid(player_ref) or not player_ref.has_method("take_damage"):
		return
	if is_instance_valid(_telegraph):
		_telegraph.warn(_deal_damage)

func _can_deal_damage() -> bool:
	return not ambush_airborne and is_inside_tree() and not is_queued_for_deletion() and not GameManager.is_dead() and not GameManager.is_win() and ai_state != State.DEAD and ai_state != State.STUN and _knockback_timer <= 0.0 and _stagger_left <= 0.0

func _deal_damage() -> void:
	# The ordinary Shadow uses this callback directly. A backlog of
	# physics ticks must not compress its warning below 400 real ms.
	if _rig != null and _rig.hold_strike(_telegraph, _deal_damage):
		return
	if not _can_strike():
		return
	if player_ref and is_instance_valid(player_ref) and player_ref.has_method("take_damage"):
		if global_position.distance_to(player_ref.global_position) <= attack_range + 0.5:
			player_ref.take_damage(attack_damage, global_position)
			_inflict_statuses(player_ref)
			EventBus.enemy_attack.emit(attack_damage)


func _can_see_player() -> bool:
	if not _present_target():
		return false
	if _ignores_player():
		return false
	var ranges := _sight_ranges()
	var vrange := ranges.x
	var prange := ranges.y
	var dist := global_position.distance_to(player_ref.global_position)
	if dist > vrange and (prange <= 0.0 or dist > prange):
		return false
	# Only a direct, unobstructed shaft gives its source away from the side.
	# Wide spill is not a detector; retain regular range and the notice cue.
	if _seen_in_beam and is_instance_valid(_beam_light) and _beam_light.is_visible_in_tree() and _beam_light.light_energy > 0.1:
		var beam_to := global_position + Vector3.UP - _beam_light.global_position
		if -_beam_light.global_basis.z.dot(beam_to.normalized()) >= 0.966 and PowerGrid.get_stage(StringName(DistrictManager.current_district)) < DistrictData.Stage.STREETS:
			return _check_line_of_sight()
	var dir_to := (player_ref.global_position - global_position).normalized()
	var forward := -global_transform.basis.z.normalized()
	var angle := acos(clampf(dir_to.dot(forward), -1.0, 1.0))
	if dist > vrange:
		return angle <= deg_to_rad(peripheral_angle) and _check_line_of_sight()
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
	var acquiring: bool = ai_state in SEARCH_STATES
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
	if not is_inside_tree() or get_world_3d() == null:
		return false
	var space := get_world_3d().direct_space_state
	# The player origin is the capsule centre, not its feet. A metre
	# above it can pass over the head without ever hitting the body.
	if not is_instance_valid(player_ref) or not player_ref.is_inside_tree() or player_ref.is_queued_for_deletion():
		return false
	_sight_ray.from = global_position + Vector3.UP
	_sight_ray.to = player_ref.global_position + Vector3.UP * 0.3
	var result := space.intersect_ray(_sight_ray)
	return not result.is_empty() and result.collider == player_ref

func _move_to(spd: float, direct: bool = false) -> void:
	if not _nav_agent or not _nav_agent.is_inside_tree():
		return
	if ai_state == State.PATROL and _lane_return.is_finite():
		# A deliberate crossing, not a full-speed Crawler charge. Even
		# without a navmesh the capsule still collides with street props.
		direct = true
		spd = minf(spd, 0.8)
	spd *= clampf(tension_speed_mult, 0.5, 2.0)
	if ai_state == State.CHASE and not is_in_group("boss"):
		spd *= SettingsManager.difficulty_scale("pursuit")
	var next_pos := _nav_agent.target_position if direct else _nav_agent.get_next_path_position()
	var dir := next_pos - global_position
	dir.y = 0.0
	dir = dir.normalized()
	## Corner unstick: a stalker pinned against a building wall used to keep
	## pushing into it forever. After ~0.8 s of no displacement, slide along
	## the wall for a moment, then resume the nav path.
	if ai_state == State.CHASE or ai_state == State.FLEE:
		var step := get_physics_process_delta_time()
		# Vertical jitter at a curb is not forward progress.
		var travel := global_position - _tension_last_pos
		travel.y = 0.0
		if travel.length_squared() >= 0.05 * 0.05:
			_tension_stuck_sec = 0.0
			_tension_last_pos = global_position
		else:
			_tension_stuck_sec += step
		if _tension_stuck_sec >= 0.8 and (is_on_wall() or is_on_floor()) and not dir.is_zero_approx():
			# Hold a tangent for several ticks. The old correction lasted a
			# single tick and always selected the same side of the obstacle.
			var normal := get_wall_normal() if is_on_wall() else -dir
			_sidestep_dir = Vector3.UP.cross(normal).normalized() * _sidestep_sign
			if test_move(global_transform, _sidestep_dir * 0.45):
				_sidestep_dir = -_sidestep_dir
			_sidestep_sign = -_sidestep_sign
			_sidestep_left = 0.35
			_tension_stuck_sec = 0.0
		if _sidestep_left > 0.0:
			dir = _sidestep_dir
			_sidestep_left -= step
	if dir.length_squared() < 0.001:
		# Winnability: нав-путь не находится (цель вне навмеша — например,
		# игрок прижат к стене арены в бою с Архитектором). Раньше монстр
		# в этом случае замирал навсегда; теперь, если цель дальше 1.5 м,
		# идём к ней напрямик.
		if global_position.distance_to(_nav_agent.target_position) > 1.5:
			var straight := _nav_agent.target_position - global_position
			straight.y = 0.0
			straight = straight.normalized()
			velocity.x = straight.x * spd
			velocity.z = straight.z * spd
			if is_on_floor():
				velocity.y = 0.0
			else:
				velocity.y += get_gravity().y * get_physics_process_delta_time()
			_look_at_smooth(straight)
		else:
			velocity.x = 0.0
			velocity.z = 0.0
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
	if _nav_agent and _nav_agent.is_inside_tree() and pos.is_finite():
		# Reassigning an unchanged target asks NavigationServer for a new path.
		var tolerance := 0.20 if ai_state == State.CHASE else 0.05
		if _nav_agent.target_position.distance_squared_to(pos) > tolerance * tolerance:
			_nav_agent.target_position = pos

func set_nav_target(pos: Vector3) -> void:
	_set_nav_target(pos)

func _on_detect_body_entered(body: Node) -> void:
	if body.is_in_group("player"):
		player_ref = body as Node3D
		if ai_state == State.IDLE or ai_state == State.PATROL:
			_detect_ambient(true)

func _on_detect_body_exited(body: Node) -> void:
	if body == player_ref:
		player_ref = null
		if ai_state == State.CHASE or ai_state == State.ATTACK:
			_track_contact(0.0)
		_last_seen = Vector3.INF

## Classify only a confirmed capsule hit against the posed head, not the
## top of a generic capsule. A low crouched creature can have a low head.
## This is presentation only: normal resistances and boss phases still apply.
func receive_shot(amount: float, origin: Vector3, contact: Vector3) -> bool:
	var head := _glint_anchor
	var head_hit := false
	if is_instance_valid(head) and head.mesh != null:
		var end := contact + (contact - origin).normalized() * 1.2
		head_hit = head.get_aabb().intersects_segment(head.to_local(origin), head.to_local(end)) != null
	_shot_point = contact
	take_damage(amount, origin, EnemyRosterData.DamageType.BULLET)
	_shot_point = Vector3.INF
	return head_hit


func take_damage(amount: float, src_pos: Vector3 = Vector3.ZERO, type: EnemyRosterData.DamageType = EnemyRosterData.DamageType.BULLET) -> void:
	# Paused is not a defence here: the controlled game test damages a monster while the
	# tree is paused, and real combat never calls this from a paused tick anyway.
	if not is_inside_tree() or not is_finite(amount) or amount <= 0.0:
		return
	if _net_active and not is_multiplayer_authority():

		_request_damage.rpc_id(1, amount, int(type))
		return
	_ensure_hp()
	if ai_state == State.DEAD:
		return
	var mult: float = 1.0
	if roster_entry.has("resistances"):
		var res: Dictionary = roster_entry["resistances"]
		mult = float(res.get(int(type), 1.0))
	var reduced: float = amount * mult * (1.0 - armor)
	hp -= reduced
	_hit_feedback(reduced, src_pos, type)

	if hp <= 0.0:
		_die()
	elif is_instance_valid(player_ref) and ai_state in SEARCH_STATES:
		_change_state(State.CHASE)

## What a landed hit shows and plays: the damage number, the sound, the flash, the flinch, the stagger of a heavy hit, the accent of a visible heavy hit or kill, the sparks and the blood, the hit marker of the crosshair. The Architect
## answers his own take_damage and called none of it (v10 N059: a bullet on the final boss gave one sound and took hit points off).
func _hit_feedback(reduced: float, src_pos: Vector3, type := EnemyRosterData.DamageType.BULLET) -> void:
	EventBus.enemy_damaged.emit(self, reduced)
	if reduced <= 0.0:
		return
	# Keep every pellet's damage, but just one voice, pose and burst per target/tick.
	var first := _feedback_frame != Engine.get_physics_frames()
	_feedback_frame = Engine.get_physics_frames()
	if first:
		_pellet_damage = 0.0
		if hp > 0.0 and _has_hit_bank:
			play_cue(&"hit", 0.0)
		else:
			AudioManager.play_sound_3d(_HIT_SFX, global_position, -6.0)
	# The locating visuals (flash, sparks, blood, crosshair hit) only show for a monster the player can actually see;
	# blind fire and damage-over-time on a hidden target keep the sound and the physics but leak no position.
	var seen := first and is_perceptible()
	if seen and not bool(SettingsManager.get_setting("reduce_flash", false)):
		_hit_flash()
	if reduced > 0.0 and src_pos != Vector3.ZERO and src_pos.is_finite() and (_recoil_lock <= 0.0 or hp <= 0.0):
		var away := global_position - src_pos
		away.y = 0.0
		var speed_kick := 3.8 if hp <= 0.0 else clampf(1.35 + reduced / maxf(1.0, max_hp) * 6.0, 1.35, 3.2)
		if type == EnemyRosterData.DamageType.ELECTRIC and hp > 0.0:
			# A short shudder. Sustained UV must not pin a target in place.
			speed_kick = 1.65
		_recoil = away.normalized() * speed_kick * (0.15 if is_in_group("boss") else 1.0)
		_recoil_lock = 0.35 if type == EnemyRosterData.DamageType.ELECTRIC else 0.15
	if seen and _rig:
		_rig.flinch(src_pos)
	var heavy := reduced >= max_hp * HEAVY_HIT
	# A full five-pellet blast can interrupt a Brute after armor. A single pellet cannot.
	if monster_id == &"brute" and _shot_point.is_finite():
		_pellet_damage += reduced
		heavy = _pellet_damage >= max_hp * 0.08
	if heavy:
		_stagger_frame = _feedback_frame
		_stagger_left = maxf(_stagger_left, STAGGER_SEC)
		if _telegraph:
			_telegraph.cancel_flash()
		attack_timer = maxf(attack_timer, STAGGER_SEC)
	if seen:
		var point := _shot_point if _shot_point.is_finite() else global_position + Vector3.UP * 0.25
		var through := (point - src_pos).normalized() if src_pos != Vector3.ZERO else Vector3.ZERO
		_spawn_vfx(_VFX_HIT, point, -through)
		if type != EnemyRosterData.DamageType.ELECTRIC:
			_spawn_vfx(_VFX_BLOOD_HIT, point, through)
		# A shot supplies its contact point. WeaponBase chooses the strongest
		# visible pellet after the spread, including on the Architect.
		if not _shot_point.is_finite() and (heavy or hp <= 0.0):
			WowDirector.combat_impact(WowDirector.Impact.KILL if hp <= 0.0 else WowDirector.Impact.STAGGER, point)
		EventBus.crosshair_state_changed.emit(&"hit")

## A short physical displacement, separate from AI velocity. Light hits
## move the capsule but never cancel a warned attack or chain-stun a boss.
func _push_wound(delta: float) -> void:
	if _recoil.is_zero_approx():
		return
	move_and_collide(_recoil * delta)
	_recoil = _recoil.move_toward(Vector3.ZERO, 16.0 * delta)


const _HIT_FLASH_COLOR := Color("#c9a24a")
const _HIT_FLASH_SEC: float = 0.1

func _hit_flash() -> void:
	var root = get_node_or_null("VisualRoot")
	if not root:
		return
	# V02: brass, not pure #fff. The restore used to duplicate the flash
	# material itself, so a monster stayed lit after its first hit; the
	# original is kept in meta so overlapping hits restore it too.
	for mesh in root.find_children("*", "MeshInstance3D", true, false):
		if not mesh.material_override or (_telegraph and _telegraph.is_flashing(mesh)):
			continue
		if not mesh.has_meta(&"hit_flash_orig"):
			mesh.set_meta(&"hit_flash_orig", mesh.material_override)
		var orig: Material = mesh.get_meta(&"hit_flash_orig")
		var mat := orig.duplicate() as StandardMaterial3D
		if mat == null:
			continue
		mat.albedo_color = mat.albedo_color.lerp(_HIT_FLASH_COLOR, 0.12)
		mat.emission_enabled = false
		mesh.material_override = mat
		var restore := func() -> void:
			if is_instance_valid(mesh) and mesh.material_override == mat:
				mesh.material_override = orig
				mesh.remove_meta(&"hit_flash_orig")
		create_tween().tween_callback(restore).set_delay(_HIT_FLASH_SEC)

@rpc("any_peer", "reliable")
func _request_damage(amount: float, type: int = int(EnemyRosterData.DamageType.BULLET)) -> void:
	if _net_active and not is_multiplayer_authority():
		return
	take_damage(clampf(amount, 0.0, 200.0), Vector3.ZERO, type as EnemyRosterData.DamageType)

func stun(duration: float = 2.0) -> void:
	if ai_state == State.DEAD:
		return
	_flee_timer = 0.0
	_stun_timer = duration
	if _rig != null and is_instance_valid(player_ref) and ai_state != State.STUN:
		_rig.flinch(player_ref.global_position)
	_change_state(State.STUN)


## Overdrive Pulse: the amber burst both stuns and physically pushes back
## stalkers inside the 9.5 m radius (HorrorTensionDirector signal).
func apply_light_stagger(duration: float, origin: Vector3) -> void:
	if ai_state == State.DEAD:
		return
	stun(maxf(0.05, duration))
	var away: Vector3 = global_position - origin
	away.y = 0.0
	if away.length_squared() < 0.04:
		away = Vector3(cos(randf() * TAU), 0.0, sin(randf() * TAU))
	apply_knockback(away.normalized() * maxf(chase_speed, speed) * 1.4)


func retreat_from_light(origin: Vector3, duration: float) -> void:
	if ai_state == State.DEAD:
		return
	apply_light_stagger(maxf(0.1, duration * 0.5), origin)
	_flee_timer = maxf(_flee_timer, duration)
	_change_state(State.FLEE)


func _trigger_flee() -> void:
	if ai_state in INTERRUPT_STATES:
		return
	_change_state(State.FLEE)
	_flee_timer = flee_duration

func _die() -> void:
	if ai_state == State.DEAD:
		return
	# Play the species cue once while this life still owns its position.
	play_cue(&"death", 0.0)
	_change_state(State.DEAD)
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
	if is_perceptible():
		_spawn_vfx(_VFX_DEATH, global_position + Vector3.UP * 0.25)

func _spawn_vfx(scene: PackedScene, pos: Vector3, direction: Vector3 = Vector3.ZERO) -> void:
	if int(SettingsManager.get_setting("effects", 2)) > 0:
		preload("res://scripts/effects/vfx_pool.gd").spawn(scene, pos, get_tree(), direction)

func _trigger_death() -> void:
	_die()


func _change_state(new_state: State) -> void:
	if new_state in COMBAT_STATES and _ignores_player():
		return
	var prev := ai_state
	ai_state = new_state
	if new_state not in SEARCH_STATES:
		_notice_left = 0.0
	if prev != new_state:
		_lane_return = Vector3.INF
		_pending_curb_turn = Vector3.INF
		_tension_stuck_sec = 0.0
		_tension_last_pos = global_position if is_inside_tree() else Vector3.INF
		_sidestep_left = 0.0
		_edge_left = 0.0
		_edge_dest = Vector3.INF
		if new_state != State.CHASE:
			_finish_heavy_step()
		if prev == State.INVESTIGATE:
			_impact_hold = 0.0
			_release_flush()
			_investigate_timer = 0.0
		if new_state == State.PATROL:
			_patrol_left = 10.0
		if new_state in COMBAT_STATES:
			_contact_left = 0.0
		if new_state in INTERRUPT_STATES and _telegraph:
			_telegraph.cancel_flash()
		if new_state == State.ATTACK:
			# Winnability: гасим остаточную скорость при входе в атаку.
			# Иначе монстр (и Архитектор в P2, когда он стоит под фонарём
			# и призывает тени) продолжал скользить с последней скоростью
			# убегая за край арены — бой становился непроходимым.
			velocity = Vector3(0.0, velocity.y, 0.0)
		if new_state == State.CHASE:
			# A target can leave the area before the next perception tick.
			# Remember acquisition, not the hidden body's later exit position.
			if prev in SEARCH_STATES and not _player_hiding:
				if is_instance_valid(player_ref) and player_ref.is_inside_tree():
					_last_seen = player_ref.global_position
			EventBus.player_detected.emit(monster_id)
			play_cue(&"chase")
			if not is_in_group("boss"):
				EventBus.noise_emitted.emit(Vector2(global_position.x, global_position.z), PACK_CALL_RANGE if monster_id in PACK_CALLERS else ALERT_RANGE)
				if prev in SEARCH_STATES:
					_react_timer = SettingsManager.difficulty_scale("reaction_sec")  # Easy: it stands noticing first
					if is_instance_valid(player_ref) and player_ref.is_inside_tree() and is_inside_tree():
						# On rear acquisition give the player time to turn, without resetting on every swing.
						var offset := global_position - player_ref.global_position
						if offset.length_squared() < 36.0 and player_ref.global_basis.z.dot(offset) > 0.0:
							_react_timer = maxf(_react_timer, 0.48 if OS.has_feature("mobile") else 0.25)
		elif new_state == State.INVESTIGATE:
			play_cue(&"investigate")
		elif new_state == State.ATTACK and monster_id != &"hound":
			play_cue(&"attack")

## S9.3 monster audio cues. Subclasses set CUES via _set_cues() in _ready().
## Each entry: cue name -> {"file": String, "db": float, "range": float}
# Creatures without a recorded death call use a short release from their own voice.
const _DEATH_RELEASES := {
	&"crawler": {"file": "monster_crawler_scrape", "db": -7.0, "span": Vector2(0.34, 0.31)},
	&"destroyer": {"file": "monster_destroyer_hum", "db": -10.0, "span": Vector2(0.59, 0.46)},
	&"shadow": {"file": "monster_shadow_click", "db": -8.0, "span": Vector2(0.024, 0.18)},
}
var _cues: Dictionary = {}
var _has_hit_bank := false
var _cue_cooldown: Dictionary = {}
var _vocal: AudioStreamPlayer3D

func _set_cues(cues: Dictionary) -> void:
	_cues = cues
	if not cues.has(&"death") and _DEATH_RELEASES.has(monster_id):
		_cues = cues.duplicate()
		_cues[&"death"] = _DEATH_RELEASES[monster_id]
	var hit: Dictionary = cues.get(&"hit", {})
	_has_hit_bank = not hit.is_empty() and not cue_path(String(hit.get("file", ""))).is_empty()

## All shipped species cues use the Ogg bank.
static func cue_path(file: String) -> String:
	var path := "res://assets/audio/sfx/%s.ogg" % file
	return path if ResourceLoader.exists(path) else ""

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
	# A loop never releases its pooled voice. Preserve the source for other users.
	var stream := load(path) as AudioStream
	if stream == null:
		return
	if stream is AudioStreamOggVorbis and stream.loop:
		stream = stream.duplicate()
		(stream as AudioStreamOggVorbis).loop = false
		stream.set_meta(&"clip_path", path)
	elif stream is AudioStreamWAV and stream.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		stream = stream.duplicate()
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
		stream.set_meta(&"clip_path", path)
	var gain := minf(float(data.get("db", -6.0)), -6.0)
	var span: Vector2 = data.get("span", Vector2.ZERO)
	# One throat per creature. A fatal release can finish its own cry even
	# when combat filled the pool; never displace another creature's tell.
	if cue == &"death" and is_instance_valid(_vocal) and _vocal.playing \
			and _vocal.get_meta(&"vocal_owner", 0) == get_instance_id() and not AudioManager.is_suspended() \
			and ((_vocal.stream == stream and span != Vector2.ZERO) or AudioManager.admit_clip(stream, _vocal)):
		AudioManager._cancel_envelope(_vocal)
		_vocal.stop()
		_vocal.stream = stream
		_vocal.global_position = global_position
		_vocal.volume_db = gain
		_vocal.pitch_scale = 1.0
		if span == Vector2.ZERO:
			_vocal.play()
		else:
			AudioManager.play_foley_slice(_vocal, span)
		return
	var register := 0.76 if cue == &"growl" else 1.0
	var voice := am.play_sound_3d(stream, global_position, gain, &"Combat", span, register) as AudioStreamPlayer3D
	if is_instance_valid(voice) and voice.playing:
		_vocal = voice
		voice.set_meta(&"vocal_owner", get_instance_id())
	# A kill can land inside the mixer's 60 ms duplicate window for a charge
	# or scream. Give its distinct release one more pooled slot after that edge.
	if voice == null and cue == &"death" and span != Vector2.ZERO and AudioManager.is_unlocked() and not AudioManager.is_suspended():
		get_tree().create_timer(0.08, false).timeout.connect(_release_death_tail.bind(stream, global_position, gain, span), CONNECT_ONE_SHOT)

func _release_death_tail(stream: AudioStream, point: Vector3, gain: float, span: Vector2) -> void:
	if ai_state == State.DEAD and not is_queued_for_deletion() and GameManager.is_playing() and not AudioManager.is_suspended():
		AudioManager.play_sound_3d(stream, point, gain, &"Combat", span, 1.0)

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

@rpc("any_peer", "unreliable")
func _sync_monster_state(pos: Vector3, rot: float, state: int, remote_hp: float) -> void:
	if is_multiplayer_authority():
		return
	_remote_pos = pos
	_remote_rot = rot
	ai_state = state as State
	if remote_hp >= 0.0:
		hp = remote_hp
