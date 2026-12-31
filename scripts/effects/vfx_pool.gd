extends RefCounted
## Every burst keeps its own material and quad. Recycle a parked instance
## first, then the oldest active instance. No per-shot timers or lights.

const MAX_PER_SCENE: int = 5  # 5 x (28 + 12 + 10 + 8) = 290 particles at most
const MAX_TOTAL := 24
const BLOOD := preload("res://scenes/vfx/vfx_blood.tscn")
const BLOOD_HIT := preload("res://scenes/vfx/vfx_blood_hit.tscn")
const _Traces := preload("res://scripts/effects/tracer_streak.gd")
const SPARK := preload("res://scenes/vfx/vfx_hit_spark.tscn")
const MUZZLE := preload("res://scenes/vfx/vfx_muzzle_flash.tscn")
const STROBE := preload("res://scenes/vfx/vfx_strobe.tscn")

const _CASES := preload("res://scripts/effects/shell_eject.gd")
const _AIR := preload("res://assets/shaders/vfx_haze.gdshader")
const _ARC := preload("res://assets/shaders/vfx_arc.gdshader")

## What a hit throws up, by what was hit: the look of the specks, and the dust that hangs there for half a second (none off bare metal).
const SURFACES := {
	&"metal": [&"spark", Color(0.0, 0.0, 0.0, 0.0)], &"steel": [&"spark", Color(0.0, 0.0, 0.0, 0.0)],
	&"barrel": [&"spark", Color(0.0, 0.0, 0.0, 0.0)], &"trash_can": [&"spark", Color(0.0, 0.0, 0.0, 0.0)],
	&"crate": [&"wood", Color(0.190, 0.140, 0.095, 0.30)],
}
const STONE := [&"stone", Color(0.250, 0.237, 0.220, 0.70)]
const GORE := Color(0.052, 0.0115, 0.0095, 0.82)
const GUN_SMOKE := Color(0.200, 0.205, 0.215, 0.24)

static var _bursts: Dictionary = {}
static var _traces: _Traces
static var _haze: Haze
static var _arc: Arc
static var _air: ShaderMaterial
static var _ripples: PuddleRipples


## Cycle 54 Tech #12: Lightweight pooled wet-puddle step ripples (<= 6 rings, 1 batched draw, 0 lights, 0 blackout emission).
class PuddleRipples extends MultiMeshInstance3D:
	const CAPACITY := 6
	const LIFE := 0.85
	var _ages: PackedFloat32Array = PackedFloat32Array()
	var _spots: Array[Vector3] = []
	var _next := 0

	func _init() -> void:
		name = "PuddleRipples"
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var q := PlaneMesh.new()
		q.size = Vector2(0.95, 0.95)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.72, 0.78, 0.84, 0.22)
		mat.roughness = 0.08
		mat.metallic_specular = 0.65
		mat.no_depth_test = false
		mat.cull_mode = BaseMaterial3D.CULL_BACK
		mat.vertex_color_use_as_albedo = true  # the ring fades with its colour
		var grad := Gradient.new()
		grad.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0)])
		grad.offsets = PackedFloat32Array([0.0, 0.62, 0.82, 1.0])
		var tex := GradientTexture2D.new()
		tex.width = 64
		tex.height = 64
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.gradient = grad
		mat.albedo_texture = tex
		material_override = mat
		multimesh = MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.mesh = q
		multimesh.instance_count = CAPACITY
		_ages.resize(CAPACITY)
		_spots.resize(CAPACITY)
		for i in CAPACITY:
			_ages[i] = LIFE
			_spots[i] = Vector3.ZERO
			multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			multimesh.set_instance_color(i, Color(1, 1, 1, 0))
		set_process(false)

	func emit_at(pos: Vector3) -> void:
		var slot := _next
		_next = (_next + 1) % CAPACITY
		_ages[slot] = 0.0
		_spots[slot] = pos
		set_process(true)

	func _process(delta: float) -> void:
		var any := false
		for i in CAPACITY:
			if _ages[i] < LIFE:
				_ages[i] += delta
				var t := clampf(_ages[i] / LIFE, 0.0, 1.0)
				if t >= 1.0:
					multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
					multimesh.set_instance_color(i, Color(1, 1, 1, 0))
				else:
					any = true
					var s := 0.25 + 1.05 * t
					multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s, 1.0, s)), _spots[i]))
					multimesh.set_instance_color(i, Color(1, 1, 1, (1.0 - t) * (1.0 - t)))
		if not any:
			set_process(false)


