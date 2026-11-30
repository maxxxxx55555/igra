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

const COL_BG_DARK: Color = Color(0.0588, 0.0745, 0.0784, 0.96)      # #0f1314
const COL_BG_DEEP: Color = Color(0.0235, 0.0588, 0.0745, 0.98)      # #060f13
const COL_BRASS: Color = Color(0.7882, 0.6353, 0.2902, 1.0)         # #c9a24a
const COL_BRONZE: Color = Color(0.3529, 0.2902, 0.1647, 0.92)       # #5a4a2a
const COL_AMBER: Color = Color(0.8314, 0.6627, 0.3059, 1.0)         # #d4a94e
const COL_TEXT_MAIN: Color = Color(0.902, 0.871, 0.784, 1.0)        # #e6dec8
const COL_TEXT_MUTED: Color = Color(0.569, 0.620, 0.643, 1.0)       # #919ea4
const COL_BLDG_REVEALED: Color = Color(0.086, 0.118, 0.137, 0.96)
const COL_BLDG_EDGE: Color = Color(0.333, 0.451, 0.510, 0.92)
const COL_FOG_UNSEEN: Color = Color(0.024, 0.039, 0.047, 0.96)
const COL_LIT_GROUND: Color = Color(0.110, 0.153, 0.176, 1.0)

const TOTAL_DISTRICTS: int = 11
const FOG_GRID_RES: int = 128

const CITY_NODE_UV: Array[Vector2] = [
	Vector2(0.14, 0.22),
	Vector2(0.27, 0.35),
	Vector2(0.18, 0.58),
	Vector2(0.39, 0.20),
	Vector2(0.43, 0.49),
	Vector2(0.35, 0.75),
	Vector2(0.57, 0.61),
	Vector2(0.62, 0.26),
	Vector2(0.76, 0.41),
	Vector2(0.72, 0.75),
	Vector2(0.86, 0.60),
]

var _world_min: Vector2 = Vector2(-60.0, -60.0)
var _world_max: Vector2 = Vector2(60.0, 60.0)
var _fog_cells: PackedByteArray = PackedByteArray()
var _fog_img: Image = null
var _fog_tex: ImageTexture = null
var _fog_dirty: bool = true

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
var _current_step: int = 1
var _selected_district_idx: int = 0
var _active_tab: int = 1
var _is_full_open: bool = false

# UI nodes
var _mini_btn: Button = null
var _mini_canvas: Control = null
var _mini_layer_key: int = 0
var _mini_base: ImageTexture
var _mini_bezel: ImageTexture
var _mini_title: Label = null
var _mini_hint: Label = null
var _overlay_root: Control = null
var _title_lbl: Label = null
var _tab_district_btn: Button = null
var _tab_city_btn: Button = null
var _close_btn: Button = null
var _full_canvas: Control = null
var _legend_lbl: Label = null
var _info_lbl: Label = null
var _district_buttons: Array[Button] = []


func _ready() -> void:
	layer = 95
	_fog_cells.resize(FOG_GRID_RES * FOG_GRID_RES)
	_fog_cells.fill(0)
	_init_fog_texture()
	_build_ui()
	_layout_safe_area()
	if get_viewport() != null and not get_viewport().size_changed.is_connected(_layout_safe_area):
		get_viewport().size_changed.connect(_layout_safe_area)
	if EventBus != null:
		if EventBus.has_signal(&"hud_visibility_changed") and not EventBus.hud_visibility_changed.is_connected(_on_hud_vis_changed):
			EventBus.hud_visibility_changed.connect(_on_hud_vis_changed)
		if EventBus.has_signal(&"game_state_changed") and not EventBus.game_state_changed.is_connected(_on_game_state_changed):
			EventBus.game_state_changed.connect(_on_game_state_changed)
		if EventBus.has_signal(&"ui_screen_opened") and not EventBus.ui_screen_opened.is_connected(_on_ui_screen_toggled):
			EventBus.ui_screen_opened.connect(_on_ui_screen_toggled)
		if EventBus.has_signal(&"ui_screen_closed") and not EventBus.ui_screen_closed.is_connected(_on_ui_screen_toggled):
			EventBus.ui_screen_closed.connect(_on_ui_screen_toggled)
	_sync_minimap_visibility()
	refresh_localization()


