extends MultiMeshInstance3D
## W6 of docs/VISUAL_PASS.md section 8: contact shadows, what stops things looking as if they float. ONE MultiMesh of soft dark blobs (assets/shaders/contact_shadow.gdshader) LIFT_M above the ground: under the props of
## the district (`stamp`, from street_props.gd) and under what stands on it and is spawned by other scripts, found by group (the monsters, the pickups, the hiding spots, the barrels: none of those scripts knows about this
## one). One draw call for all of them, when enabled by visual_quality.tres (key contact_shadows).
## C2: the same node holds the pool of light of the pickups, in place of a real light on each: ONE MultiMesh of GLOW_CAP quads (assets/shaders/pickup_glow.gdshader) under the nearest tracked pickups whose meta "glow"
## (scripts/art/pickup_meshes.gd) has a strength, full within GLOW_FADE_FROM_M and gone at GLOW_FADE_TO_M. A note, whether on a pole or on the ground, throws neither a shadow nor a glow.

const SHADER: String = "res://assets/shaders/contact_shadow.gdshader"
const GROUPS: Array[StringName] = [&"monsters", &"pickup", &"hiding_spot", &"barrels"]
const CAPACITY: int = 512
const LIFT_M: float = 0.02
## The top of the street tiles: a box of street_builder.gd TILE_THICKNESS 0.1 centred on y = 0.
const GROUND_Y: float = 0.05
const SCAN_SEC: float = 0.5
const SCAN_BATCH := 4
const GLOW_SHADER: String = "res://assets/shaders/pickup_glow.gdshader"
const GLOW_CAP: int = 6
const GLOW_FADE_FROM_M: float = 10.0
const GLOW_FADE_TO_M: float = 16.0
const GLOW_SIZE_M: float = 1.6
const GLOW_SEC: float = 0.15
## The blob is a soft disc inside its quad: the quad is this many radii of the thing wide.
const SPREAD: float = 2.6

var _top: int = 0
var _free: Array[int] = []
var _tracked: Array[Dictionary] = []
var _moving: Array[Dictionary] = []
var _follow_clock := 0.0
var _scan := SCAN_SEC / GROUPS.size()
var _group_index := 0
var _group_sizes: Dictionary[StringName, int] = {}
var _pending: Array[Node] = []
var _next := 0
var _pickups: Array[Dictionary] = []
var _written_at := PackedVector3Array()
var _written_color := PackedColorArray()
var _glow: MultiMeshInstance3D = null
var _glow_clock: float = 0.0
var _near_dist: PackedFloat32Array
var _near_positions: PackedVector3Array
var _near_colors: PackedColorArray
## The strengths written to the pools last, nearest first (a headless run keeps no instance colours: this is what a check reads).
var glow_strengths: Array[float] = []

static func enabled() -> bool:
	var table := load("res://assets/config/visual_quality.tres")
	if table == null:
		return false
	var names: Array[String] = ["low", "medium", "high", "ultra"]
	var tier: Dictionary = table.get_meta(names[clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, names.size() - 1)], {})
	return bool(tier.get("contact_shadows", false))

func _ready() -> void:
	name = "ContactShadows"
	_near_dist.resize(GLOW_CAP)
	_near_positions.resize(GLOW_CAP)
	_near_colors.resize(GLOW_CAP)
	_written_at.resize(GLOW_CAP)
	_written_color.resize(GLOW_CAP)
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = quad
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER)
	mat.set_shader_parameter("shadow_color", Color("#060f13"))
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-300.0, -1.0, -300.0), Vector3(600.0, 3.0, 600.0))
	_glow = MultiMeshInstance3D.new()
	_glow.name = "PickupGlow"
	_glow.multimesh = MultiMesh.new()
	_glow.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_glow.multimesh.use_colors = true
	_glow.multimesh.mesh = quad
	_glow.multimesh.instance_count = GLOW_CAP
	_glow.multimesh.visible_instance_count = 0
	var glow_mat := ShaderMaterial.new()
	glow_mat.shader = load(GLOW_SHADER)
	_glow.material_override = glow_mat
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.custom_aabb = custom_aabb
	add_child(_glow)
	# Claim existing nodes on entry so two districts cannot own one actor.
	for group in GROUPS:
		_group_sizes[group] = get_tree().get_node_count_in_group(group)
		for node in get_tree().get_nodes_in_group(group):
			_track(node as Node3D, group)

## One blob at the foot of a prop of the district (the street's own height: a prop's origin is lifted to rest on it).
func stamp(world_position: Vector3, radius: float) -> void:
	var index: int = _slot()
	if index >= 0:
		_write(index, Vector3(world_position.x, GROUND_Y + LIFT_M, world_position.z), radius)

