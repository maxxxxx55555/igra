extends Node

# Meter the gradient independently of the directional light on wet streets.
@export var ambient_energy_default: float = AMBIENT_DARK
@export var moon_energy_default: float = MOON_DARK
@export var moon_rotation_deg: Vector3 = Vector3(-32.0, -160.0, 0.0)
@export var fog_density: float = 0.012
@export var glow_intensity: float = 0.08

## The samples of the 3D by tier (Low, Medium, High, Ultra): off, 2x, 2x, 4x. The 4x cost 5.5 to 9 ms of the 19 ms GPU frame of the High tier on the dev iGPU (docs/PERF_PASS.md, Session 23).
const MSAA_BY_TIER: Array[Viewport.MSAA] = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X, Viewport.MSAA_4X]

## PERF-P1-03: Single mobile-aware MSAA authority (Android Low & Medium stay 0x).
static func msaa_for_tier(tier: int) -> Viewport.MSAA:
	var clamped := clampi(tier, 0, MSAA_BY_TIER.size() - 1)
	if OS.has_feature("android") and clamped <= 1:
		return Viewport.MSAA_DISABLED
	return MSAA_BY_TIER[clamped]
## A street without power is black: no ambient light, no light from the moon and none in the mist. The torch and the lamps are all there is.
const AMBIENT_DARK: float = 0.0
const AMBIENT_COLOR_DARK: Color = Color(0.06, 0.08, 0.10)
const AMBIENT_COLOR_LIT: Color = Color(0.25, 0.33, 0.37)  # stage-2 slate-teal lift
const AMBIENT_COLOR_FULL: Color = Color(0.26, 0.34, 0.38)
const ZENITH := Color("#030508")
const HORIZON := Color("#0c131a")
const BLEND_SECONDS := 0.85
const SKY_MIST := 0.20
const POWERED_FOG_SCALE := 0.80
const DARK_MIST := Color("#1c2733")
const DARK_ZENITH := Color("#05080d")
const DARK_HORIZON := Color("#0f161f")
## The steel every district shares over its own hue, once the power is back: the sky of one town.
const NIGHT_STEEL := Color("#0c141d")
const STEEL_SHARE := 0.50
const MIST_STEEL := Color("#222c36")
## The film deepens every hue, and a district's own blue or teal came out of it as paint. This much of the hue goes in: the night
## stays grit, and the amber of the lamps is the one strong colour in it.
const SKY_HUE := 0.60
const MIST_HUE := 0.64
const AIR_HUE := 0.72
const MOON_DARK: float = 0.0
const MOON_PARTIAL: float = 0.20
const MOON_LIT: float = 0.29
const MOON_FULL: float = 0.36
## A full mirror of the moon at an exposure of 8 painted the puddles chalk white, and none at all left an unlit street without an
## edge to steer by. A trace of it draws the rims of the puddles, the kerbs and the hoods of the cars, and stays well under white.
const MOON_SHEEN: float = 0.045
const CINEMATIC_AMBIENT_BY_STAGE: Array[float] = [AMBIENT_DARK, 0.12, 0.19, 0.24]
## With the power on, the lit streets throw some of their amber back up at the walls, the fences and the undersides of the eaves.
## It lives in the lower half of the night dome, which only the ambient light can see: faces turned to the sky stay cool, faces
## turned to the street warm up. The share of the ambient light that comes from the dome, and the light in its lower half.
const DOME_SHARE_BY_STAGE: Array[float] = [0.0, 0.70, 0.80, 0.80]
const STREET_BOUNCE_BY_STAGE: Array[float] = [0.0, 0.19, 0.25, 0.34]
const STREET_BOUNCE := Color(0.96, 0.67, 0.40)
const FOG_LIGHT_BY_STAGE: Array[float] = [0.0, 0.21, 0.37, 0.45]
# Fixed camera metering for the real spot, not auto-exposure. Changing the
# torch or the view never brings up the background or pumps the sodium lights.
const CAMERA_GAIN_BY_STAGE: Array[float] = [11.8, 8.0, 8.0, 8.0]
const SKY_GAIN_BY_STAGE: Array[float] = [0.46, 0.90, 1.15, 1.29]
## The moon and the stars that the eye sees over the roofs. They are part of the picture of the sky and light nothing. The glow of a town
## with power drowns the stars first.
const MOON_FACE_BY_STAGE: Array[float] = [1.9, 1.8, 1.6, 1.5]
const STARS_BY_STAGE: Array[float] = [3.2, 1.6, 0.55, 0.32]
const CLOUDS_ROLL_SEC := 7.0
## The rest of the city, far past the last roofs: towers cut out of the mist that hangs over the horizon, a few warm windows
## in them. It is the cover of the night dome: no mesh, no draw and no camera range. DARK adds nothing to the sky.
const FAR_CITY_BY_STAGE: Array[float] = [0.0, 0.16, 0.27, 0.35]
const FAR_CITY_SIZE := Vector2i(2048, 1024)
const FAR_CITY_MIST := Color(0.158, 0.140, 0.122)
const CLOUDS := preload("res://assets/env/night_clouds.res")
## Between which degrees of rise the clouds lie in their picture, the mist of FAR_CITY_MIST already under them, and how far
## the picture, stored bright to survive the compression, is turned down.
const CLOUD_RISE := Vector2(4.0, 74.0)
const CLOUD_GAIN := 0.30
const CLOUD_LAP := 32
const FAR_CITY_WALL := Color(0.004, 0.005, 0.008)
const FAR_CITY_LAMPS: Array[Color] = [Color(0.98, 0.60, 0.24), Color(0.86, 0.50, 0.19), Color(0.94, 0.70, 0.38), Color(0.55, 0.33, 0.14)]
## Only FULL pays for a directional shadow pass.
const MOON_SHADOW_MIN: float = 0.30
# Свечение вокруг игрока: в тёмном районе его нет, с восстановлением растёт.
const GLOW_DARK: float = 0.0
const GLOW_LIT: float = 0.35
const GLOW_FULL: float = 0.7
const _EFFECTS := preload("res://scripts/effects/vfx_pool.gd")

const _NIGHT_SKY := preload("res://scripts/world/night_sky.gd")
const _EnvPreset := preload("res://scripts/world/env_preset.gd")
const _Weather := preload("res://scripts/effects/weather_particles.gd")
const _VISUAL_THEME := preload("res://scripts/overhaul/UnslopVisualTheme.gd")
## W10 of docs/VISUAL_PASS.md section 8: the moon's shadow bias (the engine's 0.1 and 2.0 acned or floated blind), scaled by the moon_bias_mult of the district.
const MOON_BIAS: float = 0.06
const MOON_NORMAL_BIAS: float = 1.2
const CAMERA_ATTRIBUTES: String = "res://assets/env/camera_attributes_night.tres"
const VISUAL_QUALITY: String = "res://assets/config/visual_quality.tres"

var _we: WorldEnvironment = null
var _env: Environment = null
var _moon: DirectionalLight3D = null
var _dome: _NIGHT_SKY
var _cloud_bank: Tween
var _rain: GPUParticles3D
var _dark_rain: StandardMaterial3D
var _street_rain: ShaderMaterial
var _low_rain: StandardMaterial3D
var _rain_layers: int = 1
var _tier: int = 2
var _player_glow: OmniLight3D = null
var _override_frames: int = 5
var _postfx: Dictionary = {}
var _postfx_overlay: Node = null

