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
	card.set_corner_radius_all(10)
	card.border_width_left = 3
	card.border_color = ThemeProvider.COLOR_SODIUM
	_panel.add_theme_stylebox_override("panel", card)
	UnslopThemeStyler.glass_surface(_panel, card.bg_color, 0.22)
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
	_label.draw.connect(_draw_milestones)
	rows.add_child(_label)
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
	var ratio := preload("res://scripts/ui/hud_touch_layout.gd").pixel_ratio(get_viewport())
	var least := ceili(10.0 / maxf(0.5, ratio))
	_label.add_theme_font_size_override("font_size", maxi(16, least))
	_head.add_theme_font_size_override("font_size", maxi(13, least))
	_panel.size = Vector2(size.x, 0.0)
	_panel.queue_sort()


# Use the old header line for 2 · 4 · 6. The window, lamp and breaker
# are legible without a translation; the next stop also gets an underline.
func _draw_milestones() -> void:
	if Wave2Flow.get_state() != Wave2Flow.STATE_SCAVENGE:
		return
	var stage := PowerGrid.get_stage(DistrictSceneFactory.DISTRICTS[Wave2Flow.get_district_index()])
	var font := _label.get_theme_font("font")
	var cell := _label.size.x / 3.0
	# All the figures, then all the marks: text and shapes in turn would cost a draw call each.
	for i in 3:
		var at := Vector2(roundf(cell * (i + 0.5)) - 14.0, 2)
		var ink := ThemeProvider.COLOR_SODIUM if stage == i else ThemeProvider.COLOR_TEXT
		_label.draw_string(font, at + Vector2(0, 12), str(2 * (i + 1)), HORIZONTAL_ALIGNMENT_LEFT, -1, _label.get_theme_font_size("font_size"), ink)
	for i in 3:
		var at := Vector2(roundf(cell * (i + 0.5)) - 14.0, 2)
		var ink := ThemeProvider.COLOR_SODIUM if stage == i else ThemeProvider.COLOR_TEXT
		if stage == i:
			_label.draw_rect(Rect2(at + Vector2(0, 14), Vector2(28, 2)), ink)
		var p := at + Vector2(15, 1)
		match i:
			0:
				for pane in 4:
					_label.draw_rect(Rect2(p + Vector2(pane % 2, pane >> 1) * 7, Vector2(5, 5)), ink)
			1:
				_label.draw_rect(Rect2(p + Vector2(-1, -1), Vector2(2, 13)), ink)
				_label.draw_rect(Rect2(p + Vector2(1, -1), Vector2(8, 2)), ink)
				_label.draw_rect(Rect2(p + Vector2(7, 1), Vector2(2, 2)), ink)
				_label.draw_rect(Rect2(p + Vector2(5, 3), Vector2(7, 3)), ink)
			2:
				_label.draw_rect(Rect2(p + Vector2(-1, -1), Vector2(13, 2)), ink)
				_label.draw_rect(Rect2(p + Vector2(-1, 11), Vector2(13, 2)), ink)
				_label.draw_rect(Rect2(p + Vector2(-1, 1), Vector2(2, 10)), ink)
				_label.draw_rect(Rect2(p + Vector2(10, 1), Vector2(2, 10)), ink)
				# The breaker's lever, a leaning bar.
				_label.draw_set_transform(p + Vector2(5.5, 6), 0.46)
				_label.draw_rect(Rect2(-1, -3.4, 2, 6.8), ink)
				_label.draw_set_transform(Vector2.ZERO)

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
	var header: String = I18nSync.t("HUD_OBJECTIVES")
	# Keep the full instruction for narration. The visual line shares the radar width.
	var instruction := I18nSync.t(key, args)
	var objective := instruction
	match key:
		"OBJ_STEP1_PARTS":
			header = ""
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
	# The header has its own quiet line; the relay count keeps that line free for 2 · 4 · 6.
	_head.text = header
	_head.visible = header != ""
	var line := ("\n" if header == "" else "") + objective
	var counted := key == _shown_key and line != _label.text
	var arrived := key != _shown_key
	_shown_key = key
	_label.text = line
	_label.queue_redraw()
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
