extends Node3D
## A manhole cover in the street (docs/DISTRICT_SIGNATURES.md): a round iron plate flush with the road that the footsteps ring on (surface
## "metal", read by footstep_system.gd from the shape's metadata) and a thin column of steam that rises from it in a loop. The cover stands
## COVER_LIFT above the road top, so a ray down from the player's foot meets it before the road.

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
const RADIUS: float = 0.425
const THICKNESS: float = 0.04
const ROAD_TOP: float = 0.06  # StreetBuilder.TILE_THICKNESS 0.1 around y 0.01
const COVER_LIFT: float = 0.01
const IRON := Color("#2a3340")
const STEAM_TEXTURE := preload("res://assets/textures/fx/smoke_puff.webp")
const STEAM_AMOUNT: int = 14
const STEAM_COLOR := Color(0.72, 0.76, 0.80, 0.15)

@export var open_well: bool = false
var well_materials: Dictionary = {}
var _occupant: CharacterBody3D
var _home: String = ""
var _cap: StaticBody3D
var _exit_at := Vector3.ZERO
var _in_tunnel := false
var _spent: bool = false
var _opened_dynamically: bool = false
const RESCUE_SECONDS := 6.0
const DROP_SEC := 0.48
const ASCENT_SEC := 1.68
const STEP_SEC := 0.56
const MAX_DROP_STEP_M := 0.21
var _drop_time := -1.0
var _drop_start := Vector3.ZERO
var _drop_end := Vector3.ZERO
var _drop_yaw_from := 0.0
var _drop_yaw_to := 0.0
var _drop_restore_move := true
var _climb_time := -1.0
var _climb_start := Vector3.ZERO
var _restore_move := false
var _bob := false
var _last_rung := -1
var _stash_frame := -1
var _rescue_remaining: float = 0.0
static var _warning_posts: MultiMesh
static var _cover_mesh: CylinderMesh
static var _collar_mesh: TorusMesh
const BOTTOM := -3.2
# The player root is the 1.6m capsule center, so its feet need another 0.8m.
const WELL_FLOOR := BOTTOM - 0.8
const CUTOUT := preload("res://scripts/world/well_ground_cutout.gd")

class WellInteraction extends Node3D:
	var stash: bool = false
	func _ready() -> void:
		add_to_group(&"interactable")
	func can_interact() -> bool:
		if not is_inside_tree() or is_queued_for_deletion():
			return false
		var well := get_parent()
		return well._climb_time < 0.0 and well._can_act() and (not stash or not well._spent)
	func interact(player: Node = null) -> bool:
		var well := get_parent()
		if not can_interact() or (player != null and player != well._occupant):
			return false
		if stash:
			well._claim_stash()
			return well._spent
		well._climb_out()
		return well._climb_time >= 0.0
	func interact_prompt() -> String:
		return LocalizationManager.t("WELL_STASH" if stash else "WELL_CLIMB")

func open_well_permanently() -> void:
	if get_node_or_null("ShaftWalls") != null:
		open_well = true
		return
	open_well = true
	_opened_dynamically = true
	# Direct opens (including a restored shaft) must not leave a false
	# floor over the ladder. The director can animate this same plate.
	var plate := get_node_or_null(^"IronPlate") as MeshInstance3D
	if plate != null:
		plate.position = ManholeAmbushDirector.LID_REST
		plate.rotation_degrees = ManholeAmbushDirector.LID_ANGLE
	var cover := get_node_or_null("Cover") as StaticBody3D
	if cover != null:
		cover.collision_layer = 0
		cover.collision_mask = 0
		cover.queue_free()
	var steam := get_node_or_null("Steam") as GPUParticles3D
	if steam != null:
		steam.emitting = false
		steam.visible = false
	_build_well()
	if is_inside_tree():
		call_deferred("_carve_ground")

