extends Control
## Daily events UI — shows event countdown, bonus multiplier, rewards.

const _DAILY_CHALLENGE_SCRIPT := preload("res://scripts/systems/daily_challenge_manager.gd")

@onready var _title: Label = $Panel/VBox/Title
@onready var _timer_label: Label = $Panel/VBox/TimerLabel
@onready var _bonus_label: Label = $Panel/VBox/BonusLabel
@onready var _start_btn: Button = $Panel/VBox/StartBtn
@onready var _close_btn: Button = $Panel/VBox/CloseBtn

var _event_active: bool = false
var _time_remaining: float = 0.0

func _ready() -> void:
	theme = CraftThemeBridge.build()
	var card := StyleBoxFlat.new()
	card.bg_color = ThemeProvider.COLOR_BG_PANEL
	card.set_content_margin_all(24)
	card.border_color = ThemeProvider.COLOR_SODIUM
	card.border_width_top = 2
	$Panel.add_theme_stylebox_override("panel", card)
	_title.add_theme_font_override("font", ThemeProvider.heading_font())
	_timer_label.add_theme_font_override("font", ThemeProvider.mono_font())
	var streak := StyleBoxFlat.new()
	streak.bg_color = ThemeProvider.COLOR_IRON
	streak.set_content_margin_all(10)
	streak.set_corner_radius_all(6)
	_bonus_label.add_theme_stylebox_override("normal", streak)
	_bonus_label.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI)
	CraftThemeBridge.prepare_action(_start_btn, true)
	CraftThemeBridge.prepare_action(_close_btn)
	_title.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bonus_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_apply_localization()
	_close_btn.pressed.connect(_on_close)
	_start_btn.pressed.connect(_on_start)
	if not LocalizationManager.language_changed.is_connected(_apply_localization):
		LocalizationManager.language_changed.connect(_apply_localization)

func _exit_tree() -> void:
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_apply_localization):
		LocalizationManager.language_changed.disconnect(_apply_localization)

func _apply_localization(_lang: Variant = null) -> void:
	_title.text = LocalizationManager.t("DAILY_EVENT_TITLE")
	_close_btn.text = LocalizationManager.t("ui_close")
	_start_btn.text = LocalizationManager.t("DAILY_EVENT_START")
	_update_display()

func _process(delta: float) -> void:
	if _event_active and is_finite(delta) and delta > 0.0 and not get_tree().paused:
		_time_remaining = maxf(0.0, _time_remaining - minf(delta, 0.25))
		if _time_remaining <= 0:
			_event_active = false
			_on_event_end()
		_update_display()

func _update_display() -> void:
	if _event_active:
		# Ручка NG+ "time_pressure" (Sprint): включает обратный отсчёт для
		# таймеров таймд-эвентов; по умолчанию (без модификатора) таймер
		# продолжает идти, просто не показывает тикающие часы.
		if NewGamePlus.get_modifier_toggle("time_pressure", false):
			var mins := int(_time_remaining) / 60
			var secs := int(_time_remaining) % 60
			_timer_label.text = "%02d:%02d" % [mins, secs]
		else:
			_timer_label.text = ""
		_start_btn.visible = false
	else:
		_timer_label.text = "00:00"
		_start_btn.visible = true
	_timer_label.visible = not _timer_label.text.is_empty()
	_bonus_label.text = LocalizationManager.tf("DAILY_EVENT_BONUS", [_get_bonus()])

func _get_bonus() -> float:
	if not SaveSystem:
		return 1.0
	return _DAILY_CHALLENGE_SCRIPT.streak_multiplier(SaveSystem.get_daily_streak())

func _on_start() -> void:
	if _event_active:
		return
	# Starting a countdown is not completing today's challenge. Only
	# DailyChallengeManager may consume the profile's claim for today.
	_event_active = true
	_time_remaining = 3600.0
	_update_display()
	EventBus.toast_requested.emit(LocalizationManager.t("DAILY_EVENT_STARTED"), "achievement")

func _on_event_end() -> void:
	EventBus.toast_requested.emit(LocalizationManager.t("DAILY_EVENT_ENDED"), "achievement")

func _on_close() -> void:
	queue_free()
