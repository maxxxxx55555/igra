class_name MusicDirector
extends Node

## Адаптивная музыка: два плеера с кроссфейдом плюс слой напряжения.
## Настроения: MENU -> AMBIENT -> TENSION -> BATTLE -> BOSS -> VICTORY,
## выбираются по дистанции до ближайшего врага и по событиям боя.
##
## Поверх настроений работают 5 слоёв из GDD §25.2 (Ambient_Dark/Ambient_Lit/
## Threat_Low/Threat_High/Action_Sting): они лежали в assets/audio/music
## готовыми .ogg, но в коде не было ни одной ссылки на них — их громкость
## теперь ведётся от стадии электросети и близости монстров.

#region Signals
signal track_changed(state: int)
signal audio_unlocked  ## first real input; AudioManager starts its wind/rain beds on it (X17)
#endregion

#region Enums
enum Mood { MENU, AMBIENT, TENSION, BATTLE, BOSS, VICTORY }
#endregion

#region Constants
const TRACKS: Dictionary = {
	Mood.MENU: "res://assets/audio/music/scott_buckley_hymn.ogg",
	Mood.AMBIENT: "res://assets/audio/ambience/districts/suburbs_dark.ogg",  # until a district is entered
	Mood.TENSION: "res://assets/audio/music/music_tension.ogg",
	Mood.BATTLE: "res://assets/audio/music/music_battle.ogg",
	Mood.BOSS: "res://assets/audio/music/music_boss_dark_p1.ogg",
	Mood.VICTORY: "res://assets/audio/music/music_victory.ogg",
}
## The boss theme by phase of the Architect (P1, P2, P3: GDD 6.2); a phase whose file is missing keeps TRACKS[Mood.BOSS].
const BOSS_PHASES: Array[String] = [
	"res://assets/audio/music/music_boss_dark_p1.ogg",
	"res://assets/audio/music/music_boss_dark_p2.ogg",
	"res://assets/audio/music/music_boss_dark_p3.ogg",
]
## BUGS_FOR_CLAUDE #3: music_combat.ogg had zero consumers. Rather than
## delete a complete, normalized track (GDD gives no combat-layer canon
## either way), wire it as a second BATTLE variant picked at random each
## fresh transition into combat, so encounters don't always hear the same cue.
const BATTLE_VARIANTS: Array[String] = [
	"res://assets/audio/music/music_battle.ogg",
	"res://assets/audio/music/music_combat.ogg",
]

## RESCUE WAVE P2.2 + 2026-09-12 audio pass: ox alpha's + arena's per-
## district ambience beds (docs/PRODUCTION_BIBLE.md audio canon) —
## dedicated 36s loops per district, replacing the generic tracks above
## as the Mood.AMBIENT track. Every district has a dark bed here and a lit
## bed in AMBIENCE_LIT_BY_DISTRICT below.
const AMBIENCE_DARK_BY_DISTRICT: Dictionary = {
	&"suburbs": "res://assets/audio/ambience/districts/suburbs_dark.ogg",
	&"residential": "res://assets/audio/ambience/districts/residential_dark.ogg",
	&"park": "res://assets/audio/ambience/districts/park_dark.ogg",
	&"school": "res://assets/audio/ambience/districts/school_dark.ogg",
	&"hospital": "res://assets/audio/ambience/districts/hospital_dark.ogg",
	&"gas_station": "res://assets/audio/ambience/districts/gas_station_dark.ogg",
	&"police": "res://assets/audio/ambience/districts/police_dark.ogg",
	&"warehouses": "res://assets/audio/ambience/districts/warehouses_dark.ogg",
	&"industrial": "res://assets/audio/ambience/districts/industrial_dark.ogg",
	&"substation": "res://assets/audio/ambience/districts/substation_dark.ogg",
	&"power_station": "res://assets/audio/ambience/districts/power_station_dark.ogg",
}
## Each restored district has its own bed. Moonlight also visits the suburbs.
const AMBIENCE_LIT_BY_DISTRICT: Dictionary = {
	&"suburbs": "res://assets/audio/music/suburbs.ogg",
	&"residential": "res://assets/audio/ambience/districts/residential_lit.ogg",
	&"park": "res://assets/audio/ambience/districts/park_lit.ogg",
	&"school": "res://assets/audio/music/school.ogg",
	&"hospital": "res://assets/audio/music/hospital.ogg",
	&"gas_station": "res://assets/audio/music/gas_station.ogg",
	&"police": "res://assets/audio/music/scott_buckley_moonlight.ogg",
	&"warehouses": "res://assets/audio/music/warehouses.ogg",
	&"industrial": "res://assets/audio/ambience/districts/industrial_lit.ogg",
	&"substation": "res://assets/audio/music/substation.ogg",
	&"power_station": "res://assets/audio/music/power_station.ogg",
}

