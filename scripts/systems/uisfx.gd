extends Node
## Shared UI feedback uses the supplied mechanical clips, including fallbacks.
## Every button gets click(), hover() and press_pulse() from _wire below. error()/save()/achievement() need
## no per-caller wiring at all — they listen on EventBus signals that
## already fire at the right moments project-wide.

const _DIR: String = "res://assets/audio/sfx/"
const GESTURE_DEBOUNCE_MS := 45
const HOVER_INTERVAL_MS := 235
const QUEST_COMPLETE := preload("res://assets/audio/jingles/quest_complete.ogg")
const LEVEL_COMPLETE := preload("res://assets/audio/jingles/ach_unlock.ogg")
const BOSS_VICTORY := preload("res://assets/audio/sfx/ui_achievement.ogg")
const SAVE_SUCCESS := preload("res://assets/audio/sfx/interact/save_success.ogg")
var _last_gesture_ms: Dictionary[StringName, int] = {}

## Семь CC0-стингеров из пасса ui-audio. Все идут на шину UI одним выстрелом
## (docs/CERT_UIAUDIO.md §4): шина сухая, без компрессора и реверба, поэтому
## короткий стингер не ныряет под музыку и не тянет за собой хвост.
const _UI_DIR: String = "res://assets/audio/ui/"

## Sodium craft pack: deterministic mechanical UI clicks and district restoration.
const _CRAFT_DIR: String = "res://assets/audio/craft/"

## Wave 3: the tarnished-brass switch of the owner's menu reference.
const _CANON_DIR: String = "res://assets/audio/menu_canon/"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.achievement_unlocked.connect(func(_id: String) -> void: achievement())
	# Text notices have no sound; dedicated action signals own their feedback.
	EventBus.purchase_failed.connect(func(_item_id: String, _reason: String) -> void: error())
	EventBus.game_saved.connect(func() -> void: save())
	EventBus.secret_found.connect(func(_id: String) -> void: play_ui("secret_discovery_sting"))
	EventBus.quest_completed.connect(func(_id: String) -> void: _play_stream(QUEST_COMPLETE, &"UI", -6.0))
	EventBus.level_completed.connect(func(_id: String) -> void: _play_stream(LEVEL_COMPLETE, &"UI", -7.0))
	EventBus.boss_spawned.connect(func() -> void: play_ui("boss_sting"))
	EventBus.boss_defeated.connect(func() -> void: _play_stream(BOSS_VICTORY, &"UI", -6.0, 0.92))
	# v10 M6: the sting of a restored district, a tick for XP and a soft note when a healing consumable is used (the files of the music recipe that no take supplied: tools/gen_one_shots.py)
	EventBus.district_restored.connect(func(_id: StringName, _stage: int) -> void:
		if not PowerGrid.all_restored():  # MusicManager owns the full-grid cascade.
			play_craft("sfx_district_restored_sting.ogg", &"UI", -8.0))
	EventBus.xp_gained.connect(func(_amount: int) -> void: _play("ui_xp_tick", 1800.0, 0.03))
	EventBus.item_consumed.connect(func(_id: StringName, effect: String, _value: float) -> void:
		if effect == "HEAL":
			_play("ui_heal_soft", 520.0, 0.2))
	# Раньше на ui_screen_opened звучал процедурный клик из audio_manager.
	# Его глушит guard "_has_ui_sting", поэтому настоящий клик надо повесить
	# сюда — иначе переходы между экранами стали бы беззвучными.
	EventBus.ui_screen_opened.connect(func(_id: String) -> void: play_ui("menu_click"))
	get_tree().node_added.connect(_on_node_added)
	call_deferred("_wire_late_autoloads")

## Wait for autoloads that enter the tree after UISFX.
func _wire_late_autoloads() -> void:
	var wallet := get_node_or_null("/root/CoinWallet")
	if wallet != null:
		wallet.purchase_failed.connect(func(_reason: String) -> void: error())
	# EndingsManager owns ending_reached for all five endings.
	var daily := get_node_or_null("/root/DailyChallengeManager")
	if daily != null:
		daily.completed.connect(func(_reward: int) -> void: play_ui("daily_complete_sting"))
		daily.streak_milestone.connect(func(_days: int) -> void: play_ui("streak_milestone_sting"))

