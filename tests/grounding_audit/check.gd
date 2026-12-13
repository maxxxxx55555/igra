extends Node
## Run this scene directly with --headless. TLS_GROUNDING_STRICT=1 gates floats.
const Checks := preload("res://scripts/tools/rc16/engine_checks.gd")
const GAP := 0.08
const BURIED := -0.15
const BATCHES := [&"StreetlightPolesBatched", &"BenchesBatched", &"TreeTrunksBatched",
	&"ConesBatched", &"Litter", &"Crates", &"Barrels", &"Bins", &"Hydrants"]

# The dummy renderer discards MultiMesh transforms. Keep the builders' actual
# placements before upload and retain individual meshes instead of baking them.
class DressingProbe extends "res://scripts/world/district_dressing.gd":
	func _compact_static_dressing() -> void:
		pass

class ProductionProbe extends "res://scripts/world/production_props.gd":
	func _batch(key: String, mesh: Mesh, poses: Array[Transform3D], colors: Array[Color],
			material: Material, shadows: bool) -> void:
		super(key, mesh, poses, colors, material, shadows)
		if not poses.is_empty():
			get_node(key).set_meta("spots", poses)

class UrbanProbe extends "res://scripts/world/urban_set_dressing.gd":
	func _add_batch(key: String, kind: String, poses: Array) -> void:
		super(key, kind, poses)
		get_node(key).set_meta("spots", poses.duplicate())

	func _merge_into(key: String, kind: String, poses: Array[Transform3D]) -> void:
		var existing := get_node_or_null(key)
		super(key, kind, poses)
		if existing:
			existing.get_meta("spots").append_array(poses)

var _spy := Checks.Spy.new()
var _space: PhysicsDirectSpaceState3D
var _counts: Dictionary
var _total := 0

func _observe(node: Node) -> void:
	match node.get_script():
		preload("res://scripts/world/district_dressing.gd"):
			node.set_script(DressingProbe)
		preload("res://scripts/world/production_props.gd"):
			node.set_script(ProductionProbe)
		preload("res://scripts/world/urban_set_dressing.gd"):
			node.set_script(UrbanProbe)

func _ready() -> void:
	OS.add_logger(_spy)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

func _run() -> void:
	seed(7644)
	var tree := get_tree()
	tree.node_added.connect(_observe)
	for id in DistrictSceneFactory.DISTRICTS:
		DistrictManager.current_district = String(id)
		var root := DistrictSceneFactory.build(self, id)
		await tree.process_frame
		for frame in 6:
			await tree.physics_frame
		if not is_instance_valid(root):
			push_error("District lost before inspection")
			break
		_space = root.get_world_3d().direct_space_state
		_counts = {"checked": 0, "floating": 0, "buried": 0, "unsupported": 0,
			"sleeping": 0, "active": 0, "sphere_meshes": 0, "sphere_slop": 0, "cars": 0}
		_scan(root)
		if _counts.cars == 0 or not root.has_node("StreetBuilder/StreetCollision"):
			push_error("Missing district geometry: " + String(id))
		print("[grounding] ", id, " ", JSON.stringify(_counts))
		_total += int(_counts.floating)
		root.queue_free()
		await tree.process_frame
	tree.node_added.disconnect(_observe)
	await tree.process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	OS.remove_logger(_spy)
	print("[grounding] floating=%d errors=%d orphans=%d" % [_total, _spy.seen.size(), orphans])
	var strict := OS.get_environment("TLS_GROUNDING_STRICT") == "1"
	tree.quit(1 if orphans or not _spy.seen.is_empty() or (strict and _total > 0) else 0)