func _ready() -> void:
	# Allow the first five frames for the district rig to finish mounting.
	process_priority = 52
	set_process(true)
	var root := get_tree().current_scene
	if not is_instance_valid(root) or root.is_queued_for_deletion():
		# A scene swap can briefly clear current_scene. Keep the rig with its world.
		root = get_parent()
	if not is_instance_valid(root) or root.is_queued_for_deletion():
		return

	var we: WorldEnvironment = _find_we(root)
	if we == null:
		we = WorldEnvironment.new()
		we.name = "WorldEnvironment"
		we.environment = Environment.new()
		root.add_child(we)
		we.owner = root
	if we.environment == null:
		we.environment = Environment.new()
	_we = we
	_env = we.environment

	# The preset and the tier (_boot_look) own the rest of the environment; the ambient light stands dark until a stage is applied.
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = AMBIENT_COLOR_DARK
	_env.ambient_light_energy = ambient_energy_default
	_env.fog_enabled = true
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 1.0

	var moon: DirectionalLight3D = _find_moon(root)
	if moon == null:
		moon = DirectionalLight3D.new()
		moon.name = "Moon"
		root.add_child(moon)
		moon.owner = root
	_moon = moon
	_moon.light_energy = moon_energy_default
	_moon.light_color = Color("#536f84")
	_moon.rotation_degrees = moon_rotation_deg
	_moon.light_specular = MOON_SHEEN
	ShadowAndRestorationRig.configure_mobile_shadows(null, _moon)
	_moon.shadow_enabled = _moon_shadows_enabled(moon_energy_default)

	_mount_night_dome()
	_draw_clouds(true)

	EventBus.settings_changed.connect(_on_settings_changed)
	EventBus.district_stage_changed.connect(_on_district_stage_changed)
	EventBus.district_powered.connect(_on_power_returned)
	EventBus.weather_changed.connect(_on_weather_changed)
	EventBus.district_entered.connect(_apply_lut)
	EventBus.district_entered.connect(_apply_postfx)
	EventBus.district_entered.connect(_apply_stage_of)
	_player_glow = _find_player_glow()
	_boot_look()
	if DisplayServer.get_name() != "headless":
		for kind: String in ["lamp", "glow"]:
			_keepers.append_array(_hang_light(kind, false))
	_plan_rehearsal()


# One sky on every renderer and tier (scripts/world/night_sky.gd). The scene shader bakes in a corona.
func _mount_night_dome() -> void:
	if _env.sky == null:
		_env.sky = Sky.new()
	_env.background_mode = Environment.BG_SKY
	_dome = _NIGHT_SKY.new()
	_dome.sky_top_color = ZENITH
	_dome.ground_bottom_color = ZENITH
	_dome.sky_horizon_color = HORIZON
	_dome.ground_horizon_color = HORIZON
	_dome.set_curves(0.34, 0.16)
	# The disc stands where the light of the restored street comes from.
	_dome.aim_moon(_moon.basis.z)
	_moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_env.sky.sky_material = _dome

func _meter_night_dome() -> void:
	# The backdrop is not an exposure compensation for the direction of the moon.
	# In particular, a dimmer key must never turn up the sky or the wet road.
	var gain := SKY_GAIN_BY_STAGE[_lighting_stage]
	_env.fog_sun_scatter = 0.0
	_env.fog_aerial_perspective = 0.0
	_env.background_energy_multiplier = 1.0 if _dome != null else gain
	if _dome != null:
		_dome.sky_energy_multiplier = gain
		_dome.ground_energy_multiplier = gain
		var exposure := maxf(_tier_exposure * CAMERA_GAIN_BY_STAGE[_lighting_stage], 0.01)
		_dome.moon_light = MOON_FACE_BY_STAGE[_lighting_stage] / exposure
		_dome.star_light = STARS_BY_STAGE[_lighting_stage] / exposure


## Rain brings its own clouds: they close over the stars and leave a dull patch where the moon stands. Mist lies low.
func _draw_clouds(at_once: bool) -> void:
	if _dome == null:
		return
	var goal := clampf(WeatherSystem.rain_strength() * 1.6, 0.0, 1.0)
	if _cloud_bank != null and _cloud_bank.is_valid():
		_cloud_bank.kill()
	if at_once or not is_inside_tree():
		_dome.overcast = goal
	elif not is_equal_approx(_dome.overcast, goal):
		_cloud_bank = create_tween()
		_cloud_bank.tween_property(_dome, ^"overcast", goal, CLOUDS_ROLL_SEC)

func _exit_tree() -> void:
	_end_rehearsal()
	for made in _keepers:
		RenderingServer.free_rid(made)
	_keepers.clear()
	_end_wake()
	if is_instance_valid(_cloth):
		_cloth.queue_free()
	_cloth = null
	_lift = -1.0
	if not is_instance_valid(EventBus):
		return
	if EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)
	if EventBus.district_stage_changed.is_connected(_on_district_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_district_stage_changed)
	if EventBus.district_powered.is_connected(_on_power_returned):
		EventBus.district_powered.disconnect(_on_power_returned)
	if EventBus.weather_changed.is_connected(_on_weather_changed):
		EventBus.weather_changed.disconnect(_on_weather_changed)
	if EventBus.district_entered.is_connected(_apply_lut):
		EventBus.district_entered.disconnect(_apply_lut)
	if EventBus.district_entered.is_connected(_apply_postfx):
		EventBus.district_entered.disconnect(_apply_postfx)
	if EventBus.district_entered.is_connected(_apply_stage_of):
		EventBus.district_entered.disconnect(_apply_stage_of)


## The stage owns the moon and brightness. The preset supplies the film grade.
var _lighting_stage: int = DistrictData.Stage.DARK
## The fog density the current graphics tier asks for; the district's own density is
## scaled by it so the tier is visible in the mist without erasing the district look.
var _tier_fog: float = 0.014
var _tier_exposure: float = 1.0
var _district: StringName = &"suburbs"
## The street whose lights and effects have all been drawn once.
var _rehearsed_street: Node = null
var _blend: Tween
var _mist: Color
## When the power returns the eye and the sky take their time. `_wake` is the clock of it, negative at rest; `_night` is what stood on the
## screen as the switch closed and `_day` what the stage asks for, both in the order of _reading().
var _wake := -1.0
var _night: Array = []
var _day: Array = []
var _sky_sent := -1.0
## The driver builds a material anew for every kind of light that falls on it for the first time, on the spot, and the picture stands still for it:
## at the first shot, at the first click of the torch, in the moment the power came back. So the kinds never change. A lamp and a glow far too
## faint to see hang over every street for good. That leaves two of each material, in the beam of the torch and out of it, because the renderer
## draws the first light with a shadow together with the material itself. Both are built behind the loading picture, first under a torch that
## reaches the whole street, then under none, and with them all that shows only under power (the group REHEARSED).
const FAINT := 0.00002
var _keepers: Array[RID] = []
const REHEARSED := &"rehearsed"
const _FLESH := preload("res://assets/shaders/monster_sculpt.gdshader")
## Pictures that the streets and the props take to be built.
const OVERTURE := 7
## Building all of it again for the shadow of the moon, which only the High picture has, is for a device that is quick about it.
const REHEARSAL_MS := 2500
## The street props are built over many pictures. Rehearsed before them, the lamps and the dressing stopped the picture just as the curtain rose.
const STREET_WAIT_MS := 15000
var _cue := 0
var _rehearsing := false
var _rehearsed_since := 0
var _wait_until := 0
## What walks on in the first set, one a picture: all at once they held the loading bar still for five seconds.
var _entrances: Array[Callable] = []
var _stand_ins: Dictionary = {}
var _extras: Array[Node3D] = []
var _speck: QuadMesh
var _speck_eye: QuadMesh
var _cloth: CanvasLayer
var _lift := -1.0
var _arc_frame := -1


