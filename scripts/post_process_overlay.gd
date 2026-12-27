extends CanvasLayer

## The graphics tier (0 Low .. 3 Ultra) picks the layers: Low keeps the vignette alone, Medium adds the grain, High the
## chromatic aberration, Ultra the sprint motion blur. A layer with nothing to show is hidden: a screen-texture shader
## copies the whole frame every frame, even at amount 0, and a phone pays for that.
const _RAIN_LENS := preload("res://scripts/effects/rain_lens.gd")
const _FLARE := preload("res://scripts/effects/muzzle_flare.gd")
const TIER_GRAIN: int = 1
const TIER_CHROMA: int = 2
const TIER_BLUR: int = 3
const VISIBILITY_IDLE: float = 0.01  # below this the detection edge cannot be seen
const CHROMA_PULSE_PX: float = 2.0  # the aberration a hit starts from, in 1080p pixels
const CHROMA_PULSE_SEC: float = 0.25
const BLUR_MAX: float = 0.35
const BLUR_RATE: float = 8.0  # per second: how fast the blur follows the sprint
const BLUR_IDLE: float = 0.005  # below this the blur cannot be seen
const PLAYER_RUN: int = 2  # mirrors player_3d.gd: enum State { IDLE, WALK, RUN, STEALTH, CROUCH }

var _grain: ColorRect = null
var _grade: ColorRect = null
var _vignette: ColorRect = null
var _chroma: ColorRect = null
var _visibility_overlay: ColorRect = null
var _visibility_detected: bool = false
var _visibility_timer: float = 0.0
var _tier: int = 2
var _still: bool = false
var _chroma_base: float = 0.0
var _chroma_pulse: float = 0.0
var _pulse_tween: Tween = null
var _blur: ColorRect = null
var _blur_copy: BackBufferCopy = null
var _blur_strength: float = 0.0
var _grade_copy: BackBufferCopy = null
var _player: Node = null
## The torch dims from the middle of the picture to black. A spot in this renderer always ends in a visible circle, and it takes no
## projector picture, so the last of the falloff is laid over the frame here, at every tier, in the one pass that is always drawn.
const TORCH_RATE: float = 14.0  # per second: how fast it follows the switch and the focus
var _unpowered: bool = false
var _torch_dim: float = 0.0
var _torch_rim: float = 0.0
var _torch_shot: float = 0.0  # a shot lights the street round the beam too, so the falloff steps back while it burns
var _torch_look: Vector2 = Vector2.ZERO  # how high the middle of the picture looks, and how much higher its top edge does

func _ready() -> void:
	# Screen-texture effects must sample the world before any interface canvas.
	layer = -1
	add_to_group(&"torch_edge")
	# Blur and chroma sample SCREEN_TEXTURE, so they must draw before the
	# grain/vignette overlays (plain color layers, no screen sampling) or they
	# would pick up their tint on the offset taps.
	_build_blur()
	add_child(_RAIN_LENS.new())
	_build_chroma()
	_build_craft_grade()
	_build_grain()
	_build_vignette()
	_build_visibility_overlay()
	visible = true
	call_deferred("_warm_shaders")
	_tier = int(SettingsManager.get_setting("graphics_tier", 2))
	_sync_comfort()
	_apply_tier()
	EventBus.settings_changed.connect(_on_settings_changed)
	EventBus.player_detected.connect(_on_player_detected)
	EventBus.player_damaged.connect(_on_player_damaged)
	EventBus.game_state_changed.connect(_on_game_state)

func _exit_tree() -> void:
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	if not is_instance_valid(EventBus):
		return
	if EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)
	if EventBus.player_detected.is_connected(_on_player_detected):
		EventBus.player_detected.disconnect(_on_player_detected)
	if EventBus.player_damaged.is_connected(_on_player_damaged):
		EventBus.player_damaged.disconnect(_on_player_damaged)
	if EventBus.game_state_changed.is_connected(_on_game_state):
		EventBus.game_state_changed.disconnect(_on_game_state)

