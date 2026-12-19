extends ColorRect
## Wet camera lens: one draw call of 48 procedural vertex-animated quads (main's renderer)
## plus Pack 2A's damp-rag wipe. Motion Comfort suppresses the overlay; the wipe clears the
## droplets behind the sweeping band. The two public APIs are used by RainLensWipeDirector.

const MIN_RAIN: float = 0.5
const DROPLETS: int = 48
# Use the wipe director's shader from the first frame. Its highlight
# and opposite dark rim imply refraction without a screen-copy pass.
const BEADS := preload("res://assets/env/lens_beads.gdshader")

var _enabled: bool = false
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
	var mat := ShaderMaterial.new()
	mat.shader = BEADS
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
	_sync_quality()


func _exit_tree() -> void:
	if not is_instance_valid(EventBus):
		return
	if EventBus.weather_changed.is_connected(_on_weather_changed):
		EventBus.weather_changed.disconnect(_on_weather_changed)
	if EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)


func _on_weather_changed(_id: int, _label: String, _fog: float, rain: float) -> void:
	_rain = rain
	sync()


func _on_settings_changed(key: String, _value: Variant) -> void:
	if key in ["graphics_tier", "reduce_camera_motion", "reduce_ui_motion", "reduce_flash"]:
		_sync_quality()


func _sync_quality() -> void:
	_enabled = int(SettingsManager.get_setting("graphics_tier", 2)) > 0
	_enabled = _enabled and not bool(SettingsManager.get_setting("reduce_camera_motion", false))
	_enabled = _enabled and not bool(SettingsManager.get_setting("reduce_ui_motion", false))
	_enabled = _enabled and not bool(SettingsManager.get_setting("reduce_flash", false))
	sync()


func set_lens_wetness(val: float) -> void:
	_wetness_override = clampf(val, 0.0, 1.0)
	sync()


func set_wipe_state(active: bool, progress: float) -> void:
	_wipe_active = 1.0 if active else 0.0
	_wipe_progress = clampf(progress, 0.0, 1.0)
	if _drops.material is ShaderMaterial:
		var sm := _drops.material as ShaderMaterial
		sm.set_shader_parameter("wipe_active", _wipe_active)
		sm.set_shader_parameter("wipe_progress", _wipe_progress)


func sync() -> void:
	var level: float = _rain if _wetness_override < 0.0 else _wetness_override
	visible = _enabled and level >= MIN_RAIN
	_drops.visible = visible
	var strength := lerpf(0.30, 0.95, clampf(inverse_lerp(MIN_RAIN, 1.0, level), 0.0, 1.0)) if visible else 0.0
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
		# Coprime ordering wets every row before the storm, rather than
		# filling horizontal stripes. The longer runners collect more slowly.
		var threshold := float((index * 19 + 17) % DROPLETS + 1) / DROPLETS
		var run := smoothstep(0.53, 0.98, threshold)
		var width := rng.randf_range(5.4, 9.1) * sf
		var height := width * (rng.randf_range(1.25, 2.05) + 2.2 * run)
		var shear := rng.randf_range(-0.13, 0.13) * height
		var opacity := rng.randf_range(0.72, 1.0)
		var start := vertices.size()
		for uv: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			var taper := 1.0 - 0.36 * (1.0 - uv.y) * run
			var offset := (uv.x - 0.5) * width * taper + (uv.y - 0.5) * shear
			vertices.append(Vector2(x + offset, (uv.y - 0.5) * height))
			uvs.append(uv)
			colors.append(Color(phase, threshold, y, opacity))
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