func _init_fog_texture() -> void:
	_fog_img = Image.create(FOG_GRID_RES, FOG_GRID_RES, false, Image.FORMAT_RGBA8)
	_fog_img.fill(Color(COL_FOG_UNSEEN.r, COL_FOG_UNSEEN.g, COL_FOG_UNSEEN.b, 1.0))
	_fog_tex = ImageTexture.create_from_image(_fog_img)
	_fog_dirty = false


func _sync_fog_texture() -> void:
	if not _fog_dirty or _fog_img == null:
		return
	for gz in range(FOG_GRID_RES):
		var row_off: int = gz * FOG_GRID_RES
		for gx in range(FOG_GRID_RES):
			var v: float = float(_fog_cells[row_off + gx]) / 255.0
			var c: Color = COL_FOG_UNSEEN.lerp(COL_LIT_GROUND, v)
			c.a = 1.0
			_fog_img.set_pixel(gx, gz, c)
	if _fog_tex == null:
		_fog_tex = ImageTexture.create_from_image(_fog_img)
	else:
		_fog_tex.update(_fog_img)
	_fog_dirty = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		refresh_localization()


func _unhandled_input(event: InputEvent) -> void:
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
	_buildings = building_rects.duplicate()
	_lit_lamps.clear()
	_exit_gate_pos = gate_xz
	_exit_gate_exists = has_gate
	_exit_gate_unlocked = false
	_fog_cells.fill(0)
	_fog_dirty = true
	refresh_localization()
	_redraw_all()


func set_progression_state(district_index: int, completed_indices: Array, step_index: int, gate_unlocked: bool) -> void:
	_current_district_idx = clampi(district_index, 0, TOTAL_DISTRICTS - 1)
	_completed_districts.clear()
	for idx in completed_indices:
		_completed_districts[int(idx)] = true
	_current_step = clampi(step_index, 1, 3)
	_exit_gate_unlocked = gate_unlocked
	refresh_localization()
	_redraw_all()


func update_player_illumination(player_world_pos: Vector3, player_yaw_rad: float, flashlight_on: bool, flashlight_range_m: float = 12.0, half_angle_degrees: float = 26.0, lamp_origin: Vector3 = Vector3.INF) -> void:
	_player_xz = Vector2(player_world_pos.x, player_world_pos.z)
	_player_yaw = player_yaw_rad
	_has_player_pose = true
	if flashlight_on and flashlight_range_m > 0.0:
		var forward := Vector2(-sin(player_yaw_rad), -cos(player_yaw_rad))
		var origin := _player_xz if not lamp_origin.is_finite() else Vector2(lamp_origin.x, lamp_origin.z)
		reveal_circle(origin, flashlight_range_m, forward, cos(deg_to_rad(half_angle_degrees)))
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
	reveal_circle(pt, light_radius_m)
	_redraw_all()


