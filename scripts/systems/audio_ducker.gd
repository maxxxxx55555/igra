extends Node
## Ducking (docs/AUDIO_CONSISTENCY.md): when a cue the player must hear arrives (a boss roar or a new phase, a broadcast), the Music and Ambient buses drop 12 dB for 2 s: down in 0.15 s, held, back in 0.6 s. An Amplify effect on each bus does it, so the
## volume sliders keep their own say. A second cue inside the hold starts the dip again from where it is.
## A sting (an achievement, a quest, a secret, a restored district, a boss down) dips them 6 dB for 1.2 s (docs/AUDIO_COVERAGE.md, the mood matrix: stings and dialogue duck the music); it never lifts a deeper dip that is still held.

const BUSES: Array[StringName] = [&"Music", &"Ambient"]
const DUCK_DB: float = -12.0
const HOLD_SEC: float = 2.0
const STING_DB: float = -6.0
const STING_HOLD_SEC: float = 1.2
const DOWN_SEC: float = 0.15
const UP_SEC: float = 0.6

var _amps: Array[AudioEffectAmplify] = []
var _tween: Tween = null
var _db: float = 0.0
var _held_depth: float = 0.0
var _screen_fade: Tween
var _screen_db := 0.0
var _screen_target := 0.0
var _shop_open := false

func _on_suspension_changed(suspended: bool) -> void:
	if suspended:
		reset_duck()

func _ready() -> void:
	AudioManager.suspension_changed.connect(_on_suspension_changed)
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus: StringName in BUSES:
		var index: int = AudioServer.get_bus_index(bus)
		if index < 0:
			continue
		var amp := AudioEffectAmplify.new()
		AudioServer.add_bus_effect(index, amp)
		_amps.append(amp)
	EventBus.player_detected.connect(func(_id: StringName) -> void: duck(-7.0, 0.85))
	EventBus.enemy_attack.connect(func(_damage: int) -> void: duck(-5.0, 0.45))
	EventBus.boss_spawned.connect(duck)
	EventBus.boss_phase_changed.connect(func(_phase: int) -> void: duck())
	EventBus.final_night_started.connect(_sting)
	EventBus.game_won.connect(_sting)
	EventBus.voice_line.connect(func(_text: String) -> void: duck())
	EventBus.achievement_unlocked.connect(_sting)
	EventBus.quest_completed.connect(_sting)
	EventBus.level_completed.connect(_sting)
	EventBus.secret_found.connect(_sting)
	EventBus.streetlight_activated.connect(func(_id: String) -> void: duck(-4.0, 0.75))
	EventBus.document_unlocked.connect(func(_id: String) -> void: duck(-5.0, 1.2))
	EventBus.item_picked_up.connect(_on_pickup)
	EventBus.district_restored.connect(_sting)
	EventBus.boss_defeated.connect(_sting)
	EventBus.game_started.connect(reset_duck)
	EventBus.game_state_changed.connect(_on_state)
	EventBus.ui_screen_opened.connect(_on_screen_opened)
	EventBus.ui_screen_closed.connect(_on_screen_closed)

func _on_state(state: int) -> void:
	if state == GameManager.GameState.MENU:
		reset_duck()
	if state != GameManager.GameState.PAUSED:
		_shop_open = false
	_refresh_screen_mix()

func _on_screen_opened(id: String) -> void:
	if id == "Shop":
		_shop_open = true
		_refresh_screen_mix()

func _on_screen_closed(id: String) -> void:
	if _shop_open and id in ["Shop", "all"]:
		_shop_open = false
		_refresh_screen_mix()

# Keep UI transitions independent of the attack and release of story cues.
func _refresh_screen_mix() -> void:
	var target := -4.0 if _shop_open or GameManager.is_paused() else 0.0
	if target == _screen_target:
		return
	_screen_target = target
	if is_instance_valid(_screen_fade) and _screen_fade.is_running():
		_screen_fade.kill()
	# Sine easing interpolates power with cos²/sin² weights, even on reversal.
	_screen_fade = create_tween().set_ignore_time_scale(true)
	_screen_fade.finished.connect(func() -> void: _screen_fade = null, CONNECT_ONE_SHOT)
	_screen_fade.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_screen_fade.tween_method(_set_screen_power, db_to_linear(2.0 * _screen_db),
		db_to_linear(2.0 * target), 1.5)

func _set_screen_power(power: float) -> void:
	_screen_db = linear_to_db(maxf(power, 0.00000001)) * 0.5
	_set_db(_db)

func _on_pickup(id: StringName, _amount: int) -> void:
	var item := ItemDatabase.get_item(id)
	if item != null and item.rarity >= ItemData.Rarity.RARE:
		duck(-5.0, 0.9)

func reset_duck() -> void:
	_held_depth = 0.0
	if is_instance_valid(_tween) and _tween.is_running():
		_tween.kill()
	_tween = null
	_set_db(0.0)

func _exit_tree() -> void:
	if is_instance_valid(_screen_fade) and _screen_fade.is_running():
		_screen_fade.kill()
	_screen_fade = null
	reset_duck()
	for bus: StringName in BUSES:
		var idx: int = AudioServer.get_bus_index(bus)
		if idx < 0:
			continue
		for i: int in range(AudioServer.get_bus_effect_count(idx) - 1, -1, -1):
			var amp := AudioServer.get_bus_effect(idx, i) as AudioEffectAmplify
			if amp != null and _amps.has(amp):
				AudioServer.remove_bus_effect(idx, i)
	_amps.clear()

func _sting(_a: Variant = null, _b: Variant = null) -> void:
	duck(STING_DB, STING_HOLD_SEC)

func duck_warning() -> void:
	duck(-4.0, 0.36, 0.045)

func duck(depth_db: float = DUCK_DB, hold_sec: float = HOLD_SEC, attack_sec: float = DOWN_SEC) -> void:
	if AudioManager.is_suspended():
		return
	if is_instance_valid(_tween) and _tween.is_running():
		# A weaker cue in the same frame must not cancel the attack of a
		# stronger one. During release, start a fresh hold from the actual gain.
		if _held_depth < depth_db:
			return
		_tween.kill()
	_held_depth = depth_db
	_tween = create_tween().set_ignore_time_scale(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.finished.connect(func() -> void: _tween = null, CONNECT_ONE_SHOT)
	# A softer cue arriving during recovery should never hurry the gain back up.
	var ramp := UP_SEC if _db < depth_db else attack_sec
	var target_gain := db_to_linear(depth_db)
	_tween.tween_method(_set_gain, db_to_linear(_db), target_gain, ramp)
	_tween.tween_interval(hold_sec)
	_tween.tween_callback(func() -> void: _held_depth = 0.0)
	_tween.tween_method(_set_gain, target_gain, 1.0, UP_SEC)

# Ease the actual amplitude so the loud end of a deep fade stays gentle.
func _set_gain(gain: float) -> void:
	_set_db(linear_to_db(maxf(gain, 0.0001)))

func _set_db(value: float) -> void:
	_db = value
	# Follow the warning envelope on weather without ducking nearby SFX.
	AudioManager.weather_duck_db = value * 0.6
	for amp: AudioEffectAmplify in _amps:
		amp.volume_db = value + _screen_db
