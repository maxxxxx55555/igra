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
	"first_light": {"trauma": 0.16, "flash": Color("#e0b777"), "flash_a": 0.10, "flash_t": 0.38, "slowmo": 1.0, "fov": 0.0},
	"cascade":     {"trauma": 0.26, "flash": Color("#e5c796"), "flash_a": 0.12, "flash_t": 0.59, "slowmo": 0.5, "fov": 3.0},
	"ending":      {"trauma": 0.36, "flash": Color("#c7a26e"), "flash_a": 0.17, "flash_t": 0.84, "slowmo": 0.4, "fov": 3.0},
	# docs/GAMEFEEL_SPEC.md - explosions: shake only, no flash/slowmo (flash_a=0
	# means this never draws). Token itself kept off pure white anyway
	# (GDD.md:280 V02 bans #fff) using the same warm palette as the others.
	"explosion":   {"trauma": 0.35, "flash": Color(1.00, 0.82, 0.45), "flash_a": 0.0, "flash_t": 0.1, "slowmo": 1.0, "fov": 0.0},
}

# Ordered by salience; a spread shot can claim only its strongest contact.
enum Impact { NONE, STAGGER, HEAD, KILL }
const IMPACT_MS := [0.0, 22.0, 34.0, 48.0]
const IMPACT_WEIGHT := [0.0, 0.14, 0.21, 0.28]
var _core: Area3D
var _next_impact_ms := 0
var _first_light_done: bool = false
var _cascade_done := false
var _repair_feedback_high := false
var _trailer_hud_hidden := false
var _flash_layer: CanvasLayer = null
var _flash: ColorRect = null
var _hitstop_active := false
var _time_tween: Tween
var _time_scale_before := 1.0
var _time_scale_owned := 1.0
var _camera: Camera3D
var _base_fov: float
var _fov_tween: Tween
var _flash_tween: Tween
var _scene: Node
var _subscriptions: Dictionary[Signal, Callable] = {}
var _bursts: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	_listen(GameplayDirector.core_registered, _on_core_registered)
	_listen(GameplayDirector.repair_changed, _on_repair_changed)
	_listen(GameplayDirector.repair_spark, _directional_impulse.bind(0.12))
	_listen(GameplayDirector.camera_impulse_requested, _on_architect_impact)
	_listen(GameplayDirector.hit_stop_requested, _on_core_hit)
	_listen(InputService.dodge_requested, _on_dodge)
	_listen(EventBus.player_damage_direction, _on_damage_source)
	_listen(EventBus.streetlight_activated, _on_streetlight)
	_listen(EventBus.district_restored, _on_district_restored)
	_listen(EventBus.district_entered, _on_fx_district_entered)
	_listen(EventBus.boss_phase_changed, _on_boss_phase_feedback)
	_listen(EventBus.game_won, wow.bind("ending"))
	_listen(EventBus.game_started, _start_run)
	_listen(EventBus.secret_found, burst.bind(SPARKLE).unbind(1))
	_listen(EventBus.quest_completed, burst.bind(CONFETTI).unbind(1))
	_listen(EventBus.player_died, _cancel_effects)
	_listen(EventBus.game_over, _cancel_effects)
	_listen(EventBus.game_state_changed, _cancel_effects.unbind(1))
	_listen(EventBus.settings_changed, _on_setting)
	_wire_late.call_deferred()

func _listen(source: Signal, callback: Callable) -> void:
	source.connect(callback)
	_subscriptions[source] = callback

func _start_run() -> void:
	_cancel_effects()
	_first_light_done = false
	_cascade_done = false
	_repair_feedback_high = false


func _on_fx_district_entered(_id: StringName) -> void:
	if not is_instance_valid(_core) or not _core.is_inside_tree() or _core.is_queued_for_deletion():
		_core = null
	_repair_feedback_high = false
	_cancel_effects()


func _wire_late() -> void:
	if not is_inside_tree():
		return
	var daily := get_node_or_null("/root/DailyChallengeManager")
	if daily != null:
		_listen(daily.completed, burst.bind(CONFETTI).unbind(1))

func _on_setting(key: String, value: Variant) -> void:
	if key == "trailer_mode" and not value:
		_cancel_effects()
	elif key == "reduce_time_fx" and value:
		_restore_time_effect(true)
	elif key in ["reduce_camera_motion", "reduce_ui_motion"] and value:
		_reset_camera()
	elif key == "reduce_flash" and value:
		_clear_flash()

