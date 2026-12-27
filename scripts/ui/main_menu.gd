extends Control
## Main menu with localized actions and a clear street-art backdrop.

const _DAILY_CHALLENGE_SCRIPT := preload("res://scripts/systems/daily_challenge_manager.gd")

const _LAYOUT := preload("res://scripts/ui/main_menu_layout.gd")
const _STENCIL := preload("res://assets/shaders/stencil_title.gdshader")

## Кнопка -> ключ перевода.
const LABELS: Dictionary = {
	"Continue": "continue",
	"Play": "menu_play",
	"Settings": "settings",
	"Difficulty": "difficulty",
	"Credits": "credits",
	"Quit": "menu_quit",
}

var _lamp: Tween
var _saved_streets := false
var _confirm: ConfirmationDialog
var _leaving := false

func _ready() -> void:
	# THEME UNIFICATION P0: was the only screen with no local theme override
	# at all - ThemeSetup's window-wide default doesn't reliably propagate
	# to Controls added after boot in this engine build (Control-to-Control
	# inheritance does; Window.theme does not - confirmed via probe), so
	# this screen silently rendered with zero chrome. Every other screen in
	# the project already opts in exactly like this.
	theme = CraftThemeBridge.build()
	var vb: Node = get_node_or_null("VBox")
	if vb == null:
		return
	_install_background()
	_style_title(vb as VBoxContainer)
	EventBus.settings_changed.connect(_on_setting)
	_start_flicker()
	_ensure_continue(vb as VBoxContainer)
	_install_daily_card(vb as VBoxContainer)
	_LAYOUT.install(self, vb as VBoxContainer)
	resized.connect(_layout_menu)
	visibility_changed.connect(_focus_primary)
	_connect(vb, "Continue", _continue_saved)
	_connect(vb, "Play", _on_play_pressed)
	_connect(vb, "Settings", _leave_menu.bind(Routes.SETTINGS))
	_connect(vb, "Difficulty", _leave_menu.bind(Routes.DIFFICULTY))
	_connect(vb, "Credits", _leave_menu.bind(Routes.CREDITS))
	_connect(vb, "Quit", _leave_menu.bind("res://scenes/ui/confirm_quit.tscn"))
	_apply_localization()
	if not LocalizationManager.language_changed.is_connected(_apply_localization):
		LocalizationManager.language_changed.connect(_apply_localization)
	# Возвращаем игру в состояние MENU (иначе после боя курсор остаётся
	# захваченным и по меню нечем кликать), но только если это ещё не сделано:
	# return_to_menu() дергает close_all_blocking() и шлёт game_state_changed.
	if not GameManager.is_menu():
		GameManager.return_to_menu()
	else:
		InputService.refresh_mouse_mode()

# UIManager assembles the overlay hidden. Its first visible frame, not
# _ready, is the first time keyboard or gamepad focus can be granted.
func _focus_primary() -> void:
	if not is_visible_in_tree():
		return
	var column := get_node_or_null("VBox") as VBoxContainer
	if column != null:
		_refresh_daily_card(column)
		_LAYOUT.fit(self, column)
	var action := get_node_or_null("VBox/Continue") as Button
	if action == null:
		action = get_node_or_null("VBox/Play") as Button
	# On reattachment the parent visibility changes before its children enter.
	if action != null and action.is_inside_tree():
		action.grab_focus()


func _on_setting(key: String, _value: Variant) -> void:
	if key in ["reduce_flash", "reduce_ui_motion"]:
		_start_flicker()
	elif key == "text_size":
		_layout_menu.call_deferred()

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.disconnect(_on_setting)
	if is_instance_valid(_lamp):
		_lamp.kill()
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_apply_localization):
		LocalizationManager.language_changed.disconnect(_apply_localization)

## T14: живой параллакс-фон (NIGHT/DAY/GENERATOR) между BG и Flicker.
func _install_background() -> void:
	if get_node_or_null("MenuBackground") != null:
		return
	var bg_script := load("res://scripts/ui/menu_background.gd")
	var bg := Control.new()
	bg.name = "MenuBackground"
	bg.set_script(bg_script)
	add_child(bg)
	var bg_flat := get_node_or_null("BG")
	move_child(bg, (bg_flat.get_index() + 1) if bg_flat else 0)
	_install_hero_bg_v2(bg)