func stamp_all(positions: Array[Vector3], radius: float) -> void:
	for world_position in positions:
		var index := _slot(false)
		if index < 0:
			break
		_write(index, Vector3(world_position.x, GROUND_Y + LIFT_M, world_position.z), radius)
	if multimesh.visible_instance_count != _top:
		multimesh.visible_instance_count = _top

func _exit_tree() -> void:
	# Persistent actors must be eligible for the next district's batch.
	for entry in _tracked:
		if is_instance_valid(entry.node):
			var owner_node := entry.node as Node3D
			var callback := _drop.bind(entry)
			if owner_node.tree_exiting.is_connected(callback):
				owner_node.tree_exiting.disconnect(callback)
			if int(owner_node.get_meta(&"contact_shadow", 0)) == get_instance_id():
				owner_node.remove_meta(&"contact_shadow")
	_tracked.clear()
	_moving.clear()
	_pickups.clear()
	_pending.clear()

func _process(delta: float) -> void:
	_scan -= delta
	_glow_clock -= delta
	if _glow_clock <= 0.0 and _scan > -GLOW_SEC:
		_glow_clock = GLOW_SEC
		_update_glow()
	elif _scan <= 0.0 or not _pending.is_empty():
		_collect(GROUPS[_group_index])
	_follow_clock -= delta
	if _follow_clock > 0.0 or _moving.is_empty():
		return
	_follow_clock = 1.0 / 30.0
	var camera := get_viewport().get_camera_3d()
	for entry in _moving:
		var node := entry.node as Node3D
		if not node.is_visible_in_tree() or node.is_queued_for_deletion():
			_conceal(entry)
			continue
		if node is RigidBody3D and node.sleeping and entry.asleep:
			continue
		var world_at := node.global_position
		if camera != null and not camera.is_position_in_frustum(world_at):
			# Do not leave a ghost at the last visible position. Re-entering
			# the frustum republishes the current position in the same sample.
			_conceal(entry)
			continue
		entry.asleep = node is RigidBody3D and node.sleeping
		_position(entry, world_at)


func _position(entry: Dictionary, world_at: Vector3) -> void:
	var at := to_local(world_at)
	at.y = GROUND_Y + LIFT_M if entry.pickup else maxf(GROUND_Y + LIFT_M, at.y + float(entry.lift))
	if at != entry.last:
		_write(entry.index, at, entry.radius)
		entry.last = at


func _conceal(entry: Dictionary) -> void:
	if entry.last != Vector3.INF:
		_hide(entry.index)
		entry.last = Vector3.INF
	entry.asleep = false


func _drop(entry: Dictionary) -> void:
	var node := entry.node as Node3D
	_hide(entry.index)
	_free.append(entry.index)
	if int(node.get_meta(&"contact_shadow", 0)) == get_instance_id():
		node.remove_meta(&"contact_shadow")
	_group_sizes.erase(entry.group)
	_tracked.erase(entry)
	if entry.pickup:
		_pickups.erase(entry)
	if not entry.static:
		_moving.erase(entry)


# One count per slot; snapshot only changed membership. Removing a tracked
# node invalidates its count even if a replacement arrived on the same tick.
func _collect(group: StringName) -> void:
	if _pending.is_empty():
		_scan = SCAN_SEC / GROUPS.size()
		var size := get_tree().get_node_count_in_group(group)
		if size != _group_sizes.get(group, -1):
			_group_sizes[group] = size
			_pending = get_tree().get_nodes_in_group(group)
			_next = 0
	var end := mini(_next + SCAN_BATCH, _pending.size())
	while _next < end:
		_next += 1
		if not is_instance_valid(_pending[_next - 1]):
			continue
		var member := _pending[_next - 1]
		if is_instance_valid(member) and member.is_in_group(group):
			_track(member as Node3D, group)
	if _next >= _pending.size():
		_pending.clear()
		_group_index = (_group_index + 1) % GROUPS.size()

func _track(node: Node3D, group: StringName) -> void:
	if node == null or not node.is_inside_tree() or node.is_in_group(&"document"):
		return
	if node.has_meta(&"contact_shadow"):
		if node.get_meta(&"contact_shadow") != get_instance_id():
			_group_sizes.erase(group)  # Previous district still owns this actor.
		return
	var index := _slot()
	if index < 0:
		_group_sizes.erase(group)
		return
	node.set_meta(&"contact_shadow", get_instance_id())
	var foot := _measure(node)
	var entry := {"node": node, "radius": foot.x, "lift": foot.y, "index": index, "group": group,
		"pickup": node.is_in_group(&"pickup"), "static": group != &"monsters" and not node is RigidBody3D,
		"last": Vector3.INF, "asleep": false}
	node.tree_exiting.connect(_drop.bind(entry), CONNECT_ONE_SHOT)
	_tracked.append(entry)
	if not entry.static:
		_moving.append(entry)
	if node.is_visible_in_tree():
		_position(entry, node.global_position)
	else:
		_hide(index)
	if entry["pickup"]:
		_pickups.append(entry)

