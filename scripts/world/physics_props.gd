extends RigidBody3D
## Four shared street batches. Only moving bodies submit transforms; no script ticks.
const _PBR := preload("res://scripts/world/pbr_sets.gd")
const _CLANK := preload("res://assets/audio/sfx/interact/sfx_manhole_knock_metal.ogg")
const MESHES := [
	preload("res://assets/mesh/mesh_barrel.res"),
	preload("res://assets/mesh/mesh_crate.res"),
	preload("res://assets/mesh/mesh_trash_can.res"),
	preload("res://assets/mesh/mesh_debris.res"),
]
const KINDS := [&"barrel", &"crate", &"trash_can", &"debris"]
const FINISH := ["rusted_metal", "plywood", "rusted_metal", "cracked_concrete"]
const TINT := [Color("#874a2c"), Color("#978163"), Color("#636d69"), Color("#887f74")]
const WEIGHTS := [22.0, 15.0, 9.0, 5.0]

var kind: StringName
var _batch: MultiMesh
var _slot: int
var _offset: Transform3D
var _next_push := 0
var _next_sound := 0
var _rubble_pair: MultiMeshInstance3D
var _rubble_origin: Vector3

## Construction-only street survey. Road and pavement tiles share one height;
## the narrow raised kerb is absent on crossing tiles (StreetBuilder._fill_curbs).
class Ground extends RefCounted:
	var reserved: Array[Rect2] = []
	var _paved: Array[Rect2] = []
	var _kerbs: Array[Rect2] = []
	# Only for this build. Keep the full transformed footprint, including
	# projecting bin lids, bench ends and the rotated hiding-spot shells.
	# KERB is the lay-by at the outer edge of a walk.
	enum Site { WALK, YARD, STORY, DETAIL, KERB }
	const FURNITURE_GAP_M := 1.65
	## What stands loose in the street leaves this much of the walk open, measured from the road.
	const WALK_OPEN_M := 1.45
	var _furniture: Array[Rect2] = []
	var _roads: Array[Rect2] = []
	var _pools: Array[Rect2] = []
	var _walks: Array[Vector2] = []
	var _yards: Array[Vector2] = []
	var laybys: Array[Vector2] = []
	## The lamp posts (CityStreetProps). What is seated round them needs no nudge back onto the walk.
	var posts: Array[Vector3] = []
	var block_radius: float
	var arrival := Vector3(-8.0, 0.0, -8.0)  # WorldRuntime.PLAYER_SPAWN_POS, XZ only

	func _init(streets: Node) -> void:
		var spawn := streets.get_parent().get_node_or_null("PlayerSpawn") as Node3D
		if spawn != null:
			arrival = spawn.position
		block_radius = streets.grid_spacing * 0.5
		var half: float = streets.road_width * 0.5
		var span: float = half + streets.sidewalk_width
		var tile: float = streets.tile_size
		for road: Dictionary in streets.roads:
			var horizontal: bool = road.dir == "h"
			var count := int(road.length / tile)
			var first: Vector3 = streets.road_step_pos(road, 0)
			var along := Vector2.RIGHT if horizontal else Vector2.DOWN
			var across := Vector2.DOWN if horizontal else Vector2.RIGHT
			var start := Vector2(first.x, first.z) - along * tile * 0.5
			var strip := Rect2(start - across * span, along * count * tile + across * span * 2.0)
			_paved.append(strip)
			_roads.append(Rect2(start - across * half, along * count * tile + across * half * 2.0))
			reserved.append(strip.grow(0.25))
			for step in count:
				if streets._on_crossing(road, step):
					continue
				var at: Vector3 = streets.road_step_pos(road, step)
				var size := along * tile + across * 0.22
				for side: float in [-1.0, 1.0]:
					var center := Vector2(at.x, at.z) + across * side * (half + 0.11)
					_kerbs.append(Rect2(center - size * 0.5, size))
					var curb := Vector2(at.x, at.z) + across * side * span
					_walks.append(curb - across * side * (span - half) * 0.45)
					_yards.append(curb + across * side * 1.45)
					# On a narrow walk the line lies a little behind it: a case is 0.73 m deep.
					laybys.append(curb + across * side * maxf(0.0, WALK_OPEN_M + 0.4 - (span - half)))

	# Real road axes are irregular. Clamp the entire rotated patch to
	# asphalt, not the nominal block grid (which can put it on bare soil).
	func on_asphalt(patch: Transform3D) -> Vector3:
		var at := Vector2(patch.origin.x, patch.origin.z)
		var half := (patch * AABB(-Vector3.ONE * 0.5, Vector3.ONE)).size * 0.5
		var inset := Vector2(half.x, half.z)
		var nearest := at
		var best := INF
		for road in _roads:
			var axis := Vector2.RIGHT if road.size.x > road.size.y else Vector2.DOWN
			var lo := road.position + inset
			var hi := road.end - inset
			if hi.x < lo.x or hi.y < lo.y:
				continue
			var anchor := at.clamp(lo, hi)
			if at.distance_squared_to(anchor) >= best:
				continue
			# Keep one film per surface. Two overlapping patches multiply
			# the opacity and would hide the aggregate again.
			for shift: float in [0.0, 2.6, -2.6, 5.2, -5.2, 7.8, -7.8]:
				var sample := (anchor + axis * shift).clamp(lo, hi)
				var cost := at.distance_squared_to(sample)
				if cost < best and _free_patch(Rect2(sample - inset, inset * 2.0)):
					best = cost
					nearest = sample
		if best == INF:
			return Vector3.INF
		_pools.append(Rect2(nearest - inset, inset * 2.0))
		return Vector3(nearest.x, patch.origin.y, nearest.y)

	func _free_patch(area: Rect2) -> bool:
		for i in range(_paved.size(), reserved.size()):
			if area.intersects(reserved[i]):
				return false
		for other in _pools:
			if area.intersects(other):
				return false
		return true

	func protect(box: AABB) -> void:
		_furniture.append(Rect2(box.position.x, box.position.z, box.size.x, box.size.z))

	func separated(area: Rect2, gap: float = FURNITURE_GAP_M) -> bool:
		var padded := area.grow(gap)
		for other in _furniture:
			if padded.intersects(other):
				return false
		return true

	# Keep the original pose when possible. Search the nearest real kerb
	# or yard without drawing again from the district, story or loot RNG.
	func furnish(at: Vector3, box: AABB, clear: Array[Vector2], site := Site.WALK) -> Vector3:
		var origin := Vector2(at.x, at.z)
		var area := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		var chosen := origin
		if not _fits(area, origin, clear, site):
			area.position -= origin
			chosen = _nearby(area, origin, clear, site)
			if chosen == Vector2.INF:
				return Vector3.INF
			area.position += chosen
		if site == Site.DETAIL:
			# Details need no wide silhouette halo, but their physical
			# footprint must be reserved before the next batch is seated.
			reserved.append(area)
		else:
			_furniture.append(area)
		return Vector3(chosen.x, at.y, chosen.y)

	func _nearby(shape: Rect2, origin: Vector2, clear: Array[Vector2], site: Site) -> Vector2:
		var area := shape
		# Prefer short adjustments within the original sidewalk or story.
		if site == Site.STORY or site == Site.WALK:
			for radius: float in [0.55, 1.10, 1.75, 2.45, 3.1, 3.8]:
				for i in 16:
					var point := origin + Vector2.RIGHT.rotated(i * TAU / 16.0) * radius
					if site == Site.WALK and not on_paving(point):
						continue
					area.position = point + shape.position
					if _fits(area, point, clear, site):
						return point
		# Usually only the nearest 1–2 slots need a full footprint test.
		# Stable coordinate ties also make repeat visits deterministic.
		var slots: Array = [_walks, _yards]
		if site in [Site.YARD, Site.DETAIL]:
			slots = [_yards, laybys if site == Site.YARD else _walks]
		elif site == Site.KERB:
			slots = [laybys, _yards]
		var nearest := Vector2.INF
		var best := INF
		for candidates: Array[Vector2] in slots:
			var ranked: Array[Vector3] = []
			for point in candidates:
				var distance := point.distance_squared_to(origin)
				if distance < best:
					ranked.append(Vector3(distance, point.x, point.y))
			ranked.sort()
			for slot in ranked:
				var point := Vector2(slot.y, slot.z)
				area.position = point + shape.position
				if _fits(area, point, clear, site):
					nearest = point
					best = slot.x
					break
			if best < 100.0:
				break
		return nearest

	func on_road(area: Rect2, margin := 0.0) -> bool:
		for road in _roads:
			if road.grow(margin).intersects(area):
				return true
		return false

	func on_paving(point: Vector2, margin := 0.0) -> bool:
		for strip in _paved:
			if strip.grow(margin).has_point(point):
				return true
		return false

	func _fits(area: Rect2, at: Vector2, clear: Array[Vector2], site: Site) -> bool:
		# Keep lids and other upright shapes out of the arrival close-up.
		if site != Site.DETAIL and at.distance_squared_to(Vector2(arrival.x, arrival.z)) < 4.0 * 4.0:
			return false
		if site != Site.STORY:
			# W11: Reserve road + sidewalk corridor (>= 1.4 m) for static furniture/clutter.
			# Benches and avenue trees belong on the pavement itself.
			if on_road(area, 0.22 if site == Site.WALK else WALK_OPEN_M):
				return false
		if not separated(area, 0.2 if site == Site.DETAIL else FURNITURE_GAP_M):
			return false
		if site != Site.WALK:
			var berth := area.grow(0.45)
			for post in posts:
				if berth.has_point(Vector2(post.x, post.z)):
					return false
		for point in clear:
			if at.distance_squared_to(point) < 1.8 * 1.8:
				return false
		# The leading entries in reserved exclude *all* paving for loose
		# bodies. Static street furniture may use the walk, not the road.
		var footprint := area.grow(0.15)
		for i in range(_paved.size(), reserved.size()):
			if footprint.intersects(reserved[i]):
				return false
		return true

	func reserve_loose(at: Vector3, margin: float) -> bool:
		# Reserve the sweep: yaw is chosen after placement.
		var sweep := Rect2(Vector2(at.x, at.z), Vector2.ZERO).grow(margin)
		if not available(at, margin) or not separated(sweep):
			return false
		_furniture.append(sweep)
		avoid(at, 1.8)
		return true

	func height(at: Vector3) -> float:
		var point := Vector2(at.x, at.z)
		for strip in _paved:
			if strip.has_point(point):
				for edge in _kerbs:
					if edge.has_point(point):
						return 0.21
				return 0.06
		return CitySkyline.GROUND_TOP

	## The highest ground under the four corners of a box (W14: nothing hangs over a kerb).
	func footing(box: AABB) -> float:
		var level := height(box.get_center())
		for corner: Vector3 in [box.position, box.end, Vector3(box.position.x, 0.0, box.end.z), Vector3(box.end.x, 0.0, box.position.z)]:
			level = maxf(level, height(corner))
		return level

	func avoid(at: Vector3, margin: float) -> void:
		var p := Vector2(at.x, at.z)
		reserved.append(Rect2(p, Vector2.ZERO).grow(margin))

	func available(at: Vector3, margin: float) -> bool:
		var area := Rect2(Vector2(at.x, at.z), Vector2.ZERO).grow(margin)
		for rect in reserved:
			if rect.intersects(area):
				return false
		return true

	func seat(poses: Array, mesh: Mesh, crates := false, solid := true) -> void:
		var shape := mesh.get_aabb()
		var supports: Array[AABB] = []
		for i in poses.size():
			var t: Transform3D = poses[i]
			var box := t * shape
			var base := maxf(height(t.origin), footing(box)) if solid else height(t.origin)
			if crates and box.position.y > 0.44:
				# W14: Require real footprint overlap (>= 60%) with a lower crate; otherwise snap onto best overlapping support or drop to ground.
				var top_fp := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
				var top_area := maxf(0.001, top_fp.get_area())
				var best_overlap := 0.0
				var best_below := AABB()
				for below in supports:
					var bot_fp := Rect2(below.position.x, below.position.z, below.size.x, below.size.z)
					if top_fp.intersects(bot_fp):
						var inter := top_fp.intersection(bot_fp)
						var ratio := inter.get_area() / top_area
						if ratio > best_overlap:
							best_overlap = ratio
							best_below = below
				if best_overlap >= 0.60:
					base = maxf(base, best_below.end.y)
				elif best_overlap > 0.0:
					var bc := best_below.get_center()
					t.origin.x = bc.x
					t.origin.z = bc.z
					base = best_below.end.y
					box = t * shape
			t.origin.y += base - box.position.y
			poses[i] = t
			if crates:
				box.position.y = base
				supports.append(box)
				# The story barricade is a stack of wooden cases. Preserve
				# its tiers but keep new silhouettes clear of the whole stack.
				protect(box)
			if solid:
				reserved.append(Rect2(box.position.x, box.position.z, box.size.x, box.size.z))


