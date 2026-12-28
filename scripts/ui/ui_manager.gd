extends Node

signal live_stack_changed

## Inventory and the full map cover rendering, not the simulation. Keep the
## quiet warning and the escape in the same slot, without replacing focus or
## activating another action (notably an armed Drop) under a resting finger.
class LiveWarning extends Button:
	var sheet: StringName
	var return_to_game: Callable
	var hit := false

	func _init(id: StringName, dismiss: Callable) -> void:
		sheet = id
		return_to_game = dismiss
		name = "LiveWarning"
		custom_minimum_size = Vector2(260.0, 52.0)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_theme_font_size_override("font_size", 16)
		var quiet := StyleBoxFlat.new()
		quiet.bg_color = Color(ThemeProvider.COLOR_SODIUM, 0.08)
		quiet.border_color = Color(ThemeProvider.COLOR_SODIUM, 0.46)
		quiet.set_border_width_all(1)
		quiet.set_corner_radius_all(3)
		add_theme_stylebox_override("disabled", quiet)
		add_theme_color_override("font_disabled_color", UnslopThemeStyler.GOLD_HOT)
		var alert := quiet.duplicate() as StyleBoxFlat
		alert.bg_color = ThemeProvider.COLOR_DANGER_TEXT.darkened(0.66)
		alert.border_color = ThemeProvider.COLOR_DANGER_TEXT
		var pressed_alert := alert.duplicate() as StyleBoxFlat
		pressed_alert.bg_color = ThemeProvider.COLOR_DANGER_TEXT.darkened(0.48)
		add_theme_stylebox_override("normal", alert)
		add_theme_stylebox_override("hover", alert)
		add_theme_stylebox_override("pressed", pressed_alert)
		add_theme_stylebox_override("hover_pressed", pressed_alert)
		for ink: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color"]:
			add_theme_color_override(ink, ThemeProvider.COLOR_TEXT_LIGHT)
		pressed.connect(_dismiss)

	func _enter_tree() -> void:
		UIManager.live_stack_changed.connect(_sync)
		EventBus.player_damaged.connect(_on_damage)
		LocalizationManager.language_changed.connect(_localize)
		_sync()

	func _exit_tree() -> void:
		UIManager.live_stack_changed.disconnect(_sync)
		EventBus.player_damaged.disconnect(_on_damage)
		LocalizationManager.language_changed.disconnect(_localize)
		hit = false

	func _sync() -> void:
		if not UIManager._open_blocking.has(sheet):
			hit = false
		visible = UIManager.is_live_sheet(sheet)
		disabled = not hit
		focus_mode = Control.FOCUS_ALL if hit else Control.FOCUS_NONE
		_localize()

	var compact_badge := false

	func set_compact(on: bool) -> void:
		compact_badge = on
		clip_text = false
		_localize()

	func _localize(_language: String = "") -> void:
		var full_txt := LocalizationManager.t("LIVE_RETURN" if hit else "LIVE_WORLD")
		tooltip_text = full_txt
		accessibility_name = full_txt
		if compact_badge:
			var is_ru := LocalizationManager.current_lang == "ru"
			text = ("! БОЙ" if hit else "● БОЙ") if is_ru else ("! LIVE" if hit else "● LIVE")
		else:
			text = full_txt

	func _on_damage(amount: float) -> void:
		if amount > 0.0 and not hit and is_visible_in_tree() and UIManager.is_live_sheet(sheet):
			hit = true
			_sync()

	func _dismiss() -> void:
		if hit and is_visible_in_tree() and UIManager.is_live_sheet(sheet) and return_to_game.is_valid():
			return_to_game.call()

