extends Control
## T15: удержание -> аналоговый радиальный выбор из 6 быстрых слотов.
## Работает и на ПК (мышь), и на тач-устройствах (BtnWheel в hud_3d.gd):
## угол считается по НАКОПЛЕННОМУ смещению указателя от точки открытия,
## а не по абсолютной позиции — курсор в игре обычно захвачен (CAPTURED),
## и накопленная относительная дельта работает одинаково для мыши и тача.

const QUICK_SLOTS := preload("res://scripts/ui/quick_slots.gd")

const RADIUS: float = 184.0
const DEADZONE: float = 18.0
const SLOT_COUNT: int = 6
const PANEL := ThemeProvider.COLOR_BG_PANEL
const BRASS := ThemeProvider.COLOR_AMBER
const HUB := 78.0
const ORBIT := 128.0
const BONE := ThemeProvider.COLOR_TEXT

## V2 SKIN WIRING P1: same slot chrome as hud_3d.gd's quickslots, drawn under
## each wedge's icon position. Loaded once; null (skipped) if missing on disk.
const _CHROME_PATH := "res://assets/textures/ui_v2/quickslot_v2_72.png"
var _chrome: Texture2D = load(_CHROME_PATH) if ResourceLoader.exists(_CHROME_PATH) else null

var _open: bool = false
var _paused_before: bool = false
var _drag: Vector2 = Vector2.ZERO
var _highlight: int = -1
var _center: Vector2 = Vector2.ZERO
var _icons: Control
var _caption: Label

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_icons = Control.new()
	_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icons)
	_caption = Label.new()
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.add_theme_font_size_override("font_size", 16)
	_caption.add_theme_color_override("font_color", BONE)
	add_child(_caption)
	EventBus.ui_screen_opened.connect(_on_ui_screen_opened)

func _exit_tree() -> void:
	close(false)

func _on_ui_screen_opened(_id: StringName) -> void:
	close(false)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"quick_wheel") and not event.is_echo():
		open()
	elif event.is_action_released(&"quick_wheel") and _open:
		close(true)
	elif _open and event is InputEventMouseMotion:
		_drag_by((event as InputEventMouseMotion).relative)

func _input(event: InputEvent) -> void:
	if _open and event.is_action_pressed(&"ui_cancel"):
		close(false)
		get_viewport().set_input_as_handled()
	elif _open and event is InputEventScreenDrag:
		_drag_by((event as InputEventScreenDrag).relative)

func open() -> void:
	if _open or not GameManager.is_playing() or UIManager.is_hud_blocked() or get_tree().paused:
		return
	_paused_before = get_tree().paused
	_open = true
	_drag = Vector2.ZERO
	_highlight = -1
	_center = get_viewport().get_visible_rect().size * 0.5
	_caption.text = ""
	_caption.position = _center - Vector2(64, 40)
	_caption.size = Vector2(128, 80)
	_rebuild_icons()
	get_tree().paused = true
	visible = true
	queue_redraw()

## select=false отменяет выбор (например, отпустили тач мимо кнопки).
func close(select: bool) -> void:
	if not _open:
		return
	_open = false
	# A blocking sheet hides the HUD; only Pause inherits our pause lease.
	get_tree().paused = _paused_before or GameManager.is_paused()
	visible = false
	if select and _highlight >= 0:
		var hud: Node = get_parent()
		if is_instance_valid(hud) and hud.has_method("_use_quick_slot"):
			hud.call("_use_quick_slot", _highlight)

## A drag and release can arrive before the next draw, especially on touch.
func _drag_by(motion: Vector2) -> void:
	_drag += motion
	var next := -1
	if _drag.length() > DEADZONE:
		var angle: float = _drag.angle()
		var slice: float = TAU / SLOT_COUNT
		# -90° сдвиг: слот 0 сверху, дальше по часовой.
		var a: float = fposmod(angle + PI * 0.5 + slice * 0.5, TAU)
		next = int(a / slice) % SLOT_COUNT
	if next == _highlight:
		return
	_highlight = next
	_caption.text = ""
	if next >= 0:
		var item_id := _shown(QUICK_SLOTS.read()[next])
		_caption.text = LocalizationManager.t("SCR_FONARIK") if item_id == &"flashlight" else LocalizationManager.name_for("ITEM_", item_id, "")
	for i: int in _icons.get_child_count():
		(_icons.get_child(i) as Control).modulate.a = 1.0 if i == _highlight else 0.65
	queue_redraw()

## A sector shows the gun it draws, like the bar does.
func _shown(item_id: StringName) -> StringName:
	return QUICK_SLOTS.shown_item(item_id, QUICK_SLOTS.held_item(get_tree().get_first_node_in_group("player")))

func _rebuild_icons() -> void:
	for child: Node in _icons.get_children():
		child.free()
	var bound: Array = QUICK_SLOTS.read()
	for i: int in SLOT_COUNT:
		var angle: float = -PI * 0.5 + TAU * i / SLOT_COUNT
		var root := Control.new()
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.position = _center + Vector2.from_angle(angle) * ORBIT - Vector2(20, 20)
		root.modulate.a = 0.65
		_icons.add_child(root)
		if StringName(bound[i]) != &"":
			preload("res://scripts/ui/item_icons.gd").draw_icon(root, _shown(bound[i]), 40.0)

func _draw() -> void:
	if not _open:
		return
	draw_circle(_center, RADIUS, PANEL)
	draw_circle(_center, HUB, ThemeProvider.COLOR_BG_DARK)
	draw_arc(_center, HUB, 0, TAU, 96, ThemeProvider.COLOR_BORDER, 2, true)
	if _highlight < 0:
		draw_circle(_center, 6, BRASS)
	var slice := TAU / SLOT_COUNT
	for i in SLOT_COUNT:
		var mid := -PI * 0.5 + slice * i
		var start := mid - slice * 0.5
		var end := mid + slice * 0.5
		var active := i == _highlight
		var edge := BRASS if active else ThemeProvider.COLOR_BORDER
		if active:
			draw_arc(_center, ORBIT, start, end, 48, ThemeProvider.COLOR_IRON, 96, true)
			draw_arc(_center, HUB, start, end, 32, BRASS, 2, true)
		var spoke := Vector2.from_angle(start)
		draw_line(_center + spoke * HUB, _center + spoke * RADIUS, ThemeProvider.COLOR_BORDER, 2, true)
		draw_arc(_center, RADIUS, start + 0.02, end - 0.02, 48, edge, 4 if active else 2, true)
		var direction := Vector2.from_angle(mid)
		var icon_pos := _center + direction * ORBIT
		if _chrome != null:
			draw_texture_rect(_chrome, Rect2(icon_pos - Vector2(30, 30), Vector2(60, 60)), false)
		var number := _center + direction * 170.0 + Vector2(-12, 5)
		draw_string(get_theme_default_font(), number, str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 24, 14, edge if active else BONE)