## Одиночный проигрыш стингера на шине UI. Имя — без префикса "ui_" и без
## расширения: play_ui("boss_sting") -> res://assets/audio/ui/ui_boss_sting.ogg
func play_ui(sound: String) -> void:
	if sound == "menu_click":
		menu_click()
		return
	_play_ui_sting(sound)

func _play_ui_sting(sound: String) -> void:
	if not _can_play():
		return
	if sound == "ending_sting" and EndingsManager.get_ending() != &"":
		return
	var path := _UI_DIR + "ui_" + sound + ".ogg"
	if not ResourceLoader.exists(path):
		return
	# Current stingers peak near -3 dBTP. Leave headroom for simultaneous cues.
	_play_stream(load(path) as AudioStream, &"UI", -6.0)

## Every button answers a press with a click and pulse; hover feedback is quiet, and a tab change clicks.
## A node is looked at one frame after it enters the tree, when its own screen has wired what it wants: a button that already has the click is left
## alone, and so is every control of the HUD (the touch buttons have their own press).
func _on_node_added(node: Node) -> void:
	if node is BaseButton or node is TabContainer:
		_wire.call_deferred(node.get_instance_id())

## By id: a node freed in its first frame cannot be passed as a typed argument (the engine refuses the call), and instance_from_id gives null for it.
func _wire(id: int) -> void:
	var node := instance_from_id(id) as Node
	if node == null or node.has_meta(&"ui_feel") or _in_hud(node):
		return
	node.set_meta(&"ui_feel", true)
	var tabs := node as TabContainer
	if tabs != null:
		tabs.tab_changed.connect(func(_tab: int) -> void: click())
		return
	var button := node as BaseButton
	if button.pressed.is_connected(click):
		return
	button.pressed.connect(click)
	button.pressed.connect(_on_button_pulse.bind(id))
	button.mouse_entered.connect(_on_button_hover.bind(id))

func _on_button_pulse(id: int) -> void:
	var button := instance_from_id(id) as BaseButton
	if button != null:
		press_pulse(button)

func _on_button_hover(id: int) -> void:
	var button := instance_from_id(id) as BaseButton
	if button != null and not button.disabled and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		hover()

func _in_hud(node: Node) -> bool:
	var up: Node = node
	while up != null:
		if up.is_in_group("hud"):
			return true
		up = up.get_parent()
	return false

# A button and the screen it opens may both request activation feedback.
# Navigation shares one slot; hover has its own. Action/result cues stay independent.
func _admit_gesture(cue: StringName) -> bool:
	if not _can_play():
		return false
	var now := Time.get_ticks_msec()
	var interval := HOVER_INTERVAL_MS if cue == &"hover" else GESTURE_DEBOUNCE_MS
	if now - _last_gesture_ms.get(cue, -interval) < interval:
		return false
	_last_gesture_ms[cue] = now
	return true

func menu_click() -> void:
	click()

func click() -> void:
	if not _admit_gesture(&"click"):
		return
	# Wave 3: the brass switch of the owner's reference replaces the craft tick.
	if ResourceLoader.exists(_CANON_DIR + "sfx_ui_brass_click.ogg"):
		_play_canon("sfx_ui_brass_click.ogg", -5.0, randf_range(0.95, 1.0))
		return
	if ResourceLoader.exists(_CRAFT_DIR + "sfx_ui_confirm_click.ogg"):
		play_craft("sfx_ui_confirm_click.ogg", &"UI", -5.0, randf_range(0.95, 1.0))
		return
	if ResourceLoader.exists(_UI_DIR + "ui_menu_click.ogg"):
		_play_ui_sting("menu_click")
		return
	_play("ui_click", 800.0, 0.05)

