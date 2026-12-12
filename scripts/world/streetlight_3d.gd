extends Node3D

const DETAIL := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd")
const _HARDWARE := preload("res://scripts/world/lamp_hardware.gd")
## Wave 3: the soft dusty sodium cone of the owner's main-menu reference.
const _CONE := preload("res://shaders/streetlight_cone_craft.gdshader")
const CONE_HEIGHT: float = 5.2
const CONE_TOP_R: float = 0.087
const CONE_BOTTOM_R: float = 1.033
## Only the lamps near the player draw their cone, so the perf budget keeps
## its room for the street itself.
const CONE_RANGE: float = 34.0

@export var district_id: StringName = &"test_zone"
@export var force_on: bool = false
@export var lamp_flicker: bool = true
## FINAL PERFECTION P3: street_props.gd batches every lamp's Pole+Lamp mesh
## into two shared MultiMeshInstance3D (their material/transform never
## change per-instance - only the lights below do), so a district's own
## Pole/Lamp copies would just double-draw the same geometry. Lights and
## LightArea stay per-instance (can't be MultiMesh'd; they weren't the
## draw-call problem - see docs/SESSION_REPORT_FINAL_PERFECTION.md).
@export var mesh_visible: bool = true

var _on: bool = false
## The flicker clock, negative until the first lit frame: it then starts at a phase of the lamp's own place, so the lamps of a street do not dip together (they all started at 0: the whole street pulsed by
## 15 % and fell to a fifth of its light six times a second, and two frames of one view differed by up to 20 %, the "drift" of Session 28).
var _t: float = -1.0
## PARTIAL (stage 1) lamps run weaker; _process multiplies this into the
## flicker so a stage-1 lamp reads dimmer than a STREETS lamp, not just
## on/off. 1.0 at STREETS/FULL.
var _energy_scale: float = 1.0
## VISUAL_PASS.md W10/§3: per-district light punch (fog districts read
## brighter through the murk, hospital/police stay dim per canon). 1.0 if
## the district has no entry or the config resource is missing.
var _light_energy_mult: float = 1.0
## QA_SWARM_FINDINGS.md P1 (accessibility): every lit lamp in every district
## dipped into a sharp ~6Hz flicker with no accessibility gate at all - only
## a per-instance scene export existed, nothing player-facing. Read once
## here, then kept live by the settings signal (also while paused).
var _reduce_flash: bool = false
var _cone: MeshInstance3D = null
var _cone_timer: float = 0.0

func _ready() -> void:
	add_to_group("streetlights")
	_reduce_flash = SettingsManager != null and bool(SettingsManager.get_setting("reduce_flash", false))
	EventBus.settings_changed.connect(_on_setting_changed)
	var pole := get_node_or_null("Pole")
	var lamp := get_node_or_null("Lamp")
	if pole is MeshInstance3D:
		(pole as MeshInstance3D).mesh = _HARDWARE.pole_mesh()
		(pole as MeshInstance3D).material_override = _HARDWARE.material()
	if pole: pole.visible = mesh_visible
	if lamp is MeshInstance3D:
		lamp.mesh = DETAIL.module(&"lens")
		lamp.visible = mesh_visible
	if lamp is MeshInstance3D and mesh_visible: lamp.material_override = preload("res://scripts/world/lamp_head.gd").shared()  # W4: a head that stands alone flickers like the batched ones
	if ResourceLoader.exists("res://assets/config/visual_quality.tres"):
		var vq := load("res://assets/config/visual_quality.tres")
		var district_lights: Dictionary = vq.get_meta("district_lights", {}) if vq else {}
		var entry: Dictionary = district_lights.get(String(district_id), {})
		_light_energy_mult = float(entry.get("energy_mult", 1.0))
	EventBus.district_stage_changed.connect(_on_stage_changed)
	var dm := get_node_or_null("/root/DistrictManager")
	var st: int = dm.get_stage(district_id) if dm else -1
	var spot_node := get_node_or_null("SpotLight") as SpotLight3D
	if spot_node != null:
		spot_node.shadow_caster_mask = ShadowAndRestorationRig.ALL_CASTER_LAYERS
	var glow_node := get_node_or_null("Glow") as OmniLight3D
	if glow_node != null:
		glow_node.shadow_enabled = false
		glow_node.shadow_caster_mask = 0
	# DistrictDressing already renders all the street cones as one MultiMesh.
	if mesh_visible:
		_build_cone()
	_apply_stage(st)

func _exit_tree() -> void:
	if EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.disconnect(_on_setting_changed)
	if EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_stage_changed)