func reveal_circle(center_xz: Vector2, radius_m: float, forward := Vector2.ZERO, min_dot := -1.0) -> void:
	var span: Vector2 = _world_max - _world_min
	if span.x <= 0.1 or span.y <= 0.1 or radius_m <= 0.2:
		return
	var gx_min: int = clampi(int(floorf(((center_xz.x - radius_m - _world_min.x) / span.x) * float(FOG_GRID_RES))), 0, FOG_GRID_RES - 1)
	var gx_max: int = clampi(int(ceilf(((center_xz.x + radius_m - _world_min.x) / span.x) * float(FOG_GRID_RES))), 0, FOG_GRID_RES - 1)
	var gz_min: int = clampi(int(floorf(((center_xz.y - radius_m - _world_min.y) / span.y) * float(FOG_GRID_RES))), 0, FOG_GRID_RES - 1)
	var gz_max: int = clampi(int(ceilf(((center_xz.y + radius_m - _world_min.y) / span.y) * float(FOG_GRID_RES))), 0, FOG_GRID_RES - 1)

	var changed: bool = false
	for gz in range(gz_min, gz_max + 1):
		var wz: float = _world_min.y + ((float(gz) + 0.5) / float(FOG_GRID_RES)) * span.y
		var row_off: int = gz * FOG_GRID_RES
		for gx in range(gx_min, gx_max + 1):
			var wx: float = _world_min.x + ((float(gx) + 0.5) / float(FOG_GRID_RES)) * span.x
			var dx: float = wx - center_xz.x
			var dz: float = wz - center_xz.y
			var dist: float = sqrt(dx * dx + dz * dz)
			if dist >= radius_m:
				continue
			var ang_w: float = 1.0
			if forward != Vector2.ZERO and dist > 0.25:
				var dp: float = Vector2(dx / dist, dz / dist).dot(forward)
				if dp < min_dot - 0.14:
					continue
				ang_w = clampf((dp - (min_dot - 0.14)) / 0.18, 0.0, 1.0)
			# Smooth radial falloff (eliminates blocky staircase fog edges & dark oval holes!)
			var t: float = clampf(dist / radius_m, 0.0, 1.0)
			var falloff: float = (1.0 - t * t * (3.0 - 2.0 * t)) * ang_w
			var val_byte: int = clampi(int(roundf(falloff * 255.0)), 0, 255)
			if val_byte > _fog_cells[row_off + gx]:
				_fog_cells[row_off + gx] = val_byte
				changed = true
	if changed:
		_fog_dirty = true


func toggle_full_map() -> void:
	if _is_full_open:
		close_full_map()
	else:
		open_full_map(1)


func open_full_map(default_tab: int = 1) -> void:
	_is_full_open = true
	_active_tab = clampi(default_tab, 0, 1)
	if _overlay_root != null:
		_overlay_root.visible = true
	if _mini_btn != null:
		_mini_btn.visible = false
	if _mini_title != null:
		_mini_title.visible = false
	if EventBus != null and EventBus.has_signal(&"hud_visibility_changed"):
		EventBus.hud_visibility_changed.emit(false)
	_update_tab_visuals()
	refresh_localization()
	_redraw_all()
	map_opened.emit()


func close_full_map() -> void:
	_is_full_open = false
	if _overlay_root != null:
		_overlay_root.visible = false
	if _mini_btn != null:
		_mini_btn.visible = true
	if _mini_title != null:
		_mini_title.visible = true
	if EventBus != null and EventBus.has_signal(&"hud_visibility_changed"):
		EventBus.hud_visibility_changed.emit(true)
	_sync_minimap_visibility()
	map_closed.emit()


func is_full_map_open() -> bool:
	return _is_full_open


