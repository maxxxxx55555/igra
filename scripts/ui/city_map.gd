extends Control
## Карта города: прогресс энергосети и переход между районами.
##
## Прежняя версия была заглушкой: восемь кружков через _draw(), английские
## подписи мимо локализации, кнопка «Close (K)» и никакой возможности
## куда-либо пойти. Между тем перемещаться по городу больше нечем — в
## районах нет порталов, а WorldRuntime умеет строить любой район по
## сигналу district_entered. Пока карта молчала, игрок навсегда оставался
## в пригороде, то есть 10 из 11 районов были недостижимы.
##
## Теперь это рабочий экран: видно стадию каждого района, что его открывает
## и куда можно отправиться.

const CANON: Array[StringName] = [
	&"suburbs", &"residential", &"park", &"school", &"hospital", &"gas_station",
	&"police", &"warehouses", &"industrial", &"substation", &"power_station",
]

## Цвет кружка по стадии восстановления.
const STAGE_COLORS: Array[Color] = [
	ThemeProvider.COLOR_TEXT_DIM,  # DARK
	ThemeProvider.COLOR_AMBER,  # PARTIAL
	ThemeProvider.COLOR_SODIUM,  # STREETS
	ThemeProvider.COLOR_AMBER_HI,  # FULL
]

## V2 SKIN WIRING P1: hex_[color]_128.png per DistrictData.Stage, plus a
## separate "locked" hex for districts not yet unlocked at all.
const _HEX_ICON: Array[String] = [
	"res://assets/textures/ui_v2/hex_grey_128.png",   # DARK
	"res://assets/textures/ui_v2/hex_amber_128.png",  # PARTIAL
	"res://assets/textures/ui_v2/hex_amber_128.png",  # STREETS
	"res://assets/textures/ui_v2/hex_green_128.png",  # FULL
]
const _HEX_LOCKED := "res://assets/textures/ui_v2/hex_locked_128.png"

## Ключи перечислены явно, а не собираются как "MAP_STAGE_%d": проверка
## локализации ищет ключи по коду и на склеенных именах ничего не находит.
const STAGE_KEYS: Array[String] = [
	"MAP_STAGE_0", "MAP_STAGE_1", "MAP_STAGE_2", "MAP_STAGE_3",
]

## Stack the name and stage so a long translated district never competes
## with the travel button or forces a horizontal scrollbar.
const ACTION_SIZE := Vector2(140, 48)

var _map_viewport: Viewport
var _list: VBoxContainer = null
var _title: Label = null
var _close_button: Button = null
var _map_art: Node = null
var _panel: PanelContainer = null
var _scroll: ScrollContainer = null

## Wave 2: a quiet, light-revealed street plan behind the travel list. It is
## drawn from the real PowerGrid stages, so restored blocks carry sodium pools
## and dark ones stay as faint architecture. No enemies, no player arrow.
class LightRevealArt:
	extends Control

	var _stages: Dictionary = {}

	func refresh(pg: Node) -> void:
		_stages.clear()
		if pg != null:
			for id: StringName in CANON:
				_stages[id] = int(pg.get_stage(id))
		queue_redraw()

	func _draw() -> void:
		var prog: Array[int] = []
		var names: Array[String] = []
		var cur_idx: int = 1
		var cur_id: StringName = StringName(DistrictManager.current_district) if DistrictManager != null else &"suburbs"
		for i: int in CANON.size():
			var id: StringName = CANON[i]
			if id == cur_id:
				cur_idx = i + 1
			var st: int = int(_stages.get(id, 0))
			var pct: int = 100 if st >= DistrictData.Stage.FULL else (66 if st >= DistrictData.Stage.STREETS else (33 if st == DistrictData.Stage.PARTIAL else 0))
			prog.append(pct)
			names.append(LocalizationManager.name_for("DISTRICT_NAME_", id))
		var map_w: float = maxf(0.0, size.x - clampf(size.x * 0.36, 430.0, 640.0) - 48.0)
		var map_rect := Rect2(16.0, 16.0, map_w, maxf(0.0, size.y - 32.0))
		Style3OrganicCityMap.draw_city_map(self, map_rect, cur_idx, prog, names, ThemeProvider.heading_font())
		draw_rect(map_rect, AntiSlopThemeDirector.COL_IRON_EDGE, false, 1.0)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()
	_build()
	_refresh()
	_map_viewport = get_viewport()
	if not _map_viewport.size_changed.is_connected(_apply_map_layout):
		_map_viewport.size_changed.connect(_apply_map_layout)
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)
	if not EventBus.district_stage_changed.is_connected(_on_district_stage_changed):
		EventBus.district_stage_changed.connect(_on_district_stage_changed)
	if not EventBus.district_entered.is_connected(_on_district_entered):
		EventBus.district_entered.connect(_on_district_entered)
	visibility_changed.connect(func() -> void:
		if visible:
			_refresh())