func _watch_scene() -> void:
	var current := get_tree().current_scene
	if current != _scene and is_instance_valid(_scene) and _scene.tree_exiting.is_connected(_cancel_effects):
		_scene.tree_exiting.disconnect(_cancel_effects)
		_scene = null
	if current != null and current != _scene:
		_scene = current
		_scene.tree_exiting.connect(_cancel_effects, CONNECT_ONE_SHOT)
	set_process(true)

func _notification(what: int) -> void:
	if what in [NOTIFICATION_PAUSED, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_cancel_effects()

func _process(_delta: float) -> void:
	if not _can_dip() or get_tree().current_scene != _scene:
		_cancel_effects()
	elif _time_tween != null and _setting("reduce_time_fx", false):
		_restore_time_effect(true)
	elif _time_tween == null and _fov_tween == null and _flash_tween == null:
		_release_trailer_hud()
		set_process(false)

func _cancel_effects() -> void:
	_next_impact_ms = 0
	_restore_time_effect(true)
	_reset_camera()
	_clear_flash()
	_release_trailer_hud()
	for fx in _bursts.values():
		if is_instance_valid(fx):
			fx.hide()
			fx.emitting = false
	set_process(false)
	if is_instance_valid(_scene) and _scene.tree_exiting.is_connected(_cancel_effects):
		_scene.tree_exiting.disconnect(_cancel_effects)
	_scene = null

func _release_trailer_hud() -> void:
	if not _trailer_hud_hidden:
		return
	_trailer_hud_hidden = false
	if GameManager.is_playing() and not Routes.is_changing() and not UIManager.is_hud_blocked():
		EventBus.hud_visibility_changed.emit(true)


func _reset_camera() -> void:
	if _fov_tween != null:
		_fov_tween.kill()
		_fov_tween = null
	if is_instance_valid(_camera):
		_camera.fov = _base_fov
	_camera = null

func _clear_flash() -> void:
	if _flash_tween != null:
		_flash_tween.kill()
		_flash_tween = null
	if is_instance_valid(_flash):
		_flash.hide()

## Plays `scene` in front of the player: the first time it is made, after that it is played again.
func burst(scene: PackedScene) -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if not is_instance_valid(player) or not player.is_inside_tree() or player.is_queued_for_deletion() or not GameManager.is_playing():
		return
	if int(SettingsManager.get_setting("effects", 2)) < 1 or _setting("reduce_flash", false) or _setting("reduce_camera_motion", false):
		return
	var camera := get_viewport().get_camera_3d()
	var ahead: Vector3 = -camera.global_transform.basis.z if camera != null else -player.global_transform.basis.z
	var at: Vector3 = player.global_position + Vector3.UP * BURST_HEIGHT_M + ahead * BURST_AHEAD_M
	var cached: Variant = _bursts.get(scene)  # the cast of a freed burst is an error: ask first
	var fx: VFXBurst = cached as VFXBurst if is_instance_valid(cached) else null
	if fx != null:
		fx.global_position = at
		fx.show()
		fx.replay()
		return
	fx = scene.instantiate() as VFXBurst
	fx.pooled = true
	fx.position = at
	get_tree().root.add_child(fx)
	_bursts[scene] = fx

func _directional_impulse(point: Vector3, weight: float) -> void:
	if not GameManager.is_playing() or not _can_dip():
		return
	var shake := _screen_shake()
	if shake != null and shake.has_method("impact_from"):
		shake.impact_from(point, weight)

func _on_core_registered(core: Area3D) -> void:
	_core = core

func _on_repair_changed(progress: float, _pending: bool) -> void:
	var complete: bool = is_finite(progress) and progress >= 1.0
	if complete and not _repair_feedback_high:
		_relay_pulse()
	_repair_feedback_high = complete

func _on_architect_impact(strength: float) -> void:
	if is_instance_valid(_core) and _core.is_inside_tree():
		_directional_impulse(_core.global_position, clampf(strength * 0.5, 0.0, 0.3))

func _on_boss_phase_feedback(phase: int) -> void:
	if phase not in [2, 3] or not GameManager.is_playing() or not _can_dip():
		return
	var boss := get_tree().get_first_node_in_group(&"boss") as Node3D
	if not is_instance_valid(boss) or not boss.is_inside_tree() or boss.is_queued_for_deletion():
		return
	hit_stop(35.0 if phase == 2 else 48.0, 0.5)
	_directional_impulse(boss.global_position, 0.18 if phase == 2 else 0.24)
	_soft_accent(Color("#aa7651"), 0.055, 0.34)


func _on_core_hit(seconds: float) -> void:
	if GameManager.is_playing():
		hit_stop(seconds * 1000.0, 0.38)

func _on_damage_source(amount: float, point: Vector3) -> void:
	if amount <= 0.0 or not GameManager.is_playing():
		return
	# ScreenShake already supplies the directional kick for incoming hits.
	var boss := get_tree().get_first_node_in_group("boss") as Node3D
	if is_instance_valid(boss) and boss.global_position.is_equal_approx(point):
		hit_stop(38.0, 0.48)

func _on_dodge(_dir: Vector2) -> void:
	var player := GameManager.player as Node3D
	if not is_instance_valid(player) or not GameManager.is_playing():
		return
	# InputService dispatches before the player validates stamina and stun.
	if "_dodge_cooldown" in player and float(player.get("_dodge_cooldown")) <= 0.0:
		_confirm_dodge.call_deferred(player)

func _confirm_dodge(player: Node3D) -> void:
	if not is_instance_valid(player) or player != GameManager.player or not _can_dip():
		return
	if float(player.get("_dash_timer")) <= 0.0 or not GameManager.is_playing():
		return
	var direction: Vector3 = player.get("_dash_dir")
	_directional_impulse(player.global_position + direction * 3.0, 0.10)
	_soft_accent(Color("#9ea8a6"), 0.028, 0.20)

func _on_streetlight(_id: Variant) -> void:
	if _first_light_done or not GameManager.is_playing() or not _can_dip():
		return
	_first_light_done = true
	if not GameManager.restored_run:
		if not _trailer_on():
			hit_stop(32.0, 0.62)
		wow("first_light")

func _on_district_restored(_id: Variant, _stage: Variant) -> void:
	if not GameManager.is_playing() or not _can_dip():
		return
	var pg := get_node_or_null("/root/PowerGrid")
	if pg != null and pg.has_method("all_restored") and pg.all_restored():
		if not _cascade_done:
			_cascade_done = true
			wow("cascade")
	else:
		_relay_pulse()

func _relay_pulse() -> void:
	if GameManager.is_playing() and _can_dip():
		var preset: Dictionary = _PRESETS["first_light"]
		_soft_accent(preset["flash"], 0.075, 0.39)
		var shake := _screen_shake()
		if shake != null and shake.has_method("add_trauma"):
			shake.add_trauma(0.11)


func _soft_accent(color: Color, alpha: float, duration: float) -> void:
	if _flash_tween == null and not _setting("reduce_flash", false):
		_flash_screen(color, alpha, duration)


func wow(kind: String) -> void:
	var p: Dictionary = _PRESETS.get(kind, {})
	if p.is_empty():
		return
	var ss := _screen_shake()
	if ss != null and ss.has_method("add_trauma") and not _setting("reduce_camera_motion", false):
		ss.add_trauma(float(p["trauma"]))
	if float(p["flash_a"]) > 0.0 and not _setting("reduce_flash", false):
		_flash_screen(p["flash"], float(p["flash_a"]), float(p["flash_t"]))
	if _trailer_on():
		if not _setting("reduce_ui_motion", false) and GameManager.is_playing() and not UIManager.is_hud_blocked():
			_trailer_hud_hidden = true
			EventBus.hud_visibility_changed.emit(false)
			_watch_scene()
		_cinematic(p)

func _trailer_on() -> bool:
	return _setting("trailer_mode", false)

func _setting(key: String, default: bool) -> bool:
	return bool(SettingsManager.get_setting(key, default))

## Physical direction and time are independent accessibility channels.
## Only confirmed, visible contacts reach here; no tells for blind fire.
func combat_impact(kind: Impact, point: Vector3) -> void:
	if kind <= Impact.NONE or kind > Impact.KILL or not point.is_finite() or not _can_dip() or not GameManager.is_playing():
		return
	var now := Time.get_ticks_msec()
	if now < _next_impact_ms:
		return
	_next_impact_ms = now + 170
	if not _setting("reduce_time_fx", false):
		hit_stop(IMPACT_MS[kind], 0.32)
	if kind >= Impact.HEAD:
		_soft_accent(Color("#a18465"), 0.042 if kind == Impact.KILL else 0.031, 0.21)
	if not _setting("reduce_camera_motion", false) and not _setting("reduce_ui_motion", false):
		var shake := _screen_shake()
		if shake != null and shake.has_method("impact_from"):
			shake.impact_from(point, IMPACT_WEIGHT[kind])


## docs/GAMEFEEL_SPEC.md hit-stop: brief real-time Engine.time_scale dip,
## capped at 80ms on an unscaled tween. Guarded against re-entry — two boss hits in
## the same beat must not stack multiplicatively (GAMEFEEL_SPEC's own rule).
## It gives back the scale it found only if the scale is still its own dip: the end of a cinematic's slow-motion writes 1.0 meanwhile, and the old
## scale put back over it left the game at half speed (CORRECTION_LOG 246).
func hit_stop(ms: float = 80.0, scale: float = 0.25) -> void:
	if not _can_dip() or _time_tween != null or _setting("reduce_time_fx", false):
		return
	if not is_finite(ms) or not is_finite(scale) or ms <= 0.0 or scale <= 0.0 or scale >= 1.0:
		return
	_set_time_effect(Engine.time_scale * scale, minf(ms, 80.0) / 1000.0)
	_hitstop_active = true


func _can_dip() -> bool:
	return is_inside_tree() and not get_tree().paused and not GameManager.is_dead() and not GameManager.is_paused()

func _set_time_effect(scale: float, seconds: float) -> void:
	if not _can_dip() or not is_finite(scale) or scale <= 0.0 or scale >= 1.0:
		return
	_restore_time_effect()
	_watch_scene()
	_time_scale_before = minf(Engine.time_scale, 1.0)
	_time_scale_owned = scale
	Engine.time_scale = scale
	_time_tween = create_tween().set_ignore_time_scale(true)
	_time_tween.tween_interval(seconds)
	_time_tween.tween_callback(_restore_time_effect)


func _restore_time_effect(interrupted: bool = false) -> void:
	_hitstop_active = false
	if _time_tween == null:
		return
	_time_tween.kill()
	_time_tween = null
	# An interrupted run must never inherit a cinematic or impact scale.
	# On natural expiry, still respect a newer time owner.
	if interrupted or is_equal_approx(Engine.time_scale, _time_scale_owned):
		Engine.time_scale = 1.0 if interrupted else _time_scale_before


func _exit_tree() -> void:
	_cancel_effects()
	for source: Signal in _subscriptions:
		if is_instance_valid(source.get_object()) and source.is_connected(_subscriptions[source]):
			source.disconnect(_subscriptions[source])
	_subscriptions.clear()
	for fx in _bursts.values():
		if is_instance_valid(fx):
			fx.queue_free()
	_bursts.clear()


func _cinematic(p: Dictionary) -> void:
	var slow: float = float(p.get("slowmo", 1.0))
	var cam := get_viewport().get_camera_3d()
	var fov_add: float = float(p.get("fov", 0.0))
	if cam != null and fov_add > 0.0 and not _setting("reduce_camera_motion", false):
		_reset_camera()
		_watch_scene()
		_camera = cam
		_base_fov = cam.fov
		_fov_tween = cam.create_tween().set_ignore_time_scale(true)
		_fov_tween.tween_property(cam, "fov", _base_fov - fov_add, 0.25)
		_fov_tween.tween_property(cam, "fov", _base_fov, 0.9)
		_fov_tween.tween_callback(_reset_camera)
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
	_clear_flash()
	_watch_scene()
	_flash.color = Color(col, 0.0)
	_flash.visible = true
	_flash_tween = create_tween().set_ignore_time_scale(true)
	_flash_tween.tween_property(_flash, "color:a", alpha, dur * 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_flash_tween.tween_property(_flash, "color:a", 0.0, dur * 0.82).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_flash_tween.tween_callback(_clear_flash)

func _screen_shake() -> Node:
	if _setting("reduce_screen_shake", false) or _setting("reduce_flash", false) or _setting("reduce_camera_motion", false) or _setting("reduce_ui_motion", false):
		return null
	var cs := get_tree().current_scene
	return cs.get_node_or_null("ScreenShake") if cs != null else null