func _apply_cinematic_night() -> void:
	if _we == null or _env == null:
		return
	_VISUAL_THEME.apply_cinematic_night_env(_we)
	_env.tonemap_exposure = _tier_exposure * CAMERA_GAIN_BY_STAGE[_lighting_stage]
	_env.ambient_light_energy = CINEMATIC_AMBIENT_BY_STAGE[_lighting_stage]
	var powered := _lighting_stage >= DistrictData.Stage.STREETS
	_env.background_color = ZENITH
	var bounce := STREET_BOUNCE_BY_STAGE[_lighting_stage] if _dome != null else 0.0
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY if bounce > 0.0 else Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_sky_contribution = DOME_SHARE_BY_STAGE[_lighting_stage] if bounce > 0.0 else 0.0
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_BG if powered else Environment.REFLECTION_SOURCE_DISABLED
	_env.fog_light_energy = FOG_LIGHT_BY_STAGE[_lighting_stage]
	_apply_palette()
	_env.adjustment_enabled = true
	# The owner's daylight brightness slider is persisted; never reset it here.
	var _sm := get_node_or_null("/root/SettingsManager")
	var _bright: float = float(_sm.get_setting("brightness", 1.0)) if _sm != null else 1.0
	_env.adjustment_brightness = clampf(_bright, 0.75, 1.65)
	# The film grade of the overlay gives depth and colour from Medium up; at Low there is no such pass, so the camera does it.
	var plain := int(SettingsManager.get_setting("graphics_tier", 2)) < 1
	_env.adjustment_contrast = (1.06 if powered else 1.03) if plain else 1.0
	_env.adjustment_saturation = 1.18 if plain else 1.0
	SettingsManager.own_picture(_env)
	if is_inside_tree():
		var overlay := _find_postfx_overlay()
		if overlay != null:
			overlay.set_shadow_toe(not powered)

## The order the look boots in (docs/VISUAL_PASS.md section 8, W1 to W7), in one place so that it cannot be scrambled: the preset of the profile, the camera attributes, the numbers of the
## graphics tier, the colours of the stage, then the LUT and the post-fx LAST, because they refine the preset and do not replace it. The materials of the lamps and the roads (W4, W5) follow with each
## district (district_entered); the weather particles (W7) are made once, last of all.
func _boot_look() -> void:
	_EnvPreset.apply(_env)
	_we.camera_attributes = load(CAMERA_ATTRIBUTES)
	_apply_graphics_tier(int(SettingsManager.get_setting("graphics_tier", 2)))
	_postfx = _load_postfx_presets()
	var dm := get_node_or_null("/root/DistrictManager")
	if dm != null:
		_district = StringName(dm.current_district)
		apply_for_stage(dm.get_stage(dm.current_district))
		_apply_lut(dm.current_district)
		_apply_postfx(dm.current_district)
		_apply_moon_bias(dm.current_district)
	_apply_cinematic_night()
	if get_node_or_null("WeatherParticles") == null:
		add_child(_Weather.new())
	# The weather scenes are reused elsewhere; never mutate their shared meshes/materials.
	_rain = get_node_or_null("WeatherParticles/Rain") as GPUParticles3D
	if _rain != null and _rain.draw_pass_1 is QuadMesh:
		_rain_layers = _rain.layers
		var original := _rain.draw_pass_1.surface_get_material(0) as StandardMaterial3D
		_low_rain = original.duplicate() as StandardMaterial3D
		_low_rain.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_low_rain.albedo_color = Color(0.22, 0.25, 0.28, 0.012)
		_low_rain.disable_fog = true
		_low_rain.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		# The lamps of a district find it here and hand it their light (scripts/world/lamp_ground.gd).
		_street_rain = ShaderMaterial.new()
		_street_rain.shader = preload("res://assets/shaders/rain_streak.gdshader")
		_rain.set_meta(&"lamp_lit", _street_rain)
		_rain.add_to_group(&"lamp_lit_air")
		_sync_dark_rain()
	var drops := get_node_or_null("WeatherParticles/FogDrops") as GPUParticles3D
	if drops != null and drops.draw_pass_1 is QuadMesh:
		var wisps := drops.draw_pass_1.surface_get_material(0).duplicate() as StandardMaterial3D
		wisps.billboard_keep_scale = true
		wisps.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX  # unlit, a droplet shone in a street without one lamp
		wisps.albedo_color = Color(0.74, 0.79, 0.83, 0.28)
		wisps.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		wisps.distance_fade_min_distance = 1.2
		wisps.distance_fade_max_distance = 2.8
		drops.material_override = wisps


func _sync_dark_rain() -> void:
	# The drifting ash is unshaded: on dead mains it would glow by itself. A torch has its own, EmAshMotes.
	var ash := get_node_or_null(^"../Ash") as Node3D
	if ash != null:
		ash.visible = _lighting_stage != DistrictData.Stage.DARK
	if not is_instance_valid(_rain):
		return
	if _lighting_stage == DistrictData.Stage.DARK:
		_rain.layers = ShadowAndRestorationRig.LOCAL_RECEIVER_LAYER
		if _tier == 0:
			_rain.material_override = _low_rain
		else:
			if _dark_rain == null:
				_build_lit_rain()
			_rain.material_override = _dark_rain
	else:
		_rain.layers = _rain_layers
		_rain.material_override = _street_rain if _tier > 0 else null


## Low never constructs a lit particle material, including on a cold boot.
func _build_lit_rain() -> void:
	_dark_rain = _rain.draw_pass_1.surface_get_material(0).duplicate() as StandardMaterial3D
	_dark_rain.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_dark_rain.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_dark_rain.albedo_color.a = 0.16
	# Droplets scatter a direct beam; without one they neither add light
	# nor lay a black alpha streak over the distant industrial skyline.
	_dark_rain.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_dark_rain.disable_ambient_light = true
	_dark_rain.disable_fog = true


func _process(delta: float) -> void:
	if _wake >= 0.0:
		_wake += delta
		if _wake < ShadowAndRestorationRig.DAWN_SEC:
			_wake_to(_wake)
		else:
			# The last step is the stage itself: whatever the weather or a setting asked for on the way is in it.
			_end_wake()
			apply_for_stage(_lighting_stage)
	if _rehearsing:
		_rehearse.call_deferred()
	elif _cloth != null and _lift >= 0.0:
		_lift_cloth(delta)
	if _override_frames > 0:
		_override_frames -= 1
		var dm := get_node_or_null("/root/DistrictManager")
		if dm:
			apply_for_stage(dm.get_stage(dm.current_district))
	# DistrictAtmosphere writes its legacy airlight at priority 51 each frame.
	# Finish the grade after it, including during interrupted transitions.
	if _env != null and not _env.fog_light_color.is_equal_approx(_mist):
		_env.fog_light_color = _mist


func is_rehearsing() -> bool:
	return _rehearsing