const SCREENS: Dictionary = {
	# Именно сцена, а не скрипт: main_menu.gd работает с узлом VBox из
	# main_menu.tscn. Инстанс «голого» скрипта давал пустой блокирующий
	# оверлей, который прятал HUD и перехватывал ввод.
	&"main_menu":       "res://scenes/ui/main_menu.tscn",
	&"pause":           "res://scripts/ui/pause_menu.gd",
	&"settings":        "res://scripts/ui/settings_screen.gd",
	&"death":           "res://scripts/ui/death_screen.gd",
	&"win":             "res://scripts/ui/win_screen.gd",
	&"city_map":        "res://scripts/ui/city_map.gd",
	&"district_map":    "res://scripts/ui/district_map.gd",
	# Пять справочных разделов живут внутри одного экрана «Кодекс» с
	# вкладками. Отдельные записи оставлены: старые вызовы open(&"journal")
	# и т.п. перенаправляются в нужную вкладку через CODEX_TABS.
	&"codex":           "res://scripts/ui/codex_ui.gd",
	&"encyclopedia":    "res://scripts/ui/encyclopedia_ui.gd",
	&"journal":         "res://scripts/ui/journal_ui.gd",
	&"quest_journal":   "res://scripts/ui/quest_journal.gd",
	&"achievements":    "res://scripts/ui/achievements_ui.gd",
	&"stats":           "res://scripts/ui/stats_ui.gd",
	&"workbench":       "res://scripts/ui/workbench.gd",
	&"inventory":       "res://scripts/ui/inventory_ui.gd",
	&"skill_tree":      "res://scenes/ui/skill_tree_ui.tscn",
	&"new_game_plus":   "res://scenes/ui/new_game_plus.tscn",
	# GOLD MASTER v4 mobile-art pass: controls (keyboard+touch) + mechanics
	# glossary, also embeds as a Codex tab — see CODEX_TABS below.
	&"help":            "res://scripts/ui/help_ui.gd",
	# GOLD MASTER v5 hooks pass: collectible-album read of document unlocks.
	&"collection":      "res://scripts/ui/collection_ui.gd",
}
const BLOCKING: Array = [&"main_menu", &"pause", &"settings", &"death", &"win",
	&"city_map", &"district_map", &"codex", &"encyclopedia", &"journal", &"quest_journal", &"achievements", &"stats", &"workbench", &"inventory", &"photo", &"skill_tree", &"new_game_plus", &"help", &"collection"]

## Старый id раздела -> вкладка «Кодекса». Экраны перечислены и в SCREENS,
## но открываются уже не поодиночке, а как вкладка общего экрана.
const CODEX_TABS: Dictionary = {
	&"journal": &"journal",
	&"quest_journal": &"quests",
	&"achievements": &"achievements",
	&"stats": &"stats",
	&"encyclopedia": &"bestiary",
	&"help": &"help",
	&"collection": &"collection",
}
## An opened screen fades in and rises into place; a close settles it back at once. A screen built from a scene keeps its
## instant show: its own layout centres it and the layout checks measure it as soon as it opens.
const _SLIDE_PX: float = 10.0
const _SLIDE_SEC: float = 0.16
const _FADE_OUT_SEC: float = 0.15
var _boot_curtain: Control
var _boot_drip := preload("res://scripts/world/shader_drip.gd").new()
var _boot_fade: Tween
var _boot_bar: ProgressBar
var _boot_stage: Label
var _boot_manual_release := false
var _boot_release_requested := false
var _boot_deadline_ms := 0
var _boot_pulse_phase := 0.0
var _boot_street: Node
var _boot_props: Node
var _boot_env: Node
var _boot_street_ready := false
var _layer: CanvasLayer
var _cache: Dictionary = {}
var _open_blocking: Array = []
var _suspended_world: Viewport
var _pause_covered := false
var _weather_overlay: Control
var _photo: Control
var _quest_hud: Control
var _subtitles: Control

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 10
	add_child(_layer)
	_weather_overlay = _mk_overlay("res://scripts/ui/weather_overlay.gd", "WeatherOverlay")
	_photo = _mk_overlay("res://scripts/ui/photo_mode.gd", "PhotoMode")
	_quest_hud = _mk_overlay("res://scripts/ui/quest_tracker_hud.gd", "QuestHUD")
	_quest_hud.visible = false
	_subtitles = _mk_overlay("res://scripts/ui/subtitle_manager.gd", "Subtitles")
	EventBus.game_state_changed.connect(_on_game_state)
	EventBus.game_started.connect(_on_game_started)
	Routes.route_changed.connect(_on_route_changed)
	get_tree().scene_changed.connect(_on_scene_changed)
	_on_game_state(GameManager.current_state)

## A run is PLAYING from the press of Play, one loading screen before its world is up. Until then
## there is no scene at all or only the splash art, and nothing of the HUD may draw over it.
func _in_transit() -> bool:
	var scene := get_tree().current_scene
	if scene == null:
		return Routes.is_changing()
	return scene.scene_file_path in [Routes.BOOT, Routes.LOADING]

func _on_route_changed(_path: String) -> void:
	close(&"main_menu")
	_weather_overlay.modulate.a = 0.0
	_set_hud(false)

