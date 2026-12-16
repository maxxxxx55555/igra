extends CanvasLayer
## A single bounded queue feeds the HUD and its scrollable history.
## GDD V.1 3.5/3.14: every toast now carries a run-clock stamp in the GDD's
## own "[12.42]" shape (minutes.seconds off GameManager.play_time), and this
## manager keeps a rolling history the player can read back - a toast fades
## after 3 s (GDD 24.5: 0.2 in, 2.5 held, 0.3 out) and used to be unrecoverable, so any message missed while
## fighting was lost for good.

const MAX_VISIBLE: int = 3
const FADE_IN: float = 0.2
const HOLD: float = 2.5
const FADE_OUT: float = 0.3

## 3.14: how many read-back entries the log keeps.
const HISTORY_MAX: int = 50
## Share Tech Mono - the canon font for numbers/stats (GDD 11.3).
const _MONO_FONT_PATH: String = "res://assets/fonts/ShareTechMono-Regular.ttf"
var _mono_font: Font = null
var _mono_font_loaded: bool = false

const _MILESTONES := ["achievement", "quest", "objective", "district"]
const _TYPE_ICON: Dictionary = {
	"achievement": "res://assets/textures/icons_v2/ach_medal_v2_01_96.png",
	"quest": "res://assets/textures/icons_v2/stat_document_64.png",
	"district": "res://assets/textures/icons_v2/stat_district_64.png",
	"danger": "res://assets/textures/icons_v2/event_siren_48.png",
	"objective": "res://assets/textures/icons_v2/event_breaker_48.png",
}

var _column: VBoxContainer
var _root: Control
var _log_panel: PanelContainer
var _log_title: Label
var _log_scroll: ScrollContainer
var _log_rows: VBoxContainer
var _stack: VBoxContainer
var _queue: Array[Dictionary] = []
const MAX_PENDING := 6
const COLUMN_WIDTH := 360.0
var _animations: Dictionary[Control, Tween] = {}
var _row_limit := MAX_VISIBLE
var _compact := false
var _subscriptions: Dictionary[Signal, Callable] = {}
var _scroll_pending := false
var _hud_visible: bool = true
var _progression_map_open := false
var _log_from_modal: bool = false
## 3.14: newest last, capped at HISTORY_MAX.
var _history: Array[Dictionary] = []

## The column starts under the HUD's stat panel (about 260 px tall). Read-back opens from
## Pause (open_log) and from the HUD's LOG toggle (toggle_log), which sits on the map row.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 90
	add_child(preload("res://scenes/ui/district_banner.tscn").instantiate())
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_column = VBoxContainer.new()
	_column.name = "ToastColumn"
	_column.add_theme_constant_override("separation", 8)
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_column)
	_stack = VBoxContainer.new()
	_stack.name = "ToastStack"
	_stack.add_theme_constant_override("separation", 8)
	_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_stack)
	_build_log_panel()
	_layout_root()
	_subscribe(get_viewport().size_changed, _layout_root)
	_subscribe(EventBus.toast_requested, _on_toast_requested)
	_subscribe(EventBus.achievement_unlocked, _on_achievement)
	_subscribe(EventBus.quest_completed, _on_quest)
	# Pickup, quest and level-up notices (inventory_notice) go to the HUD's notice line; the log keeps them with a stamp.
	_subscribe(EventBus.inventory_notice, func(text: String) -> void: _record(text, "finding"))
	_subscribe(EventBus.hud_visibility_changed, _on_hud_visibility)
	_subscribe(LocalizationManager.language_changed, _retranslate)
	_retranslate()
	_on_hud_visibility(not UIManager.is_hud_blocked())
	_subscribe(EventBus.settings_changed, _on_setting_changed)

func _subscribe(source: Signal, callback: Callable) -> void:
	source.connect(callback)
	_subscriptions[source] = callback


func _exit_tree() -> void:
	for source: Signal in _subscriptions:
		if is_instance_valid(source.get_object()) and source.is_connected(_subscriptions[source]):
			source.disconnect(_subscriptions[source])
	_subscriptions.clear()
	_clear_rows()