## A restrained warm tint keeps the street artwork inside the night palette.
const HERO_TINT := Color(0.93, 0.91, 0.86)

## Hero art sits above the procedural backdrop and beneath the menu controls.
func _install_hero_bg_v2(after: Node) -> void:
	var path := "res://assets/ui/menu_city.png"
	if get_node_or_null("MenuHeroV2") != null or not ResourceLoader.exists(path):
		return
	var hero := TextureRect.new()
	hero.name = "MenuHeroV2"
	hero.texture = load(path)
	hero.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hero.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	hero.modulate = HERO_TINT
	preload("res://scripts/ui/menu_parallax.gd").attach(self, hero)  # B9: the backdrop drifts with the pointer
	hero.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	move_child(hero, (after.get_index() + 1) if after else 0)

## A dark outline keeps the stencilled title readable over bright artwork.
func _style_title(vb: VBoxContainer) -> void:
	var title := vb.get_node_or_null("Title") as Label if vb != null else null
	if title == null:
		return
	# A CRLF checkout turns the scene's two-line title into CR+LF, which the Label
	# draws as two line breaks: a blank line between the words.
	title.text = title.text.replace("\r", "")
	title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI)
	title.add_theme_color_override("font_outline_color", ThemeProvider.COLOR_BG_PANEL)
	title.add_theme_font_override("font", ThemeProvider.wordmark_font())
	title.add_theme_constant_override("outline_size", 2)
	# V2 of Session 27: the title card is stencilled, one cut across the letters and their outline (assets/shaders/stencil_title.gdshader)
	var stencil := ShaderMaterial.new()
	stencil.shader = _STENCIL
	title.material = stencil
	title.resized.connect(func() -> void: stencil.set_shader_parameter("label_h", title.size.y))

## Keep the exposure stable during the handoff; the title filament is the
## brightest moving element, not a full-screen flash.
func _start_flicker() -> void:
	if is_instance_valid(_lamp):
		_lamp.kill()
		_lamp = null
	var f := get_node_or_null("Flicker") as ColorRect
	if f == null:
		return
	f.color.a = 0.04
	if SettingsManager.get_setting("reduce_flash", false) or SettingsManager.get_setting("reduce_ui_motion", false):
		return
	_lamp = f.create_tween().set_loops().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_lamp.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_lamp.tween_property(f, "color:a", 0.048, 2.4)
	_lamp.tween_property(f, "color:a", 0.035, 3.1)

## «Продолжить» показываем только при наличии сохранения.
func _ensure_continue(vb: VBoxContainer) -> void:
	if vb.get_node_or_null("Continue") != null:
		return
	if not SaveSystem.has_method("has_save") or not SaveSystem.has_save():
		return
	# Cold start only adopts profile settings. Check the signed grid without loading a run.
	var save := SaveSystem._read_envelope(SaveSystem.SAVE_PATH)
	var power: Dictionary = save.get("power", {})
	var stages: Variant = power.get("stages", {})
	if stages is Dictionary:
		for stage in stages.values():
			if (stage is int or stage is float) and stage >= DistrictData.Stage.STREETS and stage <= DistrictData.Stage.FULL:
				_saved_streets = true
				break
	var b := Button.new()
	b.name = "Continue"
	b.custom_minimum_size = Vector2(0, 52)  # same row height as the scene's buttons
	vb.add_child(b)
	vb.move_child(b, 1)

## GOLD MASTER v5 hooks pass: today's daily challenge + streak, a small
## footnote after navigation, never between the wordmark and the primary action.
const _DAILY_TEXT_KEYS: Dictionary = {
	"kill_enemies": "DAILY_KILL_ENEMIES", "find_secrets": "DAILY_FIND_SECRETS",
	"light_streets": "DAILY_LIGHT_STREETS", "restore_districts": "DAILY_RESTORE_DISTRICTS",
	"play_minutes": "DAILY_PLAY_MINUTES", "photo_subject": "DAILY_PHOTO_SUBJECT",
	"no_flashlight_segment": "DAILY_NO_FLASHLIGHT_SEGMENT",
}
## A thin outline keeps the small print legible over the artwork.
func _legible(line: Label) -> void:
	line.add_theme_color_override("font_outline_color", ThemeProvider.COLOR_BG_PANEL)
	line.add_theme_constant_override("outline_size", 2)

