extends Node3D
## What a shot looks like from behind the gun: a ragged ball of burning powder at the muzzle, the light it throws on the street, for two frames
## of a phone, and a breath of smoke that outlives them. One flare is built with each gun and used for every shot of it, so that a shot
## allocates nothing. Reduce Flashes shows none of the fire.

const _SHADER := preload("res://assets/shaders/muzzle_flare.gdshader")
const _LIMITER := preload("res://scripts/systems/light_limiter.gd")
const _POOL := preload("res://scripts/effects/vfx_pool.gd")
const HOLD_SEC := 0.030
const FADE_SEC := 0.045
## A gun that fires faster than this burns on between its shots: the street glows with it and does not flicker.
const BURST_SEC := 0.20
## Star radius, tongue length, light on the street.
const PROFILES := {
	&"pistol": Vector3(0.125, 0.22, 2.2),
	&"rifle": Vector3(0.175, 0.40, 1.8),
	&"shotgun": Vector3(0.260, 0.54, 3.4),
}
const REACH_M := 9.0

static var _mesh: ArrayMesh
## How much light the last shot throws on the street now, 0 to 1. The dark edge of the torch beam lets go by as much (post_process_overlay.gd).
static var street_glow := 0.0

var _star: MeshInstance3D
var _light: SpotLight3D
var _gun := &"pistol"
var _mat: ShaderMaterial
var _profile := Vector3.ONE
var _age := 9.0
var _fresh := false
var _burst := 0.0
var _shots := 0


func setup(id: StringName) -> void:
	name = "MuzzleFlare"
	_gun = id
	_profile = PROFILES.get(id, PROFILES[&"pistol"])
	_mat = ShaderMaterial.new()
	_mat.shader = _SHADER
	_star = MeshInstance3D.new()
	_star.name = "Star"
	_star.mesh = _shape()
	_star.material_override = _mat
	_star.scale = Vector3(_profile.x, _profile.x, _profile.y)
	_star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_star.visible = false
	add_child(_star)
	# It shines where the barrel points. A spot, as the lamps are: a street that has seen those knows its shaders for this one.
	_light = SpotLight3D.new()
	_light.name = "Blink"
	_light.light_color = Color(1.0, 0.68, 0.36)
	_light.spot_range = REACH_M
	_light.spot_angle = 82.0
	_light.spot_attenuation = 1.25
	_light.spot_angle_attenuation = 0.45
	_light.light_specular = 0.6
	_light.light_cull_mask = 1
	_light.shadow_enabled = false
	_light.position = Vector3(0.0, 0.05, -0.30)
	_light.visible = false
	add_child(_light)
	set_process(false)


func _enter_tree() -> void:
	_leave_budget.call_deferred()


func _exit_tree() -> void:
	if is_processing():
		street_glow = 0.0


## Two frames of light: it does not queue for a slot with the lamps, and nobody hunts by it. The limiter signs a light up as it enters.
func _leave_budget() -> void:
	_light.remove_from_group(_LIMITER.GROUP)
	_light.remove_from_group(&"omni_lights")


## `pace` is the time between two shots of the gun.
func fire(pace: float) -> void:
	if not is_visible_in_tree():
		return
	var dim := bool(SettingsManager.get_setting("reduce_flash", false))
	_POOL.smoke(get_tree(), global_position, -global_basis.z.normalized(), _gun, 0.0 if dim else 1.0)
	if dim:
		return
	_burst = 1.0 if pace < BURST_SEC and _age < BURST_SEC * 1.5 else 0.0
	_age = 0.0
	_fresh = true
	_shots = (_shots + 1) % 97
	_mat.set_shader_parameter(&"shot", float(_shots) * 0.137)
	_star.rotation.z = float(_shots) * 2.4
	_star.visible = true
	_light.visible = int(SettingsManager.get_setting("graphics_tier", 2)) > 0 and int(SettingsManager.get_setting("effects", 2)) > 0
	_show(1.0)
	# The trigger can come after the overlay had its turn: the dark edge opens in this picture, not in the next one.
	get_tree().call_group(&"torch_edge", &"_process_torch", 0.0)
	set_process(true)


## How hot it burns now, 0 to 1: the edges of the gun shine by it.
func heat() -> float:
	return 1.0 - smoothstep(HOLD_SEC, HOLD_SEC + FADE_SEC, _age)


func _process(delta: float) -> void:
	# The first picture after a shot always has the whole flash, at any frame rate.
	if _fresh:
		_fresh = false
		return
	_age += delta
	var glow := heat()
	# Between two rounds of a burst the light only sinks to half.
	var tail := _burst * 0.5 * (1.0 - smoothstep(BURST_SEC * 0.5, BURST_SEC * 1.5, _age))
	_star.visible = glow > 0.0
	_show(glow, maxf(glow, tail))
	if glow <= 0.0 and tail <= 0.0:
		_light.visible = false
		street_glow = 0.0
		set_process(false)


func _show(glow: float, light := 1.0) -> void:
	_mat.set_shader_parameter(&"heat", glow)
	_light.light_energy = _profile.z * light * (0.72 if _burst > 0.0 else 1.0)
	street_glow = light if _light.visible else 0.0


## A square that faces the shooter and two crossed leaves along the barrel, one metre each.
static func _shape() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]
	for plane in 3:
		for c: Vector2 in corners:
			st.set_color(Color(0.0 if plane == 0 else 1.0, 0.0, 0.0))
			st.set_uv(c)
			var across := (c.x * 2.0 - 1.0) * 0.42
			match plane:
				0: st.add_vertex(Vector3(c.x * 2.0 - 1.0, c.y * 2.0 - 1.0, 0.0))
				1: st.add_vertex(Vector3(across, 0.0, -c.y))
				_: st.add_vertex(Vector3(0.0, across, -c.y))
	_mesh = st.commit()
	return _mesh