func _clear_rows() -> void:
	_queue.clear()
	for row: Control in _animations:
		_animations[row].kill()
		row.hide()
		row.queue_free()
	_animations.clear()


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "trailer_mode":
		_on_hud_visibility(_hud_visible)
	elif key == "button_size":
		_layout_root()
	elif key == "reduce_ui_motion" and _value:
		for row: Control in _animations:
			_animations[row].kill()
			_animate(row, true)

func _layout_root() -> void:
	_root.position = UiScale.log_map_row(get_viewport().get_visible_rect().size)
	_root.position.y += UiScale.min_touch() + 8.0
	var vp := get_viewport().get_visible_rect().size
	var factor := clampf(float(SettingsManager.get_setting("button_size", 1.0)), UiScale.min_touch() / 64.0, 2.0)
	var available := vp.y - UiScale.insets(vp).w - 200.0 * factor - 16.0 - _root.position.y
	var was_compact := _compact
	_compact = available < 76.0
	_row_limit = 1 if _compact and available >= 48.0 else clampi(int(available / 76.0), 0, MAX_VISIBLE)
	if _animations.size() > _row_limit or was_compact != _compact:
		# Reflow active rows on a viewport change. Keep the full text in history.
		var rows := _animations.keys()
		rows.reverse()
		for row: Control in rows:
			_animations[row].kill()
			_queue.push_front(row.get_meta("entry"))
			row.hide()
			row.queue_free()
		_animations.clear()
		if _queue.size() > MAX_PENDING:
			_queue.resize(MAX_PENDING)
	_column.custom_minimum_size.x = COLUMN_WIDTH
	_root.size = Vector2(COLUMN_WIDTH, maxf(available, 0.0))
	_root.clip_contents = not _log_from_modal
	_cap_log_height()
	_pump()

## The open log must stop above the joystick: the column shares the left edge with it, and Button Size grows the
## joystick from the corner. Absolute minimum sizes keep repeated calls (resize, scale, toasts) idempotent.
func _cap_log_height() -> void:
	if not is_inside_tree() or _log_panel == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var factor := clampf(float(SettingsManager.get_setting("button_size", 1.0)), UiScale.min_touch() / 64.0, 2.0)
	var joy_top := vp.y - UiScale.insets(vp).w - 200.0 * factor - 16.0
	var top := _root.position.y + UiScale.min_touch() + 8.0
	if _stack.visible:
		top += _stack.size.y + 8.0
	var avail := maxf(96.0, joy_top - top)
	_log_panel.custom_minimum_size = Vector2(360, minf(220.0, avail))
	_log_scroll.custom_minimum_size = Vector2(340, maxf(40.0, minf(180.0, avail - 40.0)))

func _on_achievement(id: StringName) -> void:
	var entry: Dictionary = AchievementManager.ACHIEVEMENTS.get(id, {})
	if not entry.is_empty():
		_on_toast_requested(LocalizationManager.tf("TOAST_UNLOCKED", [I18nSync.t(entry.name)]), "achievement")


func _on_quest(id: StringName) -> void:
	var quest := QuestManager.get_quest(String(id))
	if not quest.is_empty():
		_on_toast_requested(LocalizationManager.tf("TOAST_QUEST_DONE", [QuestManager.get_title(quest)]), "quest")


func _on_toast_requested(text: String, type: String) -> void:
	if text.strip_edges().is_empty():
		return
	var entry := _record(text, type)
	if type == "caption" and SettingsManager.get_setting("subtitles", false):
		return
	for item in _queue:
		if item.text == text and item.type == type:
			return
	for row: Control in _animations:
		if row.get_meta("entry").text == text and row.get_meta("entry").type == type:
			return
	if _queue.size() >= MAX_PENDING:
		_queue.pop_front()
	_queue.append(entry)
	_pump()

## 3.5/3.14: "[12.42]" = minutes.seconds of the current run.
func _stamp() -> String:
	var total := int(maxf(GameManager.play_time, 0.0))
	return "[%d.%02d]" % [total / 60, total % 60]

