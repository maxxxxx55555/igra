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

## Construction-only street survey. Road and pavement tiles share one height;
## the narrow raised kerb is absent on crossing tiles (StreetBuilder._fill_curbs).
class Ground extends RefCounted:
	var reserved: Array[Rect2] = []
	var _paved: Array[Rect2] = []
	var _kerbs: Array[Rect2] = []

	func _init(streets: Node) -> void:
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
			reserved.append(strip.grow(0.25))
			for step in count:
				if streets._on_crossing(road, step):
					continue
				var at: Vector3 = streets.road_step_pos(road, step)
				var size := along * tile + across * 0.22
				for side: float in [-1.0, 1.0]:
					var center := Vector2(at.x, at.z) + across * side * (half + 0.11)
					_kerbs.append(Rect2(center - size * 0.5, size))

	func height(at: Vector3) -> float:
		var point := Vector2(at.x, at.z)
		for strip in _paved:
			if strip.has_point(point):
				for edge in _kerbs:
					if edge.has_point(point):
						return 0.21
				return 0.06
		return CitySkyline.GROUND_TOP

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
			var base := height(t.origin)
			if crates and box.position.y > 0.44:
				for below in supports:
					var center := below.get_center()
					if absf(center.x - t.origin.x) < below.size.x * 0.5 and absf(center.z - t.origin.z) < below.size.z * 0.5:
						base = maxf(base, below.end.y)
			t.origin.y += base - box.position.y
			poses[i] = t
			if crates:
				box.position.y = base
				supports.append(box)
			if solid:
				reserved.append(Rect2(box.position.x, box.position.z, box.size.x, box.size.z))


static func populate(host: Node3D, ground: Ground, district_id: StringName) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("loose/" + String(district_id))
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(district_id))
	var district := host.get_parent()
	ground.avoid(Vector3(-8, 0, -8), 5.0)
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
		var scale_factor := 0.58 if index == 3 else 1.0
		var bounds := Transform3D(Basis.from_scale(Vector3.ONE * scale_factor), Vector3.ZERO) * mm.mesh.get_aabb()
		var margin := Vector2(bounds.size.x, bounds.size.z).length() * 0.5 + 0.12
		for attempt in 512:
			var at := Vector3(rng.randf_range(1.0 - half.x, half.x - 1.0), 0, rng.randf_range(1.0 - half.y, half.y - 1.0))
			if not ground.available(at, margin):
				continue
			ground.avoid(at, 1.8)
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
			placed += 1
			if placed == mm.instance_count:
				break
		mm.visible_instance_count = placed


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
