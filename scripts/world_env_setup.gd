extends Node

# Ночной город: темно, но геометрия обязана читаться.
#
# Раньше здесь стояли ambient 0.01 и moon 0.03 — «абсолютная тьма вне источников
# света». На практике это давало почти чёрный кадр: ни домов, ни дороги, ни
# силуэта монстра, играть было невозможно. Держим низкую, но ненулевую засветку,
# а разницу между стадиями восстановления города показываем контрастом.

@export var ambient_energy_default: float = 0.040  # = AMBIENT_DARK until the stage applies
@export var moon_energy_default: float = 0.022  # = MOON_DARK
@export var moon_rotation_deg: Vector3 = Vector3(-55.0, -35.0, 0.0)
@export var fog_density: float = 0.012
@export var glow_intensity: float = 0.08

# Стадия района: DARK — только фонарик и луна, FULL — восстановленный свет.
# Энергии ambient/луны — канон GDD.md:108-111 (DARK 0.03/0.12, STREETS 0.11/0.25,
# FULL 0.16/0.40); PARTIAL в GDD чисел не имеет и берёт DARK.
## The samples of the 3D by tier (Low, Medium, High, Ultra): off, 2x, 2x, 4x. The 4x cost 5.5 to 9 ms of the 19 ms GPU frame of the High tier on the dev iGPU (docs/PERF_PASS.md, Session 23).
const MSAA_BY_TIER: Array[Viewport.MSAA] = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X, Viewport.MSAA_4X]
const AMBIENT_DARK: float = 0.040
const AMBIENT_COLOR_DARK: Color = Color(0.0431, 0.0706, 0.1255)  # #0b1220 cold indigo dusk silhouette floor
const AMBIENT_COLOR_LIT: Color = Color(0.25, 0.33, 0.37)  # stage-2 slate-teal lift
const AMBIENT_COLOR_FULL: Color = Color(0.26, 0.34, 0.38)
const MOON_DARK: float = 0.022
const MOON_LIT: float = 0.25
const MOON_FULL: float = 0.55
const CINEMATIC_AMBIENT_BY_STAGE: Array[float] = [0.040, 0.044, 0.09, 0.14]
const TWILIGHT_FOG_SKY_AFFECT: float = 0.14
## Rain retains the same restrained fog illumination at every restoration stage.
const FOG_LIGHT_BY_STAGE: Array[float] = [0.05, 0.05, 0.30, 0.32]
## The moon casts a shadow only where it is bright enough to show one: the dark and the
## lit stages sit at 0.24 and 0.25, where the shadow is invisible and cost a quarter of the
## first district's draw calls (66 of 235, windowed perf_check_scene). Only FULL (0.55) pays.
const MOON_SHADOW_MIN: float = 0.30
# Свечение вокруг игрока: в тёмном районе его нет, с восстановлением растёт.
const GLOW_DARK: float = 0.0
const GLOW_LIT: float = 0.35
const GLOW_FULL: float = 0.7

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
var _player_glow: OmniLight3D = null
var _override_frames: int = 5
var _postfx: Dictionary = {}
var _postfx_overlay: Node = null

func _ready() -> void:
	# Run after autoloads like DistrictAtmosphere so unlit silhouette floors persist each frame.
	process_priority = 50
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
	ShadowAndRestorationRig.configure_mobile_shadows(null, _moon)
	_moon.shadow_enabled = _moon_shadows_enabled(moon_energy_default)

	# Flashlight defaults (set on player scene)
	# - spot_range = 8.0, spot_angle = 45, light_energy = 1.0, color = #c9a24a

	EventBus.settings_changed.connect(_on_settings_changed)
	EventBus.district_stage_changed.connect(_on_district_stage_changed)
	EventBus.weather_changed.connect(_on_weather_changed)
	EventBus.district_entered.connect(_apply_lut)
	EventBus.district_entered.connect(_apply_postfx)
	EventBus.district_entered.connect(_apply_stage_of)
	_player_glow = _find_player_glow()
	_boot_look()


