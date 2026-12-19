extends CanvasLayer
## Informational bearing stays readable even when the vignette is disabled.

@onready var vignette: ColorRect = $Vignette

const _FADE_TIME := 0.55
const _POINTER_SIZE := Vector2i(152, 54)
const _SHOW_TIME := 0.82

var _pointer: TextureRect
var _vignette_mat: ShaderMaterial
var _age := _FADE_TIME
var _left := 0.0
var _source := Vector3.ZERO
var _opacity := 1.0


func _ready() -> void:
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = preload("res://assets/shaders/damage_vignette.gdshader")
	vignette.material = _vignette_mat
	vignette.hide()
	_setup_pointer()
	set_process(false)
	EventBus.player_damaged.connect(_on_damaged)
	EventBus.player_damage_direction.connect(_on_damage_direction)
	EventBus.settings_changed.connect(_on_setting)
	EventBus.district_entered.connect(_reset)


func _exit_tree() -> void:
	if not is_instance_valid(EventBus):
		return
	if EventBus.player_damaged.is_connected(_on_damaged):
		EventBus.player_damaged.disconnect(_on_damaged)
	if EventBus.player_damage_direction.is_connected(_on_damage_direction):
		EventBus.player_damage_direction.disconnect(_on_damage_direction)
	if EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.disconnect(_on_setting)
	if EventBus.district_entered.is_connected(_reset):
		EventBus.district_entered.disconnect(_reset)


func _setup_pointer() -> void:
	_pointer = TextureRect.new()
	_pointer.name = "DamageDirectionPointer"
	_pointer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pointer.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_pointer.texture = _make_pointer_texture()
	_pointer.size = Vector2(_POINTER_SIZE)
	_pointer.pivot_offset = _pointer.size * 0.5
	_pointer.hide()
	add_child(_pointer)


## One small cached arc with a cut at the exact bearing. No UI travel,
## no second pulse: the red crescent and ivory tip appear in the hit frame.
func _make_pointer_texture() -> ImageTexture:
	var img := Image.create(_POINTER_SIZE.x, _POINTER_SIZE.y, false, Image.FORMAT_RGBA8)
	for y in _POINTER_SIZE.y:
		for x in _POINTER_SIZE.x:
			var side := absf(float(x) + 0.5 - _POINTER_SIZE.x * 0.5)
			var row := float(y) + 0.5
			var crest := row - 23.0 - side * side * 0.0039
			var arc := maxf(absf(crest) - lerpf(6.4, 1.0, side / 72.0), side - 72.0)
			var tip := maxf(absf(row - 6.5 - side * 0.66) - 3.3, side - 13.0)
			var shape := minf(tip, arc)
			var heat := (1.0 - smoothstep(0.0, 74.0, side)) * (1.0 - smoothstep(-6.0, 8.0, crest))
			var fill := Color("#b51c39").lerp(Color("#ff8959"), heat)
			fill = fill.lerp(Color("#ffe7b6"), 1.0 - smoothstep(0.0, 1.5, tip))
			var ink := fill.lerp(Color("#110d0b"), smoothstep(-0.5, 0.65, shape))
			ink.a = 1.0 - smoothstep(1.0, 2.15, shape)
			img.set_pixel(x, y, ink)
	return ImageTexture.create_from_image(img)


func _on_setting(key: String, value: Variant) -> void:
	if key == "reduce_flash" and bool(value):
		_set_flash_age(_FADE_TIME)


func _reset(_district: StringName) -> void:
	_left = 0.0
	_pointer.hide()
	_set_flash_age(_FADE_TIME)
	set_process(false)


func _on_damaged(_amount: int) -> void:
	if bool(SettingsManager.get_setting("reduce_flash", false)):
		return
	_set_flash_age(0.0)
	set_process(true)


func _set_flash_age(age: float) -> void:
	_age = minf(age, _FADE_TIME)
	vignette.visible = _age < _FADE_TIME
	_vignette_mat.set_shader_parameter("age", _age)
	_vignette_mat.set_shader_parameter("strength", 1.0 - _age / _FADE_TIME)


func _on_damage_direction(amount: float, src_pos: Vector3) -> void:
	var dir := _world_dir_to_screen(src_pos)
	if dir.is_zero_approx() or not is_finite(amount) or amount <= 0.0:
		return
	_source = src_pos
	if not _place(dir):
		return
	_opacity = clampf(0.83 + amount * 0.012, 0.8, 1.0)
	_pointer.modulate.a = _opacity
	_pointer.show()
	_left = _SHOW_TIME
	set_process(true)


func _place(dir: Vector2) -> bool:
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return false
	# Intersect the actual bearing with an inset ellipse; anisotropic
	# multiplication of x/y used to swing diagonal hits sideways on phones.
	var radius := 1.0 / (dir / (viewport_size * 0.34)).length()
	_pointer.rotation = dir.angle() + PI * 0.5
	_pointer.position = viewport_size * 0.5 + dir * radius - _pointer.pivot_offset
	return true


func _process(delta: float) -> void:
	if _age < _FADE_TIME:
		_set_flash_age(_age + delta)
	if _left > 0.0:
		if not bool(SettingsManager.get_setting("reduce_ui_motion", false)) and not bool(SettingsManager.get_setting("reduce_camera_motion", false)):
			var dir := _world_dir_to_screen(_source)
			if not dir.is_zero_approx():
				_place(dir)
		_left = maxf(0.0, _left - delta)
		_pointer.modulate.a = _opacity * smoothstep(0.0, 0.36, _left)
		_pointer.visible = _left > 0.0
	if _left == 0.0 and _age >= _FADE_TIME:
		set_process(false)


func _world_dir_to_screen(src_pos: Vector3) -> Vector2:
	return bearing(get_viewport().get_camera_3d(), src_pos)


## Horizontal camera-relative azimuth: looking down must not turn a low
## front hit into a rear hit. A vertical-only source has no lateral cue.
static func bearing(cam: Camera3D, src_pos: Vector3) -> Vector2:
	if not is_instance_valid(cam) or not src_pos.is_finite():
		return Vector2.ZERO
	var to_src := src_pos - cam.global_position
	var right := cam.global_basis.x
	right.y = 0.0
	right = right.normalized()
	var dir := Vector2(to_src.dot(right), to_src.dot(right.cross(Vector3.UP)))
	if dir.length_squared() < 0.0001:
		return Vector2(0.0, -signf(to_src.y))
	return dir.normalized()
