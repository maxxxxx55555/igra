class_name ShadowAndRestorationRig
extends RefCounted

## Configures real-time shadows within mobile limits (<= 4 dynamic lights) while ensuring
## BOTH default Layer 1 props (cars, fences, crates, trees, monster heads/limbs) AND
## explicit world receiver layers receive moonlight & flashlight illumination cleanly.
## Shadow casting stays restricted to ALL_CASTER_LAYERS so small clutter costs 0 shadow passes.

const WORLD_CASTER_LAYER := 1 << 15
const LOCAL_RECEIVER_LAYER := 1 << 14
const MOON_RECEIVER_LAYER := 1 << 13
const STREET_CASTER_LAYER := 1 << 12
const ALL_CASTER_LAYERS := WORLD_CASTER_LAYER | STREET_CASTER_LAYER


static func configure_mobile_shadows(flashlight: SpotLight3D, key_moon: DirectionalLight3D, primary_lamp: Light3D = null) -> void:
	if flashlight != null and is_instance_valid(flashlight):
		flashlight.shadow_enabled = true
		flashlight.shadow_caster_mask = ALL_CASTER_LAYERS
		flashlight.light_cull_mask = 1 | LOCAL_RECEIVER_LAYER
		flashlight.shadow_bias = 0.035
		flashlight.shadow_normal_bias = 1.4
		flashlight.shadow_blur = 1.5
		flashlight.light_color = Color("#ffe2b0")
		flashlight.spot_range = 22.0
		flashlight.spot_angle = 38.0
		flashlight.spot_attenuation = 0.42
		flashlight.spot_angle_attenuation = 0.78
	if key_moon != null and is_instance_valid(key_moon):
		key_moon.shadow_enabled = true
		key_moon.shadow_caster_mask = ALL_CASTER_LAYERS
		key_moon.light_cull_mask = 1 | MOON_RECEIVER_LAYER
		key_moon.shadow_bias = 0.05
		key_moon.shadow_normal_bias = 1.6
		key_moon.shadow_blur = 2.0
		key_moon.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		key_moon.directional_shadow_max_distance = 13.0
		key_moon.shadow_opacity = 0.72
	if primary_lamp != null and is_instance_valid(primary_lamp):
		primary_lamp.shadow_enabled = false
		primary_lamp.shadow_caster_mask = 0
		primary_lamp.light_cull_mask = 1 | LOCAL_RECEIVER_LAYER


# Sort once on a restoration edge, never as the player walks. Use the same
# order for STREETS, so earning the fourth relay cannot extinguish the first.
static func _ordered(lamps: Array, focus: Vector2, ahead: Vector2, lane: PackedVector2Array, shade: Rect2, marked: Dictionary) -> Array:
	var scores := {}
	var nearest: Node3D
	var chain: Node3D
	var best := Vector3.INF
	var next := Vector3.INF
	for candidate: Variant in lamps:
		if not is_instance_valid(candidate) or not candidate is Node3D:
			continue
		var lamp := candidate as Node3D
		var world: Vector3 = lamp.global_position if lamp.is_inside_tree() else lamp.position
		var at := Vector2(world.x, world.z)
		var distance := focus.distance_to(at)
		var blocked := shade.has_point(at)
		var lane_target := Vector2.INF
		var lane_dist := 81.0
		for i in range(1, lane.size()):
			var foot := Geometry2D.get_closest_point_to_segment(at, lane[i - 1], lane[i])
			if at.distance_squared_to(foot) <= lane_dist:
				lane_target = foot
				lane_dist = at.distance_squared_to(foot)
		# Physical tie-break by position, independent of SceneTree insertion.
		var score := distance + 0.45 * at.distance_to(ahead)
		if blocked:
			score += 1000.0
		elif lane_target.is_finite():
			score -= 300.0
			marked[lamp] = lane[0] if at.distance_squared_to(lane[0]) <= 81.0 else lane_target
		scores[lamp] = Vector3(score, at.x, at.y)
		var proximity := Vector3(distance, at.x, at.y)
		if not blocked and proximity < best:
			best = proximity
			nearest = lamp
	for lamp: Node in scores:
		if lamp == nearest:
			continue
		var entry: Vector3 = scores[lamp]
		var at := Vector2(entry.y, entry.z)
		if shade.has_point(at):
			continue
		var gap := at.distance_to(ahead)
		if (ahead - focus).dot(at - focus) < 0.0:
			gap += 200.0
		var lead := Vector3(gap, at.x, at.y)
		if lead < next:
			next = lead
			chain = lamp
	if nearest != null:
		scores[nearest] = Vector3(-600.0, 0.0, 0.0)
	if chain != null:
		scores[chain] = Vector3(-500.0, 0.0, 0.0)
	var order := scores.keys()
	order.sort_custom(func(a: Node, b: Node) -> bool:
		return scores[a] < scores[b])
	return order


