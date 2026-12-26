extends Label
## District power restores warmth; this is not a separate survival meter. It is news, not a gauge: it speaks once, when a street is warm at last.

const _FADE := preload("res://scripts/ui/hud_fade.gd")
const HOLD_SEC: float = 8.0

var comfort_state: StringName = &""

func _ready() -> void:
	modulate.a = 0.0
	theme = CraftThemeBridge.build()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	grow_vertical = Control.GROW_DIRECTION_BOTH
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	get_viewport().size_changed.connect(_update_font_size)
	_update_font_size()
	add_theme_color_override("font_outline_color", ThemeProvider.COLOR_BG_DARK)
	add_theme_constant_override("outline_size", 2)
	EventBus.district_entered.connect(_on_district_entered)
	EventBus.district_stage_changed.connect(_on_stage_changed)
	LocalizationManager.language_changed.connect(_on_language_changed)
	_refresh()

func _update_font_size() -> void:
	var ratio := preload("res://scripts/ui/hud_touch_layout.gd").pixel_ratio(get_viewport())
	add_theme_font_size_override("font_size", maxi(11, ceili(10.0 / maxf(0.5, ratio))))

func _on_district_entered(_id: StringName) -> void:
	_refresh()

func _on_stage_changed(id: StringName, _stage: int) -> void:
	if id == StringName(DistrictManager.current_district):
		_refresh(comfort_state != &"")

func _on_language_changed(_language: String) -> void:
	_refresh()

func _refresh(news: bool = false) -> void:
	if not is_inside_tree():
		return
	var current: StringName = PowerGrid.get_thermal_comfort(StringName(DistrictManager.current_district))
	var changed: bool = current != comfort_state
	comfort_state = current
	var state_text: String = LocalizationManager.t("THERMAL_COLD")
	var ink: Color = ThemeProvider.COLOR_TEXT_DIM
	if current == &"warming":
		state_text = LocalizationManager.t("THERMAL_WARMING")
		ink = ThemeProvider.COLOR_TEXT
	elif current == &"warm":
		state_text = LocalizationManager.t("THERMAL_WARM")
		ink = ThemeProvider.COLOR_AMBER
	text = LocalizationManager.t("THERMAL_LABEL") + ": " + state_text
	tooltip_text = text
	add_theme_color_override("font_color", ink)
	if news and changed and current == &"warm":
		_FADE.show_for([self], HOLD_SEC, 0.0, false, "modulate:a")