## The first draw of a screen shader compiles it, which shows as a hitch at the first sprint, hit or shower. Each is drawn for two frames at the start, at
## strength 0 (an identity: the frame is copied as it is), and put back as it was.
func _warm_shaders() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var layers: Array[CanvasItem] = [_blur, _chroma, _grade, get_node_or_null("RainLens") as CanvasItem]
	var was: Array[bool] = []
	for effect: CanvasItem in layers:
		var live := is_instance_valid(effect) and effect.is_inside_tree() and not effect.is_queued_for_deletion()
		was.append(live and effect.visible)
		if live:
			effect.visible = true
	for frame in 2:
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
			return
	for i in layers.size():
		if is_instance_valid(layers[i]) and layers[i].is_inside_tree() and not layers[i].is_queued_for_deletion():
			layers[i].visible = was[i]

## A paused tree stops _process, which would leave a half-faded blur over the menu: any state but PLAYING clears it now.
func _on_game_state(state: int) -> void:
	if state != GameManager.GameState.PLAYING:
		_blur_strength = 0.0
		_blur.visible = false

func _on_settings_changed(key: String, value: Variant) -> void:
	if key == "graphics_tier":
		_tier = int(value)
		_apply_tier()
	elif key in ["reduce_ui_motion", "reduce_camera_motion", "reduce_flash", "reduce_time_fx", "high_contrast"]:
		_sync_comfort()

func _sync_comfort() -> void:
	_still = bool(SettingsManager.get_setting("reduce_flash", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false)) or bool(SettingsManager.get_setting("reduce_ui_motion", false))
	# The existing Medium+ grade separates cool shadows from sodium highlights.
	(_grade.material as ShaderMaterial).set_shader_parameter(&"grade_strength", 0.20 if _still else 0.34)
	(_grain.material as ShaderMaterial).set_shader_parameter(&"speed", 0.0 if _still else 0.8)
	# High contrast keeps the informational health/noise edge, not optical falloff.
	(_vignette.material as ShaderMaterial).set_shader_parameter(&"optical_mix", 0.0 if bool(SettingsManager.get_setting("high_contrast", false)) else 1.0)
	(_vignette.material as ShaderMaterial).set_shader_parameter(&"noise_ember", 0.0 if _still else 1.0)
	if _still:
		if _pulse_tween != null and _pulse_tween.is_valid():
			_pulse_tween.kill()
		_set_chroma_pulse(0.0)
	if _still or bool(SettingsManager.get_setting("reduce_time_fx", false)):
		_blur_strength = 0.0
		_blur.visible = false

## A hit smears the colour channels for a quarter of a second. It is a flash, so Reduce Flash turns it off. A tween that
## runs through the pause: a paused tree would freeze a half-decayed pulse on screen for as long as the menu stays open.
func _on_player_damaged(_amount: float) -> void:
	if _tier < TIER_CHROMA or _still:
		return
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	_pulse_tween = create_tween()
	_pulse_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_pulse_tween.tween_method(_set_chroma_pulse, CHROMA_PULSE_PX, 0.0, CHROMA_PULSE_SEC)

func _set_chroma_pulse(px: float) -> void:
	_chroma_pulse = px
	_sync_chroma()

func _apply_tier() -> void:
	# The tier table owns the layers: the vignette at every tier, the grain from Medium
	# up, the aberration from High, the sprint blur at Ultra. The grade shader no longer
	# repeats the vignette or the grain, so each pass runs once.
	_grain.visible = _tier >= TIER_GRAIN
	_vignette.visible = _vignette.color.a > 0.001 or _torch_dim > 0.0
	_grade.visible = _tier >= 1
	# V8: the canvas shader reads hint_screen_texture directly; the explicit
	# backbuffer copy was a redundant full-screen pass (one draw call).
	_grade_copy.visible = false
	_sync_chroma()
	if _tier < TIER_BLUR:
		_blur_strength = 0.0
		_blur.visible = false

func _build_blur() -> void:
	_blur = ColorRect.new()
	_blur.name = "MotionBlurOverlay"
	_blur.visible = false
	_blur.color = Color(0.047, 0.062, 0.086, 0.0)
	_blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blur.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_blur)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/motion_blur.gdshader") as Shader
	_blur.material = mat
	# The canvas takes one screen copy per layer: without this node the chroma pass after the blur would read the unblurred copy and paint
	# it over the streaks. The node takes a fresh copy at its place in the draw order while the blur is on screen, and none otherwise.
	_blur_copy = BackBufferCopy.new()
	_blur_copy.name = "MotionBlurCopy"
	_blur_copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	_blur_copy.visible = false
	add_child(_blur_copy)
	_blur.visibility_changed.connect(func() -> void: _blur_copy.visible = _blur.visible)