func _exit_tree() -> void:
	if not is_instance_valid(EventBus):
		return
	if EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)
	if EventBus.district_stage_changed.is_connected(_on_district_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_district_stage_changed)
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


func _apply_cinematic_night() -> void:
	if _we == null or _env == null:
		return
	_VISUAL_THEME.apply_cinematic_night_env(_we)
	_env.ambient_light_energy = CINEMATIC_AMBIENT_BY_STAGE[_lighting_stage]
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	var restored := _lighting_stage == DistrictData.Stage.FULL
	if restored:
		_env.ambient_light_color = AMBIENT_COLOR_FULL
		_env.ambient_light_sky_contribution = 0.0
	_env.fog_light_energy = FOG_LIGHT_BY_STAGE[_lighting_stage]
	if _lighting_stage < DistrictData.Stage.STREETS:
		_apply_twilight_silhouette_floor()
	_env.adjustment_enabled = true
	# The owner's daylight brightness slider is persisted; never reset it here.
	var _sm := get_node_or_null("/root/SettingsManager")
	var _bright: float = float(_sm.get_setting("brightness", 1.0)) if _sm != null else 1.0
	_env.adjustment_brightness = clampf(_bright, 0.75, 1.65)
	_env.adjustment_contrast = 1.01 if restored else 1.04
	_env.adjustment_saturation = 1.05
	if is_inside_tree():
		var overlay := _find_postfx_overlay()
		if overlay != null:
			overlay.set_shadow_toe(_lighting_stage < DistrictData.Stage.STREETS)

## The menu-canon grade blended 46% of a near-black tint over the frame and added a
## 0.22 vignette: flat gray mud that crushed the street's dark end. Keep the split tone
## and the sodium halation, drop the lift so the wet asphalt and the lamps read clean.
func _de_mud_grade(overlay: Node) -> void:
	if overlay == null or not is_instance_valid(overlay):
		return
	var grade := overlay.find_child("CraftSodiumGradeOverlay", true, false) as ColorRect
	if grade == null or not (grade.material is ShaderMaterial):
		return
	var mat := grade.material as ShaderMaterial
	mat.set_shader_parameter("grade_strength", 0.16)
	mat.set_shader_parameter("shadow_tint", Color(0.055, 0.094, 0.129, 1.0))
	mat.set_shader_parameter("vignette_strength", 0.0)
	mat.set_shader_parameter("halation_strength", 0.20)
	mat.set_shader_parameter("contrast_lift", 1.02 if _lighting_stage == DistrictData.Stage.FULL else 1.10)
	mat.set_shader_parameter("mid_pivot", 0.22)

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
		apply_for_stage(dm.get_stage(dm.current_district))
		_apply_lut(dm.current_district)
		_apply_postfx(dm.current_district)
		_apply_moon_bias(dm.current_district)
	_apply_cinematic_night()
	if get_node_or_null("WeatherParticles") == null:
		add_child(_Weather.new())

func _process(_delta: float) -> void:
	if _override_frames > 0:
		_override_frames -= 1
		var dm := get_node_or_null("/root/DistrictManager")
		if dm:
			apply_for_stage(dm.get_stage(dm.current_district))
	if _lighting_stage < DistrictData.Stage.STREETS:
		_apply_twilight_silhouette_floor()


func _apply_twilight_silhouette_floor() -> void:
	if _env == null:
		return
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = AMBIENT_COLOR_DARK
	_env.ambient_light_energy = CINEMATIC_AMBIENT_BY_STAGE[clampi(_lighting_stage, 0, 1)]
	_env.ambient_light_sky_contribution = 0.0
	# Only the sky shader receives the horizon lift. Exclude its radiance
	# from ambient diffuse and specular to retain black alleys and dry tar.
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_env.background_energy_multiplier = 10.5
	_env.fog_light_color = AMBIENT_COLOR_DARK
	_env.fog_light_energy = 0.08 if _lighting_stage == 0 else FOG_LIGHT_BY_STAGE[1]
	var tier: int = int(SettingsManager.get_setting("graphics_tier", 2)) if get_node_or_null("/root/SettingsManager") != null else 2
	_env.fog_sky_affect = TWILIGHT_FOG_SKY_AFFECT if tier > 0 else 0.12


