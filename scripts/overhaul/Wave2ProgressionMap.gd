class_name Wave2ProgressionMap
extends CanvasLayer

## Dual-layer Map & Progression System for Last Streetlight (V12 Reference #3 Clean Edition):
## 1) True circular top-right radar minimap (zero black square, single 'N' tick, clean district label).
## 2) Full Game Overview Map with 2 tabs:
##    - Tab 0: Smooth high-res ImageTexture fog-of-war District Blueprint (only illuminated zones,
##             building outlines, streetlamp halos, player arrow — ZERO enemies, ZERO items).
##    - Tab 1: Organic glowing 11-District City Progression Map in Reference #3 charcoal & amber.

signal map_opened
signal map_closed
signal district_inspected(district_index: int)
signal travel_requested(district_index: int)

const _TOUCH_LAYOUT := preload("res://scripts/ui/hud_touch_layout.gd")
const COL_BG_DEEP: Color = Color(0.0235, 0.0588, 0.0745, 0.98)      # #060f13
const COL_BRASS: Color = Color(0.7882, 0.6353, 0.2902, 1.0)         # #c9a24a
const COL_BRONZE: Color = Color(0.3529, 0.2902, 0.1647, 0.92)       # #5a4a2a
const COL_AMBER: Color = Color(0.8314, 0.6627, 0.3059, 1.0)         # #d4a94e
const COL_TEXT_MAIN: Color = Color(0.902, 0.871, 0.784, 1.0)        # #e6dec8
const COL_TEXT_MUTED: Color = Color(0.569, 0.620, 0.643, 1.0)       # #919ea4
const COL_BLDG_EDGE: Color = Color(0.333, 0.451, 0.510, 0.92)

const TOTAL_DISTRICTS: int = 11
const STAGE_KEYS: Array[String] = ["MAP_STAGE_0", "MAP_STAGE_1", "MAP_STAGE_2", "MAP_STAGE_3"]
const FOG_GRID_RES: int = 256

const CITY_NODE_UV := Style3OrganicCityMap.COORDS

var _world_min: Vector2 = Vector2(-60.0, -60.0)
var _world_max: Vector2 = Vector2(60.0, 60.0)
var _blueprint := ProgressiveBlueprint.new()
var _fog_texture: ImageTexture
var _fog_bounds := Rect2()
# Cartography appends discoveries in place and replaces the dictionary on load.
# The count is its discovery revision. Identity catches equal-size save swaps.
var _fog_district := ""
var _fog_cells: Dictionary = {}
var _fog_revision := -1
var _zoom: float = 1.0
var _pan := Vector2.ZERO
var _touches: Dictionary = {}

var _buildings: Array[Rect2] = []
var _lit_lamps: Array[Vector2] = []
var _exit_gate_pos: Vector2 = Vector2.ZERO
var _exit_gate_exists: bool = false
var _exit_gate_unlocked: bool = false
var _player_xz: Vector2 = Vector2.ZERO
var _player_yaw: float = 0.0
var _has_player_pose: bool = false

var _current_district_idx: int = 0
var _completed_districts: Dictionary = {}
var _selected_district_idx: int = 0
var _active_tab: int = 1
var _beam_on := false
var _beam_range := 12.0
var _beam_angle := 26.0
var _is_full_open: bool = false
var _hud_shown: bool = true

# UI nodes
var _mini_btn: Button = null
var _mini_canvas: Control = null
var _mini_title: Label = null
var _docked_quest: QuestTrackerHUD
var _mini_hint: Label = null
var _overlay_root: Control = null
var _title_lbl: Label = null
var _tab_district_btn: Button = null
var _tab_city_btn: Button = null
var _close_btn: Button = null
var _live_warning: Button
var _full_canvas: Control = null
var _legend_lbl: Label = null
var _info_lbl: Label = null
var _travel_btn: Button
# Two presses where the way back closes: the first one shows the warning.
var _final_step_shown := false
var _district_buttons: Array[Button] = []
var _tight_map := false
var _strip_style: StyleBoxFlat
var _map_card: PanelContainer
var _choice_label: Label
var _shop_button: Button
var _shopping := false
var _supply_button: Button
var _ad_button: Button
var _ad_privacy_button: Button
var _bonus_poll: Timer
var _atlas_elapsed := 0.0
var _hovered_district := -1
var _map_viewport: Viewport
var _map_tree: SceneTree


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 95
	add_to_group(&"progressive_map")
	_build_ui()
	EventBus.ui_screen_closed.connect(_return_from_shop)
	MapBonuses.changed.connect(_refresh_bonus_controls)
	Wave2Flow.relay_parts_changed.connect(_on_parts_changed)
	EventBus.district_stage_changed.connect(_on_stage_changed)
	LocalizationManager.language_changed.connect(_on_language_changed)
	_layout_safe_area()
	_map_viewport = get_viewport()
	if not _map_viewport.size_changed.is_connected(_layout_safe_area):
		_map_viewport.size_changed.connect(_layout_safe_area)
	if not UniversalMobileViewport.insets_changed.is_connected(_layout_safe_area):
		UniversalMobileViewport.insets_changed.connect(_layout_safe_area)
	if EventBus != null:
		if EventBus.has_signal(&"hud_visibility_changed") and not EventBus.hud_visibility_changed.is_connected(_on_hud_vis_changed):
			EventBus.hud_visibility_changed.connect(_on_hud_vis_changed)
		if EventBus.has_signal(&"game_state_changed") and not EventBus.game_state_changed.is_connected(_on_game_state_changed):
			EventBus.game_state_changed.connect(_on_game_state_changed)
	Routes.route_changed.connect(_on_route_changed)
	_map_tree = get_tree()
	_map_tree.scene_changed.connect(_sync_minimap_visibility)
	UIManager.live_stack_changed.connect(_sync_minimap_visibility)
	_sync_minimap_visibility()
	refresh_localization()


func _process(delta: float) -> void:
	# A direct tree pause or an onboarding group change need not emit a HUD event.
	_sync_minimap_visibility()
	if _shopping or not _is_full_open or _active_tab != 1 or bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		return
	# The filament moves at survey-table speed; avoid rebuilding every label
	# and survey feature at the gameplay frame rate for a subpixel phase change.
	_atlas_elapsed += delta
	if _atlas_elapsed >= 1.0 / 24.0:
		_atlas_elapsed = fmod(_atlas_elapsed, 1.0 / 24.0)
		_full_canvas.queue_redraw()