## The blur follows the sprint by an exponential approach, so the same ramp plays at any frame rate.
func _process_blur(delta: float) -> void:
	var target: float = BLUR_MAX if _wants_blur() else 0.0
	if target == 0.0 and _blur_strength == 0.0:
		return
	_blur_strength = lerpf(_blur_strength, target, 1.0 - exp(-BLUR_RATE * delta))
	if target == 0.0 and _blur_strength < BLUR_IDLE:
		_blur_strength = 0.0
	_blur.visible = _blur_strength > 0.0
	(_blur.material as ShaderMaterial).set_shader_parameter("strength", _blur_strength)

## Where the beam ends on the screen, in picture heights from the middle, and how much of the falloff is due now.
## A light that starts calls it through the group "torch_edge": with 0 for a shot, which fades by itself, with INF for a fire, which opens the edge at once.
func _process_torch(delta: float) -> void:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player")
	var beam := _player.get("flashlight") as SpotLight3D if _player != null else null
	var camera := get_viewport().get_camera_3d()
	var due := 0.0
	var rim := _torch_rim
	var look := _torch_look
	if _unpowered and beam != null and camera != null and beam.is_visible_in_tree() and bool(_player.get("flashlight_enabled")):
		due = 1.0 - _open_fire(camera.global_position)
		rim = torch_rim(beam.spot_angle, camera.fov)
		look = Vector2(-camera.global_basis.z.y, camera.global_basis.y.y * tan(deg_to_rad(camera.fov * 0.5)))
	var step := 1.0 - exp(-TORCH_RATE * delta)
	due = move_toward(lerpf(_torch_dim, due, step), due, 0.002)
	rim = move_toward(lerpf(_torch_rim, rim, step), rim, 0.0005) if _torch_rim > 0.0 else rim
	var shot := clampf(_FLARE.street_glow, 0.0, 1.0)
	if due == _torch_dim and rim == _torch_rim and shot == _torch_shot and look.is_equal_approx(_torch_look):
		return
	_torch_shot = shot
	_torch_look = look
	_torch_dim = due
	_torch_rim = rim
	for pass_rect: ColorRect in [_vignette, _grade]:
		var mat := pass_rect.material as ShaderMaterial
		mat.set_shader_parameter(&"torch_dim", due * (1.0 - shot))
		mat.set_shader_parameter(&"torch_rim", rim)
		mat.set_shader_parameter(&"torch_look", look)
	_vignette.visible = _vignette.color.a > 0.001 or due > 0.0

## A molotov or a makeshift lamp close by lights the street round the beam as a street lamp does: 1 beside it, 0 from 14 m.
func _open_fire(eye: Vector3) -> float:
	var most := 0.0
	for fire: Node in get_tree().get_nodes_in_group(&"open_fire"):
		var lamp := fire as Light3D
		if lamp != null and lamp.light_energy > 0.02:
			most = maxf(most, 1.0 - smoothstep(7.0, 14.0, eye.distance_to(lamp.global_position)))
	return most

static func torch_rim(half_angle_deg: float, fov_deg: float) -> float:
	return 0.5 * tan(deg_to_rad(minf(half_angle_deg, 80.0))) / tan(deg_to_rad(fov_deg * 0.5))

func _wants_blur() -> bool:
	if _still or _tier < TIER_BLUR or UIManager.is_hud_blocked() or bool(SettingsManager.get_setting("reduce_time_fx", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false)):
		return false
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player")
	return _player != null and int(_player.get("current_state")) == PLAYER_RUN

func _build_visibility_overlay() -> void:
	_visibility_overlay = ColorRect.new()
	_visibility_overlay.name = "VisibilityOverlay"
	_visibility_overlay.visible = false
	_visibility_overlay.color = Color(0.706, 0.271, 0.184, 0.0)
	_visibility_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_visibility_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_visibility_overlay)
	var mat := ShaderMaterial.new()
	mat.shader = _visibility_shader()
	mat.set_shader_parameter("intensity", 0.0)
	_visibility_overlay.material = mat

## Wave 2: the old inline shader painted a solid ember RECTANGLE at the
## viewport border (the cheap-looking frame in the combat and boss stills).
## The shipped radial shader has zero alpha on every straight edge and only
## blooms at the corners, driven by the same detection pulse as before.
func _visibility_shader() -> Shader:
	return load("res://shaders/damage_tension_vignette.gdshader") as Shader