func hover() -> void:
	if not _admit_gesture(&"hover"):
		return
	# Pointer movement keeps visual feedback; the supplied craft hover tick is
	# quiet enough to answer deliberate pointer focus without the old beep spam.
	if ResourceLoader.exists(_CANON_DIR + "sfx_ui_brass_hover.ogg"):
		_play_canon("sfx_ui_brass_hover.ogg", -22.0, randf_range(0.93, 0.98))
		return
	if ResourceLoader.exists(_CRAFT_DIR + "sfx_ui_hover_tick.ogg"):
		play_craft("sfx_ui_hover_tick.ogg", &"UI", -21.0, randf_range(0.93, 0.98))


## One menu-canon one-shot on the UI bus.
func _play_canon(file: String, volume_db: float, pitch: float) -> void:
	var path := _CANON_DIR + file
	if not ResourceLoader.exists(path):
		return
	var stream := load(path) as AudioStream
	_play_stream(stream, &"UI", volume_db, pitch)

func play_craft(file: String, bus: StringName, volume_db: float, pitch: float = 1.0) -> void:
	if not _can_play():
		return
	var path := _CRAFT_DIR + file
	if not ResourceLoader.exists(path):
		return
	var stream := load(path) as AudioStream
	_play_stream(stream, bus, volume_db, pitch)

## docs/GAMEFEEL_SPEC.md UI press micro-scale; _wire gives it to every button.
const PRESS_SCALE: float = 0.95
const PRESS_SEC: float = 0.1

## Rest height for sheets already laid out in device pixels.
func pulse_touch_height() -> float:
	return ceilf(UiScale.min_touch() / PRESS_SCALE)

func press_pulse(control: Control) -> void:
	if not is_instance_valid(control):
		return
	if bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		return
	control.pivot_offset = control.size / 2.0
	control.scale = Vector2(PRESS_SCALE, PRESS_SCALE)
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_property(control, "scale", Vector2.ONE, PRESS_SEC).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func error() -> void:
	_play("ui_error", 260.0, 0.12)

func save() -> void:
	_play_stream(SAVE_SUCCESS, &"UI", -8.0)

func save_failed() -> void:
	_play("interact/save_fail", 300.0, 0.12)

func back() -> void:
	if _admit_gesture(&"click"):
		_play("ui_back", 420.0, 0.06)

func achievement() -> void:
	if EndingsManager.has_ending_score():
		return
	if ResourceLoader.exists(_UI_DIR + "ui_achievement_sting.ogg"):
		play_ui("achievement_sting")
		return
	_play("ui_achievement", 1400.0, 0.15)

func pickup() -> void:
	_play("interact/loot_pickup_generic", 1200.0, 0.09)

func _play(file: String, fallback_freq: float, fallback_dur: float) -> void:
	if not _can_play():
		return
	var path := _DIR + file + ".ogg"
	if ResourceLoader.exists(path):
		_play_stream(load(path) as AudioStream, &"UI", -4.0)
	else:
		_beep(fallback_freq, fallback_dur)

# Keep the legacy entry point for callers with missing optional UI sounds.
func _beep(_freq: float, _dur: float) -> void:
	if _admit_gesture(&"click"):
		play_craft("sfx_ui_confirm_click.ogg", &"UI", -6.0)

func _play_stream(stream: AudioStream, bus: StringName, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if stream == null or not is_inside_tree() or not _can_play():
		return
	var p := AudioStreamPlayer.new()
	p.bus = bus
	p.set_meta(&"tls_ephemeral", true)
	if not AudioManager.admit_clip(stream, p):
		p.free()
		return
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.stream = stream
	add_child(p)
	p.finished.connect(p.queue_free, CONNECT_ONE_SHOT)
	p.play()
	if not p.playing:
		p.queue_free()

func _can_play() -> bool:
	var music := get_node_or_null("/root/MusicManager")
	return music != null and bool(music.get("_audio_unlocked")) and AudioManager.has_voice_room()

func _exit_tree() -> void:
	_last_gesture_ms.clear()
	for voice in get_children():
		if voice is AudioStreamPlayer:
			voice.stop()
			voice.stream = null
