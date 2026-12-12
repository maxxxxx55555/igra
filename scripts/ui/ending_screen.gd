extends CanvasLayer
## EndingScreen: shown when game ends.  kind = "win" | "lose".
## Self-dismisses on input; advances the ending-shown save flag.

const _LAYOUT := preload("res://scripts/ui/terminal_layout.gd")

@export var kind: String = "win"
var _bg: Control
var _title: Label
var _sub: Label
var _hint: Label
var _tween: Tween

func _ready() -> void:
	layer = 100
	LocalizationManager.language_changed.connect(func(_lang: String) -> void: _apply_kind())
	# RESCUE WAVE: nothing calls show_ending() (this node's only trigger) —
	# building unconditionally here painted a full-screen "win" overlay
	# over every single main_3d.tscn load, including a fresh New Game.
	# show_ending() already builds lazily on first real call.

func show_ending(k: String) -> void:
	if _bg != null and kind != k:
		if _tween != null:
			_tween.kill()
		_bg.queue_free()
		_bg = null
	kind = k
	if _bg == null:
		_build()
	_apply_kind()


func _build() -> void:
	_bg = Control.new()
	add_child(_bg)
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := _LAYOUT.build(_bg, kind != "win")
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_override("font", ThemeProvider.heading_font())
	_title.add_theme_color_override("font_color", UnslopThemeStyler.GOLD_HOT)
	box.add_child(_title)
	_sub = Label.new()
	_LAYOUT.style_stats(_sub)
	box.add_child(_sub)
	_hint = Label.new()
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_color_override("font_color", UnslopThemeStyler.MUTED)
	box.add_child(_hint)
	_tween = _LAYOUT.reveal(_bg)


func _apply_kind() -> void:
	if _bg == null:
		return
	_title.text = LocalizationManager.t("VICTORY_TITLE" if kind == "win" else "DEATH_TITLE")
	_sub.text = LocalizationManager.t("msg_win" if kind == "win" else "msg_lose")
	_hint.text = LocalizationManager.t("ENDING_DISMISS")


func _unhandled_input(event: InputEvent) -> void:
	# Static audit 2026-09-08: show_ending() is never called by anything,
	# so _tween stayed null forever and this handler's only guard
	# (`_tween != null and _tween.is_running()`) never returned early -
	# every Escape press during ordinary gameplay called mark_ended() and
	# force-quit to the main menu, on top of the real pause menu firing
	# from the same keypress. Gate on _bg instead: this screen has nothing
	# to dismiss (and no input to handle) until show_ending() has built it.
	if _bg == null:
		return
	if _tween != null and _tween.is_running():
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventScreenTouch and event.pressed):
		Endings.mark_ended()
		Routes.to_menu()
func _exit_tree() -> void:
	if _tween != null:
		_tween.kill()
