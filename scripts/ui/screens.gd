extends CanvasLayer

const _ITEM_ICONS := preload("res://scripts/ui/item_icons.gd")
const _SHOP_LAYOUT := preload("res://scripts/ui/shop_layout.gd")
const _TERMINAL_LAYOUT := preload("res://scripts/ui/terminal_layout.gd")

const UI_MANAGER_IDS: Dictionary = {
	"MainMenu": &"main_menu", "Pause": &"pause", "Settings": &"settings",
	"Death": &"death", "Victory": &"win", "Journal": &"journal",
	"QuestJournal": &"quest_journal", "Achievements": &"achievements",
	"Stats": &"stats", "Workbench": &"workbench", "Inventory": &"inventory",
}

## Экраны, которыми владеет UIManager (главное меню, пауза, настройки, смерть,
## победа, карта, журналы, достижения, статистика, верстак, туториал). Раньше
## Screens строил СВОИ копии всех этих экранов поверх экранов UIManager —
## два одинаковых меню в одной сцене, оба перехватывали ввод.
const OWNED_BY_UI_MANAGER: Array[String] = [
	"MainMenu", "Pause", "Settings", "Death", "Victory",
	"CityMap", "Journal", "QuestJournal", "Achievements", "Stats", "Workbench",
	"Tutorial", "Inventory", "Character", "PhotoMode",
]

## За Screens остаётся то, чего в UIManager нет вовсе: головоломки, радио,
## сюжетные сцены, финальная ночь, погода, щиток, события, магазин и т.п.
const SCREEN_LIST: Array[String] = [
	"Loading", "Shop", "Saves", "Bestiary",
	"FlashlightUpgrade", "ControlsTouch",
	"Weather", "PuzzleCables", "Radio",
	"StoryScene", "FinalNight", "PowerGrid", "Events",
]
const BRASS: Color = ThemeProvider.COLOR_AMBER
const BRASS_DIM: Color = ThemeProvider.COLOR_AMBER_DIM
const STEEL_TEXT: Color = ThemeProvider.COLOR_TEXT_DIM
const BONE_TEXT: Color = ThemeProvider.COLOR_TEXT
const EMPER: Color = ThemeProvider.COLOR_DANGER
const STAMINA_GREEN: Color = UnslopThemeStyler.EMERALD
const PANEL_COLOR: Color = Color(ThemeProvider.COLOR_BG_PANEL, 0.74)
const PANEL_EDGE: Color = ThemeProvider.COLOR_BORDER
const INSET_FILL: Color = ThemeProvider.COLOR_BG_PANEL2
const OUTLINE_COLOR: Color = ThemeProvider.COLOR_BG_DARK
const SHADOW_COLOR: Color = Color(0.0, 0.0, 0.0, 0.5)
var _active_screen: String = ""
var _screen_data: Dictionary = {}

var _return_to_pause := false
var _opening: Tween
var _loading: Tween

func _ready() -> void:
	add_to_group(&"screens")
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 25
	_build_menu_bg()
	_build_all_screens()
	get_viewport().size_changed.connect(_on_viewport_resized)
	EventBus.game_state_changed.connect(_on_game_state_changed)
	EventBus.game_won.connect(_fit_win_summary)
	CoinWallet.coins_changed.connect(_on_wallet_changed)
	# Static audit 2026-09-08: every screen's shared "Close" button was
	# built once in _build_screen() and never retranslated (screens
	# themselves are cached, never rebuilt, so a language change while a
	# screen was closed left its close button stale next time it opened).
	# Screens without a close button hold null (a placeholder Button.new()
	# never entered the tree and leaked at exit with its theme styles).
	LocalizationManager.language_changed.connect(func(_l: String) -> void:
		for d in _screen_data.values():
			var btn: Button = d.get("close_btn")
			if btn:
				btn.text = LocalizationManager.t("BTN_CLOSE")
		if GameManager.is_dead():
			_show_death_outcome()
		elif GameManager.is_win():
			_fit_win_summary.call_deferred()
		if _active_screen in ["Shop", "Saves"]:
			_populate_screen(_active_screen))

func _on_game_state_changed(state: int) -> void:
	if state not in [GameManager.GameState.DEAD, GameManager.GameState.WIN]:
		return
	# A live shop or journal can still be open when the player dies.
	if is_any_open():
		hide_all()
	for id: StringName in UIManager._open_blocking.duplicate():
		if id != &"death" and id != &"win" and UIManager.SCREENS.has(id):
			UIManager.close(id, true)
	if state == GameManager.GameState.DEAD:
		_show_death_outcome()


func _fit_win_summary() -> void:
	var win := UIManager._cache.get(&"win") as Control
	if not is_instance_valid(win) or not win.is_visible_in_tree():
		return
	# The terminal layout wraps nested labels. A shrink-to-content medal
	# would therefore put each letter on its own line and bury the actions.
	var badge := win.get("_medal") as SpeedrunBadge
	badge._label.size_flags_horizontal = Control.SIZE_EXPAND_FILL


# Both loss endings use the retry screen. Keep the cause, run summary and
# buttons together with the resolved outcome instead of opening a second modal.
func _show_death_outcome() -> void:
	var death := UIManager._cache.get(&"death") as Control
	if not is_instance_valid(death) or not death.is_visible_in_tree():
		return
	var actions := death.find_child("EndingActions", true, false) as BoxContainer
	if actions == null:
		return
	var column := actions.get_parent_control()
	var outcome := column.get_node_or_null("DeathOutcome") as Label
	if outcome == null:
		outcome = Label.new()
		outcome.name = &"DeathOutcome"
		outcome.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		outcome.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI)
		outcome.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_BODY)
		column.add_child(outcome)
		column.move_child(outcome, actions.get_index())
	var entry := EndingsManager.get_ending_data()
	outcome.visible = not entry.is_empty()
	if outcome.visible:
		_TERMINAL_LAYOUT.set_ending(death, EndingsManager.get_ending())
		outcome.text = "%s  ·  %s" % [entry.title, entry.description]


func _build_menu_bg() -> void:
	var bg_full := ColorRect.new()
	bg_full.name = "MenuBG"
	bg_full.color = Color(0.0235294, 0.0588235, 0.0745098, 1.0)
	bg_full.mouse_filter = Control.MOUSE_FILTER_STOP
	bg_full.visible = false
	add_child(bg_full)
	bg_full.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func is_any_open() -> bool:
	return _active_screen != ""

func _build_all_screens() -> void:
	for screen_name: String in SCREEN_LIST:
		_build_screen(screen_name)

func _build_screen(screen_name: String) -> void:
	var vp := get_viewport().get_visible_rect().size
	var underlay := ColorRect.new()
	underlay.color = Color(0.0235294, 0.0588235, 0.0745098, 0.0)
	underlay.size = vp
	underlay.mouse_filter = Control.MOUSE_FILTER_STOP
	underlay.name = screen_name
	underlay.visible = false
	add_child(underlay)
	var card_w: float = 560.0
	var card_h: float = vp.y * 0.7
	card_h = clampf(card_h, 300, 520)
	if screen_name == "FlashlightUpgrade":
		card_w = minf(1160.0, vp.x - 48.0)
		card_h = minf(696.0, vp.y - 24.0)
	elif screen_name == "Saves":
		card_w = minf(864.0, vp.x - 48.0)
		card_h = minf(552.0, vp.y - 48.0)
	if screen_name == "Shop":
		var shop_size: Vector2 = _SHOP_LAYOUT.extent(vp)
		card_w = shop_size.x
		card_h = shop_size.y
	var card := ColorRect.new()
	card.color = PANEL_COLOR
	card.size = Vector2(card_w, card_h)
	card.position = Vector2(vp.x / 2.0 - card_w / 2.0, vp.y / 2.0 - card_h / 2.0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.name = screen_name + "_Card"
	card.visible = false
	add_child(card)
	var border := ColorRect.new()
	border.color = Color.TRANSPARENT
	border.size = Vector2(card_w + 4, card_h + 4)
	border.position = Vector2(-2, -2)
	border.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_child(border)
	var inner := ColorRect.new()
	inner.color = Color.TRANSPARENT
	# the panel fills the card inside an even 2 px brass frame (at 1 px in, 2 px short, the frame was 1 px on two sides and 5 on the others)
	inner.size = Vector2(card_w, card_h)
	inner.position = Vector2(2, 2)
	inner.mouse_filter = Control.MOUSE_FILTER_PASS
	border.add_child(inner)
	_apply_card_bg_v2(inner, screen_name, card_w, card_h)
	var header_line := ColorRect.new()
	header_line.color = ThemeProvider.COLOR_SODIUM if screen_name == "Shop" else BRASS
	header_line.size = Vector2(card_w - 4, 2)
	header_line.position = Vector2(2, 46)
	card.add_child(header_line)
	header_line.hide()
	var title_lbl := Label.new()
	title_lbl.name = "Title"
	title_lbl.size = Vector2(card_w - 40, 36)
	title_lbl.position = Vector2(20, 8)
	title_lbl.add_theme_color_override("font_color", BONE_TEXT)
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_font_override("font", ThemeProvider.heading_font())
	_apply_outline(title_lbl)
	card.add_child(title_lbl)
	underlay.color = UnslopThemeStyler.UIWindowFrame.BACKDROP
	card.theme = CraftThemeBridge.build(screen_name == "Shop")
	card.pivot_offset = card.size * 0.5
	UnslopThemeStyler.UIWindowFrame.apply(card, title_lbl)
	var content := ColorRect.new()
	content.color = Color(0, 0, 0, 0)
	content.size = Vector2(card_w - 40, card_h - 100)
	content.position = Vector2(20, 56)
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	content.name = "Content"
	card.add_child(content)
	var exempt_close := ["MainMenu", "Loading", "Death", "Victory", "ControlsTouch", "Weather", "StoryScene", "FinalNight"]
	var close_btn: Button = null
	if not screen_name in exempt_close:
		close_btn = _make_btn(LocalizationManager.t("BTN_CLOSE"), Vector2(card_w / 2.0 - 80, card_h - 58), Vector2(160, 48))
		CraftThemeBridge.prepare_action(close_btn)
		close_btn.pressed.connect(_on_close)
		card.add_child(close_btn)
	_screen_data[screen_name] = {
		"underlay": underlay, "card": card, "content": content,
		"close_btn": close_btn, "title_lbl": title_lbl,
		"border": border, "inner": inner, "header_line": header_line,
	}
	if screen_name == "FlashlightUpgrade":
		_fit_flashlight_chrome(_screen_data[screen_name])

## V2 SKIN WIRING P4: card background art for the screens.gd-routed
## screens that got one (visual only - inserted as `inner`'s first child
## so it sits behind the existing header/title/content, same show/hide/
## fade already driven by card.modulate - no new logic).
const _CARD_BG_V2: Dictionary = {
	"Loading": "res://assets/textures/screens_v2/loading_street.webp",
	"PowerGrid": "res://assets/textures/maps_v2/grid_panel_512.webp",
}

const _SCREEN_ART := {
	"Death": "death_bg.webp",
	"Loading": "loading_bg.webp",
}

static func screen_art(screen_name: String, fallback: String) -> String:
	var path := "res://assets/textures/screens/%s" % _SCREEN_ART[screen_name]
	return path if ResourceLoader.exists(path) else fallback

func _apply_card_bg_v2(inner: ColorRect, screen_name: String, w: float, h: float) -> void:
	var path: String = _CARD_BG_V2.get(screen_name, "")
	if _SCREEN_ART.has(screen_name):
		path = screen_art(screen_name, path)
	if path == "" or not ResourceLoader.exists(path):
		return
	var bg := TextureRect.new()
	bg.texture = load(path)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.size = Vector2(w, h)
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(bg)

func _apply_outline(lbl: Label) -> void:
	lbl.add_theme_color_override("font_outline_color", OUTLINE_COLOR)
	lbl.add_theme_constant_override("outline_size", 2)
	lbl.add_theme_color_override("font_shadow_color", SHADOW_COLOR)
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)