func _ready() -> void:
	_home = DistrictManager.current_district
	_drop_time = -1.0
	set_physics_process(false)
	if name in [&"Manhole1", &"Manhole2"] and ManholeAmbushDirector.place_roadside_well(self):
		_mark_hazard()
	if open_well:
		_build_well()
		call_deferred("_carve_ground")
		return
	var body := StaticBody3D.new()
	body.name = "Cover"
	add_child(body)
	var shape := CollisionShape3D.new()
	var disc := CylinderShape3D.new()
	disc.radius = RADIUS
	disc.height = THICKNESS
	shape.shape = disc
	shape.position.y = ROAD_TOP + COVER_LIFT - THICKNESS * 0.5
	shape.set_meta(&"surface", &"metal")
	body.add_child(shape)
	var plate := MeshInstance3D.new()
	plate.name = "IronPlate"
	# Individual transforms still rattle/open; all districts reuse the same iron.
	if _cover_mesh == null:
		_cover_mesh = CylinderMesh.new()
		_cover_mesh.top_radius = RADIUS
		_cover_mesh.bottom_radius = RADIUS
		_cover_mesh.height = THICKNESS
		_cover_mesh.radial_segments = 32
		_cover_mesh.rings = 1
		_cover_mesh.material = _make_cast_iron_cover_material()
	plate.mesh = _cover_mesh
	plate.position.y = ROAD_TOP + COVER_LIFT - THICKNESS * 0.5
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plate)
	if _collar_mesh == null:
		_collar_mesh = TorusMesh.new()
		_collar_mesh.inner_radius = RADIUS
		_collar_mesh.outer_radius = RADIUS + 0.06
		_collar_mesh.rings = 32
		_collar_mesh.ring_segments = 8
		_collar_mesh.material = _cover_mesh.material
	var collar := MeshInstance3D.new()
	collar.mesh = _collar_mesh
	collar.position.y = ROAD_TOP - 0.016
	collar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	collar.visibility_range_end = 25.0
	add_child(collar)
	add_child(_steam())

## Two amber cones with reflective bands, shared geometry and one draw call.
func _mark_hazard() -> void:
	if _warning_posts == null:
		var bands := Gradient.new()
		bands.offsets = PackedFloat32Array([0.0, 0.24, 0.43, 1.0])
		var amber := Color("#dd892e")
		bands.colors = PackedColorArray([amber, Color("#f6e6be"), amber, amber])
		bands.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
		var texture := GradientTexture2D.new()
		texture.width = 2
		texture.height = 16
		texture.gradient = bands
		texture.fill_to = Vector2.DOWN
		var material := StandardMaterial3D.new()
		material.roughness = 0.54
		material.albedo_texture = texture
		material.albedo_color = Color(0.50, 0.47, 0.43)  # years of road dirt; clean paint burned out white in the torch
		var cone := CylinderMesh.new()
		cone.top_radius = 0.045
		cone.bottom_radius = 0.23
		cone.height = 0.68
		cone.radial_segments = 8
		cone.rings = 0
		cone.material = material
		_warning_posts = MultiMesh.new()
		_warning_posts.transform_format = MultiMesh.TRANSFORM_3D
		_warning_posts.mesh = cone
		_warning_posts.instance_count = 2
		for i in 2:
			var z := -1.45 if i == 0 else 1.45
			_warning_posts.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, ROAD_TOP + 0.34, z)))
	var markers := MultiMeshInstance3D.new()
	markers.name = "HazardMarkers"
	markers.multimesh = _warning_posts
	# Reflectors remain visible well beyond the approach and trigger radius.
	if int(SettingsManager.get_setting("graphics_tier", 2)) <= 2:
		markers.visibility_range_end = 32.0
		markers.visibility_range_end_margin = 2.0
	markers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(markers)

