extends Node3D

const DETAIL := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd")
const _HARDWARE := preload("res://scripts/world/lamp_hardware.gd")
## Wave 3: the soft dusty sodium cone of the owner's main-menu reference.
const _CONE := preload("res://assets/shaders/lamp_cone.gdshader")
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

const _HEAD := preload("res://scripts/world/lamp_head.gd")
const _STRIKE := preload("res://assets/audio/menu_canon/sfx_lamp_relay_ignite.ogg")
const WARM_UP := 0.65
const STRIKE_GAP_MS := 260
const STRIKE_RANGE_SQ := 28.0 * 28.0
const _COLD_ARC := Color("#ac5220")
const _SODIUM := Color("#e8a846")
const _STAGE_GAIN := [0.0, 0.66, 0.92, 1.14]
const _SPOT_GAIN := 3.8
const _GLOW_GAIN := 1.85
const _BATCHES: Array[NodePath] = [
	^"StreetlightLampsBatched", ^"StreetlightHalosBatched", ^"StreetlightPoolsBatched",
	^"DistrictDressing/LampPools", ^"DistrictDressing/LampDetails/LampCones",
]
static var _next_strike_ms := 0
static var _strike_voice: AudioStreamPlayer3D

var _on := false
var _t: float = -1.0
var _energy_scale := 1.0
var _light_energy_mult := 1.0
var _reduce_flash := false
var _reduce_motion := false
var _stage := 0
var _before_stage := false
var _from_dark := false
var _before_heat := WARM_UP
var _powered_frame := -1
var _warm_time := WARM_UP
var _slot := -1
var _strike_delay := 0.0
var _spill := Vector2.INF
var _lane := false
var _batches: Array[MultiMesh] = []
var _poses: Array[Transform3D] = []
var _pool_slot := -1
var _pool_pose := Transform3D.IDENTITY
var _head: ShaderMaterial
@onready var _spot: SpotLight3D = $SpotLight
@onready var _glow: OmniLight3D = $Glow
var _cone: MeshInstance3D = null
var _cone_timer: float = 0.0

func _ready() -> void:
	add_to_group("streetlights")
	# Finish the photometric envelope after the bridge samples its tension state.
	process_priority = 2
	_reduce_motion = bool(SettingsManager.get_setting("reduce_ui_motion", false))
	EventBus.district_powered.connect(_on_powered)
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
		if mesh_visible:
			_head = _HEAD.make()
			lamp.material_override = _head
			_tune_head()
	if not mesh_visible and get_parent() is CityStreetProps:
		# The builder appends the anchor immediately after add_child returns.
		_slot = get_parent()._lamp_local_positions.size()
		_bind_batches.call_deferred()
	if ResourceLoader.exists("res://assets/config/visual_quality.tres"):
		var vq := load("res://assets/config/visual_quality.tres")
		var district_lights: Dictionary = vq.get_meta("district_lights", {}) if vq else {}
		var entry: Dictionary = district_lights.get(String(district_id), {})
		_light_energy_mult = float(entry.get("energy_mult", 1.0))
	EventBus.district_stage_changed.connect(_on_stage_changed)
	var dm := get_node_or_null("/root/DistrictManager")
	var st: int = dm.get_stage(district_id) if dm else -1
	_spot.shadow_caster_mask = ShadowAndRestorationRig.ALL_CASTER_LAYERS
	_glow.shadow_enabled = false
	_glow.shadow_caster_mask = 0
	# DistrictDressing already renders all the street cones as one MultiMesh.
	if mesh_visible:
		_build_cone()
	_apply_stage(st)

func _exit_tree() -> void:
	_warm_time = WARM_UP
	_batches.clear()
	_poses.clear()
	_pool_slot = -1
	if is_instance_valid(_glow) and is_instance_valid(LightGrid):
		LightGrid.unregister_light(_glow)
	if EventBus.district_powered.is_connected(_on_powered):
		EventBus.district_powered.disconnect(_on_powered)
	if EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.disconnect(_on_setting_changed)
	if EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_stage_changed)