# Keep collision in local coordinates. A MultiMesh can be baked, culled or
# reordered without ever moving these layer-one shapes.
static func add_solids(host: Node3D, shell: AABB, poses: Array, rounded := false) -> void:
	if poses.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "Solids_" + host.name if host.name != &"" else "Solids"
	body.set_meta(&"tls_prop_solids", true)
	body.collision_layer = 1
	body.collision_mask = 0
	var sizes := {}
	for pose: Transform3D in poses:
		var size := (shell.size * pose.basis.get_scale().abs()).max(Vector3(0.24, 0.15, 0.24))
		if not sizes.has(size):
			if rounded:
				var cylinder := CylinderShape3D.new()
				cylinder.radius = maxf(size.x, size.z) * 0.5
				cylinder.height = size.y
				sizes[size] = cylinder
			else:
				var box := BoxShape3D.new()
				box.size = size
				sizes[size] = box
		var collider := CollisionShape3D.new()
		collider.shape = sizes[size]
		collider.transform = Transform3D(pose.basis.orthonormalized(), pose * shell.get_center())
		body.add_child(collider)
	host.add_child(body)


## The lamp posts stand first. What would be set down over one moves the shortest way out from under it, and a stack moves as one.
static func clear_posts(poses: Array[Transform3D], shell: AABB, posts: Array[Vector3]) -> void:
	for post in posts:
		for i in poses.size():
			var pose := poses[i]
			var gap := 0.32 / maxf(0.01, pose.basis.get_scale().x)
			var from := Vector2(shell.position.x, shell.position.z) - Vector2.ONE * gap
			var to := Vector2(shell.end.x, shell.end.z) + Vector2.ONE * gap
			var foot := pose.affine_inverse() * Vector3(post.x, pose.origin.y, post.z)
			if foot.x <= from.x or foot.x >= to.x or foot.z <= from.y or foot.z >= to.y:
				continue
			var way := Vector3(foot.x - from.x, 0.0, 0.0)
			for other: Vector3 in [Vector3(foot.x - to.x, 0.0, 0.0), Vector3(0.0, 0.0, foot.z - from.y), Vector3(0.0, 0.0, foot.z - to.y)]:
				if other.length_squared() < way.length_squared():
					way = other
			way = pose.basis * way
			for k in poses.size():
				if Vector2(poses[k].origin.x - pose.origin.x, poses[k].origin.z - pose.origin.z).length_squared() < 0.36:
					poses[k].origin += Vector3(way.x, 0.0, way.z)