func _steam() -> GPUParticles3D:
	var steam := GPUParticles3D.new()
	steam.name = "Steam"
	steam.amount = STEAM_AMOUNT
	steam.lifetime = 3.0
	steam.preprocess = 3.0
	steam.position.y = ROAD_TOP + COVER_LIFT
	steam.visibility_aabb = AABB(Vector3(-2.0, 0.0, -2.0), Vector3(4.0, 5.0, 4.0))
	var mat := ParticleProcessMaterial.new()
	mat.direction = Vector3.UP
	mat.spread = 7.0
	mat.initial_velocity_min = 0.5
	mat.initial_velocity_max = 0.9
	mat.gravity = Vector3(0.0, 0.05, 0.0)
	mat.scale_min = 0.25
	mat.scale_max = 0.6
	mat.color = STEAM_COLOR
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	fade.add_point(0.27, Color(1.0, 1.0, 1.0, 0.82))
	fade.add_point(0.63, Color(1.0, 1.0, 1.0, 0.35))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	mat.color_ramp = ramp
	steam.process_material = mat
	var quad := QuadMesh.new()
	quad.size = Vector2(0.72, 1.45)
	var quad_mat := StandardMaterial3D.new()
	quad_mat.roughness = 1.0
	quad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad_mat.vertex_color_use_as_albedo = true
	quad_mat.albedo_texture = STEAM_TEXTURE
	quad_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	quad_mat.billboard_keep_scale = true
	quad_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	quad_mat.distance_fade_min_distance = 0.95
	quad_mat.distance_fade_max_distance = 2.8
	quad.material = quad_mat
	steam.draw_pass_1 = quad
	return steam

static func _make_cast_iron_cover_material() -> StandardMaterial3D:
	var iron := StandardMaterial3D.new()
	# Iron under years of road film, not ice: seen low, a bright metal is all sky, and the lid lay in the grass like a plate.
	iron.albedo_color = Color(0.40, 0.43, 0.43)
	iron.metallic = 0.08
	iron.metallic_specular = 0.22
	iron.roughness = 0.52
	# The cap of a cylinder takes a quarter of the picture: spread it over the whole cast disc, rim to rim.
	iron.uv1_scale = Vector3(1.6, 1.6, 1.0)
	iron.uv1_offset = Vector3(0.1, 0.3, 0.0)
	var alb := "res://assets/textures/pbr/manhole_cast_iron_albedo.webp"
	var nrm := "res://assets/textures/pbr/manhole_cast_iron_normal.webp"
	var rgh := "res://assets/textures/pbr/manhole_cast_iron_rough.webp"
	if ResourceLoader.exists(alb):
		iron.albedo_texture = load(alb) as Texture2D
	if ResourceLoader.exists(nrm):
		iron.normal_enabled = true
		iron.normal_texture = load(nrm) as Texture2D
		iron.normal_scale = 1.15
	if ResourceLoader.exists(rgh):
		iron.roughness = 1.0
		iron.roughness_texture = load(rgh) as Texture2D
	return iron

static func make_well_materials() -> Dictionary:
	var brick := StandardMaterial3D.new()
	brick.roughness = 0.93
	var sets := preload("res://scripts/world/pbr_sets.gd")
	# VIS-P2-02: Use 1024px mortared brick instead of smudgy 256px well_brick streaks.
	sets.apply(brick, "painted_brick")
	if brick.albedo_texture == null:
		sets.apply(brick, "cracked_concrete")
	brick.albedo_color = Color(0.28, 0.25, 0.23)
	brick.uv1_scale = Vector3.ONE * 0.85
	var iron := StandardMaterial3D.new()
	sets.apply(iron, "manhole_cast_iron")
	iron.albedo_color = Color(0.26, 0.30, 0.29)
	iron.metallic = 0.52
	iron.roughness = 0.54
	iron.uv1_scale = Vector3.ONE * 1.1
	# VIS-P2-02 / P2-A3-08: Separate matte weathered-steel material for ladder rails/rungs (no cast-iron disc pattern).
	var steel := StandardMaterial3D.new()
	sets.apply(steel, "rusted_metal")
	steel.albedo_color = Color(0.30, 0.31, 0.30)
	steel.metallic = 0.38
	steel.metallic_specular = 0.22
	steel.roughness = 0.68
	steel.uv1_scale = Vector3(1.8, 1.8, 1.8)
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.008, 0.013, 0.013)
	water.roughness = 0.34
	water.metallic = 0.06
	if ResourceLoader.exists("res://assets/textures/pbr/cracked_concrete_normal.webp"):
		water.normal_enabled = true
		water.normal_texture = load("res://assets/textures/pbr/cracked_concrete_normal.webp") as Texture2D
		water.normal_scale = 0.22
		water.uv1_triplanar = true
		water.uv1_scale = Vector3.ONE * 0.9
	return {&"brick": brick, &"iron": iron, &"steel": steel, &"water": water}