## Wave 3: one soft sodium cone under the lamp head. It is additive and
## unshaded, so it reads as dusty air, never as a solid object.
func _build_cone() -> void:
	if _cone != null or int(SettingsManager.get_setting("graphics_tier", 2)) <= 0:
		return
	var height := clampf(_spot.position.y - 0.08, 0.5, CONE_HEIGHT)
	var mesh := CylinderMesh.new()
	mesh.top_radius = CONE_TOP_R
	mesh.bottom_radius = CONE_BOTTOM_R
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 1
	mesh.cap_top = false
	mesh.cap_bottom = false
	var mat := ShaderMaterial.new()
	mat.shader = _CONE
	mat.set_shader_parameter("cone_color", _SODIUM)
	mat.set_shader_parameter("mesh_height", height)
	mat.set_shader_parameter("intensity", 0.0)
	mesh.material = mat
	_cone = MeshInstance3D.new()
	_cone.name = "LightCone"
	_cone.mesh = mesh
	_cone.position = _spot.position - Vector3.UP * (0.02 + height * 0.5)
	_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cone.visible = false
	add_child(_cone)


func _player_near() -> bool:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return false
	return global_position.distance_to(player.global_position) <= CONE_RANGE

# Each rendered batch is laid out in pole order. Cache its original poses
# once; expanding the existing discs and cones costs no material or draw.
func _bind_batches() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	for path in _BATCHES:
		var node := get_parent().get_node_or_null(path) as MultiMeshInstance3D
		if node == null or node.multimesh == null or _slot >= node.multimesh.instance_count:
			continue
		if _slot == 0 and path == _BATCHES[0]:
			_head = node.material_override as ShaderMaterial
			_tune_head()
		if _slot == 0 and node.material_override is StandardMaterial3D:
			node.material_override.billboard_keep_scale = true
		if path == ^"StreetlightPoolsBatched":
			_pool_slot = _batches.size()
		_batches.append(node.multimesh)
		_poses.append(node.multimesh.get_instance_transform(_slot))
	if _pool_slot >= 0:
		_pool_pose = _poses[_pool_slot]
		_aim_pool()
	_draw_wave(1.0 if _on else 0.0)


# Shift only the additive pool toward the verge. Leave poles, collision
# and light transforms anchored. No transforms to recompute during fade.
func _aim_pool() -> void:
	if _pool_slot < 0:
		return
	_poses[_pool_slot] = _pool_pose
	if not _spill.is_finite():
		return
	var target := Vector3(_spill.x, global_position.y, _spill.y)
	var offset := get_parent_node_3d().to_local(target) - _pool_pose.origin
	offset.y = 0.0
	offset = offset.limit_length(2.2)
	if offset.length_squared() < 0.001:
		return
	var pose := _pool_pose
	pose.origin += offset
	pose.basis = Basis(Vector3.UP, atan2(-offset.z, offset.x)) * pose.basis
	var reach := 1.0 + 2.0 * offset.length() / CityStreetProps.POOL_SIZE_M
	pose.basis = pose.basis.scaled_local(Vector3(reach, 1.15, 1.0))
	_poses[_pool_slot] = pose


func _tune_head() -> void:
	if _head == null or not is_inside_tree():
		return
	# The authored shader also has a 37 rad/s dropout and a 97 rad/s hum.
	# Disable both independently of the normal accessibility setting.
	_head.set_shader_parameter(&"off_color", Color.BLACK)
	_head.set_shader_parameter(&"dropout_threshold", 1.0)
	_head.set_shader_parameter(&"hum_shimmer", 0.0)
	_head.set_shader_parameter(&"flicker_depth", 0.0 if _still() else 0.025)
	if _slot == 0:
		# Per-pole poses now own ignition. The legacy shared ramp would
		# replay on Continue and dim the first strike for a second.
		var props := get_parent()
		_HEAD.stop_ramp(props._lamp_ramp)
		_head.set_shader_parameter(&"lit", _HEAD.LIT_BY_STAGE[clampi(props._lamp_stage, 0, 3)])


