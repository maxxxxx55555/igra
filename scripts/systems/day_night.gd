extends Node
## Autoload "DayNight": the in-world clock (starts at 20:00, day_duration_sec
## per full 24 h cycle).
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

func _process(delta: float) -> void:
	if is_finite(delta) and delta > 0.0 and day_duration_sec > 0.0:
		_t = fposmod(_t + delta, day_duration_sec)
