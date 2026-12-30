extends Node
## Reuse the player's existing Dust and the four pooled street emitters.
## Dust in the light (docs/VFX_BUDGET.md): EMITTERS pooled
## emitters of EMITTER_AMOUNT motes each are moved under the nearest lit lamps every SCAN_SEC; a lamp that is out (a dark district) or farther than
## RANGE_M has none. A child of the district's StreetProps, so a rebuilt district takes it with it. The Effects setting at Low draws none.

const EMITTERS: int = 4
const EMITTER_AMOUNT: int = 6
const RANGE_M: float = 28.0
const SCAN_SEC: float = 1.0
const BEAM_DROP_M: float = 2.2  # the middle of the beam under the lamp head
const BEAM_BOX := Vector3(0.72, 1.2, 0.72)  # half sizes
## Visual overhaul v2: a soft radial sodium mote with alpha=0 at the border,
## so a lamp beam no longer shows the square edge of the old dust sprite.
## EMITTERS * EMITTER_AMOUNT = 24 particles, far below the VFX 500 budget.
const MOTE_TEXTURE := preload("res://assets/textures/visual_v2/fx_sodium_mote_soft_128.webp")
const MOTE_COLOR := Color(0.96, 0.79, 0.49, 0.18)

const TORCH_AMOUNT: int = 16
const TORCH_DEPTH: float = 2.35
const TORCH_BOX := Vector3(0.16, 0.12, 0.62)
const TORCH_DRIFT: float = 0.055

var _player: Node
var _torch: SpotLight3D
var _dust: GPUParticles3D
var _enabled: bool = false
var _share: float = 0.0
var _emitters: Array[GPUParticles3D] = []
var _timer: float = 0.0

func _ready() -> void:
	EventBus.settings_changed.connect(_settings_changed)
	_sync_quality()
	add_child(preload("res://scripts/effects/em_ash_motes.gd").new())

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_settings_changed):
		EventBus.settings_changed.disconnect(_settings_changed)

func _settings_changed(key: String, _value: Variant) -> void:
	if key in ["graphics_tier", "effects", "reduce_ui_motion", "reduce_camera_motion", "reduce_flash"]:
		_sync_quality()

func _sync_quality() -> void:
	var tier := int(SettingsManager.get_setting("graphics_tier", 2))
	_enabled = tier > 0 and int(SettingsManager.get_setting("effects", 2)) > 0
	for key in ["reduce_ui_motion", "reduce_camera_motion", "reduce_flash"]:
		if bool(SettingsManager.get_setting(key, false)):
			_enabled = false
	_share = 0.5 if tier == 1 else 1.0
	if _enabled and _emitters.is_empty():
		_build_pool()
	for emitter: GPUParticles3D in _emitters:
		emitter.visibility_range_end = 16.0 if tier <= 1 else 20.0
	refresh()

func _build_pool() -> void:
	for i in EMITTERS:
		var emitter := GPUParticles3D.new()
		emitter.name = "Motes%d" % i
		emitter.amount = EMITTER_AMOUNT
		emitter.lifetime = 6.0
		emitter.preprocess = 3.0
		emitter.emitting = false
		emitter.local_coords = true
		emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		emitter.visibility_aabb = AABB(Vector3(-4.0, -4.0, -4.0), Vector3(8.0, 8.0, 8.0))
		var mat := ParticleProcessMaterial.new()
		mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		mat.emission_box_extents = BEAM_BOX
		mat.direction = Vector3.UP
		mat.spread = 180.0
		mat.initial_velocity_min = 0.02
		mat.initial_velocity_max = 0.055
		mat.gravity = Vector3.ZERO
		mat.scale_min = 0.025
		mat.scale_max = 0.035
		mat.color = MOTE_COLOR
		emitter.process_material = mat
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		var quad_mat := StandardMaterial3D.new()
		quad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		quad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		quad_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		quad_mat.disable_fog = true  # fog on an additive quad lights its whole square, not just the glow
		quad_mat.vertex_color_use_as_albedo = true
		quad_mat.albedo_texture = MOTE_TEXTURE
		quad_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		quad_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		quad_mat.distance_fade_min_distance = 0.35
		quad_mat.distance_fade_max_distance = 1.45
		quad_mat.billboard_keep_scale = true  # a billboard drops the scale of a particle unless it keeps it: the motes were the 1 m of their quad, smudges about a lamp
		quad.material = quad_mat
		emitter.draw_pass_1 = quad
		add_child(emitter)
		_emitters.append(emitter)

