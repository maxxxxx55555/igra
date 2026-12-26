extends CanvasLayer
## Informational bearing stays readable even when the vignette is disabled.

@onready var vignette: ColorRect = $Vignette

const _FADE_TIME := 0.55
const _POINTER_SIZE := Vector2i(168, 58)
const _SHOW_TIME := 0.82
## Two attackers are two arcs. A second blow from the same side lands on the arc that is already there.
const _MAX_THREATS := 3
const _SAME_SIDE_DOT := 0.9
const _PUNCH := 0.18
const _PUNCH_SEC := 0.11
## An unseen attacker winding up: a pale breath at the edge on its side, gone before the blow. A wound stays crimson and nearer.
const _AMBUSH_SIZE := Vector2i(236, 40)
const _AMBUSH_ALPHA := 0.46


class Threat:
	var arc: TextureRect
	var source := Vector3.ZERO
	var dir := Vector2.ZERO
	var left := 0.0
	var age := 0.0
	var opacity := 1.0


static var _arc_texture: ImageTexture
static var _ambush_texture: ImageTexture

var _threats: Array[Threat] = []
var _ambush := Threat.new()
var _vignette_mat: ShaderMaterial
var _age := _FADE_TIME


func _ready() -> void:
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = preload("res://assets/shaders/damage_vignette.gdshader")
	vignette.material = _vignette_mat
	vignette.hide()
	_setup_arcs()
	set_process(false)
	EventBus.player_damaged.connect(_on_damaged)
	EventBus.player_damage_direction.connect(_on_damage_direction)
	EventBus.ambush_warned.connect(_on_ambush)
	EventBus.settings_changed.connect(_on_setting)
	EventBus.district_entered.connect(_reset)


func _exit_tree() -> void:
	if not is_instance_valid(EventBus):
		return
	if EventBus.player_damaged.is_connected(_on_damaged):
		EventBus.player_damaged.disconnect(_on_damaged)
	if EventBus.player_damage_direction.is_connected(_on_damage_direction):
		EventBus.player_damage_direction.disconnect(_on_damage_direction)
	if EventBus.ambush_warned.is_connected(_on_ambush):
		EventBus.ambush_warned.disconnect(_on_ambush)
	if EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.disconnect(_on_setting)
	if EventBus.district_entered.is_connected(_reset):
		EventBus.district_entered.disconnect(_reset)


func _setup_arcs() -> void:
	if _arc_texture == null:
		_arc_texture = _make_arc_texture()
	for i in _MAX_THREATS:
		var threat := Threat.new()
		var arc := TextureRect.new()
		arc.name = "DamageDirectionPointer" if i == 0 else "DamageDirectionPointer%d" % (i + 1)
		arc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		arc.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		arc.texture = _arc_texture
		arc.size = Vector2(_POINTER_SIZE)
		arc.pivot_offset = arc.size * 0.5
		arc.hide()
		add_child(arc)
		threat.arc = arc
		_threats.append(threat)
	if _ambush_texture == null:
		_ambush_texture = _make_ambush_texture()
	_ambush.arc = TextureRect.new()
	_ambush.arc.name = "AmbushPointer"
	_ambush.arc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ambush.arc.texture = _ambush_texture
	_ambush.arc.size = Vector2(_AMBUSH_SIZE)
	_ambush.arc.pivot_offset = _ambush.arc.size * 0.5
	_ambush.arc.hide()
	add_child(_ambush.arc)


## One soft crescent, brightest over the bearing: no edge, no icon.
func _make_ambush_texture() -> ImageTexture:
	var img := Image.create(_AMBUSH_SIZE.x, _AMBUSH_SIZE.y, false, Image.FORMAT_RGBA8)
	for y in _AMBUSH_SIZE.y:
		for x in _AMBUSH_SIZE.x:
			var along := (float(x) + 0.5) / _AMBUSH_SIZE.x * 2.0 - 1.0
			var off := (float(y) - 9.0 - 16.0 * along * along) / (6.5 - 3.0 * absf(along))
			img.set_pixel(x, y, Color(0.86, 0.79, 0.67, exp(-off * off) * pow(1.0 - along * along, 1.6)))
	return ImageTexture.create_from_image(img)


func _on_ambush(src_pos: Vector3, windup: float) -> void:
	var dir := _world_dir_to_screen(src_pos)
	if dir.is_zero_approx() or not is_finite(windup) or windup <= 0.0 or not _place(_ambush, dir, 0.44):
		return
	_ambush.source = src_pos
	_ambush.left = windup
	_ambush.age = 0.0
	_ambush.arc.modulate.a = 0.0
	_ambush.arc.show()
	set_process(true)