## The footprint radius of a thing and the height of its lowest point over its origin (plus the lift), from the boxes of its meshes.
func _measure(node: Node3D) -> Vector2:
	var low: float = INF
	var reach: float = 0.0
	for found in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := found as MeshInstance3D
		if mesh.mesh == null or not mesh.is_visible_in_tree():
			continue
		var box: AABB = mesh.global_transform * mesh.get_aabb()
		low = minf(low, box.position.y)
		reach = maxf(reach, maxf(box.size.x, box.size.z) * 0.5)
	# Legs are animated MultiMesh instances. Their feet align with the
	# capsule, not with the moving bottom of the torso's mesh bounds.
	if node is BaseMonster:
		var shape := node.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if shape != null and shape.shape is CapsuleShape3D:
			var capsule := shape.shape as CapsuleShape3D
			return Vector2(maxf(reach, capsule.radius), shape.position.y - capsule.height * 0.5 + LIFT_M)
	if low == INF:
		return Vector2(0.4, LIFT_M)
	return Vector2(reach, LIFT_M if node.is_in_group(&"pickup") else low - node.global_position.y + LIFT_M)

func _slot(publish: bool = true) -> int:
	if not _free.is_empty():
		return _free.pop_back()
	if _top >= CAPACITY:
		return -1
	var index: int = _top
	_top = index + 1
	if publish:
		multimesh.visible_instance_count = _top
	return index

func _write(index: int, at: Vector3, radius: float) -> void:
	multimesh.set_instance_transform(index, Transform3D(Basis.from_scale(Vector3.ONE * radius * SPREAD), at))

func _hide(index: int) -> void:
	multimesh.set_instance_transform(index, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))

## The pools of light under the GLOW_CAP nearest pickups with a glow: the colour is the pickup's, the strength faded with the distance from the camera.
func _update_glow() -> void:
	var camera := get_viewport().get_camera_3d()
	# Insertion into six persistent slots avoids allocating and sorting a
	# nested array of every pickup each refresh. Stable ties keep spawn order.
	var count := 0
	if camera != null:
		var eye := camera.global_position
		for entry in _pickups:
			if not is_instance_valid(entry["node"]):
				continue
			var node := entry["node"] as Node3D
			if not node.is_visible_in_tree() or node.is_queued_for_deletion():
				_conceal(entry)
				continue
			var world_at := node.global_position
			# A pickup can be placed after entry or moved by gameplay. Sample
			# its ground blob with its existing glow survey, not at 30 Hz.
			if entry.static:
				_position(entry, world_at)
			var tint: Color = node.get_meta(&"glow", Color.TRANSPARENT)
			if tint.a <= 0.0:
				continue
			var d2 := world_at.distance_squared_to(eye)
			if d2 >= GLOW_FADE_TO_M * GLOW_FADE_TO_M or (count == GLOW_CAP and d2 >= _near_dist[count - 1]):
				continue
			var j := mini(count, GLOW_CAP - 1)
			while j > 0 and d2 < _near_dist[j - 1]:
				_near_dist[j] = _near_dist[j - 1]
				_near_positions[j] = _near_positions[j - 1]
				_near_colors[j] = _near_colors[j - 1]
				j -= 1
			_near_dist[j] = d2
			_near_positions[j] = world_at
			_near_colors[j] = tint
			count = mini(count + 1, GLOW_CAP)
	var previous := glow_strengths.size()
	if count != previous:
		glow_strengths.resize(count)
	for i in count:
		var at := to_local(_near_positions[i])
		at.y = GROUND_Y + LIFT_M * 1.5
		var glow := _near_colors[i]
		glow.a *= 1.0 - clampf((sqrt(_near_dist[i]) - GLOW_FADE_FROM_M) / (GLOW_FADE_TO_M - GLOW_FADE_FROM_M), 0.0, 1.0)
		if i >= previous or _written_at[i] != at:
			_glow.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * GLOW_SIZE_M), at))
			_written_at[i] = at
		if i >= previous or _written_color[i] != glow:
			_glow.multimesh.set_instance_color(i, glow)
			_written_color[i] = glow
			glow_strengths[i] = glow.a
	if count != previous:
		_glow.multimesh.visible_instance_count = count