func refresh_localization() -> void:
	if _mini_title != null:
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
	_mini_btn.focus_mode = Control.FOCUS_NONE
	_mini_btn.flat = true
	var empty_sb := StyleBoxEmpty.new()
	for st: StringName in [&"normal", &"hover", &"pressed", &"focus", &"disabled"]:
		_mini_btn.add_theme_stylebox_override(st, empty_sb)
	_mini_btn.pressed.connect(func() -> void: open_full_map(0))
	add_child(_mini_btn)

	_mini_canvas = Control.new()
	_mini_canvas.name = "MinimapCanvas"
	_mini_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mini_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_mini_canvas.draw.connect(_draw_minimap)
	_mini_btn.add_child(_mini_canvas)

	_mini_title = Label.new()
	_mini_title.name = "MinimapDistrictLabel"
	_mini_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mini_title.add_theme_font_size_override("font_size", 11)
	_mini_title.add_theme_color_override("font_color", COL_AMBER)
	_mini_title.add_theme_color_override("font_outline_color", COL_BG_DEEP)
	_mini_title.add_theme_constant_override("outline_size", 3)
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
	dim.color = Color(0.016, 0.028, 0.036, 1.0)
	_overlay_root.add_child(dim)

	var card := PanelContainer.new()
	card.name = "MapModalCard"
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.offset_left = 36.0
	card.offset_right = -36.0
	card.offset_top = 28.0
	card.offset_bottom = -28.0
	card.add_theme_stylebox_override("panel", _make_panel_box(COL_BG_DARK, COL_BRONZE, 1, 4))
	_overlay_root.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	card.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	vbox.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.add_theme_font_size_override("font_size", 20)
	_title_lbl.add_theme_color_override("font_color", COL_AMBER)
	header.add_child(_title_lbl)

	_tab_city_btn = _make_action_btn(160.0, 40.0)
	_tab_city_btn.pressed.connect(func() -> void: _set_tab(1))
	header.add_child(_tab_city_btn)

	_tab_district_btn = _make_action_btn(160.0, 40.0)
	_tab_district_btn.pressed.connect(func() -> void: _set_tab(0))
	header.add_child(_tab_district_btn)

	_close_btn = _make_action_btn(110.0, 40.0)
	_close_btn.pressed.connect(close_full_map)
	header.add_child(_close_btn)

	_full_canvas = Control.new()
	_full_canvas.name = "FullMapCanvas"
	_full_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_full_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_full_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_full_canvas.clip_contents = true
	_full_canvas.draw.connect(_draw_full_map)
	_full_canvas.resized.connect(_position_city_buttons)
	vbox.add_child(_full_canvas)

	_district_buttons.clear()
	for i in range(TOTAL_DISTRICTS):
		var db := Button.new()
		db.flat = true
		db.focus_mode = Control.FOCUS_NONE
		db.custom_minimum_size = Vector2(56.0, 56.0)
		db.pressed.connect(_select_district.bind(i))
		_full_canvas.add_child(db)
		_district_buttons.append(db)

	var footer := VBoxContainer.new()
	footer.add_theme_constant_override("separation", 4)
	vbox.add_child(footer)

	_info_lbl = Label.new()
	_info_lbl.add_theme_font_size_override("font_size", 15)
	_info_lbl.add_theme_color_override("font_color", COL_TEXT_MAIN)
	footer.add_child(_info_lbl)

	_legend_lbl = Label.new()
	_legend_lbl.add_theme_font_size_override("font_size", 12)
	_legend_lbl.add_theme_color_override("font_color", COL_TEXT_MUTED)
	footer.add_child(_legend_lbl)


func _layout_safe_area() -> void:
	if get_viewport() == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	layout_in_safe_area(vp, UiScale.insets(vp))


func layout_in_safe_area(vp_size: Vector2, inset: Vector4) -> void:
	var sf: float = clampf(vp_size.y / 720.0, 0.78, 1.25)
	var d: float = roundf(134.0 * sf)
	var pause_reserve: float = 68.0
	var x0: float = vp_size.x - inset.z - 16.0 - pause_reserve - d
	var y0: float = inset.y + 18.0
	if _mini_btn != null:
		_mini_btn.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_mini_btn.position = Vector2(x0, y0)
		_mini_btn.size = Vector2(d, d)
		_mini_btn.custom_minimum_size = Vector2(d, d)
	if _mini_title != null:
		_mini_title.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_mini_title.position = Vector2(x0 - 12.0, y0 + d + 3.0)
		_mini_title.size = Vector2(d + 24.0, 18.0)
	# Reference #3: the ЗАДАНИЕ card docks directly under the circular radar,
	# never floating over the street and never as an empty top-centre box.
	_dock_objective_card(x0, y0 + d + 27.0)
	_redraw_all()


## The radar owns the anchor: the objective tracker's left edge lines up with
## the radar's left edge and its top sits just under the district caption.
func _dock_objective_card(radar_x: float, radar_bottom_y: float) -> void:
	var quest: Control = get_tree().root.find_child("QuestHUD", true, false) as Control
	if quest == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var inset: Vector4 = UiScale.insets(vp)
	var w: float = clampf(vp.x - inset.z - 18.0 - radar_x, 150.0, 236.0)
	quest.set_meta("ref3_docked", true)
	Ref3HudDirector.dock_objective_under_radar(quest, radar_x, radar_bottom_y, w)


func _set_tab(tab_idx: int) -> void:
	_active_tab = clampi(tab_idx, 0, 1)
	_update_tab_visuals()
	refresh_localization()
	_redraw_all()