## How far the rehearsal is, 0 to 1, for the loading bar.
func rehearsal_share() -> float:
	return (UIManager.boot_drip_share() + clampi(_cue, 0, 2)) / 3.0


## A light with a cone looks straight down on the whole street.
func _hang_light(kind: String, shadow: bool) -> Array:
	var light := RenderingServer.omni_light_create() if kind == "glow" else RenderingServer.spot_light_create()
	RenderingServer.light_set_param(light, RenderingServer.LIGHT_PARAM_ENERGY, FAINT)
	RenderingServer.light_set_param(light, RenderingServer.LIGHT_PARAM_RANGE, 400.0)
	if kind != "glow":
		RenderingServer.light_set_param(light, RenderingServer.LIGHT_PARAM_SPOT_ANGLE, 80.0)
	RenderingServer.light_set_shadow(light, shadow)
	var hung := RenderingServer.instance_create2(light, get_viewport().find_world_3d().scenario)
	RenderingServer.instance_set_transform(hung, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.UP * 120.0))
	return [hung, light]


func _plan_rehearsal() -> void:
	_end_rehearsal(false)
	if _lighting_stage != DistrictData.Stage.DARK or DisplayServer.get_name() == "headless":
		_raise_cloth()
		return
	_cue = -OVERTURE
	_rehearsed_since = Time.get_ticks_msec()
	if int(SettingsManager.get_setting("shadows", 2)) > 0:
		_stand_ins["torch"] = _hang_light("torch", true)
	_wait_until = Time.get_ticks_msec() + STREET_WAIT_MS
	_rehearsing = true
	_lift = -1.0
	var curtain_up := is_instance_valid(UIManager) and UIManager.is_boot_curtain_active()
	if curtain_up:
		# BootCurtain already shields the viewport and updates live progress.
		# Never snapshot it onto a high layer where a paused overlay can freeze it.
		if is_instance_valid(_cloth):
			_cloth.queue_free()
			_cloth = null
		return
	if _cloth == null and not get_tree().paused:
		# What stands on the screen now, the street that was left, stays below modal/pause layers and dissolves into the new street.
		var last := get_viewport().get_texture().get_image()
		_cloth = CanvasLayer.new()
		_cloth.name = "Cloth"
		_cloth.layer = 9
		var picture := TextureRect.new()
		if last != null and not last.is_empty():
			picture.texture = ImageTexture.create_from_image(last)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cloth.add_child(picture)
		add_child(_cloth)
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _street() -> Node:
	var runtime := get_node_or_null(^"../WorldRuntime")
	var root: Variant = runtime.get(&"_district_root") if runtime != null else null
	return root as Node if is_instance_valid(root) else null


func _street_unfinished() -> bool:
	var root := _street()
	var props: Node = root.get_node_or_null(^"Props") if root != null else null
	return props is CityStreetProps and (props as CityStreetProps).build_ms <= 0.0


func _rehearse() -> void:
	if not _rehearsing or not is_inside_tree():
		return
	_dim_torch(true)
	if UIManager.is_boot_drip_busy():
		return
	var camera := get_viewport().get_camera_3d()
	if _lighting_stage != DistrictData.Stage.DARK or (_cue >= -1 and camera == null):
		_end_rehearsal()
		return
	if _cue == -1 and Time.get_ticks_msec() < _wait_until and _street_unfinished():
		return
	if _cue == 0 and not _entrances.is_empty():
		if UIManager.is_boot_drip_on():
			# The drip spreads the cost over the street itself.
			for entrance in _entrances:
				if entrance.is_valid():
					entrance.call()
			_entrances.clear()
			return
		# Walking on at once frees the street while its entrances still wait.
		var entrance: Callable = _entrances.pop_front()
		if entrance.is_valid():
			entrance.call()
		return
	_cue += 1
	if _cue < 0:
		# The specks and the smoke of a fight.
		if _cue == -2 and camera != null:
			_EFFECTS.rehearse(get_tree(), camera)
		return
	if _cue == 0:
		_dress_rehearsal(camera)
		return
	if _cue < 3 and _stand_ins.has("torch"):
		if _cue == 1:
			# Some drivers build all of it once more for a beam in which nothing casts a shadow.
			RenderingServer.light_set_shadow_caster_mask(_stand_ins["torch"][1], 0)
		else:
			_strike("torch")
		UIManager.restart_boot_drip()
		return
	if _cue > 3 or not _moon_shadows_enabled(MOON_FULL) or not is_instance_valid(_moon) or Time.get_ticks_msec() - _rehearsed_since > REHEARSAL_MS:
		_end_rehearsal()
		return
	_moon.shadow_enabled = true
	UIManager.restart_boot_drip()


func _dim_torch(dim: bool) -> void:
	var player := get_tree().get_first_node_in_group("player")
	var torch: Variant = player.get("flashlight") if player != null else null
	if is_instance_valid(torch) and torch is Light3D and (torch as Light3D).is_inside_tree():
		RenderingServer.instance_set_visible((torch as Light3D).get_instance(), not dim and (torch as Light3D).is_visible_in_tree())


