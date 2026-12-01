extends ColorRect
## Small textured quads keep wet lens droplets visible on every tier in one draw.
## Motion Comfort suppresses the overlay. Animation runs only on the quad vertices.

const MIN_RAIN: float = 0.5
const DROPLETS: int = 48
const SHADER_CODE := "shader_type canvas_item;\n" \
	+ "uniform float strength = 0.0;\n" \
	+ "uniform float viewport_height = 720.0;\n" \
	+ "void vertex() {\n" \
	+ "  float phase = fract(TIME * 0.055 + COLOR.r);\n" \
	+ "  VERTEX.y += fract(COLOR.b + phase * 0.12) * viewport_height;\n" \
	+ "  float fade = smoothstep(0.0, 0.12, phase) * (1.0 - smoothstep(0.85, 1.0, phase));\n" \
	+ "  COLOR = vec4(1.0, 1.0, 1.0, step(COLOR.g, strength) * fade);\n" \
	+ "}\n"
var _rain: float = 0.0
var _drops := MeshInstance2D.new()

func _ready() -> void:
	name = "RainLens"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Self modulation hides the ColorRect's own full-screen primitive only.
	self_modulate.a = 0.0
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.65, 0.85, 1.0])
	gradient.colors = PackedColorArray([Color(0.12, 0.18, 0.22, 0.08), Color(0.30, 0.40, 0.45, 0.14), Color(0.10, 0.15, 0.18, 0.30), Color.TRANSPARENT])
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
	_drops.material = mat
	add_child(_drops)
	resized.connect(_build_drops)
	_build_drops()
	var weather := get_node_or_null("/root/WeatherSystem")
	if weather != null:
		_rain = float(weather.call("rain_strength"))
	EventBus.weather_changed.connect(func(_id: int, _label: String, _fog: float, rain: float) -> void:
		_rain = rain
		sync())
	EventBus.settings_changed.connect(func(_key: String, _value: Variant) -> void: sync())
	sync()

func sync() -> void:
	var comfort: bool = bool(SettingsManager.get_setting("reduce_camera_motion", false))
	visible = _rain >= MIN_RAIN and not comfort
	var strength := clampf((_rain - MIN_RAIN) / (1.0 - MIN_RAIN) * 0.6 + 0.3, 0.0, 1.0)
	(_drops.material as ShaderMaterial).set_shader_parameter("strength", strength)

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
		var diameter := Vector2(20.0, 28.0) * sf * lerpf(0.7, 1.1, phase)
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
	(_drops.material as ShaderMaterial).set_shader_parameter("viewport_height", size.y)
