extends Node
## Autoload "WowDirector" — a light touch of juice at the three moments that
## carry the game in a short: the first streetlight coming back on, the grid
## cascade (every district restored), and the victory ending.
##
## Everything here is ADDITIVE and REVERSIBLE — a screen-shake burst (through
## ScreenShake, so "Reduce Screen Shake" still suppresses it), a brief
## full-screen colour flash on its own CanvasLayer, and — only when the
## opt-in Trailer Mode is on — a short slow-mo + FOV punch and the HUD
## hidden. No persistent game state is touched. Camera *position* paths are
## deliberately not done here (they need a Godot pass to frame); the preset
## table below is where they would slot in.

## A find and a finished daily throw a burst in front of the player (one burst of each, played again; Effects Low draws none).
const SPARKLE := preload("res://scenes/vfx/vfx_sparkle.tscn")
const CONFETTI := preload("res://scenes/vfx/vfx_confetti.tscn")
const BURST_AHEAD_M: float = 2.2  # at 0.9 m the particles that flew toward the camera filled the screen
const BURST_HEIGHT_M: float = 1.3

const _PRESETS: Dictionary = {
	"first_light": {"trauma": 0.30, "flash": Color(1.00, 0.82, 0.45), "flash_a": 0.20, "flash_t": 0.5, "slowmo": 1.0, "fov": 0.0},
	"cascade":     {"trauma": 0.55, "flash": Color(1.00, 0.95, 0.80), "flash_a": 0.28, "flash_t": 0.8, "slowmo": 0.5, "fov": 4.0},
	"ending":      {"trauma": 0.45, "flash": Color(0.92, 0.62, 0.32), "flash_a": 0.26, "flash_t": 1.0, "slowmo": 0.4, "fov": 3.0},
	# docs/GAMEFEEL_SPEC.md - explosions: shake only, no flash/slowmo (flash_a=0
	# means this never draws). Token itself kept off pure white anyway
	# (GDD.md:280 V02 bans #fff) using the same warm palette as the others.
	"explosion":   {"trauma": 0.35, "flash": Color(1.00, 0.82, 0.45), "flash_a": 0.0, "flash_t": 0.1, "slowmo": 1.0, "fov": 0.0},
}

var _first_light_done: bool = false
var _flash_layer: CanvasLayer = null
var _flash: ColorRect = null
var _hitstop_active := false
var _time_tween: Tween
var _time_scale_before := 1.0
var _time_scale_owned := 1.0
var _time_scene: Node
var _flash_tween: Tween
var _camera_tween: Tween
var _camera: Camera3D
var _base_fov: float
var _bursts: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.game_state_changed.connect(_on_state_changed)
	EventBus.player_died.connect(_restore_time_effect)
	EventBus.game_over.connect(_restore_time_effect)
	EventBus.settings_changed.connect(_on_setting_changed)
	EventBus.streetlight_activated.connect(_on_streetlight)
	EventBus.district_restored.connect(_on_district_restored)
	EventBus.game_won.connect(func() -> void: wow("ending"))
	EventBus.game_started.connect(func() -> void: _first_light_done = false)
	EventBus.secret_found.connect(func(_id: String) -> void: burst(SPARKLE))
	EventBus.quest_completed.connect(func(_id: String) -> void: burst(CONFETTI))
	call_deferred("_wire_late")

## The daily challenge is a later autoload than this one.
func _wire_late() -> void:
	var daily := get_node_or_null("/root/DailyChallengeManager")
	if daily != null:
		daily.completed.connect(func(_reward: int) -> void: burst(CONFETTI))

## Plays `scene` in front of the player: the first time it is made, after that it is played again.
func burst(scene: PackedScene) -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null or int(SettingsManager.get_setting("effects", 2)) < 1:
		return
	var camera := get_viewport().get_camera_3d()
	var ahead: Vector3 = -camera.global_transform.basis.z if camera != null else -player.global_transform.basis.z
	var at: Vector3 = player.global_position + Vector3.UP * BURST_HEIGHT_M + ahead * BURST_AHEAD_M
	var cached: Variant = _bursts.get(scene)  # the cast of a freed burst is an error: ask first
	var fx: VFXBurst = cached as VFXBurst if is_instance_valid(cached) else null
	if fx != null:
		fx.global_position = at
		fx.replay()
		return
	fx = scene.instantiate() as VFXBurst
	fx.pooled = true
	fx.position = at
	get_tree().root.add_child(fx)
	_bursts[scene] = fx

func _on_streetlight(_id: Variant) -> void:
	if _first_light_done:
		return
	_first_light_done = true
	wow("first_light")

func _on_district_restored(_id: Variant, _stage: Variant) -> void:
	var pg := get_node_or_null("/root/PowerGrid")
	if pg != null and pg.has_method("all_restored") and pg.all_restored():
		wow("cascade")

func wow(kind: String) -> void:
	var p: Dictionary = _PRESETS.get(kind, {})
	if p.is_empty():
		return
	var ss := _screen_shake()
	if not _setting("reduce_camera_motion", false) and ss != null and ss.has_method("add_trauma"):
		ss.add_trauma(float(p["trauma"]))
	if float(p["flash_a"]) > 0.0 and not _setting("reduce_flash", false):
		_flash_screen(p["flash"], float(p["flash_a"]), float(p["flash_t"]))
	if _trailer_on():
		EventBus.hud_visibility_changed.emit(false)
		_cinematic(p)

