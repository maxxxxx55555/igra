extends Node
const BUSES := ["Master", "SFX", "Music", "Voice", "Ambient"]
## Порядок обязан совпадать с LocalizationManager.SUPPORTED: экран настроек
## строит список по SUPPORTED, а индекс выбранного пункта хранит в
## _settings["language"], который здесь ищется через LANGUAGES.find(). При разном
## порядке сохранённый индекс указывал на чужой язык.
const LANGUAGES := ["ru", "en"]
const CFG_PATH := "user://settings.cfg"
const _FLOAT_RANGES: Dictionary = {"brightness": Vector2(0.75, 1.65), "sensitivity": Vector2(0.05, 4.0), "deadzone": Vector2(0.0, 0.9), "hud_opacity": Vector2(0.0, 1.0), "button_size": Vector2(0.5, 2.0), "render_scale": Vector2(0.5, 1.0), "draw_distance": Vector2(10.0, 500.0), "touch_sensitivity": Vector2(0.5, 2.0)}
const _INT_RANGES: Dictionary = {"aim_assist": Vector2i(0, 2), "crosshair_style": Vector2i(0, 2), "crouch_input": Vector2i(0, 2), "colorblind": Vector2i(0, 3), "text_size": Vector2i(0, 2), "shadows": Vector2i(0, 2), "textures": Vector2i(0, 2), "effects": Vector2i(0, 2), "fps_cap": Vector2i(0, 2), "graphics_tier": Vector2i(0, 3)}
const _InputRemap := preload("res://scripts/systems/input_remap.gd")
const _DynamicResolution := preload("res://scripts/systems/dynamic_resolution.gd")

## Подписи из UI → канонические имена шин.
const BUS_ALIASES := {
	"Мастер": "Master", "Master Volume": "Master",
	"Музыка": "Music", "Music Volume": "Music",
	"Эффекты": "SFX", "SFX Volume": "SFX", "SFX": "SFX",
	"Голоса": "Voice", "Voice Volume": "Voice", "Voice": "Voice",
	"Окружение": "Ambient", "Ambient Volume": "Ambient", "Ambient": "Ambient",
}

## Подписи выпадающих списков → индекс уровня (0 низкий … 2 высокий).
## Таблицы оставлены только для совместимости со старыми файлами настроек:
## подписи в них русские и английские, а языков в игре 13 — на японском или
## турецком совпадения не будет. Живой экран настроек (settings_screen.gd)
## передаёт сюда индекс, поэтому _tier()/_difficulty_index() сначала
## пробуют разобрать значение как число и только потом смотрят в таблицу.
const TIER_LABELS := {
	"Низкое": 0, "Среднее": 1, "Высокое": 2,
	"Низкие": 0, "Средние": 1, "Высокие": 2,
	"Low": 0, "Medium": 1, "High": 2,
}
const DIFFICULTY_NAME_KEYS: Array[String] = ["diff_easy", "diff_normal", "diff_hard"]
const DIFFICULTY_DESC_KEYS: Array[String] = ["DIFF_EASY_DESC", "DIFF_NORMAL_DESC", "DIFF_HARD_DESC"]
const DIFFICULTY_ENEMY_LIMITS: Array[Vector2i] = [Vector2i(4, 10), Vector2i(6, 14), Vector2i(7, 17)]
const DIFFICULTY_LABELS := {"Легко": 0, "Нормально": 1, "Сложно": 2, "Easy": 0, "Normal": 1, "Hard": 2}

## Значение из UI или из .cfg → индекс. Числа проходят как есть.
static func _index_from(value: Variant, table: Dictionary, fallback: int) -> int:
	if value is int or value is float:
		return int(value)
	var s: String = str(value)
	if s.is_valid_int():
		return s.to_int()
	return int(table.get(s, fallback))

static func _difficulty_index(value: Variant) -> int:
	return clampi(_index_from(value, DIFFICULTY_LABELS, 1), 0, 2)

var _volumes: Dictionary = {}
var _language: String = "en"
var _settings: Dictionary = {}
# Device preference, not a run rule. Old saves remain authoritative until the player picks a preset here.
var _difficulty_chosen: bool = false
var _draw_distance_camera_id: int = 0
## The grade the district had before the high-contrast override, put back when it is off.
var _hc_grade_saved: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)
	for b in BUSES:
		_volumes[b] = 1.0
		_ensure_bus(b)
		_apply(b)
	EventBus.settings_changed.connect(_on_any_setting_changed)
	add_child(_DynamicResolution.new())
	_load_defaults()
	# Настройки сохранялись в user://settings.cfg, но никто их не читал —
	# каждый запуск игра стартовала с дефолтов.
	# LocalizationManager объявлен ниже в списке автолоадов, поэтому сейчас его
	# ещё нет в дереве; язык досылаем отложенно, и только если файл реально был
	# (иначе затрём выбор, который LocalizationManager определит сам).
	if load_from_cfg():
		call_deferred("_apply_locale", _language)
	# _load_defaults() только кладёт fps_cap в словарь. Без этого вызова
	# Engine.max_fps оставался нулём на свежей установке: кадры не ограничивались
	# ничем, телефон грелся и жёг батарею на меню.
	_apply_mobile_budget(int(_settings["graphics_tier"]))
	_apply_fps_cap(int(_settings.get("fps_cap", 1)))

const ANDROID_SCALE := [0.68, 0.80, 0.95, 1.0]

func _apply_mobile_budget(tier: int) -> void:
	if not OS.has_feature("android"):
		return
	RenderingServer.global_shader_parameter_set(&"mobile_fast", tier <= 1)
	set_render_scale(ANDROID_SCALE[tier])
	if not _settings.get("fps_cap_explicit", false):
		# PERF-P1-02: Default Android FPS cap to 30 (index 0); 60/120 remain selectable.
		_settings["fps_cap"] = 0

