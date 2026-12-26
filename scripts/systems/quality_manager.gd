extends Node
## T17: авто-подстройка графики под FPS поверх существующих тиров
## SettingsManager.GRAPHICS_TIERS (0=Low..3=Ultra).
##
## FPS < 30 пять секунд подряд -> тир вниз. FPS >= 45 десять секунд
## подряд -> тир вверх, но не выше "потолка" — тира, который последним
## выбрал сам игрок в настройках (авто-подъём не должен превышать то,
## что игрок выставил вручную).
##
## Low and Medium default to 30 FPS unless the player chose another cap. A tier holding 30 cannot reach 45 to step up, and the 29.x FPS
## of a machine that holds the cap counted as "under 30". Both limits are no higher than CAP_SHARE of the cap now; each drop doubles the wait before the next raise, so a machine that cannot
## hold a tier does not flip between two every 15 s; the tier the player chose is kept under `graphics_ceiling`, because the one the manager applies is saved with the settings.

const LOW_FPS: float = 30.0
const STABLE_FPS: float = 45.0
const DROP_AFTER: float = 5.0
const RAISE_AFTER: float = 10.0
const CAP_SHARE: float = 0.9

var enabled: bool = true
var _sample_elapsed := 0.0
var _low_timer: float = 0.0
var _stable_timer: float = 0.0
var _raise_after: float = RAISE_AFTER
var _ceiling: int = 2
var _adjusting_self: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ceiling = int(SettingsManager.get_setting("graphics_ceiling", SettingsManager.get_setting("graphics_tier", 2)))
	EventBus.settings_changed.connect(_on_settings_changed)

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)

func _on_settings_changed(key: String, value: Variant) -> void:
	if key != "graphics_tier" or _adjusting_self:
		return
	_sample_elapsed = 0.0
	_ceiling = int(value)
	_store_ceiling()
	_raise_after = RAISE_AFTER
	_low_timer = 0.0
	_stable_timer = 0.0

func _process(delta: float) -> void:
	# The engine reports a one-second rate. Avoid 60 identical settings
	# lookups while still accounting for all elapsed play time.
	if not enabled or not GameManager.is_playing() or get_tree().paused or _is_loading():
		_sample_elapsed = 0.0
		_low_timer = 0.0
		_stable_timer = 0.0
		return
	_sample_elapsed += delta
	if _sample_elapsed >= 0.25:
		var elapsed := _sample_elapsed
		_sample_elapsed = 0.0
		step(Engine.get_frames_per_second(), elapsed)

## A run is PLAYING from the press of Play. The slow pictures behind the loading curtain say nothing about the street: they cost every fresh
## install a tier, and the change recompiled all of it a few seconds into the game.
func _is_loading() -> bool:
	var scene := get_tree().current_scene
	return UIManager.is_boot_curtain_active() or not is_instance_valid(scene) or scene.scene_file_path == Routes.LOADING

## One reading of the frame rate (the last second), taken `delta` seconds after the one before.
func step(fps: float, delta: float) -> void:
	if not enabled or GameManager == null or not GameManager.is_playing():
		_low_timer = 0.0
		_stable_timer = 0.0
		return
	var tier := int(SettingsManager.get_setting("graphics_tier", 2))
	# Use the running cap, not the visual preset: Medium may run at 30, 60, or 120.
	var effective_cap: float = float(Engine.max_fps) if Engine.max_fps > 0 else 60.0
	var limit: float = effective_cap * CAP_SHARE
	if fps < minf(LOW_FPS, limit):
		_low_timer += delta
		_stable_timer = 0.0
		if _low_timer >= DROP_AFTER and tier > 0:
			_low_timer = 0.0
			_raise_after *= 2.0
			_set_tier(tier - 1)
	elif fps >= minf(STABLE_FPS, limit):
		_stable_timer += delta
		_low_timer = 0.0
		if _stable_timer >= _raise_after and tier < _ceiling:
			_stable_timer = 0.0
			_set_tier(tier + 1)
	else:
		_low_timer = 0.0
		_stable_timer = 0.0

func _store_ceiling() -> void:
	# set_setting broadcasts to every settings listener, even on a no-op.
	if int(SettingsManager.get_setting("graphics_ceiling", -1)) != _ceiling:
		SettingsManager.set_setting("graphics_ceiling", _ceiling)

func _set_tier(idx: int) -> void:
	_adjusting_self = true
	_store_ceiling()
	SettingsManager.set_graphics_tier(idx)
	_adjusting_self = false