## Wave 3: one soft sodium cone under the lamp head. It is additive and
## unshaded, so it reads as dusty air, never as a solid object.
func _build_cone() -> void:
	if _cone != null or int(SettingsManager.get_setting("graphics_tier", 2)) <= 0:
		return
	var mesh := CylinderMesh.new()
	mesh.top_radius = CONE_TOP_R
	mesh.bottom_radius = CONE_BOTTOM_R
	mesh.height = CONE_HEIGHT
	mesh.radial_segments = 12
	mesh.rings = 1
	var mat := ShaderMaterial.new()
	mat.shader = _CONE
	mat.set_shader_parameter("cone_color", MenuCanonAtmosphereDirector.SODIUM_KEY_COLOR)
	mat.set_shader_parameter("intensity", 0.045)
	mesh.material = mat
	_cone = MeshInstance3D.new()
	_cone.name = "LightCone"
	_cone.mesh = mesh
	_cone.position = Vector3(0.0, -CONE_HEIGHT * 0.5 + 0.35, 0.0)
	_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cone.visible = false
	add_child(_cone)


func _player_near() -> bool:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return false
	return global_position.distance_to(player.global_position) <= CONE_RANGE

func _process(delta: float) -> void:
	if _cone != null:
		_cone_timer -= delta
		if _cone_timer <= 0.0:
			_cone_timer = 0.5
			_cone.visible = _on and _player_near() and int(SettingsManager.get_setting("graphics_tier", 2)) >= 2
	if not _on or not lamp_flicker:
		return
	if _t < 0.0:
		_t = float(absi(hash(Vector2i(roundi(global_position.x), roundi(global_position.z)))) % 628) / 100.0
	_t += delta
	var spot: SpotLight3D = $SpotLight
	var glow: OmniLight3D = $Glow
	var base: float = (0.85 + sin(_t * 12.0) * 0.15) * _energy_scale
	# v10 N065: a dip 2.4 times a second (it was 5.9: a strobe, and GAMEFEEL_SPEC bans more than three a second)
	if not _reduce_flash and sin(_t * 15.0) > 0.95:
		# 0.16, not 0.2: at 0.2 the dip landed on exactly 0.6 of the spot's energy, the
		# value the LAMP3 gate counts a dip at, so a dip was invisible to it and to the eye.
		base = 0.16 * _energy_scale
	spot.light_energy = base * 3.0 * _light_energy_mult
	glow.light_energy = base * 1.7 * _light_energy_mult

func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "reduce_flash":
		_reduce_flash = bool(value)

func _on_stage_changed(id: StringName, stage: int) -> void:
	if id == district_id:
		_apply_stage(stage)

## GDD §4.2: PARTIAL = "часть фонарей" — a deterministic ~40% subset of a
## district's lamps lights at stage 1, dimmer and with a tighter pool than
## STREETS, so PARTIAL is visually distinct from both DARK (all off) and
## STREETS (all on).
func _apply_stage(stage: int) -> void:
	var partial_lit: bool = stage == 1 and _in_partial_set()
	_on = stage >= 2 or partial_lit or force_on
	_energy_scale = 0.55 if (partial_lit and stage < 2 and not force_on) else 1.0
	_update_light(stage)

func is_powered() -> bool:
	return _on

func set_restoration_preview(stage: int, powered: bool) -> void:
	_on = powered or force_on
	_energy_scale = 0.55 if stage == 1 else 1.0
	_update_light(stage)


func _in_partial_set() -> bool:
	var cell := Vector2i(int(round(global_position.x)), int(round(global_position.z)))
	return abs(hash(cell)) % 5 < 2

func _update_light(stage: int = -1) -> void:
	var spot: SpotLight3D = $SpotLight
	var glow: OmniLight3D = $Glow
	spot.visible = _on
	glow.visible = _on
	if _on and stage >= 3:
		spot.light_energy = 9.5 * _light_energy_mult
		spot.spot_attenuation = 0.90
		spot.spot_angle = 56.0
		glow.light_energy = 2.8 * _light_energy_mult
		glow.omni_range = 12.0
	elif _on and stage >= 2:
		spot.light_energy = 7.2 * _light_energy_mult
		spot.spot_attenuation = 1.15
		spot.spot_angle = 52.0
		glow.light_energy = 2.0 * _light_energy_mult
		glow.omni_range = 10.0
	elif _on:
		# PARTIAL — tighter, warmer pool
		spot.light_energy = 4.6 * _light_energy_mult
		spot.spot_attenuation = 1.45
		spot.spot_angle = 46.0
		glow.light_energy = 1.2 * _light_energy_mult
		glow.omni_range = 7.5
	else:
		spot.light_energy = 0.0  # a lamp that is out gives no light: the LightLimiter leaves such a light off, whatever slot it would hold
		glow.light_energy = 0.0
	# Wave 3: every lamp burns the owner's sodium #d4a94e, never a white bulb.
	MenuCanonAtmosphereDirector.apply_streetlight_canon(spot, spot.light_energy)
	MenuCanonAtmosphereDirector.apply_streetlight_canon(glow, glow.light_energy)
	if _cone != null and not _on:
		_cone.visible = false
	# the stealth math asks the light grid whether the player stands in a lit pool (base_monster.gd _sight_ranges)
	if _on:
		LightGrid.register_light(glow)
	else:
		LightGrid.unregister_light(glow)