func _add_btn(parent: Node, text: String, pos: Vector2, sz: Vector2, callback: Callable) -> Button:
	var btn := _make_btn(text, pos, sz)
	btn.pressed.connect(callback)
	parent.add_child(btn)
	return btn

func _make_btn(text: String, pos: Vector2, sz: Vector2) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.y = 48.0
	btn.size = sz
	btn.position = pos
	return btn

func show_screen(screen_name: String, from_pause: bool = false) -> void:
	if screen_name == _active_screen:
		return
	# Экраны, отданные UIManager, открываем у него, а не строим второй раз.
	if OWNED_BY_UI_MANAGER.has(screen_name):
		if screen_name == "PhotoMode":
			if not UIManager.is_hud_blocked() and not UIManager._photo.active:
				UIManager.toggle_photo()
			return
		if screen_name == "CityMap":
			var progression := get_tree().get_first_node_in_group(&"progressive_map")
			if progression != null:
				progression.open_full_map(1)
			return
		var id: StringName = UI_MANAGER_IDS.get(screen_name, &"")
		if id == &"pause" and GameManager.is_playing():
			GameManager.pause_game()
		if id != &"" and not UIManager._is_open(id):
			UIManager.open(id)
		return
	if not _screen_data.has(screen_name):
		hide_all()
		return
	_hide_cards()
	_return_to_pause = from_pause or _return_to_pause
	_active_screen = screen_name
	if not is_in_group(&"modal_screens"):
		add_to_group(&"modal_screens")
	EventBus.hud_visibility_changed.emit(false)
	var bg_node := find_child("MenuBG", true, false) as ColorRect
	if bg_node:
		bg_node.visible = screen_name != "Shop"
	var d: Dictionary = _screen_data[screen_name]
	if screen_name == "Shop":
		_SHOP_LAYOUT.fit(d, get_viewport().get_visible_rect().size)
	elif screen_name == "FlashlightUpgrade":
		_fit_flashlight_chrome(d)
	d.underlay.visible = true
	d.card.visible = true
	d.underlay.modulate = Color.WHITE
	d.card.modulate = Color.WHITE
	if screen_name != "Shop":
		d.card.scale = Vector2.ONE
	if not SettingsManager.get_setting("reduce_ui_motion", false):
		_opening = create_tween().set_parallel().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_opening.set_ignore_time_scale(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_opening.tween_property(d.underlay, "modulate:a", 1.0, 0.16).from(0.0)
		_opening.tween_property(d.card, "modulate:a", 1.0, 0.16).from(0.0)
		_opening.tween_property(d.card, "scale", d.card.scale, 0.16).from(d.card.scale * 0.98)
	_populate_screen(screen_name)
	if screen_name == "Shop":
		_shop_tab_buttons[_shop_tab].grab_focus()
	if screen_name == "Shop" and not d.card.has_meta(&"_sodium_styled"):
		d.card.set_meta(&"_sodium_styled", true)
		# The release skin supplies the border/hover states; the typeface stays
		# the bundled heading face so every locale keeps its glyphs.
		for node: Node in d.card.find_children("*", "Button", true, false):
			(node as Button).add_theme_font_override(&"font", ThemeProvider.heading_font())
	EventBus.ui_screen_opened.emit(screen_name)

func _fit_flashlight_chrome(d: Dictionary) -> void:
	if d.is_empty():
		return
	var card := d.get("card") as Control
	var title_lbl := d.get("title_lbl") as Label
	var close_btn := d.get("close_btn") as Button
	if card == null or close_btn == null:
		return
	var u_scale := _TERMINAL_LAYOUT.sheet_scale(get_viewport())
	var close_h := maxf(62.0, ceilf(51.0 * u_scale))
	var close_w := maxf(260.0, ceilf(160.0 * u_scale))
	if title_lbl != null:
		title_lbl.add_theme_font_size_override("font_size", maxi(28, ThemeProvider.size_step(18.0 * u_scale)))
	close_btn.add_theme_font_size_override("font_size", maxi(24, ThemeProvider.size_step(16.0 * u_scale)))
	close_btn.size = Vector2(close_w, close_h)
	close_btn.custom_minimum_size = Vector2(close_w, close_h)
	close_btn.position = Vector2((card.size.x - close_w) * 0.5, card.size.y - close_h - 8.0)

func _on_viewport_resized() -> void:
	var vp := get_viewport().get_visible_rect().size
	for d: Dictionary in _screen_data.values():
		d.underlay.size = vp
		d.card.position = ((vp - d.card.size) * 0.5).round()
	if _screen_data.has("FlashlightUpgrade"):
		_fit_flashlight_chrome(_screen_data["FlashlightUpgrade"])
		if _active_screen == "FlashlightUpgrade":
			_populate_screen("FlashlightUpgrade")
	if _screen_data.has("Shop"):
		_SHOP_LAYOUT.fit(_screen_data["Shop"], vp)
		if _active_screen == "Shop":
			_populate_screen("Shop")

func hide_all() -> void:
	if not is_any_open():
		return
	_hide_cards()
	_active_screen = ""
	remove_from_group(&"modal_screens")
	var reopen_pause := _return_to_pause and GameManager.is_paused()
	_return_to_pause = false
	if reopen_pause:
		UIManager.open(&"pause")
	else:
		UIManager.restore_hud()
	EventBus.ui_screen_closed.emit("all")

func _stop_motion() -> void:
	if is_instance_valid(_opening):
		_opening.kill()
		_opening = null
	if is_instance_valid(_loading):
		_loading.kill()
		_loading = null

func _exit_tree() -> void:
	_stop_motion()
	if is_any_open():
		# The scene went away under an open card: the autoloads still hold the HUD hidden and the mix ducked.
		_active_screen = ""
		if is_instance_valid(EventBus) and is_instance_valid(UIManager):
			EventBus.ui_screen_closed.emit("all")
			UIManager.call_deferred(&"restore_hud")

func _hide_cards() -> void:
	_stop_motion()
	var bg_node := find_child("MenuBG", true, false) as ColorRect
	if bg_node:
		bg_node.visible = false
	for d in _screen_data.values():
		d.underlay.visible = false
		d.card.visible = false

func _populate_screen(screen_name: String) -> void:
	# .get(screen_name) with no default returns null -> `null as Dictionary` -> a
	# typed-assign error. Default to {} and test emptiness instead.
	var d: Dictionary = _screen_data.get(screen_name, {})
	if d.is_empty(): return
	var content: ColorRect = d.content
	var card: ColorRect = d.card
	var cw := card.size.x
	var ch := card.size.y
	d.title_lbl.text = _title_for(screen_name)
	if screen_name == "Loading" and is_instance_valid(_loading):
		_loading.kill()
	for child in card.get_children():
		if child is Button and child != d.close_btn:
			child.queue_free()
	if content:
		for c in content.get_children():
			content.remove_child(c)
			c.queue_free()
	match screen_name:
		"Loading":
			build_Loading(content, card, cw, ch, d)
		"Shop":
			build_Shop(content, card, cw, ch)
		"Saves":
			build_Saves(content, card, cw, ch)
		"Bestiary":
			build_Bestiary(content, card, cw, ch)
		"FlashlightUpgrade":
			build_FlashlightUpgrade(content, card, cw, ch)
		"ControlsTouch":
			build_ControlsTouch(content, card, cw, ch)
		"Weather":
			build_Weather(content, card, cw, ch)
		"PuzzleCables":
			build_PuzzleCables(content, card, cw, ch)
		"Radio":
			build_Radio(content, card, cw, ch)
		"StoryScene":
			build_StoryScene(card, cw, ch, d)
		"FinalNight":
			build_FinalNight(content, card, cw, ch, d)
		"PowerGrid":
			build_PowerGrid(content, card, cw, ch)
		"Events":
			build_Events(content, card, cw, ch)
func _title_for(screen_name: String) -> String:
	var t := {
		"Pause": tr("SETTINGS_GAME"), "Settings": tr("SETTINGS_GAME"), "Inventory": tr("INV_WEIGHT"),
		"CityMap": tr("MAP_TITLE"), "Journal": tr("JOURNAL_TAB_QUESTS"), "Achievements": tr("ACHIEVEMENTS_TITLE"),
		"Stats": tr("STATS_TITLE"), "Shop": tr("SHOP_COINS"), "Death": "",
		"Victory": tr("VICTORY_TITLE"), "Saves": tr("SAVE_SLOT"), "Loading": "",
		"MainMenu": "", "Bestiary": tr("BESTIARY_TITLE"), "Character": tr("CHAR_STATS"),
		"FlashlightUpgrade": tr("CRAFT_UPGRADE"),
		"ControlsTouch": tr("SETTINGS_CONTROLS"), "Weather": tr("WEATHER_RAIN"), "Workbench": tr("WORKBENCH_TITLE"),
		"PuzzleCables": tr("CABLE_PUZZLE"), "Radio": tr("RADIO_CHANNELS"), "StoryScene": tr("DIALOG_SKIP"),
		"FinalNight": tr("FINAL_NIGHT_TITLE"), "PowerGrid": tr("POWER_GRID_TITLE"), "Events": tr("EVENTS_TITLE"),
	}
	return t.get(screen_name, screen_name)

func build_Loading(content: ColorRect, card: ColorRect, cw: float, ch: float, d: Dictionary) -> void:
	var load_title := Label.new()
	load_title.text = LocalizationManager.t("SCR_ZAGRUZKA_0")
	load_title.size = Vector2(content.size.x, 24)
	load_title.position = Vector2(0, 10)
	load_title.add_theme_color_override("font_color", BONE_TEXT)
	load_title.add_theme_font_size_override("font_size", 16)
	load_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_apply_outline(load_title)
	content.add_child(load_title)
	var bar_bg := ColorRect.new()
	bar_bg.color = INSET_FILL
	bar_bg.size = Vector2(200, 8)
	bar_bg.position = Vector2(content.size.x / 2.0 - 100, 44)
	content.add_child(bar_bg)
	var bar_fill := ColorRect.new()
	bar_fill.color = BRASS
	bar_fill.size = Vector2(0, 8)
	bar_fill.position = Vector2(content.size.x / 2.0 - 100, 44)
	content.add_child(bar_fill)
	var tip_data := [
		LocalizationManager.t("SCR_SVET_NE_TOLKO_ZASCHISCHAET_VAS_OT_MONSTROV_N"),
		LocalizationManager.t("SCR_CHEM_BOLSHE_SVETA_TEM_MENSHE_MONSTROV"),
		LocalizationManager.t("SCR_TISHINA_TVOY_SOYUZNIK_V_TEMNOTE"),
	]
	var tip_lbl := Label.new()
	tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_lbl.size = Vector2(content.size.x - 40, 60)
	tip_lbl.position = Vector2(20, 70)
	tip_lbl.add_theme_color_override("font_color", STEEL_TEXT)
	tip_lbl.add_theme_font_size_override("font_size", 11)
	tip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_apply_outline(tip_lbl)
	content.add_child(tip_lbl)
	_loading = bar_fill.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_loading.tween_method(func(v):
		bar_fill.size.x = v * 200
		load_title.text = LocalizationManager.t("SCR_ZAGRUZKA") + str(int(v * 100)) + "%"
	, 0.0, 1.0, 1.4)
	# Loading lasts 1.4 s. A looping 4 s tip timer outlived the card and
	# targeted freed labels on the next open. Rotate once per visit instead.
	tip_lbl.text = tip_data.pick_random()
	_loading.tween_callback(_on_loading_done)

func build_Shop(content: ColorRect, card: ColorRect, cw: float, ch: float) -> void:
	_populate_shop(content, card)

func _save_slot(slot: int) -> void:
	if not SaveSystem.save_slot(slot):
		_show_toast(LocalizationManager.t("SAVE_FAILED_STORAGE"))
		return
	_show_toast(LocalizationManager.t("SCR_SOHRANENO"))
	EventBus.game_saved.emit()
	_populate_screen.call_deferred("Saves")

func _load_slot(slot: int) -> void:
	if not GameManager.continue_slot(slot):
		_show_toast(LocalizationManager.t("LOAD_FAILED"))
		return
	hide_all()
	Routes.restart_game()

func _delete_slot(slot: int) -> void:
	if SaveSystem.delete_slot(slot):
		_show_toast(LocalizationManager.t("SCR_UDALENO"))
	_populate_screen.call_deferred("Saves")

func build_Saves(content: ColorRect, _card: ColorRect, _cw: float, _ch: float) -> void:
	var rows := VBoxContainer.new()
	rows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rows.offset_bottom = -24
	rows.add_theme_constant_override("separation", 12)
	content.add_child(rows)
	for slot in range(1, 4):
		var entry := SaveSlotEntry.new()
		entry.size_flags_vertical = Control.SIZE_EXPAND_FILL
		rows.add_child(entry)
		entry.load_requested.connect(_load_slot)
		entry.save_requested.connect(_save_slot)
		entry.delete_requested.connect(_delete_slot)
		entry.setup(slot)

func build_Bestiary(content: ColorRect, card: ColorRect, cw: float, ch: float) -> void:
	var creatures := [
		{"id": "Shadow", "desc": LocalizationManager.t("SCR_BYSTRYY_I_SKRYTNYY_AKTIVNO_REAGIRUET_NA_SVET"), "health": 60, "speed": 90, "weakness": LocalizationManager.t("SCR_SVET"), "met": 7, "total": 15},
		{"id": "Crawler", "desc": LocalizationManager.t("SCR_PEREDVIGAETSYA_NA_CHETYREH_KONECHNOSTYAH_POY"), "health": 40, "speed": 70, "weakness": LocalizationManager.t("SCR_SVET"), "met": 5, "total": 12},
		{"id": "Watcher", "desc": LocalizationManager.t("SCR_VYSOKIY_HUDOY_NABLYUDAET_IZDALEKA_ATAKUET_PR"), "health": 80, "speed": 50, "weakness": LocalizationManager.t("SCR_SVET"), "met": 4, "total": 10},
		{"id": "Hunter", "desc": LocalizationManager.t("SCR_CELENAPRAVLENNO_PRESLEDUET_ZHERTVU_REAGIRUET"), "health": 100, "speed": 75, "weakness": LocalizationManager.t("SCR_SVET"), "met": 3, "total": 8},
		{"id": "Destroyer", "desc": LocalizationManager.t("SCR_MASSIVNAYA_NEUYAZVIMAYA_MASHINA_RAZRUSHENIYA"), "health": 200, "speed": 30, "weakness": LocalizationManager.t("SCR_SVET"), "met": 1, "total": 3},
		{"id": "Boss", "desc": LocalizationManager.t("SCR_FINALNYY_PROTIVNIK_VSTRECHAETSYA_V_CENTRE_EL"), "health": 500, "speed": 60, "weakness": LocalizationManager.t("SCR_SVET"), "met": 0, "total": 1},
	]
	var scroll := ScrollContainer.new()
	scroll.size = Vector2(content.size.x, content.size.y)
	scroll.position = Vector2(0, 0)
	content.add_child(scroll)
	var vbox := VBoxContainer.new()
	vbox.size = Vector2(scroll.size.x, creatures.size() * 110)
	scroll.add_child(vbox)
	for c in creatures:
		var frame := ColorRect.new()
		frame.color = PANEL_COLOR
		frame.size = Vector2(vbox.size.x - 10, 100)
		vbox.add_child(frame)
		var silhouette := ColorRect.new()
		silhouette.color = INSET_FILL
		silhouette.size = Vector2(64, 80)
		silhouette.position = Vector2(8, 10)
		frame.add_child(silhouette)
		var eye := ColorRect.new()
		eye.color = EMPER
		eye.size = Vector2(12, 6)
		eye.position = Vector2(26, 38)
		silhouette.add_child(eye)
		var name_lbl := Label.new()
		name_lbl.text = c.id
		name_lbl.size = Vector2(200, 22)
		name_lbl.position = Vector2(82, 6)
		name_lbl.add_theme_color_override("font_color", BONE_TEXT)
		name_lbl.add_theme_font_size_override("font_size", 14)
		_apply_outline(name_lbl)
		frame.add_child(name_lbl)
		var desc_lbl := Label.new()
		desc_lbl.text = c.desc
		desc_lbl.size = Vector2(vbox.size.x - 100, 36)
		desc_lbl.position = Vector2(82, 30)
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_color_override("font_color", STEEL_TEXT)
		desc_lbl.add_theme_font_size_override("font_size", 9)
		frame.add_child(desc_lbl)
		var stats_lbl := Label.new()
		stats_lbl.text = LocalizationManager.t("SCR_ZDOROVE_D_SKOROST_D_SLABYE_STORONY_S_VSTRECH") % [c.health, c.speed, c.weakness, c.met, c.total]
		stats_lbl.size = Vector2(vbox.size.x - 100, 18)
		stats_lbl.position = Vector2(82, 72)
		stats_lbl.add_theme_color_override("font_color", BRASS_DIM)
		stats_lbl.add_theme_font_size_override("font_size", 8)
		frame.add_child(stats_lbl)

func build_FlashlightUpgrade(content: ColorRect, card: ColorRect, cw: float, ch: float) -> void:
	# Раньше здесь были шесть выдуманных строк с уровнями вида 3/5: экран
	# не имел отношения к настоящим улучшениям и кнопка ничего не покупала.
	# Теперь список строится из FlashlightUpgradeManager (5 веток), а кнопка
	# рядом с веткой действительно тратит монеты и повышает уровень.
	for c in content.get_children():
		content.remove_child(c)
		c.queue_free()
	var branches: Array = FlashlightUpgradeManager.get_all_data()
	var step := (content.size.y - 76.0) / maxf(1.0, branches.size())  # a row as tall as a finger is wide, also on a small phone
	var wide := (content.size.x - 200.0) / 672.0  # the columns share the width that the torch leaves
	var tall := step - 10.0
	var torch := _ITEM_ICONS.lit(&"flashlight", 176.0)
	torch.size = Vector2(176, 176)
	torch.position = Vector2(content.size.x - 178, 44)
	content.add_child(torch)
	var coins_lbl := Label.new()
	coins_lbl.text = LocalizationManager.tf("COINS_AMOUNT", [CoinWallet.get_coins()])
	coins_lbl.size = Vector2(172, 32)
	coins_lbl.position = Vector2(content.size.x - 177, 4)
	coins_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	coins_lbl.add_theme_color_override("font_color", BRASS)
	coins_lbl.add_theme_font_size_override("font_size", 24)
	_apply_outline(coins_lbl)
	content.add_child(coins_lbl)
	for i in branches.size():
		var b: Dictionary = branches[i]
		var py := 6.0 + i * step
		var lbl := Label.new()
		lbl.text = String(b["name"])
		lbl.size = Vector2(maxf(200.0, 204.0 * wide), tall)
		lbl.position = Vector2(88, py)
		var art := _ITEM_ICONS.lit([&"icon_lamp", &"scope_lens", &"repair_kit", &"flashlight", &"icon_battery"][i % 5], 44.0)
		art.position = Vector2(4, py + (tall - 72.0) * 0.5)
		art.size = Vector2(72, 72)
		content.add_child(art)
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_color_override("font_color", BONE_TEXT)
		lbl.add_theme_font_size_override("font_size", 28)
		_apply_outline(lbl)
		content.add_child(lbl)
		var lvl: int = int(b["level"])
		var mx: int = maxi(1, int(b["max"]))
		for cell in mx:  # one glass cell a level, lit from inside once it is paid for
			var glass := Panel.new()
			var skin := StyleBoxFlat.new()
			skin.bg_color = ThemeProvider.COLOR_SODIUM if cell < lvl else Color(UnslopThemeStyler.COAL, 0.95)
			skin.border_color = Color(1.0, 0.86, 0.58) if cell < lvl else Color(UnslopThemeStyler.EDGE, 0.9)
			skin.set_border_width_all(1)
			skin.set_corner_radius_all(3)
			if cell < lvl:
				skin.shadow_color = Color(ThemeProvider.COLOR_SODIUM, 0.35)
				skin.shadow_size = 6
			glass.add_theme_stylebox_override("panel", skin)
			glass.size = Vector2(190.0 / mx - 6.0, 18)
			glass.position = Vector2(100.0 + 196.0 * wide + cell * 190.0 / mx, py + tall * 0.5 - 9.0)
			glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
			content.add_child(glass)
		var level_lbl := Label.new()
		level_lbl.text = "%d/%d" % [lvl, mx]
		level_lbl.size = Vector2(56, tall)
		level_lbl.position = Vector2(304.0 + 196.0 * wide, py)
		level_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		level_lbl.add_theme_color_override("font_color", BRASS)
		level_lbl.add_theme_font_size_override("font_size", 28)
		content.add_child(level_lbl)
		var can_buy: bool = bool(b["can_buy"])
		var cost: int = int(b["cost"])
		var coins_now: int = CoinWallet.get_coins()
		var affordable: bool = can_buy and coins_now >= cost
		# C50-UI-02 / C50-UI-03: Physical >= 51 px CTAs, explicit before->after stats & Buy/shortfall copy.
		var u_sc := _TERMINAL_LAYOUT.sheet_scale(get_viewport())
		var cur_bonus: float = float(b.get("bonus", 0.0))
		var lvl_next := mini(lvl + 1, mx)
		var bonuses_arr: Array = FlashlightUpgradeManager.LEVEL_BONUSES.get(String(b["id"]), [])
		var next_bonus: float = float(bonuses_arr[lvl_next - 1]) if lvl_next > 0 and lvl_next <= bonuses_arr.size() else cur_bonus
		var unit_str := ""
		var cur_txt := ""
		var next_txt := ""
		match String(b["id"]):
			"brightness", "battery":
				cur_txt = "+%d%%" % roundi(cur_bonus * 100.0)
				next_txt = "+%d%%" % roundi(next_bonus * 100.0)
			"range":
				unit_str = "м" if LocalizationManager.current_lang == "ru" else "m"
				cur_txt = "+%.1f %s" % [cur_bonus, unit_str]
				next_txt = "+%.1f %s" % [next_bonus, unit_str]
			"angle":
				cur_txt = "+%d°" % roundi(cur_bonus)
				next_txt = "+%d°" % roundi(next_bonus)
			"stability":
				cur_txt = "-%d%%" % roundi(cur_bonus * 100.0)
				next_txt = "-%d%%" % roundi(next_bonus * 100.0)
		var delta_line := ("%s -> %s" % [cur_txt, next_txt]) if can_buy else cur_txt
		var desc_txt := String(b.get("desc", ""))
		lbl.text = "%s\n(%s)" % [String(b["name"]), delta_line]
		lbl.tooltip_text = desc_txt
		lbl.add_theme_font_size_override("font_size", 22 if tall >= 76.0 else 18)
		var is_ru := LocalizationManager.current_lang == "ru"
		var caption: String = (("Купить %d ¤" if is_ru else "Buy %d ¤") % cost) if affordable else ((("Нужно %d ¤" if is_ru else "Need %d ¤") % cost) if can_buy else LocalizationManager.t("UPG_MAXED"))
		var branch_id: String = String(b["id"])
		var cta_h := maxf(52.0, maxf(tall, ceilf(51.0 * u_sc)))
		var btn_pos := Vector2(372.0 + 196.0 * wide, py - maxf(0.0, (cta_h - tall) * 0.5))
		var btn_size := Vector2(maxf(140.0, content.size.x - 200.0 - btn_pos.x), cta_h)
		if can_buy:
			var buy := _add_btn(content, caption, btn_pos, btn_size, func() -> void:
				if FlashlightUpgradeManager.try_purchase(branch_id):
					_show_toast(LocalizationManager.t("SCR_ULUCHSHENIE_PRIMENENO"))
					call_deferred("build_FlashlightUpgrade", content, card, cw, ch)
				else:
					_show_toast(LocalizationManager.t("NOT_ENOUGH_COINS"))
			)
			buy.disabled = not affordable
			buy.add_theme_font_size_override("font_size", maxi(22, ThemeProvider.size_step(16.0 * u_sc)))
		else:
			var maxed := Label.new()
			maxed.text = caption
			maxed.size = btn_size
			maxed.position = btn_pos
			maxed.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			maxed.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			maxed.add_theme_color_override("font_color", BRASS)
			maxed.add_theme_font_size_override("font_size", 28)
			content.add_child(maxed)
	var hint := Label.new()
	hint.text = LocalizationManager.t("UPG_HINT")
	hint.size = Vector2(content.size.x - 10, 34)
	hint.position = Vector2(5, content.size.y - 54)
	hint.add_theme_color_override("font_color", BONE_TEXT)
	hint.add_theme_font_size_override("font_size", 20)
	_apply_outline(hint)
	content.add_child(hint)

func build_ControlsTouch(content: ColorRect, card: ColorRect, cw: float, ch: float) -> void:
	var phone_frame := ColorRect.new()
	phone_frame.color = PANEL_EDGE
	phone_frame.size = Vector2(120, 200)
	phone_frame.position = Vector2(10, 10)
	content.add_child(phone_frame)
	var screen := ColorRect.new()
	screen.color = PANEL_COLOR
	screen.size = Vector2(108, 188)
	screen.position = Vector2(6, 6)
	phone_frame.add_child(screen)
	var screen_lbl := Label.new()
	screen_lbl.text = LocalizationManager.t("SCR_TELEFON")
	screen_lbl.size = Vector2(108, 20)
	screen_lbl.position = Vector2(0, 84)
	screen_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen_lbl.add_theme_color_override("font_color", BRASS_DIM)
	screen_lbl.add_theme_font_size_override("font_size", 10)
	screen.add_child(screen_lbl)
	var controls := [
		{"label": LocalizationManager.t("SCR_FONARIK"), "value": LocalizationManager.t("SCR_DEYSTVIE")},
		{"label": LocalizationManager.t("SCR_DEYSTVIE"), "value": LocalizationManager.t("SCR_STOYKA")},
		{"label": LocalizationManager.t("SCR_POGODA"), "value": LocalizationManager.t("SCR_DEN")},
		{"label": LocalizationManager.t("SCR_UGOL_KAMERY"), "value": "45°"},
		{"label": LocalizationManager.t("SCR_FILTR"), "value": LocalizationManager.t("SCR_AVTO")},
	]
	var cx := 145.0
	var cy := 10.0
	for i in controls.size():
		var lbl := Label.new()
		lbl.text = controls[i].label
		lbl.size = Vector2(100, 18)
		lbl.position = Vector2(cx, cy + i * 26)
		lbl.add_theme_color_override("font_color", STEEL_TEXT)
		lbl.add_theme_font_size_override("font_size", 10)
		content.add_child(lbl)
		var val := Label.new()
		val.text = controls[i].value
		val.size = Vector2(80, 18)
		val.position = Vector2(cx + 105, cy + i * 26)
		val.add_theme_color_override("font_color", BRASS_DIM)
		val.add_theme_font_size_override("font_size", 10)
		content.add_child(val)
	var tip := Label.new()
	tip.text = LocalizationManager.t("SCR_SOVET_NASTROYTE_RASPOLOZHENIE_KNOPOK")
	tip.size = Vector2(content.size.x - 10, 18)
	tip.position = Vector2(5, content.size.y - 24)
	tip.add_theme_color_override("font_color", STEEL_TEXT)
	tip.add_theme_font_size_override("font_size", 9)
	content.add_child(tip)

func build_Weather(content: ColorRect, card: ColorRect, cw: float, ch: float) -> void:
	var weathers := [
		{"name": LocalizationManager.t("SCR_DOZHD"), "effect": LocalizationManager.t("SCR_UMENSHAET_VIDIMOST_UVELICHIVAET_SHUM")},
		{"name": LocalizationManager.t("SCR_TUMAN"), "effect": LocalizationManager.t("SCR_SILNO_SNIZHAET_VIDIMOST")},
		{"name": LocalizationManager.t("SCR_GROZA"), "effect": LocalizationManager.t("SCR_MOLNII_PRIVLEKAYUT_MONSTROV")},
		{"name": LocalizationManager.t("SCR_VETER"), "effect": LocalizationManager.t("SCR_UVELICHIVAET_UROVEN_SHUMA")},
	]
	var card_w := (content.size.x - 20) / 2.0
	var card_h := (content.size.y - 10) / 2.0
	for i in weathers.size():
		var col := i % 2
		var row := i / 2
		var cx := 5 + col * (card_w + 10)
		var cy := 5 + row * (card_h + 10)
		var frame := ColorRect.new()
		frame.color = PANEL_COLOR
		frame.size = Vector2(card_w, card_h)
		frame.position = Vector2(cx, cy)
		content.add_child(frame)
		var name_lbl := Label.new()
		name_lbl.text = weathers[i].name
		name_lbl.size = Vector2(card_w, 24)
		name_lbl.position = Vector2(0, 8)
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.add_theme_color_override("font_color", BONE_TEXT)
		name_lbl.add_theme_font_size_override("font_size", 16)
		_apply_outline(name_lbl)
		frame.add_child(name_lbl)
		var effect_lbl := Label.new()
		effect_lbl.text = weathers[i].effect
		effect_lbl.size = Vector2(card_w - 20, 36)
		effect_lbl.position = Vector2(10, 40)
		effect_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		effect_lbl.add_theme_color_override("font_color", STEEL_TEXT)
		effect_lbl.add_theme_font_size_override("font_size", 10)
		effect_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		frame.add_child(effect_lbl)

func build_PuzzleCables(content: ColorRect, card: ColorRect, cw: float, ch: float) -> void:
	var puzzle_script := load("res://scripts/ui/puzzle_cables.gd")
	if not puzzle_script:
		_show_toast(LocalizationManager.t("LOAD_FAILED"))
		return
	var puzzle := Control.new()
	puzzle.set_script(puzzle_script)
	puzzle.size = Vector2(content.size.x, content.size.y - 76)
	content.add_child(puzzle)
	puzzle.puzzle_solved.connect(func():
		_show_toast(tr("CABLE_SUCCESS"))
		var ps := get_tree().root.get_node_or_null("/root/PuzzleSystem")
		if ps and ps.has_method("mark_solved"):
			# WAVE 6 P3: was hardcoded "cables_suburb" - every district's
			# cable puzzle reported as suburb's regardless of which one
			# was actually started.
			var active_id: String = ps.get_active_puzzle() if ps.has_method("get_active_puzzle") else "cables_suburb"
			ps.mark_solved(active_id if active_id != "" else "cables_suburb")
			# WAVE 6 P3: q_connect_cables (INTERACT type, target "cable_node")
			# was permanently uncompletable - nothing ever emitted that
			# interaction. This is the actual solve event for the substation
			# cable box (scripts/world/cable_box_interactable.gd).
			if active_id == "fuse_substation":
				var qm := get_tree().root.get_node_or_null("/root/QuestManager")
				if qm and qm.has_method("complete_objective"):
					qm.complete_objective(&"q_connect_cables", &"", 1)
	)

	puzzle.puzzle_failed.connect(func():
		_show_toast(tr("CABLE_FAIL"))
	)

	var goal := Label.new()
	goal.text = tr("CABLE_PUZZLE")
	goal.size = Vector2(content.size.x - 84, 48)
	goal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	goal.position = Vector2(10, content.size.y - 68)
	goal.add_theme_color_override("font_color", STEEL_TEXT)
	goal.add_theme_font_size_override("font_size", 11)
	_apply_outline(goal)
	content.add_child(goal)
	var hint_btn := Button.new()
	hint_btn.text = "?"
	hint_btn.size = Vector2(56, 48)
	hint_btn.position = Vector2(content.size.x - 64, content.size.y - 68)
	content.add_child(hint_btn)
	hint_btn.pressed.connect(func():
		var p = content.get_child(0)
		if p and p.has_method("show_hint"):
			p.show_hint()
	)

func build_Radio(content: ColorRect, card: ColorRect, cw: float, ch: float) -> void:
	var radio_script := load("res://scripts/ui/radio.gd")
	if not radio_script:
		_show_toast(LocalizationManager.t("LOAD_FAILED"))
		return
	var radio := Control.new()
	radio.set_script(radio_script)
	radio.size = Vector2(content.size.x, content.size.y - 10)
	content.add_child(radio)

func build_StoryScene(card: ColorRect, cw: float, ch: float, d: Dictionary) -> void:
	var content: ColorRect = d.content
	if content:
		content.queue_free()
		d.content = null
	var preview := ColorRect.new()
	preview.color = INSET_FILL
	preview.size = Vector2(cw - 40, ch - 120)
	preview.position = Vector2(20, 56)
	card.add_child(preview)
	var preview_lbl := Label.new()
	preview_lbl.text = LocalizationManager.t("SCR_SCENA")
	preview_lbl.size = Vector2(preview.size.x, 24)
	preview_lbl.position = Vector2(0, preview.size.y / 2.0 - 12)
	preview_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_lbl.add_theme_color_override("font_color", BRASS_DIM)
	preview_lbl.add_theme_font_size_override("font_size", 18)
	preview.add_child(preview_lbl)
	var dialog_bar := ColorRect.new()
	dialog_bar.color = PANEL_COLOR
	dialog_bar.size = Vector2(cw - 40, 56)
	dialog_bar.position = Vector2(20, preview.size.y + preview.position.y + 4)
	card.add_child(dialog_bar)
	var dialog_lbl := Label.new()
	dialog_lbl.text = LocalizationManager.t("SCR_NEIZVESTNYY_ONI_GOVORILI_CHTO_ETO_VREMENNO_C")
	dialog_lbl.size = Vector2(dialog_bar.size.x - 20, 44)
	dialog_lbl.position = Vector2(10, 6)
	dialog_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialog_lbl.add_theme_color_override("font_color", STEEL_TEXT)
	dialog_lbl.add_theme_font_size_override("font_size", 11)
	dialog_bar.add_child(dialog_lbl)
	# T3: this card used to print "SKIP [SPACE]" while no input handler skipped anything,
	# and nothing in the game ever shows the card (grep "StoryScene": only this file and
	# its own router table). The false promise is gone with the label; the dead card
	# branch itself is a post-release cleanup row in docs/RELEASE_GAP_FINAL.md.

func build_FinalNight(content: ColorRect, card: ColorRect, cw: float, ch: float, d: Dictionary) -> void:
	var header := Label.new()
	header.text = tr("FINAL_NIGHT_TITLE")
	header.size = Vector2(content.size.x, 24)
	header.position = Vector2(0, 10)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_color_override("font_color", BONE_TEXT)
	header.add_theme_font_size_override("font_size", 16)
	_apply_outline(header)
	content.add_child(header)
	var mission := Label.new()
	mission.text = tr("FINAL_NIGHT_DESC")
	mission.size = Vector2(content.size.x, 40)
	mission.position = Vector2(0, 44)
	mission.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mission.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mission.add_theme_color_override("font_color", STEEL_TEXT)
	mission.add_theme_font_size_override("font_size", 13)
	_apply_outline(mission)
	content.add_child(mission)
	var objective := Label.new()
	objective.text = tr("FINAL_NIGHT_OBJECTIVE")
	objective.size = Vector2(content.size.x, 20)
	objective.position = Vector2(0, content.size.y - 24)
	objective.add_theme_color_override("font_color", BRASS)
	objective.add_theme_font_size_override("font_size", 11)
	_apply_outline(objective)
	content.add_child(objective)
	if PowerGrid != null and PowerGrid.all_restored():
		EventBus.final_night_started.emit()

func build_PowerGrid(content: ColorRect, card: ColorRect, cw: float, ch: float) -> void:
	var substations := [
		{"name": LocalizationManager.t("SCR_PS_1"), "pos": Vector2(60, 120), "status": "green"},
		{"name": LocalizationManager.t("SCR_PS_2"), "pos": Vector2(180, 60), "status": "amber"},
		{"name": LocalizationManager.t("SCR_PS_3"), "pos": Vector2(180, 180), "status": "red"},
		{"name": LocalizationManager.t("SCR_PS_4"), "pos": Vector2(300, 100), "status": "amber"},
		{"name": LocalizationManager.t("SCR_PS_5"), "pos": Vector2(300, 200), "status": "green"},
		{"name": LocalizationManager.t("SCR_PS_6"), "pos": Vector2(400, 140), "status": "red"},
		{"name": LocalizationManager.t("SCR_PS_7"), "pos": Vector2(420, 50), "status": "green"},
		{"name": LocalizationManager.t("SCR_PS_8"), "pos": Vector2(460, 200), "status": "red"},
	]
	var lines := [[0,1],[0,2],[1,3],[2,3],[2,4],[3,5],[4,5],[1,6],[3,6],[5,7],[6,7]]
	for l in lines:
		var line := Line2D.new()
		line.add_point(substations[l[0]].pos)
		line.add_point(substations[l[1]].pos)
		line.width = 1.5
		line.default_color = BRASS_DIM
		content.add_child(line)
	for s in substations:
		var status_col := STAMINA_GREEN if s.status == "green" else (BRASS if s.status == "amber" else EMPER)
		var dot := ColorRect.new()
		dot.color = status_col
		dot.size = Vector2(14, 14)
		dot.position = s.pos - Vector2(7, 7)
		content.add_child(dot)
		var lbl := Label.new()
		lbl.text = s.name
		lbl.size = Vector2(50, 14)
		lbl.position = s.pos + Vector2(-18, 16)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_color_override("font_color", STEEL_TEXT)
		lbl.add_theme_font_size_override("font_size", 8)
		content.add_child(lbl)
	var voltage := Label.new()
	voltage.text = LocalizationManager.t("SCR_NAPRYAZHENIE_V_SETI_42")
	voltage.size = Vector2(content.size.x, 20)
	voltage.position = Vector2(10, 10)
	voltage.add_theme_color_override("font_color", BRASS)
	voltage.add_theme_font_size_override("font_size", 14)
	_apply_outline(voltage)
	content.add_child(voltage)
	var active := Label.new()
	active.text = LocalizationManager.t("SCR_AKTIVNYE_PODSTANCII_3_8")
	active.size = Vector2(content.size.x, 18)
	active.position = Vector2(10, 34)
	active.add_theme_color_override("font_color", STEEL_TEXT)
	active.add_theme_font_size_override("font_size", 11)
	content.add_child(active)
	var legend_y := content.size.y - 60
	var legend_items := [[LocalizationManager.t("SCR_AKTIVNA"), STAMINA_GREEN], [LocalizationManager.t("SCR_CHASTICHNO_2"), BRASS], [LocalizationManager.t("SCR_OTKLYUCHENA"), EMPER]]
	for i in legend_items.size():
		var dot := ColorRect.new()
		dot.color = legend_items[i][1]
		dot.size = Vector2(8, 8)
		dot.position = Vector2(10 + i * 110, legend_y)
		content.add_child(dot)
		var lbl := Label.new()
		lbl.text = legend_items[i][0]
		lbl.size = Vector2(100, 16)
		lbl.position = Vector2(22 + i * 110, legend_y)
		lbl.add_theme_color_override("font_color", STEEL_TEXT)
		lbl.add_theme_font_size_override("font_size", 9)
		content.add_child(lbl)

func build_Events(content: ColorRect, card: ColorRect, cw: float, ch: float) -> void:
	var weather_info := Label.new()
	weather_info.text = LocalizationManager.t("SCR_NOCH_DOZHD_TUMAN")
	weather_info.size = Vector2(content.size.x, 22)
	weather_info.position = Vector2(0, 5)
	weather_info.add_theme_color_override("font_color", BONE_TEXT)
	weather_info.add_theme_font_size_override("font_size", 14)
	_apply_outline(weather_info)
	content.add_child(weather_info)
	var events := [
		{"name": LocalizationManager.t("SCR_SIGNAL_BEDSTVIYA_S_KRYSHI"), "time": "00:12:34"},
		{"name": LocalizationManager.t("SCR_AVARIYA_NA_PODSTANCII"), "time": "01:45:10"},
		{"name": LocalizationManager.t("SCR_VNEZAPNOE_OTKLYUCHENIE_SVETA_V_PARKE"), "time": "02:20:05"},
	]
	var list_y := 36.0
	for e in events:
		var frame := ColorRect.new()
		frame.color = PANEL_COLOR
		frame.size = Vector2(content.size.x, 40)
		frame.position = Vector2(0, list_y)
		content.add_child(frame)
		var lbl := Label.new()
		lbl.text = e.name
		lbl.size = Vector2(content.size.x - 100, 22)
		lbl.position = Vector2(8, 4)
		lbl.add_theme_color_override("font_color", STEEL_TEXT)
		lbl.add_theme_font_size_override("font_size", 11)
		_apply_outline(lbl)
		frame.add_child(lbl)
		var timer_lbl := Label.new()
		timer_lbl.text = e.time
		timer_lbl.size = Vector2(90, 18)
		timer_lbl.position = Vector2(content.size.x - 98, 22)
		timer_lbl.add_theme_color_override("font_color", BRASS)
		timer_lbl.add_theme_font_size_override("font_size", 11)
		frame.add_child(timer_lbl)
		list_y += 46

## The Quartermaster terminal: three tabs over the supply manifest, a docked
## restore footer, and the close button below the card.
const SHOP_ROW := _SHOP_LAYOUT.ROW
## Owner canon 2026-12-10: gunmetal terminal chrome, brass edges, emerald owned.
const SHOP_VOID := UnslopThemeStyler.COAL
const SHOP_PANEL := UnslopThemeStyler.SLATE
const SHOP_PANEL_HI := UnslopThemeStyler.ELEVATED
const SHOP_EDGE := UnslopThemeStyler.EDGE
const SHOP_BRASS := UnslopThemeStyler.AMBER
const SHOP_BRASS_HI := UnslopThemeStyler.GOLD_HOT
const SHOP_BONE := UnslopThemeStyler.INK
const SHOP_STEEL := UnslopThemeStyler.MUTED
const SHOP_EMERALD := UnslopThemeStyler.EMERALD
## Upgrades borrow the pack icons; the four support SKUs carry their own WebP art.
const SHOP_ICON: Dictionary = {
	&"upgrade_flashlight_brightness": &"flashlight", &"upgrade_flashlight_battery": &"battery",
	&"upgrade_backpack_capacity": &"backpack", &"upgrade_backpack_slots": &"backpack", &"bundle_starter": &"medkit",
}
const SHOP_PATRON_IDS: Array[StringName] = [&"tls_supporter_lantern", &"tls_remove_ad_prompts"]
const SHOP_SUPPLY_IDS: Array[StringName] = [&"tls_supply_drop_small", &"tls_supply_drop_large"]

func _shop_benefit(it: ShopItem, owned: bool) -> String:
	match it.sku:
		"tls_supporter_lantern":
			return LocalizationManager.tf("SHOP_BENEFIT_TLS_SUPPORTER_LANTERN", [it.coins_granted])
		"tls_remove_ad_prompts":
			return LocalizationManager.t("SHOP_BENEFIT_TLS_REMOVE_AD_PROMPTS")
		"tls_supply_drop_small", "tls_supply_drop_large":
			return LocalizationManager.tf("SHOP_RESERVE_BENEFIT", [it.coins_granted])
	var benefit := LocalizationManager.name_for("SHOP_BENEFIT_", it.id, it.description)
	if it.kind == ShopItem.Kind.UPGRADE and not owned:
		benefit += _upgrade_preview(it.id)
	return benefit

func _upgrade_preview(id: StringName) -> String:
	var spec: Dictionary = UpgradeSystem.UPGRADE_TABLE.get(id, {})
	if spec.is_empty():
		return ""
	var delta := float(spec.delta)
	if spec.target == "inventory":
		var before := float(InventoryManager.stats.get(spec.field))
		var after := before + delta
		if spec.field == "base_slots":
			# Preserve any additional slots already granted by skills.
			before = InventoryManager.slots.size()
			return "\n" + LocalizationManager.tf("SHOP_PREVIEW_SLOTS", [before, maxf(before, after)])
		return "\n" + LocalizationManager.tf("SHOP_PREVIEW_WEIGHT", [before, after])

	# Show beam strength and drain relative to the unmodified flashlight.
	var player := get_tree().get_first_node_in_group("player")
	var live := player != null and player.has_method("refresh_shop_flashlight_upgrades")
	if spec.field == "energy_on":
		var beam := 1.0 + float(player.get("_flashlight_brightness_bonus")) if live else 1.0
		return "\n%d%% › %d%%" % [roundi(100 * beam), roundi(100 * beam * (1.0 + delta))]
	var flash := preload("res://data/balance/flashlight_stats.tres")
	var drain := 1.0 - float(player.get("_flashlight_drain_cut")) if live else 1.0
	var battery_mult := NewGamePlus.get_modifier_multiplier("battery")
	if live and battery_mult > 0.0:
		drain /= battery_mult
	var factor := (flash.drain_per_sec + delta) / flash.drain_per_sec
	return "\n%d%% › %d%%" % [roundi(100 * drain), roundi(100 * drain * factor)]


func _populate_shop(content: ColorRect, _card: ColorRect) -> void:
	var header := Label.new()
	header.text = LocalizationManager.t("SCR_MONETY_0")
	header.name = "ShopCoinHeader"
	_shop_coin_header = header
	content.add_child(header)
	header.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	header.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	if _screen_data.Shop.close_btn.position.y < content.position.y:
		header.offset_right = -_SHOP_LAYOUT.COMPACT_CLOSE_WIDTH - 16.0
	header.offset_top = 10.0 - content.position.y
	header.offset_bottom = 48.0 - content.position.y
	header.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var pill := StyleBoxFlat.new()
	pill.bg_color = ThemeProvider.COLOR_IRON
	pill.border_color = ThemeProvider.COLOR_AMBER_DIM
	pill.set_border_width_all(1)
	pill.set_corner_radius_all(3)
	pill.content_margin_left = 16
	pill.content_margin_right = 16
	header.add_theme_stylebox_override("normal", pill)
	header.theme_type_variation = &"MonoLabel"
	header.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	header.add_theme_font_size_override("font_size", 22)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_on_wallet_changed(CoinWallet.get_coins())
	_shop_prices.clear()
	_shop_tab_buttons.clear()
	var strip := HBoxContainer.new()
	strip.name = "ShopTabs"
	strip.add_theme_constant_override("separation", 8)
	content.add_child(strip)
	strip.position = Vector2(0, 0)
	strip.size = Vector2(content.size.x, _SHOP_LAYOUT.TAB_H)
	var tab_keys: Array[String] = ["SHOP_TAB_UPGRADES", "SHOP_TAB_PATRON", "SHOP_TAB_SUPPLY"]
	for i in range(tab_keys.size()):
		var btn := Button.new()
		btn.text = LocalizationManager.t(tab_keys[i])
		btn.flat = true
		btn.focus_mode = Control.FOCUS_ALL
		btn.custom_minimum_size = Vector2(0, _SHOP_LAYOUT.TAB_H - 3.0)
		btn.add_theme_font_override("font", ThemeProvider.heading_font())
		btn.add_theme_font_size_override("font_size", 18)
		btn.add_theme_color_override("font_color", SHOP_STEEL)
		btn.add_theme_color_override("font_hover_color", SHOP_BRASS_HI)
		btn.add_theme_color_override("font_pressed_color", SHOP_BRASS_HI)
		btn.pressed.connect(_on_shop_tab.bind(i))
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		strip.add_child(btn)
		_shop_tab_buttons.append(btn)
	var rule := ColorRect.new()
	rule.color = SHOP_EDGE
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(rule)
	rule.position = Vector2(0, _SHOP_LAYOUT.TAB_H - 1.0)
	rule.size = Vector2(content.size.x, 1)
	var scroll := ScrollContainer.new()
	scroll.name = "ShopScroll"
	scroll.follow_focus = true
	content.add_child(scroll)
	_shop_scroll = scroll
	# Play can disconnect without sending a new product list.
	var monitor := Timer.new()
	monitor.wait_time = 1.0
	monitor.autostart = true
	monitor.timeout.connect(_refresh_store_status)
	scroll.add_child(monitor)
	content.resized.connect(_fit_shop_rows)
	scroll.tree_exiting.connect(content.resized.disconnect.bind(_fit_shop_rows), CONNECT_ONE_SHOT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var grid_container := GridContainer.new()
	grid_container.name = "ShopGrid"
	grid_container.add_theme_constant_override("h_separation", 14)
	grid_container.add_theme_constant_override("v_separation", 12)
	grid_container.mouse_filter = Control.MOUSE_FILTER_PASS
	grid_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid_container)
	preload("res://scripts/ui/scroll_cue.gd").attach(scroll)
	_shop_grid = grid_container
	var note := Label.new()
	_shop_note = note
	note.add_theme_color_override("font_color", SHOP_STEEL)
	note.add_theme_font_size_override("font_size", 16)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.clip_text = false
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(note)
	note.text = LocalizationManager.t("SHOP_HONEST_NOTE")
	note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var restore := _make_btn(LocalizationManager.t("SHOP_RESTORE"), Vector2.ZERO, Vector2(_SHOP_LAYOUT.RESTORE_WIDTH, 48))
	_shop_restore = restore
	restore.name = "ShopRestore"
	restore.custom_minimum_size = Vector2(_SHOP_LAYOUT.RESTORE_WIDTH, 48.0)
	restore.add_theme_font_size_override("font_size", 16)
	restore.pressed.connect(_on_restore_purchases)
	content.add_child(restore)
	var fit_footer := func() -> void:
		var footer: float = maxf(_SHOP_LAYOUT.footer_height(content), 60.0)
		var note_w := maxf(180.0, content.size.x - restore.size.x - 16.0)
		note.size = Vector2(note_w, footer - 8.0)
		var need_h := maxf(footer - 8.0, note.get_minimum_size().y)
		var footer_y: float = content.size.y - (need_h + 8.0)
		note.position = Vector2(0, footer_y)
		note.size = Vector2(note_w, need_h)
		restore.position = Vector2(content.size.x - restore.size.x, footer_y + (need_h - restore.size.y) * 0.5)
		if is_instance_valid(_shop_scroll) and _shop_tab != 0:
			_shop_scroll.size = Vector2(content.size.x, maxf(0.0, footer_y - _shop_scroll.position.y - 6.0))
	content.resized.connect(fit_footer)
	restore.tree_exiting.connect(func() -> void: content.resized.disconnect(fit_footer), CONNECT_ONE_SHOT)
	fit_footer.call()
	_fill_shop_grid()
	_wire_billing()

func _shop_tab_items(tab: int) -> Array[ShopItem]:
	var out: Array[ShopItem] = []
	for it: ShopItem in ShopService.CATALOG:
		if it == null:
			continue
		var wanted: bool = false
		if tab == 0:
			wanted = String(it.id).begins_with("upgrade_")
		elif tab == 1:
			wanted = SHOP_PATRON_IDS.has(it.id)
		else:
			wanted = SHOP_SUPPLY_IDS.has(it.id)
		if wanted:
			out.append(it)
	return out

func _on_shop_tab(tab: int) -> void:
	if tab == _shop_tab:
		return
	_shop_tab = tab
	_shop_scroll.scroll_vertical = 0
	var shop_data: Dictionary = _screen_data.get("Shop", {})
	var host: Node = shop_data.get("content")
	if is_instance_valid(host):
		var old_toast := host.get_node_or_null("Toast")
		if old_toast != null:
			host.remove_child(old_toast)
			old_toast.queue_free()
	_fill_shop_grid()

var _shop_live := false

func _refresh_store_status() -> void:
	if _active_screen == "Shop" and _shop_tab != 0 and _shop_live != BillingService.is_live_store_ready():
		_fill_shop_grid()

func _fit_shop_rows() -> void:
	var size := _shop_scroll.get_parent_control().size
	var footer := 0.0
	if _shop_tab != 0:
		var note_h := maxf(_shop_note.size.y, _shop_note.get_minimum_size().y) if is_instance_valid(_shop_note) else 0.0
		var rest_h := _shop_restore.size.y if is_instance_valid(_shop_restore) else 48.0
		footer = maxf(_SHOP_LAYOUT.footer_height(_shop_scroll), maxf(note_h, rest_h) + 14.0)
	_shop_scroll.position = Vector2(0, _SHOP_LAYOUT.TAB_H + _SHOP_LAYOUT.SCROLL_PADDING)
	_shop_scroll.size = Vector2(size.x, maxf(0.0, size.y - _shop_scroll.position.y - footer))


func _fill_shop_grid() -> void:
	if not is_instance_valid(_shop_grid):
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and _shop_grid.is_ancestor_of(focus):
		_shop_tab_buttons[_shop_tab].grab_focus()
	_shop_live = _shop_tab != 0 and BillingService.is_live_store_ready()
	_fit_shop_rows()
	_shop_note.visible = _shop_tab != 0
	_shop_restore.visible = _shop_tab != 0
	for i in range(_shop_tab_buttons.size()):
		var active: bool = i == _shop_tab
		_shop_tab_buttons[i].add_theme_color_override("font_color", SHOP_BRASS_HI if active else SHOP_STEEL)
	CraftThemeBridge.follow_tab(_shop_tab_buttons[_shop_tab])
	for child in _shop_grid.get_children():
		_shop_grid.remove_child(child)
		child.queue_free()
	_shop_prices.clear()
	# From the sheet, never from the scroll: rows as wide as the scroll plus its bar widened it again on every rebuild.
	var available: float = _shop_scroll.get_parent_control().size.x
	if available <= 1.0:
		available = 720.0
	var columns := _SHOP_LAYOUT.columns(available, _shop_tab == 1)
	_shop_grid.columns = columns
	var row_h: float = _SHOP_LAYOUT.row_height(_shop_scroll)
	var bay_side := minf(112.0, row_h - 20.0)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = SHOP_PANEL
	card_style.border_color = SHOP_EDGE
	card_style.set_border_width_all(1)
	card_style.set_corner_radius_all(2)
	card_style.set_content_margin_all(10.0)
	var icon_bay_style := StyleBoxFlat.new()
	icon_bay_style.bg_color = SHOP_VOID
	icon_bay_style.border_color = SHOP_EDGE
	icon_bay_style.set_border_width_all(1)
	icon_bay_style.set_corner_radius_all(2)
	icon_bay_style.set_content_margin_all(6.0)
	for it: ShopItem in _shop_tab_items(_shop_tab):
		var owned := BillingService.is_patron() if it.id == &"tls_supporter_lantern" else ShopService.is_owned(it.id)
		var card_item := PanelContainer.new()
		card_item.add_theme_stylebox_override("panel", card_style)
		card_item.custom_minimum_size = Vector2(0.0, row_h)
		card_item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card_item.mouse_filter = Control.MOUSE_FILTER_PASS
		_shop_grid.add_child(card_item)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		card_item.add_child(row)
		var bay := PanelContainer.new()
		bay.add_theme_stylebox_override("panel", icon_bay_style)
		bay.custom_minimum_size = Vector2.ONE * bay_side
		bay.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(bay)
		if it.icon != null:
			var art := TextureRect.new()
			art.texture = it.icon
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			art.custom_minimum_size = Vector2.ONE * (bay_side - 12.0)
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bay.add_child(art)
		else:
			var icon_parent := Control.new()
			icon_parent.custom_minimum_size = Vector2.ONE * (bay_side - 12.0)
			icon_parent.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			icon_parent.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			icon_parent.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bay.add_child(icon_parent)
			_ITEM_ICONS.draw_icon(icon_parent, SHOP_ICON.get(it.id, it.id), bay_side - 12.0)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info.add_theme_constant_override("separation", 4)
		row.add_child(info)
		var name_lbl := Label.new()
		name_lbl.text = LocalizationManager.name_for("SHOP_ITEM_", it.id, it.display_name)
		name_lbl.add_theme_font_override("font", ThemeProvider.heading_font())
		name_lbl.add_theme_color_override("font_color", SHOP_BONE)
		name_lbl.add_theme_font_size_override("font_size", 18)
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(name_lbl)
		var benefit := Label.new()
		benefit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		benefit.add_theme_font_size_override("font_size", 16)
		benefit.add_theme_color_override("font_color", SHOP_BONE)
		benefit.text = _shop_benefit(it, owned)
		info.add_child(benefit)
		var pl := Label.new()
		pl.add_theme_font_size_override("font_size", 16)
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var unavailable := it.is_iap() and not BillingService.has_live_price(it.sku)
		if it.is_iap():
			pl.visible = not unavailable
			if not unavailable:
				pl.text = BillingService.get_localized_price(it.sku, "")
			pl.add_theme_color_override("font_color", SHOP_BRASS_HI)
		else:
			pl.add_theme_color_override("font_color", SHOP_BRASS)
			if owned:
				pl.text = str(it.final_price_coins()) + LocalizationManager.t("SCR_MONET")
		info.add_child(pl)
		if owned:
			var badge := Label.new()
			badge.name = "OwnedBadge"
			badge.text = LocalizationManager.t("SHOP_OWNED_BADGE")
			badge.add_theme_color_override("font_color", ThemeProvider.COLOR_BG_DARK)
			badge.add_theme_font_size_override("font_size", 14)
			badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			# The inherited modal skin outlines and shadows every Label. On the
			# small emerald chip those two offsets read as smudged, doubled text:
			# the owned badge carries its own LabelSettings and cancels both.
			var badge_font := LabelSettings.new()
			badge_font.font = ThemeProvider.heading_font()
			badge_font.font_size = 14
			badge_font.font_color = ThemeProvider.COLOR_BG_DARK
			badge_font.outline_size = 0
			badge_font.shadow_offset = Vector2.ZERO
			badge.label_settings = badge_font
			badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0))
			badge.add_theme_constant_override("outline_size", 0)
			badge.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
			badge.add_theme_constant_override("shadow_offset_x", 0)
			badge.add_theme_constant_override("shadow_offset_y", 0)
			var badge_style := StyleBoxFlat.new()
			badge_style.bg_color = SHOP_EMERALD
			badge_style.border_color = SHOP_BRASS
			badge_style.set_border_width_all(1)
			badge_style.set_corner_radius_all(3)
			badge_style.content_margin_left = 10.0
			badge_style.content_margin_right = 10.0
			badge_style.content_margin_top = 3.0
			badge_style.content_margin_bottom = 3.0
			badge.add_theme_stylebox_override("normal", badge_style)
			badge.custom_minimum_size = Vector2(96.0, 34.0)
			badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(badge)
		else:
			var btn := _make_btn(LocalizationManager.t("BUY"), Vector2.ZERO, Vector2(104, 48))
			btn.custom_minimum_size = Vector2(104.0, 48.0)
			btn.add_theme_font_size_override("font_size", 18)
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			CraftThemeBridge.prepare_action(btn, true)
			if unavailable:
				btn.text = LocalizationManager.t("SHOP_PLAY_OFFLINE")
				btn.disabled = true
				btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				btn.custom_minimum_size = Vector2(148, 64)
				btn.add_theme_font_size_override("font_size", 16)
				btn.add_theme_color_override("font_disabled_color", SHOP_STEEL)
			else:
				btn.pressed.connect(_on_buy.bind(it.id, btn))
			if not it.is_iap():
				var muted := StyleBoxFlat.new()
				muted.bg_color = Color(UnslopThemeStyler.ELEVATED, 0.52)
				muted.border_color = Color(UnslopThemeStyler.CHECK_EDGE, 0.68)
				muted.set_border_width_all(1)
				muted.set_corner_radius_all(3)
				btn.add_theme_stylebox_override("disabled", muted)
				btn.add_theme_color_override("font_disabled_color", UnslopThemeStyler.MUTED.lightened(0.18))
				_shop_prices.append({"label": pl, "price": it.final_price_coins(), "button": btn})
			row.add_child(btn)
	_tint_prices()