func _exit_tree() -> void:
	if Routes.route_changed.is_connected(_on_route_changed):
		Routes.route_changed.disconnect(_on_route_changed)
	if is_instance_valid(_map_tree) and _map_tree.scene_changed.is_connected(_sync_minimap_visibility):
		_map_tree.scene_changed.disconnect(_sync_minimap_visibility)
	_map_tree = null
	if UIManager.live_stack_changed.is_connected(_sync_minimap_visibility):
		UIManager.live_stack_changed.disconnect(_sync_minimap_visibility)
	if is_instance_valid(Wave2Flow) and Wave2Flow.relay_parts_changed.is_connected(_on_parts_changed):
		Wave2Flow.relay_parts_changed.disconnect(_on_parts_changed)
	if is_instance_valid(EventBus) and EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_stage_changed)
	if is_instance_valid(EventBus) and EventBus.ui_screen_closed.is_connected(_return_from_shop):
		EventBus.ui_screen_closed.disconnect(_return_from_shop)
	_fog_texture = null
	_fog_cells = {}
	if is_instance_valid(_map_viewport) and _map_viewport.size_changed.is_connected(_layout_safe_area):
		_map_viewport.size_changed.disconnect(_layout_safe_area)
	if UniversalMobileViewport.insets_changed.is_connected(_layout_safe_area):
		UniversalMobileViewport.insets_changed.disconnect(_layout_safe_area)
	_map_viewport = null
	if is_instance_valid(MapBonuses):
		if MapBonuses.changed.is_connected(_refresh_bonus_controls):
			MapBonuses.changed.disconnect(_refresh_bonus_controls)
		if _is_full_open:
			MapBonuses.cancel_unshown_ad()
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)
	if is_instance_valid(EventBus):
		if EventBus.hud_visibility_changed.is_connected(_on_hud_vis_changed):
			EventBus.hud_visibility_changed.disconnect(_on_hud_vis_changed)
		if EventBus.game_state_changed.is_connected(_on_game_state_changed):
			EventBus.game_state_changed.disconnect(_on_game_state_changed)
	if not is_instance_valid(UIManager) or not UIManager.is_inside_tree():
		return
	UIManager._open_blocking.erase(&"map_shop")
	_shopping = false
	UIManager._open_blocking.erase(&"progressive_map")
	UIManager.sync_modal_cover()
	if _is_full_open and is_instance_valid(GameManager) and GameManager.is_playing() and not UIManager.is_hud_blocked():
		InputService.refresh_mouse_mode()
		UIManager.restore_hud()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		refresh_localization()


func _unhandled_input(event: InputEvent) -> void:
	if _shopping:
		return
	if event.is_action_pressed("toggle_map") or (event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and (event as InputEventKey).keycode == KEY_M):
		toggle_full_map()
		get_viewport().set_input_as_handled()
	elif _is_full_open and event.is_action_pressed("ui_cancel"):
		close_full_map()
		get_viewport().set_input_as_handled()


func configure_district(district_index: int, world_min_xz: Vector2, world_max_xz: Vector2, building_rects: Array[Rect2], gate_xz: Vector2, has_gate: bool) -> void:
	_current_district_idx = clampi(district_index, 0, TOTAL_DISTRICTS - 1)
	_selected_district_idx = _current_district_idx
	_world_min = world_min_xz
	_world_max = Vector2(maxf(world_min_xz.x + 8.0, world_max_xz.x), maxf(world_min_xz.y + 8.0, world_max_xz.y))
	_has_player_pose = false
	_touches.clear()
	_buildings = building_rects.duplicate()
	_lit_lamps.clear()
	_exit_gate_pos = gate_xz
	_exit_gate_exists = has_gate
	_exit_gate_unlocked = false
	_zoom = 1.0
	_pan = Vector2.ZERO
	refresh_localization()
	_redraw_all()


func set_progression_state(district_index: int, completed_indices: Array, _step_index: int, gate_unlocked: bool) -> void:
	_current_district_idx = clampi(district_index, 0, TOTAL_DISTRICTS - 1)
	_completed_districts.clear()
	for idx in completed_indices:
		_completed_districts[int(idx)] = true
	_exit_gate_unlocked = gate_unlocked
	refresh_localization()
	_redraw_all()


func update_player_illumination(player_world_pos: Vector3, player_yaw_rad: float, flashlight_on: bool, flashlight_range_m: float = 12.0, half_angle_degrees: float = 26.0, lamp_origin: Vector3 = Vector3.INF) -> void:
	_player_xz = Vector2(player_world_pos.x, player_world_pos.z)
	_beam_on = flashlight_on
	_beam_range = flashlight_range_m
	_beam_angle = half_angle_degrees
	_player_yaw = player_yaw_rad
	_has_player_pose = true
	# The atlas has its own clock. Walking must not resubmit all its text.
	if not _is_full_open or _active_tab == 0:
		_redraw_all()


func clear_lit_streetlights() -> void:
	_lit_lamps.clear()
	_redraw_all()


func register_lit_streetlight(lamp_world_pos: Vector3, light_radius_m: float = 9.0) -> void:
	if light_radius_m < 5.0:
		return
	var pt: Vector2 = Vector2(lamp_world_pos.x, lamp_world_pos.z)
	for existing in _lit_lamps:
		if existing.distance_squared_to(pt) < 1.0:
			return
	_lit_lamps.append(pt)
	_redraw_all()


func toggle_full_map() -> void:
	if _shopping:
		return
	if _is_full_open:
		close_full_map()
	else:
		open_full_map(0)


func open_full_map(default_tab: int = 0) -> void:
	if _is_full_open or UIManager.is_hud_blocked() or get_tree().has_group(&"onboarding_open"):
		return
	_is_full_open = true
	_selected_district_idx = _current_district_idx
	UIManager._open_blocking.append(&"progressive_map")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_active_tab = clampi(default_tab, 0, 1)
	if _overlay_root != null:
		_overlay_root.visible = true
		UIManager.sync_modal_cover()
	if _mini_btn != null:
		_mini_btn.visible = false
	if _mini_title != null:
		_mini_title.visible = false
	if EventBus != null and EventBus.has_signal(&"hud_visibility_changed"):
		EventBus.hud_visibility_changed.emit(false)
	_update_tab_visuals()
	_refresh_bonus_controls()
	_bonus_poll.start()
	refresh_localization()
	_redraw_all()
	map_opened.emit()


func close_full_map() -> void:
	if not _is_full_open:
		return
	_is_full_open = false
	_hovered_district = -1
	_bonus_poll.stop()
	MapBonuses.cancel_unshown_ad()
	UIManager._open_blocking.erase(&"map_shop")
	if _shopping:
		_shopping = false
		var screens := get_parent().get_node_or_null("Screens")
		if screens != null and screens.is_in_group(&"modal_screens"):
			screens.hide_all()
	UIManager._open_blocking.erase(&"progressive_map")
	UIManager.sync_modal_cover()
	if not UIManager.is_hud_blocked():
		InputService.refresh_mouse_mode()
	_touches.clear()
	if _overlay_root != null:
		_overlay_root.visible = false
	UIManager.restore_hud()
	_sync_minimap_visibility()
	map_closed.emit()


func is_full_map_open() -> bool:
	return _is_full_open


func refresh_localization() -> void:
	if _mini_title != null:
		if _current_district_idx == 0:
			_mini_title.text = "01 · " + _district_name(0)
		else:
			_mini_title.text = I18nSync.t("MAP_MINI_HEADER", {"cur": _current_district_idx + 1, "total": TOTAL_DISTRICTS})
	if _mini_hint != null:
		_mini_hint.text = ""
	if _title_lbl != null:
		_title_lbl.text = I18nSync.t("MAP_TITLE_FULL", {})
	if _tab_district_btn != null:
		_tab_district_btn.text = I18nSync.t("MAP_TAB_DISTRICT", {})
	if _tab_city_btn != null:
		_tab_city_btn.text = I18nSync.t("MAP_TAB_CITY", {})
	if _close_btn != null:
		_close_btn.text = I18nSync.t("UI_CLOSE", {})
	if _legend_lbl != null:
		# The legend is a translated string, not a literal in the script.
		_legend_lbl.text = Style3OrganicCityMap.get_legend(_active_tab == 1)
	_refresh_selected_district_info()