func _update_tab_visuals() -> void:
	var show_city: bool = (_active_tab == 1)
	for b in _district_buttons:
		b.visible = show_city
	if _tab_city_btn != null:
		_tab_city_btn.add_theme_stylebox_override("normal", _make_panel_box(COL_BG_DARK, COL_AMBER if show_city else COL_BRONZE, 2 if show_city else 1, 3))
	if _tab_district_btn != null:
		_tab_district_btn.add_theme_stylebox_override("normal", _make_panel_box(COL_BG_DARK, COL_AMBER if (not show_city) else COL_BRONZE, 2 if (not show_city) else 1, 3))
	_position_city_buttons()


func _position_city_buttons() -> void:
	if _full_canvas == null:
		return
	var sz: Vector2 = _full_canvas.size
	for i in range(mini(_district_buttons.size(), CITY_NODE_UV.size())):
		var pt: Vector2 = Vector2(CITY_NODE_UV[i].x * sz.x, CITY_NODE_UV[i].y * sz.y)
		_district_buttons[i].position = pt - Vector2(28.0, 28.0)
		_district_buttons[i].size = Vector2(56.0, 56.0)


func _select_district(idx: int) -> void:
	_selected_district_idx = clampi(idx, 0, TOTAL_DISTRICTS - 1)
	_refresh_selected_district_info()
	_redraw_all()
	district_inspected.emit(_selected_district_idx)


func _refresh_selected_district_info() -> void:
	if _info_lbl == null:
		return
	var d_num: int = _selected_district_idx + 1
	var d_key: String = "DISTRICT_NAME_%02d" % d_num
	var d_name: String = I18nSync.t(d_key, {})
	var status_str: String = ""
	if _completed_districts.has(_selected_district_idx):
		status_str = I18nSync.t("MAP_STATUS_RESTORED", {})
	elif _selected_district_idx == _current_district_idx:
		status_str = I18nSync.t("MAP_STATUS_CURRENT", {"step": _current_step})
	elif _selected_district_idx == _current_district_idx + 1 and _exit_gate_unlocked:
		status_str = I18nSync.t("MAP_STATUS_UNLOCKED", {})
	else:
		status_str = I18nSync.t("MAP_STATUS_LOCKED", {})
	_info_lbl.text = "%02d. %s  —  %s" % [d_num, d_name, status_str]


func _redraw_all() -> void:
	if _mini_canvas != null:
		_mini_canvas.queue_redraw()
	if _full_canvas != null and _is_full_open:
		_full_canvas.queue_redraw()


func _draw_minimap() -> void:
	if _mini_canvas == null:
		return
	var sz: Vector2 = _mini_canvas.size
	var center: Vector2 = sz * 0.5
	var radius: float = minf(sz.x, sz.y) * 0.5 - 3.0
	if radius < 16.0:
		return

	var scale_px := (radius - 6.0) / 36.0
	var reference := _player_xz if _has_player_pose else (_world_min + _world_max) * 0.5
	var revealed_rects: Array[Rect2] = []
	for building: Rect2 in _buildings:
		var building_center := building.get_center()
		if not _is_world_point_revealed(building_center):
			continue
		var relative := (building_center - reference) * scale_px
		var building_size := building.size * scale_px
		if (relative.abs() + building_size * 0.5).length() > radius - 3.0:
			continue
		revealed_rects.append(Rect2(center + relative - building_size * 0.5, building_size))
	var lamp_points := PackedVector2Array()
	for lamp: Vector2 in _lit_lamps:
		var relative := (lamp - reference) * scale_px
		if relative.length() <= radius - 8.0:
			lamp_points.append(center + relative)
	_cache_minimap_layers(sz, center, radius, revealed_rects, lamp_points)
	if _mini_base != null:
		_mini_canvas.draw_texture(_mini_base, Vector2.ZERO)
	_draw_player_arrow(_mini_canvas, center, _player_yaw, 6.5)
	if _mini_bezel != null:
		_mini_canvas.draw_texture(_mini_bezel, Vector2.ZERO)
	var font: Font = ThemeDB.fallback_font
	if font != null:
		_mini_canvas.draw_string(font, center + Vector2(-4.0, -(radius - 13.0)), "N", HORIZONTAL_ALIGNMENT_LEFT, 16.0, 10, COL_AMBER)


