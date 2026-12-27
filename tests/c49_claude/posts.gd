extends Node
## No street lamp stands inside anything: a car, a cabinet, a fence, a crate. No old tar or paint lies across a well. All eleven districts.

var _bad := 0
var _posts := 0
var _wells := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for id: StringName in DistrictSceneFactory.DISTRICTS:
		DistrictManager.current_district = String(id)
		var district := DistrictSceneFactory.build(self, id)
		var props: Node = district.get_node("Props")
		for frame in 300:
			if props.get("chunk_progress") >= 1.0:
				break
			await get_tree().process_frame
			if not is_inside_tree():
				return
		for i in 3:
			if not is_inside_tree():
				return
			await get_tree().physics_frame
			if not is_inside_tree():
				return
		var here := 0
		if not is_inside_tree():
			return
		for lamp: Node in get_tree().get_nodes_in_group(&"streetlights"):
			if lamp is Node3D and props.is_ancestor_of(lamp) and lamp.has_node("TLSVisualBody"):
				here += 1
				_judge(id, lamp)
		_posts += here
		_judge_wells(id, district)
		if here == 0:
			_bad += 1
			printerr("POSTS FAIL %s has no posts to look at" % id)
		print("POSTS %s %d" % [id, here])
		district.queue_free()
		await get_tree().process_frame
		if not is_inside_tree():
			return
	if _wells < 40:
		_bad += 1
		printerr("POSTS FAIL only %d wells in the whole town" % _wells)
	print("POSTS DONE posts=%d wells=%d bad=%d" % [_posts, _wells, _bad])
	if not is_inside_tree():
		return
	get_tree().quit(1 if _bad > 0 else 0)


## What is laid flat on the road keeps off the lids and off the open shafts.
func _judge_wells(id: StringName, district: Node) -> void:
	var street := district.get_node("StreetBuilder") as Node3D
	for well: Node in district.get_node("Props/DistrictDressing").get_children():
		if not String(well.name).begins_with("Manhole"):
			continue
		_wells += 1
		var at := street.to_local((well as Node3D).global_position)
		for layer: String in ["RoadDamageMM", "MarkingMM"]:
			var laid := street.get_node(layer) as MultiMeshInstance3D
			for pose: Transform3D in laid.get_meta(&"spots", []):
				if (pose * laid.multimesh.mesh.get_aabb()).grow(0.42).has_point(at):
					_bad += 1
					printerr("POSTS FAIL %s %s lies across %s at %.1f %.1f" % [id, layer, well.name, at.x, at.z])


## The shaft of the post from knee to head height, asked of the physics the player walks into.
func _judge(id: StringName, lamp: Node3D) -> void:
	var shaft := CylinderShape3D.new()
	shaft.radius = 0.12
	shaft.height = 1.2
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shaft
	query.transform = Transform3D(Basis.IDENTITY, lamp.global_position + Vector3.UP * 1.1)
	query.collision_mask = 1
	query.exclude = [(lamp.get_node("TLSVisualBody") as CollisionObject3D).get_rid()]
	for hit: Dictionary in lamp.get_world_3d().direct_space_state.intersect_shape(query, 8):
		_bad += 1
		var body := hit.collider as Node
		var owner_name := String(body.get_path()).get_slice("/Props/", 1) if body != null else "?"
		var part := (body as CollisionObject3D).shape_owner_get_owner((body as CollisionObject3D).shape_find_owner(hit.shape)) as Node if body is CollisionObject3D else null
		printerr("POSTS FAIL %s a post at %.1f %.1f stands in %s %s" % [id, lamp.position.x, lamp.position.z, owner_name, String(part.name) if part != null else ""])