func _build_well() -> void:
	add_to_group(&"open_well")
	if well_materials.is_empty():
		well_materials = make_well_materials()
	var batch := NativePbrEnterableBuilder._MeshBatcher.new()
	var walls := StaticBody3D.new()
	walls.name = "ShaftWalls"
	add_child(walls)
	for index in 24:
		var angle := TAU * float(index) / 24.0
		var direction := Vector3(sin(angle), 0.0, cos(angle))
		var brick_rotation_degrees := Vector3(0.0, rad_to_deg(angle), 0.0)
		var wall_at := direction * (RADIUS + 0.08) + Vector3(0, -1.98, 0)
		var wall_size := Vector3(0.16, 4.04, 0.16)
		batch.add_box(&"brick", wall_at, wall_size, brick_rotation_degrees)
		_box(walls, wall_at, wall_size, angle)
		# Extend the collar under the asphalt past every corner of the square cut.
		var rim_at := direction * (RADIUS + 0.10) + Vector3(0, ROAD_TOP - 0.025, 0)
		var rim_size := Vector3(0.17, 0.06, 0.20)
		batch.add_box(&"iron", rim_at, rim_size, brick_rotation_degrees)
		_box(walls, rim_at, rim_size, angle)
	if not _opened_dynamically:
		batch.add_cyl(&"iron", Vector3(0.95, ROAD_TOP + THICKNESS * 0.5, 0.0), RADIUS, RADIUS, THICKNESS)
	batch.add_cyl(&"water", Vector3(0, WELL_FLOOR + 0.015, 0), RADIUS, RADIUS, 0.035)
	for x in [-0.165, 0.165]:
		batch.add_box(&"steel", Vector3(x, -1.98, 0.36), Vector3(0.036, 4.0, 0.042))
	for index in 14:
		var ry := WELL_FLOOR + 0.18 + index * 0.3
		# Chamfered steel rung profile (core bar + narrower worn grip tread).
		batch.add_box(&"steel", Vector3(0, ry, 0.34), Vector3(0.36, 0.024, 0.024), Vector3(45.0, 0.0, 0.0))
		batch.add_box(&"steel", Vector3(0, ry + 0.010, 0.34), Vector3(0.33, 0.010, 0.030))
	batch.add_box(&"steel", Vector3(-0.12, WELL_FLOOR + 0.12, -0.30), Vector3(0.19, 0.24, 0.11))
	var shadows: Array[StringName] = []
	batch.commit_all(self, well_materials, shadows, {})
	_box(walls, Vector3(0, WELL_FLOOR - 0.1, 0), Vector3(1.04, 0.2, 1.04))
	_cap = StaticBody3D.new()
	_cap.name = "EnemyFloor"
	_cap.add_to_group(&"well_enemy_cap")
	add_child(_cap)
	_box(_cap, Vector3(0, ROAD_TOP - 0.12, 0), Vector3(0.89, 0.16, 0.89))
	var trigger := Area3D.new()
	trigger.name = "FallTrigger"
	trigger.collision_layer = 0
	trigger.collision_mask = 1
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = RADIUS - 0.30  # The player capsule supplies the remaining 30 cm.
	# Cover the shaft as well as its mouth, including a restored below-grade player.
	cylinder.height = 1.15 - WELL_FLOOR
	shape.shape = cylinder
	shape.position.y = (1.15 + WELL_FLOOR) * 0.5
	trigger.add_child(shape)
	add_child(trigger)
	trigger.body_entered.connect(_on_well_body)
	var ladder := WellInteraction.new()
	ladder.name = "Ladder"
	ladder.position = Vector3(0, BOTTOM + 0.8, 0.32)
	add_child(ladder)
	var stash := WellInteraction.new()
	stash.stash = true
	stash.name = "Stash"
	stash.position = Vector3(-0.12, WELL_FLOOR + 0.4, -0.30)
	add_child(stash)
	_spent = ProgressTracker.is_loot_taken(_stash_key())