func _cache_minimap_layers(sz: Vector2, center: Vector2, radius: float, rects: Array[Rect2], lamps: PackedVector2Array) -> void:
	# The fixed compass and revealed architecture change less often than the arrow.
	# Rasterize them only when their geometry changes, keeping their original order.
	var key := hash([sz, rects, lamps])
	if key == _mini_layer_key and _mini_base != null:
		return
	_mini_layer_key = key
	var header := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d">' % [ceili(sz.x), ceili(sz.y)]
	var base := header
	base += '<circle cx="%f" cy="%f" r="%f" fill="#000000" fill-opacity="0.55"/>' % [center.x, center.y, radius + 2.0]
	base += '<circle cx="%f" cy="%f" r="%f" fill="#060f13" fill-opacity="0.90"/>' % [center.x, center.y, radius]
	base += '<circle cx="%f" cy="%f" r="%f" fill="none" stroke="#5a4a2a" stroke-opacity="0.22"/>' % [center.x, center.y, radius * 0.55]
	base += '<path d="M %f %f H %f M %f %f V %f" fill="none" stroke="#5a4a2a" stroke-opacity="0.16"/>' % [center.x - radius + 6.0, center.y, center.x + radius - 6.0, center.x, center.y - radius + 6.0, center.y + radius - 6.0]
	for rect: Rect2 in rects:
		base += '<rect x="%f" y="%f" width="%f" height="%f" fill="#%s" fill-opacity="%f" stroke="#%s" stroke-opacity="%f"/>' % [rect.position.x, rect.position.y, rect.size.x, rect.size.y, COL_BLDG_REVEALED.to_html(false), COL_BLDG_REVEALED.a, COL_BLDG_EDGE.to_html(false), COL_BLDG_EDGE.a]
	for lamp: Vector2 in lamps:
		base += '<circle cx="%f" cy="%f" r="6" fill="#d4a94e" fill-opacity="0.22"/>' % [lamp.x, lamp.y]
		base += '<circle cx="%f" cy="%f" r="2" fill="#d4a94e" fill-opacity="0.72"/>' % [lamp.x, lamp.y]
	_mini_base = _minimap_layer_texture(base + '</svg>')
	var bezel := header
	bezel += '<circle cx="%f" cy="%f" r="%f" fill="none" stroke="#5a4a2a" stroke-width="2" stroke-opacity="0.92"/>' % [center.x, center.y, radius]
	bezel += '<circle cx="%f" cy="%f" r="%f" fill="none" stroke="#d4a94e" stroke-opacity="0.24"/>' % [center.x, center.y, radius - 3.0]
	for degrees in [0, 90, 180, 270]:
		var angle := deg_to_rad(float(degrees))
		var direction := Vector2(sin(angle), -cos(angle))
		var begin := center + direction * (radius - 5.0)
		var end := center + direction * (radius + 1.0)
		var color := COL_AMBER if degrees == 0 else COL_BRONZE
		bezel += '<path d="M %f %f L %f %f" fill="none" stroke="#%s" stroke-opacity="%f" stroke-width="1.6"/>' % [begin.x, begin.y, end.x, end.y, color.to_html(false), color.a]
	_mini_bezel = _minimap_layer_texture(bezel + '</svg>')


func _minimap_layer_texture(svg: String) -> ImageTexture:
	var image := Image.new()
	if image.load_svg_from_string(svg) != OK:
		push_error("Could not rasterize minimap geometry")
		return null
	image.convert(Image.FORMAT_RGBA8)
	return ImageTexture.create_from_image(image)


func _draw_full_map() -> void:
	if _full_canvas == null:
		return
	var rect: Rect2 = Rect2(Vector2.ZERO, _full_canvas.size)
	if _active_tab == 0:
		_full_canvas.draw_rect(rect, COL_FOG_UNSEEN, true)
		var side: float = minf(rect.size.x, rect.size.y)
		var sq := Rect2(rect.position + Vector2((rect.size.x - side) * 0.5, (rect.size.y - side) * 0.5), Vector2(side, side))
		_draw_district_fog_view(_full_canvas, sq, false)
	else:
		_draw_city_progression_view(_full_canvas, rect)