## Слои GDD §25.2. Ambient_Dark/Lit ведутся стадией электросети,
## Threat_Low/High/Action — близостью монстров и боевым состоянием.
## THEME UNIFICATION P1: раньше указывали на generic-петли из
## assets/audio/ambience/ (заглушки); реальные кинематографичные слои
## лежат в assets/audio/music/layer_*.ogg (120s dark/lit, 60s threat,
## 60.1s action, все на постоянном темпе под бесшовный кроссфейд —
## см. docs/REPORT_ASSETS.md "T1 — Music layer loops").
const LAYERS: Dictionary = {
	"ambient_dark": "res://assets/audio/music/layer_dark.ogg",
	"ambient_lit": "res://assets/audio/music/layer_lit.ogg",
	"threat_low": "res://assets/audio/music/layer_threat_low.ogg",
	"threat_high": "res://assets/audio/music/layer_threat_high.ogg",
	"action": "res://assets/audio/music/layer_action.ogg",
	"rain": "res://assets/audio/ambience/weather/rain_loop.ogg",
	"wind": "res://assets/audio/ambience/weather/wind_loop.ogg",
}
## Разовый акцент при обнаружении (play_sting()) — отдельный ассет и
## механика от постоянного слоя "action" выше, не путать.
const STING_PATH: String = "res://assets/audio/ambience/action_sting_loop.ogg"
## 2026-09-12 audio pass: one-shot wow-moment cues (docs/CERT_AUDIO.md §2),
## same 3 moments WowDirector's _PRESETS punches the camera/flash for —
## first streetlight, full-grid cascade, victory ending. Reused signals,
## no new trigger plumbing.
const WOW_CUE_BY_KIND: Dictionary = {
	"first_light": preload("res://assets/audio/music/cue_first_light.ogg"),
	"cascade": preload("res://assets/audio/music/cue_grid_cascade.ogg"),
	"ending": preload("res://assets/audio/music/cue_victory.ogg"),
	"death": preload("res://assets/audio/craft/sfx_death_cue.ogg"),
}
## MUS6 (rc16 closeout) requires the meaningful stems to sit above -13 dB
## at the calm/tense/combat levels; the overall target is met at the Music
## bus fader (default_bus_layout.tres), not by burying the individual stems.
const LAYER_DB: float = -12.0
const FADE_TIME: float = 2.0          ## Длительность кроссфейда, с (GDD.md:359-362, A02)
const DARK_REST_RETURN_FADE: float = 3.6  ## Gentle swell waking from a quiet rest in dark districts
const DARK_TAPE_DRIFT: float = 0.004  ## Subtle analog reel-to-reel pitch drift (< 7 cents), synced bed+stem
## Wave 3: the Music bus sat at -9.5 dB in the windowed gate; the owner's
## reference wants the bed under the mix, so the working level drops 5 dB and
## the new nocturnal lantern loop rides under it.
const FULL_DB: float = -13.0          ## Рабочая громкость трека
## Wave 4: the district bed is mastered much quieter than the hunt/battle
## cues, so a single bus fader could not keep both in the owner's -18..-14 dB
## corridor. Per-mood trim at the player, before the bus compressor; stems
## keep their own LAYER_DB, so MUS6 is untouched.
const MOOD_DB_TRIM: Dictionary = {
	Mood.MENU: 6.0,
	Mood.AMBIENT: 6.0,
	Mood.TENSION: 2.0,
	Mood.BATTLE: 3.0,
	Mood.BOSS: 3.0,
	Mood.VICTORY: 0.0,
}
const MUTE_DB: float = -60.0
## The felt-piano night bed of the owner's reference, under the menu theme.
const NOCTURNAL_PATH: String = "res://assets/audio/menu_canon/mus_nocturnal_lantern_loop.ogg"
const NOCTURNAL_DB: float = -22.0
## How hunted the player is, 0 to 1: it rises 0 to 1 in under a second when a monster closes in or notices the player and falls back in four, and the stems of the three states (calm, tense, combat) follow it.
const THREAT_RISE: float = 1.2
const THREAT_FALL: float = 0.25
## A district bed plays whole loops for about this long (two of a 23 s bed, one of a minute of theme) and then turns over: the next of its variants (`<name>_b.ogg`, `<name>_c.ogg` beside it, docs/MUSIC_RECIPE.md), else the same file from another point.
const BED_SEC: float = 46.0
## Then the score rests: the bed leaves first, its stem a little later, and only the weather, the hum and the district's own
## sounds are left. Without the rest the ear learns a short loop inside two minutes.
const REST_FADE: float = 5.0
const STEM_BREATH: float = 8.0
const REST_MIN: float = 14.0
const REST_MAX: float = 26.0
## A dark bed comes back in another key, and its stem moves with it so the two stay in tune. The lit themes are melodies and keep theirs.
const DARK_KEYS: Array[float] = [1.0, 0.8909, 0.9439]
## The combat stem joins the Architect's theme from his second phase.
const BOSS_ACTION: Array[float] = [0.0, 0.45, 0.75]
const EVAL_INTERVAL: float = 0.25      ## Как часто пересчитываем настроение, с
const TENSION_RANGE: float = 22.0     ## Дистанция появления напряжения, м
const BATTLE_RANGE: float = 9.0       ## Дистанция перехода в бой, м
const CALM_DELAY: float = 6.0         ## Задержка возврата в спокойствие, с
#endregion

#region Public Variables
var mood: Mood = Mood.MENU
#endregion

#region Private Variables
var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _active: AudioStreamPlayer
var _fade: Tween
var _eval_timer: float = 0.0
var _combat_hold: float = 0.0
var _boss_active: bool = false
var _boss_phase: int = 1
var _cache: Dictionary = {}
# One loader handle per path, tagged with the latest interested playback generation.
var _pending_preloads: Dictionary = {}
var _generation: int = 0
var _wanted_path: String = ""
var _wanted_instant := false
var _awaits_voice := false  ## the last bed was refused at the voice cap
var _shutting_down := false
var _preload_keep: Array[String] = []
var _ambient_path: String = TRACKS[Mood.AMBIENT]
var _current_district: StringName = &""
var _layers: Dictionary = {}          ## имя слоя -> AudioStreamPlayer
var _layer_target: Dictionary = {}    ## имя слоя -> целевая громкость 0..1
var _sting: AudioStreamPlayer = null
var _wow_cue: AudioStreamPlayer = null
var _cue_tail: AudioStreamPlayer
var _cue_release: Tween
var _death_mix := false
var _nocturnal: AudioStreamPlayer = null
var _first_light_cue_done: bool = false
## BUGS_FOR_CLAUDE #5: the mastered weather beds under LAYERS["rain"/"wind"]
## had no hook anywhere — audio_manager.gd's rain/wind players are a separate,
## always-on procedural/one-shot layer, not these. Weather.RAIN/STORM raise
## "rain", Weather.WIND raises "wind" (STORM implies heavy rain, not gusts,
## per weather_system.gd's own RAIN_STRENGTH table).
var _weather_id: int = 0
var _threat: float = 0.0
## The turn of the district bed (0 on entering a district, one more at every restart of it) and the seed of the run that sets which variant and where it starts.
var _bed_turn: int = 0
var _active_dark_pitch: float = 1.0
var _run_seed: int = 0
var _bed_timer: Timer = null
var _resting: bool = false
var _last_dark_key_idx: int = -1
var _last_fade_from_mood: Mood = Mood.MENU
var _last_woke_from_rest: bool = false
var _breath: float = 1.0
var _stem_turn: int = 0
## FINAL PERFECTION P0: раньше _ready() автозагрузки включал музыку и все
## 4 слоя сразу при старте процесса — до показа меню, до любого ввода
## (слышимый "гул" на загрузке). Теперь ни один плеер не .play() до первого
## реального ввода игрока; см. _input()/_unlock_audio().
var _audio_unlocked: bool = false
var _light_mix := 0.0
var _district_stage := 0
var _swell := 0.0
var _proximity := 0.0
var _sample_in := 0.0
var _backgrounded := false
var _bg_paused_players: Array[AudioStreamPlayer] = []
#endregion