func _carve_ground() -> void:
	if is_inside_tree():
		CUTOUT.carve(self)

func _box(body: StaticBody3D, at: Vector3, size: Vector3, angle: float = 0.0) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	shape.rotation.y = angle
	shape.set_meta(&"surface", &"metal" if body == _cap else &"concrete")
	body.add_child(shape)

func _on_well_body(body: Node3D) -> void:
	if body is CharacterBody3D and _Guard.live(self, body):
		_deferred_fall.call_deferred(body.get_instance_id())

func _deferred_fall(actor_id: int) -> void:
	var actor := instance_from_id(actor_id) as CharacterBody3D
	if actor != null:
		_fall_in(actor)

func _fall_in(player: CharacterBody3D) -> void:
	if not _Guard.live(self, player) or _home != DistrictManager.current_district:
		return
	if is_instance_valid(_occupant) or not is_instance_valid(_cap) or player.get("_in_hiding") == true:
		return
	var local := to_local(player.global_position)
	if Vector2(local.x, local.z).length_squared() > RADIUS * RADIUS or local.y > 2.1 or local.y < WELL_FLOOR - 0.8:
		return
	_exit_at = _safe_exit(player)
	if not _exit_at.is_finite():
		# With every route blocked, the cap remains solid for the player too.
		return
	_occupant = player
	player.add_collision_exception_with(_cap)
	player.set_meta("well_exit_position", _exit_at)
	# P1-A3-06: Continuous controlled 0.48s drop with smoothstep velocity cap (<= 0.21 m/tick) & smooth yaw turn.
	_drop_start = player.global_position
	_drop_end = global_position + Vector3(0, BOTTOM, 0)
	_drop_yaw_from = player.global_rotation.y
	_drop_yaw_to = global_rotation.y + PI  # face to face with the ladder
	_drop_restore_move = player.can_move
	player.can_move = false
	player.velocity = Vector3.ZERO
	player.set_meta("inside_well", true)
	var quiet_drop := bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false))
	_drop_time = 0.0 if player.is_physics_processing() and not quiet_drop else -1.0
	if _drop_time < 0.0:
		player.global_position = _drop_end
		player.global_rotation.y = _drop_yaw_to
		player.can_move = _drop_restore_move
		player.reset_physics_interpolation()
	_rescue_remaining = RESCUE_SECONDS
	set_physics_process(true)
	if not InputService.jump_requested.is_connected(_request_climb):
		InputService.jump_requested.connect(_request_climb)
	InputService.interact_requested.connect(_escape_if_unfocused)
	EventBus.player_died.connect(_release_shaft)
	player.tree_exiting.connect(_release_shaft, CONNECT_ONE_SHOT)
	EventBus.game_state_changed.connect(_on_state_changed)
	EventBus.district_entered.connect(_on_district_entered)
	player.mark_spawn_as_grounded(_exit_at)
	player.take_damage(12.0)
	# Damage can synchronously end the run (or an input listener may climb).
	if not is_instance_valid(_occupant) or not bool(player.get_meta(&"inside_well", false)) or player.hp <= 0:
		_release_shaft()
		return
	var quiet := bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_flash", false))
	if not quiet and not SettingsManager.get_setting("reduce_camera_motion", false):
		player.apply_recoil(0.06)
	_play_well_sound("sfx_well_splash_fall.ogg", "step_puddle.ogg")
	# Reuse the spatial buses. Adding a second reverb to SFX would also
	# wash the menus and leave an effect behind on an interrupted climb.
	AudioManager.enter_reverb_zone(&"tunnel")
	_in_tunnel = true

func _can_act() -> bool:
	return _home == DistrictManager.current_district and _Guard.live(self, _occupant, true)

func _request_climb() -> void:
	if not UIManager.is_hud_blocked():
		_climb_out()