func _load_defaults() -> void:
	_settings["difficulty"] = 1  # Normal
	_settings["autosave"] = true
	_settings["hints"] = true
	_settings["hardcore"] = false
	_settings["language"] = 0
	_settings["sensitivity"] = 1.0
	_settings["deadzone"] = 0.15
	_settings["crouch_input"] = 0
	_settings["hud_opacity"] = 1.0
	_settings["button_size"] = 1.0
	var tier: int = 0 if OS.has_feature("android") else (1 if OS.has_feature("mobile") else 2)
	var preset: Dictionary = GRAPHICS_TIERS[tier]
	_settings["graphics_tier"] = tier
	_settings["resolution"] = preset["resolution"]
	_settings["vsync"] = true
	_settings["fps_cap"] = preset["fps"]
	_settings["shadows"] = preset["shadows"]
	_settings["textures"] = preset["textures"]
	_settings["effects"] = preset["effects"]
	_settings["draw_distance"] = 70.0
	_settings["master"] = 0.8
	_settings["music"] = 0.7
	_settings["sfx"] = 0.85
	_settings["voice"] = 0.7
	_settings["colorblind"] = 0
	_settings["text_size"] = 2 if DisplayServer.is_touchscreen_available() else 1  # a phone reads the HUD from arm's length
	_settings["dyslexia_font"] = false
	_settings["high_contrast"] = false
	_settings["aim_assist"] = 1 if OS.has_feature("mobile") else 0
	_settings["auto_aim"] = _settings["aim_assist"] > 0
	_settings["auto_sprint"] = true
	# C50-UI-26: Default to Minimal PUBG-style mobile HUD (0=Minimal, 1=Expanded).
	_settings["hud_layout"] = 0
	_settings["show_fps"] = false
	_settings["hitmarkers"] = true
	_settings["crosshair_style"] = 1  # off, dot, classic
	_settings["arachnophobia"] = false
	_settings["objective_markers"] = true  # Compass only. Map discovery is independent.
	_settings["touch_sensitivity"] = 1.0
	_settings["touch_tuning_preset"] = 1  # Default
	_settings["touch_calibration_done"] = false
	_settings["haptics"] = true
	_settings["invert_look"] = false
	_settings["render_scale"] = 1.0
	_settings["brightness"] = 1.0  # daylight/gamma correction, 0.75..1.65
	_settings["share_enabled"] = true
	# Session 23 accessibility (docs/A11Y_PLAN.md): each has a row on the Accessibility or Controls tab and readers named there.
	_settings["subtitles"] = false
	_settings["subtitle_size"] = 1
	_settings["subtitle_bg"] = 1
	_settings["subtitle_color"] = 0
	_settings["sound_cues"] = false
	_settings["reduce_camera_motion"] = false
	_settings["one_handed"] = false
	_settings["edge_highlight"] = false
	_settings["clear_objectives"] = false
	_settings["keybinds"] = {}
	_settings["dynamic_resolution"] = OS.has_feature("mobile")  # a phone drops the 3D scale under load; a desktop keeps what was set

func set_volume(bus: String, v: float) -> void:
	var b := _canon_bus(bus)
	if not b in BUSES:
		return
	_volumes[b] = clampf(v, 0.0, 1.0)
	_settings[b] = _volumes[b]
	_settings[b.to_lower()] = _volumes[b]
	_ensure_bus(b)
	_apply(b)
	EventBus.settings_changed.emit(b, _volumes[b])

func get_volume(bus: String) -> float:
	return _volumes.get(_canon_bus(bus), 1.0)

## Ползунки громкости подписаны локализованно ("Мастер", "Голоса"), а шины
## называются Master/Voice. Раньше это имя уходило прямо в _ensure_bus, который
## заводил НОВУЮ шину с русским именем — настоящая громкость не менялась вообще.
func _canon_bus(bus: String) -> String:
	return String(BUS_ALIASES.get(bus, bus))

func set_language(lang: String) -> void:
	if lang in LANGUAGES:
		_language = lang
		_settings["language"] = LANGUAGES.find(lang)
		_apply_locale(lang)
		EventBus.settings_changed.emit("language", lang)

## Раньше здесь стоял голый TranslationServer.set_locale(): локаль менялась, но
## словарь для неё никто не грузил — после смены языка из настроек весь UI
## показывал сырые ключи (BTN_SAVE, TUT_WAKE_UP...). LocalizationManager читает
## data/i18n/<lang>.json, регистрирует Translation, ставит локаль и сохраняет выбор.
func _apply_locale(lang: String) -> void:
	var lm := get_node_or_null("/root/LocalizationManager")
	if lm != null and lm.has_method("set_language"):
		lm.set_language(lang)
	else:
		TranslationServer.set_locale(lang)

## The language on screen is LocalizationManager's (the saved choice, else the system's). `_language` only said "en"
## until a player opened Settings, so every save and settings file of a fresh profile carried "en" and the next
## load (a retry after a death, Continue, the next launch) put English back over a Russian or German game.
func get_language() -> String:
	var lm := get_node_or_null("/root/LocalizationManager")
	return String(lm.get("current_lang")) if lm != null else _language

func get_setting(key: String, default: Variant = null) -> Variant:
	if _settings.has(key):
		return _settings[key]
	return default