#region Virtual Methods
# Keep ownership while frozen. A paused Tween reports is_running() == false,
# and play() can restart a completed tween before the tree disposes of it.
func _new_fade(cue: bool = false) -> Tween:
	var tw := create_tween().set_ignore_time_scale(true)
	if _backgrounded:
		tw.set_speed_scale(0.0)
	tw.finished.connect(_fade_finished.bind(tw.get_instance_id(), cue), CONNECT_ONE_SHOT)
	return tw

func _fade_finished(id: int, cue: bool) -> void:
	# The short deck trim can hand off to a new crossfade in its last callback.
	var current := _cue_release if cue else _fade
	if is_instance_valid(current) and current.get_instance_id() == id:
		if cue:
			_cue_release = null
		else:
			_fade = null

func _on_suspension_changed(suspended: bool) -> void:
	if _backgrounded == suspended:
		return
	_backgrounded = suspended
	for tw: Tween in [_fade, _cue_release]:
		if is_instance_valid(tw) and tw.is_running():
			tw.set_speed_scale(0.0 if suspended else 1.0)
	if suspended:
		if is_instance_valid(_bed_timer):
			_bed_timer.paused = true
		var candidates: Array = [_a, _b, _sting, _wow_cue, _cue_tail, _nocturnal]
		for p: Variant in _layers.values():
			candidates.append(p)
		for item: Variant in candidates:
			var asp := item as AudioStreamPlayer
			if asp != null and is_instance_valid(asp) and asp.playing and not asp.stream_paused:
				asp.stream_paused = true
				_bg_paused_players.append(asp)
	else:
		if is_instance_valid(_bed_timer):
			_bed_timer.paused = false
		for asp: AudioStreamPlayer in _bg_paused_players:
			if is_instance_valid(asp):
				asp.stream_paused = false
		_bg_paused_players.clear()
		if _audio_unlocked and not _shutting_down and not _death_mix and is_instance_valid(_active) and not _active.playing:
			set_mood(mood, false, true)

func _ready() -> void:
	AudioManager.suspension_changed.connect(_on_suspension_changed)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_a = _make_player("MusicA")
	_b = _make_player("MusicB")
	_active = _a
	_build_layers()
	_build_nocturnal()
	_bed_timer = Timer.new()
	_bed_timer.one_shot = true
	_bed_timer.timeout.connect(_on_bed_done)
	add_child(_bed_timer)
	EventBus.game_started.connect(_on_game_started)
	EventBus.game_won.connect(_on_game_won)
	EventBus.boss_defeated.connect(_on_boss_defeated)
	EventBus.boss_phase_changed.connect(_on_boss_phase_changed)
	EventBus.player_detected.connect(func(id: StringName) -> void:
		_mark_combat(id not in [&"tvar", &"boss"]))
	EventBus.enemy_attack.connect(func(_d: int) -> void: _mark_combat(false))
	EventBus.district_entered.connect(_on_district_entered)
	EventBus.district_stage_changed.connect(_on_district_stage_changed)
	EventBus.weather_changed.connect(func(w: int, _n: String, _fog: float, _rain: float) -> void: _weather_id = w)
	EventBus.streetlight_activated.connect(func(_id: String) -> void: _play_wow_cue_first_light())
	EventBus.game_over.connect(_on_game_over)
	EventBus.district_restored.connect(_on_district_restored_wow)
	mood = Mood.MENU

## Ловит буквально первый ввод игрока (клавиша/клик/тач/геймпад) — а не
## InputService.player_acted, который отслеживает только игровые unhandled-
## события и не сработает на клик по кнопке меню (Control сам принимает
## событие раньше _unhandled_input). Так меню получает музыку сразу по
## первому клику, а не только после старта реального забега.
func _input(event: InputEvent) -> void:
	if _backgrounded or _audio_unlocked or not event.is_pressed():
		return
	_unlock_audio()

func _unlock_audio() -> void:
	if _audio_unlocked:
		return
	_audio_unlocked = true
	set_process_input(false)
	audio_unlocked.emit()
	_tick_layers(0.0)
	set_mood(mood, false, true)

func _mark_combat(detected: bool) -> void:
	if _death_mix or mood == Mood.VICTORY or not GameManager.is_playing():
		return
	if detected and _combat_hold <= 0.0 and not _boss_active:
		play_sting()
	_combat_hold = CALM_DELAY
	_eval_timer = 0.0

func _reset_tension() -> void:
	_threat = 0.0
	_proximity = 0.0
	_sample_in = 0.0
	_swell = 0.0
	if is_instance_valid(_sting):
		_sting.stop()

func _on_game_started() -> void:
	_reset_tension()
	_combat_hold = 0.0
	_leave_boss()
	_run_seed = randi()
	_bed_turn = 0
	_resting = false
	_breath = 1.0
	if not _death_mix:
		_clear_cues()
	set_mood(Mood.AMBIENT)
	_first_light_cue_done = false

# A terminal event without a resolved score still gets one fallback, never a
# second theme. GameManager resolves the ending before broadcasting victory.
func _on_game_won() -> void:
	if not EndingsManager.has_ending_score() and not GameManager.is_dead():
		fade_for_ending(false)
		_play_wow_cue("ending")

func _on_game_over() -> void:
	if not EndingsManager.has_ending_score() and not GameManager.is_win():
		fade_for_ending(true)
		_play_wow_cue("death")

