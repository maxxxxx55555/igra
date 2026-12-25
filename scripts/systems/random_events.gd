extends Node
enum Ev { BLACKOUT, SURGE, DISTRESS, ACCIDENT, HALLUCINATION }
const NAMES := {
	Ev.BLACKOUT: "EVENT_BLACKOUT",
	Ev.SURGE: "EVENT_SURGE",
	Ev.DISTRESS: "EVENT_DISTRESS",
	Ev.ACCIDENT: "EVENT_ACCIDENT",
	Ev.HALLUCINATION: "EVENT_HALLUCINATION",
}
## A step that is not there (GDD achievement "Who's There?"): the shadows' click, close behind the player.
const HALLUCINATION_SOUND: AudioStream = preload("res://assets/audio/sfx/mon_shadow_teleport.ogg")
const EVENT_SOUNDS: Array[AudioStream] = [
	preload("res://assets/audio/sfx/interact/generator_stop.ogg"),
	AudioManager.LIGHT_DISRUPTED_SFX,
	preload("res://assets/audio/ambience/district_details/police_radio_static.ogg"),
	preload("res://assets/audio/ambience/district_details/warehouses_cargo_impact.ogg"),
	HALLUCINATION_SOUND,
]
const DISTANCES := [14.0, 6.0, 8.0, 13.0, 5.0]
# Isolate bursts from the long district beds, including their natural tails.
const SLICES := {Ev.DISTRESS: Vector2(19.55, 2.6), Ev.ACCIDENT: Vector2(19.18, 1.9)}
# Atmospheric only: no light, noise, reward or hallucination events. Use
# short windows from the game's own beds; never layer a 30 s loop on a loop.
const DETAILS: Array[AudioStream] = [
	preload("res://assets/audio/ambience/district_details/warehouses_metal_creak.ogg"),
	preload("res://assets/audio/ambience/district_details/park_bare_trees_wind.ogg"),
	preload("res://assets/audio/ambience/district_details/police_boots_concrete.ogg"),
]
const WINDOWS := [Vector2(3.1, 1.4), Vector2(10.3, 2.1), Vector2(18.5, 1.65)]
const QUIET_SEC := 12.0
var _detail: AudioStreamPlayer3D
var _detail_left := 0.0
var _detail_age := 0.0
var _last_detail := -1
var _audio_rng := RandomNumberGenerator.new()
var _last_event := -1
var _timer: float = 0.0
## Blackout+ (New Game+): the street the player walks loses its lamps on its own clock, about once a minute.
const OUTAGE_GAP := Vector2(50.0, 70.0)
var _outage_timer: float = OUTAGE_GAP.x
@export var min_interval: float = 60.0
@export var max_interval: float = 95.0
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_timer = randf_range(min_interval, max_interval)
	_detail_left = _audio_rng.randf_range(24.0, 39.0)
	_detail = AudioStreamPlayer3D.new()
	_detail.name = "NightDetail"
	_detail.bus = &"Environment"
	_detail.process_mode = Node.PROCESS_MODE_PAUSABLE
	_detail.unit_size = 6.0
	_detail.max_distance = 32.0
	_detail.max_db = -13.0
	add_child(_detail)
	EventBus.district_entered.connect(_quiet.unbind(1))
	EventBus.game_state_changed.connect(_quiet.unbind(1))
	EventBus.player_detected.connect(_quiet.unbind(1))
	EventBus.player_damaged.connect(_quiet.unbind(1))
	AudioManager.suspension_changed.connect(_quiet.unbind(1))


func _quiet() -> void:
	_detail_left = maxf(_detail_left, QUIET_SEC)
	if is_instance_valid(_detail) and _detail.stream != null:
		_detail.stop()
		_detail.stream = null


func _exit_tree() -> void:
	_quiet()


func _blocked() -> bool:
	return get_tree().paused or not GameManager.is_playing() or AudioManager.is_suspended() \
		or UIManager.is_hud_blocked() or get_tree().has_group(&"onboarding_open") \
		or get_tree().has_group(&"boss") or get_tree().has_group(&"boss_hazard") \
		or get_tree().has_group(&"monster_warning_voices")


func _unsafe_moment() -> bool:
	var player := GameManager.player
	if not is_instance_valid(player) or not player.is_inside_tree() or player.get("_in_hiding") == true or player.get_meta(&"inside_well", false):
		return true
	for mob in get_tree().get_nodes_in_group(&"monsters"):
		if mob is BaseMonster and (mob.has_attack_warning() or mob.ai_state in [BaseMonster.State.CHASE, BaseMonster.State.ATTACK]):
			return true
	return not AudioManager.has_voice_room()


func _process(delta: float) -> void:
	if _blocked():
		if _detail.stream != null:
			_quiet()
		return
	_timer -= delta
	_detail_left -= delta
	_tick_outage(delta)
	if _timer <= 0.0:
		_timer = randf_range(min_interval, max_interval) if _fire() else QUIET_SEC
	elif _detail.stream != null:
		_detail_age += delta
		var span: Vector2 = WINDOWS[_last_detail]
		var remaining := span.y - _detail_age
		if remaining <= 0.0:
			_quiet()
		else:
			var envelope := smoothstep(0.0, 0.12, _detail_age) * smoothstep(0.0, 0.45, remaining)
			_detail.volume_db = lerpf(-65.0, -13.0, envelope)
	elif _detail_left <= 0.0 and _timer >= QUIET_SEC:
		_try_detail()