func _build_ui() -> void:
	# 1. TRUE Circular Radar Minimap Button (transparent StyleBoxEmpty -> ZERO black square!)
	_mini_btn = Button.new()
	_mini_btn.name = "Wave2MinimapBtn"
	_mini_btn.hide()
	_mini_btn.focus_mode = Control.FOCUS_NONE
	_mini_btn.flat = true
	var empty_sb := StyleBoxEmpty.new()
	for st: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
		_mini_btn.add_theme_stylebox_override(st, empty_sb)
	_mini_btn.pressed.connect(func() -> void: open_full_map(0))
	add_child(_mini_btn)

	_mini_canvas = Control.new()
	_mini_canvas.name = "MinimapCanvas"
	_mini_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mini_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_mini_canvas.draw.connect(_draw_minimap)
	_mini_btn.add_child(_mini_canvas)
	var mask := ShaderMaterial.new()
	mask.shader = UnslopThemeStyler.GLASS_SHADER
	mask.set_shader_parameter(&"radar_glass", true)
	_mini_canvas.resized.connect(func() -> void: mask.set_shader_parameter(&"rect_px", _mini_canvas.size))
	mask.set_shader_parameter(&"rect_px", _mini_canvas.size)
	_mini_canvas.material = mask
	_mini_canvas.clip_contents = true

	_mini_title = Label.new()
	_mini_title.name = "MinimapDistrictLabel"
	_mini_title.hide()
	_mini_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mini_title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_mini_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_mini_title.minimum_size_changed.connect(_layout_safe_area, CONNECT_DEFERRED)
	_mini_title.add_theme_font_size_override("font_size", 11)
	_mini_title.add_theme_color_override("font_color", COL_AMBER)
	_mini_title.add_theme_color_override("font_outline_color", COL_BG_DEEP)
	_mini_title.add_theme_constant_override("outline_size", 0)
	_mini_title.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	# One pass of letters on a smoked strip: a bright wall behind the radar must not swallow the name.
	var strip := StyleBoxFlat.new()
	strip.bg_color = Color(0.016, 0.024, 0.032, 0.62)
	strip.set_corner_radius_all(4)
	strip.content_margin_left = 8.0
	strip.content_margin_right = 8.0
	_mini_title.add_theme_stylebox_override("normal", strip)
	_mini_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_mini_title)

	_mini_hint = Label.new()
	_mini_hint.visible = false
	add_child(_mini_hint)

	# 2. Full-Screen Modal Map Overlay (opaque dark charcoal backdrop, zero bleed!)
	_overlay_root = Control.new()
	_overlay_root.name = "Wave2FullMapOverlay"
	_overlay_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay_root.visible = false
	_overlay_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay_root)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = UnslopThemeStyler.COAL
	_overlay_root.add_child(dim)

	var card := PanelContainer.new()
	_map_card = card
	card.name = "MapModalCard"
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.offset_left = 36.0
	card.offset_right = -36.0
	card.offset_top = 28.0
	card.offset_bottom = -28.0
	card.theme = CraftThemeBridge.build()
	_overlay_root.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	card.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	vbox.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_lbl)
	UnslopThemeStyler.UIWindowFrame.apply(card, _title_lbl)
	_live_warning = UIManager.make_live_warning(&"progressive_map", close_full_map)
	header.add_child(_live_warning)

	_tab_city_btn = _make_action_btn(160.0, 56.0)
	_tab_city_btn.pressed.connect(func() -> void: _set_tab(1))
	header.add_child(_tab_city_btn)

	_tab_district_btn = _make_action_btn(160.0, 56.0)
	_tab_district_btn.pressed.connect(func() -> void: _set_tab(0))
	header.add_child(_tab_district_btn)

	_close_btn = _make_action_btn(110.0, 56.0)
	_close_btn.pressed.connect(close_full_map)
	header.add_child(_close_btn)

	_full_canvas = Control.new()
	_full_canvas.name = "FullMapCanvas"
	_full_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_full_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_full_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_full_canvas.clip_contents = true
	_full_canvas.draw.connect(_draw_full_map)
	_full_canvas.resized.connect(_position_city_buttons)
	_full_canvas.gui_input.connect(_on_map_input)
	vbox.add_child(_full_canvas)

	_district_buttons.clear()
	var hit_only := StyleBoxEmpty.new()
	for i in range(TOTAL_DISTRICTS):
		var db := Button.new()
		db.flat = true
		db.focus_mode = Control.FOCUS_NONE
		db.custom_minimum_size = Vector2(56.0, 56.0)
		# The hit target is thumb-sized, but its feedback follows the pin,
		# never a square Button hover style over the map lettering.
		for state: StringName in [&"normal", &"hover", &"focus", &"pressed", &"hover_pressed"]:
			db.add_theme_stylebox_override(state, hit_only)
		db.mouse_entered.connect(_hover_district.bind(i))
		db.mouse_exited.connect(_leave_district.bind(i))
		db.button_down.connect(_hover_district.bind(i))
		db.button_up.connect(_leave_district.bind(i))
		db.pressed.connect(_select_district.bind(i))
		_full_canvas.add_child(db)
		_district_buttons.append(db)

	var footer := VBoxContainer.new()
	footer.add_theme_constant_override("separation", 4)
	vbox.add_child(footer)

	var info_row := HBoxContainer.new()
	info_row.add_theme_constant_override("separation", 12)
	footer.add_child(info_row)
	_info_lbl = Label.new()
	_info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_lbl.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_BODY)
	_info_lbl.add_theme_color_override("font_color", COL_TEXT_MAIN)
	info_row.add_child(_info_lbl)
	_travel_btn = _make_docked_supply_btn(160.0, 48.0)
	_travel_btn.name = "TravelButton"
	_travel_btn.pressed.connect(_travel)
	info_row.add_child(_travel_btn)

	_legend_lbl = Label.new()
	_legend_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legend_lbl.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_SMALL)
	_legend_lbl.add_theme_color_override("font_color", COL_TEXT_MUTED)
	footer.add_child(_legend_lbl)
	_build_bonus_controls(vbox)


func _build_bonus_controls(parent: VBoxContainer) -> void:
	var strip := PanelContainer.new()
	strip.name = "MapFooterStrip"
	var strip_sb := StyleBoxFlat.new()
	_strip_style = strip_sb
	strip_sb.bg_color = Color("#0d1217")
	strip_sb.border_color = Color("#2e353f")
	strip_sb.border_width_top = 1
	strip_sb.border_width_left = 0
	strip_sb.border_width_right = 0
	strip_sb.border_width_bottom = 0
	strip_sb.content_margin_left = 14.0
	strip_sb.content_margin_right = 14.0
	strip_sb.content_margin_top = 10.0
	strip_sb.content_margin_bottom = 10.0
	strip.add_theme_stylebox_override("panel", strip_sb)
	parent.add_child(strip)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	actions.alignment = BoxContainer.ALIGNMENT_END
	strip.add_child(actions)

	_choice_label = Label.new()
	_choice_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_choice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_choice_label.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_BODY)
	_choice_label.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	_choice_label.hide()
	actions.add_child(_choice_label)
	_shop_button = _make_docked_supply_btn(128.0, 48.0)
	_shop_button.pressed.connect(_open_upgrade_shop)
	_shop_button.hide()
	actions.add_child(_shop_button)

	_supply_button = _make_docked_supply_btn(240.0, 48.0)
	_supply_button.pressed.connect(_claim_supply)
	actions.add_child(_supply_button)

	_ad_button = _make_docked_supply_btn(200.0, 48.0)
	_ad_button.pressed.connect(_watch_ad)
	_ad_button.hide()
	actions.add_child(_ad_button)

	_ad_privacy_button = _make_docked_supply_btn(130.0, 48.0)
	_ad_privacy_button.pressed.connect(MapBonuses.open_privacy_options)
	_ad_privacy_button.hide()
	actions.add_child(_ad_privacy_button)

	_bonus_poll = Timer.new()
	_bonus_poll.wait_time = 1.0
	_bonus_poll.timeout.connect(_refresh_bonus_controls)
	add_child(_bonus_poll)