func _escape_if_unfocused() -> void:
	# The scanner owns the stash and the ladder. When facing bare brick,
	# Interact backs out too; never spend a stash press twice.
	if _stash_frame == Engine.get_process_frames() or not _can_act() or UIManager.is_hud_blocked():
		return
	var scan := _occupant.get_node_or_null(^"Interactor") as Interactor
	if scan == null or scan._find_best() == null:
		_climb_out()

func _on_state_changed(_state: int) -> void:
	if not GameManager.is_playing() and not GameManager.is_paused():
		_release_shaft()

func _on_district_entered(id: StringName) -> void:
	if String(id) != _home:
		_release_shaft()

func _physics_process(delta: float) -> void:
	if GameManager.is_paused() or get_tree().paused:
		return
	if not _can_act():
		_release_shaft()
		return
	if _drop_time >= 0.0:
		_drop_time += delta
		var dt := clampf(_drop_time / DROP_SEC, 0.0, 1.0)
		var ease_t := dt * dt * (3.0 - 2.0 * dt)
		var target_pos := _drop_start.lerp(_drop_end, ease_t)
		var step := target_pos - _occupant.global_position
		if step.length() > MAX_DROP_STEP_M:
			target_pos = _occupant.global_position + step.normalized() * MAX_DROP_STEP_M
		_occupant.global_position = target_pos
		_occupant.global_rotation.y = lerp_angle(_drop_yaw_from, _drop_yaw_to, ease_t)
		if dt >= 1.0 and _occupant.global_position.distance_to(_drop_end) <= 0.01:
			_occupant.global_position = _drop_end
			_occupant.global_rotation.y = _drop_yaw_to
			_drop_time = -1.0
			_occupant.can_move = _drop_restore_move
			_occupant.reset_physics_interpolation()
		return
	if _climb_time >= 0.0:
		_advance_climb(delta)
		return
	var offset := _occupant.global_position - global_position
	if offset.y < WELL_FLOOR - 0.1 or Vector2(offset.x, offset.z).length_squared() > 2.25:
		_climb_out()
		return
	_rescue_remaining -= delta
	# No aiming, interaction ray or jump height is required to escape. A player
	# who misses the ladder starts climbing after six playing seconds.
	if _rescue_remaining <= 0.0 or (Input.is_action_just_pressed(&"jump") and not UIManager.is_hud_blocked()):
		_climb_out()

func _disarm_rescue() -> void:
	_drop_time = -1.0
	set_physics_process(false)
	_rescue_remaining = 0.0
	if InputService.interact_requested.is_connected(_escape_if_unfocused):
		InputService.interact_requested.disconnect(_escape_if_unfocused)
	if EventBus.player_died.is_connected(_release_shaft):
		EventBus.player_died.disconnect(_release_shaft)
	if is_instance_valid(_occupant) and _occupant.tree_exiting.is_connected(_release_shaft):
		_occupant.tree_exiting.disconnect(_release_shaft)
	if EventBus.game_state_changed.is_connected(_on_state_changed):
		EventBus.game_state_changed.disconnect(_on_state_changed)
	if EventBus.district_entered.is_connected(_on_district_entered):
		EventBus.district_entered.disconnect(_on_district_entered)
	if is_instance_valid(InputService) and InputService.jump_requested.is_connected(_request_climb):
		InputService.jump_requested.disconnect(_request_climb)

func _climb_out() -> void:
	if _climb_time >= 0.0 or not _can_act():
		return
	var destination := _safe_exit(_occupant)
	if not destination.is_finite():
		# A moving prop may have closed the route since entry. Keep the
		# previous safe checkpoint and retry without crossing the blocker.
		_rescue_remaining = 0.5
		return
	_exit_at = destination
	_occupant.set_meta(&"well_exit_position", _exit_at)
	_climb_start = _occupant.global_position
	if _drop_time >= 0.0:
		_restore_move = _drop_restore_move
		_drop_time = -1.0
	else:
		_restore_move = _occupant.can_move
	_occupant.can_move = false
	_occupant.velocity = Vector3.ZERO
	_bob = not SettingsManager.get_setting("reduce_camera_motion", false) and not SettingsManager.get_setting("reduce_ui_motion", false)
	_last_rung = -1
	_climb_time = 0.0
	_play_well_sound("sfx_well_climb_ladder.ogg", "step_puddle.ogg", &"Footsteps")
	# An externally stepped actor has no movement clock. Resolve its final
	# pose synchronously, keeping the active player's physics path continuous.
	if not _occupant.is_physics_processing():
		_advance_climb(ASCENT_SEC + STEP_SEC)