## The light comes back as a wave that runs out from the relay. Seconds after the switch closes: an arc at the contacts, the lamps down the
## street one after another, the windows behind them, and last the town on the horizon. A loaded save stands lit at once.
const FIRST_LAMP := 0.45
const WAVE_SPEED := 15.0  # metres of street in a second
const LAST_LAMP := 4.4
const WINDOWS_AFTER := 1.1
const TOWN_AFTER := 3.0
const DAWN_SEC := 8.5
## How far the picture has woken, 0 to 1: scripts/world_env_setup.gd turns it. What the player holds brightens with the street, not with the switch.
static var dawn := 1.0
static var dusk_stage := 0


## The entry of a table by power stage, on its way from the stage before while the street still wakes.
static func waking(by_stage: Array, stage: int) -> float:
	var goal := float(by_stage[stage])
	return goal if dawn >= 1.0 else lerpf(float(by_stage[mini(dusk_stage, stage)]), goal, dawn)


## When a lamp `metres` from the relay strikes. `roll`, 0 to 1, keeps two neighbours from striking as one.
static func lamp_delay(metres: float, roll: float) -> float:
	return minf(FIRST_LAMP + metres / WAVE_SPEED, LAST_LAMP) + 0.16 * roll


static func apply_restoration_stage(stage_0_to_3: int, streetlamps: Array, world_env: WorldEnvironment,
		focus_pos: Vector3 = Vector3.INF, forward: Vector3 = Vector3.ZERO,
		lane: PackedVector2Array = PackedVector2Array(), shade: Rect2 = Rect2()) -> float:
	var s: int = clampi(stage_0_to_3, 0, 3)
	var lit_fraction: float = [0.0, 0.42, 0.76, 1.0][s]
	var lamps: Array = streetlamps
	var ranked := focus_pos.is_finite() and s > 0
	var aim := Vector2.ZERO
	var marked := {}
	if ranked:
		var focus := Vector2(focus_pos.x, focus_pos.z)
		aim = focus + Vector2(forward.x, forward.z).normalized() * 6.0
		lamps = _ordered(streetlamps, focus, aim, lane, shade, marked)
	var active_count := roundi(lamps.size() * lit_fraction)
	for i in lamps.size():
		var lamp: Node = lamps[i]
		if not is_instance_valid(lamp):
			continue
		var on := i < active_count
		if ranked and lamp.has_method(&"set_restoration_route"):
			var span := maxf(1.0, active_count - 2.0)
			var delay := FIRST_LAMP if i == 0 else FIRST_LAMP + 0.30 + 2.5 * (i - 1) / span
			var spill: Vector2 = marked.get(lamp, Vector2.INF)
			if i == 1 and forward != Vector3.ZERO:
				spill = aim
			lamp.call(&"set_restoration_route", s, on, delay, spill, marked.has(lamp))
		elif lamp.has_method("set_restoration_preview"):
			lamp.call("set_restoration_preview", s, on)
		elif lamp is Light3D:
			(lamp as Light3D).visible = on
	if world_env != null and world_env.environment != null:
		var env: Environment = world_env.environment
		env.background_color = Color("#05070c")
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_sky_contribution = 0.0
		env.ambient_light_color = Color(0.06, 0.08, 0.10)
		env.ambient_light_energy = [0.015, 0.025, 0.06, 0.12][s]
		env.fog_light_color = Color("#0a1018")
		env.fog_light_energy = [0.008, 0.024, 0.30, 0.32][s]
		env.fog_density = [0.017, 0.017, 0.016, 0.015][s]
	return lit_fraction * 100.0