func _exit_tree() -> void:
	if is_instance_valid(_map_viewport) and _map_viewport.size_changed.is_connected(_apply_map_layout):
		_map_viewport.size_changed.disconnect(_apply_map_layout)
	_map_viewport = null
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)
	if is_instance_valid(EventBus) and EventBus.district_stage_changed.is_connected(_on_district_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_district_stage_changed)
	if is_instance_valid(EventBus) and EventBus.district_entered.is_connected(_on_district_entered):
		EventBus.district_entered.disconnect(_on_district_entered)

func _on_district_stage_changed(_district_id: StringName, _stage: int) -> void:
	_refresh()

func _on_district_entered(_district_id: StringName) -> void:
	_refresh()

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = UnslopThemeStyler.COAL  # keep the live player/enemies out of the charted city
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	_map_art = LightRevealArt.new()
	(_map_art as Control).name = "LightRevealMap"
	(_map_art as Control).set_anchors_preset(Control.PRESET_FULL_RECT)
	(_map_art as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_map_art)

	_panel = PanelContainer.new()
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	_panel.add_child(root)

	_title = Label.new()
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_title)
	UnslopThemeStyler.UIWindowFrame.apply(_panel, _title)
	_title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI)

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.follow_focus = true
	root.add_child(_scroll)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)

	var close := Button.new()
	_close_button = close
	close.text = LocalizationManager.t("BTN_CLOSE")
	close.custom_minimum_size = Vector2(160, 48)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	close.pressed.connect(_close)
	root.add_child(close)
	_apply_map_layout()

## Wave 2.5: the city stays visible on the left 62-66%. The list occupies a
## 36%-wide right column (capped so a desktop does not get a absurdly wide list),
## and every row was compacted enough that no horizontal scroll bar appears.
func _apply_map_layout() -> void:
	if _panel == null or _scroll == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var column_w: float = clampf(vp.x * 0.36, 430.0, 640.0)
	var panel_h: float = minf(vp.y - 36.0, 640.0)
	var margin: float = 18.0
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -margin - column_w
	_panel.offset_right = -margin
	_panel.offset_top = -panel_h * 0.5
	_panel.offset_bottom = panel_h * 0.5
	_panel.custom_minimum_size = Vector2(column_w, panel_h)
	var target := Style3OrganicCityMap.touch_px(_close_button)
	_close_button.custom_minimum_size.y = target
	for row in _list.get_children():
		_fit_row(row, target)
	Style3OrganicCityMap.fit_font(_title, 24)
	Style3OrganicCityMap.fit_font(_close_button, ThemeProvider.FONT_SIZE_BUTTON)
	(_map_art as Control).queue_redraw()

func _fit_row(row: Node, target: float) -> void:
	var action := row.find_child("Travel", true, false) as Button
	action.custom_minimum_size.y = target
	Style3OrganicCityMap.fit_font(action, ThemeProvider.FONT_SIZE_BUTTON)
	for label: Label in row.find_children("*", "Label", true, false):
		Style3OrganicCityMap.fit_font(label, 18 if label.name == &"DistrictName" else 14)


func _on_language_changed(_language: String) -> void:
	_close_button.text = LocalizationManager.t("BTN_CLOSE")
	_refresh()

func _refresh() -> void:
	if _list == null:
		return
	# District progress and locale changes rebuild the travel list. Restore
	# focus by destination rather than by row index when a district opens.
	var focus := get_viewport().gui_get_focus_owner()
	var destination: StringName = &""
	if focus != null and _list.is_ancestor_of(focus):
		destination = focus.get_meta(&"travel_to", &"")
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	var pg := get_node_or_null("/root/PowerGrid")
	var dm := get_node_or_null("/root/DistrictManager")
	var current: StringName = StringName(dm.current_district) if dm != null else &""
	var restored := 0
	for id in CANON:
		if pg != null and pg.get_stage(id) >= DistrictData.Stage.FULL:
			restored += 1
	if _title != null:
		_title.text = LocalizationManager.tf("MAP_PROGRESS", [restored, CANON.size()])
	if _map_art != null and _map_art.has_method("refresh"):
		_map_art.call("refresh", pg)

	var target := Style3OrganicCityMap.touch_px(_close_button)
	for id in CANON:
		var row := _make_row(id, pg, current)
		_list.add_child(row)
		_fit_row(row, target)
		if id == destination:
			var action := row.find_child("Travel", true, false) as Button
			if action != null and not action.disabled:
				action.grab_focus()

