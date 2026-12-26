extends ShaderMaterial
## The sky of assets/shaders/night_sky.gdshader under the names that ProceduralSkyMaterial has for the same things, so that the
## stage lighting, the tweens of a travel and the lightning drive it as they drove that one.
const MOON := preload("res://assets/textures/sky/moon_disc_256.webp")
const WISPS := preload("res://assets/textures/sky/night_wisps_512.webp")

var sky_top_color := Color.BLACK: set = _set_top
var sky_horizon_color := Color.BLACK: set = _set_horizon
var ground_bottom_color := Color.BLACK: set = _set_bottom
var ground_horizon_color := Color.BLACK: set = _set_ground
var sky_cover_modulate := Color.BLACK: set = _set_modulate
var sky_cover: Texture2D: set = _set_cover
var sky_energy_multiplier := 1.0: set = _set_energy
var ground_energy_multiplier := 1.0: set = _set_ground_energy
## The moon and the stars, already divided by the exposure of the stage.
var moon_light := 0.0: set = _set_moon
var star_light := 0.0: set = _set_stars
var overcast := 0.0: set = _set_overcast
var _overcast_sent := 0.0


func _init() -> void:
	shader = preload("res://assets/shaders/night_sky.gdshader")
	set_shader_parameter(&"moon_disc", MOON)
	set_shader_parameter(&"wisps", WISPS)


func set_curves(sky: float, ground: float) -> void:
	set_shader_parameter(&"inv_sky_curve", 0.6 / sky)
	set_shader_parameter(&"inv_ground_curve", 0.6 / ground)


func aim_moon(towards: Vector3) -> void:
	set_shader_parameter(&"moon_dir", towards.normalized())


func _set_top(value: Color) -> void:
	sky_top_color = value
	set_shader_parameter(&"sky_top_color", value)


func _set_horizon(value: Color) -> void:
	sky_horizon_color = value
	set_shader_parameter(&"sky_horizon_color", value)


func _set_bottom(value: Color) -> void:
	ground_bottom_color = value
	set_shader_parameter(&"ground_bottom_color", value)


func _set_ground(value: Color) -> void:
	ground_horizon_color = value
	set_shader_parameter(&"ground_horizon_color", value)


func _set_modulate(value: Color) -> void:
	sky_cover_modulate = value
	set_shader_parameter(&"sky_cover_modulate", value)


func _set_cover(value: Texture2D) -> void:
	sky_cover = value
	set_shader_parameter(&"sky_cover", value)


func _set_energy(value: float) -> void:
	sky_energy_multiplier = value
	set_shader_parameter(&"sky_energy_multiplier", value)


func _set_ground_energy(value: float) -> void:
	ground_energy_multiplier = value
	set_shader_parameter(&"ground_energy_multiplier", value)


func _set_moon(value: float) -> void:
	moon_light = value
	set_shader_parameter(&"moon_light", value)


func _set_stars(value: float) -> void:
	star_light = value
	set_shader_parameter(&"star_light", value)


func _set_overcast(value: float) -> void:
	overcast = value
	# A change of the sky redraws the ambient cube: a cloud bank that rolls in goes in steps the eye does not see.
	if absf(value - _overcast_sent) >= 0.04 or value in [0.0, 1.0]:
		_overcast_sent = value
		set_shader_parameter(&"overcast", value)