func _draw_district_fog_view(canvas: Control, rect: Rect2, is_mini: bool) -> void:
	_sync_fog_texture()
	canvas.draw_rect(rect, COL_FOG_UNSEEN, true)
	var span: Vector2 = _world_max - _world_min
	if span.x <= 0.1 or span.y <= 0.1:
		return

	# Keep one world-to-pixel scale so light footprints stay proportional.
	var pixels_per_metre := minf(rect.size.x / span.x, rect.size.y / span.y)
	var fitted := span * pixels_per_metre
	rect = Rect2(rect.get_center() - fitted * 0.5, fitted)

	# 1. Smooth linearly-filtered fog-of-war texture (ZERO blocky staircase rectangles!)
	if _fog_tex != null:
		canvas.draw_texture_rect(_fog_tex, rect, false)

	# Subtle blueprint coordinate grid
	for gx in range(1, 12):
		var x: float = rect.position.x + rect.size.x * (float(gx) / 12.0)
		canvas.draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), Color(0.45, 0.60, 0.68, 0.06), 1.0)
	for gy in range(1, 8):
		var y: float = rect.position.y + rect.size.y * (float(gy) / 8.0)
		canvas.draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), Color(0.45, 0.60, 0.68, 0.06), 1.0)

	# 2. Architectural building footprints inside illuminated zones ONLY
	for building: Rect2 in _buildings:
		var bc: Vector2 = building.get_center()
		var corners: Array[Vector2] = [
			bc,
			building.position,
			Vector2(building.end.x, building.position.y),
			Vector2(building.position.x, building.end.y),
			building.end,
		]
		var visible_b: bool = false
		for pt in corners:
			if _is_world_point_revealed(pt):
				visible_b = true
				break
		if not visible_b:
			continue
		var p0: Vector2 = _world_to_rect(building.position, rect)
		var p1: Vector2 = _world_to_rect(building.end, rect)
		var brect := Rect2(p0, p1 - p0)
		canvas.draw_rect(brect, COL_BLDG_REVEALED, true)
		canvas.draw_rect(brect, COL_BLDG_EDGE, false, 1.5)

	# 3. Soft smooth streetlamp illumination halos (no blocky cogwheel rings!)
	for lp: Vector2 in _lit_lamps:
		if _is_world_point_revealed(lp):
			var sp: Vector2 = _world_to_rect(lp, rect)
			canvas.draw_circle(sp, 2.5, Color(COL_AMBER, 0.85))

	# 4. Exit gate indicator (only if illuminated)
	if _exit_gate_exists and _is_world_point_revealed(_exit_gate_pos):
		var gp: Vector2 = _world_to_rect(_exit_gate_pos, rect)
		var hw: float = 5.0 if is_mini else 9.0
		canvas.draw_line(gp - Vector2(hw, 0.0), gp + Vector2(hw, 0.0), COL_AMBER, 2.2, true)

	# 5. Player amber directional arrow + sight cone
	if _has_player_pose:
		var pp: Vector2 = _world_to_rect(_player_xz, rect)
		_draw_player_arrow(canvas, pp, _player_yaw, 9.0)

	# Clean perimeter frame + north indicator
	canvas.draw_rect(rect, Color(COL_BRONZE, 0.72), false, 1.0)
	var font: Font = ThemeDB.fallback_font
	if font != null:
		canvas.draw_string(font, Vector2(rect.end.x - 22.0, rect.position.y + 18.0), "N", HORIZONTAL_ALIGNMENT_LEFT, 16.0, 12, COL_AMBER)


func _draw_player_arrow(canvas: Control, pos: Vector2, yaw_rad: float, size: float) -> void:
	var fwd: Vector2 = Vector2(-sin(yaw_rad), -cos(yaw_rad)).normalized()
	var right: Vector2 = Vector2(-fwd.y, fwd.x)
	var cone := PackedVector2Array([
		pos,
		pos + (fwd * size * 3.0) + (right * size * 1.45),
		pos + (fwd * size * 3.0) - (right * size * 1.45),
	])
	canvas.draw_colored_polygon(cone, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.16))
	var tri := PackedVector2Array([
		pos + fwd * size,
		pos - fwd * (size * 0.65) + right * (size * 0.62),
		pos - fwd * (size * 0.28),
		pos - fwd * (size * 0.65) - right * (size * 0.62),
	])
	canvas.draw_colored_polygon(tri, COL_AMBER)