## The world or a menu is up: give back what the route took away.
func _on_scene_changed() -> void:
	if _in_transit():
		return
	_weather_overlay.modulate.a = 1.0
	if not is_hud_blocked():
		_set_hud(not bool(SettingsManager.get_setting("trailer_mode", false)))
	InputService.refresh_mouse_mode()

## The boot scene leaves the tree before the next scene has a viewport.
## Carry its composed controls across that gap, including the input shield.
## When `manual_release` is true (entering gameplay), keep the curtain alive
## across district build and street warmup until release_boot_curtain_when_ready().
func is_boot_curtain_active() -> bool:
	return is_instance_valid(_boot_curtain) and _boot_curtain.visible


func hold_boot_curtain(curtain: Control, manual_release: bool = false) -> void:
	_clear_boot_curtain(false)
	_boot_curtain = curtain
	_boot_manual_release = manual_release
	_boot_release_requested = false
	_boot_street = null
	_boot_props = null
	_boot_env = null
	_boot_street_ready = false
	_boot_bar = curtain.get_node_or_null(^"Panel/VBox/Bar") as ProgressBar
	_boot_stage = curtain.get_node_or_null(^"Panel/VBox/Stage") as Label
	_boot_pulse_phase = 0.0
	curtain.reparent(_layer, false)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if manual_release:
		_boot_deadline_ms = Time.get_ticks_msec() + 45000
		_boot_drip.begin(get_tree())
		set_process(true)
	else:
		get_tree().scene_changed.connect(_reveal_menu, CONNECT_ONE_SHOT)


## The street is still being shown to the renderer, a few materials a frame.
func is_boot_drip_busy() -> bool:
	return _boot_drip.is_busy()


func is_boot_drip_on() -> bool:
	return _boot_drip.is_on()


func boot_drip_share() -> float:
	return _boot_drip.share()


func restart_boot_drip() -> void:
	_boot_drip.again()


func update_boot_curtain(percent: float, stage_key: String) -> void:
	if not _boot_manual_release or not is_instance_valid(_boot_curtain):
		return
	if is_instance_valid(_boot_bar):
		_boot_bar.value = maxf(_boot_bar.value, clampf(percent, 0.0, 99.0))
	if is_instance_valid(_boot_stage):
		_boot_stage.text = LocalizationManager.t(stage_key)


func release_boot_curtain_when_ready(district_root: Node = null) -> void:
	if not _boot_manual_release or not is_instance_valid(_boot_curtain):
		return
	_boot_release_requested = true
	var cs := get_tree().current_scene
	_boot_env = cs.get_node_or_null("WorldEnvSetup") if is_instance_valid(cs) else null
	if is_instance_valid(district_root):
		var streets := district_root.get_node_or_null("StreetBuilder")
		_boot_props = district_root.get_node_or_null("Props")
		if streets != null and float(streets.get("build_ms")) <= 0.0 and streets.has_signal(&"streets_ready"):
			_boot_street = streets
			_boot_street_ready = false
			var cb := _on_boot_streets_ready
			if not streets.is_connected(&"streets_ready", cb):
				streets.connect(&"streets_ready", cb, CONNECT_ONE_SHOT)
			set_process(true)
			return
		_boot_street = streets
		_boot_street_ready = true
	if _boot_waiting():
		set_process(true)
		return
	_finish_boot_curtain()


func _boot_waiting() -> bool:
	if is_instance_valid(_boot_street) and not _boot_street_ready and float(_boot_street.get("build_ms")) <= 0.0:
		return true
	if is_instance_valid(_boot_props) and float(_boot_props.get("build_ms")) <= 0.0:
		return true
	if is_instance_valid(_boot_env) and _boot_env.has_method(&"is_rehearsing") and bool(_boot_env.call(&"is_rehearsing")):
		return true
	return _boot_drip.is_busy()


func _on_boot_streets_ready() -> void:
	_boot_street_ready = true
	update_boot_curtain(74.0, "LOADING_STAGE_DISTRICT")