func _dress_rehearsal(camera: Camera3D) -> void:
	var scenario := camera.get_world_3d().scenario
	# A speck of monster under the street, so that the first one to step out of the dark does not stop the picture either.
	_speck = QuadMesh.new()
	_speck.size = Vector2.ONE * 0.01
	var flesh := ShaderMaterial.new()
	flesh.shader = _FLESH
	_speck.material = flesh
	var body := RenderingServer.instance_create2(_speck.get_rid(), scenario)
	RenderingServer.instance_set_transform(body, camera.global_transform.translated_local(Vector3(0.0, -0.4, -1.0)))
	RenderingServer.instance_geometry_set_cast_shadows_setting(body, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	RenderingServer.instance_set_visible(body, false)
	_speck_eye = _speck.duplicate() as QuadMesh
	_speck_eye.material = preload("res://scripts/enemies/monster_rig.gd").eye_finish(&"rotter")
	var eye := RenderingServer.instance_create2(_speck_eye.get_rid(), scenario)
	RenderingServer.instance_set_transform(eye, camera.global_transform.translated_local(Vector3(0.05, -0.4, -1.0)))
	RenderingServer.instance_geometry_set_cast_shadows_setting(eye, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	RenderingServer.instance_set_visible(eye, false)
	_stand_ins["speck"] = [body, eye]
	_entrances.append(RenderingServer.instance_set_visible.bind(body, true))
	_entrances.append(RenderingServer.instance_set_visible.bind(eye, true))
	for node: Node in get_tree().get_nodes_in_group(REHEARSED):
		if node is Node3D and not (node as Node3D).visible:
			_extras.append(node)
			_entrances.append((node as Node3D).set_visible.bind(true))
	if is_instance_valid(_rain) and _street_rain != null and _tier > 0:
		_entrances.append(_rain.set_material_override.bind(_street_rain))


func _strike(id: String) -> void:
	for made: RID in _stand_ins[id]:
		RenderingServer.free_rid(made)
	_stand_ins[id] = []


func _end_rehearsal(raise: bool = true) -> void:
	if _rehearsing:
		_EFFECTS.rest()
	if _rehearsing and is_inside_tree():
		_dim_torch(false)
		if raise:
			_rehearsed_street = _street()
	_rehearsing = false
	for id: String in _stand_ins:
		_strike(id)
	_speck = null
	_speck_eye = null
	_entrances.clear()
	for node: Variant in _extras:  # untyped: some may be freed with their street
		if is_instance_valid(node) and _lighting_stage == DistrictData.Stage.DARK:
			node.visible = false
	_extras.clear()
	if not _stand_ins.is_empty():
		_stand_ins.clear()
		_sync_dark_rain()
		if is_instance_valid(_moon):
			_moon.shadow_enabled = _moon_shadows_enabled(_moon.light_energy)
	if raise:
		_raise_cloth()


func _raise_cloth() -> void:
	if _cloth != null and _lift < 0.0:
		_lift = 0.0


## Counted here and not by a tween: the first step after a long picture would be as long as that picture, and the dissolve over at once.
func _lift_cloth(delta: float) -> void:
	_lift += minf(delta, 0.05) / 0.6
	if _lift < 1.0 and not bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		(_cloth.get_child(0) as TextureRect).modulate.a = 1.0 - smoothstep(0.0, 1.0, _lift)
		return
	_cloth.queue_free()
	_cloth = null
	_lift = -1.0


static func muted(color: Color, keep: float) -> Color:
	var grey := color.get_luminance()
	return Color(grey, grey, grey, color.a).lerp(color, keep)


func apply_for_stage(stage: int) -> void:
	if _env == null:
		return
	_lighting_stage = clampi(stage, 0, CINEMATIC_AMBIENT_BY_STAGE.size() - 1)
	_sync_dark_rain()
	var moon_energy: float
	var glow_energy: float
	match _lighting_stage:
		0:
			moon_energy = MOON_DARK
			glow_energy = GLOW_DARK
		1:
			moon_energy = MOON_PARTIAL
			glow_energy = GLOW_DARK
		2:
			moon_energy = MOON_LIT
			glow_energy = GLOW_LIT
		_:
			moon_energy = MOON_FULL
			glow_energy = GLOW_FULL
	if _we == null:
		_apply_palette()
	# The ambient energy follows the stage here, not only in _apply_cinematic_night: that
	# one returns early when the WorldEnvironment node is absent, which left every stage at
	# the same 0.06 and made a district look lit the same in DARK and FULL.
	_env.ambient_light_energy = CINEMATIC_AMBIENT_BY_STAGE[clampi(stage, 0, CINEMATIC_AMBIENT_BY_STAGE.size() - 1)]
	_env.fog_light_energy = FOG_LIGHT_BY_STAGE[clampi(stage, 0, FOG_LIGHT_BY_STAGE.size() - 1)]
	_meter_night_dome()
	if _moon:
		_moon.light_energy = moon_energy
		_moon.shadow_enabled = _moon_shadows_enabled(moon_energy)
	if _player_glow:
		_player_glow.light_energy = glow_energy
	_apply_cinematic_night()


## Stage energy changes immediately. Blend only the district colours and mist.
func _apply_palette() -> void:
	if _blend != null and _blend.is_valid():
		_blend.kill()
	var theme := DistrictThemes.get_theme(_district)
	var ambient: Color = theme.ambient
	var mist := DARK_MIST.lerp(theme.dark_fog, 0.05)
	var density := _tier_fog * float(theme.fog_density) / 0.014
	if _lighting_stage == DistrictData.Stage.PARTIAL:
		mist = mist.lerp(theme.fog, 0.24)
	elif _lighting_stage >= DistrictData.Stage.STREETS:
		var base := AMBIENT_COLOR_FULL if _lighting_stage == DistrictData.Stage.FULL else AMBIENT_COLOR_LIT
		ambient = muted(base.lerp(ambient, 0.40), AIR_HUE)
		# The district owns the hue. Stage energy controls how much airlight reaches the lens.
		mist = muted(theme.fog.lerp(MIST_STEEL, 0.42), MIST_HUE)
		density *= POWERED_FOG_SCALE
	_env.ambient_light_color = ambient
	_mist = mist
	_env.fog_light_color = mist
	_env.fog_density = density
	_env.fog_sky_affect = SKY_MIST if _dome != null and _lighting_stage > DistrictData.Stage.DARK else 0.0
	if _dome != null:
		# Painted while the district loads, so that the switch which brings the power back does not stutter.
		if _tier > 0 and _dome.sky_cover == null:
			_dome.sky_cover = ImageTexture.create_from_image(far_city())
		var city := FAR_CITY_BY_STAGE[_lighting_stage] if _tier > 0 else 0.0
		_dome.sky_cover_modulate = Color(city, city, city)
	if is_instance_valid(_moon):
		_moon.light_color = theme.moon if _lighting_stage == DistrictData.Stage.DARK else muted(theme.moon, AIR_HUE)
	if _dome != null:
		# A barely visible backdrop outlines unpowered roofs without lighting the street.
		var top: Color = DARK_ZENITH if _lighting_stage == DistrictData.Stage.DARK else muted(theme.sky.lerp(NIGHT_STEEL, STEEL_SHARE), SKY_HUE)
		_dome.sky_top_color = top
		_dome.ground_bottom_color = top
		# A little industrial exhaust at infinity; the yards, street fog and zenith stay slate.
		var horizon: Color = theme.get("horizon", HORIZON) if _lighting_stage > DistrictData.Stage.DARK else DARK_HORIZON
		_dome.sky_horizon_color = horizon
		# The strip of dome under the horizon shows past the edge of the ground: it takes the colour of the mist that lies there.
		var haze := mist.srgb_to_linear() * (FOG_LIGHT_BY_STAGE[_lighting_stage] / SKY_GAIN_BY_STAGE[_lighting_stage])
		_dome.ground_horizon_color = Color(haze.r, haze.g, haze.b).linear_to_srgb()
		var bounce := STREET_BOUNCE_BY_STAGE[_lighting_stage]
		_dome.ground_bottom_color = Color(STREET_BOUNCE.r * bounce, STREET_BOUNCE.g * bounce, STREET_BOUNCE.b * bounce) if bounce > 0.0 else top


static func _far_mist(rise: float) -> float:
	return exp(-rise / 9.5) * (1.0 - smoothstep(13.0, 27.0, rise))


## An equirectangular strip over the horizon, in degrees of rise. The mist drowns the feet of the towers and thins out
## towards their roofs; the farther row stands paler in it than the nearer one.
static func far_city() -> Image:
	var image := Image.create_empty(FAR_CITY_SIZE.x, FAR_CITY_SIZE.y, false, Image.FORMAT_RGB8)
	var horizon := FAR_CITY_SIZE.y / 2
	var rows_per_degree := FAR_CITY_SIZE.y / 180.0
	for row in roundi(27.0 * rows_per_degree):
		image.fill_rect(Rect2i(0, horizon - 1 - row, FAR_CITY_SIZE.x, 1), FAR_CITY_MIST * _far_mist(row / rows_per_degree))
	# Torn cloud behind the roofs: steel where the hidden moon stands, amber where the town lights it from below. It is part
	# of the same picture, so it costs no read of its own, wakes with the windows and is not there without power.
	var cloud := Image.new()
	if cloud.load_webp_from_buffer(CLOUDS.get_meta(&"webp")) == OK:
		cloud.convert(Image.FORMAT_RGB8)
		# The picture goes on a little past the full circle at both ends, so that no seam stands in the sky.
		var rows := roundi((CLOUD_RISE.y - CLOUD_RISE.x) * rows_per_degree)
		cloud.resize(FAR_CITY_SIZE.x + 2 * CLOUD_LAP, rows, Image.INTERPOLATE_CUBIC)
		cloud.adjust_bcs(CLOUD_GAIN, 1.0, 1.0)
		image.blit_rect(cloud, Rect2i(CLOUD_LAP, 0, FAR_CITY_SIZE.x, rows), Vector2i(0, horizon - roundi(CLOUD_RISE.y * rows_per_degree)))
	var rng := RandomNumberGenerator.new()
	rng.seed = 36
	for depth in 2:
		var pale := 0.68 if depth == 0 else 0.34
		var glow := 0.46 if depth == 0 else 0.78
		var x := rng.randi_range(8, 28)
		while x < FAR_CITY_SIZE.x - 48:
			# Panel blocks stand in estates of a few of a height: wall to wall, or with a yard between them. A slit of sky would shine like a lamp post.
			var storeys := rng.randi_range(46, 70) if depth == 0 else rng.randi_range(28, 56)
			for block in rng.randi_range(1, 3):
				var width := rng.randi_range(14, 38)
				var height := storeys + rng.randi_range(-6, 6)
				if x + width >= FAR_CITY_SIZE.x - 8:
					break
				for row in height:
					var drowned := _far_mist(row / rows_per_degree) * pale
					image.fill_rect(Rect2i(x, horizon - 1 - row, width, 1), FAR_CITY_WALL.lerp(FAR_CITY_MIST, drowned))
				# A lift house on the roof keeps the row from reading as a bar chart.
				image.fill_rect(Rect2i(x + width / 3, horizon - 2 - height, maxi(3, width / 5), 2), FAR_CITY_WALL.lerp(FAR_CITY_MIST, pale * 0.36))
				# Flats three texels apart in floors of three; the one stairwell that still has light runs up the whole block.
				var stairs := x + 2 + 3 * rng.randi_range(0, width / 3 - 2) if rng.randf() < 0.30 else -1
				for row in range(9, height - 2, 3):
					for column in range(x + 2, x + width - 2, 3):
						var well := column == stairs
						if rng.randf() < (0.62 if well else 0.065):
							var lamp := FAR_CITY_LAMPS[3 if well else rng.randi_range(0, FAR_CITY_LAMPS.size() - 1)]
							image.set_pixel(column, horizon - 1 - row, lamp * glow * rng.randf_range(0.55, 1.0))
				x += width + (0 if rng.randf() < 0.6 else rng.randi_range(13, 26))
			x += rng.randi_range(18, 76)
	# A belt of bare trees before the estates: the fields round the city end at it, not at a line as straight as a shore.
	var crown := 6.0
	for column in FAR_CITY_SIZE.x:
		crown = lerpf(crown, rng.randf_range(2.0, 13.0), 0.20)
		var top := roundi(crown + rng.randf_range(-1.2, 1.2))
		image.fill_rect(Rect2i(column, horizon - 1 - top, 1, top + 1), FAR_CITY_MIST * 0.08)
	return image


## Static audit 2026-09-08: this owns the ONE global WorldEnvironment/Moon/
## PlayerGlow for the whole game, but reacted to every district's stage
## change, not just wherever the player actually is - restoring a district
## the player wasn't standing in overwrote the correct lighting underfoot.
## Same guard district_grading.gd/music_manager.gd already use.
## RELEASE CONVERGENCE STEP 4: a headless_suite language-switch scenario
## (mid scene-reload) intermittently fired district_stage_changed while
## this node was detached from the active tree - an absolute-path
## get_node_or_null("/root/...") requires being inside the active tree
## and threw instead of just returning null. Guard the same way
## hud_3d.gd's _on_weight_changed now does: no-op when not attached,
## nothing meaningful to update on a detached node anyway.
func _on_district_stage_changed(_id: StringName, stage: int) -> void:
	if not is_inside_tree():
		return
	var dm := get_node_or_null("/root/DistrictManager")
	if dm != null and _id != dm.current_district:
		return
	_night = _reading()
	if ShadowAndRestorationRig.dawn >= 1.0:
		ShadowAndRestorationRig.dusk_stage = _lighting_stage
	_end_wake()
	apply_for_stage(stage)
	# A01/A02: Synchronously flush blackout uniforms on every live monster rig and held viewmodel.
	if stage <= DistrictData.Stage.DARK:
		for e: Node in get_tree().get_nodes_in_group("enemies"):
			if is_instance_valid(e) and "_rig" in e:
				var er: Variant = e.get("_rig")
				if er != null and er.has_method("sync_blackout_now"):
					er.call("sync_blackout_now")
		var hands := get_tree().root.find_child("FirstPersonHandsRig", true, false)
		if hands != null and hands.has_method("sync_blackout_now"):
			hands.call("sync_blackout_now")
	# The curb and asphalt share a single light cue with the restored lamps.
	for street: Node in get_tree().get_nodes_in_group(&"street_builder"):
		if not street.is_queued_for_deletion() and street.get("district_id") == _id:
			preload("res://scripts/art/pbr_sets.gd").dress_street(street, stage)

## Only a switch that has closed sends this, right behind the change of the stage: a loaded save stands lit at once. The picture goes back to
## what it was and comes up behind the wave of the lamps, the town on the horizon last.
func _on_power_returned(id: StringName) -> void:
	if _env == null or _night.is_empty() or not is_inside_tree() or not GameManager.is_playing() or String(id) != String(DistrictManager.current_district):
		return
	_day = _reading()
	if _day.size() != _night.size():
		return
	_sky_sent = -1.0
	_wake = 0.0
	if is_instance_valid(_moon):
		_moon.shadow_enabled = _moon_shadows_enabled(_night[6])
	_wake_to(0.0)
	if _arc_frame != Engine.get_process_frames():
		_arc_frame = Engine.get_process_frames()
		_strike_arc()


func _end_wake() -> void:
	_wake = -1.0
	ShadowAndRestorationRig.dawn = 1.0


## The load comes back over a relay that sparks: the board or the box the player stands at, else the iron one on the nearest pole in sight.
func _strike_arc() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	var at := Vector3.INF
	for box: Node in get_tree().get_nodes_in_group(&"interactable"):
		if box is Node3D and (box.name == &"PowerSwitch" or box.is_in_group(&"substation")) and (box as Node3D).global_position.distance_to(eye) < 5.0:
			at = (box as Node3D).global_position + Vector3.UP * 1.25
	if not at.is_finite():
		var nearest := 34.0
		for lamp: Node in get_tree().get_nodes_in_group(&"streetlights"):
			var foot := (lamp as Node3D).global_position
			var way := foot - eye
			var metres := Vector2(way.x, way.z).length()
			if metres > 4.0 and metres < nearest and way.normalized().dot(-camera.global_basis.z) > 0.72:
				nearest = metres
				at = foot + Vector3.UP * 2.35
	if at.is_finite():
		_EFFECTS.arc(get_tree(), at, eye)


func _reading() -> Array:
	var read: Array = [] if _env == null else [_env.tonemap_exposure, _env.ambient_light_energy, _env.fog_light_energy, _env.fog_density, _env.ambient_light_color, _mist]
	if is_instance_valid(_moon):
		read.append_array([_moon.light_energy, _moon.light_color])
	if _dome != null:
		read.append_array([_dome.sky_energy_multiplier, _dome.sky_top_color, _dome.sky_horizon_color, _dome.ground_horizon_color, _dome.ground_bottom_color, _dome.sky_cover_modulate, _dome.moon_light, _dome.star_light])
	return read


func _wake_to(seconds: float) -> void:
	var eye := smoothstep(0.40, 3.4, seconds)
	var sky := smoothstep(0.50, 4.8, seconds)
	ShadowAndRestorationRig.dawn = eye
	if _player_glow:
		_player_glow.light_energy = [GLOW_DARK, GLOW_DARK, GLOW_LIT, GLOW_FULL][_lighting_stage] * eye
	_env.tonemap_exposure = lerpf(_night[0], _day[0], eye)
	_env.ambient_light_energy = lerpf(_night[1], _day[1], sky)
	_env.fog_light_energy = lerpf(_night[2], _day[2], sky)
	_env.fog_density = lerpf(_night[3], _day[3], sky)
	_env.ambient_light_color = (_night[4] as Color).lerp(_day[4], sky)
	_mist = (_night[5] as Color).lerp(_day[5], sky)
	var at := 6
	if is_instance_valid(_moon):
		_moon.shadow_enabled = _moon_shadows_enabled(_day[6]) and (_moon.shadow_enabled or seconds > 2.0 or not LightLimiter.active_streetlights.is_empty())
		_moon.light_energy = lerpf(_night[6], _day[6], sky)
		_moon.light_color = (_night[7] as Color).lerp(_day[7], sky)
		at = 8
	# Each change of the dome redraws the ambient cube: forty steps are smooth, a step a frame is only heat.
	var town := smoothstep(ShadowAndRestorationRig.TOWN_AFTER, ShadowAndRestorationRig.TOWN_AFTER + 4.0, seconds)
	if _dome == null or absf(sky + town - _sky_sent) < 0.05:
		return
	_sky_sent = sky + town
	_dome.sky_energy_multiplier = lerpf(_night[at], _day[at], sky)
	_dome.ground_energy_multiplier = _dome.sky_energy_multiplier
	_dome.sky_top_color = (_night[at + 1] as Color).lerp(_day[at + 1], sky)
	_dome.sky_horizon_color = (_night[at + 2] as Color).lerp(_day[at + 2], sky)
	_dome.ground_horizon_color = (_night[at + 3] as Color).lerp(_day[at + 3], sky)
	_dome.ground_bottom_color = (_night[at + 4] as Color).lerp(_day[at + 4], sky)
	_dome.sky_cover_modulate = (_night[at + 5] as Color).lerp(_day[at + 5], town)
	_dome.moon_light = lerpf(_night[at + 6], _day[at + 6], sky)
	_dome.star_light = lerpf(_night[at + 7], _day[at + 7], town)


## A district entered is lit by its own stage at once. Only a stage change of the current district, the shadows setting and the weather's tick (every 45 s) applied the stage's ambient, moon and glow, so a
## travel or a step over a boundary kept the lighting of the district left for up to 45 s (CORRECTION_LOG 252). The id comes with the signal: the manager's current district may not be set yet.
func _apply_stage_of(district_id: StringName) -> void:
	if not is_inside_tree():
		return
	var dm := get_node_or_null("/root/DistrictManager")
	if dm == null or _env == null:
		return
	# The street has a trigger in its middle. Walking back over it is no arrival: a second rehearsal held the picture still for three seconds
	# while the game went on.
	if district_id == _district and is_instance_valid(_rehearsed_street) and _rehearsed_street == _street():
		return
	_override_frames = 0
	_end_wake()
	_district = district_id
	var fog := _mist
	var density := _env.fog_density
	var ambient := _env.ambient_light_color
	var moon := _moon.light_color if is_instance_valid(_moon) else Color.BLACK
	var sky := _dome.sky_top_color if _dome != null else ZENITH
	_apply_moon_bias(district_id)
	_draw_clouds(true)
	apply_for_stage(dm.get_stage(String(district_id)))
	_plan_rehearsal()
	_blend = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if _lighting_stage != DistrictData.Stage.DARK:
		_blend_from(self, ^"_mist", fog)
		_env.fog_light_color = fog
	_blend_from(_env, ^"fog_density", density)
	_blend_from(_env, ^"ambient_light_color", ambient)
	if is_instance_valid(_moon):
		_blend_from(_moon, ^"light_color", moon)
	if _dome != null:
		_blend_from(_dome, ^"sky_top_color", sky)


func _blend_from(target: Object, property: NodePath, previous: Variant) -> void:
	var destination: Variant = target.get_indexed(property)
	target.set_indexed(property, previous)
	_blend.tween_property(target, property, destination, BLEND_SECONDS)


## VISUAL_PASS W1: graphics_tier (SettingsManager, 0..3) selects a preset
## dict from visual_quality.tres (each tier, Ultra included, has its own
## preset). Runs
## before the district stage/LUT/postfx application below, which refine
## rather than replace this base — matches the wiring spec's stated order.
func _apply_graphics_tier(tier: int) -> void:
	_tier = tier
	if _wake >= 0.0:
		_wake = -1.0
		apply_for_stage(_lighting_stage)
	_sync_dark_rain()
	## G-MSAA (RELEASE_GAP_FINAL §3): the tier is applied from SettingsManager's
	## settings_changed signal, and the headless suite drives that signal on an
	## instance that is not inside a tree yet - get_viewport() is null there and the
	## bare dereference threw "Cannot call method 'set_msaa_3d' on a null value"
	## mid-apply, which also skipped the environment half of the tier. The MSAA write
	## needs a viewport; the rest of the tier only needs this node's own Environment,
	## so only the viewport write is guarded (same shape as settings_manager.gd's
	## set_render_scale/set_shadow_quality). Regression lock:
	## tools/qa_sim/viewport_write_guard.py.
	var vp := get_viewport()
	if vp != null:
		vp.msaa_3d = msaa_for_tier(tier)
	if _env == null:
		return
	var vq := load(VISUAL_QUALITY)
	if vq == null:
		return
	var names := ["low", "medium", "high", "ultra"]  # C06: ultra is its own preset (fog 0.015, particles 150%)
	var quality_name: String = names[clampi(tier, 0, names.size() - 1)]
	var p: Dictionary = vq.get_meta(quality_name, {})
	if p.is_empty():
		return
	_env.tonemap_mode = int(p.get("tonemap_mode", Environment.TONE_MAPPER_ACES)) as Environment.ToneMapper
	_tier_exposure = float(p.get("tonemap_exposure", 1.0))
	_env.tonemap_exposure = _tier_exposure * CAMERA_GAIN_BY_STAGE[_lighting_stage]
	# Keep Android Low & Medium free of full-screen HDR bloom blur passes for smooth mobile FPS.
	_env.glow_enabled = bool(p.get("glow_enabled", true)) and not (OS.has_feature("android") and tier <= 1)
	_env.glow_bloom = float(p.get("glow_bloom", _env.glow_bloom))
	_env.glow_intensity = float(p.get("glow_intensity", _env.glow_intensity))
	_env.glow_strength = float(p.get("glow_strength", _env.glow_strength))
	_env.glow_hdr_threshold = float(p.get("glow_hdr_threshold", _env.glow_hdr_threshold))
	_env.set_meta(&"tls_tier_glow_owned", true)
	_env.fog_density = float(p.get("fog_density", _env.fog_density))
	_tier_fog = _env.fog_density
	if _env.sky != null:
		_env.sky.radiance_size = Sky.RADIANCE_SIZE_32
	_env.ssao_enabled = false
	# Technique #6: Soft PCF shadow filtering on Med/High while honoring Shadows=Off on Android Low (PERF-P1-01).
	var sq := RenderingServer.SHADOW_QUALITY_HARD if (tier <= 0 and OS.has_feature("android")) else (RenderingServer.SHADOW_QUALITY_SOFT_LOW if tier <= 1 else RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
	RenderingServer.directional_soft_shadow_filter_set_quality(sq)
	RenderingServer.positional_soft_shadow_filter_set_quality(sq)
	_env.adjustment_enabled = true
	_env.adjustment_contrast = float(p.get("contrast", 1.0))
	_env.adjustment_saturation = float(p.get("saturation", 1.0))
	_apply_cinematic_night()

func _on_settings_changed(key: String, value: Variant) -> void:
	if key == "shadows":
		var dm := get_node_or_null("/root/DistrictManager")
		if dm:
			apply_for_stage(dm.get_stage(dm.current_district))
	if key != "graphics_tier":
		return
	# The first five frames re-apply the stage's lighting so late signals
	# cannot leave a district dark. A deliberate tier change is not such a
	# signal: let the tier's own density stand, or the settings gate (and
	# the player's dropdown) would see the stage floor instead.
	_override_frames = 0
	_apply_graphics_tier(int(value))
	var district_manager: Node = get_node_or_null("/root/DistrictManager")
	if district_manager != null:
		var district_id := StringName(district_manager.current_district)
		_apply_lut(district_id)
		_apply_postfx(district_id)

func _on_weather_changed(_weather: int, _name: String, _fog: float, _rain_strength: float) -> void:
	_draw_clouds(false)
	if not is_inside_tree() or _wake >= 0.0:
		return  # a waking sky ends in the same call
	var dm := get_node_or_null("/root/DistrictManager")
	if dm:
		apply_for_stage(dm.get_stage(dm.current_district))

## Игрок ищется по группе: узел зовётся то "Player", то "PlayerFPS" в зависимости
## от того, как игрок попал в сцену, и поиск по имени молча возвращал null.
func _find_player_glow() -> OmniLight3D:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return null
	return player.find_child("PlayerGlow", true, false) as OmniLight3D

## 2026-09-12 audio/visual pass: per-district color-correction LUT
## (assets/textures/luts/README.md). This is the ONE live WorldEnvironment
## (see class comment above); district_grading.gd now only tints the ground,
## its never-wired Environment branch having been removed in favour of this
## single stage/fog owner.
## Filename convention IS the district->LUT mapping, no table needed.
## Missing file (a district with no LUT yet) leaves grading off — safe
## identity fallback, never an error.
func _apply_lut(district_id: StringName) -> void:
	if _env == null:
		return
	var lut_path := "res://assets/textures/luts/lut_%s.webp" % String(district_id)
	var overlay := _find_postfx_overlay()
	if overlay != null:
		var palette := load(lut_path) as Texture2D if ResourceLoader.exists(lut_path) else null
		overlay.set_district_lut(palette)

## 2026-09-13 FINALE merge: cinematic post-fx presets per district
## (assets/textures/postfx/README.md). Bloom lands on this WorldEnvironment
## (already the one live Environment — see _apply_lut's comment above);
## vignette and grain land on the PostProcessOverlay CanvasLayer, found
## lazily the same way hud_3d.gd finds its VignetteOverlay child. A missing
## file or a district with no preset row leaves everything at its already-
## shipped default — safe identity fallback, same policy as _apply_lut.
func _load_postfx_presets() -> Dictionary:
	var path := "res://assets/textures/postfx/presets.json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary and parsed.get("districts") is Dictionary:
		return parsed["districts"]
	return {}

func _apply_postfx(district_id: StringName) -> void:
	if _env == null:
		return
	var tier := clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 3)
	var vq := load(VISUAL_QUALITY)
	var preset: Dictionary = _postfx.get(String(district_id), {})
	var bloom: Dictionary = preset.get("bloom", {})
	var names := ["low", "medium", "high", "ultra"]
	var tier_p: Dictionary = vq.get_meta(names[tier], {}) if vq != null else {}
	# Single mobile-aware renderer authority: tier preset & Android Low/Med disable win over legacy presets.json.
	var want_glow := bool(tier_p.get("glow_enabled", bloom.get("enabled", true))) and int(SettingsManager.get_setting("effects", 2)) >= 1
	if OS.has_feature("android") and tier <= 1:
		want_glow = false
	_env.glow_enabled = want_glow
	_env.glow_bloom = float(tier_p.get("glow_bloom", bloom.get("bloom", 0.052)))
	_env.glow_intensity = float(tier_p.get("glow_intensity", bloom.get("intensity", glow_intensity)))
	_env.glow_strength = float(tier_p.get("glow_strength", bloom.get("strength", 1.0)))
	_env.glow_hdr_threshold = float(tier_p.get("glow_hdr_threshold", bloom.get("hdr_threshold", 1.15)))
	_env.set_meta(&"tls_tier_glow_owned", true)
	_apply_cinematic_night()

	var overlay := _find_postfx_overlay()
	if overlay == null or not is_inside_tree():
		return
	# Preserve mid-field detail; the HUD owns the separate distress cue.
	if overlay.has_method("set_vignette_strength"):
		overlay.set_vignette_strength(0.06)
	# Leave colour separation to the brief damage pulse, never the district grade.
	var grain: Dictionary = preset.get("grain", {})
	if overlay.has_method("set_grain_intensity"):
		overlay.set_grain_intensity(clampf(float(grain.get("intensity", 0.03)), 0.0, 0.05))

func _find_postfx_overlay() -> Node:
	if is_instance_valid(_postfx_overlay):
		return _postfx_overlay
	_postfx_overlay = get_tree().root.find_child("PostProcessOverlay", true, false)
	return _postfx_overlay

func _find_we(n: Node) -> WorldEnvironment:
	if n == null: return null
	if n is WorldEnvironment: return n
	for c in n.get_children():
		var r = _find_we(c)
		if r != null: return r
	return null

func _find_moon(n: Node) -> DirectionalLight3D:
	return _find_moon_r(n, null)

func _find_moon_r(n: Node, fallback: DirectionalLight3D) -> DirectionalLight3D:
	if n == null: return fallback
	if n is DirectionalLight3D:
		if "moon" in n.name.to_lower(): return n
		if fallback == null: fallback = n
	for c in n.get_children():
		var r = _find_moon_r(c, fallback)
		if r != null and "moon" in r.name.to_lower(): return r
		if r != null: fallback = r
	return fallback

## W10: the shadow bias of the moon of the district (visual_quality.tres district_lights, key moon_bias_mult): a district whose shadows acne gets a larger one, a district whose shadows float a smaller.
func _apply_moon_bias(district_id: StringName) -> void:
	if _moon == null:
		return
	var table := load(VISUAL_QUALITY)
	var lights: Dictionary = table.get_meta("district_lights", {}) if table else {}
	var mult: float = float(lights.get(String(district_id), {}).get("moon_bias_mult", 1.0))
	_moon.shadow_bias = MOON_BIAS * mult
	_moon.shadow_normal_bias = MOON_NORMAL_BIAS * mult


func _moon_shadows_enabled(energy: float) -> bool:
	# Medium spends its shadow pass on the player beam. Contact shadows still ground props.
	return energy >= MOON_SHADOW_MIN and int(SettingsManager.get_setting("shadows", 2)) >= 2
