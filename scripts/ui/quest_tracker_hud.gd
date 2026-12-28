extends Control
class_name QuestTrackerHUD

## The radar determines the right edge. The label owns height, not width:
## a localized objective may need several lines without crossing that edge.

const _FADE := preload("res://scripts/ui/hud_fade.gd")
const _SHOW_SEC: float = 9999.0
## A new objective slides in from the radar's side; a changed count only warms its own line.
const _SLIDE_PX: float = 14.0
const _SLIDE_SEC: float = 0.32
const _COUNT_GLOW_SEC: float = 0.5
const _COUNT_GLOW := Color(1.0, 0.78, 0.42)

var _panel: PanelContainer
var _container: PanelContainer
var _head: Label
var _label: Label
var _viewport: Viewport
var _shown_key: String = ""
var _slide: Tween
var _glow: Tween
var _compass: Control
var _steps: Control
var _have := 0
var _need := 0
var _direction := Vector2.ZERO
var _bearing_left := 0.0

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
	EventBus.district_stage_changed.connect(_on_stage)
	EventBus.boss_spawned.connect(_refresh)
	EventBus.boss_defeated.connect(_refresh)
	Wave2Flow.state_changed.connect(_on_flow)
	Wave2Flow.relay_parts_changed.connect(_on_parts)
	_refresh()
	_apply_visibility()

func _on_language_changed(_language: String) -> void:
	_refresh()

func _on_hud_visibility(shown: bool) -> void:
	visible = shown and GameManager.is_playing() and not UIManager.is_hud_blocked()

func _on_stage(id: StringName, _stage: int) -> void:
	if id == DistrictSceneFactory.DISTRICTS[Wave2Flow.get_district_index()]:
		_refresh()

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
	if is_instance_valid(EventBus) and EventBus.district_stage_changed.is_connected(_on_stage):
		EventBus.district_stage_changed.disconnect(_on_stage)
	if is_instance_valid(EventBus) and EventBus.boss_spawned.is_connected(_refresh):
		EventBus.boss_spawned.disconnect(_refresh)
	if is_instance_valid(EventBus) and EventBus.boss_defeated.is_connected(_refresh):
		EventBus.boss_defeated.disconnect(_refresh)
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
	card.bg_color = Color(0.016, 0.024, 0.032, 0.62)
	card.border_color = ThemeProvider.COLOR_SODIUM
	card.border_width_left = 2
	card.set_corner_radius_all(3)
	card.content_margin_left = 9.0
	card.content_margin_right = 11.0
	card.content_margin_top = 4.0
	card.content_margin_bottom = 5.0
	card.shadow_size = 0
	_panel.add_theme_stylebox_override("panel", card)
	add_child(_panel)
	# A line that has just appeared wraps at no width and asks for a tall card; give the height back once it is laid out.
	_panel.minimum_size_changed.connect(func() -> void: _panel.size.y = 0.0)
	var strip := HBoxContainer.new()
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(strip)
	_compass = Control.new()
	_compass.name = "Bearing"
	_compass.custom_minimum_size.x = 22
	_compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass.draw.connect(_draw_bearing)
	strip.add_child(_compass)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 0)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(rows)
	_head = Label.new()
	_head.name = "ObjectiveHead"
	_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_head.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(_head)
	_label = Label.new()
	_label.name = "ObjectiveText"
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(_label)
	_steps = Control.new()
	_steps.name = "Steps"
	_steps.custom_minimum_size.y = 6.0
	_steps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_steps.draw.connect(_draw_steps)
	rows.add_child(_steps)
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
	# C50-UI-14: True physical >= 16 px floor on objective tracker.
	var ratio := preload("res://scripts/ui/hud_touch_layout.gd").pixel_ratio(get_viewport())
	var least := ThemeProvider.size_step(16.0 / maxf(0.4, minf(1.0, ratio)))
	_label.add_theme_font_size_override("font_size", maxi(16, least))
	_head.add_theme_font_size_override("font_size", maxi(16, least))
	_panel.size = Vector2(size.x, 0.0)
	_panel.queue_sort()


## One short stroke for every relay the district needs, lit as they are found. Every second one, where a stage of the light is bought, is
## taller; the words for it are in the accessible name.
func _draw_steps() -> void:
	var gap := 3.0
	var wide := (_steps.size.x - gap * (_need - 1)) / _need
	for i in _need:
		var tall := 4.0 if i % 2 == 1 else 2.0
		_steps.draw_rect(Rect2(i * (wide + gap), _steps.size.y - tall, wide, tall), ThemeProvider.COLOR_SODIUM if i < _have else Color(0.80, 0.86, 0.90, 0.28))

func _process(delta: float) -> void:
	if is_visible_in_tree() and not get_tree().paused:
		_update_bearing(delta)