static func add_post(host: Node3D) -> void:
	var shell := AABB(Vector3(-0.235, 0.0, -0.235), Vector3(0.47, 4.0, 0.47))
	add_solids(host, shell, [Transform3D.IDENTITY], true)


static func populate(host: Node3D, ground: Ground, district_id: StringName) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("loose/" + String(district_id))
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(district_id))
	var district := host.get_parent()
	ground.avoid(ground.arrival, 5.0)
	ground.avoid(Vector3.ZERO, 3.5)
	for group in [&"interactable", &"pickup", &"enemies", &"player"]:
		for item in host.get_tree().get_nodes_in_group(group):
			if item is Node3D and (district.is_ancestor_of(item) or group == &"player"):
				ground.avoid(host.to_local(item.global_position), 1.9)
	var holder := Node3D.new()
	holder.name = "LooseProps"
	host.add_child(holder)
	for index in MESHES.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = MESHES[index]
		mm.instance_count = 2
		var visual := MultiMeshInstance3D.new()
		visual.name = String(KINDS[index]) + "Pair"
		visual.multimesh = mm
		var mat := _PBR.apply(StandardMaterial3D.new(), FINISH[index])
		mat.albedo_color = TINT[index]
		mat.metallic = 0.5 if index % 2 == 0 else 0.0
		visual.material_override = mat
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(visual)
		var placed := 0
		var district_bounds := Rect2(Vector2.ONE - half, 2.0 * (half - Vector2.ONE))
		var search := district_bounds
		var scale_factor := 0.58 if index == 3 else 1.0
		var bounds := Transform3D(Basis.from_scale(Vector3.ONE * scale_factor), Vector3.ZERO) * mm.mesh.get_aabb()
		var margin := Vector2(bounds.size.x, bounds.size.z).length() * 0.5 + 0.12
		for attempt in 512:
			# A pair shares one culling box. Prefer the same block, then
			# widen the search rather than crowd it or omit a sleeping body.
			if attempt == 256:
				search = district_bounds
			var at := Vector3(rng.randf_range(search.position.x, search.end.x), 0, rng.randf_range(search.position.y, search.end.y))
			if not ground.reserve_loose(at, margin):
				continue
			if placed == 0 and attempt < 256:
				var block := Rect2(Vector2(at.x, at.z), Vector2.ZERO).grow(ground.block_radius)
				search = block.intersection(district_bounds)
			at.y = ground.height(at) + bounds.size.y * 0.5
			var body := new()
			body.name = "%s%d" % [KINDS[index], placed]
			body.position = at
			body.rotation.y = rng.randf_range(-PI, PI)
			body._configure(index, mm, placed, bounds, scale_factor)
			holder.add_child(body)
			# Registering the shape with the space can wake a body. Sleep
			# after registration, before the first integration step.
			body.get_tree().physics_frame.connect(body._rest_on_entry, CONNECT_ONE_SHOT)
			if body.kind == &"debris":
				body._rubble_pair = visual
				body._rubble_origin = at
			placed += 1
			if placed == mm.instance_count:
				break
		mm.visible_instance_count = placed
		if KINDS[index] == &"debris" and placed > 0:
			# Tiny rubble only: two blocks, plus the pair's full radius.
			visual.visibility_range_end = 4.0 * ground.block_radius + 0.5 * mm.get_aabb().size.length()