func _on_player_detected(_monster_id: StringName) -> void:
	_visibility_detected = true
	_visibility_timer = 3.0

func _process(delta: float) -> void:
	_process_blur(delta)
	_process_torch(delta)
	if _visibility_detected:
		_visibility_timer -= delta
		if _visibility_timer <= 0.0:
			_visibility_detected = false
	var target_pulse := 1.0 if _visibility_detected else 0.0
	var current_pulse: float = _visibility_overlay.color.a
	var new_pulse: float = lerpf(current_pulse, target_pulse, clampf(delta * 4.0, 0.0, 1.0))
	_visibility_overlay.color.a = new_pulse
	_visibility_overlay.visible = new_pulse > VISIBILITY_IDLE
	var mat := _visibility_overlay.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("intensity", new_pulse)

## Радиальная хроматическая аберрация (assets/textures/postfx/README.md
## "Chroma" layer). amount_px_1080p=0 -> identity (R=G=B, no sampling
## offset), so districts with no preset entry render unchanged.
func _build_chroma() -> void:
	_chroma = ColorRect.new()
	_chroma.name = "ChromaOverlay"
	_chroma.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chroma.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_chroma)
	var mat := ShaderMaterial.new()
	mat.shader = _chroma_shader()
	mat.set_shader_parameter("amount_px_1080p", 0.0)
	mat.set_shader_parameter("viewport_height", 1080.0)
	_chroma.material = mat

func _chroma_shader() -> Shader:
	var s := Shader.new()
	s.code = "shader_type canvas_item;\n" \
		+ "uniform sampler2D screen_texture : hint_screen_texture, filter_linear;\n" \
		+ "uniform float amount_px_1080p : hint_range(0.0, 3.0) = 0.0;\n" \
		+ "uniform float viewport_height : hint_range(1.0, 8192.0) = 1080.0;\n" \
		+ "void fragment(){\n" \
		+ "  vec2 centered = UV - 0.5;\n" \
		+ "  float px = amount_px_1080p * (viewport_height / 1080.0);\n" \
		+ "  vec2 offset = centered * (px / max(viewport_height, 1.0));\n" \
		+ "  float r = textureLod(screen_texture, SCREEN_UV + offset, 0.0).r;\n" \
		+ "  float g = textureLod(screen_texture, SCREEN_UV, 0.0).g;\n" \
		+ "  float b = textureLod(screen_texture, SCREEN_UV - offset, 0.0).b;\n" \
		+ "  COLOR = vec4(r, g, b, 1.0);\n" \
		+ "}"
	return s

func set_chroma_amount(px_1080p: float) -> void:
	_chroma_base = clampf(px_1080p, 0.0, 3.0)
	_sync_chroma()

## The shader gets an amount from the High tier up only, and the layer is drawn only while there is something to separate.
func _sync_chroma() -> void:
	if _chroma == null:
		return
	var mat := _chroma.material as ShaderMaterial
	var px: float = maxf(_chroma_base, _chroma_pulse) if _tier >= TIER_CHROMA else 0.0
	var vp := get_viewport()
	var h: float = float(vp.get_visible_rect().size.y) if vp else 1080.0
	_chroma.visible = px > 0.0
	mat.set_shader_parameter("amount_px_1080p", px)
	mat.set_shader_parameter("viewport_height", h)

func _build_grain() -> void:
	_grain = ColorRect.new()
	_grain.name = "GrainOverlay"
	_grain.color = Color(1.0, 1.0, 1.0, 1.0)
	_grain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_grain)
	var mat := ShaderMaterial.new()
	mat.shader = _grain_shader()
	_grain.material = mat

func set_shadow_toe(unpowered: bool) -> void:
	_unpowered = unpowered
	if _vignette != null:
		(_vignette.material as ShaderMaterial).set_shader_parameter(&"rim_gain", 1.0 if unpowered else 0.90)

func set_district_lut(palette: Texture2D) -> void:
	if _grade == null:
		return
	var material := _grade.material as ShaderMaterial
	material.set_shader_parameter("district_lut", palette)
	material.set_shader_parameter("lut_strength", 0.24 if palette != null else 0.0)