func _draw_revealed_edge(canvas: Control, rect: Rect2, start: Vector2, end: Vector2) -> void:
	if _is_world_point_revealed((start + end) * 0.5):
		canvas.draw_line(_world_to_rect(start, rect), _world_to_rect(end, rect), COL_BLDG_EDGE, 1.5, true)


func _draw_city_progression_view(canvas: Control, rect: Rect2) -> void:
	var names: Array[String] = []
	var progress: Array[int] = []
	# The city map shows the restoration stage of every district, so a district
	# that the grid already powers glows amber before its fusebox is repaired.
	var parts: int = int(Wave2Flow.to_dict().get("parts", 0))
	for i in range(TOTAL_DISTRICTS):
		var name_key: String = "DISTRICT_NAME_%02d" % (i + 1)
		names.append(I18nSync.t(name_key, {}))
		var stage: int = PowerGrid.get_stage(DistrictSceneFactory.DISTRICTS[i])
		if i == _current_district_idx:
			stage = maxi(stage, mini(int(float(parts) / 2.0), 2))
		var pct: int = [0, 33, 67, 100][clampi(stage, 0, 3)]
		if _completed_districts.has(i):
			pct = 100
		progress.append(pct)
	Style3OrganicCityMap.draw_city_map(canvas, rect, _current_district_idx + 1, progress, names, ThemeDB.fallback_font)
	canvas.draw_rect(rect, Color(COL_BRONZE, 0.72), false, 1.0)


func _is_world_point_revealed(pt: Vector2) -> bool:
	var span: Vector2 = _world_max - _world_min
	if not Rect2(_world_min, span).has_point(pt):
		return false
	var gx: int = clampi(int(floorf(((pt.x - _world_min.x) / span.x) * float(FOG_GRID_RES))), 0, FOG_GRID_RES - 1)
	var gz: int = clampi(int(floorf(((pt.y - _world_min.y) / span.y) * float(FOG_GRID_RES))), 0, FOG_GRID_RES - 1)
	return _fog_cells[gz * FOG_GRID_RES + gx] >= 28


func _world_to_rect(pt: Vector2, rect: Rect2) -> Vector2:
	var span: Vector2 = _world_max - _world_min
	var u: float = clampf((pt.x - _world_min.x) / maxf(0.1, span.x), 0.0, 1.0)
	var v: float = clampf((pt.y - _world_min.y) / maxf(0.1, span.y), 0.0, 1.0)
	return Vector2(rect.position.x + u * rect.size.x, rect.position.y + v * rect.size.y)


func _make_action_btn(min_w: float, min_h: float) -> Button:
	var b: Button = Button.new()
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", COL_TEXT_MAIN)
	b.add_theme_stylebox_override("normal", _make_panel_box(COL_BG_DARK, COL_BRONZE, 1, 3))
	b.add_theme_stylebox_override("hover", _make_panel_box(COL_BG_DARK, COL_AMBER, 1, 3))
	b.add_theme_stylebox_override("pressed", _make_panel_box(COL_BG_DEEP, COL_AMBER, 2, 3))
	return b


func _make_panel_box(bg: Color, border: Color, border_w: int, radius: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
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
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb

func _on_hud_vis_changed(_shown: bool) -> void:
	_sync_minimap_visibility()

func _on_game_state_changed(_state: int) -> void:
	_sync_minimap_visibility()

func _on_ui_screen_toggled(_id: StringName) -> void:
	_sync_minimap_visibility()

func _sync_minimap_visibility() -> void:
	var blocked: bool = _is_full_open or (GameManager != null and not GameManager.is_playing()) or (UIManager != null and UIManager.is_hud_blocked())
	if _mini_btn != null:
		_mini_btn.visible = not blocked
	if _mini_title != null:
		_mini_title.visible = not blocked