## Same guarded load ThemeProvider uses for fonts: the editor is the only thing
## that generates a .ttf's import metadata, so a checkout that never imported
## degrades to the theme's body font instead of failing this script.
func _load_mono_font() -> Font:
	if not _mono_font_loaded:
		_mono_font_loaded = true
		if ResourceLoader.exists(_MONO_FONT_PATH):
			_mono_font = load(_MONO_FONT_PATH) as Font
	return _mono_font

## Run-clock stamp label (3.5/3.14) with the mono number font when available.
func _make_stamp_label(stamp_text: String) -> Label:
	var stamp := Label.new()
	stamp.text = stamp_text
	var mono := _load_mono_font()
	if mono != null:
		stamp.add_theme_font_override("font", mono)
	stamp.add_theme_font_size_override("font_size", 12)
	stamp.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	return stamp

## Records every requested message, whether or not it still fits on screen.
func _record(text: String, type: String) -> Dictionary:
	var entry := {"text": text, "type": type, "stamp": _stamp()}
	_history.append(entry)
	if _history.size() > HISTORY_MAX:
		_history.remove_at(0)
	if _log_panel.visible:
		if _history.size() == 1:
			_rebuild_log()
		else:
			if _log_rows.get_child_count() >= HISTORY_MAX:
				var oldest := _log_rows.get_child(0)
				_log_rows.remove_child(oldest)
				oldest.queue_free()
			_append_log_row(entry)
			_scroll_log_to_end()
	return entry

## Pause-side entry point (no gameplay HUD button). Pause menu calls this; the
## manager keeps the toast layer visible while the modal is open so the log is
## actually readable there, then restores the normal HUD-visibility rules.
func open_log() -> void:
	_log_from_modal = true
	_stack.hide()
	_root.clip_contents = false
	visible = true
	_log_panel.visible = true
	_rebuild_log()
	call_deferred("_cap_log_height")

func close_log() -> void:
	_log_from_modal = false
	_root.clip_contents = true
	_log_panel.visible = false
	_on_hud_visibility(_hud_visible)

## The HUD's LOG button toggles the same panel the pause menu opens.
func toggle_log() -> void:
	if is_log_open():
		close_log()
	else:
		open_log()

func is_log_open() -> bool:
	return _log_from_modal

func _build_log_panel() -> void:
	_log_panel = PanelContainer.new()
	_log_panel.name = "LogPanel"
	_log_panel.custom_minimum_size = Vector2(360, 220)
	_log_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_log_panel.visible = false
	_log_panel.add_theme_stylebox_override("panel", _panel_style())
	_column.add_child(_log_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_log_panel.add_child(vb)
	_log_title = Label.new()
	_log_title.add_theme_font_size_override("font_size", 14)
	_log_title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	vb.add_child(_log_title)
	_log_scroll = ScrollContainer.new()
	_log_scroll.name = "LogScroll"
	_log_scroll.custom_minimum_size = Vector2(340, 180)
	_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_log_scroll)
	_log_rows = VBoxContainer.new()
	_log_rows.name = "LogRows"
	_log_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_rows.add_theme_constant_override("separation", 4)
	_log_scroll.add_child(_log_rows)

## Unslop pass: one theme-owned toast panel, no 1 px frame. The brass reads as a
## single left accent, not as a bright box around every message.
func _panel_style(kind: String = "") -> StyleBoxFlat:
	var panel := UnslopVisualTheme.make_toast_panel()
	panel.bg_color = UnslopThemeStyler.UIWindowFrame.BACKDROP
	panel.set_corner_radius_all(10)
	panel.border_color = ThemeProvider.COLOR_SODIUM
	if kind in _MILESTONES:
		panel.bg_color = Color(ThemeProvider.COLOR_BG_DARK, 0.98)
		panel.set_corner_radius_all(24)
		panel.set_border_width_all(1)
		panel.content_margin_left = 16
		panel.content_margin_right = 16
		panel.content_margin_top = 6
		panel.content_margin_bottom = 6
	elif kind == "danger":
		panel.border_color = ThemeProvider.COLOR_DANGER_TEXT
	elif kind == "finding":
		panel.border_color = ThemeProvider.COLOR_CAPTION_WHITE
	return panel