func fade_for_ending(is_death: bool) -> void:
	_generation += 1
	_wanted_path = ""
	_reset_tension()
	_combat_hold = 0.0
	_leave_boss()
	_clear_cues()
	_death_mix = is_death
	if not is_death:
		mood = Mood.VICTORY
	_bed_timer.stop()
	if is_instance_valid(_fade):
		_fade.kill()
	_fade = _new_fade().set_parallel(true)
	for deck: AudioStreamPlayer in [_a, _b]:
		_fade.tween_property(deck, "volume_linear", 0.0, FADE_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_fade.tween_callback(_retire.bind(deck)).set_delay(FADE_TIME)

func _release_death_cue() -> void:
	_death_mix = false
	# A quick revive can arrive before either deck has stopped.
	if _wow_cue.playing:
		if is_instance_valid(_cue_release) and _cue_release.is_running():
			_cue_release.kill()
		_cue_release = _new_fade(true).set_parallel(true)
		for voice: AudioStreamPlayer in [_wow_cue, _cue_tail]:
			if voice.playing:
				_cue_release.tween_property(voice, "volume_linear", 0.0, FADE_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
				_cue_release.tween_callback(_retire.bind(voice)).set_delay(FADE_TIME)

func is_in_combat() -> bool:
	return _combat_hold > 0.0

func _track_db(m: Mood) -> float:
	return FULL_DB + float(MOOD_DB_TRIM.get(m, 0.0))

func _process(delta: float) -> void:
	if _backgrounded:
		return
	# Hold and evaluation clocks use elapsed time even when rendering stalls.
	delta = maxf(delta, 0.0)
	_collect_preloads()
	_combat_hold = maxf(0.0, _combat_hold - delta)
	_tick_layers(minf(delta, 0.05))
	if _death_mix and GameManager.is_playing():
		_eval_timer = 0.0
	_eval_timer -= delta
	if _eval_timer > 0.0:
		return
	_eval_timer = EVAL_INTERVAL
	_evaluate()

func prepare_audio_shutdown() -> void:
	_shutting_down = true
	_generation += 1
	_wanted_path = ""
	process_mode = Node.PROCESS_MODE_DISABLED
	_clear_cues()
	if is_instance_valid(_fade) and _fade.is_running():
		_fade.kill()
	_fade = null
	if is_instance_valid(_bed_timer):
		_bed_timer.stop()
	for child: Node in get_children():
		if child is AudioStreamPlayer:
			child.stop()
			child.stream = null
	_collect_preloads(true)

func _exit_tree() -> void:
	prepare_audio_shutdown()
	_bg_paused_players.clear()
	_cache.clear()
	_layers.clear()
	_preload_keep.clear()
#endregion

#region Public Methods
## Переключить настроение. instant=true — без кроссфейда (старт игры).
## force=true — перезапустить даже то же настроение (смена района).
func set_mood(new_mood: Mood, instant: bool = false, force: bool = false) -> void:
	if GameManager.is_win() and EndingsManager.get_ending() != &"":
		return
	if _death_mix:
		if GameManager.is_dead():
			return
		_release_death_cue()
		force = true
	if _shutting_down or (new_mood == mood and (_active.playing or not _wanted_path.is_empty()) and not force):
		return
	if new_mood == Mood.AMBIENT and mood != Mood.AMBIENT:
		_bed_turn += 1  # the bed comes back after a fight or a boss: a turn further, so it does not start where it started before
	_last_fade_from_mood = mood
	_last_woke_from_rest = _resting and new_mood == Mood.AMBIENT
	mood = new_mood
	_awaits_voice = false
	if not _audio_unlocked:
		return
	_generation += 1
	_wanted_path = _path_for_mood(new_mood)
	_wanted_instant = instant
	if _wanted_path.is_empty() or not ResourceLoader.exists(_wanted_path):
		_wanted_path = ""
		return
	if _pending_preloads.has(_wanted_path) or (Engine.is_in_physics_frame() and not _cache.has(_wanted_path)):
		if not _request_track(_wanted_path, _generation):
			_wanted_path = ""
		return
	var stream := _cache.get(_wanted_path) as AudioStream
	if stream == null:
		stream = load(_wanted_path) as AudioStream
		if stream != null:
			_cache[_wanted_path] = stream
	_wanted_path = ""
	if stream != null:
		_play_track(stream, new_mood, instant)

func _play_track(stream: AudioStream, new_mood: Mood, instant: bool) -> void:
	_resting = false
	if new_mood != Mood.VICTORY:
		_force_loop(stream)
	if is_instance_valid(_fade) and _fade.is_running():
		_fade.kill()
	_fade = null
	var next: AudioStreamPlayer = _b if _active == _a else _a
	# A rotating ambient bed needs the other deck even for a new offset in the same file.
	if new_mood != Mood.AMBIENT and _active.playing and _active.stream == stream:
		next = _active
	elif not (next.playing and next.stream == stream) and _active.playing and next.playing:
		# On a third request keep the louder voice alive; release only the
		# quieter one before assigning the new stream to the same deck.
		if _active.volume_db < next.volume_db:
			next = _active
	var prev: AudioStreamPlayer = _b if next == _a else _a
	if instant:
		_retire(prev)
		if not _start_bed(next, stream, new_mood):
			return
		next.volume_db = _track_db(new_mood)
		_commit_bed_started(next, stream, new_mood)
	elif next.playing and next.stream != stream and next.volume_db > MUTE_DB:
		_fade = _new_fade()
		_fade.tween_property(next, "volume_linear", 0.0, 0.09).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_fade.tween_callback(_crossfade.bind(prev, next, stream, new_mood))
	else:
		_crossfade(prev, next, stream, new_mood)

func _commit_bed_started(deck: AudioStreamPlayer, stream: AudioStream, new_mood: Mood) -> void:
	_active = deck
	if new_mood in [Mood.AMBIENT, Mood.TENSION, Mood.BATTLE]:
		var scale_div := _active_dark_pitch if (new_mood == Mood.AMBIENT and AMBIENCE_DARK_BY_DISTRICT.values().has(_ambient_path)) else 1.0
		var base_span := bed_time(stream.get_length())
		if new_mood == Mood.AMBIENT and AMBIENCE_DARK_BY_DISTRICT.values().has(_ambient_path):
			# Organic phrase-length breathing (±14%) per turn so dark districts never feel metronomic.
			var breath_u := float(bed_slot(_bed_turn + 3, 1, _run_seed + hash(_ambient_path))["offset"])
			base_span *= lerpf(0.88, 1.12, breath_u)
		_bed_timer.start(base_span / maxf(scale_div, 0.5))
	else:
		_bed_timer.stop()
	track_changed.emit(int(new_mood))

func _retire(deck: AudioStreamPlayer) -> void:
	deck.stop()
	deck.stream = null
	deck.volume_db = MUTE_DB

func _start_bed(deck: AudioStreamPlayer, stream: AudioStream, kind: Mood) -> bool:
	if deck.playing and deck.stream == stream:
		if kind == Mood.AMBIENT:
			_sync_dark_stem_pitch(deck.pitch_scale)
		return true
	deck.stop()
	# AUD-P1-07: Hard centralized voice-cap admission — never play a 25th voice.
	if is_instance_valid(AudioManager) and not AudioManager.ensure_voice_slot():
		_awaits_voice = true
		return false
	deck.stream = stream
	deck.volume_db = MUTE_DB
	var target_pitch := _bed_key() if kind == Mood.AMBIENT else 1.0
	deck.pitch_scale = target_pitch
	if kind == Mood.AMBIENT:
		_sync_dark_stem_pitch(target_pitch)
	var entry_window := stream.get_length() if kind == Mood.TENSION else 0.5
	var offset := _bed_start(stream) if kind == Mood.AMBIENT else randf_range(0.0, entry_window)
	deck.play(0.0 if kind == Mood.VICTORY else offset)
	if _backgrounded:
		deck.stream_paused = true
		if not _bg_paused_players.has(deck):
			_bg_paused_players.append(deck)
	return true

func _sync_dark_stem_pitch(pitch: float) -> void:
	_active_dark_pitch = pitch if AMBIENCE_DARK_BY_DISTRICT.values().has(_ambient_path) else 1.0
	var dark_stem := _layers.get("ambient_dark") as AudioStreamPlayer
	if is_instance_valid(dark_stem) and absf(dark_stem.pitch_scale - _active_dark_pitch) > 0.0001:
		dark_stem.pitch_scale = _active_dark_pitch

func _transition_fade_time(kind: Mood) -> float:
	if kind == Mood.AMBIENT and _last_woke_from_rest and AMBIENCE_DARK_BY_DISTRICT.values().has(_ambient_path):
		return DARK_REST_RETURN_FADE
	return FADE_TIME

func _crossfade(prev: AudioStreamPlayer, next: AudioStreamPlayer, stream: AudioStream, kind: Mood) -> void:
	if not _start_bed(next, stream, kind):
		return
	_commit_bed_started(next, stream, kind)
	var fade_dur := _transition_fade_time(kind)
	_fade = _new_fade()
	_fade.tween_method(_mix_beds.bind(prev, next, prev.volume_linear, next.volume_linear,
		db_to_linear(_track_db(kind))), 0.0, 1.0, fade_dur)
	_fade.tween_callback(_retire.bind(prev))

# Orthogonal gain curves preserve power, also when reversing midway:
# start from the decks' actual gains rather than restarting from silence.
func _mix_beds(t: float, prev: AudioStreamPlayer, next: AudioStreamPlayer,
		out_gain: float, in_gain: float, target_gain: float) -> void:
	var theta := smoothstep(0.0, 1.0, t) * PI * 0.5
	var c := cos(theta)
	prev.volume_linear = maxf(0.0001, out_gain * c)
	next.volume_linear = Vector2(in_gain * c, target_gain * sin(theta)).length()

## Включить босс-тему и удерживать её.
func enter_boss() -> void:
	_boss_active = true
	_boss_phase = 1
	set_mood(Mood.BOSS)

#endregion

#region Private Methods
func _make_player(p_name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = p_name
	p.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
	p.volume_db = MUTE_DB
	add_child(p)
	return p

## Зацикливание фоновой музыки. Настройки .import не в репозитории, поэтому
## включаем цикл в коде — иначе на свежем клоне трек проиграет один раз и стихнет.
static func _force_loop(s: AudioStream) -> void:
	if s is AudioStreamWAV:
		(s as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	elif s is AudioStreamOggVorbis or s is AudioStreamMP3:
		s.set("loop", true)

func _path_for_mood(m: Mood) -> String:
	var path: String = _bed_variant(_ambient_path, _bed_turn) if m == Mood.AMBIENT else TRACKS.get(m, "")
	if m == Mood.BOSS and ResourceLoader.exists(BOSS_PHASES[_boss_phase - 1]):
		path = BOSS_PHASES[_boss_phase - 1]
	if m == Mood.BATTLE:
		path = BATTLE_VARIANTS[randi() % BATTLE_VARIANTS.size()]
		if _active.playing and _active.stream != null and _active.stream.resource_path == path:
			path = BATTLE_VARIANTS[(BATTLE_VARIANTS.find(path) + 1) % BATTLE_VARIANTS.size()]
	return path

func _request_track(path: String, generation: int) -> bool:
	if _pending_preloads.has(path):
		if generation > 0:
			_pending_preloads[path] = generation
		return true
	if ResourceLoader.load_threaded_request(path, "AudioStream") != OK:
		return false
	_pending_preloads[path] = generation
	return true

## Смена района: подменяем эмбиент-слой и перезапускаем, если он играет.
func _on_district_entered(district_id: StringName) -> void:
	_leave_boss()
	_current_district = district_id
	_district_stage = PowerGrid.get_stage(district_id)
	_swell = 0.0
	_proximity = 0.0
	_sample_in = 0.0
	_eval_timer = 0.0
	_refresh_district_ambience()
	_preload_around(district_id)

## A4: the beds of the districts next to this one are asked of the loader thread, then collected into the cache without blocking.
## A synchronous load() does not consume a threaded request's handle. Every completed request and every request at exit must be collected.
## The bed of every district farther away leaves _cache. A player that still holds a stream keeps
## it alive: only this cache lets go. The order of the dark table is the order of DistrictSceneFactory.DISTRICTS (the AUD5 check holds
## them together); naming that class here would make this autoload depend on the world code, which moves the order scripts compile in.
func _preload_around(district_id: StringName) -> void:
	var ids: Array = AMBIENCE_DARK_BY_DISTRICT.keys()
	var at: int = ids.find(district_id)
	if at < 0:
		return
	var keep: Array[String] = [_ambience_path_for(district_id)]
	var lit: String = AMBIENCE_LIT_BY_DISTRICT.get(district_id, "")
	if lit != keep[0]:
		keep.append(lit)
	for idx in [at - 1, at + 1]:
		if idx >= 0 and idx < ids.size():
			keep.append(_ambience_path_for(ids[idx]))
	_preload_keep = keep
	# Warm the restoration bed and neighbours without competing for the active bed.
	for path in keep:
		if path != "" and path != keep[0] and not _cache.has(path) and ResourceLoader.exists(path):
			_request_track(path, 0)
	for table in [AMBIENCE_DARK_BY_DISTRICT, AMBIENCE_LIT_BY_DISTRICT]:
		for path in table.values():
			if not keep.has(path) and path != _ambient_path:
				_cache.erase(path)

func _collect_preloads(drain: bool = false) -> void:
	if _pending_preloads.is_empty():
		return
	if Engine.is_in_physics_frame():
		# A quit requested by a physics callback still gives us idle frames.
		# Never join the loader inside an overlap, even during shutdown.
		if drain and is_inside_tree():
			var idle := get_tree().process_frame
			var finish := _collect_preloads.bind(true)
			if not idle.is_connected(finish):
				idle.connect(finish, CONNECT_ONE_SHOT)
		return
	# Only the idle loop consumes handles during play. Shutdown has no next
	# idle frame; let outstanding workers finish before the audio server exits.
	for path: String in _pending_preloads.keys():
		if not _pending_preloads.has(path):
			continue
		var status := ResourceLoader.load_threaded_get_status(path)
		while drain and status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			OS.delay_usec(500)
			status = ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		var generation: int = _pending_preloads[path]
		_pending_preloads.erase(path)
		var wanted := generation == _generation and path == _wanted_path and not _shutting_down
		if wanted:
			_wanted_path = ""
		if status != ResourceLoader.THREAD_LOAD_LOADED:
			continue
		var stream := ResourceLoader.load_threaded_get(path) as AudioStream
		if stream == null or _shutting_down:
			continue
		if wanted or _preload_keep.has(path):
			_cache[path] = stream
		if wanted:
			_play_track(stream, mood, _wanted_instant)

## Восстановление питания района, в котором сейчас находится игрок,
## должно быть слышно, а не только видно (GDD §11.1 — свет и звук вместе).
func _on_district_stage_changed(district_id: StringName, stage: int) -> void:
	if district_id == _current_district:
		if stage > _district_stage and stage >= DistrictData.Stage.STREETS:
			_swell = 0.65 if stage == DistrictData.Stage.FULL else 0.35
		_district_stage = stage
		_refresh_district_ambience()

func _ambience_path_for(district_id: StringName) -> String:
	var lit: String = AMBIENCE_LIT_BY_DISTRICT.get(district_id, "")
	if lit != "" and PowerGrid.get_stage(district_id) >= DistrictData.Stage.STREETS:
		return lit
	var dark: String = AMBIENCE_DARK_BY_DISTRICT.get(district_id, "")
	if dark != "":
		return dark
	return ""

func _refresh_district_ambience() -> void:
	var path: String = _ambience_path_for(_current_district)
	if path == "" or path == _ambient_path:
		return
	_ambient_path = path
	_bed_turn = 0
	_last_dark_key_idx = -1
	if mood == Mood.AMBIENT:
		set_mood(Mood.AMBIENT, false, true)

## Let proximity cues carry a long standoff between phrases. Combat still rotates without a rest.
func _on_bed_done() -> void:
	if mood == Mood.BATTLE:
		if _wanted_path.is_empty():  # else the next battle track is on its way from the disk
			set_mood(Mood.BATTLE, false, true)
	elif mood in [Mood.AMBIENT, Mood.TENSION] and not _resting:
		_resting = true
		if is_instance_valid(_fade):
			_fade.kill()
		_fade = _new_fade()
		_fade.tween_property(_active, "volume_linear", 0.0, REST_FADE).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_fade.tween_callback(_retire.bind(_active))
		# At least REST_MIN of quiet is left after the slower stem has faded, too. A track still on its way from the disk ends the rest.
		_bed_timer.start(randf_range(STEM_BREATH + REST_MIN, REST_FADE + REST_MAX))
	elif mood == Mood.TENSION:
		set_mood(Mood.TENSION, false, true)
	else:
		_turn_over_bed()

func _bed_key() -> float:
	if not AMBIENCE_DARK_BY_DISTRICT.values().has(_ambient_path):
		_last_dark_key_idx = -1
		return 1.0
	var count := DARK_KEYS.size()
	var seed_mix := absi(_run_seed + hash(_ambient_path))
	var idx := (_bed_turn + seed_mix) % count
	# Avoid repeating the same harmonic key on consecutive dark turns.
	if idx == _last_dark_key_idx and count > 1:
		idx = (idx + 1 + (seed_mix % (count - 1))) % count
	_last_dark_key_idx = idx
	# Subtle analog reel-to-reel tape drift (< 7 cents), always mirrored onto ambient_dark stem.
	var drift_u := float(bed_slot(_bed_turn, 1, seed_mix * 31 + 17)["offset"]) * 2.0 - 1.0
	return DARK_KEYS[idx] * (1.0 + drift_u * DARK_TAPE_DRIFT)

## How long a bed of this length plays before it rests: whole loops, as near to BED_SEC as they come, at least one.
static func bed_time(length: float) -> float:
	var loop: float = maxf(length, 1.0)
	return loop * maxi(1, roundi(BED_SEC / loop))

## The bed has played its loops: the next turn of it.
func _turn_over_bed() -> void:
	if mood != Mood.AMBIENT:
		return
	_bed_turn += 1
	set_mood(Mood.AMBIENT, false, true)

## The bed of a district for its n-th turn: the next of the variants that sit beside it (`<name>_b.ogg`, `<name>_c.ogg`), else the file itself.
func _bed_variant(base: String, turn: int) -> String:
	# Alternate the licensed theme with local arrangements on these two
	# routes. The first return from the menu advances to turn one.
	if turn % 2 == 1:
		if base == AMBIENCE_LIT_BY_DISTRICT[&"suburbs"]:
			return AMBIENCE_LIT_BY_DISTRICT[&"police"]
		if base == AMBIENCE_LIT_BY_DISTRICT[&"police"]:
			return "res://assets/audio/music/police.ogg"
	var variants: Array[String] = [base]
	for suffix: String in ["_b", "_c"]:
		var alt: String = base.get_basename() + suffix + "." + base.get_extension()
		if ResourceLoader.exists(alt):
			variants.append(alt)
	return variants[int(bed_slot(turn, variants.size(), _run_seed + hash(base))["variant"])]

## Where in the stream the bed of this turn starts, in seconds.
func _bed_start(stream: AudioStream) -> float:
	return float(bed_slot(_bed_turn, 1, _run_seed + hash(_ambient_path))["offset"]) * maxf(stream.get_length(), 0.1)

## Which variant of a bed a turn plays and where in it (a share of its length) it starts: the variants take turns, and the point moves by the golden ratio of the length at every turn, so no turn
## starts within a third of the length of the turn before it and no two turns of a run start in the same place. `seed_value` is the run's, plus the bed's hash.
static func bed_slot(turn: int, variants: int, seed_value: int) -> Dictionary:
	return {"variant": (turn + absi(seed_value)) % maxi(variants, 1), "offset": fposmod(float(absi(seed_value) % 100) / 100.0 + turn * 0.618034, 1.0)}

## Выбор настроения по обстановке: босс > бой > тревога > спокойствие.
func _evaluate() -> void:
	# The mood was right and the voices were all taken: it is still owed, and comes in with the first free one.
	if _awaits_voice and AudioManager.ensure_voice_slot():
		set_mood(mood, false, true)
	if not GameManager.is_playing():
		if GameManager.is_menu() and (mood != Mood.MENU or _death_mix):
			_reset_tension()
			# The ending cue is longer than the victory theme and belongs to the old run.
			if not _death_mix:
				_clear_cues()
			set_mood(Mood.MENU)
		return
	if mood == Mood.VICTORY:
		return
	if _boss_active:
		if _death_mix or mood != Mood.BOSS:
			set_mood(Mood.BOSS)
		return
	var nearest := _sample_distance()
	var target: Mood = Mood.AMBIENT
	# Hysteresis keeps a circling enemy from reversing the fade every sample.
	var battle_exit := BATTLE_RANGE + (2.0 if mood == Mood.BATTLE else 0.0)
	var tension_exit := TENSION_RANGE + (2.0 if mood == Mood.TENSION else 0.0)
	if nearest <= battle_exit or _combat_hold > 0.0:
		target = Mood.BATTLE
	elif nearest <= tension_exit:
		target = Mood.TENSION
	if _death_mix or target != mood or (not _active.playing and not _resting):
		set_mood(target)

func _sample_distance() -> float:
	_sample_in = 0.1
	var nearest := _nearest_enemy_distance()
	_proximity = clampf((TENSION_RANGE - nearest) / (TENSION_RANGE - BATTLE_RANGE), 0.0, 1.0)
	return nearest

func _nearest_enemy_distance() -> float:
	var player := get_tree().get_first_node_in_group("player")
	if player == null or not is_instance_valid(player) or not (player is Node3D):
		return 1e9
	var p3d := player as Node3D
	var ppos: Vector3 = p3d.global_position
	var space: PhysicsDirectSpaceState3D = p3d.get_world_3d().direct_space_state if p3d.is_inside_tree() and p3d.get_world_3d() != null else null
	var best: float = 1e9
	for e in get_tree().get_nodes_in_group("enemies"):
		if not (e is Node3D) or not is_instance_valid(e):
			continue
		if e.has_method("is_alive") and not e.is_alive():
			continue
		var en := e as Node3D
		var dist := en.global_position.distance_to(ppos)
		if dist >= best or dist > TENSION_RANGE + 4.0:
			continue
		# AUD-P2-05: Only alerted/pursuing mobs or close line-of-sight threats drive battle music.
		var aware := false
		if "ai_state" in en and int(en.get("ai_state")) in BaseMonster.COMBAT_STATES:
			aware = true
		elif space != null and dist <= 12.0:
			var ray := PhysicsRayQueryParameters3D.create(ppos + Vector3.UP * 0.6, en.global_position + Vector3.UP * 0.9, 1)
			var hit := space.intersect_ray(ray)
			aware = hit.is_empty() or hit.collider == en
		if aware:
			best = dist
	return best

func _on_boss_defeated() -> void:
	_eval_timer = 0.0
	_leave_boss()
	_combat_hold = 0.0

## The boss theme is held while the Architect is alive and near: his defeat, a new run (Retry, New Game, Continue) and a change of district end it. The flag used to outlive a death and follow the player into the next run,
## and with the phase themes it carried the theme of the last phase of the old fight.
func _leave_boss() -> void:
	_boss_active = false
	_boss_phase = 1

## The Architect enters its second or third phase: the theme of that phase takes over (a crossfade, like any mood change).
func _on_boss_phase_changed(phase: int) -> void:
	if phase == _boss_phase:
		return
	_boss_phase = clampi(phase, 1, BOSS_PHASES.size())
	if _boss_active:
		# Leave space for the Architect's phase accent, then rebuild the high stem.
		_threat = 0.45 if _boss_phase == 2 else 0.65
		set_mood(Mood.BOSS, false, true)
#endregion

## ── Слои GDD §25.2 ──────────────────────────────────────────────────────────

## The lantern belongs to the menu. Its release follows the music decks.
func _build_nocturnal() -> void:
	if not ResourceLoader.exists(NOCTURNAL_PATH):
		return
	var s := load(NOCTURNAL_PATH) as AudioStream
	if s == null:
		return
	_force_loop(s)
	var pl := AudioStreamPlayer.new()
	pl.name = "MusicNocturnal"
	pl.bus = &"Music"
	pl.stream = s
	pl.volume_db = MUTE_DB
	add_child(pl)
	_nocturnal = pl


func _build_layers() -> void:
	for key in LAYERS:
		var path: String = LAYERS[key]
		if not ResourceLoader.exists(path):
			continue
		var pl := AudioStreamPlayer.new()
		pl.name = "Layer_" + String(key)
		pl.bus = &"Environment" if key == "rain" or key == "wind" else &"Music"
		var s := load(path) as AudioStream
		_force_loop(s)
		pl.stream = s
		pl.volume_db = MUTE_DB
		add_child(pl)
		_layers[key] = pl
		_layer_target[key] = 0.0
	if ResourceLoader.exists(STING_PATH):
		_sting = AudioStreamPlayer.new()
		_sting.name = "ActionSting"
		_sting.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
		_sting.stream = load(STING_PATH) as AudioStream
		# A detection accent lands on the same bus as the stems; keep it under
		# them so a hunt cannot pop the Music bus above the owner's corridor.
		_sting.volume_db = LAYER_DB - 4.0
		add_child(_sting)
	_wow_cue = AudioStreamPlayer.new()
	_wow_cue.name = "WowCue"
	_wow_cue.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
	_wow_cue.volume_db = FULL_DB
	add_child(_wow_cue)
	_cue_tail = AudioStreamPlayer.new()
	_cue_tail.name = "CueRelease"
	_cue_tail.bus = _wow_cue.bus
	add_child(_cue_tail)

## Разовый акцент при обнаружении игрока.
func play_sting() -> void:
	if _audio_unlocked and not _backgrounded and _sting != null and not _sting.playing \
			and not _wow_cue.playing and _swell <= 0.0:
		if is_instance_valid(AudioManager) and not AudioManager.ensure_voice_slot():
			return
		_sting.pitch_scale = randf_range(0.975, 1.025)
		_sting.volume_db = LAYER_DB - 4.0 + randf_range(-0.75, 0.75)
		_sting.play()

## Первая включённая лампа за забег — не путать с district_restored (тот же
## сигнал зажигает WowDirector's "first_light" визуальный пресет).
func _play_wow_cue_first_light() -> void:
	if _first_light_cue_done:
		return
	if _play_wow_cue("first_light"):
		_first_light_cue_done = true

func _on_district_restored_wow(_district_id: StringName, _stage: int) -> void:
	if is_instance_valid(_sting):
		_sting.stop()
	var pg := get_node_or_null("/root/PowerGrid")
	if pg != null and pg.has_method("all_restored") and pg.all_restored():
		_play_wow_cue("cascade")

func _clear_cues() -> void:
	if is_instance_valid(_cue_release) and _cue_release.is_running():
		_cue_release.kill()
	_cue_release = null
	for voice: AudioStreamPlayer in [_wow_cue, _cue_tail]:
		if is_instance_valid(voice):
			_retire(voice)

func _play_wow_cue(kind: String) -> bool:
	var cue := WOW_CUE_BY_KIND.get(kind) as AudioStream
	if not _audio_unlocked or _backgrounded or cue == null or _wow_cue == null:
		return false
	if _wow_cue.playing and _wow_cue.stream == cue:
		return true
	if is_instance_valid(_sting):
		_sting.stop()
	# Let the current performance ring out on its own playback cursor.
	if _wow_cue.playing:
		if is_instance_valid(_cue_release) and _cue_release.is_running():
			_cue_release.kill()
		var outgoing := _wow_cue
		_wow_cue = _cue_tail
		_cue_tail = outgoing
		_cue_release = _new_fade(true)
		_cue_release.tween_property(outgoing, "volume_linear", 0.0, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_cue_release.tween_callback(_retire.bind(outgoing))
	if is_instance_valid(AudioManager) and not AudioManager.ensure_voice_slot():
		return false
	_wow_cue.volume_db = FULL_DB
	_wow_cue.stream = cue
	_wow_cue.play()
	return true

func _tick_lantern(delta: float) -> void:
	if not _audio_unlocked or _nocturnal == null:
		return
	var in_menu := mood == Mood.MENU and not _death_mix
	if in_menu and not _nocturnal.playing:
		if is_instance_valid(AudioManager) and not AudioManager.ensure_voice_slot():
			return
		_nocturnal.play(randf_range(0.0, 4.0))
	var gain := db_to_linear(NOCTURNAL_DB)
	var floor_gain := db_to_linear(MUTE_DB)
	_nocturnal.volume_linear = move_toward(_nocturnal.volume_linear,
		gain if in_menu else floor_gain, delta * gain / FADE_TIME)
	if not in_menu and _nocturnal.volume_db <= MUTE_DB + 0.1:
		_nocturnal.stop()

func _tick_layers(delta: float) -> void:
	_tick_lantern(delta)
	if _layers.is_empty():
		return
	_update_layer_targets(delta)
	# One reversible angle keeps the dark/lit pair at constant power.
	var dark: float = _layer_target["ambient_dark"]
	var lit: float = _layer_target["ambient_lit"]
	if dark + lit > 0.0:
		_light_mix = move_toward(_light_mix, 1.0 if lit > dark else 0.0, delta / FADE_TIME)
	var angle := _light_mix * PI * 0.5
	var blend := 1.0 - exp(-4.5 * delta)
	var floor_gain := db_to_linear(MUTE_DB)
	var layer_gain := db_to_linear(LAYER_DB)
	for key in _layers:
		var pl: AudioStreamPlayer = _layers[key]
		var want: float = _layer_target.get(key, 0.0)
		if key == "ambient_dark" or key == "ambient_lit":
			want = (dark + lit) * (cos(angle) if key == "ambient_dark" else sin(angle))
		var target := layer_gain * want
		if key == "rain" or key == "wind":
			target *= db_to_linear(AudioManager.weather_trim_db + AudioManager.weather_duck_db)
		if key == "rain":
			target *= db_to_linear(-3.0 - 3.0 * maxf(_threat, _swell))
		var gain := lerpf(pl.volume_linear, target, blend)
		pl.volume_linear = maxf(floor_gain, gain)
		if not _audio_unlocked:
			continue
		if want > 0.01 and not pl.playing:
			if is_instance_valid(AudioManager) and not AudioManager.ensure_voice_slot():
				continue
			# Every entry of a stem is a third of a loop or more away from its last one, so two stems never line up the same way twice.
			_stem_turn += 1
			pl.pitch_scale = _active_dark_pitch if key == "ambient_dark" else 1.0
			pl.play(float(bed_slot(_stem_turn, 1, _run_seed)["offset"]) * pl.stream.get_length())
		elif key == "ambient_dark" and pl.playing and absf(pl.pitch_scale - _active_dark_pitch) > 0.0001:
			pl.pitch_scale = _active_dark_pitch
		elif want <= 0.01 and pl.playing and pl.volume_db <= MUTE_DB + 0.1:
			pl.stop()

## Тёмный слой — когда район обесточен, светлый — когда свет вернулся;
## слои угрозы поднимаются по мере приближения монстров.
func _update_layer_targets(delta: float) -> void:
	if not GameManager.is_playing() or _death_mix or mood == Mood.VICTORY:
		_threat = 0.0
		for key in _layer_target:
			_layer_target[key] = 0.0
		return
	# Cap distance scans between mood evaluations. Attacks bypass the timer.
	_sample_in -= delta
	if _sample_in <= 0.0 and not _boss_active:
		_sample_distance()
	var hunted := 1.0 if _boss_active else maxf(_proximity, _combat_hold / CALM_DELAY)
	_swell = move_toward(_swell, 0.0, delta * 0.14)
	_threat = move_toward(_threat, hunted, (THREAT_RISE if hunted > _threat else THREAT_FALL) * delta)
	# Calm (the bed of the district) gives way a little to the combat stems, tense (threat_low) peaks in the middle, combat (threat_high and the action stem) comes up at the top.
	_breath = move_toward(_breath, 0.0 if _resting and _swell <= 0.0 else 1.0, delta / STEM_BREATH)
	# Let the returning bed finish its crossfade before bringing the calm stem back.
	var stem_gain := smoothstep(FADE_TIME / STEM_BREATH, 1.0, _breath)
	var calm: float = (1.0 - 0.5 * smoothstep(0.6, 1.0, _threat)) * stem_gain
	_layer_target["ambient_dark"] = (1.0 if _district_stage < DistrictData.Stage.STREETS else 0.0) * calm
	_layer_target["ambient_lit"] = (1.0 + _swell * (1.0 - _threat) if _district_stage >= DistrictData.Stage.STREETS else 0.0) * calm
	_layer_target["threat_low"] = clampf(1.0 - absf(_threat - 0.4) / 0.4, 0.0, 1.0)
	_layer_target["threat_high"] = smoothstep(0.45, 0.85, _threat)
	## P1: 5-й слой ("action") — тот же реальный бой, что двигает Mood.BATTLE, а не просто "враг рядом".
	_layer_target["action"] = smoothstep(0.75, 1.0, _threat) * (1.0 if mood == Mood.BATTLE
		else BOSS_ACTION[_boss_phase - 1] if mood == Mood.BOSS else 0.0)
	_layer_target["rain"] = 1.0 if _weather_id == WeatherSystem.Weather.RAIN or _weather_id == WeatherSystem.Weather.STORM else 0.0
	_layer_target["wind"] = 1.0 if _weather_id == WeatherSystem.Weather.WIND else 0.0