func apply_for_stage(stage: int) -> void:
	if _env == null:
		return
	_lighting_stage = clampi(stage, 0, CINEMATIC_AMBIENT_BY_STAGE.size() - 1)
	var ambient_color: Color
	var moon_energy: float
	var glow_energy: float
	match stage:
		0, 1:
			ambient_color = AMBIENT_COLOR_DARK
			moon_energy = MOON_DARK
			glow_energy = GLOW_DARK
		2:
			ambient_color = AMBIENT_COLOR_LIT
			moon_energy = MOON_LIT
			glow_energy = GLOW_LIT
		_:
			ambient_color = AMBIENT_COLOR_FULL
			moon_energy = MOON_FULL
			glow_energy = GLOW_FULL
	_env.ambient_light_color = ambient_color
	# The ambient energy follows the stage here, not only in _apply_cinematic_night: that
	# one returns early when the WorldEnvironment node is absent, which left every stage at
	# the same 0.06 and made a district look lit the same in DARK and FULL.
	_env.ambient_light_energy = CINEMATIC_AMBIENT_BY_STAGE[clampi(stage, 0, CINEMATIC_AMBIENT_BY_STAGE.size() - 1)]
	_env.fog_light_energy = FOG_LIGHT_BY_STAGE[clampi(stage, 0, FOG_LIGHT_BY_STAGE.size() - 1)]
	_apply_menu_canon_fog(stage)
	if _moon:
		_moon.light_energy = moon_energy
		_moon.shadow_enabled = _moon_shadows_enabled(moon_energy)
	if _player_glow:
		_player_glow.light_energy = glow_energy
	_apply_cinematic_night()


## Wave 3: the cold slate-teal mist of the owner's main-menu reference
## (#142126) and its per-stage density. The stage table above still owns the
## ambient energy and the fog light, so the lighting gates keep their numbers.
func _apply_menu_canon_fog(_stage: int) -> void:
	_apply_menu_canon_fog_color()
	if _env == null:
		return
	var id := StringName(DistrictManager.current_district)
	var plan := DistrictArchitect11.blueprint(id)
	# The tier owns the density (settings-persist and the dropdown read it); the district
	# keeps its signature through the fog colour and the lighting plan below.
	_env.fog_density = _tier_fog
	_env.fog_light_color = Color(0.18, 0.26, 0.29)
	# The moon can already be gone when a stage change lands after a scene
	# swap; the fog tint still applies, the light colour simply has no target.
	if _moon != null and is_instance_valid(_moon):
		var raw_moon: Color = Color(plan.ambient_hex).lightened(0.32)
		_moon.light_color = Color(0.72 * 0.78 + raw_moon.r * 0.22, 0.77 * 0.78 + raw_moon.g * 0.22, 0.80 * 0.78 + raw_moon.b * 0.22, 1.0)


## The mist's colour and sky contribution are safe to reapply at any time;
## the density floor is not. A graphics-tier switch must keep the table's
## own density (0.012 Low, 0.015 Ultra): settings-persist and LOOK1 prove
## that the dropdown really reaches the live Environment. The stage floor
## is applied at boot and on stage/district changes instead, so the menu
## canon still owns the look whenever the world actually changes.
func _apply_menu_canon_fog_color() -> void:
	if _env == null:
		return
	if _lighting_stage < DistrictData.Stage.STREETS:
		_apply_twilight_silhouette_floor()
		return
	_env.fog_light_color = Color(0.18, 0.26, 0.29)
	# The Low tier keeps its own thin sky (the preset's 0.1); above it the mist
	# carries the whole sky, which is what makes the reference read as night air.
	if int(SettingsManager.get_setting("graphics_tier", 2)) > 0:
		_env.fog_sky_affect = 0.85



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
	apply_for_stage(stage)
	# The curb and asphalt share a single light cue with the restored lamps.
	for street: Node in get_tree().get_nodes_in_group(&"street_builder"):
		if not street.is_queued_for_deletion() and street.get("district_id") == _id:
			preload("res://scripts/art/pbr_sets.gd").dress_street(street, stage)