func set_setting(key: String, value: Variant) -> void:
	if key == "auto_aim":
		set_auto_aim(bool(value))
		return
	if key == "aim_assist":
		value = clampi(int(value), 0, 2)
		_settings["auto_aim"] = value > 0
	if key == "difficulty":
		set_difficulty(_difficulty_index(value), true)
		return
	if key == "brightness":
		set_brightness(float(value))
		return
	if key == "draw_distance":
		if value is int or value is float:
			set_draw_distance(float(value))
		return
	_settings[key] = value
	# The Settings screen's generic toggles/dropdowns route through here and
	# never called the real appliers — so High Contrast / Arachnophobia /
	# Colorblind / Text Size were stored but never took effect. Dispatch.
	match key:
		"high_contrast": _apply_high_contrast()
		"arachnophobia": _apply_arachnophobia()
		"dyslexia_font": _apply_dyslexia_font()
		"colorblind": _apply_colorblind()
		"text_size": _apply_text_size()
		"vsync": _apply_vsync()
		"trailer_mode": EventBus.hud_visibility_changed.emit(not bool(value))
	EventBus.settings_changed.emit(key, value)

## Re-apply every accessibility effect from _settings — called after a config
## load and once on boot (deferred so the scene tree / root theme exist).
func apply_all_accessibility() -> void:
	_apply_brightness()
	_apply_high_contrast()
	_apply_arachnophobia()
	_apply_colorblind()
	_apply_text_size()

## Три apply_* + save_to_cfg вызываются из экрана настроек (scripts/ui/screens.gd),
## но в классе их не было — кнопка «ПРИМЕНИТЬ» падала с "Nonexistent function".
## Каждый метод принимает подписи как их отдаёт UI и приводит их к индексам.

func apply_graphics(d: Dictionary) -> void:
	# Порядок важен: сначала общий пресет качества, потом точечные переопределения,
	# иначе пресет затрёт то, что игрок выставил вручную в том же диалоге.
	if d.has("quality"):
		set_graphics_tier(_tier(d["quality"]))
	if d.has("resolution"):
		set_resolution(_tier(d["resolution"]))
	if d.has("shadows"):
		set_shadow_quality(_tier(d["shadows"]))
	if d.has("textures"):
		set_texture_quality(_tier(d["textures"]))
	if d.has("effects"):
		set_effects_quality(_tier(d["effects"]))
	if d.has("draw_distance"):
		set_draw_distance(float(d["draw_distance"]))
	if d.has("vsync"):
		_settings["vsync"] = bool(d["vsync"])
		_apply_vsync()
	if d.has("fps"):
		# Экран отдаёт сам FPS ("60"), а хранится индекс шага — переводим.
		var fps: int = int(d["fps"])
		var step: int = FPS_STEPS.find(fps)
		set_fps_cap(step if step >= 0 else 1)
	EventBus.settings_changed.emit("graphics", d)

func _tier(value: Variant) -> int:
	return clampi(_index_from(value, TIER_LABELS, 2), 0, 2)

## Every change is written to the config file half a second later (a burst of slider moves is one write). Nothing but the
## Difficulty screen wrote it before, so a relaunch lost whatever the Settings screen had changed.
const SAVE_DELAY_SEC: float = 0.5
var _save_timer: Timer
var _high_contrast_timer: Timer


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_CLOSE_REQUEST:
		flush_pending_settings()

func _exit_tree() -> void:
	if is_inside_tree() and get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_any_setting_changed):
		EventBus.settings_changed.disconnect(_on_any_setting_changed)
	flush_pending_settings()
	if is_instance_valid(_high_contrast_timer):
		_high_contrast_timer.stop()


func _schedule_high_contrast() -> void:
	if not is_inside_tree():
		return
	if not is_instance_valid(_high_contrast_timer):
		_high_contrast_timer = Timer.new()
		_high_contrast_timer.one_shot = true
		_high_contrast_timer.timeout.connect(_apply_high_contrast)
		add_child(_high_contrast_timer)
	_high_contrast_timer.start(HIGH_CONTRAST_DELAY)

func _on_any_setting_changed(_key: String, _value: Variant) -> void:
	if _save_timer == null:
		_save_timer = Timer.new()
		_save_timer.one_shot = true
		_save_timer.wait_time = SAVE_DELAY_SEC
		_save_timer.process_mode = Node.PROCESS_MODE_ALWAYS
		_save_timer.timeout.connect(save_to_cfg)
		add_child(_save_timer)
	_save_timer.start()

## A game file puts back the run's own rules. Volume, language, graphics and accessibility are this device's preferences,
## and a Continue or a Retry used to overwrite them with the values from the day of the save.
func apply_run_settings(d: Dictionary) -> void:
	var s: Dictionary = d.get("settings", {}) as Dictionary
	if not _difficulty_chosen and s.has("difficulty"):
		set_difficulty(_difficulty_index(s["difficulty"]))
	if s.has("hardcore"):
		_settings["hardcore"] = bool(s["hardcore"])

func flush_pending_settings() -> void:
	if is_instance_valid(_save_timer) and not _save_timer.is_stopped():
		_save_timer.stop()
		save_to_cfg()

func save_to_cfg() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "volumes", _volumes)
	cfg.set_value("game", "language", get_language())
	cfg.set_value("game", "settings", _settings)
	cfg.set_value("game", "difficulty_chosen", _difficulty_chosen)
	var err := cfg.save(CFG_PATH)
	if err != OK:
		push_warning("SettingsManager: cannot save %s (err %d)" % [CFG_PATH, err])

func load_from_cfg() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return false
	var choice: Variant = cfg.get_value("game", "difficulty_chosen", false)
	_difficulty_chosen = choice is bool and choice
	from_dict({
		"volumes": cfg.get_value("audio", "volumes", {}),
		"language": cfg.get_value("game", "language", _language),
		"settings": cfg.get_value("game", "settings", {}),
	})
	# These preferences live on engine objects, not just in the settings dictionary.
	# Leave the launch window alone unless the player actually chose a resolution.
	set_deadzone(_settings["deadzone"])
	set_texture_quality(_settings["textures"])
	set_shadow_quality(_settings["shadows"])
	set_render_scale(_settings["render_scale"])
	set_effects_quality(_settings["effects"])
	_apply_vsync()
	if _settings.get("resolution_explicit", false) is bool and _settings.get("resolution_explicit", false) and _settings["resolution"] is int:
		set_resolution(_settings["resolution"])
	return true

