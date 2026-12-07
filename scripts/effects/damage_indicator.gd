extends CanvasLayer

## 3.15 Спека: индикатор направления урона.
## В HUD показывает короткую вспышку по кромке экрана в точке, откуда пришёл урон.
## Использует Vignette (красное затемнение) + radial-pointer (капелюшная метка).

@onready var vignette: ColorRect = $Vignette

## Максимальная длительность затухания (секунды).
const _FADE_TIME: float = 0.55
## Размер метки (px).
const _POINTER_SIZE: float = 26.0

var _pointer: TextureRect = null

## Was a flat ColorRect.color:a tween; now driven by the art pass's
## damage_vignette.gdshader (ember tint + 60bpm heartbeat pulse) via its
## `strength` uniform instead — same trigger points, better visual.
var _vignette_mat: ShaderMaterial
var _flash_left: float = 0.0
var _pointer_left: float = 0.0
var _pointer_alpha: float = 0.0
const POINTER_HOLD: float = 0.28
const POINTER_FADE: float = 0.18

func _ready() -> void:
	set_process(false)
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = load("res://assets/shaders/damage_vignette.gdshader")
	vignette.material = _vignette_mat
	if not EventBus.player_damaged.is_connected(_on_damaged):
		EventBus.player_damaged.connect(_on_damaged)
	if EventBus.has_signal(&"player_damage_direction"):
		if not EventBus.player_damage_direction.is_connected(_on_damage_direction):
			EventBus.player_damage_direction.connect(_on_damage_direction)
		_setup_pointer()

func _exit_tree() -> void:
	if EventBus != null:
		if EventBus.player_damaged.is_connected(_on_damaged):
			EventBus.player_damaged.disconnect(_on_damaged)
			if EventBus.has_signal(&"player_damage_direction") and EventBus.player_damage_direction.is_connected(_on_damage_direction):
				EventBus.player_damage_direction.disconnect(_on_damage_direction)

## Создаю узел указателя — капелюшная рамка в центре экрана.
func _setup_pointer() -> void:
	if _pointer and is_instance_valid(_pointer):
		return
	_pointer = TextureRect.new()
	_pointer.name = "DamageDirectionPointer"
	_pointer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pointer.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_pointer.texture = _make_pointer_texture()
	_pointer.custom_minimum_size = Vector2(_POINTER_SIZE, _POINTER_SIZE)
	_pointer.set_anchors_preset(Control.PRESET_CENTER)
	_pointer.size = Vector2(_POINTER_SIZE, _POINTER_SIZE)
	_pointer.position = -_pointer.size * 0.5
	_pointer.modulate = Color(0.706, 0.271, 0.184, 1.0)  # ember
	_pointer.visible = false
	add_child(_pointer)

## Простая procedural textura: рамка-кольцо (всё через packed arrays — не надо ресурсы).
func _make_pointer_texture() -> ImageTexture:
	var img := Image.create(int(_POINTER_SIZE), int(_POINTER_SIZE), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := _POINTER_SIZE * 0.5
	var r_in: float = c * 0.65
	var r_out: float = c * 0.95
	for y in range(int(_POINTER_SIZE)):
		for x in range(int(_POINTER_SIZE)):
			var px := Vector2(float(x) - c, float(y) - c)
			var d: float = px.length()
			if d >= r_in and d <= r_out:
				var t: float = (d - r_in) / (r_out - r_in)
				var alpha: float = 0.3 + 0.7 * (1.0 - t)
				img.set_pixel(x, y, Color(1, 1, 1, alpha))
	return ImageTexture.create_from_image(img)

## GDD 3.15: the screen-edge beat is a full-screen layer, so reduce_flash
## silences it (docs/GAMEFEEL_SPEC.md §2). The direction pointer below is
## untouched — that one is information the player needs, not spectacle.
func _on_damaged(_amount: float) -> void:
	if bool(SettingsManager.get_setting("reduce_flash", false)):
		return
	_flash_left = _FADE_TIME
	_set_flash_age(0.0)
	set_process(true)

## The beat is a cosine of the age: every hit starts on its peak, not wherever the free-running clock stood.
func _set_flash_age(age: float) -> void:
	_vignette_mat.set_shader_parameter("age", age)
	_vignette_mat.set_shader_parameter("strength", 1.0 - age / _FADE_TIME)

## 3.15: при ударе — показываем по краю экрана, откуда пришёл урон.
func _on_damage_direction(amount: float, src_pos: Vector3) -> void:
	if not is_instance_valid(_pointer) or not is_finite(amount) or not src_pos.is_finite() \
			or bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		return
	# Угол к источнику в экранных координатах.
	var dir: Vector2 = _world_dir_to_screen(src_pos)
	var angle: float = dir.angle()
	_pointer.rotation = angle + PI * 0.5  # Cap facing center
	_pointer.position = Vector2(cos(angle), sin(angle)) * (get_viewport().get_visible_rect().size * 0.32) + (get_viewport().get_visible_rect().size * 0.5) - _pointer.size * 0.5
	_pointer_alpha = clampf(amount / 40.0, 0.3, 1.0)
	_pointer.modulate.a = _pointer_alpha
	_pointer.visible = true
	_pointer_left = POINTER_HOLD + POINTER_FADE
	set_process(true)

func _process(delta: float) -> void:
	delta = AntiTunnelCollisionGuard.safe_delta(delta)
	if _flash_left > 0.0:
		_flash_left = maxf(0.0, _flash_left - delta)
		if bool(SettingsManager.get_setting("reduce_flash", false)):
			_flash_left = 0.0
		_set_flash_age(_FADE_TIME - _flash_left)
	if _pointer_left > 0.0 and is_instance_valid(_pointer):
		_pointer_left = maxf(0.0, _pointer_left - delta)
		if bool(SettingsManager.get_setting("reduce_ui_motion", false)):
			_pointer_left = 0.0
		_pointer.modulate.a = _pointer_alpha * clampf(_pointer_left / POINTER_FADE, 0.0, 1.0)
		_pointer.visible = _pointer_left > 0.0
	if _flash_left <= 0.0 and _pointer_left <= 0.0:
		set_process(false)

## World Vector3 → 2D direction on the *camera's* plane.
##
## This used to project the world X/Z axes straight onto the screen, so a hit
## from the north always painted the pointer at the top of the screen even when
## the player had turned to face east - a direction indicator that agreed with
## the world axes instead of with what the player sees, i.e. wrong in every
## direction but one. Camera-local axes are the right frame: -z is straight
## ahead (screen up), +x is right, +y is up, so the screen bearing is
## (local.x, local.z) with the vertical offset folded in as a small bias. Same
## convention as the HUD's aim scan and the quest tracker's arrow.
func _world_dir_to_screen(src_pos: Vector3) -> Vector2:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if not is_instance_valid(cam):
		return Vector2.RIGHT
	var to_src: Vector3 = src_pos - cam.global_position
	var local: Vector3 = cam.global_transform.basis.inverse() * to_src
	# Ahead is -z, so a source in front lands on negative y (screen up); a source
	# above the camera (rooftop, falling debris) pushes it further up, matching
	# the vertical bias the old world-space version tried to add.
	var dir := Vector2(local.x, local.z - local.y * 0.4)
	# Directly overhead/underfoot has no on-screen bearing: keep the fallback
	# rather than snapping the pointer to an arbitrary edge.
	if dir.length_squared() < 0.0001:
		return Vector2.RIGHT
	return dir.normalized()