func _process(delta: float) -> void:
	if not _boot_manual_release or not is_instance_valid(_boot_curtain):
		set_process(false)
		return
	if is_instance_valid(_boot_bar) and not SettingsManager.get_setting("reduce_ui_motion", false):
		_boot_pulse_phase += delta * 4.2
		_boot_bar.modulate.a = 0.80 + 0.20 * (0.5 + 0.5 * sin(_boot_pulse_phase))
	var now := Time.get_ticks_msec()
	if not _boot_release_requested:
		var cs := get_tree().current_scene
		var wr := cs.get_node_or_null("WorldRuntime") if is_instance_valid(cs) else null
		if wr != null and wr.has_method(&"is_world_loading") and not bool(wr.call(&"is_world_loading")):
			release_boot_curtain_when_ready(wr.get("_district_root") as Node)
			return
		if now < _boot_deadline_ms:
			return
	elif _boot_waiting() and now < _boot_deadline_ms:
		var props_done := not is_instance_valid(_boot_props) or float(_boot_props.get("build_ms")) > 0.0
		if not props_done and is_instance_valid(_boot_props):
			var pfrac := clampf(float(_boot_props.get("chunk_progress")), 0.0, 1.0)
			update_boot_curtain(72.0 + pfrac * 10.0, "LOADING_STAGE_DISTRICT")
		elif is_instance_valid(_boot_bar):
			update_boot_curtain(82.0, "LOADING_STAGE_WARMUP")
			var share: float = _boot_env.call(&"rehearsal_share") if is_instance_valid(_boot_env) and _boot_env.has_method(&"rehearsal_share") else 0.8
			_boot_bar.value = maxf(_boot_bar.value, minf(82.0 + 16.0 * share, _boot_bar.value + delta * 18.0))
		return
	_finish_boot_curtain()


func _stop_boot_rehearsal() -> void:
	# A deadline can precede release_boot_curtain_when_ready and its environment lookup.
	var env := _boot_env if is_instance_valid(_boot_env) else null
	var scene := get_tree().current_scene if is_inside_tree() else null
	if env == null and is_instance_valid(scene):
		env = scene.get_node_or_null(^"WorldEnvSetup")
	if is_instance_valid(env) and env.has_method(&"is_rehearsing") and env.call(&"is_rehearsing"):
		env.call(&"_end_rehearsal")


func _finish_boot_curtain() -> void:
	_stop_boot_rehearsal()
	_boot_drip.finish()
	if is_instance_valid(_boot_bar):
		_boot_bar.value = 100.0
		_boot_bar.modulate.a = 1.0
	if is_instance_valid(_boot_stage):
		_boot_stage.text = LocalizationManager.t("LOADING_STAGE_READY")
	_boot_manual_release = false
	_boot_release_requested = false
	_boot_street = null
	_boot_props = null
	_boot_env = null
	_boot_street_ready = false
	set_process(false)
	_reveal_menu()