## Typed setters store the applied value and signal it once.

const FPS_STEPS := [30, 60, 120]
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1440)]
const SHADOW_ATLAS := [1024, 2048, 4096]
## Пресеты качества: тени / текстуры / эффекты / потолок FPS / разрешение.
const GRAPHICS_TIERS := [
	{"shadows": 0, "textures": 0, "effects": 0, "fps": 0, "resolution": 0},
	{"shadows": 1, "textures": 1, "effects": 1, "fps": 0, "resolution": 1},
	{"shadows": 2, "textures": 2, "effects": 2, "fps": 1, "resolution": 1},
	{"shadows": 2, "textures": 2, "effects": 2, "fps": 1, "resolution": 2},
]

func set_difficulty(idx: int, remember_choice: bool = false) -> void:
	_difficulty_chosen = _difficulty_chosen or remember_choice
	_settings["difficulty"] = clampi(idx, 0, DIFFICULTY_ENEMY_LIMITS.size() - 1)
	EventBus.settings_changed.emit("difficulty", _settings["difficulty"])

## What each difficulty (Easy, Normal, Hard) scales; Normal is the game as tuned. Readers: base_monster.gd (monster_hp, monster_damage),
## player_3d.gd (player_hp, damage_cap: the most one hit takes, 12 HP at Normal, scaled again by the New Game+ level), district_loot.gd (extra_parts: spare repair parts per district),
## base_monster.gd (search: the share of the search time; reaction_sec: seconds a monster stands noticing before it chases).
const DIFFICULTY_PRESETS: Dictionary = {
	"enemy_count": [0.72, 1.0, 1.25],
	"battery_drain": [0.80, 1.0, 1.32],
	"monster_hp": [0.7, 1.0, 1.3],
	"monster_damage": [0.75, 1.0, 1.25],
	"player_hp": [1.5, 1.0, 1.0],
	"damage_cap": [1.0, 1.0, 1.50],
	"extra_parts": [1.0, 0.0, 0.0],
	"revive": [1.0, 1.0, 0.0],
	"search": [0.7, 1.0, 1.3],
	"reaction_sec": [0.5, 0.0, 0.0],
	"noise_reach": [0.92, 1.18, 1.36],
	# Conspicuous noise in an unpowered district; quiet feet receive no bonus.
	"alarm_response": [1.05, 1.38, 1.65],
	"pursuit": [0.95, 1.24, 1.42],
	"flush_sec": [1.60, 1.10, 0.85],
	"overdrive_cost": [18.0, 22.0, 26.0],
}

func difficulty_scale(kind: String) -> float:
	var level: int = clampi(int(_settings.get("difficulty", 1)), 0, 2)
	return float((DIFFICULTY_PRESETS[kind] as Array)[level])

func set_sensitivity(v: float) -> void:
	_settings["sensitivity"] = clampf(v, 0.05, 4.0)
	EventBus.settings_changed.emit("sensitivity", _settings["sensitivity"])

func set_deadzone(v: float) -> void:
	_settings["deadzone"] = clampf(v, 0.0, 0.9)
	for act in InputMap.get_actions():
		InputMap.action_set_deadzone(act, _settings["deadzone"])
	EventBus.settings_changed.emit("deadzone", _settings["deadzone"])

func set_crouch_input(idx: int) -> void:
	_settings["crouch_input"] = clampi(idx, 0, 2)
	EventBus.settings_changed.emit("crouch_input", _settings["crouch_input"])

func set_hud_opacity(v: float) -> void:
	_settings["hud_opacity"] = clampf(v, 0.0, 1.0)
	for hud in get_tree().get_nodes_in_group("hud"):
		if hud is CanvasItem:
			hud.modulate.a = _settings["hud_opacity"]
	EventBus.settings_changed.emit("hud_opacity", _settings["hud_opacity"])

func set_button_size(v: float) -> void:
	# The floor is MIN_TOUCH over the smallest action-cluster control (64 px, hud_3d.gd TOUCH_BTN), never under 48.
	_settings["button_size"] = clampf(v, maxf(0.5, UiScale.min_touch() / 64.0), 2.0)
	EventBus.settings_changed.emit("button_size", _settings["button_size"])

func set_colorblind_mode(idx: int) -> void:
	_settings["colorblind"] = clampi(idx, 0, 3)
	_apply_colorblind()
	EventBus.settings_changed.emit("colorblind", _settings["colorblind"])

var _cb_layer: CanvasLayer = null
var _cb_rect: ColorRect = null

func _ensure_cb_overlay() -> void:
	if is_instance_valid(_cb_rect):
		return
	_cb_layer = CanvasLayer.new()
	_cb_layer.layer = 200
	_cb_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_cb_layer)
	_cb_rect = ColorRect.new()
	_cb_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cb_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\n" \
		+ "uniform int mode = 0;\n" \
		+ "uniform sampler2D scr : hint_screen_texture, filter_linear;\n" \
		+ "void fragment(){\n" \
		+ " vec3 c = texture(scr, SCREEN_UV).rgb; vec3 o = c;\n" \
		+ " if (mode == 1) { o.r = clamp(c.r*1.15 + c.g*0.10, 0.0, 1.0); o.b = clamp(c.b + (c.r - c.g)*0.20, 0.0, 1.0); }\n" \
		+ " else if (mode == 2) { o.g = clamp(c.g*1.15 + c.r*0.10, 0.0, 1.0); o.b = clamp(c.b + (c.g - c.r)*0.20, 0.0, 1.0); }\n" \
		+ " else if (mode == 3) { o.r = clamp(c.r + (c.b - c.g)*0.15, 0.0, 1.0); o.g = clamp(c.g + (c.b - c.r)*0.15, 0.0, 1.0); }\n" \
		+ " COLOR = vec4(o, 1.0);\n}"
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_cb_rect.material = mat
	_cb_layer.add_child(_cb_rect)