func _install_daily_card(vb: VBoxContainer) -> void:
	if vb.get_node_or_null("DailyCard") == null:
		var card := VBoxContainer.new()
		card.name = "DailyCard"
		# Refit after previously hidden labels wrap to the menu column.
		card.resized.connect(_layout_menu, CONNECT_DEFERRED)
		DailyChallengeManager.day_changed.connect(_refresh_daily_card.bind(vb))
		card.add_theme_constant_override("separation", 2)
		card.draw.connect(func() -> void:
			var width := card.size.x
			card.draw_rect(Rect2(0, 0, width, 1), Color(ThemeProvider.COLOR_TEXT_DIM, 0.36))
			card.draw_rect(Rect2(0, 0, 40, 1), ThemeProvider.COLOR_SODIUM))
		vb.add_child(card)
		var title := Label.new()
		title.name = "Title"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
		card.add_child(title)
		var body := Label.new()
		body.name = "Body"
		body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		body.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
		card.add_child(body)
		var bar := ProgressBar.new()
		bar.name = "Progress"
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.show_percentage = false
		bar.custom_minimum_size.y = 4
		var track := StyleBoxFlat.new()
		track.bg_color = ThemeProvider.COLOR_IRON
		var fill := StyleBoxFlat.new()
		fill.bg_color = ThemeProvider.COLOR_SODIUM
		bar.add_theme_stylebox_override("background", track)
		bar.add_theme_stylebox_override("fill", fill)
		card.add_child(bar)
		var streak := Label.new()
		streak.name = "Streak"
		streak.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		streak.add_theme_font_override("font", ThemeProvider.mono_font())
		streak.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
		card.add_child(streak)
		var upgrade := Label.new()
		upgrade.name = "Upgrade"
		upgrade.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
		card.add_child(upgrade)
		for line: Label in [title, body, streak, upgrade]:
			_legible(line)
			var inset := StyleBoxEmpty.new()
			inset.content_margin_left = 0.0
			inset.content_margin_right = 0.0
			inset.content_margin_top = 10.0 if line == title else 0.0
			inset.content_margin_bottom = 6.0 if line == streak else 0.0
			line.add_theme_stylebox_override(&"normal", inset)
		title.add_theme_font_override(&"font", ThemeProvider.heading_font())
	_refresh_daily_card(vb)

func _refresh_daily_card(vb: VBoxContainer) -> void:
	var card := vb.get_node_or_null("DailyCard")
	if card == null or DailyChallengeManager == null:
		return
	var t: Dictionary = DailyChallengeManager.get_today()
	if t.is_empty() or not LocalizationManager.has_key("DAILY_CHALLENGE_TITLE"):
		card.visible = false
		return
	card.visible = _saved_streets or PowerGrid.powered_count() > 0
	if not card.visible:
		return
	var text_key: String = _DAILY_TEXT_KEYS.get(String(t.get("type", "")), "")
	var days := DailyChallengeManager.reward_days()
	var reward := DailyChallengeManager.reward_for_days(days)
	(card.get_node("Title") as Label).text = "%s  ·  +%d %s" % [LocalizationManager.t("DAILY_CHALLENGE_TITLE"), reward, LocalizationManager.t("COINS")]
	var target := int(t.get("target", 0))
	var desc := LocalizationManager.tf(text_key, [target]) if text_key != "" and LocalizationManager.has_key(text_key) else ""
	var progress := DailyChallengeManager.get_progress()
	var done := DailyChallengeManager.is_completed_today()
	var bar := card.get_node("Progress") as ProgressBar
	bar.max_value = target
	bar.value = target if done else progress
	(card.get_node("Body") as Label).text = "%s  (%d / %d)%s" % [
		desc, int(bar.value), target,
		("  " + LocalizationManager.t("DAILY_COMPLETED_LABEL")) if done else ""]
	var streak_label := card.get_node("Streak") as Label
	streak_label.text = LocalizationManager.tf("DAILY_STREAK_LABEL", [days, _DAILY_CHALLENGE_SCRIPT.streak_multiplier(days)])
	var next_reward := DailyChallengeManager.reward_for_days(days + 1, true)
	streak_label.text += "  ·  " + LocalizationManager.tf("DAILY_TOMORROW", [next_reward])
	var upgrade := card.get_node("Upgrade") as Label
	upgrade.text = _upgrade_hint()
	upgrade.visible = not upgrade.text.is_empty()