func _build_craft_grade() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 5
	add_child(canvas)
	_grade_copy = BackBufferCopy.new()
	_grade_copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	canvas.add_child(_grade_copy)
	_grade = ColorRect.new()
	_grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(_grade)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/overhaul/film_style3_grade.gdshader")
	material.set_shader_parameter("vignette_strength", 0.0)
	# The GrainOverlay owns the grain now (tier-gated); a second pass here grained the
	# screen twice and could not be turned off at Low.
	material.set_shader_parameter("grain_amount", 0.0)
	_grade.material = material

## Плёночное зерно по GDD §11.4 (8–12% непрозрачности). Раньше здесь были
## статичные строки развёртки (mod по Y) — это скан-лайны из CRT-эффекта,
## а не зерно: картинка выглядела как старый телевизор и не шевелилась.
## The hash takes a pixel cell plus a time shift of a few thousand at most. The old one multiplied
## (UV + TIME * 0.24) * 110 by 234.34 and 435.345, a number float32 cannot tell apart after
## about 20 minutes of uptime, and the grain faded to a constant.
func _grain_shader() -> Shader:
	var s := Shader.new()
	s.code = "shader_type canvas_item;\n" \
		+ "uniform float intensity : hint_range(0.0, 0.2) = 0.03;\n" \
		+ "uniform float speed : hint_range(0.0, 3.0) = 0.8;\n" \
		+ "float hash(vec2 p){ vec3 p3 = fract(p.xyx * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }\n" \
		+ "void fragment(){\n" \
		+ "  float g = hash(floor(FRAGCOORD.xy) + TIME * speed * vec2(61.7, 37.3));\n" \
		+ "  COLOR = vec4(0.0, 0.0, 0.0, g * intensity);\n" \
		+ "}"
	return s

func _build_vignette() -> void:
	_vignette = ColorRect.new()
	_vignette.name = "VignetteOverlay"
	_vignette.color = Color(0.0, 0.0, 0.0, 0.08)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_vignette)
	var mat := ShaderMaterial.new()
	mat.shader = _vignette_shader()
	_vignette.material = mat

## Roll off the outer field gradually and leave the beam centre untouched.
## The HUD owns the noise tint and low-health beat independently.
func _vignette_shader() -> Shader:
	var s := Shader.new()
	s.code = "shader_type canvas_item;\n" \
		+ "uniform float rim_gain = 1.0;\n" \
		+ "uniform float optical_mix = 1.0;\nuniform float noise_ember = 1.0;\n" \
		+ "#include \"res://assets/shaders/torch_falloff.gdshaderinc\"\n" \
		+ "void fragment() {\n" \
		+ "    float radius = length((UV - 0.5) * vec2(1.25, 1.0));\n" \
		+ "    float optical = smoothstep(0.34, 0.85, radius) * rim_gain * optical_mix;\n" \
		+ "    float noise = noise_ember * smoothstep(0.03, 0.38, COLOR.r);\n" \
		+ "    float health = smoothstep(0.20, 0.60, COLOR.a);\n" \
		+ "    float cue = smoothstep(0.40, 0.85, radius);\n" \
		+ "    COLOR.rgb *= noise;\n" \
		+ "    COLOR.a = max(COLOR.a * mix(optical, cue, max(health, noise)), noise * cue * 0.30);\n" \
		+ "    // Not over the sky: the moon and the stars keep their light. The grade fades the walls up there by their colour.\n" \
		+ "    float torch = optical_mix * torch_loss(UV, SCREEN_PIXEL_SIZE) * (1.0 - torch_sky(UV));\n" \
		+ "    float all = COLOR.a + torch * (1.0 - COLOR.a);\n" \
		+ "    COLOR.rgb *= COLOR.a / max(all, 0.0001);\n" \
		+ "    COLOR.a = all;\n" \
		+ "}\n"
	return s

func set_grain_intensity(v: float) -> void:
	if _grain and _grain.material is ShaderMaterial:
		_grain.material.set_shader_parameter("intensity", clampf(v, 0.0, 0.15))

func set_vignette_strength(v: float) -> void:
	if _vignette:
		_vignette.color.a = clampf(v, 0.0, 0.7)
		# A fully transparent ColorRect still costs a draw call every frame.
		# The unslop pass zeroes the vignette (it was the flat gray frame), so
		# the overlay must actually leave the pipeline when it is off.
		_vignette.visible = _vignette.color.a > 0.001 or _torch_dim > 0.0
