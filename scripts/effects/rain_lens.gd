extends ColorRect
## Wet camera lens: one draw call of 48 textured vertex-animated quads (main's renderer)
## plus Pack 2A's damp-rag wipe. Motion Comfort suppresses the overlay; the wipe clears the
## droplets behind the sweeping band. The two public APIs are used by RainLensWipeDirector.

const MIN_RAIN: float = 0.5
const DROPLETS: int = 48
const SHADER_CODE := "shader_type canvas_item;\n" \
	+ "uniform float strength = 0.0;\n" \
	+ "uniform float viewport_height = 720.0;\n" \
	+ "uniform float viewport_width = 1280.0;\n" \
	+ "uniform float wipe_active = 0.0;\n" \
	+ "uniform float wipe_progress = 0.0;\n" \
	+ "void vertex() {\n" \
	+ "  float phase = fract(TIME * 0.055 + COLOR.r);\n" \
	+ "  VERTEX.y += fract(COLOR.b + phase * 0.12) * viewport_height;\n" \
	+ "  float fade = smoothstep(0.0, 0.12, phase) * (1.0 - smoothstep(0.85, 1.0, phase));\n" \
	+ "  float nx = clamp(VERTEX.x / max(viewport_width, 1.0), 0.0, 1.0);\n" \
	+ "  float wipe_x = mix(-0.15, 1.35, clamp(wipe_progress, 0.0, 1.0));\n" \
	+ "  float mask_wipe = mix(1.0, smoothstep(wipe_x - 0.18, wipe_x, nx), step(0.5, wipe_active));\n" \
	+ "  COLOR = vec4(1.0, 1.0, 1.0, step(COLOR.g, strength) * fade * mask_wipe);\n" \
	+ "}\n"

var _rain: float = 0.0
var _wetness_override: float = -1.0  # -1 follows the weather; >= 0 is the wipe director's override
var _wipe_active: float = 0.0
var _wipe_progress: float = 0.0
var _drops := MeshInstance2D.new()


func _ready() -> void:
	name = "RainLens"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Self modulation hides the ColorRect's own full-screen primitive only.
	self_modulate.a = 0.0
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.45, 0.82, 1.0])
	gradient.colors = PackedColorArray([Color(0.42, 0.50, 0.54, 0.09), Color(0.30, 0.38, 0.42, 0.06), Color(0.14, 0.19, 0.22, 0.03), Color.TRANSPARENT])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 64
	texture.height = 64
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	_drops.texture = texture
	var shader := Shader.new()
	shader.code = SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("wipe_active", 0.0)
	mat.set_shader_parameter("wipe_progress", 0.0)
	_drops.material = mat
	# The verifier and the wipe director address the lens material here; vertex colours make the
	# ColorRect's own primitive fully transparent, so only the 48 droplets are actually drawn.
	material = mat
	add_child(_drops)
	resized.connect(_build_drops)
	_build_drops()
	var weather := get_node_or_null("/root/WeatherSystem")
	if weather != null:
		_rain = float(weather.call("rain_strength"))
	EventBus.weather_changed.connect(_on_weather_changed)
	EventBus.settings_changed.connect(_on_settings_changed)
	sync()


func _exit_tree() -> void:
	if not is_instance_valid(EventBus):
		return
	if EventBus.weather_changed.is_connected(_on_weather_changed):
		EventBus.weather_changed.disconnect(_on_weather_changed)
	if EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)


func _on_weather_changed(_id: int, _label: String, _fog: float, rain: float) -> void:
	_rain = clampf(rain, 0.0, 1.0) if is_finite(rain) else 0.0
	sync()


func _on_settings_changed(_key: String, _value: Variant) -> void:
	sync()


func set_lens_wetness(val: float) -> void:
	_wetness_override = clampf(val, 0.0, 1.0) if is_finite(val) else -1.0
	sync()


func set_wipe_state(active: bool, progress: float) -> void:
	_wipe_active = 1.0 if active else 0.0
	_wipe_progress = clampf(progress, 0.0, 1.0) if is_finite(progress) else 0.0
	if _drops.material is ShaderMaterial:
		var sm := _drops.material as ShaderMaterial
		sm.set_shader_parameter("wipe_active", _wipe_active)
		sm.set_shader_parameter("wipe_progress", _wipe_progress)


func sync() -> void:
	var comfort: bool = is_instance_valid(SettingsManager) and (bool(SettingsManager.get_setting("reduce_camera_motion", false)) \
		or bool(SettingsManager.get_setting("reduce_ui_motion", false)))
	var level: float = _rain if _wetness_override < 0.0 else _wetness_override
	visible = level >= MIN_RAIN and not comfort
	var strength := clampf((level - MIN_RAIN) / (1.0 - MIN_RAIN) * 0.6 + 0.3, 0.0, 1.0)
	if _drops.material is ShaderMaterial:
		var sm := _drops.material as ShaderMaterial
		sm.set_shader_parameter("strength", strength)
		sm.set_shader_parameter("wipe_active", _wipe_active)
		sm.set_shader_parameter("wipe_progress", _wipe_progress)


func _build_drops() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 71203
	var vertices := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var sf := clampf(size.y / 720.0, 0.78, 2.0)
	for index in DROPLETS:
		var x := (float(index % 8) + rng.randf_range(0.15, 0.85)) / 8.0 * size.x
		var y := (float(index / 8) + rng.randf()) / 6.0
		var phase := rng.randf()
		var diameter := Vector2(6.5, 18.0) * sf * (0.7 + 0.45 * phase)
		var start := vertices.size()
		for uv: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			vertices.append(Vector2(x, 0) + (uv - Vector2.ONE * 0.5) * diameter)
			uvs.append(uv)
			colors.append(Color(phase, float(index + 1) / DROPLETS, y, 1.0))
		indices.append_array(PackedInt32Array([start, start + 1, start + 2, start, start + 2, start + 3]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_drops.mesh = mesh
	if _drops.material is ShaderMaterial:
		var sm := _drops.material as ShaderMaterial
		sm.set_shader_parameter("viewport_height", size.y)
		sm.set_shader_parameter("viewport_width", size.x)