func _make_docked_supply_btn(min_w: float, min_h: float) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(min_w, maxf(48.0, min_h))
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", ThemeProvider.heading_font())
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_color_override("font_color", Color("#f0c46c"))
	b.add_theme_color_override("font_hover_color", Color("#ffe4a3"))
	b.add_theme_color_override("font_pressed_color", Color("#fff2cc"))
	b.add_theme_color_override("font_disabled_color", Color("#73818e"))

	var norm := _make_clean_btn_box(Color("#191e24"), Color("#c99236"), 1, 2)
	var hov := _make_clean_btn_box(Color("#25292e"), Color("#f0c46c"), 1, 2)
	var prs := _make_clean_btn_box(Color("#302d24"), Color("#f0c46c"), 2, 2)
	var dis := _make_clean_btn_box(Color("#12181f"), Color("#2e353f"), 1, 2)
	b.add_theme_stylebox_override("normal", norm)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", prs)
	b.add_theme_stylebox_override("disabled", dis)
	b.add_theme_stylebox_override("focus", norm)
	return b


func _make_clean_btn_box(bg: Color, border: Color, border_w: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_w
	sb.border_width_top = border_w
	sb.border_width_right = border_w
	sb.border_width_bottom = border_w
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = 18.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb


func _on_language_changed(_language: String) -> void:
	refresh_localization()
	_refresh_bonus_controls()


static func first_upgrade_choice() -> String:
	var balance := CoinWallet.get_coins()
	var cost := ShopService.get_item(&"upgrade_backpack_slots").final_price_coins()
	if balance < cost:
		return ""
	for item: ShopItem in ShopService.catalog_by_kind(ShopItem.Kind.UPGRADE):
		if ShopService.is_owned(item.id):
			return ""
	var beam := ShopService.get_item(&"upgrade_flashlight_brightness").final_price_coins()
	if balance >= beam:
		return LocalizationManager.tf("DAILY_SHOP_BOTH", [cost, beam])
	return LocalizationManager.tf("DAILY_SHOP_CHOICE", [cost, beam - balance, beam])


func _open_upgrade_shop() -> void:
	var screens := get_parent().get_node_or_null("Screens")
	if screens == null or _shopping or not _is_full_open or MapBonuses.ad_in_progress():
		return
	# Back prioritizes progressive_map over Screens. Keep the HUD blocked
	# through hide_all(), but let Screens take Back until it closes.
	_shopping = true
	_touches.clear()
	_overlay_root.hide()
	_bonus_poll.stop()
	UIManager._open_blocking.erase(&"progressive_map")
	UIManager._open_blocking.append(&"map_shop")
	UIManager.sync_modal_cover()
	screens.show_screen("Shop")
	if _shopping:
		screens._on_shop_tab(0)


func _return_from_shop(screen: String) -> void:
	# Other UIManager sheets also emit this signal. Only Screens.hide_all
	# releases the shop, including when Android Back closes it.
	if not _shopping or screen != "all":
		return
	if not GameManager.is_playing():
		close_full_map()
		return
	_shopping = false
	UIManager._open_blocking.erase(&"map_shop")
	UIManager._open_blocking.append(&"progressive_map")
	_overlay_root.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	UIManager.sync_modal_cover()
	_refresh_bonus_controls()
	_bonus_poll.start()


func _refresh_choice() -> void:
	var at_exit := _current_district_idx == 0 and _power_stage(0) == DistrictData.Stage.FULL
	_choice_label.text = first_upgrade_choice() if at_exit else ""
	_choice_label.visible = not _choice_label.text.is_empty()
	_shop_button.visible = _choice_label.visible
	_shop_button.text = LocalizationManager.t("SHOP_COINS")
	_shop_button.disabled = MapBonuses.ad_in_progress()


func _refresh_bonus_controls() -> void:
	if not _is_full_open:
		return
	_refresh_choice()
	var wait := MapBonuses.supply_wait()
	_supply_button.disabled = wait != 0
	if wait < 0:
		_supply_button.text = LocalizationManager.t("MAP_SUPPLY_UNAVAILABLE")
	elif wait > 0:
		_supply_button.text = LocalizationManager.tf("MAP_SUPPLY_COOLDOWN", [wait / 3600, (wait % 3600) / 60, wait % 60])
	else:
		_supply_button.text = LocalizationManager.tf("MAP_SUPPLY_CLAIM", [MapBonuses.supply_coins()])

	var ad_online := MapBonuses.supply_requires_ad()
	var slots := MapBonuses.ad_slots() if ad_online else 0
	var pending := MapBonuses.ad_in_progress()
	_ad_button.visible = ad_online
	_ad_button.disabled = slots <= 0 or pending
	if pending:
		_ad_button.text = LocalizationManager.t("MAP_AD_WAIT")
	elif slots <= 0:
		_ad_button.text = LocalizationManager.t("MAP_AD_LIMIT")
	else:
		_ad_button.text = LocalizationManager.tf("MAP_AD_WATCH", [MapBonuses.ad_coins(), slots])
	_ad_privacy_button.text = LocalizationManager.t("MAP_AD_PRIVACY")
	_ad_privacy_button.visible = MapBonuses.is_privacy_options_required()
	_ad_privacy_button.disabled = pending


func _claim_supply() -> void:
	if MapBonuses.claim_supply():
		EventBus.toast_requested.emit(LocalizationManager.tf("MAP_BONUS_CREDITED", [MapBonuses.supply_coins()]), "success")
	else:
		EventBus.toast_requested.emit(LocalizationManager.t("MAP_SUPPLY_UNAVAILABLE"), "danger")
	_refresh_bonus_controls()


func _watch_ad() -> void:
	if MapBonuses.supply_requires_ad():
		MapBonuses.watch_ad()
	_refresh_bonus_controls()


func _layout_safe_area() -> void:
	if get_viewport() == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	layout_in_safe_area(vp, UiScale.insets(vp))


func layout_in_safe_area(vp_size: Vector2, inset: Vector4) -> void:
	if _map_card != null:
		var target := Style3OrganicCityMap.touch_px(_close_btn)
		# Keep space for the pins when the header, legend and supply row
		# would otherwise consume most of a landscape phone's height.
		_tight_map = vp_size.x - inset.x - inset.z < 20.0 * target or vp_size.y - inset.y - inset.w < 9.0 * target
		var frame := _map_card.get_theme_stylebox("panel")
		frame.content_margin_top = 5.0 if _tight_map else 14.0
		frame.content_margin_bottom = frame.content_margin_top
		frame.content_margin_left = 8.0 if _tight_map else 22.0
		frame.content_margin_right = frame.content_margin_left
		_strip_style.content_margin_top = 3.0 if _tight_map else 10.0
		_strip_style.content_margin_bottom = _strip_style.content_margin_top
		# A row of its own on a small phone would push the pins into one another.
		var travel_row := _supply_button.get_parent() if _tight_map else _info_lbl.get_parent()
		if _travel_btn.get_parent() != travel_row:
			_travel_btn.reparent(travel_row, false)
		_title_lbl.visible = not _tight_map
		# C50-UI-15: Short non-clipping compact badge on 800x360/720x405 so shield passes 39/39 at all 3 sizes!
		_live_warning.call(&"set_compact", _tight_map)
		_live_warning.custom_minimum_size.x = maxf(target, 96.0) if _tight_map else 220.0
		_live_warning.size_flags_horizontal = Control.SIZE_FILL
		_live_warning.clip_text = false
		_tab_city_btn.custom_minimum_size.x = target if _tight_map else 160.0
		_tab_district_btn.custom_minimum_size.x = target if _tight_map else 160.0
		_close_btn.custom_minimum_size.x = target if _tight_map else 110.0
		for button: Button in [_tab_city_btn, _tab_district_btn, _close_btn, _live_warning]:
			button.custom_minimum_size.y = target if _tight_map else maxf(56.0, target)
		for button: Button in [_supply_button, _shop_button, _ad_button, _ad_privacy_button, _travel_btn]:
			button.custom_minimum_size.y = target
		var compact := target > 64.0
		# Reclaim the taller pressed targets from the gaps, not the city pins.
		_full_canvas.get_parent_control().add_theme_constant_override(&"separation", 3 if _tight_map else 10)
		for button: Button in [_tab_city_btn, _tab_district_btn, _close_btn, _supply_button, _shop_button, _ad_button, _ad_privacy_button, _travel_btn]:
			Style3OrganicCityMap.fit_font(button, 24 if compact else 18)
		Style3OrganicCityMap.fit_font(_live_warning, 24 if compact else 18)
		Style3OrganicCityMap.fit_font(_info_lbl, 28 if compact else 18)
		Style3OrganicCityMap.fit_font(_legend_lbl, 22 if compact else 16)
		Style3OrganicCityMap.fit_font(_choice_label, ThemeProvider.FONT_SIZE_BODY)
		Style3OrganicCityMap.fit_font(_title_lbl, 24)
		_position_city_buttons()
		_map_card.offset_left = inset.x + 4.0 if _tight_map else maxf(26.0, inset.x + 12.0)
		_map_card.offset_top = inset.y + 4.0 if _tight_map else maxf(24.0, inset.y + 12.0)
		_map_card.offset_right = -(inset.z + 4.0 if _tight_map else maxf(26.0, inset.z + 12.0))
		_map_card.offset_bottom = -(inset.w + 4.0 if _tight_map else maxf(24.0, inset.w + 12.0))
	var d: float = _TOUCH_LAYOUT.radar_side(get_viewport())
	var pause_reserve: float = _TOUCH_LAYOUT.pause_extent(get_viewport()) + 12.0
	var x0: float = vp_size.x - inset.z - 16.0 - pause_reserve - d
	var y0: float = clampf(inset.y + 18.0, inset.y, maxf(inset.y, vp_size.y - inset.w - d - 27.0))
	if _mini_btn != null:
		_mini_btn.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_mini_btn.position = Vector2(x0, y0)
		_mini_btn.custom_minimum_size = Vector2(d, d)
		_mini_btn.size = Vector2(d, d)
	var caption_bottom := y0 + d + 27.0
	if _mini_title != null:
		# C50-UI-14: >= 16 px readable district title on mobile radar.
		Style3OrganicCityMap.fit_font(_mini_title, 16)
		_mini_title.set_anchors_preset(Control.PRESET_TOP_LEFT)
		var caption_w := _mini_title.get_combined_minimum_size().x
		_mini_title.position = Vector2(clampf(x0 + (d - caption_w) * 0.5, inset.x, vp_size.x - inset.z - caption_w), y0 + d + 3.0)
		_mini_title.size = Vector2(caption_w, maxf(18.0, _mini_title.get_combined_minimum_size().y))
		caption_bottom = maxf(caption_bottom, _mini_title.position.y + _mini_title.size.y + 6.0)
	# Reference #3: the ЗАДАНИЕ card docks directly under the circular radar,
	# never floating over the street and never as an empty top-centre box.
	_dock_objective_card(x0, caption_bottom)
	_redraw_all()


## The radar owns the anchor: the objective tracker's left edge lines up with
## the radar's left edge and its top sits just under the district caption.
func _dock_objective_card(radar_x: float, radar_bottom_y: float) -> void:
	if not is_instance_valid(_docked_quest):
		var quest_hits := UIManager.find_children("QuestHUD", "", true, false)
		_docked_quest = quest_hits[0] as QuestTrackerHUD if not quest_hits.is_empty() else null
	if _docked_quest == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var inset: Vector4 = UiScale.insets(vp)
	var w: float = clampf(vp.x - inset.z - 18.0 - radar_x, 150.0, 300.0)
	_docked_quest.dock_under_radar(Vector2(radar_x, radar_bottom_y), w)


func _set_tab(tab_idx: int) -> void:
	_hovered_district = -1
	_touches.clear()
	_active_tab = clampi(tab_idx, 0, 1)
	if _active_tab == 0:
		_selected_district_idx = _current_district_idx
	_update_tab_visuals()
	refresh_localization()
	_redraw_all()


func _make_editorial_tab_box(active: bool) -> StyleBox:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(AntiSlopThemeDirector.COL_IRON_DARK, 0.56) if active else Color.TRANSPARENT
	sb.border_color = COL_AMBER if active else Color(AntiSlopThemeDirector.COL_IRON_EDGE, 0.40)
	sb.border_width_bottom = 2 if active else 1
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	if active:
		return UnslopThemeStyler.finish_box(sb, UnslopThemeStyler.Finish.SELECTED)
	return sb


func _update_tab_visuals() -> void:
	var show_city: bool = (_active_tab == 1)
	for b in _district_buttons:
		b.visible = show_city
	if _tab_city_btn != null:
		_tab_city_btn.add_theme_stylebox_override("normal", _make_editorial_tab_box(show_city))
		_tab_city_btn.add_theme_color_override("font_color", COL_AMBER if show_city else COL_TEXT_MUTED)
	if _tab_district_btn != null:
		_tab_district_btn.add_theme_stylebox_override("normal", _make_editorial_tab_box(not show_city))
		_tab_district_btn.add_theme_color_override("font_color", COL_AMBER if (not show_city) else COL_TEXT_MUTED)
	if _tab_city_btn != null and _tab_district_btn != null:
		CraftThemeBridge.follow_tab(_tab_city_btn if show_city else _tab_district_btn)
	_position_city_buttons()


func _position_city_buttons() -> void:
	if _full_canvas == null or _district_buttons.is_empty():
		return
	var sz: Vector2 = _full_canvas.size
	var target := Style3OrganicCityMap.touch_px(_district_buttons[0])
	var hit := Vector2.ONE * (target if _tight_map else maxf(56.0, target))
	for i in range(mini(_district_buttons.size(), CITY_NODE_UV.size())):
		var pt: Vector2 = Vector2(CITY_NODE_UV[i].x * sz.x, CITY_NODE_UV[i].y * sz.y)
		_district_buttons[i].custom_minimum_size = hit
		_district_buttons[i].size = hit
		_district_buttons[i].position = (pt - hit * 0.5).clamp(Vector2.ZERO, (sz - hit).max(Vector2.ZERO))


func _hover_district(idx: int) -> void:
	if _is_full_open and _active_tab == 1 and idx != _hovered_district:
		_hovered_district = idx
		_full_canvas.queue_redraw()


func _leave_district(idx: int) -> void:
	if _hovered_district == idx:
		_hover_district(-1)


func _select_district(idx: int) -> void:
	_selected_district_idx = clampi(idx, 0, TOTAL_DISTRICTS - 1)
	_final_step_shown = false
	_refresh_selected_district_info()
	_redraw_all()
	district_inspected.emit(_selected_district_idx)


func _travel() -> void:
	var id := String(DistrictSceneFactory.DISTRICTS[_selected_district_idx])
	# A chase can start while the map is open. Say so here; toasts stay behind it.
	var refusal := DistrictManager.travel_refusal(id)
	if refusal.is_empty() and DistrictManager.is_point_of_no_return(id) and not _final_step_shown:
		_final_step_shown = true
		refusal = LocalizationManager.t("NO_RETURN_WARNING")
	if refusal.is_empty():
		travel_requested.emit(_selected_district_idx)
	else:
		_info_lbl.text = refusal


func _district_name(idx: int) -> String:
	return LocalizationManager.name_for("DISTRICT_NAME_", DistrictSceneFactory.DISTRICTS[idx])


func _power_stage(idx: int) -> int:
	return clampi(PowerGrid.get_stage(DistrictSceneFactory.DISTRICTS[idx]), DistrictData.Stage.DARK, DistrictData.Stage.FULL)


func _on_parts_changed(_have: int, _required: int) -> void:
	if _is_full_open:
		_refresh_selected_district_info()


func _on_stage_changed(_id: StringName, _stage: int) -> void:
	if _is_full_open:
		_refresh_selected_district_info()
		_full_canvas.queue_redraw()


func _refresh_selected_district_info() -> void:
	if _is_full_open:
		_refresh_choice()
	if _info_lbl == null:
		return
	var selected_id: StringName = DistrictSceneFactory.DISTRICTS[_selected_district_idx]
	# Keep its place in the row even when it is off, so the pins never move.
	_travel_btn.visible = _active_tab == 1
	_travel_btn.text = LocalizationManager.t("MAP_TRAVEL")
	_travel_btn.disabled = _selected_district_idx == _current_district_idx or not PowerGrid.is_unlocked(selected_id) \
		or DistrictManager.is_past_no_return(String(selected_id))
	var d_num: int = _selected_district_idx + 1
	var d_name := _district_name(_selected_district_idx)
	var status_str := ""
	if _selected_district_idx == _current_district_idx:
		status_str = I18nSync.t(STAGE_KEYS[_power_stage(_current_district_idx)])
		if Wave2Flow.get_district_index() == _current_district_idx:
			var objective := Wave2Flow.get_objective_key_and_args()
			var key := "MAP_RELAY_PARTS" if Wave2Flow.get_step_number() == 1 else String(objective.key)
			status_str += "   ·   " + I18nSync.t(key, objective.args)
	elif _completed_districts.has(_selected_district_idx):
		status_str = I18nSync.t("MAP_STATUS_RESTORED")
	elif _selected_district_idx == _current_district_idx + 1 and _exit_gate_unlocked:
		status_str = I18nSync.t("MAP_STATUS_UNLOCKED", {})
	elif PowerGrid.is_unlocked(selected_id):
		status_str = I18nSync.t("MAP_STATUS_OPEN", {})
	else:
		status_str = I18nSync.t("MAP_STATUS_LOCKED", {})
		status_str += "   ·   " + LocalizationManager.tf("MAP_LOCKED_BY", [PowerGrid.missing_prerequisite_name(selected_id)])
	if PowerGrid.is_optional(selected_id) and _power_stage(_selected_district_idx) < DistrictData.Stage.FULL:
		status_str += "   ·   " + LocalizationManager.t("MAP_STATUS_OPTIONAL")
	_info_lbl.text = "%02d. %s  —  %s" % [d_num, d_name, status_str]


func _redraw_all() -> void:
	if _mini_canvas != null:
		_mini_canvas.queue_redraw()
	if _full_canvas != null and _is_full_open:
		_full_canvas.queue_redraw()


func _draw_minimap() -> void:
	if _mini_canvas != null:
		_draw_district_fog_view(_mini_canvas, Rect2(Vector2.ZERO, _mini_canvas.size), true)

func _zoom_at(factor: float, anchor: Vector2) -> void:
	var next := clampf(_zoom * factor, 0.6, 3.5)
	var focus_delta := anchor - _full_canvas.size * 0.5
	_pan = focus_delta + (_pan - focus_delta) * (next / _zoom)
	_zoom = next


func _on_map_input(event: InputEvent) -> void:
	if _active_tab != 0:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(1.12, event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(1.0 / 1.12, event.position)
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_pan += event.relative
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
	elif event is InputEventScreenDrag:
		if _touches.size() == 2 and _touches.has(event.index):
			var keys := _touches.keys()
			var previous: Vector2 = _touches[event.index]
			var before: float = Vector2(_touches[keys[0]]).distance_to(_touches[keys[1]])
			_touches[event.index] = event.position
			var after: float = Vector2(_touches[keys[0]]).distance_to(_touches[keys[1]])
			if before > 1.0:
				var shift: Vector2 = (event.position - previous) * 0.5
				var midpoint: Vector2 = (_touches[keys[0]] + _touches[keys[1]]) * 0.5
				_zoom_at(after / before, midpoint - shift)
				_pan += shift
		else:
			_touches[event.index] = event.position
			_pan += event.relative
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.factor, event.position)
	else:
		return
	var limit := _full_canvas.size * (0.45 * _zoom)
	_pan = _pan.clamp(-limit, limit)
	_full_canvas.queue_redraw()


func _draw_full_map() -> void:
	# Opening or restoring the overlay can draw before the footer is laid
	# out. Wait for enough canvas to inset the blueprint walls.
	if _full_canvas == null or _full_canvas.size.x <= 2.0 or _full_canvas.size.y <= 15.0:
		return
	var rect: Rect2 = Rect2(Vector2.ZERO, _full_canvas.size)
	if _active_tab == 0:
		_draw_district_fog_view(_full_canvas, rect, false)
	else:
		_draw_city_progression_view(_full_canvas, rect)


func _draw_district_fog_view(canvas: Control, rect: Rect2, is_mini: bool) -> void:
	var origin := Cartography.district_origin()
	var position_xz := _player_xz - Vector2(origin.x, origin.z)
	var bounds := Rect2(_world_min - Vector2(origin.x, origin.z), _world_max - _world_min)
	if is_mini:
		bounds = Rect2(position_xz - Vector2.ONE * 34.0, Vector2.ONE * 68.0)
	else:
		var cells: Dictionary = Cartography.charted_cells(String(DistrictManager.current_district))
		if not cells.is_empty():
			_update_district_fog(cells)
			var charted := _fog_bounds
			if _has_player_pose:
				charted = charted.expand(position_xz)
			var span: float = maxf(42.0, maxf(charted.size.x, charted.size.y))
			var ctr := charted.get_center()
			bounds = Rect2(ctr - Vector2.ONE * (span * 0.5), Vector2.ONE * span)
	var pose := Vector3(position_xz.x, _player_yaw, position_xz.y) if _has_player_pose else Vector3.INF
	if is_mini:
		if not rect.has_area():
			return
		Style3OrganicCityMap.draw_blueprint(_blueprint, canvas, rect, bounds, 1.0, Vector2.ZERO, pose)
		Style3OrganicCityMap.draw_compass_minimap_chrome(canvas, rect.get_center(), rect.size.x * 0.5 - 3.0, null)
		return
	_draw_architectural_district_blueprint(canvas, rect, bounds, position_xz, origin)


# The survey records whole 2 m cells. Low-pass the coverage, not the world:
# keep Cartography and wall discovery exact and never redraw one disc per cell.
func _update_district_fog(cells: Dictionary) -> void:
	var district := String(DistrictManager.current_district)
	if _fog_texture != null and district == _fog_district \
			and cells.size() == _fog_revision and is_same(cells, _fog_cells):
		return
	var extent := Rect2i()
	for cell: Vector2i in cells:
		var tile := Rect2i(cell, Vector2i.ONE)
		extent = extent.merge(tile) if extent.has_area() else tile
	# Reuse the existing 10 m framing margin as a transparent filter gutter.
	extent = extent.grow(ceili(10.0 / Cartography.CELL))
	_fog_bounds = Rect2(Vector2(extent.position) * Cartography.CELL, Vector2(extent.size) * Cartography.CELL)
	var size := extent.size
	var mask := Image.create(size.x, size.y, false, Image.FORMAT_LA8)
	mask.fill(Color(1.0, 1.0, 1.0, 0.0))
	for cell: Vector2i in cells:
		mask.set_pixelv(cell - extent.position, Color.WHITE)
	# Each 2x bilinear round trip applies a separable [1,6,1]/8 tent.
	# Only rebuild on discoveries, not on zoom, drag, or player rotation.
	for i in 3:
		mask.resize(size.x * 2, size.y * 2, Image.INTERPOLATE_BILINEAR)
		mask.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
	mask.resize(mini(FOG_GRID_RES, size.x * 4), mini(FOG_GRID_RES, size.y * 4), Image.INTERPOLATE_CUBIC)
	mask.generate_mipmaps()
	if _fog_texture == null or _fog_texture.get_size() != Vector2(mask.get_size()):
		_fog_texture = ImageTexture.create_from_image(mask)
	else:
		_fog_texture.update(mask)
	_fog_district = district
	_fog_cells = cells
	_fog_revision = cells.size()


func _draw_architectural_district_blueprint(canvas: Control, rect: Rect2, bounds: Rect2, player_local_xz: Vector2, origin: Vector3) -> void:
	var mono: Font = ThemeProvider.mono_font() if ThemeProvider != null else ThemeProvider.heading_font()
	Style3OrganicCityMap.draw_survey(canvas, rect, mono)
	if bounds.size.x <= 0.1 or bounds.size.y <= 0.1:
		return

	var base_scale: float = minf(rect.size.x / bounds.size.x, rect.size.y / bounds.size.y) * _zoom
	var world_ctr: Vector2 = bounds.get_center()
	var view_ctr: Vector2 = rect.get_center() + _pan
	var to_px := func(wxz: Vector2) -> Vector2:
		return view_ctr + (wxz - world_ctr) * base_scale

	# 1. Architectural sub-grid in 6m world intervals inside the survey viewport
	var grid_m: float = 6.0 if base_scale * 6.0 >= 14.0 else 12.0
	var vis_half: Vector2 = rect.size / maxf(base_scale, 0.01) * 0.5 + Vector2.ONE * grid_m
	var gx_start: float = floorf((world_ctr.x - vis_half.x - _pan.x / maxf(base_scale, 0.01)) / grid_m) * grid_m
	var gx_end: float = ceilf((world_ctr.x + vis_half.x - _pan.x / maxf(base_scale, 0.01)) / grid_m) * grid_m
	var gz_start: float = floorf((world_ctr.y - vis_half.y - _pan.y / maxf(base_scale, 0.01)) / grid_m) * grid_m
	var gz_end: float = ceilf((world_ctr.y + vis_half.y - _pan.y / maxf(base_scale, 0.01)) / grid_m) * grid_m
	var survey_lines := PackedVector2Array()
	var gx: float = gx_start
	while gx <= gx_end:
		var p0: Vector2 = to_px.call(Vector2(gx, gz_start))
		var p1: Vector2 = to_px.call(Vector2(gx, gz_end))
		survey_lines.append(Vector2(p0.x, rect.position.y))
		survey_lines.append(Vector2(p1.x, rect.end.y))
		gx += grid_m
	var gz: float = gz_start
	while gz <= gz_end:
		var q0: Vector2 = to_px.call(Vector2(gx_start, gz))
		var q1: Vector2 = to_px.call(Vector2(gx_end, gz))
		survey_lines.append(Vector2(rect.position.x, q0.y))
		survey_lines.append(Vector2(rect.end.x, q1.y))
		gz += grid_m
	if not survey_lines.is_empty():
		canvas.draw_multiline(survey_lines, Color("#132330", 0.55), 1.0, true)

	# A single filtered mask covers charted ground at every zoom level.
	var cells: Dictionary = Cartography.charted_cells(String(DistrictManager.current_district))
	if not cells.is_empty() and _fog_texture != null:
		var area := Rect2(to_px.call(_fog_bounds.position), _fog_bounds.size * base_scale)
		canvas.draw_texture_rect(_fog_texture, area, false, Color("#29475d", 0.88))
	var charted_rects: Array[Rect2] = []
	for cell: Vector2i in cells:
		var cell_world := Vector2(cell) * Cartography.CELL
		charted_rects.append(Rect2(cell_world - Vector2.ONE * 4.0, Vector2.ONE * (Cartography.CELL + 8.0)))
	if _has_player_pose:
		charted_rects.append(Rect2(player_local_xz - Vector2.ONE * 16.0, Vector2.ONE * 32.0))
		var pp: Vector2 = to_px.call(player_local_xz)
		OrganicCityMapRenderer.radial_wash(canvas, pp, maxf(13.0 * base_scale, 26.0), Color("#29475d", 0.65))

	# 3. Cross-hatched revealed walls & architectural footprints (ONLY inside revealed territory)
	var wall_bounds := rect.grow_individual(-1.0, -14.0, -1.0, -1.0)
	for b_world: Rect2 in _buildings:
		var b_local := Rect2(b_world.position - Vector2(origin.x, origin.z), b_world.size)
		var revealed := false
		for cr: Rect2 in charted_rects:
			if b_local.intersects(cr):
				revealed = true
				break
		if not revealed:
			continue
		var tl: Vector2 = to_px.call(b_local.position)
		var br: Vector2 = to_px.call(b_local.end)
		var sr := Rect2(tl, br - tl).abs().intersection(wall_bounds)
		if sr.size.x < 2.0 or sr.size.y < 2.0:
			continue
		canvas.draw_rect(sr, Color("#14202a", 0.96), true)
		_draw_crosshatch_rect(canvas, sr, Color("#273e4f", 0.68), clampf(minf(sr.size.x, sr.size.y) * 0.22, 6.0, 12.0))
		canvas.draw_rect(sr, COL_BLDG_EDGE, false, 1.5, true)
		if sr.size.x >= 6.0 and sr.size.y >= 6.0:
			var roof := sr.grow(-1.7)
			canvas.draw_polyline(PackedVector2Array([Vector2(roof.position.x, roof.end.y),
				roof.position, Vector2(roof.end.x, roof.position.y)]), Color("#779097", 0.76), 1.1, true)

	# 4. Soft radial warm amber halos for lit streetlamps (strictly 0 enemy / 0 item markers)
	for lamp_world: Vector2 in _lit_lamps:
		var local_lamp := lamp_world - Vector2(origin.x, origin.z)
		var tile := Vector2i((local_lamp / Cartography.CELL).floor())
		if not cells.has(tile):
			continue
		var lp: Vector2 = to_px.call(local_lamp)
		var r_outer: float = clampf(9.0 * base_scale, 16.0, 68.0)
		if not rect.grow(r_outer).has_point(lp):
			continue
		OrganicCityMapRenderer.radial_wash(canvas, lp, r_outer, Color(ThemeProvider.COLOR_SODIUM, 0.35))
		OrganicCityMapRenderer.radial_wash(canvas, lp, r_outer * 0.43, Color(COL_AMBER, 0.56))
		canvas.draw_circle(lp, 2.6, Color("#ffe2aa", 0.95))

	# 5. Player vision cone wedge + crisp directional chevron
	if _has_player_pose:
		var p_px: Vector2 = to_px.call(player_local_xz)
		var fwd := Vector2(-sin(_player_yaw), -cos(_player_yaw)).normalized()
		if _beam_on:
			var beam_len := clampf(_beam_range * base_scale, 28.0, 96.0)
			_draw_beam_wash(canvas, p_px, fwd.angle(), deg_to_rad(_beam_angle), beam_len)
		var left_v := fwd.rotated(-2.35) * 10.0
		var right_v := fwd.rotated(2.35) * 10.0
		var chevron := PackedVector2Array([p_px + fwd * 13.0, p_px + right_v, p_px - fwd * 2.5, p_px + left_v])
		canvas.draw_colored_polygon(chevron, ThemeProvider.COLOR_SODIUM)
		canvas.draw_colored_polygon(PackedVector2Array([chevron[0], chevron[2], chevron[3]]), COL_TEXT_MAIN)
		canvas.draw_polyline(PackedVector2Array([chevron[0], chevron[1], chevron[2], chevron[3], chevron[0]]), Color("#091017"), 1.2, true)

	# Compass and distance are printed above the fog, never through a wall.
	Style3OrganicCityMap.draw_compass_rose(canvas, Vector2(rect.end.x - 42.0, rect.position.y + 46.0), 17.0, mono)
	var bar_m: float = 10.0
	OrganicCityMapRenderer.drafting_ticks(canvas, rect)
	var bar_px: float = bar_m * base_scale
	if bar_px > rect.size.x - 90.0:
		return
	var bar_p := Vector2(rect.position.x + 18.0, rect.end.y - 16.0)
	canvas.draw_rect(Rect2(bar_p - Vector2(6, 10), Vector2(bar_px + 60, 20)), Color("#10161e"))
	canvas.draw_line(bar_p, bar_p + Vector2(bar_px, 0.0), Color("#6a8394"), 1.5, true)
	canvas.draw_line(bar_p + Vector2(0.0, -4.0), bar_p + Vector2(0.0, 4.0), Color("#6a8394"), 1.5, true)
	canvas.draw_line(bar_p + Vector2(bar_px, -4.0), bar_p + Vector2(bar_px, 4.0), Color("#6a8394"), 1.5, true)
	for division in range(1, 10):
		var at := bar_p + Vector2.RIGHT * bar_px * division / 10.0
		canvas.draw_line(at, at + Vector2.UP * (5 if division == 5 else 2), COL_TEXT_MUTED)
	if mono != null:
		canvas.draw_string(mono, bar_p + Vector2(bar_px + 6.0, 4.0), I18nSync.t("MAP_SCALE_10M"), HORIZONTAL_ALIGNMENT_LEFT, -1.0, Style3OrganicCityMap.font_px(canvas, 10), Color("#748694"))
	canvas.draw_rect(rect, Color("#2e353f", 0.85), false, 1.0)


# One vertex-coloured fan: soft falloff both across the beam and towards
# its tip. This is map ink driven by the existing pose, not world lighting.
func _draw_beam_wash(canvas: CanvasItem, source: Vector2, yaw: float, spread: float, reach: float) -> void:
	const STEPS := 10
	var points := PackedVector2Array([source])
	var colors := PackedColorArray([Color("#f5ca81", 0.31)])
	var triangles := PackedInt32Array()
	for ring in 2:
		var radius := reach * (0.46 if ring == 0 else 1.0)
		for step in STEPS + 1:
			var u := float(step) / STEPS
			var side_falloff := 1.0 - absf(2.0 * u - 1.0)
			points.append(source + Vector2.from_angle(yaw + (2.0 * u - 1.0) * spread) * radius)
			colors.append(Color("#e5ad5e", 0.17 * side_falloff if ring == 0 else 0.0))
	for step in STEPS:
		var near := 1 + step
		var far := near + STEPS + 1
		triangles.append_array(PackedInt32Array([0, near, near + 1,
			near, far, far + 1, near, far + 1, near + 1]))
	RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(), triangles, points, colors)


