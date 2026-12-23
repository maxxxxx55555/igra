extends Node

signal noise_detected(source_pos: Vector2, radius: float, intensity: float, source_type: String)

@export var max_noise_sources: int = 32

var _sources: Array = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.noise_emitted.connect(_on_noise_emitted)

# Use the player's actual noise (including silent_steps and pack weight)
# for BOTH detection paths. A thrown lure is not muffled by the thrower's stance.
func stride_radius(actor: Node3D, level: float, running := false) -> float:
	var scale := 10.0
	if actor.has_method("is_sneaking") and actor.is_sneaking():
		scale = 4.0
	elif running or level >= 0.7:
		scale = 16.0
	return level * scale * NewGamePlus.get_modifier_multiplier("hunter_hearing")


func _on_noise_emitted(pos: Vector2, radius: float, intensity: float = 1.0, source_type: String = "generic") -> void:
	if not pos.is_finite() or not is_finite(radius) or radius <= 0.0 or not is_finite(intensity) or intensity <= 0.0:
		return
	var actor := GameManager.player as Node3D
	var reach := radius
	# EventBus has only (position, radius). Only reinterpret the four
	# authored step radii at the live player's feet, never a pack call.
	if radius in [0.5, 1.0, 3.0, 8.0] and is_instance_valid(actor) and actor.is_inside_tree() and actor.has_method("get_noise_level"):
		var foot := Vector2(actor.global_position.x, actor.global_position.z)
		var level := float(actor.get_noise_level())
		# A dodge while crouched also emits 3 m. Do not turn that into a quiet step.
		var dodge: bool = radius == 3.0 and actor.has_method("is_sneaking") and actor.is_sneaking()
		if pos.is_equal_approx(foot) and level > 0.0 and is_finite(level) and not dodge:
			reach = stride_radius(actor, level, radius == 8.0)
			source_type = "stride"
	if source_type != "stride":
		reach *= NewGamePlus.get_modifier_multiplier("hunter_hearing")
	if reach <= 0.0 or not is_finite(reach):
		return
	if _sources.size() >= max_noise_sources:
		_sources.pop_front()
	# Модификатор NG+ "whisper": hunter_hearing 0.7 — враги слышат на 30%
	# меньше. Весь шум в игре проходит через эту точку, поэтому ручка
	# применяется здесь один раз, а не в каждом источнике звука.
	_sources.append({
		"pos": pos,
		"radius": reach,
		"intensity": intensity,
		"type": source_type,
		"time": Time.get_ticks_msec() * 0.001
	})
	noise_detected.emit(pos, reach, intensity, source_type)

func get_noise_at(pos: Vector2) -> float:
	var total: float = 0.0
	var now: float = Time.get_ticks_msec() * 0.001
	for src in _sources:
		var age: float = now - src["time"]
		if age > src["radius"] * 0.5:
			continue
		var dist: float = pos.distance_to(src["pos"])
		if dist <= src["radius"]:
			var falloff: float = 1.0 - (dist / src["radius"])
			total += src["intensity"] * falloff * (1.0 - age * 0.2)
	return clampf(total, 0.0, 1.0)

func get_sources_in_range(pos: Vector2, radius: float) -> Array:
	var result: Array = []
	for src in _sources:
		if src["pos"].distance_to(pos) <= radius:
			result.append(src)
	return result

func clear() -> void:
	_sources.clear()