func _configure(index: int, mm: MultiMesh, slot: int, box: AABB, scale_factor: float) -> void:
	_batch = mm
	_slot = slot
	_offset = Transform3D(Basis.from_scale(Vector3.ONE * scale_factor), -box.get_center())
	kind = KINDS[index]
	mass = WEIGHTS[index]
	linear_damp = 0.64
	angular_damp = 1.5
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.74
	physics_material_override.bounce = 0.14
	can_sleep = true
	sleeping = true
	var shape := CollisionShape3D.new()
	if index % 2 == 0:
		var drum := CylinderShape3D.new()
		drum.radius = box.size.x * 0.5
		drum.height = box.size.y
		shape.shape = drum
	else:
		var block := BoxShape3D.new()
		block.size = box.size
		shape.shape = block
	add_child(shape)
	add_to_group(&"physics_props")
	max_contacts_reported = 3
	contact_monitor = true
	body_entered.connect(_on_contact)
	_batch.set_instance_transform(_slot, transform * _offset)
	set_notify_local_transform(true)


func _rest_on_entry() -> void:
	# Newly registered floor pairs can wake all contacts once. Do not
	# counteract any player impulse or genuine incoming collision.
	if is_inside_tree() and _next_sound == 0 and linear_velocity.length_squared() < 0.1 and angular_velocity.length_squared() < 0.1:
		sleeping = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED and _batch != null:
		_batch.set_instance_transform(_slot, transform * _offset)
		# Do not use the original pair radius once a piece travels.
		# A transient registration wake does not count as movement.
		if is_instance_valid(_rubble_pair) and position.distance_squared_to(_rubble_origin) > 1.0:
			_rubble_pair.visibility_range_end = 0.0
			_rubble_pair = null