func _draw_crosshatch_rect(canvas: CanvasItem, r: Rect2, col: Color, step: float) -> void:
	var span: float = r.size.x + r.size.y
	var d: float = step * 0.5
	while d < span:
		var x0: float = clampf(r.position.x + d, r.position.x, r.end.x)
		var y0: float = r.position.y + maxf(0.0, d - r.size.x)
		var x1: float = r.position.x + maxf(0.0, d - r.size.y)
		var y1: float = clampf(r.position.y + d, r.position.y, r.end.y)
		if (x0 - x1) > 1.0 or (y1 - y0) > 1.0:
			canvas.draw_line(Vector2(x0, y0), Vector2(x1, y1), col, 1.0, true)
		d += step


func _draw_city_progression_view(canvas: Control, rect: Rect2) -> void:
	var names: Array[String] = []
	var progress: Array[int] = []
	# Use the physical grid, not a count-derived guess. A direct repair can
	# fully power a district without collecting six parts, and vice versa.
	for i in range(TOTAL_DISTRICTS):
		names.append(_district_name(i))
		var pct: int = [0, 33, 67, 100][_power_stage(i)]
		if i != _current_district_idx and _completed_districts.has(i):
			pct = 100
		progress.append(pct)
	Style3OrganicCityMap.draw_city_map(canvas, rect, _current_district_idx + 1, progress, names,
		ThemeProvider.heading_font(), true, _selected_district_idx, _hovered_district)
	canvas.draw_rect(rect, Color(COL_BRONZE, 0.72), false, 1.0)


