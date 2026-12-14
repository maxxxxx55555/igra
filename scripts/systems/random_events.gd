extends Node
enum Ev { BLACKOUT, SURGE, DISTRESS, ACCIDENT, HALLUCINATION }
const EV_COUNT: int = 5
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
var _audio_rng := RandomNumberGenerator.new()
var _timer: float = 0.0
@export var min_interval: float = 60.0
@export var max_interval: float = 95.0
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_timer = randf_range(min_interval, max_interval)
func _process(delta: float) -> void:
	if get_tree().paused or not GameManager.is_playing() or AudioManager.is_suspended():
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = randf_range(min_interval, max_interval)
		_fire()
func _play_event(ev: int) -> void:
	var listener := get_tree().get_first_node_in_group("player") as Node3D
	if not is_instance_valid(listener):
		return
	var direction := Vector3.RIGHT.rotated(Vector3.UP, _audio_rng.randf() * TAU)
	if ev == Ev.HALLUCINATION:
		direction = listener.global_basis.z.normalized().rotated(Vector3.UP, _audio_rng.randf_range(-0.4, 0.4))
	var origin: Vector3 = listener.global_position + direction * DISTANCES[ev]
	AudioManager.play_sound_3d(EVENT_SOUNDS[ev], origin, -5.0, &"Environment", SLICES.get(ev, Vector2.ZERO))

func _fire() -> void:
	if get_tree().paused or not GameManager.is_playing() or AudioManager.is_suspended():
		return
	var ev: int = randi() % EV_COUNT
	_play_event(ev)
	EventBus.inventory_notice.emit(LocalizationManager.t(NAMES[ev]))
	match ev:
		Ev.BLACKOUT:
			# Ручка NG+ "extra_dark_districts" (Blackout+): districts already
			# all start DARK on a new game (PowerGrid.reset()), so "one extra
			# starts dark" has nothing to subtract from at game start — but
			# this is the actual blackout mechanic the modifier is named
			# after, so the knob widens its blast radius instead: 1 district
			# normally, 1 + extra_dark_districts under Blackout+.
			var hits: int = 1 + NewGamePlus.get_extra_dark_districts()
			for i in hits:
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
func _random_non_full_district() -> StringName:
	var candidates: Array = []
	for d in PowerGrid.all_districts():
		if d.stage < DistrictData.Stage.FULL:
			candidates.append(d.id)
	if candidates.is_empty():
		return &""
	return candidates[randi() % candidates.size()]