## Colorblind assist: a full-screen post shader that lifts the confusable
## channel and pushes its error into a distinguishable one, per type.
## 0 off / 1 deuteranopia / 2 protanopia / 3 tritanopia. Constants are
## conservative; tune in the shader if a colorblind playtester wants more.
func _apply_colorblind() -> void:
	var mode: int = clampi(int(_settings.get("colorblind", 0)), 0, 3)
	if mode == 0:
		if is_instance_valid(_cb_rect):
			_cb_rect.visible = false
		return
	_ensure_cb_overlay()
	_cb_rect.visible = true
	(_cb_rect.material as ShaderMaterial).set_shader_parameter("mode", mode)

func set_text_size(idx: int) -> void:
	_settings["text_size"] = clampi(idx, 0, 2)
	_apply_text_size()
	EventBus.settings_changed.emit("text_size", _settings["text_size"])

var _base_font_size: int = 0

## The old version looped an "ui_text" group that nothing is ever added to,
## so it did nothing (and compounded if it had). Scale the root theme's
## default font size from a captured base instead — affects every Control
## that doesn't hard-override its own font size. Locale-agnostic.
## GDD 14: Small / Medium / Large scale every Control (a window-wide factor): screens build their own themes with
## pinned sizes, so a default font size alone never reached them.
const TEXT_SCALE: Array[float] = [0.9, 1.0, 1.15]
## The world's environment is written when the district loads and when the tier changes; High Contrast goes on top after.
const HIGH_CONTRAST_DELAY: float = 0.5

func _apply_text_size() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	tree.root.content_scale_factor = TEXT_SCALE[clampi(int(_settings.get("text_size", 1)), 0, TEXT_SCALE.size() - 1)]
	if tree.root.theme == null:
		return
	var rt: Theme = tree.root.theme
	if _base_font_size <= 0:
		_base_font_size = rt.default_font_size if rt.default_font_size > 0 else 16
	var mult: float = [0.85, 1.0, 1.2][clampi(int(_settings.get("text_size", 1)), 0, 2)]
	rt.default_font_size = int(round(_base_font_size * mult))

func set_dyslexia_font(enabled: bool) -> void:
	_settings["dyslexia_font"] = enabled
	_apply_dyslexia_font()
	EventBus.settings_changed.emit("dyslexia_font", _settings["dyslexia_font"])

## NOTE: the OpenDyslexic .ttf is not shipped in assets/fonts/ and the
## "ui_text" group is never populated, so this has always been a no-op.
## The toggle was removed from the Settings screen (2026-09-10 MEGA POLISH);
## re-enable it once the font asset is added. Guarded here so a stale saved
## config with dyslexia_font=true can't load a null resource.
func _apply_dyslexia_font() -> void:
	if not _settings.get("dyslexia_font", false):
		return
	var path := "res://assets/fonts/RobotoCondensed-Regular.ttf"
	if not ResourceLoader.exists(path):
		return
	var f: Font = load(path)
	for ctrl in get_tree().get_nodes_in_group("ui_text"):
		if ctrl is Control:
			(ctrl as Control).add_theme_font_override("font", f)

func _apply_vsync() -> void:
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if bool(_settings.get("vsync", true)) else DisplayServer.VSYNC_DISABLED)

## Daylight readability for phones: an eye-friendly exposure trim that never
## changes the twilight lighting law. Persisted by the normal settings save.
func set_brightness(val: float) -> void:
	var v: float = clampf(val, 0.75, 1.65) if is_finite(val) else 1.0
	_settings["brightness"] = v
	_apply_brightness()
	EventBus.settings_changed.emit("brightness", v)

func _apply_brightness() -> void:
	var env: Environment = _find_environment()
	if env == null:
		return
	var b: float = clampf(float(_settings.get("brightness", 1.0)), 0.75, 1.65)
	env.adjustment_enabled = env.adjustment_enabled or not is_equal_approx(b, 1.0) or (env.adjustment_color_correction != null)
	env.adjustment_brightness = b

func set_high_contrast(enabled: bool) -> void:
	_settings["high_contrast"] = enabled
	_apply_high_contrast()
	EventBus.settings_changed.emit("high_contrast", _settings["high_contrast"])

## The film grade of a stage has just been written over `env`. Effects and High Contrast are the player's: put them back on top of it.
func own_picture(env: Environment) -> void:
	var tier := int(_settings.get("graphics_tier", 0))
	var glow_allowed := int(_settings.get("effects", 2)) >= 1 and not (OS.has_feature("android") and tier <= 1)
	env.glow_enabled = glow_allowed
	_hc_grade_saved.clear()
	if _settings.get("high_contrast", false):
		_apply_high_contrast()