func _wire_billing() -> void:
	if not BillingService.purchase_succeeded.is_connected(_on_billing_purchase_ok):
		BillingService.purchase_succeeded.connect(_on_billing_purchase_ok)
	if not BillingService.purchase_failed.is_connected(_on_billing_purchase_failed):
		BillingService.purchase_failed.connect(_on_billing_purchase_failed)
	if not BillingService.entitlements_changed.is_connected(_on_billing_entitlements):
		BillingService.entitlements_changed.connect(_on_billing_entitlements)
	if not BillingService.catalog_updated.is_connected(_on_billing_entitlements):
		BillingService.catalog_updated.connect(_on_billing_entitlements)

func _on_restore_purchases() -> void:
	if ShopService.restore_purchases():
		_show_toast(LocalizationManager.t("SHOP_RESTORE_STARTED"))

func _on_billing_purchase_ok(_sku: String) -> void:
	if _active_screen != "Shop":
		EventBus.toast_requested.emit(LocalizationManager.t("SHOP_PURCHASE_OK"), "success")
		return
	UISFX.achievement()
	_show_toast(LocalizationManager.t("SHOP_PURCHASE_OK"))
	_fill_shop_grid()

func _on_billing_purchase_failed(_sku: String, reason: String) -> void:
	if _active_screen != "Shop":
		return
	match reason:
		"STORE_UNAVAILABLE", "ITEM_UNAVAILABLE", "SERVICE_UNAVAILABLE", "NETWORK_ERROR":
			_show_toast(LocalizationManager.t("SHOP_PLAY_UNAVAILABLE"))
		"WALLET_FULL":
			_show_toast(LocalizationManager.t("SHOP_WALLET_FULL"))
		"PURCHASE_BUSY":
			return
		_:
			UISFX.error()
			_show_toast(LocalizationManager.t("SHOP_PURCHASE_FAILED"))