## All that hangs in the air after a shot: one MultiMesh, one draw, no work for a puff once it is born.
class Haze extends MultiMeshInstance3D:
	const CAPACITY := 28
	var _now := 0.0
	var _until := 0.0
	var _next := 0
	var _seed := 0.17

	func _init() -> void:
		name = "Haze"
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var card := QuadMesh.new()
		card.size = Vector2(2.0, 2.0)
		multimesh = MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.use_custom_data = true
		multimesh.mesh = card
		multimesh.instance_count = CAPACITY
		_forget()

	func _forget() -> void:
		for slot in CAPACITY:
			multimesh.set_instance_transform(slot, Transform3D(Basis(Vector3.ZERO, Vector3(0.0, 0.0, 0.01), Vector3(-9.0, 0.0, 0.0)), Vector3.ZERO))
		_now = 0.0
		_until = 0.0
		hide()
		set_process(false)

	## `radii` are the first and the last, `lift` the metres it climbs in a second, `fire` how much of a muzzle's light it stands in.
	func puff(at: Vector3, speed: Vector3, tint: Color, radii: Vector2, life: float, lift: float = 0.0, fire: float = 0.0) -> void:
		_seed = fposmod(_seed + 0.381966, 1.0)
		multimesh.set_instance_transform(_next, Transform3D(Basis(speed, Vector3(radii.x, radii.y, life), Vector3(_now, _seed, lift)), at))
		multimesh.set_instance_color(_next, tint)
		multimesh.set_instance_custom_data(_next, Color(fire, 0.0, 0.0, 0.0))
		_next = (_next + 1) % CAPACITY
		_until = maxf(_until, _now + life)
		custom_aabb = AABB(at - Vector3.ONE * 40.0, Vector3.ONE * 80.0)
		(material_override as ShaderMaterial).set_shader_parameter(&"now", _now)
		show()
		set_process(true)

	func _process(delta: float) -> void:
		_now += delta
		if _now > _until:
			_forget()
			return
		(material_override as ShaderMaterial).set_shader_parameter(&"now", _now)


