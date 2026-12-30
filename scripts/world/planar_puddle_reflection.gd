class_name PlanarPuddleReflection
extends Node
## Pillar 3: Half-resolution (0.4x) planar mirror SubViewport for Desktop High/Ultra wet streets.
## Never runs on Android Low/Med or during total blackout (DARK_0px = 0 / 360,000 invariant).

const PLANE_Y: float = 0.06
const SCALE: float = 0.40

var _vp: SubViewport
var _cam: Camera3D
var _puddle_mat: ShaderMaterial
var _active: bool = false
var _active_tier: int = -1
var _last_cam_xf: Transform3D = Transform3D.IDENTITY
var _last_cam_fov: float = -1.0
var _update_cd: float = 0.0
const UPDATE_INTERVAL_SEC: float = 0.05  # 20 Hz desktop throttle (dirty-checked)
## Before a still camera the street goes on: a lamp flickers, something walks by.
const STILL_INTERVAL_SEC: float = 0.4
var _age: float = 0.0
var _light_dirty: bool = false

func bind_puddle_material(mat: ShaderMaterial) -> void:
	_puddle_mat = mat
	if _puddle_mat != null and _vp != null:
		_puddle_mat.set_shader_parameter(&"planar_tex", _vp.get_texture())

func _ready() -> void:
	name = "PlanarPuddleReflection"
	if OS.has_feature("android") or DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_vp = SubViewport.new()
	_vp.name = "PlanarMirrorVP"
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_vp.transparent_bg = false
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	_vp.positional_shadow_atlas_size = 0
	_vp.size = Vector2i(512, 288)
	_vp.own_world_3d = false
	_cam = Camera3D.new()
	_cam.name = "MirroredCamera"
	_cam.cull_mask = 1
	_cam.far = 140.0
	_vp.add_child(_cam)
	add_child(_vp)
	EventBus.district_stage_changed.connect(_on_light_changed.unbind(2))
	EventBus.streetlight_activated.connect(_on_light_changed.unbind(1))
	EventBus.flashlight_state_changed.connect(_on_light_changed.unbind(1))
	if _puddle_mat != null:
		_puddle_mat.set_shader_parameter(&"planar_tex", _vp.get_texture())

func _on_light_changed() -> void:
	_light_dirty = true


func _process(delta: float) -> void:
	if _vp == null or _cam == null or _puddle_mat == null:
		return
	var tier := int(SettingsManager.get_setting("graphics_tier", 0))
	var powered := PowerGrid.get_stage(StringName(DistrictManager.current_district)) > 0
	var wet := WeatherSystem.rain_strength() > 0.05
	var want := tier >= 2 and GameManager.is_playing() and powered and wet
	if not want:
		if _active:
			_active = false
			_active_tier = -1
			_last_cam_fov = -1.0
			_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
			_puddle_mat.set_shader_parameter(&"planar_strength", 0.0)
		return
	var main_vp := get_viewport()
	var main_cam := main_vp.get_camera_3d() if main_vp != null else null
	if main_cam == null:
		return
	_update_cd -= delta
	_age += delta
	var xf := main_cam.global_transform
	var cam_dirty := (not xf.is_equal_approx(_last_cam_xf)) or (not is_equal_approx(main_cam.fov, _last_cam_fov)) or (not _active) or (_active_tier != tier)
	if not cam_dirty and not _light_dirty and _age < STILL_INTERVAL_SEC:
		return
	if _update_cd > 0.0 and _active and _active_tier == tier:
		return
	_update_cd = UPDATE_INTERVAL_SEC
	_age = 0.0
	_light_dirty = false
	_last_cam_xf = xf
	_last_cam_fov = main_cam.fov
	var target_sz := Vector2i(maxi(256, int(main_vp.size.x * SCALE)), maxi(144, int(main_vp.size.y * SCALE)))
	if _vp.size != target_sz:
		_vp.size = target_sz
	var pos := xf.origin
	pos.y = 2.0 * PLANE_Y - pos.y
	var fwd := -xf.basis.z
	fwd.y = -fwd.y
	var up := xf.basis.y
	up.y = -up.y
	var right := fwd.cross(up).normalized()
	_cam.fov = main_cam.fov
	_cam.near = main_cam.near
	_cam.global_transform = Transform3D(Basis(right, up.normalized(), -fwd.normalized()), pos)
	_active = true
	_active_tier = tier
	_puddle_mat.set_shader_parameter(&"planar_strength", 0.42 if tier == 2 else 0.54)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

func _exit_tree() -> void:
	if _puddle_mat != null:
		_puddle_mat.set_shader_parameter(&"planar_strength", 0.0)
		_puddle_mat = null
	_cam = null
	_vp = null