func _advance_climb(delta: float) -> void:
	_climb_time += delta
	var player := _occupant
	var rim := global_position
	rim.y = maxf(global_position.y + 1.02, _exit_at.y + 0.10)
	if _climb_time < ASCENT_SEC:
		var ascent := _climb_time / ASCENT_SEC
		var pose := _climb_start.lerp(rim, ascent)
		if _bob:
			pose.y += 0.027 * sin(ascent * TAU * 7.0)
			# Subtle rhythmic ladder-rung sway & pitch nod matching visible rung grips.
			player.rotation.z = 0.018 * sin(ascent * TAU * 4.0)
		# AUD-P1-05: Progress-timed rung contacts spread across the full 1.68s climb.
		var rung := int(floorf(ascent * 5.0))
		if rung > _last_rung and rung >= 1 and rung <= 4:
			_last_rung = rung
			_play_well_sound("sfx_well_climb_ladder.ogg", "step_clank.ogg", &"Footsteps", 0.90 + 0.06 * float(rung % 3), -12.0)
		player.global_position = pose
		return
	player.rotation.z = 0.0
	var step := smoothstep(0.0, STEP_SEC, _climb_time - ASCENT_SEC)
	var landing := rim.lerp(_exit_at, step)
	landing.y += 0.075 * sin(PI * step)
	player.global_position = landing
	if _climb_time < ASCENT_SEC + STEP_SEC:
		return
	_play_well_sound("sfx_manhole_knock_metal.ogg", "step_concrete.ogg", &"Footsteps", 0.94, -13.0)
	player.can_move = _restore_move
	_climb_time = -1.0
	_disarm_rescue()
	_occupant = null
	player.velocity = Vector3.ZERO
	player.mark_spawn_as_grounded(_exit_at)
	player.set_meta("inside_well", false)
	player.remove_meta("well_exit_position")
	# Back on the street the lid is solid again: the pass-through was for the shaft only.
	if is_instance_valid(_cap):
		player.remove_collision_exception_with(_cap)
	player.grant_iframes(1.5)
	_Guard.pulse(player)
	_clear_acoustics()

func _safe_exit(player: CharacterBody3D) -> Vector3:
	var space := get_world_3d().direct_space_state
	var best := Vector3.INF
	var best_clearance := -1.0
	var bounds := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(StringName(_home))) - Vector2.ONE * 0.55
	var wells := get_tree().get_nodes_in_group(&"open_well")
	var mobs := get_tree().get_nodes_in_group(&"monsters")
	var shape := CapsuleShape3D.new()
	shape.radius = 0.36
	shape.height = 1.6
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	query.exclude = [player.get_rid()]
	var ray := PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3.DOWN, 1, query.exclude)
	# Two staggered rings keep the step local even in a crowded district.
	for index in 16:
		var angle := TAU * ((index % 8) + (0.5 if index >= 8 else 0.0)) / 8.0
		var radius := 2.05 if index < 8 else 2.60
		var candidate := global_position + Vector3(sin(angle) * radius, 0.0, cos(angle) * radius)
		if not candidate.is_finite() or absf(candidate.x) > bounds.x or absf(candidate.z) > bounds.y:
			continue
		if not _clear_of_shafts(candidate, wells):
			continue
		candidate.y = global_position.y + 2.0
		ray.from = candidate
		ray.to = candidate - Vector3.UP * 2.6
		var ground := space.intersect_ray(ray)
		if ground.is_empty() or ground.normal.y < 0.75 or ground.position.y > global_position.y + 0.45:
			continue
		if ground.collider.is_in_group(&"well_enemy_cap"):
			continue
		candidate.y = ground.position.y + 0.86
		query.transform = Transform3D(Basis.IDENTITY, candidate)
		if not space.intersect_shape(query, 1).is_empty():
			continue
		# A clear destination alone does not guarantee a clear step over the lip.
		var rim := global_position
		rim.y = maxf(global_position.y + 1.02, candidate.y + 0.10)
		query.transform = Transform3D(Basis.IDENTITY, rim)
		query.motion = candidate - rim
		var sweep := space.cast_motion(query)
		query.motion = Vector3.ZERO
		if sweep[0] < 1.0:
			continue
		var clearance := 100.0
		for enemy: Node3D in mobs:
			if enemy.is_visible_in_tree() and not enemy.is_queued_for_deletion():
				clearance = minf(clearance, enemy.global_position.distance_squared_to(candidate))
		if clearance > best_clearance:
			best_clearance = clearance
			best = candidate
			if clearance >= 36.0:
				return best
	return best

