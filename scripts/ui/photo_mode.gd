extends Control
## Photo mode overlay — unobstructed view with scalar colour
## filters. Every filter is applied on top of a snapshot of the live
## WorldEnvironment taken when photo mode opens, and the snapshot is
## restored on close or when switching to "none" — so a filter can never
## leak into normal gameplay (the old scripts/systems/photo_mode.gd never
## restored anything).

var active: bool = false
var _shots: int = 0

const FILTERS: Array[String] = ["none", "noir", "faded", "vivid", "bright", "moody", "bloom"]
var _fi: int = 0
var _env_snap: Dictionary = {}
var _filtered_environment: Environment

const SHOTS_DIR := "user://screenshots/"
## The album (photo_album_ui.gd) shows these instead of decoding whole screens.
const SMALL_DIR := "user://screenshots/small/"
const SMALL_WIDTH := 256
## A finger that travels this share of the screen changes the filter, a shorter touch takes the photo.
const SWIPE_SHARE := 0.10
var _down := Vector2.INF
var _busy := false
var _note: Label
var _fade: Tween

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_note = Label.new()
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_font_size_override("font_size", 20)
	_note.add_theme_color_override("font_color", UnslopThemeStyler.INK)
	_note.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
	_note.add_theme_constant_override("outline_size", 5)
	add_child(_note)
	_note.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_note.offset_left = 32.0
	_note.offset_right = -32.0
	_note.offset_top = -92.0
	_note.offset_bottom = -28.0

## The HUD and its notices are hidden here, so the photo mode speaks for itself.
func _say(text: String) -> void:
	_note.text = text
	_note.show()
	_note.modulate.a = 1.0
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = create_tween()
	_fade.tween_interval(2.6)
	_fade.tween_property(_note, "modulate:a", 0.0, 0.3)

func toggle(notify: bool = true) -> void:
	active = not active
	visible = active
	EventBus.hud_visibility_changed.emit(not active)
	if notify and active:
		_say(LocalizationManager.t("PHOTO_MODE_TOUCH" if InputService.is_touch_device() else "PHOTO_MODE_ON"))
	elif notify:
		EventBus.inventory_notice.emit(LocalizationManager.t("PHOTO_MODE_OFF"))
	_down = Vector2.INF
	if active:
		_snapshot_env()
		_apply_filter()
	else:
		_restore_env()
		_filtered_environment = null
		_env_snap.clear()
		_fi = 0

func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventScreenTouch and event.index == 0:
		get_viewport().set_input_as_handled()
		if event.pressed:
			_down = event.position
		elif _down.is_finite():
			var travel := absf(event.position.x - _down.x)
			_down = Vector2.INF
			if travel > SWIPE_SHARE * get_viewport_rect().size.x:
				_next_filter()
			else:
				_capture()
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	get_viewport().set_input_as_handled()  # Tab cycles the filters here, it must not open the inventory behind
	if event.is_action_pressed("photo_mode") or event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_pause"):
		toggle()
	elif event.is_action_pressed("photo_capture"):
		_capture()
	elif event.keycode == KEY_TAB:
		_next_filter()

func _next_filter() -> void:
	_fi = (_fi + 1) % FILTERS.size()
	_apply_filter()
	_say(LocalizationManager.tf("PHOTO_FILTER", [LocalizationManager.t("PHOTO_FILTER_" + FILTERS[_fi].to_upper())]))

## The caption must not be in the picture: it steps aside for the one frame that is kept.
func _capture() -> void:
	if _busy or DisplayServer.get_name() == "headless":
		return
	_busy = true
	_note.hide()
	await RenderingServer.frame_post_draw
	_busy = false
	if not is_inside_tree() or not active:
		return
	var frame := get_viewport().get_texture().get_image()
	_save_shot(frame)

func _save_shot(frame: Image) -> void:
	var path := ""
	if frame != null and not frame.is_empty() and DirAccess.make_dir_recursive_absolute(SMALL_DIR) == OK:
		var shot_name := "photo_%d_%d.png" % [int(Time.get_unix_time_from_system()), Time.get_ticks_usec()]
		if frame.save_png(SHOTS_DIR + shot_name) == OK:
			path = SHOTS_DIR + shot_name
			var small := frame.duplicate() as Image
			small.resize(SMALL_WIDTH, maxi(1, roundi(float(SMALL_WIDTH) * frame.get_height() / frame.get_width())), Image.INTERPOLATE_BILINEAR)
			small.save_png(SMALL_DIR + shot_name)
	if path.is_empty():
		_say(LocalizationManager.t("PHOTO_SAVE_FAILED"))
		return
	_shots += 1
	_say(LocalizationManager.tf("PHOTO_SAVED", [_shots]))
	EventBus.photo_captured.emit(path)

func _env() -> Environment:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return null
	var w := cam.get_world_3d()
	return w.environment if w != null else null

const _SNAP_KEYS: Array[String] = [
	"adjustment_enabled", "adjustment_brightness", "adjustment_contrast",
	"adjustment_saturation", "glow_enabled", "glow_intensity",
]

func _exit_tree() -> void:
	_restore_env()
	if active and is_instance_valid(EventBus) and EventBus.is_inside_tree():
		EventBus.hud_visibility_changed.emit(true)
	active = false


func _snapshot_env() -> void:
	_filtered_environment = _env()
	var e := _filtered_environment
	_env_snap.clear()
	if e == null:
		return
	for k in _SNAP_KEYS:
		_env_snap[k] = e.get(k)

func _restore_env() -> void:
	if not is_instance_valid(_filtered_environment):
		return
	for k in _env_snap:
		_filtered_environment.set(k, _env_snap[k])

func _apply_filter() -> void:
	_restore_env()  # always start from the untouched snapshot
	var e := _filtered_environment
	if not is_instance_valid(e):
		return
	match FILTERS[_fi]:
		"noir":
			e.adjustment_enabled = true
			e.adjustment_saturation = 0.0
			e.adjustment_contrast = 1.4
		"faded":
			e.adjustment_enabled = true
			e.adjustment_saturation = 0.45
			e.adjustment_contrast = 0.92
		"vivid":
			e.adjustment_enabled = true
			e.adjustment_saturation = 1.45
			e.adjustment_contrast = 1.12
		"bright":
			e.adjustment_enabled = true
			e.adjustment_brightness = 1.18
		"moody":
			e.adjustment_enabled = true
			e.adjustment_brightness = 0.82
			e.adjustment_contrast = 1.25
		"bloom":
			e.glow_enabled = true
			e.glow_intensity = float(_env_snap.get("glow_intensity", 0.8)) + 0.9