func _rebuild_log() -> void:
	for c in _log_rows.get_children():
		_log_rows.remove_child(c)
		c.queue_free()
	if _history.is_empty():
		var empty := Label.new()
		empty.text = LocalizationManager.t("HUD_LOG_EMPTY")
		empty.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
		_log_rows.add_child(empty)
		return
	for entry in _history:
		_append_log_row(entry)
	_scroll_log_to_end()

func _append_log_row(entry: Dictionary) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	hb.add_child(_make_stamp_label(String(entry.get("stamp", _stamp()))))
	var text := Label.new()
	text.text = String(entry.get("text", ""))
	text.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(text)
	_log_rows.add_child(hb)

func _scroll_log_to_end() -> void:
	if not _scroll_pending:
		_scroll_pending = true
		call_deferred("_apply_log_scroll")

## Waits one frame: the scroll bar's max_value is only final after the new rows
## have been laid out, so reading it in the same frame pins the view to the top.
func _apply_log_scroll() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	_scroll_pending = false
	if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
		return
	if is_instance_valid(_log_scroll) and _log_scroll.is_inside_tree():
		_log_scroll.scroll_vertical = int(_log_scroll.get_v_scroll_bar().max_value)

## A blocking screen (pause, codex, city map) hides the HUD; the log follows it
## instead of drawing a 360 px panel over the open menu.
func set_progression_map_open(opened: bool) -> void:
	_progression_map_open = opened
	_on_hud_visibility(_hud_visible)

func _on_hud_visibility(v: bool) -> void:
	_hud_visible = v
	_stack.visible = v and not _log_from_modal and not _progression_map_open and not UIManager.is_hud_blocked() and not bool(SettingsManager.get_setting("trailer_mode", false))
	if _progression_map_open or (not v and not _log_from_modal):
		_log_panel.visible = false
	if _stack.visible:
		_pump()

func _retranslate(_lang: Variant = null) -> void:
	if _lang != null:
		_clear_rows()
	_log_title.text = LocalizationManager.t("HUD_LOG_TITLE")
	if _log_panel.visible:
		_rebuild_log()

func _pump() -> void:
	if not _stack.visible:
		return
	while _animations.size() < _row_limit and not _queue.is_empty():
		_show(_queue.pop_front())

func _show(data: Dictionary) -> void:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _panel_style(String(data["type"])))
	row.set_meta("entry", data)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stack.add_child(row)
	if _log_panel.visible:
		call_deferred("_cap_log_height")  # a new toast pushes the open log down: re-cap it above the joystick

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	row.add_child(hb)

	var milestone: bool = data["type"] in _MILESTONES
	var stamp := _make_stamp_label(String(data.get("stamp", _stamp())))
	if milestone:
		stamp.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	hb.add_child(stamp)

	var icon_path: String = _TYPE_ICON.get(String(data["type"]), "")
	if icon_path != "" and ResourceLoader.exists(icon_path):
		var icon := TextureRect.new()
		icon.texture = load(icon_path)
		icon.custom_minimum_size = Vector2(28, 28) if milestone else Vector2(20, 20)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hb.add_child(icon)

	var lbl := Label.new()
	lbl.text = String(data["text"])
	lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	if milestone:
		lbl.add_theme_font_size_override("font_size", 16)
		lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.max_lines_visible = 1 if _compact else 2
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(lbl)
	for child: Control in hb.get_children():
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_animate(row, bool(SettingsManager.get_setting("reduce_ui_motion", false)))


func _animate(row: Control, instant: bool) -> void:
	var tw := row.create_tween().set_ignore_time_scale(true)
	_animations[row] = tw
	row.scale = Vector2.ONE
	row.modulate.a = 1.0
	if not instant:
		row.modulate.a = 0.0
		row.scale = Vector2(0.85, 0.85)
		tw.tween_callback(func() -> void: row.pivot_offset = row.size / 2.0)
		tw.tween_property(row, "modulate:a", 1.0, FADE_IN)
		tw.parallel().tween_property(row, "scale", Vector2.ONE, FADE_IN).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(HOLD)
	if not instant:
		tw.tween_property(row, "modulate:a", 0.0, FADE_OUT)
	tw.tween_callback(_dismiss.bind(row))


func _dismiss(row: Control) -> void:
	_animations.erase(row)
	row.hide()
	row.queue_free()
	_pump()
