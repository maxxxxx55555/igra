extends Control
class_name QuestTrackerHUD

## The radar determines the right edge. The label owns height, not width:
## a localized objective may need several lines without crossing that edge.

const _FADE := preload("res://scripts/ui/hud_fade.gd")
const _SHOW_SEC: float = 9999.0

var _panel: PanelContainer
var _container: PanelContainer
var _label: Label
var _viewport: Viewport

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_line()
	_viewport = get_viewport()
	_viewport.size_changed.connect(_layout_line)
	EventBus.game_state_changed.connect(_on_game_state)
	EventBus.hud_visibility_changed.connect(_on_hud_visibility)
	LocalizationManager.language_changed.connect(_on_language_changed)
	if I18nSync.has_signal(&"locale_changed"):
		I18nSync.locale_changed.connect(_on_language_changed)
	EventBus.settings_changed.connect(_on_setting_changed)
	Wave2Flow.state_changed.connect(_on_flow)
	Wave2Flow.relay_parts_changed.connect(_on_parts)
	_refresh()
	_apply_visibility()

func _on_language_changed(_language: String) -> void:
	_refresh()

func _on_hud_visibility(shown: bool) -> void:
	visible = shown and GameManager.is_playing() and not UIManager.is_hud_blocked()

func _on_flow(_state: StringName, _index: int) -> void:
	_refresh()

func _on_parts(_collected: int, _required: int) -> void:
	_refresh()

func _exit_tree() -> void:
	if is_instance_valid(_viewport) and _viewport.size_changed.is_connected(_layout_line):
		_viewport.size_changed.disconnect(_layout_line)
	if is_instance_valid(EventBus) and EventBus.game_state_changed.is_connected(_on_game_state):
		EventBus.game_state_changed.disconnect(_on_game_state)
	if is_instance_valid(EventBus) and EventBus.hud_visibility_changed.is_connected(_on_hud_visibility):
		EventBus.hud_visibility_changed.disconnect(_on_hud_visibility)
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)
	if is_instance_valid(I18nSync) and I18nSync.locale_changed.is_connected(_on_language_changed):
		I18nSync.locale_changed.disconnect(_on_language_changed)
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.disconnect(_on_setting_changed)
	if is_instance_valid(Wave2Flow) and Wave2Flow.state_changed.is_connected(_on_flow):
		Wave2Flow.state_changed.disconnect(_on_flow)
	if is_instance_valid(Wave2Flow) and Wave2Flow.relay_parts_changed.is_connected(_on_parts):
		Wave2Flow.relay_parts_changed.disconnect(_on_parts)
	_viewport = null

func _build_line() -> void:
	_panel = PanelContainer.new()
	_container = _panel
	_panel.name = "ObjectiveLine"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := Ref3HudDirector.make_objective_card_style()
	card.set_corner_radius_all(10)
	card.border_width_left = 3
	card.border_color = ThemeProvider.COLOR_SODIUM
	_panel.add_theme_stylebox_override("panel", card)
	UnslopThemeStyler.glass_surface(_panel, Color(UnslopThemeStyler.SLATE, 0.90), 0.22)
	add_child(_panel)
	_label = Label.new()
	_label.name = "ObjectiveText"
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_label)
	_layout_line()

func dock_under_radar(at: Vector2, width: float) -> void:
	set_meta(&"ref3_docked", true)
	position = at
	size.x = width
	_layout_line()


func _layout_line() -> void:
	if not is_instance_valid(_panel):
		return
	if not has_meta(&"ref3_docked"):
		var vp := get_viewport_rect().size
		var inset := UiScale.insets(vp)
		size.x = minf(212.0, vp.x - inset.x - inset.z - 32.0)
		position = Vector2(vp.x - inset.z - size.x - 16.0, inset.y + 180.0)
	_panel.size = Vector2(size.x, 0.0)
	_panel.queue_sort()


func _refresh() -> void:
	if _label == null or not is_instance_valid(_label):
		return
	var info: Dictionary = Wave2Flow.get_objective_key_and_args()
	var key: String = String(info.get("key", "OBJ_STEP1_PARTS"))
	var args: Dictionary = info.get("args", {})
	var marker := "› " if SettingsManager.get_setting("objective_markers", false) else ""
	var header: String = I18nSync.t("HUD_OBJECTIVES")
	_label.text = header + "\n" + marker + I18nSync.t(key, args)
	_layout_line()
	_FADE.show_for([_container], _SHOW_SEC)

func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "objective_markers" or key == "clear_objectives":
		_refresh()

func _on_game_state(_state: int) -> void:
	_apply_visibility()

func _apply_visibility() -> void:
	visible = GameManager.is_playing() and not UIManager.is_hud_blocked()