func _apply_high_contrast() -> void:
	var env: Environment = _find_environment()
	if env:
		var hc: bool = _settings.get("high_contrast", false)
		# X5 (BEAUTY_RC16): keep the adjustment layer on whenever a colour-correction
		# LUT is present. The previous code set adjustment_enabled = hc, which switched
		# the district LUT OFF 0.5 s after every graphics-tier change -- the
		# HIGH_CONTRAST_DELAY timer in set_graphics_tier() / _on_node_added() re-runs
		# this with hc=false, so frames 06-07 came out LUT-off (hue 35/45).
		# The district installs its Environment after the config is loaded.
		env.adjustment_brightness = float(_settings.get("brightness", 1.0))
		var brightness_active: bool = not is_equal_approx(float(_settings.get("brightness", 1.0)), 1.0)
		var grade_active := not is_equal_approx(env.adjustment_contrast, 1.0) or not is_equal_approx(env.adjustment_saturation, 1.0)
		env.adjustment_enabled = hc or brightness_active or grade_active or (env.adjustment_color_correction != null)
		if hc:
			# Remember the grade the district set before the override, so turning the
			# option off restores that grade and not a fixed tier value.
			if _hc_grade_saved.is_empty():
				_hc_grade_saved = {"contrast": env.adjustment_contrast, "saturation": env.adjustment_saturation}
			env.adjustment_contrast = 1.3
			env.adjustment_saturation = 1.2
		elif not _hc_grade_saved.is_empty():
			env.adjustment_contrast = float(_hc_grade_saved.get("contrast", env.adjustment_contrast))
			env.adjustment_saturation = float(_hc_grade_saved.get("saturation", env.adjustment_saturation))
			_hc_grade_saved.clear()
		elif is_equal_approx(env.adjustment_contrast, 1.3) and is_equal_approx(env.adjustment_saturation, 1.2):
			_restore_tier_grade(env)

func set_auto_aim(enabled: bool) -> void:
	set_setting("aim_assist", 2 if enabled else 0)
	EventBus.settings_changed.emit("auto_aim", enabled)

func set_arachnophobia(enabled: bool) -> void:
	_settings["arachnophobia"] = enabled
	_apply_arachnophobia()
	EventBus.settings_changed.emit("arachnophobia", _settings["arachnophobia"])

func _apply_arachnophobia() -> void:
	var enabled: bool = _settings.get("arachnophobia", false)
	for enemy in get_tree().get_nodes_in_group("crawlers"):
		# `enemy.is_instance_valid()` was a runtime error — Node has no such
		# method; it's the global `is_instance_valid(obj)`.
		if is_instance_valid(enemy):
			var body := enemy.find_child("VisualRoot", true, false) as Node3D
			if body:
				body.visible = not enabled
				var alt := enemy.find_child("AltMesh", true, false) as MeshInstance3D
				if alt:
					alt.visible = enabled

## GDD.md:377 (C06): particles 50-150% per graphics tier. The ratio lives
## next to fog in visual_quality.tres (single source; world_env_setup.gd
## applies the fog half). amount_ratio caps at 1.0 in Godot, so a >1 tier
## scales `amount` from a remembered base instead.
## Read once per tier: every GPUParticles3D entering the tree asks for it, and
## the tier value can change through set_graphics_tier(), set_setting() or a load.
var _particle_ratio_by_tier: Dictionary = {}

func _particle_ratio() -> float:
	var names := ["low", "medium", "high", "ultra"]
	var tier: int = clampi(int(_settings.get("graphics_tier", 2)), 0, names.size() - 1)
	if not _particle_ratio_by_tier.has(tier):
		_particle_ratio_by_tier[tier] = float(_tier_preset().get("particle_ratio", 1.0))
	return _particle_ratio_by_tier[tier]

func _scale_emitter(n: Node, ratio: float) -> void:
	var e := n as GPUParticles3D
	if e == null:
		return
	if not e.has_meta("tier_base_amount"):
		e.set_meta("tier_base_amount", e.amount)
	var base: int = int(e.get_meta("tier_base_amount"))
	e.amount = maxi(1, int(round(base * maxf(ratio, 1.0))))
	e.amount_ratio = clampf(ratio, 0.0, 1.0)

func _apply_particle_ratio() -> void:
	var ratio := _particle_ratio()
	for n in get_tree().root.find_children("*", "GPUParticles3D", true, false):
		_scale_emitter(n, ratio)

func _on_node_added(n: Node) -> void:
	if n is GPUParticles3D:
		_scale_emitter(n, _particle_ratio())
	elif n is WorldEnvironment:
		_schedule_high_contrast.call_deferred()
	elif n is Camera3D:
		_sync_gameplay_draw_distance.call_deferred()

func _process(_delta: float) -> void:
	# Camera3D.make_current() can switch to an existing camera without adding a node.
	_sync_gameplay_draw_distance()

func _sync_gameplay_draw_distance() -> void:
	if not is_inside_tree() or not is_instance_valid(GameManager):
		return
	if not GameManager.is_playing() and not GameManager.is_paused():
		_draw_distance_camera_id = 0
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		_draw_distance_camera_id = 0
	elif cam.get_instance_id() != _draw_distance_camera_id:
		_apply_draw_distance(cam)

func set_graphics_tier(idx: int) -> void:
	idx = clampi(idx, 0, GRAPHICS_TIERS.size() - 1)
	_settings["graphics_tier"] = idx
	var preset: Dictionary = GRAPHICS_TIERS[idx]
	set_shadow_quality(preset["shadows"])
	set_texture_quality(preset["textures"])
	set_effects_quality(preset["effects"])
	# An explicit device cap wins over both manual and adaptive visual presets.
	if not _settings.get("fps_cap_explicit", false):
		_apply_fps_cap(0 if OS.has_feature("android") else preset["fps"])
	_apply_mobile_budget(idx)
	# Presets tune the renderer, not the OS window. Godot can consume
	# --resolution before get_cmdline_args() on desktop and headless builds.
	# Only an explicit Resolution selection is allowed to resize the window.
	_apply_particle_ratio()
	EventBus.settings_changed.emit("graphics_tier", idx)
	_schedule_high_contrast()

func _resolution_locked() -> bool:
	for arg in OS.get_cmdline_args():
		if arg == "--resolution" or arg.begins_with("--resolution="):
			return true
	return false