## A relay that takes the load again: three discharges in less than half a second, their light on the street and a fall of sparks.
class Arc extends Node3D:
	const LIFE := 0.46
	## When each discharge comes and how strong it is.
	const STRIKES: Array[Vector2] = [Vector2(0.0, 1.0), Vector2(0.13, 0.72), Vector2(0.27, 1.25)]
	var _age := 9.0
	var _struck := -1
	var _card: MeshInstance3D
	var _light: SpotLight3D

	func _init() -> void:
		name = "RelayArc"
		_card = MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(2.1, 2.1)
		var plasma := ShaderMaterial.new()
		plasma.shader = _ARC
		quad.material = plasma
		_card.mesh = quad
		_card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_card.extra_cull_margin = 1.0
		add_child(_card)
		# A spot, as the lamps are: the street knows its shaders for that kind of light already (scripts/world_env_setup.gd).
		_light = SpotLight3D.new()
		_light.name = "ArcLight"
		_light.light_color = Color(0.60, 0.77, 1.0)
		_light.spot_range = 18.0
		_light.spot_angle = 80.0
		_light.spot_attenuation = 0.90
		_light.spot_angle_attenuation = 0.5
		_light.light_specular = 0.8
		_light.light_cull_mask = 1
		_light.shadow_enabled = false
		_light.visible = false
		add_child(_light)
		hide()
		set_process(false)

	func _enter_tree() -> void:
		_leave_budget.call_deferred()

	func _leave_budget() -> void:
		_light.remove_from_group(preload("res://scripts/systems/light_limiter.gd").GROUP)

	func play(at: Vector3, toward: Vector3) -> void:
		var way := toward - at
		way.y = minf(way.y, -0.35 * Vector2(way.x, way.z).length())
		global_position = at
		_light.global_transform = Transform3D(Basis.looking_at(way.normalized(), Vector3.UP if absf(way.normalized().y) < 0.99 else Vector3.RIGHT), at + way.normalized() * 0.3)
		_age = 0.0
		_struck = -1
		_light.visible = int(SettingsManager.get_setting("graphics_tier", 2)) > 0
		show()
		_burn()
		set_process(true)

	func _process(delta: float) -> void:
		_age += minf(delta, 0.05)
		if _age >= LIFE:
			stop()
			return
		_burn()

	func stop() -> void:
		_age = LIFE
		_light.light_energy = 0.0
		_light.hide()
		hide()
		set_process(false)

	func _burn() -> void:
		var heat := 0.0
		for i in STRIKES.size():
			var since := _age - STRIKES[i].x
			if since < 0.0:
				break
			heat = maxf(heat, STRIKES[i].y * exp(-since * 15.0) * (0.80 + 0.20 * sin(since * 190.0)))
			if _struck < i:
				_struck = i
				(_card.mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter(&"shot", fposmod(global_position.x + i * 0.37, 7.0))
				_sparks()
		(_card.mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter(&"heat", heat)
		_light.light_energy = heat * 4.0

	func _sparks() -> void:
		var pool := load("res://scripts/effects/vfx_pool.gd")
		pool.spawn(SPARK, global_position + Vector3.DOWN * 0.1, get_tree(), Vector3(0.0, -0.35, 0.0) - _light.global_basis.z, &"spark")
		pool.haze(get_tree()).puff(global_position, Vector3.UP * 0.4, Color(GUN_SMOKE, 0.30), Vector2(0.10, 0.62), 1.5, 0.35)


static func _ensure_traces(tree: SceneTree) -> void:
	if not is_instance_valid(_traces) or _traces.is_queued_for_deletion():
		_traces = _Traces.new()
		tree.root.add_child(_traces)


static func _create(scene: PackedScene, tree: SceneTree) -> VFXBurst:
	var total := 0
	for key: PackedScene in _bursts:
		total += _bursts[key].size()
	if total >= MAX_TOTAL:
		return null
	var node := scene.instantiate()
	if not node is VFXBurst:
		if node != null:
			node.free()
		return null
	var fx := node as VFXBurst
	fx.pooled = true
	fx.hide()
	tree.root.add_child(fx)
	fx.emitting = false
	fx.parked = true
	return fx


## The one material of all smoke and dust. The lamps of the district light it through their map (scripts/world/lamp_ground.gd).
static func air() -> ShaderMaterial:
	if _air == null:
		_air = ShaderMaterial.new()
		_air.shader = _AIR
	return _air


static func haze(tree: SceneTree) -> Haze:
	if not is_instance_valid(_haze) or _haze.is_queued_for_deletion():
		_haze = Haze.new()
		_haze.material_override = air()
		tree.root.add_child(_haze)
	return _haze


## The breath of a gun: it leaves the muzzle with the shot, stands in its light for a moment and is gone before the next aimed one.
static func smoke(tree: SceneTree, at: Vector3, along: Vector3, gun: StringName, fire: float) -> void:
	if tree == null or tree.root == null or not at.is_finite() or not along.is_finite() or int(SettingsManager.get_setting("effects", 2)) < 1:
		return
	var air_ := haze(tree)
	match gun:
		&"shotgun":
			air_.puff(at, along * 3.4 + Vector3.UP * 0.10, GUN_SMOKE, Vector2(0.050, 0.300), 0.62, 0.16, fire)
			air_.puff(at + along * 0.10, along * 5.2, Color(GUN_SMOKE, 0.20), Vector2(0.045, 0.340), 0.70, 0.12, fire)
			air_.puff(at, along * 1.5 + Vector3.UP * 0.22, Color(GUN_SMOKE, 0.18), Vector2(0.035, 0.200), 0.80, 0.20, fire * 0.7)
		&"rifle":
			air_.puff(at, along * 2.6 + Vector3.UP * 0.12, Color(GUN_SMOKE, 0.17), Vector2(0.034, 0.200), 0.46, 0.18, fire)
			air_.puff(at, along * 0.35 + Vector3.UP * 0.10, Color(GUN_SMOKE, 0.34), Vector2(0.014, 0.095), 0.70, 0.30, fire * 0.6)
		_:
			air_.puff(at, along * 2.3 + Vector3.UP * 0.10, GUN_SMOKE, Vector2(0.030, 0.185), 0.52, 0.16, fire)
			air_.puff(at, along * 0.5 + Vector3.UP * 0.14, Color(GUN_SMOKE, 0.22), Vector2(0.016, 0.105), 0.78, 0.28, fire * 0.7)


## The relay that has just closed: scripts/world_env_setup.gd calls it once for each return of the power, before the first lamp strikes.
static func arc(tree: SceneTree, at: Vector3, toward: Vector3) -> void:
	if tree == null or tree.root == null or not at.is_finite() or not toward.is_finite() or at.is_equal_approx(toward):
		return
	if bool(SettingsManager.get_setting("reduce_flash", false)):
		return
	if not is_instance_valid(_arc) or _arc.is_queued_for_deletion():
		_arc = Arc.new()
		tree.root.add_child(_arc)
	_arc.play(at, toward)


## One of everything a fight and a restoration will draw, two metres before the camera, behind the cloth of the loading picture: the driver
## builds what it needs for them now and not at the first shot. rest() puts them away before the cloth is raised.
static func rehearse(tree: SceneTree, camera: Camera3D) -> void:
	if int(SettingsManager.get_setting("effects", 2)) < 1:
		return
	var at := camera.global_position - camera.global_basis.z * 2.0
	for look: StringName in [&"spark", &"stone"]:
		spawn(SPARK, at, tree, Vector3.UP, look)
	spawn(BLOOD_HIT, at, tree, Vector3.UP)
	spawn(MUZZLE, at, tree, Vector3.UP)
	trace(tree, camera.global_position + Vector3.UP * 0.4, at, at - camera.global_basis.z, false)
	arc(tree, at, at + Vector3.DOWN)
	_CASES.eject(tree, at, -camera.global_basis.z)
	haze(tree).puff(at, Vector3.ZERO, GUN_SMOKE, Vector2(0.05, 0.05), 6.0)


static func rest() -> void:
	for scene: PackedScene in _bursts:
		for burst: Variant in _bursts[scene]:
			if is_instance_valid(burst):
				burst.emitting = false
				burst.hide()
				burst.parked = true
	if is_instance_valid(_haze):
		_haze._forget()
	if is_instance_valid(_arc):
		_arc.stop()
	if is_instance_valid(_traces):
		_traces.clear()
	_CASES.rest()


static func warm(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var reduced := bool(SettingsManager.get_setting("reduce_flash", false))
	if not reduced and int(SettingsManager.get_setting("effects", 2)) > 0:
		_ensure_traces(tree)
	for scene: PackedScene in [MUZZLE, SPARK, BLOOD_HIT, BLOOD]:
		if reduced and (scene == MUZZLE or scene == SPARK):
			continue
		var list: Array = _bursts.get_or_add(scene, [])
		while list.size() < MAX_PER_SCENE:
			var fx := _create(scene, tree)
			if fx == null:
				return
			list.append(fx)


## `look` is what the specks are (VFXBurst.LOOKS). Without one a hit spark is shreds of hide where it leaves a body, and sparks of metal
## where nothing says which way it flies: a thrown can that bursts.
static func spawn(scene: PackedScene, pos: Vector3, tree: SceneTree, direction: Vector3 = Vector3.ZERO, look: StringName = &"") -> Node3D:
	if tree == null or tree.root == null or scene == null or not pos.is_finite() or not direction.is_finite():
		return null
	if (scene == MUZZLE or scene == SPARK or scene == STROBE) and bool(SettingsManager.get_setting("reduce_flash", false)):
		return null
	if not _bursts.has(scene):
		_bursts[scene] = []
	var list: Array = _bursts[scene]
	var fx: VFXBurst
	for i in range(list.size() - 1, -1, -1):
		var burst: Variant = list[i]
		if not is_instance_valid(burst) or burst.is_queued_for_deletion():
			list.remove_at(i)
		elif burst.parked:
			fx = burst as VFXBurst
	if fx == null and list.size() >= MAX_PER_SCENE:
		fx = list[0]
	if fx == null:
		fx = _create(scene, tree)
		if fx == null:
			if list.is_empty():
				_bursts.erase(scene)
				return null
			fx = list[0]
			list.pop_front()
	else:
		list.erase(fx)
	fx.global_position = pos
	fx.reset_physics_interpolation()
	if scene == SPARK:
		fx.dress(look if look != &"" else (&"spark" if direction == Vector3.ZERO else &"hide"))
	fx.aim(direction)
	fx.show()
	fx.replay()
	list.append(fx)
	if (scene == BLOOD_HIT or scene == BLOOD) and int(SettingsManager.get_setting("effects", 2)) > 0:
		_mist(tree, pos, direction, scene == BLOOD)
	return fx


## What a round drives out of a body hangs in the rain for a moment: dark, close to black, and only seen in a light.
static func _mist(tree: SceneTree, at: Vector3, through: Vector3, death: bool) -> void:
	var air_ := haze(tree)
	var way := through.normalized()
	# A little comes back out of the wound, the rest leaves behind the body and shows round its outline.
	# The jet comes first, tight and nearly solid; the cloud behind it hangs and sinks.
	var across := way.cross(Vector3.UP)
	air_.puff(at - way * 0.05, Vector3.UP * 0.7 - way * 2.6 + across * 0.5, Color(GORE, 0.95), Vector2(0.026, 0.120), 0.26, -0.30)
	air_.puff(at - way * 0.06, Vector3.UP * 0.35 - way * 1.0 - across * 0.4, Color(GORE, 0.74), Vector2(0.045, 0.235), 0.50, -0.18)
	air_.puff(at + way * 0.30, way * 1.9 + Vector3.UP * 0.65, GORE, Vector2(0.110, 0.540), 0.70, -0.24)
	if death:
		air_.puff(at + Vector3.UP * 0.25, Vector3(0.5, 0.5, 0.3), GORE, Vector2(0.080, 0.420), 0.75, -0.18)
		air_.puff(at + Vector3.UP * 0.55, Vector3(-0.6, 0.3, -0.3), Color(GORE, 0.42), Vector2(0.070, 0.360), 0.85, -0.22)


static func trace(tree: SceneTree, eye: Vector3, start: Vector3, end: Vector3, spread: bool) -> void:
	if tree == null or tree.root == null or not start.is_finite() or not end.is_finite():
		return
	if bool(SettingsManager.get_setting("reduce_flash", false)) or int(SettingsManager.get_setting("effects", 2)) < 1:
		return
	_ensure_traces(tree)
	_traces.streak(eye, start, end, spread)


## Resolve the actual street strip (one collider can cover several surfaces).
## Monster blood remains owned by BaseMonster's perceptibility check.
static func contact(body: CollisionObject3D, shape: int, pos: Vector3, normal: Vector3) -> void:
	if not is_instance_valid(body) or not body.is_inside_tree() or bool(SettingsManager.get_setting("reduce_flash", false)):
		return
	if body.has_method("is_perceptible") and not body.call("is_perceptible"):
		return
	var tag := StringName(body.get_meta(&"surface", &""))
	if shape >= 0:
		var owner := body.shape_owner_get_owner(body.shape_find_owner(shape))
		if owner != null and owner.has_meta(&"surface"):
			tag = StringName(owner.get_meta(&"surface"))
	if body.is_in_group(&"physics_props") and "kind" in body:
		tag = body.get("kind")
	elif not body is StaticBody3D and tag == &"":
		return
	if tag in [&"grass", &"water", &"puddle", &"wood", &"dirt", &"sand"]:
		return
	var made: Array = SURFACES.get(tag, STONE)
	if spawn(SPARK, pos + normal * 0.012, body.get_tree(), normal, made[0]) == null:
		return
	var dust: Color = made[1]
	if dust.a > 0.0 and int(SettingsManager.get_setting("effects", 2)) > 0:
		var air_ := haze(body.get_tree())
		air_.puff(pos + normal * 0.04, normal * 2.6, dust, Vector2(0.045, 0.310), 0.60, 0.05)
		air_.puff(pos + normal * 0.03, normal * 0.9 + Vector3.UP * 0.25, Color(dust, dust.a * 0.75), Vector2(0.060, 0.380), 0.95, -0.05)


static func _release(scene: PackedScene) -> void:
	if not _bursts.has(scene):
		return
	for burst: Variant in _bursts[scene]:
		if is_instance_valid(burst):
			burst.emitting = false
			burst.hide()
			burst.queue_free()
	_bursts.erase(scene)


static func cancel_flashes() -> void:
	_release(MUZZLE)
	_release(SPARK)
	_release(STROBE)
	if is_instance_valid(_traces):
		_traces.set_process(false)
		_traces.hide()
		_traces.queue_free()
	_traces = null
	if is_instance_valid(_arc):
		_arc.queue_free()
	_arc = null


static func puddle_ripple(tree: SceneTree, pos: Vector3) -> void:
	if tree == null or tree.current_scene == null or bool(SettingsManager.get_setting("reduce_flash", false)):
		return
	if not is_instance_valid(_ripples) or _ripples.get_parent() != tree.current_scene:
		if is_instance_valid(_ripples):
			_ripples.queue_free()
		_ripples = PuddleRipples.new()
		tree.current_scene.add_child(_ripples)
	_ripples.emit_at(pos)

static func clear() -> void:
	cancel_flashes()
	if is_instance_valid(_ripples):
		_ripples.queue_free()
	_ripples = null
	if is_instance_valid(_haze):
		_haze.queue_free()
	_haze = null
	for scene: PackedScene in _bursts.keys():
		_release(scene)