func _on_billing_entitlements() -> void:
	_on_wallet_changed(CoinWallet.get_coins())
	if _active_screen == "Shop" and _shop_tab != 0:
		_fill_shop_grid()

var _shop_prices: Array[Dictionary] = []
var _shop_coin_header: Label
var _shop_tab := 0
var _shop_grid: GridContainer
var _shop_note: Label
var _shop_restore: Button
var _shop_scroll: ScrollContainer
var _shop_tab_buttons: Array[Button] = []

## A price the wallet cannot pay reads in ember with what is missing; the others stay brass.
func _tint_prices() -> void:
	var coins: int = CoinWallet.get_coins()
	for entry: Dictionary in _shop_prices:
		var pl := entry["label"] as Label
		if not is_instance_valid(pl):
			continue
		var short: int = int(entry["price"]) - coins
		pl.text = str(entry["price"]) + LocalizationManager.t("SCR_MONET")
		var buy := entry["button"] as Button
		buy.disabled = short > 0
		if short > 0:
			pl.text += " · " + LocalizationManager.tf("SHOP_NEED_MORE", [short])
		pl.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER_TEXT if short > 0 else SHOP_BRASS)

func _on_wallet_changed(amount: int) -> void:
	if _active_screen == "Shop" and is_instance_valid(_shop_coin_header):
		var patron := BillingService.is_patron()
		var badge := LocalizationManager.t("SHOP_PATRON_BADGE") + "  ·  " if patron else ""
		_shop_coin_header.add_theme_color_override(&"font_color", ThemeProvider.COLOR_PATRON if patron else ThemeProvider.COLOR_SODIUM)
		_shop_coin_header.text = badge + LocalizationManager.t("SCR_MONETY_2") + str(amount)
		_tint_prices()