func _make_row(id: StringName, pg: Node, current: StringName) -> Control:
	var stage: int = pg.get_stage(id) if pg != null else 0
	var unlocked: bool = pg.is_unlocked(id) if pg != null else false
	var is_here: bool = id == current

	var row := PanelContainer.new()
	var inset := StyleBoxFlat.new()
	inset.set_content_margin_all(10.0)
	var finish := UnslopThemeStyler.Finish.CARD_LIT if is_here else UnslopThemeStyler.Finish.CARD
	row.add_theme_stylebox_override(&"panel", UnslopThemeStyler.finish_box(inset, finish))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	row.add_child(hb)
	if is_here:
		var marker := ColorRect.new()
		marker.color = ThemeProvider.COLOR_SODIUM
		marker.custom_minimum_size.x = 4
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(marker)

	# Герб района — какой это район; отдельно от кружка ниже (тот про стадию сети).
	var crest_path := "res://assets/textures/crests/crest_%s_96.png" % String(id)
	if ResourceLoader.exists(crest_path):
		var crest := TextureRect.new()
		crest.texture = load(crest_path)
		crest.custom_minimum_size = Vector2(32, 32)
		crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		crest.modulate.a = 1.0 if unlocked else 0.4
		hb.add_child(crest)

	# Индикатор стадии: hex-пип V2 (заблокирован -> серый замочный hex,
	# иначе цвет по стадии сети). Цветной ColorRect ниже — запасной вариант,
	# если файла нет на диске.
	var hex_path := _HEX_LOCKED if not unlocked else _HEX_ICON[clampi(stage, 0, 3)]
	if ResourceLoader.exists(hex_path):
		var hex := TextureRect.new()
		hex.texture = load(hex_path)
		hex.custom_minimum_size = Vector2(16, 16)
		hex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		hex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hex.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(hex)
	else:
		var dot := ColorRect.new()
		dot.color = STAGE_COLORS[clampi(stage, 0, 3)]
		dot.custom_minimum_size = Vector2(14, 14)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(dot)

	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	details.add_theme_constant_override(&"separation", 4)
	hb.add_child(details)
	var name_lbl := Label.new()
	name_lbl.name = &"DistrictName"
	name_lbl.text = _display_name(id, pg)
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_font_override(&"font", ThemeProvider.heading_font())
	name_lbl.add_theme_font_size_override(&"font_size", 18)
	name_lbl.add_theme_color_override("font_color",
		ThemeProvider.COLOR_TEXT if unlocked else ThemeProvider.COLOR_TEXT_DIM)
	details.add_child(name_lbl)

	var stage_lbl := Label.new()
	stage_lbl.text = LocalizationManager.t(STAGE_KEYS[clampi(stage, 0, 3)])
	stage_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var badge := StyleBoxFlat.new()
	badge.bg_color = ThemeProvider.COLOR_BG_DARK
	badge.border_color = STAGE_COLORS[clampi(stage, 0, 3)]
	badge.border_width_left = 4
	badge.set_corner_radius_all(4)
	badge.set_content_margin_all(4)
	badge.content_margin_left = 10
	stage_lbl.add_theme_stylebox_override("normal", badge)
	stage_lbl.add_theme_font_size_override("font_size", 14)
	stage_lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT if stage == DistrictData.Stage.FULL else badge.border_color)
	details.add_child(stage_lbl)

	var action := Button.new()
	action.name = "Travel"
	CraftThemeBridge.prepare_action(action, unlocked and not is_here)
	action.alignment = HORIZONTAL_ALIGNMENT_CENTER
	action.set_meta(&"travel_to", id)
	action.custom_minimum_size = ACTION_SIZE.max(Vector2.ONE * OrganicCityMapRenderer.touch_extent(get_viewport()))
	action.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if is_here:
		action.text = LocalizationManager.t("MAP_YOU_ARE_HERE")
		action.add_theme_color_override("font_disabled_color", ThemeProvider.COLOR_SODIUM)
		action.disabled = true
	elif not unlocked:
		var need: String = pg.missing_prerequisite_name(id) if pg != null else ""
		stage_lbl.text = LocalizationManager.t("MAP_STATUS_LOCKED")
		stage_lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
		row.modulate.a = 0.84
		action.text = LocalizationManager.tf("MAP_LOCKED_BY", [need]) if not need.is_empty() else LocalizationManager.t("SKILL_LOCKED")
		action.disabled = true
	else:
		action.text = LocalizationManager.t("MAP_TRAVEL")
		action.pressed.connect(_travel.bind(id))
	hb.add_child(action)
	return row

func _display_name(id: StringName, pg: Node) -> String:
	# display_name в .tres записан по-русски; для остальных 12 языков имя
	# берётся из словаря по ключу DISTRICT_NAME_<ID>.
	var fallback: String = ""
	if pg != null:
		var d = pg.get_district(id)
		if d != null:
			fallback = String(d.display_name)
	return LocalizationManager.name_for("DISTRICT_NAME_", id, fallback)

## Переход строит WorldRuntime: он слушает district_entered и пересобирает
## район вместе с врагами и лутом.
func _travel(id: StringName) -> void:
	var dm := get_node_or_null("/root/DistrictManager")
	if dm != null and dm.has_method("transition_to"):
		dm.transition_to(String(id))
	else:
		EventBus.district_entered.emit(id)
	_close()

func _close() -> void:
	var ui := get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method("close"):
		ui.close(&"city_map")
	else:
		visible = false