func _make_action_btn(min_w: float, min_h: float) -> Button:
	var b: Button = Button.new()
	b.custom_minimum_size = Vector2(min_w, maxf(48.0, min_h))
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", ThemeProvider.heading_font())
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", COL_TEXT_MAIN)
	b.add_theme_stylebox_override("normal", _make_editorial_tab_box(false))
	b.add_theme_stylebox_override("hover", _make_editorial_tab_box(true))
	b.add_theme_stylebox_override("pressed", _make_editorial_tab_box(true))
	return b


func _on_hud_vis_changed(shown: bool) -> void:
	_hud_shown = shown
	_sync_minimap_visibility()

func _on_game_state_changed(_state: int) -> void:
	if _is_full_open and not GameManager.is_playing():
		close_full_map()
	_sync_minimap_visibility()

func _on_route_changed(_path: String) -> void:
	_sync_minimap_visibility()

func _sync_minimap_visibility() -> void:
	var show_radar := _hud_shown and not _is_full_open and WorldBootstrap.hud_can_draw()
	if _mini_btn != null and _mini_btn.visible != show_radar:
		_mini_btn.visible = show_radar
	if _mini_title != null and _mini_title.visible != show_radar:
		_mini_title.visible = show_radar
	if is_instance_valid(_docked_quest) and _docked_quest.visible != show_radar:
		_docked_quest.visible = show_radar