# Use the same interaction eligibility as the prompt. Never add map markers.
func _update_bearing(delta: float) -> void:
	_bearing_left -= delta
	if _bearing_left > 0.0:
		return
	_bearing_left = 0.1
	var cam := get_viewport().get_camera_3d()
	var next := Vector2.ZERO
	if _compass.visible and is_instance_valid(cam):
		var best := INF
		for target in get_tree().get_nodes_in_group(&"interactable"):
			if not target is Wave2Interactable or not target.can_interact():
				continue
			var distance := cam.global_position.distance_squared_to(target.global_position)
			if distance < best:
				best = distance
				next = preload("res://scripts/effects/damage_indicator.gd").bearing(cam, target.global_position)
	if not _direction.is_equal_approx(next):
		_direction = next
		_compass.queue_redraw()


func _draw_bearing() -> void:
	if _direction.is_zero_approx():
		return
	var center := (_compass.size * 0.5).round()
	var tail := center - _direction * 7.0
	var wing := _direction.orthogonal() * 7.0
	_compass.draw_colored_polygon(PackedVector2Array([center + _direction * 10.0,
		tail + wing, center - _direction * 3.0, tail - wing]), ThemeProvider.COLOR_SODIUM)


func _refresh() -> void:
	if _label == null or not is_instance_valid(_label):
		return
	var info: Dictionary = Wave2Flow.get_objective_key_and_args()
	var key: String = String(info.get("key", "OBJ_STEP1_PARTS"))
	var args: Dictionary = info.get("args", {})
	_compass.visible = bool(SettingsManager.get_setting("objective_markers", false)) and key in ["OBJ_STEP1_PARTS", "OBJ_STEP2_FUSEBOX", "OBJ_STEP3_GATE", "PROMPT_GATE_FINAL"]
	set_process(_compass.visible)
	_bearing_left = 0.0
	_update_bearing(0.0)
	var header := ""
	# Keep the full instruction for narration. The visual line shares the radar width.
	var instruction := I18nSync.t(key, args)
	var objective := instruction
	match key:
		"OBJ_STEP1_PARTS":
			_have = int(args.have)
			_need = int(args.need)
			objective = tr(&"HUD_FIND_RELAYS") + " %d/%d" % [args.have, args.need]
		"OBJ_STEP2_FUSEBOX":
			objective = tr(&"HUD_REPAIR_GRID")
		"OBJ_STEP3_GATE":
			objective = tr(&"HUD_REACH_GATE") + " › " + str(args.get("next", ""))
		"PROMPT_GATE_FINAL":
			var boss := get_tree().get_first_node_in_group(&"architect") as BossMonster
			if is_instance_valid(boss) and not boss.is_queued_for_deletion() and boss.hp > 0.0:
				header = I18nSync.t("BOSS_APPEARS")
				objective = I18nSync.t("ACH_13_DESC")
				instruction = header + ". " + objective
	if key == "OBJ_STEP1_PARTS":
		_label.accessibility_name = instruction + ". 2: " + I18nSync.t("MAP_STAGE_1") + ". 4: " + I18nSync.t("MAP_STAGE_2") + ". 6: " + I18nSync.t("PROMPT_REPAIR_FUSEBOX")
	else:
		_label.accessibility_name = instruction
	_steps.visible = key == "OBJ_STEP1_PARTS" and _need > 0
	_steps.queue_redraw()
	_head.text = header
	_head.visible = header != ""
	var counted := key == _shown_key and objective != _label.text
	var arrived := key != _shown_key
	_shown_key = key
	_label.text = objective
	_layout_line()
	if arrived:
		_slide_in()
	elif counted:
		_warm_count()
	_FADE.show_for([_container], _SHOW_SEC)

func _slide_in() -> void:
	if _slide != null and _slide.is_valid():
		_slide.kill()
	_panel.position.x = 0.0
	if not is_visible_in_tree() or bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		return
	_panel.position.x = _SLIDE_PX
	_panel.modulate.a = 0.0
	_slide = create_tween()
	_slide.tween_property(_panel, "position:x", 0.0, _SLIDE_SEC).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _warm_count() -> void:
	if _glow != null and _glow.is_valid():
		_glow.kill()
	_label.self_modulate = Color.WHITE
	if not is_visible_in_tree() or bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		return
	_label.self_modulate = _COUNT_GLOW
	_glow = create_tween()
	_glow.tween_property(_label, "self_modulate", Color.WHITE, _COUNT_GLOW_SEC).set_trans(Tween.TRANS_SINE)

func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "objective_markers" or key == "clear_objectives":
		_refresh()

func _on_game_state(_state: int) -> void:
	_apply_visibility()

func _apply_visibility() -> void:
	visible = GameManager.is_playing() and not UIManager.is_hud_blocked()