func _upgrade_hint() -> String:
	var balance := CoinWallet.get_coins()
	var choice := Wave2ProgressionMap.first_upgrade_choice()
	if not choice.is_empty():
		return choice
	for item: ShopItem in ShopService.catalog_by_kind(ShopItem.Kind.UPGRADE):
		if not ShopService.is_owned(item.id) and item.final_price_coins() <= balance:
			var label := LocalizationManager.name_for("SHOP_ITEM_", item.id, item.display_name)
			return LocalizationManager.tf("DAILY_SHOP_READY", [label, item.final_price_coins()])
	return ""


func _connect(vb: Node, node_name: String, cb: Callable) -> void:
	var b := vb.get_node_or_null(node_name) as Button
	if b == null:
		return
	b.focus_mode = Control.FOCUS_ALL
	if not b.pressed.is_connected(cb):
		b.pressed.connect(cb)
	if not b.pressed.is_connected(UISFX.click):
		b.pressed.connect(UISFX.click)
	if not b.pressed.is_connected(_press_feedback):
		b.pressed.connect(_press_feedback.bind(b))
	if not b.mouse_entered.is_connected(UISFX.hover):
		b.mouse_entered.connect(UISFX.hover)

func _press_feedback(control: Control) -> void:
	if not is_instance_valid(control) or bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		return
	if control.has_meta(&"_press_tw"):
		var old: Variant = control.get_meta(&"_press_tw")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	control.pivot_offset = control.size * 0.5
	control.scale = Vector2(UISFX.PRESS_SCALE, UISFX.PRESS_SCALE)
	var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_ignore_time_scale(true)
	tw.tween_property(control, "scale", Vector2.ONE, 0.09).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	control.set_meta(&"_press_tw", tw)

func _leave_menu(path: String) -> void:
	if _leaving or not is_visible_in_tree() or is_instance_valid(_confirm):
		return
	_leaving = true
	Routes.goto(path)


func _continue_saved() -> void:
	if _leaving or not is_visible_in_tree() or is_instance_valid(_confirm):
		return
	_leaving = true
	# game_started is synchronous, even for a zero-second save.
	TutorialSystem.resuming = true
	GameManager.continue_game()
	TutorialSystem.resuming = false
	if GameManager.is_playing():
		Routes.goto(Routes.GAME)
	else:
		_leaving = false
		_focus_primary()


func _start_new_run() -> void:
	if _leaving or not is_visible_in_tree():
		return
	_leaving = true
	Routes.start_game()


## arena design audit P3: "Play" reset run progress with zero warning, and
## with no indication a just-activated NG+ level was about to start. Confirm
## before the irreversible reset (only when there's a save to lose); the NG+
## suffix on the button itself is handled in _apply_localization() below.
func _on_play_pressed() -> void:
	if _leaving or not is_visible_in_tree() or is_instance_valid(_confirm):
		return
	if not SaveSystem.has_save():
		_start_new_run()
		return
	_confirm = ConfirmationDialog.new()
	_confirm.exclusive = true
	_confirm.borderless = true
	_confirm.dialog_autowrap = true
	# AcceptDialog reapplies its theme minimum to both buttons on popup.
	_confirm.theme = theme.duplicate()
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
	_confirm.theme.set_constant(&"buttons_min_height", &"AcceptDialog", ceili(maxf(52.0, UiScale.min_touch()) * unit))
	var panel := StyleBoxFlat.new()
	panel.bg_color = ThemeProvider.COLOR_BG_PANEL
	panel.border_color = ThemeProvider.COLOR_SODIUM
	panel.border_width_top = 2
	panel.set_content_margin_all(16.0 * unit)
	_confirm.theme.set_stylebox(&"panel", &"AcceptDialog", panel)
	_confirm.get_cancel_button().theme_type_variation = &"PrimaryAction"
	_confirm.get_label().add_theme_font_size_override("font_size", ThemeProvider.size_step(18.0 * unit))
	for choice: Button in [_confirm.get_ok_button(), _confirm.get_cancel_button()]:
		choice.add_theme_font_size_override("font_size", ThemeProvider.size_step(18.0 * unit))
	_confirm.confirmed.connect(_start_new_run)
	_confirm.confirmed.connect(_confirm.queue_free)
	_confirm.canceled.connect(_confirm.queue_free)
	_confirm.canceled.connect(_focus_primary, CONNECT_DEFERRED)
	var veil := ColorRect.new()
	veil.color = UnslopThemeStyler.UIWindowFrame.BACKDROP
	veil.top_level = true  # above the buttons, which are top level too
	veil.size = get_viewport_rect().size
	add_child(veil)
	_confirm.tree_exited.connect(veil.queue_free)
	add_child(_confirm)
	_translate_confirm()
	var wide := minf(560.0 * unit, get_viewport_rect().size.x - 32.0)
	_confirm.popup_centered(Vector2i(roundi(wide), roundi(150.0 * unit)))
	_confirm.get_cancel_button().grab_focus()
	_hug_question.call_deferred()