## No _unsafe_moment() here: losing the lamp you shelter under is the danger the modifier sells.
func _tick_outage(delta: float) -> void:
	if NewGamePlus.get_outage_seconds() <= 0.0:
		return
	_outage_timer -= delta
	if _outage_timer > 0.0:
		return
	var here := StringName(DistrictManager.current_district)
	for lamp in get_tree().get_nodes_in_group(&"streetlights"):
		if lamp.get("district_id") == here and lamp.has_method(&"is_powered") and lamp.is_powered():
			_outage_timer = randf_range(OUTAGE_GAP.x, OUTAGE_GAP.y)
			_quiet()
			_play_event(Ev.BLACKOUT)
			EventBus.inventory_notice.emit(LocalizationManager.t(NAMES[Ev.BLACKOUT]))
			EventBus.district_blackout.emit(here)
			return
	_outage_timer = QUIET_SEC


func _try_detail() -> void:
	if _detail_left > 0.0 or _detail.stream != null or _blocked():
		return
	_detail_left = QUIET_SEC
	if _unsafe_moment():
		return
	var listener := GameManager.player as Node3D
	if not is_instance_valid(listener) or not listener.is_inside_tree() or listener.get("_in_hiding") == true:
		return
	if PowerGrid.get_stage(StringName(DistrictManager.current_district)) != DistrictData.Stage.DARK:
		return
	# Leave the director's genuine stalker call (and its accessibility
	# settings) alone. Don't imply a location for a real hidden assailant.
	if HorrorTension._dread_cooldown > HorrorTension.DREAD_INTERVAL - QUIET_SEC:
		return
	for node in get_tree().get_nodes_in_group(&"monsters"):
		var mob := node as BaseMonster
		if mob != null and mob.ai_state != BaseMonster.State.DEAD and mob.global_position.distance_squared_to(listener.global_position) < 22.0 * 22.0:
			return
	var pick := _audio_rng.randi_range(0, DETAILS.size() - 1)
	if pick == _last_detail:
		pick = (pick + 1) % DETAILS.size()
	var side := 1.0 if _audio_rng.randf() < 0.5 else -1.0
	var angle := side * (0.76 if pick == 2 else _audio_rng.randf_range(1.25, 2.8))
	var away := listener.global_basis.z.rotated(Vector3.UP, angle)
	_detail.global_position = listener.global_position + Vector3.UP + away * (8.0 if pick == 2 else 13.0)
	_detail.stream = DETAILS[pick]
	_detail.volume_db = -65.0
	_detail.play(WINDOWS[pick].x)
	_detail_age = 0.0
	_last_detail = pick
	_detail_left = _audio_rng.randf_range(42.0, 63.0)


func _play_event(ev: int) -> void:
	var listener := get_tree().get_first_node_in_group("player") as Node3D
	if not is_instance_valid(listener):
		return
	var direction := Vector3.RIGHT.rotated(Vector3.UP, _audio_rng.randf() * TAU)
	if ev == Ev.HALLUCINATION:
		direction = listener.global_basis.z.normalized().rotated(Vector3.UP, _audio_rng.randf_range(-0.4, 0.4))
	var origin: Vector3 = listener.global_position + direction * DISTANCES[ev]
	AudioManager.play_sound_3d(EVENT_SOUNDS[ev], origin, -5.0, &"Environment", SLICES.get(ev, Vector2.ZERO))

func _fire() -> bool:
	if _blocked() or _unsafe_moment():
		return false
	_quiet()
	var choices := [Ev.DISTRESS, Ev.ACCIDENT, Ev.HALLUCINATION]
	if not bool(SettingsManager.get_setting("reduce_flash", false)):
		choices.append(Ev.SURGE)
		if not PowerGrid.all_restored():
			choices.append(Ev.BLACKOUT)
	choices.erase(_last_event)
	var ev: int = choices.pick_random()
	_last_event = ev
	_play_event(ev)
	EventBus.inventory_notice.emit(LocalizationManager.t(NAMES[ev]))
	match ev:
		Ev.BLACKOUT:
			var d := _random_non_full_district()
			if d != &"":
				EventBus.district_blackout.emit(d)
		Ev.SURGE:
			EventBus.light_disrupted.emit()
		Ev.ACCIDENT:
			var p := get_tree().get_first_node_in_group("player")
			if is_instance_valid(p):
				EventBus.noise_emitted.emit(Vector2(p.global_position.x, p.global_position.z), 320.0)
		Ev.HALLUCINATION:
			EventBus.hallucination_heard.emit()
	return true

func _random_non_full_district() -> StringName:
	var candidates: Array = []
	for d in PowerGrid.all_districts():
		if d.stage < DistrictData.Stage.FULL:
			candidates.append(d.id)
	if candidates.is_empty():
		return &""
	return candidates[randi() % candidates.size()]