func _clear_of_shafts(at: Vector3, wells: Array[Node]) -> bool:
	for well: Node3D in wells:
		var diff := at - well.global_position
		if Vector2(diff.x, diff.z).length_squared() < 4.0:
			return false
	return true


func _stash_key() -> String:
	return _home + ":well:" + String(name)

func _claim_stash() -> void:
	_stash_frame = Engine.get_process_frames()
	if _climb_time >= 0.0 or _spent or not _can_act() or ProgressTracker.is_loot_taken(_stash_key()):
		return
	_spent = true
	# Persist the key before pickup listeners can checkpoint the new inventory.
	var mark := ProgressTracker.mark_loot_taken.bind(_stash_key())
	if not InventoryManager.exchange({}, {&"battery": 1, &"medkit": 1}, -1, true, mark):
		_spent = false
		return
	_Guard.pickup(_occupant, true)
	CoinWallet.add(25)
	ProgressTracker.unlock_doc("doc_engineer_warning")
	SaveSystem.autosave()

func _play_well_sound(filename: String, fallback: String, bus: StringName = &"Environment", pitch: float = 1.0, vol_db: float = -8.0) -> void:
	# AUD-P1-04: Route shaft audio onto spatial Environment/Footsteps buses (never dry UI).
	var path := "res://assets/audio/sfx/interact/" + filename
	if not ResourceLoader.exists(path):
		path = "res://assets/audio/sfx/" + fallback
	if ResourceLoader.exists(path):
		var stream := load(path) as AudioStream
		if stream != null and is_instance_valid(AudioManager):
			AudioManager.play_sound_3d(stream, global_position, vol_db, bus, Vector2.ZERO, pitch)

func _clear_acoustics() -> void:
	if _in_tunnel and is_instance_valid(AudioManager) and AudioManager.is_inside_tree():
		AudioManager.exit_reverb_zone(&"tunnel")
	_in_tunnel = false

func _exit_tree() -> void:
	_release_shaft()

func _release_shaft() -> void:
	if _drop_time >= 0.0:
		if is_instance_valid(_occupant):
			_occupant.can_move = _drop_restore_move
		_drop_time = -1.0
	if _climb_time >= 0.0:
		if is_instance_valid(_occupant):
			_occupant.can_move = _restore_move
		_climb_time = -1.0
	_clear_acoustics()
	_disarm_rescue()
	if not is_instance_valid(_occupant):
		_occupant = null
		return
	# The physics world and the cap are being dismantled. Use the previously
	# checked exit only if the player is still in this shaft; never raycast here.
	var player := _occupant
	_occupant = null
	var offset := Vector3.ZERO
	if is_inside_tree() and player.is_inside_tree():
		offset = player.global_position - global_position
	if offset.y < 1.2 and Vector2(offset.x, offset.z).length_squared() < 2.25:
		player.global_position = _exit_at
		player.reset_physics_interpolation()
		player.velocity = Vector3.ZERO
		player.mark_spawn_as_grounded(_exit_at)
	player.set_meta(&"inside_well", false)
	if player.has_meta(&"well_exit_position"):
		player.remove_meta(&"well_exit_position")
	if is_instance_valid(_cap):
		player.remove_collision_exception_with(_cap)