## A crimson blade: thick over the exact bearing, a hair at the ends, lit along its outer lip, with a thin echo
## inside it and a solid spike on the bearing. A dark rim keeps it legible over fire and snow.
func _make_arc_texture() -> ImageTexture:
	var img := Image.create(_POINTER_SIZE.x, _POINTER_SIZE.y, false, Image.FORMAT_RGBA8)
	var half := _POINTER_SIZE.x * 0.5
	for y in _POINTER_SIZE.y:
		for x in _POINTER_SIZE.x:
			var side := absf(float(x) + 0.5 - half)
			var row := float(y) + 0.5
			var along := clampf(side / 78.0, 0.0, 1.0)
			var crest := row - 24.0 - side * side * 0.0036
			var blade := maxf(absf(crest) - 5.6 * (1.0 - along * along), side - 78.0)
			var spike := maxf(side * 0.86 - (row - 5.0) * 0.52, row - 21.0)
			var shape := minf(blade, spike)
			var lip := 1.0 - smoothstep(0.0, 2.2, absf(crest + 5.6 * (1.0 - along * along) - 1.2))
			var ink := Color("#e3213f").lerp(Color("#7e0f26"), along)
			ink = ink.lerp(Color("#ff8a6b"), lip * (1.0 - along) * 0.85)
			if spike < blade:
				ink = Color("#ff5a4e").lerp(Color("#ffe3cf"), 1.0 - smoothstep(5.0, 13.0, row))
			ink = ink.lerp(Color("#120709"), smoothstep(-0.4, 0.7, shape))
			ink.a = 1.0 - smoothstep(0.9, 2.0, shape)
			var echo := maxf(absf(crest - 12.0) - 0.7, side - 46.0)
			var trace := (1.0 - smoothstep(0.0, 1.0, echo)) * 0.55 * (1.0 - side / 60.0)
			if trace > ink.a:
				ink = Color(Color("#e3213f"), trace)
			img.set_pixel(x, y, ink)
	return ImageTexture.create_from_image(img)


func _on_setting(key: String, value: Variant) -> void:
	if key == "reduce_flash" and bool(value):
		_set_flash_age(_FADE_TIME)


func _reset(_district: StringName) -> void:
	for threat in _threats:
		threat.left = 0.0
		threat.arc.hide()
	_ambush.left = 0.0
	_ambush.arc.hide()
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
	var threat := _claim(dir)
	if not _place(threat, dir):
		return
	threat.source = src_pos
	threat.opacity = clampf(0.83 + amount * 0.012, 0.8, 1.0)
	threat.left = _SHOW_TIME
	threat.age = 0.0
	threat.arc.scale = Vector2.ONE * (1.0 if _steady() else 1.0 + _PUNCH)
	threat.arc.modulate.a = threat.opacity
	threat.arc.show()
	set_process(true)


## The arc already on that side, else a free one, else the one closest to gone.
func _claim(dir: Vector2) -> Threat:
	var oldest := _threats[0]
	for threat in _threats:
		if threat.left > 0.0 and threat.dir.dot(dir) >= _SAME_SIDE_DOT:
			return threat
		if threat.left < oldest.left:
			oldest = threat
	return oldest


func _steady() -> bool:
	return bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_flash", false))


func _place(threat: Threat, dir: Vector2, reach: float = 0.34) -> bool:
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return false
	# Intersect the actual bearing with an inset ellipse; anisotropic
	# multiplication of x/y used to swing diagonal hits sideways on phones.
	var radius := 1.0 / (dir / (viewport_size * reach)).length()
	threat.dir = dir
	threat.arc.rotation = dir.angle() + PI * 0.5
	threat.arc.position = viewport_size * 0.5 + dir * radius - threat.arc.pivot_offset
	return true


func _process(delta: float) -> void:
	if _age < _FADE_TIME:
		_set_flash_age(_age + delta)
	var tracking := not bool(SettingsManager.get_setting("reduce_ui_motion", false)) and not bool(SettingsManager.get_setting("reduce_camera_motion", false))
	var showing := false
	for threat in _threats:
		if threat.left <= 0.0:
			continue
		if tracking:
			var dir := _world_dir_to_screen(threat.source)
			if not dir.is_zero_approx():
				_place(threat, dir)
		threat.left = maxf(0.0, threat.left - delta)
		threat.age += delta
		var settle := 1.0 - clampf(threat.age / _PUNCH_SEC, 0.0, 1.0)
		threat.arc.scale = Vector2.ONE * (1.0 if _steady() else 1.0 + _PUNCH * settle * settle)
		threat.arc.modulate.a = threat.opacity * smoothstep(0.0, 0.36, threat.left)
		threat.arc.visible = threat.left > 0.0
		showing = showing or threat.left > 0.0
	if _ambush.left > 0.0:
		if tracking:
			var side := _world_dir_to_screen(_ambush.source)
			if not side.is_zero_approx():
				_place(_ambush, side, 0.44)
		_ambush.left = maxf(0.0, _ambush.left - delta)
		_ambush.age += delta
		_ambush.arc.modulate.a = _AMBUSH_ALPHA * smoothstep(0.0, 0.12, _ambush.age) * smoothstep(0.0, 0.2, _ambush.left)
		_ambush.arc.visible = _ambush.left > 0.0
		showing = showing or _ambush.left > 0.0
	if not showing and _age >= _FADE_TIME:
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