func _draw_wave(fraction: float) -> void:
	if mesh_visible and _head != null:
		_head.set_shader_parameter(&"lit", fraction * _HEAD.LIT_BY_STAGE[_stage])
		_head.set_shader_parameter(&"energy_mult", _HEAD.ENERGY_BY_STAGE[_stage])
	# Keep a non-singular basis, including when a PARTIAL lamp is out.
	var radius := maxf(0.001, sqrt(fraction))
	for i in _batches.size():
		var pose := _poses[i]
		var scale_y := 1.0 if _batches[i].mesh is CylinderMesh else radius
		pose.basis = pose.basis.scaled_local(Vector3(radius, scale_y, radius))
		_batches[i].set_instance_transform(_slot, pose)


# A culled batched head is drawn by its MultiMesh, not by this callback.
# Keep the real ignition clock alive even if the limiter takes both slots.
func sync_process_state() -> void:
	set_process(_on and (_warm_time < WARM_UP or mesh_visible
		or (lamp_flicker and not _still() and (_spot.visible or _glow.visible))))


func _process(delta: float) -> void:
	if not _on:
		return
	if _warm_time < WARM_UP:
		var was_waiting := _warm_time < 0.0
		_warm_time = minf(_warm_time + delta, WARM_UP)
		if _warm_time < 0.0:
			return
		if was_waiting:
			_strike()
		if _still():
			_warm_time = WARM_UP
		_set_output(_filament())
		if _warm_time >= WARM_UP:
			sync_process_state()
		return
	if _cone != null:
		_cone_timer -= delta
		if _cone_timer <= 0.0:
			_cone_timer = 0.5
			_cone.visible = _player_near() and int(SettingsManager.get_setting("graphics_tier", 2)) >= 2
	if not lamp_flicker or (not mesh_visible and not _spot.visible and not _glow.visible):
		return
	var base := _energy_scale
	if not _still():
		if _t < 0.0:
			_t = float(absi(hash(position)) % 628) * 0.01
		_t += delta
		# Slow ballast drift and an occasional single sag, not a regular strobe.
		base *= 0.98 + 0.02 * sin(_t * 3.0)
		if sin(_t * 15.0) > 0.95 and sin(_t * 1.5) > 0.85:
			base *= 0.16
		if _spot.visible:
			base *= HorrorTension.get_streetlamp_flicker_multiplier()
	_spot.light_energy = base * _SPOT_GAIN * _light_energy_mult
	_glow.light_energy = base * _GLOW_GAIN * _light_energy_mult


func _filament() -> float:
	if _warm_time < 0.0:
		return 0.0
	return lerpf(0.13, 1.0, smoothstep(0.0, WARM_UP, _warm_time))


func _set_output(fraction: float) -> void:
	var color := _COLD_ARC.lerp(_SODIUM, fraction)
	var gain := fraction * _energy_scale * _light_energy_mult
	_spot.light_color = color
	_glow.light_color = color
	_spot.light_energy = gain * _SPOT_GAIN
	_glow.light_energy = gain * _GLOW_GAIN
	_draw_wave(fraction)
	if _cone != null:
		_cone.visible = fraction > 0.0 and _player_near() and int(SettingsManager.get_setting("graphics_tier", 2)) >= 2
		_cone.mesh.material.set_shader_parameter("intensity", [0.0, 0.20, 0.32, 0.44][_stage] * fraction)


func _strike() -> void:
	var now := Time.get_ticks_msec()
	if not _from_dark or now < _next_strike_ms or not GameManager.is_playing() or get_tree().paused:
		return
	if not InputService.has_player_acted() or not AudioManager.is_unlocked() or not AudioManager.has_voice_room(2):
		return
	var listener := GameManager.player as Node3D
	if not is_instance_valid(listener) or _spot.global_position.distance_squared_to(listener.global_position) > STRIKE_RANGE_SQ:
		return
	# Keep one short spatial strike even if the mixer is behind game time.
	if is_instance_valid(_strike_voice) and _strike_voice.playing and _strike_voice.stream == _STRIKE:
		return
	_strike_voice = AudioManager.play_sound_3d(_STRIKE, _spot.global_position, -11.0, &"Environment", Vector2(0.0, 0.22))
	if _strike_voice != null:
		_next_strike_ms = now + STRIKE_GAP_MS


func _still() -> bool:
	return _reduce_flash or _reduce_motion