## A district entered is lit by its own stage at once. Only a stage change of the current district, the shadows setting and the weather's tick (every 45 s) applied the stage's ambient, moon and glow, so a
## travel or a step over a boundary kept the lighting of the district left for up to 45 s (CORRECTION_LOG 252). The id comes with the signal: the manager's current district may not be set yet.
func _apply_stage_of(district_id: StringName) -> void:
	if not is_inside_tree():
		return
	var dm := get_node_or_null("/root/DistrictManager")
	_apply_moon_bias(district_id)
	if dm != null:
		apply_for_stage(dm.get_stage(String(district_id)))

## VISUAL_PASS W1: graphics_tier (SettingsManager, 0..3) selects a preset
## dict from visual_quality.tres (each tier, Ultra included, has its own
## preset). Runs
## before the district stage/LUT/postfx application below, which refine
## rather than replace this base — matches the wiring spec's stated order.
func _apply_graphics_tier(tier: int) -> void:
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
		vp.msaa_3d = MSAA_BY_TIER[clampi(tier, 0, MSAA_BY_TIER.size() - 1)]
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
	_env.tonemap_exposure = float(p.get("tonemap_exposure", 1.0))
	_env.glow_enabled = bool(p.get("glow_enabled", true))
	_env.glow_bloom = float(p.get("glow_bloom", _env.glow_bloom))
	_env.glow_intensity = float(p.get("glow_intensity", _env.glow_intensity))
	_env.glow_strength = float(p.get("glow_strength", _env.glow_strength))
	_env.glow_hdr_threshold = float(p.get("glow_hdr_threshold", _env.glow_hdr_threshold))
	_env.fog_density = float(p.get("fog_density", _env.fog_density))
	_tier_fog = _env.fog_density
	_env.fog_sky_affect = float(p.get("fog_sky_affect", _env.fog_sky_affect))
	# The tier table owns fog_density on a switch (settings-persist / LOOK1
	# read the exact numbers); the menu-canon stage floor is applied by
	# apply_for_stage() at boot and on world changes. Only the mist's colour
	# is refreshed here so it survives a settings change.
	_apply_menu_canon_fog_color()
	_env.ssao_enabled = bool(p.get("ssao_enabled", false)) and RenderingServer.get_current_rendering_method() == "forward_plus"
	_env.adjustment_enabled = true
	_env.adjustment_contrast = float(p.get("contrast", 1.0))
	_env.adjustment_saturation = float(p.get("saturation", 1.0))
	_apply_cinematic_night()
	# The cinematic theme writes its own flat mist; the tier's density is the one the
	# settings gate and the dropdown read, so it is restored after the theme.
	_env.fog_density = _tier_fog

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

func _on_weather_changed(_weather: int, _name: String, _fog: float, _rain: float) -> void:
	if not is_inside_tree():
		return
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
## vignette/chroma/grain land on the PostProcessOverlay CanvasLayer, found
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
	var preset: Dictionary = _postfx.get(String(district_id), {})
	var bloom: Dictionary = preset.get("bloom", {})
	_env.glow_enabled = bool(bloom.get("enabled", true))
	_env.glow_bloom = float(bloom.get("bloom", 0.1))
	_env.glow_intensity = float(bloom.get("intensity", glow_intensity))
	_env.glow_strength = float(bloom.get("strength", 1.0))
	_env.glow_hdr_threshold = float(bloom.get("hdr_threshold", 1.0))
	_apply_cinematic_night()

	var overlay := _find_postfx_overlay()
	if overlay == null or not is_inside_tree():
		return
	# A restrained screen-edge vignette: 0.0 was the flat gray frame that buried the
	# street, 0.55 was too heavy; 0.18 keeps the edges and the street both readable.
	if overlay.has_method("set_vignette_strength"):
		overlay.set_vignette_strength(0.18)
	var chroma: Dictionary = preset.get("chroma", {})
	if overlay.has_method("set_chroma_amount"):
		overlay.set_chroma_amount(float(chroma.get("amount_px_1080p", 0.0)))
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