func set_resolution(idx: int) -> void:
	idx = clampi(idx, 0, RESOLUTIONS.size() - 1)
	_settings["resolution"] = idx
	_settings["resolution_explicit"] = true
	# В полноэкранном режиме менять размер окна нельзя — там разрешение задаёт ОС.
	var win := get_window()
	if win != null and win.mode == Window.MODE_WINDOWED and not _resolution_locked():
		win.size = RESOLUTIONS[idx]
	EventBus.settings_changed.emit("resolution", idx)

func set_fps_cap(idx: int) -> void:
	_settings["fps_cap_explicit"] = true
	_apply_fps_cap(idx)

func _apply_fps_cap(idx: int) -> void:
	idx = clampi(idx, 0, FPS_STEPS.size() - 1)
	_settings["fps_cap"] = idx
	Engine.max_fps = FPS_STEPS[idx]
	EventBus.settings_changed.emit("fps_cap", idx)

## GOLD MASTER v4 mobile-art pass: dynamic 3D render scale
## (Viewport.scaling_3d_scale) — the actual mobile-relevant "resolution
## scale" lever. `resolution` above changes the OS window size, a no-op on
## a fullscreen Android device; this renders at a fraction of the real
## viewport and upscales, the standard mobile perf knob.
func set_render_scale(v: float) -> void:
	_settings["render_scale"] = clampf(v, 0.68 if OS.has_feature("android") else 0.5, 1.0)
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_scale = _settings["render_scale"]
	EventBus.settings_changed.emit("render_scale", _settings["render_scale"])

func set_hud_layout(idx: int) -> void:
	_settings["hud_layout"] = clampi(idx, 0, 1)
	EventBus.settings_changed.emit("hud_layout", _settings["hud_layout"])

func set_shadow_quality(idx: int) -> void:
	idx = clampi(idx, 0, 2)
	_settings["shadows"] = idx
	RenderingServer.directional_shadow_atlas_set_size(SHADOW_ATLAS[idx], idx > 0)
	var vp := get_viewport()
	if vp != null:
		vp.positional_shadow_atlas_size = SHADOW_ATLAS[idx]
	for light in get_tree().get_nodes_in_group("shadow_casters"):
		if light is Light3D:
			light.shadow_enabled = idx > 0
	EventBus.settings_changed.emit("shadows", idx)

func set_texture_quality(idx: int) -> void:
	idx = clampi(idx, 0, 2)
	_settings["textures"] = idx
	# Положительный bias = более размытые мипы = дешевле выборка.
	var vp := get_viewport()
	if vp != null:
		vp.texture_mipmap_bias = [1.0, 0.5, 0.0][idx]
		# PERF-P1-03: Single mobile-aware MSAA authority (Android Low/Medium stay 0x).
		if OS.has_feature("android"):
			vp.msaa_3d = Viewport.MSAA_DISABLED if int(_settings.get("graphics_tier", 0)) <= 1 else Viewport.MSAA_2X
	EventBus.settings_changed.emit("textures", idx)

func set_effects_quality(idx: int) -> void:
	idx = clampi(idx, 0, 2)
	_settings["effects"] = idx
	var env := _find_environment()
	if env != null:
		var tier := int(_settings.get("graphics_tier", 0))
		env.glow_enabled = idx >= 1 and not (OS.has_feature("android") and tier <= 1)
		var forward_plus := RenderingServer.get_current_rendering_method() == "forward_plus"
		env.ssao_enabled = forward_plus and idx >= 2
		env.ssr_enabled = forward_plus and idx >= 2
	EventBus.settings_changed.emit("effects", idx)

func set_draw_distance(v: float) -> void:
	if not is_finite(v):
		return
	var clip := clampf(v, 10.0, 500.0)
	if clip == _settings.get("draw_distance"):
		_sync_gameplay_draw_distance()
		return
	_settings["draw_distance"] = clip
	_draw_distance_camera_id = 0
	_sync_gameplay_draw_distance()
	EventBus.settings_changed.emit("draw_distance", clip)

func _apply_draw_distance(cam: Camera3D) -> void:
	cam.far = maxf(float(_settings.get("draw_distance", 70.0)), cam.near + 1.0)
	_draw_distance_camera_id = cam.get_instance_id()

## FINAL HARDENING PASS (BLOCKER 3): one-tap touch feel, data-driven -
## each preset is just the 3 knobs already wired live (sensitivity,
## deadzone, haptics), no new mechanic. "Comfort" trades speed for
## forgiveness (wide dead-zone, no haptics); "Responsive" trades
## forgiveness for speed (tight dead-zone, full sensitivity); "Default"
## matches this game's existing shipped defaults exactly.
const TOUCH_TUNING_PRESETS: Array[Dictionary] = [
	{"name": "Comfort", "sensitivity": 0.7, "deadzone": 0.22, "haptics": false},
	{"name": "Default", "sensitivity": 1.0, "deadzone": 0.15, "haptics": true},
	{"name": "Responsive", "sensitivity": 1.4, "deadzone": 0.08, "haptics": true},
]

func set_touch_tuning_preset(idx: int) -> void:
	idx = clampi(idx, 0, TOUCH_TUNING_PRESETS.size() - 1)
	var p: Dictionary = TOUCH_TUNING_PRESETS[idx]
	_settings["touch_tuning_preset"] = idx
	set_touch_sensitivity(p["sensitivity"])
	set_deadzone(p["deadzone"])
	_settings["haptics"] = p["haptics"]
	EventBus.settings_changed.emit("haptics", p["haptics"])
	EventBus.settings_changed.emit("touch_tuning_preset", idx)