func _reveal_menu() -> void:
	if not is_inside_tree() or not is_instance_valid(_boot_curtain):
		return
	if SettingsManager.get_setting("reduce_ui_motion", false):
		_clear_boot_curtain()
		return
	_boot_fade = _boot_curtain.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_boot_fade.set_ignore_time_scale(true)
	# Keep the first layout pass underneath the opaque artwork.
	_boot_fade.tween_interval(0.02)
	_boot_fade.tween_property(_boot_curtain, "modulate:a", 0.0, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_boot_fade.tween_callback(_boot_curtain.hide)
	_boot_fade.tween_callback(_boot_curtain.queue_free)
	_boot_fade.finished.connect(_forget_boot_curtain)


func _forget_boot_curtain(notify: bool = true) -> void:
	_boot_drip.finish()
	var was_active := _boot_curtain != null
	_boot_curtain = null
	_boot_fade = null
	_boot_bar = null
	_boot_stage = null
	_boot_street = null
	_boot_props = null
	_boot_env = null
	_boot_street_ready = false
	_boot_manual_release = false
	_boot_release_requested = false
	_boot_deadline_ms = 0
	set_process(false)
	if notify and was_active and is_inside_tree():
		if is_instance_valid(_quest_hud):
			_quest_hud.visible = not is_hud_blocked()
		if GameManager.is_playing():
			restore_hud()
			InputService.refresh_mouse_mode()


func _clear_boot_curtain(notify: bool = true) -> void:
	if _boot_manual_release:
		_stop_boot_rehearsal()
	if is_inside_tree() and get_tree().scene_changed.is_connected(_reveal_menu):
		get_tree().scene_changed.disconnect(_reveal_menu)
	if is_instance_valid(_boot_street) and _boot_street.has_signal(&"streets_ready") and _boot_street.is_connected(&"streets_ready", _on_boot_streets_ready):
		_boot_street.disconnect(&"streets_ready", _on_boot_streets_ready)
	if is_instance_valid(_boot_fade):
		if _boot_fade.finished.is_connected(_forget_boot_curtain):
			_boot_fade.finished.disconnect(_forget_boot_curtain)
		_boot_fade.kill()
	if is_instance_valid(_boot_curtain):
		_boot_curtain.hide()
		_boot_curtain.queue_free()
	_forget_boot_curtain(notify)


func is_live_sheet(id: StringName) -> bool:
	return is_inside_tree() and GameManager.is_playing() and not get_tree().paused \
		and _open_blocking.size() == 1 and _open_blocking.front() == id \
		and not get_tree().has_group(&"modal_screens") and not (is_instance_valid(_photo) and _photo.active)


func make_live_warning(id: StringName, dismiss: Callable) -> Button:
	return LiveWarning.new(id, dismiss)


## Only stop rendering the world while a fully opaque modal covers it.
## Nested sheets share this lease; never re-enable an already disabled viewport.
func sync_modal_cover() -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	live_stack_changed.emit()
	var covered := _open_blocking.has(&"progressive_map")
	for id: StringName in [&"inventory", &"workbench", &"codex"]:
		var sheet := _cache.get(id) as Control
		if _open_blocking.has(id) and is_instance_valid(sheet) and sheet.is_visible_in_tree() and sheet.modulate.a >= 1.0:
			covered = true
			break
	# Keep Pause on the logical stack, but don't composite its photo, dock
	# or controls behind an opaque child. Restore it before the child fades.
	var pause_screen := _cache.get(&"pause") as Control
	var pause_index := _open_blocking.find(&"pause")
	var hide_pause := covered and pause_index >= 0 and pause_index < _open_blocking.size() - 1
	if is_instance_valid(pause_screen) and hide_pause != _pause_covered:
		if pause_index >= 0:
			pause_screen.visible = not hide_pause
		_pause_covered = hide_pause
	if covered and not viewport.disable_3d:
		viewport.disable_3d = true
		_suspended_world = viewport
	elif not covered:
		_release_world()


func _release_world() -> void:
	if is_instance_valid(_suspended_world):
		_suspended_world.disable_3d = false
	_suspended_world = null


func _exit_tree() -> void:
	_clear_boot_curtain(false)
	for screen: Control in _cache.values():
		if is_instance_valid(screen):
			_settle(screen)
			_cancel_fade_out(screen)
	_release_world()


func _mk_overlay(path: String, node_name: String) -> Control:
	var c := Control.new()
	var s: Script = load(path)
	if s != null:
		c.set_script(s)
	c.name = node_name
	_layer.add_child(c)
	return c

## T9 (RELEASE_GAP_FINAL §1): this used to be a SECOND toast pipeline - its own label,
## its own 2 s tween, no run stamp, no type colour, no entry in the log, and it drew
## even while the HUD was blocked. The same build therefore showed "Level up" in one
## place and "Save failed" in another (toast_manager.gd owns the queue, the log, the
## history and the trailer mute). Every caller now lands in that one queue; the mute and
## the visibility of the stack stay owned by toast_manager, which is the only place that
## knows about them. Proven by hud_checks TRLR1 / sec_checks E1D, which now read the
## queue instead of this manager's field.
func show_notification(msg: String) -> void:
	EventBus.toast_requested.emit(msg, "info")
## FINAL PERFECTION P2.2: pickup icon flies from its 3D world position to
## the HUD's top-left stat panel, then fades - real visual confirmation an
## item was gained, on top of (not instead of) the existing text toast.
func fly_pickup_icon(world_pos: Vector3, texture: Texture2D) -> void:
	if texture == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null or not cam.is_position_in_frustum(world_pos):
		return
	var icon := TextureRect.new()
	icon.texture = texture
	icon.size = Vector2(32.0, 32.0)
	icon.position = cam.unproject_position(world_pos) - Vector2(16.0, 16.0)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.pivot_offset = Vector2(16.0, 16.0)
	_layer.add_child(icon)
	var target := Vector2(44.0, 54.0)
	var tw := icon.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_parallel(true)
	tw.tween_property(icon, "position", target, 0.45)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(icon, "scale", Vector2(0.25, 0.25), 0.45)
	tw.chain().tween_callback(icon.queue_free)

func is_hud_blocked() -> bool:
	return _boot_manual_release or is_boot_curtain_active() or not _open_blocking.is_empty() or not GameManager.is_playing() or _in_transit() or get_tree().has_group(&"modal_screens")
## Exit the foreground layer before unpausing or pausing the run.
## A closable screen closes before the pause opens: the pause over an open Codex stacked two blocking screens and the codex kept hiding the HUD after Continue.
func back() -> void:
	UISFX.back()
	var cards: Node = get_tree().get_first_node_in_group(&"modal_screens")
	if is_instance_valid(_photo) and _photo.active:
		_photo.toggle()  # the photo mode hides the HUD: Back leaves it first, a phone has no other way out
	elif _open_blocking.has(&"progressive_map"):
		var map := get_tree().get_first_node_in_group(&"progressive_map")
		if map != null:
			map.close_full_map()
	elif cards != null:
		cards.hide_all()
	elif _topmost_closable() != &"":
		close(_topmost_closable())
	elif _is_open(&"pause"):
		close(&"pause")
		GameManager.resume_game()
	elif GameManager.is_playing():
		open(&"pause")
		GameManager.pause_game()

func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") and not event.is_action_pressed("ui_pause"):
		return
	if get_tree().has_group(&"modal_screens") or _topmost_closable() in [&"journal", &"codex", &"workbench", &"inventory", &"skill_tree", &"settings", &"new_game_plus", &"city_map", &"district_map"]:
		get_viewport().set_input_as_handled()
		back()

func _unhandled_input(event: InputEvent) -> void:
	if _in_transit() or _boot_manual_release:
		return  # the game counts as playing behind the loading screen already: Esc would pause the loading
	if event is InputEventKey and event.pressed and not event.echo:
		if event.is_action_pressed("ui_pause"):
			back()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("photo_mode"):
			_photo.toggle()
		elif event.is_action_pressed("city_map_toggle"):
			var m: Node = get_tree().get_first_node_in_group(&"progressive_map")
			if m != null and m.has_method("toggle_full_map"):
				m.call("toggle_full_map")
			else:
				toggle(&"district_map")
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("encyclopedia_toggle"):
			toggle(&"encyclopedia")
		elif event.is_action_pressed("journal_toggle"):
			toggle(&"journal")
		elif event.is_action_pressed("inventory_toggle") and GameManager.is_playing():
			toggle(&"inventory")
		elif event.is_action_pressed("skill_tree_toggle") and GameManager.is_playing():
			toggle(&"skill_tree")
## Последний открытый блокирующий экран, который Escape вправе закрыть.
## Само меню и экраны смерти/победы не трогаем: из них выходят кнопками.
const _ESC_KEEP: Array = [&"main_menu", &"death", &"win", &"pause"]

func _topmost_closable() -> StringName:
	for i in range(_open_blocking.size() - 1, -1, -1):
		var id: StringName = _open_blocking[i]
		if not _ESC_KEEP.has(id):
			return id
	return &""

func open(id: StringName) -> void:
	if not is_inside_tree() or (id == &"main_menu" and _in_menu_scene()):
		return
	# Справочные разделы больше не открываются сами по себе — только как
	# вкладка «Кодекса», иначе игрок получал бы окно без ряда вкладок.
	if CODEX_TABS.has(id):
		open_codex(CODEX_TABS[id])
		return
	var scr: Control = _get_screen(id)
	if scr == null:
		return
	# A screen made earlier keeps its old place in the layer: raise it, or it opens beneath the one in front.
	if scr.get_parent() == _layer:
		_layer.move_child(scr, -1)
	_cancel_fade_out(scr)
	var was_open: bool = scr.visible
	scr.visible = true
	if not was_open:
		_slide_in(id, scr)
	if BLOCKING.has(id):
		_open_blocking.erase(id)
		_open_blocking.append(id)
		sync_modal_cover()
		_set_hud(false)
	EventBus.ui_screen_opened.emit(id)
func close(id: StringName, immediate: bool = false) -> void:
	var scr: Control = _cache.get(id, null)
	if scr != null:
		_settle(scr)
		if not immediate and scr.visible and id != &"main_menu" and _animates(id):
			_fade_out(scr)
		else:
			scr.visible = false
		# The menu is built again on each open: its Continue button and daily card describe the profile at that moment.
		if id == &"main_menu":
			_cache.erase(id)
			scr.queue_free()
	if _open_blocking.has(id):
		_open_blocking.erase(id)
		sync_modal_cover()
		restore_hud()
	EventBus.ui_screen_closed.emit(id)
func toggle_photo() -> void:
	_photo.toggle()

func toggle(id: StringName) -> void:
	if CODEX_TABS.has(id):
		# Повторное нажатие той же клавиши закрывает «Кодекс», а нажатие
		# клавиши другого раздела переключает вкладку, не закрывая экран.
		var want: StringName = CODEX_TABS[id]
		var codex: Control = _cache.get(&"codex", null)
		if codex != null and codex.visible and not codex.has_meta(&"fade_out") and codex.has_method("current_tab"):
			if StringName(codex.call("current_tab")) == want:
				close(&"codex")
				return
		open_codex(want)
		return
	if _is_open(id):
		close(id)
	else:
		open(id)

## Открывает «Кодекс» на конкретной вкладке.
func open_codex(tab: StringName) -> void:
	var codex: Control = _get_screen(&"codex")
	if codex == null:
		return
	_cancel_fade_out(codex)
	var was_open: bool = codex.visible
	codex.visible = true
	if not was_open:
		_slide_in(&"codex", codex)
	if codex.get_parent() == _layer:
		_layer.move_child(codex, -1)
	_open_blocking.erase(&"codex")
	_open_blocking.append(&"codex")
	sync_modal_cover()
	_set_hud(false)
	if codex.has_method("open_tab"):
		codex.call("open_tab", tab)
	EventBus.ui_screen_opened.emit(&"codex")

## A screen built from a script slides in and fades out; one built from a scene shows and hides at once, and Reduce UI Motion does both at once.
func _animates(id: StringName) -> bool:
	# The map covers the live world from its first frame, including uncharted space.
	if id == &"district_map":
		return false
	return not String(SCREENS.get(id, "")).ends_with(".tscn") and not bool(SettingsManager.get_setting("reduce_ui_motion", false))

func _slide_in(id: StringName, scr: Control) -> void:
	if not _animates(id):
		return
	_settle(scr)
	var rest: Vector2 = scr.position
	var alpha: float = scr.modulate.a
	if id == &"death" or id == &"win":
		# A terminal screen fades from the world without the modal slide.
		var reveal := preload("res://scripts/ui/terminal_layout.gd").reveal(scr)
		reveal.tween_callback(sync_modal_cover)
		scr.set_meta(&"slide", [reveal, rest, alpha])
		return
	scr.position = rest + Vector2(0.0, _SLIDE_PX)
	scr.modulate.a = 0.0
	var tween := scr.create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_ignore_time_scale(true)
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.set_parallel(true)
	tween.tween_property(scr, "position", rest, _SLIDE_SEC)
	tween.tween_property(scr, "modulate:a", alpha, _SLIDE_SEC)
	tween.chain().tween_callback(sync_modal_cover)
	scr.set_meta(&"slide", [tween, rest, alpha])

## The screen stays visible while it fades (is_open already says it is closed) and is hidden with its alpha put back when the fade ends.
func _fade_out(scr: Control) -> void:
	if scr.has_meta(&"fade_out"):
		_cancel_fade_out(scr)  # a stale/stalled fade must not strand the screen open
	var alpha: float = scr.modulate.a
	var tween := scr.create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_ignore_time_scale(true)
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(scr, "modulate:a", 0.0, _FADE_OUT_SEC)
	tween.tween_callback(func() -> void:
		scr.visible = false
		scr.modulate.a = alpha
		scr.remove_meta(&"fade_out"))
	_arm_fade_out(scr, tween, alpha)

## A screen opened again while it fades is shown as it was before the fade.
func _cancel_fade_out(scr: Control) -> void:
	var fade: Array = scr.get_meta(&"fade_out", [])
	if fade.is_empty():
		return
	scr.remove_meta(&"fade_out")
	(fade[0] as Tween).kill()
	scr.modulate.a = fade[1]

## Stops a slide that is still running and puts the screen exactly where it rests.
func _settle(scr: Control) -> void:
	var slide: Array = scr.get_meta(&"slide", [])
	if slide.is_empty():
		return
	scr.remove_meta(&"slide")
	var tween: Tween = slide[0]
	if tween.is_valid():
		tween.kill()
		scr.position = slide[1]
		scr.modulate.a = slide[2]

func close_all_blocking(immediate: bool = false) -> void:
	for id in _open_blocking.duplicate():
		close(id, immediate)
func _is_open(id: StringName) -> bool:
	if id == &"pause" and _pause_covered:
		return true
	var scr: Control = _cache.get(id, null)
	return scr != null and scr.visible and not scr.has_meta(&"fade_out")
func _get_screen(id: StringName) -> Control:
	if is_instance_valid(_cache.get(id)):
		return _cache[id]
	var path: String = SCREENS.get(id, "")
	if path == "":
		return null
	var node: Control = null
	if path.ends_with(".tscn"):
		var ps: PackedScene = load(path)
		if ps != null:
			node = ps.instantiate() as Control
	else:
		var scr: Script = load(path)
		if scr != null:
			node = scr.new() as Control
	if node == null:
		return null
	node.name = String(id)
	node.visible = false
	var is_scene := path.ends_with(".tscn")
	if not is_scene:
		node.size = Vector2(_layer.get_viewport().get_visible_rect().size)
	_layer.add_child(node)
	if not is_scene:
		node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if is_scene:
		var view2 := Vector2(node.get_viewport_rect().size)
		if node.size.x < view2.x or node.size.y < view2.y:
			node.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	_cache[id] = node
	return node
## true, если текущая сцена — само главное меню.
func _in_menu_scene() -> bool:
	var cs := get_tree().current_scene
	return not is_instance_valid(cs) or cs.is_queued_for_deletion() or cs.scene_file_path in [Routes.BOOT, Routes.LOADING, Routes.MENU]

func _set_hud(visible: bool) -> void:
	EventBus.hud_visibility_changed.emit(visible)

func restore_hud() -> void:
	if not is_hud_blocked() and not _photo.active and not bool(SettingsManager.get_setting("trailer_mode", false)):
		_set_hud(true)

func _on_game_started() -> void:
	if is_instance_valid(_photo) and _photo.active:
		_photo.toggle(false)
	close(&"main_menu")

func _on_game_state(state: int) -> void:
	if not is_inside_tree():
		return
	live_stack_changed.emit()
	if state in [GameManager.GameState.MENU, GameManager.GameState.DEAD, GameManager.GameState.WIN]:
		if _open_blocking.has(&"inventory"):
			close(&"inventory", true)
		if is_instance_valid(_photo) and _photo.active:
			_photo.toggle(false)
	# Игровые накладки (трекер квестов) видны только в игре:
	# в меню и на экранах смерти/победы они висели поверх кнопок.
	# The weather overlay owns its own visibility (game state AND graphics tier), so it is not driven here.
	var in_game: bool = not is_hud_blocked()
	for n in [_quest_hud]:
		if is_instance_valid(n):
			n.visible = in_game
	match state:
		GameManager.GameState.MENU:
			# Если игрок уже НА сцене меню, второй экран поверх неё не нужен —
			# иначе main_menu.gd -> return_to_menu() -> MENU -> open(main_menu)
			# уходило в самоповтор и рисовало меню поверх меню.
			if not _in_menu_scene():
				open(&"main_menu")
		GameManager.GameState.PLAYING:
			# Меню закрывалось только по EventBus.game_started. Любой другой путь
			# в PLAYING (загрузка, отладка, конец катсцены) оставлял главное меню
			# висеть поверх игры.
			for id in [&"main_menu", &"death", &"win"]:
				close(id)
			restore_hud()
		GameManager.GameState.DEAD:
			open(&"death")
		GameManager.GameState.WIN:
			open(&"win")

## V.5 (rc15 closeout): a blocking screen must be hidden after close(), always.
## The 0.15 s fade is cosmetic; a killed tween, a re-entrant open during the fade
## or a stalled frame used to leave `visible = true` forever (the closeout suite
## caught it intermittently). Arm a pause-and-time-scale-independent deadline that
## re-checks the visible flag after the fade should have finished, and settles any
## fade that is still pending. A re-open clears the meta, so this cannot fight it.
func _arm_fade_out(scr: Control, tween: Tween, alpha: float) -> void:
	scr.set_meta(&"fade_out", [tween, alpha])
	var stamp: int = Time.get_ticks_msec()
	scr.set_meta(&"fade_out_at", stamp)
	get_tree().create_timer(_FADE_OUT_SEC + 0.03, true, false, true).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(scr) or not scr.has_meta(&"fade_out"):
			return
		if int(scr.get_meta(&"fade_out_at", 0)) != stamp:
			return  # a newer fade owns this screen now
		_cancel_fade_out(scr)
		if scr.visible:
			scr.modulate.a = alpha
			scr.visible = false)