func _trailer_on() -> bool:
	return _setting("trailer_mode", false)

func _setting(key: String, default: bool) -> bool:
	return bool(SettingsManager.get_setting(key, default))

## docs/GAMEFEEL_SPEC.md hit-stop: brief real-time Engine.time_scale dip,
## capped at 80ms on an unscaled tween. Guarded against re-entry — two boss hits in
## the same beat must not stack multiplicatively (GAMEFEEL_SPEC's own rule).
## It gives back the scale it found only if the scale is still its own dip: the end of a cinematic's slow-motion writes 1.0 meanwhile, and the old
## scale put back over it left the game at half speed (CORRECTION_LOG 246).
func hit_stop(ms: float = 80.0, scale: float = 0.25) -> void:
	if _blocked() or _time_tween != null or _setting("reduce_time_fx", false):
		return
	if not is_finite(ms) or not is_finite(scale) or ms <= 0.0 or scale <= 0.0 or scale >= 1.0:
		return
	_set_time_effect(Engine.time_scale * scale, minf(ms, 80.0) / 1000.0)
	_hitstop_active = true


func _blocked() -> bool:
	return not is_inside_tree() or get_tree().paused or GameManager.is_paused() or GameManager.is_dead()


func _on_state_changed(_state: int) -> void:
	_restore_time_effect()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_restore_time_effect()


func _process(_delta: float) -> void:
	if _time_tween != null and (_blocked() or get_tree().current_scene != _time_scene or _setting("reduce_time_fx", false)):
		_restore_time_effect()


func _on_setting_changed(key: String, value: Variant) -> void:
	if not value is bool or not value:
		return
	match key:
		"reduce_time_fx":
			_restore_time_effect()
		"reduce_camera_motion":
			_stop_camera()
		"reduce_flash":
			_stop_flash()


func _set_time_effect(scale: float, seconds: float) -> void:
	if _blocked():
		return
	_restore_time_effect()
	_time_scene = get_tree().current_scene
	if _time_scene != null:
		_time_scene.tree_exiting.connect(_restore_time_effect)
	_time_scale_before = Engine.time_scale
	_time_scale_owned = scale
	Engine.time_scale = scale
	_time_tween = create_tween().set_ignore_time_scale(true)
	_time_tween.tween_interval(seconds)
	_time_tween.tween_callback(_restore_time_effect)


func _restore_time_effect() -> void:
	_hitstop_active = false
	if _time_tween == null:
		return
	if is_instance_valid(_time_scene) and _time_scene.tree_exiting.is_connected(_restore_time_effect):
		_time_scene.tree_exiting.disconnect(_restore_time_effect)
	_time_scene = null
	_time_tween.kill()
	_time_tween = null
	if is_equal_approx(Engine.time_scale, _time_scale_owned):
		Engine.time_scale = _time_scale_before


func _exit_tree() -> void:
	_restore_time_effect()
	_stop_flash()
	_stop_camera()


func _stop_camera() -> void:
	if _camera_tween != null:
		_camera_tween.kill()
		_camera_tween = null
		if is_instance_valid(_camera):
			_camera.fov = _base_fov
		_camera = null


func _stop_flash() -> void:
	if _flash_tween != null:
		_flash_tween.kill()
		_flash_tween = null
	if is_instance_valid(_flash):
		_flash.hide()


func _cinematic(p: Dictionary) -> void:
	var slow: float = float(p.get("slowmo", 1.0))
	var cam := get_viewport().get_camera_3d()
	var fov_add: float = float(p.get("fov", 0.0))
	if cam != null and fov_add > 0.0 and not _setting("reduce_camera_motion", false):
		_stop_camera()
		_camera = cam
		_base_fov = cam.fov
		_camera_tween = cam.create_tween()
		_camera_tween.tween_property(cam, "fov", _base_fov - fov_add, 0.25)
		_camera_tween.tween_property(cam, "fov", _base_fov, 0.9)
		_camera_tween.tween_callback(_stop_camera)
	if slow < 1.0 and not _setting("reduce_time_fx", false):
		_set_time_effect(slow, 0.9)

func _flash_screen(col: Color, alpha: float, dur: float) -> void:
	if not is_instance_valid(_flash):
		_flash_layer = CanvasLayer.new()
		_flash_layer.layer = 190
		_flash_layer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_flash_layer)
		_flash = ColorRect.new()
		_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
		_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_flash_layer.add_child(_flash)
	_stop_flash()
	_flash.color = Color(col.r, col.g, col.b, 0.0)
	_flash.visible = true
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash, "color:a", alpha, dur * 0.25)
	_flash_tween.tween_property(_flash, "color:a", 0.0, dur * 0.75)
	_flash_tween.tween_callback(func() -> void:
		if is_instance_valid(_flash):
			_flash.visible = false)

func _screen_shake() -> Node:
	var cs := get_tree().current_scene
	return cs.get_node_or_null("ScreenShake") if cs != null else null