## GOLD MASTER v4 mobile-art pass: touch-HUD controls (virtual_joystick.gd
## reads touch_sensitivity/haptics live; player_3d.gd reads invert_look).
func set_touch_sensitivity(v: float) -> void:
	_settings["touch_sensitivity"] = clampf(v, 0.5, 2.0)
	EventBus.settings_changed.emit("touch_sensitivity", _settings["touch_sensitivity"])

func get_touch_sensitivity() -> float:
	return float(_settings.get("touch_sensitivity", 1.0))

func haptics_enabled() -> bool:
	return bool(_settings.get("haptics", true))

func is_look_inverted() -> bool:
	return bool(_settings.get("invert_look", false))

func _find_environment() -> Environment:
	var we := get_tree().root.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if we != null and we.environment != null:
		return we.environment
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam != null and cam.environment != null:
		return cam.environment
	return null

func _ensure_bus(bus: String) -> void:
	if AudioServer.get_bus_index(bus) < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)

func _apply(bus: String) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(_volumes[bus], 0.0001)))

func to_dict() -> Dictionary:
	return {"volumes": _volumes.duplicate(), "language": get_language(), "settings": _settings.duplicate()}

func from_dict(d: Dictionary) -> void:
	var raw_volumes: Variant = d.get("volumes", {})
	var v: Dictionary = raw_volumes if raw_volumes is Dictionary else {}
	for b in BUSES:
		var level: Variant = v.get(b, 1.0)
		_volumes[b] = clampf(float(level), 0.0, 1.0) if (level is float or level is int) and is_finite(float(level)) else 1.0
		_apply(b)
	# Only override the live language if the payload actually carries one —
	# an older save (or a game save missing the field) must not silently
	# reset a player's chosen language to English.
	if d.has("language") and String(d["language"]) != "":
		var lang := String(d["language"])
		# A language the game no longer ships (de, es, fr, pt_BR until 2026-11-05) reads as English.
		_language = lang if lang in LANGUAGES else "en"
		_apply_locale(_language)
	var raw_settings: Variant = d.get("settings", {})
	var s: Dictionary = raw_settings if raw_settings is Dictionary else {}
	var before: Dictionary = _settings.duplicate()
	for key in s:
		_settings[key] = s[key]
	# A stored number outside its setter's range is clamped; a value that is not a finite number keeps the value it replaced.
	for key: String in _FLOAT_RANGES:
		if _settings.has(key):
			var num: Variant = _settings[key]
			if (num is float or num is int) and is_finite(float(num)):
				var bounds: Vector2 = _FLOAT_RANGES[key]
				_settings[key] = clampf(float(num), bounds.x, bounds.y)
			elif before.has(key):
				_settings[key] = before[key]
			else:
				_settings.erase(key)
	# A config reload may change the preference without replacing the live camera.
	_draw_distance_camera_id = 0
	for key: String in _INT_RANGES:
		if _settings.has(key):
			var num: Variant = _settings[key]
			if (num is float or num is int) and is_finite(float(num)):
				var bounds: Vector2i = _INT_RANGES[key]
				_settings[key] = clampi(int(num), bounds.x, bounds.y)
			elif before.has(key):
				_settings[key] = before[key]
			else:
				_settings.erase(key)
	# Pre-level configs stored just the binary accessibility toggle.
	if not s.has("aim_assist") and s.get("auto_aim") is bool:
		_settings["aim_assist"] = 2 if s["auto_aim"] else 0
	_settings["auto_aim"] = int(_settings["aim_assist"]) > 0
	for key in ["auto_sprint", "show_fps", "hitmarkers", "haptics"]:
		if not _settings[key] is bool:
			_settings[key] = before[key]
	if s.has("fps_cap") and _settings.has("fps_cap"):
		# Older configs have no origin bit. A cap different from its preset is an explicit choice.
		var tier: int = int(_settings.get("graphics_tier", 1))
		var inferred: bool = int(_settings["fps_cap"]) != int(GRAPHICS_TIERS[tier]["fps"])
		var explicit: Variant = s.get("fps_cap_explicit", inferred)
		_settings["fps_cap_explicit"] = explicit if explicit is bool else inferred
		if is_node_ready():
			_apply_fps_cap(int(_settings["fps_cap"]))
	if is_node_ready():
		_apply_mobile_budget(int(_settings["graphics_tier"]))
	# A settings file is the player's to edit: the two keys the game reads as a rule are put back into their range (a dictionary in `difficulty` raised an error on every hit).
	# The button size also keeps the touch floor of its setter.
	if _settings.has("button_size"):
		_settings["button_size"] = maxf(float(_settings["button_size"]), UiScale.min_touch() / 64.0)
	_settings["difficulty"] = _difficulty_index(_settings.get("difficulty", 1))
	_settings["hardcore"] = _settings.get("hardcore", false) is bool and _settings["hardcore"]
	# The stored index of the language list could point past the two languages left: it follows the live language.
	_settings["language"] = maxi(LANGUAGES.find(get_language()), 0)
	_InputRemap.apply(_settings.get("keybinds", {}) as Dictionary)
	# Re-apply accessibility effects from the loaded config (deferred: the
	# root theme / enemy nodes may not exist yet at load time).
	call_deferred("apply_all_accessibility")

## High Contrast off: only its own 1.3/1.2 is replaced, so an authored grade is never clobbered.
func _restore_tier_grade(env: Environment) -> void:
	var p: Dictionary = _tier_preset()
	env.adjustment_contrast = float(p.get("contrast", 1.0))
	env.adjustment_saturation = float(p.get("saturation", 1.0))

func _tier_preset() -> Dictionary:
	var names := ["low", "medium", "high", "ultra"]
	var tier: int = clampi(int(_settings.get("graphics_tier", 2)), 0, names.size() - 1)
	var vq := load("res://assets/config/visual_quality.tres")
	return vq.get_meta(names[tier], {}) if vq else {}