func _scan(root: Node3D) -> void:
	for batch: MultiMeshInstance3D in root.find_children("*", "MultiMeshInstance3D", true, false):
		if batch.name in BATCHES or batch.name.begins_with("B9") or batch.name.begins_with("Urban_"):
			_batch_bounds(batch)
	var dressing := root.get_node("Props/DistrictDressing")
	_object(dressing.get_node("RestBench"))
	_object(dressing.get_node("RestLantern"))
	for piece in dressing.get_node("B10Setpieces").get_children():
		_object(piece)
	for node in root.find_children("*", "", true, false):
		if node is MeshInstance3D and node.mesh is SphereMesh and node.is_visible_in_tree():
			_counts.sphere_meshes += 1
			# Ignore small bulbs and eye glints. Flag prop-sized sphere placeholders.
			var sphere: AABB = node.global_transform * node.mesh.get_aabb()
			if sphere.get_longest_axis_size() >= 0.5:
				_counts.sphere_slop += 1
				print("[sphere] ", root.get_path_to(node), " ", sphere)
		if node is RigidBody3D:
			_counts["sleeping" if node.sleeping else "active"] += 1
			_object(node)
		elif node is DocumentPickup and node.mounted:
			continue
		elif node.is_in_group("prop") or node.is_in_group("props") or node.is_in_group("monsters") or node.is_in_group("pickup") or node.is_in_group("interactable"):
			_object(node)

func _batch_bounds(batch: MultiMeshInstance3D) -> void:
	var poses: Array = batch.get_meta("spots")
	if poses.size() != batch.multimesh.instance_count:
		push_error("Incomplete placements: " + String(batch.name))
		return
	var boxes: Array[AABB] = []
	for pose in poses:
		var xf: Transform3D = Transform3D(Basis.IDENTITY, pose) if pose is Vector3 else pose
		boxes.append(batch.global_transform * xf * batch.multimesh.mesh.get_aabb())
	if batch.name == &"B9Cars":
		_counts.cars += boxes.size()
	for box in boxes:
		# Stacked decorative crates have no collider. Their lower crate is
		# support only when the upper crate sits directly on its top face.
		var stacked := false
		if batch.name == &"Crates":
			for base in boxes:
				if absf(base.end.y - box.position.y) > GAP:
					continue
				# Barricades stagger the upper row across two lower boxes.
				var overlap := base.grow(GAP).intersection(box)
				if overlap.size.x > GAP and overlap.size.z > GAP:
					stacked = true
					break
		_measure(box, [], stacked, batch.name)

func _object(node: Node) -> void:
	# Measure one assembly so elevated parts (eyes, handles) do not float separately.
	var parts := node.find_children("*", "VisualInstance3D", true, false)
	if node is VisualInstance3D:
		parts.append(node)
	var bounds := AABB()
	for part in parts:
		if part is MeshInstance3D and part.mesh and part.is_visible_in_tree():
			var box: AABB = part.global_transform * part.mesh.get_aabb()
			bounds = bounds.merge(box) if bounds.has_surface() else box
		elif part is MultiMeshInstance3D and part.name == &"LegMeshes":
			var rig: Variant = node.get("_rig")
			for pivot: Node3D in rig._legs:
				var xf := pivot.global_transform.translated_local(Vector3.DOWN * float(rig._leg_len) * 0.5)
				var leg: AABB = xf * part.multimesh.mesh.get_aabb()
				bounds = bounds.merge(leg) if bounds.has_surface() else leg
	var exclude: Array[RID] = []
	if node is PhysicsBody3D:
		exclude.append(node.get_rid())
	for body: PhysicsBody3D in node.find_children("*", "PhysicsBody3D", true, false):
		exclude.append(body.get_rid())
	if not bounds.has_surface() and node is RigidBody3D:
		for shape: CollisionShape3D in node.find_children("*", "CollisionShape3D", true, false):
			if shape.shape and not shape.disabled:
				var box := shape.global_transform * shape.shape.get_debug_mesh().get_aabb()
				bounds = bounds.merge(box) if bounds.has_surface() else box
	if bounds.has_surface():
		_measure(bounds, exclude, false, node.name)

func _measure(box: AABB, exclude: Array[RID], stacked: bool, label: StringName) -> void:
	_counts.checked += 1
	var bottom := box.position.y
	if bottom < BURIED:
		_counts.buried += 1
		if OS.get_environment("TLS_GROUNDING_VERBOSE") == "1":
			print("[buried] ", label, " bottom=", bottom)
	var at := box.get_center()
	at.y = bottom
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.25, at + Vector3.DOWN * 100.0, 0xffffffff, exclude)
	var hit := _space.intersect_ray(query)
	if stacked or bottom < BURIED:
		return
	if hit.is_empty():
		_counts.unsupported += 1
	if hit.is_empty() or bottom - float(hit.position.y) > GAP:
		_counts.floating += 1
		print("[float] ", label, " bottom=", at, " support=", hit.get("position", null))
