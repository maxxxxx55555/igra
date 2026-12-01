extends ColorRect
## Realistic nocturnal raindrop accumulation on player camera lens + damp-rag wipe (Pack 2A Extra).
## Layered mist rim + gravity-driven droplets + warm sodium specular catchlight.
## Lightweight single-pass canvas shader (zero extra screen-copy stalls on mobile, Motion Comfort safe).

const MIN_RAIN: float = 0.20
const CELLS: float = 8.0
const SHADER_CODE := "shader_type canvas_item;\n" \
	+ "uniform float wetness : hint_range(0.0, 1.0) = 0.0;\n" \
	+ "uniform float wipe_x : hint_range(-0.2, 1.4) = -0.2;\n" \
	+ "uniform float wipe_active : hint_range(0.0, 1.0) = 0.0;\n" \
	+ "uniform float cells = 8.0;\n" \
	+ "float hash(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }\n" \
	+ "void fragment() {\n" \
	+ "\tfloat mask_wipe = mix(1.0, smoothstep(wipe_x - 0.18, wipe_x, UV.x), wipe_active);\n" \
	+ "\tfloat eff = clamp(wetness * mask_wipe, 0.0, 1.0);\n" \
	+ "\tif (eff <= 0.01) { COLOR = vec4(0.0); }\n" \
	+ "\tfloat aspect = SCREEN_PIXEL_SIZE.y / max(SCREEN_PIXEL_SIZE.x, 0.0001);\n" \
	+ "\tvec2 grid = UV * vec2(cells * aspect, cells);\n" \
	+ "\tvec2 id = floor(grid);\n" \
	+ "\tvec2 f = fract(grid) - 0.5;\n" \
	+ "\tfloat r = hash(id);\n" \
	+ "\tfloat t = fract(TIME * (0.055 + 0.065 * r) + r * 11.0);\n" \
	+ "\tvec2 c = vec2((hash(id + 3.7) - 0.5) * 0.52, mix(-0.42, 0.42, t));\n" \
	+ "\tvec2 d = (f - c) * vec2(1.0, 0.70);\n" \
	+ "\tfloat dist = length(d);\n" \
	+ "\tfloat drop = smoothstep(0.18, 0.025, dist) * step(r, eff * 0.94) * smoothstep(0.0, 0.12, t) * smoothstep(1.0, 0.82, t);\n" \
	+ "\tfloat trail = smoothstep(0.065, 0.0, abs(f.x - c.x)) * smoothstep(c.y + 0.02, c.y - 0.34, f.y) * step(f.y, c.y) * step(r, eff * 0.72) * 0.28;\n" \
	+ "\tfloat spec = smoothstep(0.085, 0.01, length(d - vec2(-0.032, -0.042))) * drop;\n" \
	+ "\tfloat edge_mist = smoothstep(0.28, 0.86, length(UV - 0.5)) * eff * 0.26;\n" \
	+ "\tvec3 tint = mix(vec3(0.12, 0.20, 0.25), vec3(0.86, 0.76, 0.58), clamp(spec * 0.85, 0.0, 1.0));\n" \
	+ "\tfloat alpha = clamp((drop + trail) * 0.40 + spec * 0.36 + edge_mist, 0.0, 0.64);\n" \
	+ "\tCOLOR = vec4(tint, alpha * step(0.01, eff));\n" \
	+ "}\n"

var _rain: float = 0.75
var _wetness: float = 0.0
var _wipe_x: float = -0.2
var _wipe_active: float = 0.0


func _ready() -> void:
	name = "RainLens"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shader := Shader.new()
	shader.code = SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("cells", CELLS)
	material = mat
	visible = false
	var weather := get_node_or_null("/root/WeatherSystem")
	if weather != null and weather.has_method("rain_strength"):
		_rain = float(weather.call("rain_strength"))
	if EventBus != null and EventBus.has_signal("weather_changed"):
		EventBus.weather_changed.connect(_on_weather_changed)
	if EventBus != null and EventBus.has_signal("settings_changed"):
		EventBus.settings_changed.connect(_on_settings_changed)
	sync()


func _on_weather_changed(_id: int, _label: String, _fog: float, rain: float) -> void:
	_rain = rain
	sync()


func _on_settings_changed(_key: String, _value: Variant) -> void:
	sync()


func set_lens_wetness(val: float) -> void:
	_wetness = clampf(val, 0.0, 1.0)
	sync()


func set_wipe_state(active: bool, progress: float) -> void:
	_wipe_active = 1.0 if active else 0.0
	_wipe_x = lerpf(-0.15, 1.35, clampf(progress, 0.0, 1.0))
	if material is ShaderMaterial:
		var sm := material as ShaderMaterial
		sm.set_shader_parameter("wipe_active", _wipe_active)
		sm.set_shader_parameter("wipe_x", _wipe_x)


func sync() -> void:
	var comfort: bool = bool(SettingsManager.get_setting("reduce_camera_motion", false)) if SettingsManager != null else false
	var eff: float = _wetness
	visible = not comfort and eff > 0.02
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter("wetness", eff)