func _bind_torch() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var dust := player.get_node_or_null(^"ModelPivot/FlashlightPivot/Dust") as GPUParticles3D
	if dust == null or dust == _dust:
		return
	var process := dust.process_material as ParticleProcessMaterial
	var quad := dust.draw_pass_1 as QuadMesh
	if process == null or quad == null or not quad.material is StandardMaterial3D:
		return
	_player = player
	_dust = dust
	_torch = dust.get_node_or_null(^"../Flashlight") as SpotLight3D
	# SettingsManager rescales from this base, not the old scene's 60.
	dust.set_meta(&"tier_base_amount", TORCH_AMOUNT)
	dust.amount = TORCH_AMOUNT
	dust.local_coords = true
	dust.position = Vector3.FORWARD * TORCH_DEPTH
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = TORCH_BOX
	process.direction = Vector3.UP
	process.spread = 140.0
	process.initial_velocity_min = 0.018
	process.initial_velocity_max = TORCH_DRIFT
	process.scale_min = 0.052
	process.scale_max = 0.082
	process.color = Color(1.0, 0.89, 0.72, 0.20)
	var surface := quad.material as StandardMaterial3D
	surface.albedo_color = Color.WHITE
	surface.albedo_texture = MOTE_TEXTURE
	surface.vertex_color_use_as_albedo = true
	surface.disable_fog = true
	surface.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	surface.billboard_keep_scale = true
	if _enabled:
		dust.restart()

func _sync_torch() -> void:
	if not is_instance_valid(_player) or not is_instance_valid(_dust) or not is_instance_valid(_torch):
		return
	# Even at full drift, 0.20 m radial + 0.083 m travel + 0.01 m
	# sprite fits a 11-degree cone at the near end (1.647 m).
	var active := _enabled and _torch.is_visible_in_tree() and _torch.light_energy > 0.01
	active = active and _torch.spot_angle >= 11.0 and _torch.spot_range >= 3.1
	active = active and bool(_player.get(&"enable_dust")) and bool(_player.get(&"flashlight_enabled"))
	# Player owns emitting and rewrites it each physics tick. Hide live
	# particles immediately as well, instead of waiting out their lifetime.
	if _dust.visible != active:
		_dust.visible = active
		_dust.speed_scale = 1.0 if active else 0.0
	var share := _share if active else 0.0
	if _dust.amount_ratio != share:
		_dust.amount_ratio = share

func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		refresh()
	else:
		_sync_torch()

## The lit lamps within RANGE_M, nearest first, at most EMITTERS of them: their beam centres.
func beams() -> Array[Vector3]:
	var found: Array[Vector3] = []
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null or not _enabled:
		return found
	var lit: Array[Node3D] = []
	for lamp: Node in get_tree().get_nodes_in_group("streetlights"):
		var node := lamp as Node3D
		if node != null and bool(node.get("_on")) and node.global_position.distance_to(player.global_position) <= RANGE_M:
			lit.append(node)
	lit.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.distance_squared_to(player.global_position) < b.global_position.distance_squared_to(player.global_position))
	for lamp: Node3D in lit.slice(0, EMITTERS):
		var head := lamp.get_node_or_null("SpotLight") as Node3D
		found.append((head.global_position if head != null else lamp.global_position + Vector3.UP * 4.2) - Vector3.UP * BEAM_DROP_M)
	return found

func refresh() -> void:
	_timer = SCAN_SEC
	_bind_torch()
	_sync_torch()
	var spots: Array[Vector3] = beams()
	for i in _emitters.size():
		var emitter: GPUParticles3D = _emitters[i]
		emitter.visible = i < spots.size()
		emitter.emitting = emitter.visible
		if i < spots.size():
			emitter.global_position = spots[i]