## The purchase is ShopService's: it spends, grants the upgrade or the skin, saves, and the card only reports it.
func _on_buy(item_id: StringName, source: Button = null) -> void:
	if source != null and (source.disabled or not source.is_inside_tree()):
		return
	var item := ShopService.get_item(item_id)
	if item == null or ShopService.is_owned(item_id):
		return
	if not preload("res://scripts/core/input_service.gd").accept_action(self, &"buy"):
		return
	ShopService.buy(item_id)
	if item.is_iap():
		return
	if ShopService.is_owned(item_id):
		if is_instance_valid(source):
			source.disabled = true
		_fill_shop_grid()
		UISFX.achievement()
		_show_toast(LocalizationManager.t("SCR_KUPLENO"))
	elif CoinWallet.get_coins() < item.final_price_coins():
		_show_toast(LocalizationManager.t("SCR_NE_HVATAET_MONET"))
	else:
		_show_toast(LocalizationManager.t("SAVE_FAILED_STORAGE"))

func _show_toast(msg: String) -> void:
	var shop := _active_screen == "Shop"
	var host: Node = _screen_data["Shop"].content if shop else self
	var existing := host.get_node_or_null("Toast")
	if existing:
		host.remove_child(existing)
		existing.queue_free()
	var toast := Label.new()
	toast.name = "Toast"
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if shop:
		toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		toast.clip_text = true
	else:
		toast.text = msg
	toast.add_theme_color_override("font_color", BRASS)
	toast.add_theme_font_size_override("font_size", 16 if shop else 18)
	if shop:
		var surface := StyleBoxFlat.new()
		surface.bg_color = SHOP_PANEL_HI
		surface.border_color = SHOP_BRASS
		surface.set_border_width_all(1)
		surface.set_corner_radius_all(3)
		surface.content_margin_left = 12.0
		surface.content_margin_right = 12.0
		surface.content_margin_top = 6.0
		surface.content_margin_bottom = 6.0
		toast.add_theme_stylebox_override("normal", surface)
		toast.add_theme_color_override("font_color", SHOP_BRASS_HI)
		toast.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
		toast.add_theme_constant_override("outline_size", 0)
		toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		_apply_outline(toast)
	toast.modulate = Color(1, 1, 1, 0)
	host.add_child(toast)
	if shop:
		# Set the wrap width before adding text so the label never grows from a zero-width line.
		# Replace the footer copy temporarily, keeping Restore fully visible.
		var left := 0.0
		var lane_w := _shop_note.size.x
		if _shop_note.visible:
			var note := _shop_note
			note.self_modulate.a = 0.0
			toast.tree_exiting.connect(func() -> void:
				if is_instance_valid(note):
					note.self_modulate.a = 1.0, CONNECT_ONE_SHOT)
		else:
			lane_w = minf(480.0, (host as Control).size.x)
			left = ((host as Control).size.x - lane_w) * 0.5
		toast.position = Vector2(left, _shop_note.position.y)
		toast.size = Vector2(lane_w, _shop_note.size.y)
		toast.text = msg
	else:
		toast.size = Vector2(400, 30)
		var vp := get_viewport().get_visible_rect().size
		toast.position = Vector2((vp.x - toast.size.x) * 0.5, vp.y - 100.0)
	var tween := toast.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.tween_property(toast, "modulate:a", 1.0, 0.2)
	tween.tween_interval(1.5)
	tween.tween_property(toast, "modulate:a", 0.0, 0.3)
	tween.tween_callback(toast.queue_free)

func _on_close() -> void:
	hide_all()

func _on_loading_done() -> void:
	if _active_screen != "Loading":
		return
	hide_all()
	GameManager.resume_game()
	var player = get_tree().get_first_node_in_group("player")
	if player:
		player.process_mode = Node.PROCESS_MODE_INHERIT