func nudge(incoming: Vector3) -> void:
	var now := Time.get_ticks_msec()
	if now < _next_push or incoming.length_squared() < 0.25:
		return
	_next_push = now + 170
	strike(incoming.limit_length(8.0) * 5.4, global_position + Vector3.UP * 0.21)


func strike(momentum: Vector3, contact: Vector3) -> void:
	sleeping = false
	var offset := (contact - global_position).limit_length(0.52)
	apply_impulse(momentum, offset)
	apply_torque_impulse(Vector3.UP.cross(momentum) * 0.045)
	_impact(momentum.length_squared() / (2.0 * mass))


func _on_contact(other: Node) -> void:
	# Carving a well replaces the entire ground slab. A new, stationary
	# floor contact is not an impact; restore sleep once, without polling.
	if other is StaticBody3D and other.name in [&"GroundBody", &"StreetCollision"] and _next_sound == 0:
		_rest_on_entry.call_deferred()
	if other is CharacterBody3D:
		return
	var energy := 0.5 * mass * (linear_velocity.length_squared() + 0.04 * angular_velocity.length_squared())
	if energy >= 4.0:
		_impact(energy)


func _impact(energy: float) -> void:
	var now := Time.get_ticks_msec()
	if now < _next_sound:
		return
	_next_sound = now + 180
	var intensity := clampf(sqrt(energy / 55.0), 0.0, 1.0)
	var at := global_position
	EventBus.noise_emitted.emit(Vector2(at.x, at.z), lerpf(7.0, 15.0, intensity))
	clatter(at, kind, intensity)


static func clatter(at: Vector3, material: StringName, intensity: float) -> void:
	if AudioManager.has_method("play_physics_impact"):
		AudioManager.call("play_physics_impact", at, material, intensity)
	else:
		AudioManager.play_sound_3d(_CLANK, at, lerpf(-21.0, -8.0, intensity), &"SFX")