func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "reduce_flash":
		_reduce_flash = bool(value)
	elif key == "reduce_ui_motion":
		_reduce_motion = bool(value)
	else:
		return
	if _head != null:
		_tune_head.call_deferred()
	if _still() and _on:
		_warm_time = WARM_UP
		_set_output(1.0)
	sync_process_state()


func _on_stage_changed(id: StringName, stage: int) -> void:
	if id != district_id:
		return
	_from_dark = _stage == 0 and stage > 0
	_before_stage = _on
	_before_heat = _warm_time
	_powered_frame = -1
	_strike_delay = 0.0
	_spill = Vector2.INF
	_aim_pool()
	_lane = false
	_apply_stage(stage)


func _apply_stage(stage: int) -> void:
	_set_power(stage, stage >= 2 or (stage == 1 and _in_partial_set()))


func is_powered() -> bool:
	return _on


func set_restoration_route(stage: int, powered: bool, delay: float, spill: Vector2, lane: bool) -> void:
	_strike_delay = clampf(delay, 0.05, 0.55) if stage == 1 else 0.0
	var extended := lane and stage == 1
	if _lane != extended or _spill != spill:
		_lane = extended
		_spill = spill
		_aim_pool()
		if powered and _on and _stage == stage:
			_set_power(stage, true)
			return
	set_restoration_preview(stage, powered)


func set_restoration_preview(stage: int, powered: bool) -> void:
	# Relay collection publishes a second, ordered subset in the same frame.
	# A repeat notification must neither restart nor truncate the warm-up.
	if _stage == stage and _on == (powered or force_on):
		return
	_set_power(stage, powered)
	if _powered_frame == Engine.get_process_frames():
		_ignite()


func _on_powered(id: StringName) -> void:
	if id == district_id and _powered_frame < 0:
		_powered_frame = Engine.get_process_frames()
		_ignite()


func _ignite() -> void:
	# A save refresh only emits stage_changed; never replay a restore on load.
	if not _on or not GameManager.is_playing():
		return
	if _before_stage:
		# Consecutive fast repairs must not cut off the first wave or
		# strike it again. A quiet checkpoint restore still settles.
		if _before_heat < WARM_UP:
			_warm_time = _before_heat
			_set_output(1.0 if _still() else _filament())
			sync_process_state()
		return
	var actor := GameManager.player as Node3D
	var distance := global_position.distance_to(actor.global_position) if is_instance_valid(actor) else 0.0
	var delay := 0.05 + distance * 0.009 + float(maxi(_slot, 0) % 4) * 0.012
	_warm_time = -_strike_delay if _strike_delay > 0.0 else -minf(0.55, delay)
	# A still lamp shares the staggered relay clock but never dips visually.
	if not _still():
		_set_output(0.0)
	sync_process_state()


func _in_partial_set() -> bool:
	var cell := Vector2i(int(round(global_position.x)), int(round(global_position.z)))
	return absi(hash(cell)) % 5 < 2


func _set_power(stage: int, powered: bool) -> void:
	_stage = clampi(stage, 0, 3)
	_on = powered or force_on
	_warm_time = WARM_UP
	_energy_scale = 1.0 if force_on and _stage == 0 else float(_STAGE_GAIN[_stage])
	_spot.visible = _on
	_glow.visible = _on
	# LightGrid takes a snapshot of the gameplay pool. The visual ramp must
	# not weaken that safe zone or force a grid rebuild on every frame.
	if _on:
		_spot.spot_attenuation = [1.38, 1.38, 1.10, 0.90][_stage]
		_spot.spot_angle = [46.0, 46.0, 52.0, 56.0][_stage]
		# Adjacent lit refuge cells overlap along the two longer detours.
		_glow.omni_range = 11.5 if _lane else [7.5, 7.5, 10.0, 12.0][_stage]
		_glow.light_energy = [1.2, 1.2, 2.0, 2.8][_stage] * _light_energy_mult
		LightGrid.register_light(_glow)
	else:
		LightGrid.unregister_light(_glow)
	_set_output(1.0 if _on else 0.0)
	sync_process_state()
	if _slot == 0:
		_tune_head.call_deferred()