## The dialog measures its words before they have a width and keeps room for a column of them: once laid out, it closes up round the text.
func _hug_question() -> void:
	if is_instance_valid(_confirm) and _confirm.visible:
		_confirm.size.y = 0
		_confirm.move_to_center()


func _translate_confirm() -> void:
	if not is_instance_valid(_confirm):
		return
	var ng := NewGamePlus.get_current_ng_plus()
	_confirm.title = LocalizationManager.t("new_game")
	_confirm.dialog_text = LocalizationManager.tf("NGP_NEW_GAME_CONFIRM_BODY", [ng]) if ng > 0 else LocalizationManager.t("NGP_NEW_GAME_CONFIRM_BODY_BASE")
	_confirm.get_ok_button().text = LocalizationManager.t("NGP_NEW_GAME_CONFIRM_START")
	_confirm.get_cancel_button().text = LocalizationManager.t("NGP_NEW_GAME_CONFIRM_KEEP")

func _apply_localization(_lang: Variant = null) -> void:
	var vb: Node = get_node_or_null("VBox")
	if vb == null:
		return
	var title := vb.get_node_or_null("Title") as Label
	if title != null:
		title.text = LocalizationManager.t("menu_title").to_upper()  # v10 N083: Bebas has no lower case; the other five titles are in capitals
	for node_name in LABELS:
		var b := vb.get_node_or_null(String(node_name)) as Button
		if b != null:
			b.text = LocalizationManager.t(String(LABELS[node_name]))
	_translate_confirm()
	_apply_ngp_status(vb)
	_refresh_daily_card(vb as VBoxContainer)
	_layout_menu.call_deferred()

func _layout_menu() -> void:
	var column := get_node_or_null("VBox") as VBoxContainer
	if column != null:
		_LAYOUT.fit(self, column)

## arena design audit P3: neither button told the player NG+ was active or
## which one actually starts a run - "Continue" resumes the exact save,
## "Play" is the only path to a fresh NG+ run (and now confirms before it
## resets progress, see _on_play_pressed()).
## The action the player most likely wants stands out from the column: Continue when there is a save, else Play.
func _mark_primary(button: Button) -> void:
	ThemeProvider.style_control(button, &"primary")

func _apply_ngp_status(vb: Node) -> void:
	var play_btn := vb.get_node_or_null("Play") as Button
	var continue_btn := vb.get_node_or_null("Continue") as Button
	var ng := NewGamePlus.get_current_ng_plus() if NewGamePlus else 0
	if play_btn != null:
		# beside Continue, Play starts over (it asks first): it says so
		play_btn.text = LocalizationManager.tf("NGP_NEW_GAME_ACTION", [ng]) if ng > 0 \
			else LocalizationManager.t("new_game" if continue_btn != null else String(LABELS["Play"]))
	var primary := continue_btn if continue_btn != null else play_btn
	if primary != null:
		_mark_primary(primary)
		if is_visible_in_tree() and get_viewport().gui_get_focus_owner() == null:
			primary.grab_focus()
	if continue_btn != null and ng > 0:
		continue_btn.text = LocalizationManager.t("NGP_CONTINUE_SAVED")
	var status := vb.get_node_or_null("NGPStatus") as Label
	if ng > 0:
		if status == null:
			status = Label.new()
			status.name = "NGPStatus"
			status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			status.custom_minimum_size = Vector2(280, 0)
			status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			status.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
			_legible(status)
			vb.add_child(status)
			vb.move_child(status, vb.get_node("DailyCard").get_index())
		status.text = LocalizationManager.tf("NGP_MENU_STATUS", [ng])
	elif status != null:
		status.queue_free()

func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel") and not is_instance_valid(_confirm):
		get_viewport().set_input_as_handled()
		_leave_menu("res://scenes/ui/confirm_quit.tscn")
