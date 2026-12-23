extends Node
## Autoload "DayNight": the in-world clock (starts at 20:00, day_duration_sec
## per full 24 h cycle, scaled by the NG+ "cycle" knob).
##
## It used to also repaint the WorldEnvironment toward a daytime sky (ambient
## up to 0.60, blue sky) between 06:00 and 18:00. GDD.md:261 is explicit -
## "Дня нет" (there is no day) - and the live environment writer is
## world_env_setup.gd. That painter only stayed harmless because its one-shot
## lookup in _ready() ran before any scene existed and always found nothing,
## so it was removed rather than left as a latent canon violation (TZ V01).

@export var day_duration_sec: float = 1440.0
@export var start_hour: float = 20.0

var _t: float = 0.0
var _base_duration: float

func _ready() -> void:
	# Ручка NG+ "cycle" (Sprint): множитель длины цикла, напр. 0.85 = короче.
	# call_deferred: автозагрузка DayNight идёт в project.godot раньше
	# NewGamePlus, и на её _ready() модификаторы ещё не загружены
	# (_load_save() выполнится позже) — прямой вызов тут всегда читал бы 1.0.
	_base_duration = day_duration_sec if is_finite(day_duration_sec) and day_duration_sec > 0.0 else 1440.0
	EventBus.game_started.connect(_apply_cycle_multiplier)
	_apply_cycle_multiplier.call_deferred()

func _apply_cycle_multiplier() -> void:
	if not is_inside_tree() or not is_instance_valid(NewGamePlus):
		return
	var factor := NewGamePlus.get_night_cycle_multiplier()
	var cycle := _base_duration * factor
	day_duration_sec = cycle if is_finite(cycle) and cycle > 0.0 else _base_duration


func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.game_started.is_connected(_apply_cycle_multiplier):
		EventBus.game_started.disconnect(_apply_cycle_multiplier)

func _process(delta: float) -> void:
	if is_finite(delta) and delta > 0.0 and day_duration_sec > 0.0:
		_t = fposmod(_t + delta, day_duration_sec)
