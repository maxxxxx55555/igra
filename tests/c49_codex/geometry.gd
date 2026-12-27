extends Node

var failures := 0
var inspected := 0

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var tree := get_tree()
	for id in DistrictSceneFactory.DISTRICTS:
		DistrictManager.current_district = String(id)
		var district := DistrictSceneFactory.build(self, id)
		var props := district.get_node("Props") as CityStreetProps
		for frame in 180:
			if props.chunk_progress >= 1.0:
				break
			await tree.process_frame
		await tree.process_frame
		await tree.physics_frame
		await tree.physics_frame
		if not is_inside_tree() or not is_instance_valid(district) or not is_instance_valid(props):
			return
		var streets := district.get_node("StreetBuilder") as StreetBuilder
		var roads := streets.road_footprints()
		var before := inspected
		for lamp in props.get_children():
			if lamp is Node3D and lamp.is_in_group(&"streetlights"):
				_check_lamp(lamp, roads, streets.sidewalk_width)
		if inspected == before or props.chunk_progress < 1.0:
			failures += 1
		for category in ["Crates", "Hydrants", "Barrels", "Bins"]:
			var batch := props.get_node_or_null("DistrictDressing/" + category) as MultiMeshInstance3D
			if batch != null:
				var body: StaticBody3D = null
				for child in batch.get_children():
					if child is StaticBody3D and child.get_meta(&"tls_prop_solids", false):
						body = child
						break
				if body == null or (body.collision_layer & 1) == 0 or body.get_child_count() != batch.multimesh.instance_count:
					printerr("FAIL solid dressing missing ", id, " ", category)
					failures += 1
		# Verify all solid production/urban props across D1-D11 carry persistent layer-1 colliders.
		var dressing := props.get_node_or_null("DistrictDressing")
		if dressing != null:
			var prod := dressing.get_node_or_null("ProductionProps")
			var urban := dressing.get_node_or_null("UrbanSetDressing")
			for holder: Node in [prod, urban]:
				if holder == null:
					continue
				var expected := 0
				for child in holder.get_children():
					if child is MultiMeshInstance3D and child.name in [&"B9Cars", &"B9Fences", &"B9Cabinets", &"B9Carts", &"Urban_Wreck", &"Urban_Barrier", &"Urban_Cabinet", &"Urban_Pipes", &"Urban_Pallets", &"Urban_Sacks", &"Urban_Tyres"] and child.has_meta(&"spots"):
						expected += (child.get_meta(&"spots") as Array).size()
				if expected > 0:
					var found := 0
					for child in holder.get_children():
						if child is StaticBody3D and child.get_meta(&"tls_prop_solids", false) and (child.collision_layer & 1) != 0:
							found += child.get_child_count()
					if found < expected:
						printerr("FAIL solid urban/prod mismatch ", id, " ", holder.name, " ", found, "/", expected)
						failures += 1
		# Verify building colliders + perimeter boundary walls exist in every district D1-D11.
		var bcol := district.find_child("BuildingColliders", true, false) as StaticBody3D
		var gbody := district.find_child("GroundBody", true, false) as StaticBody3D
		if bcol == null or (bcol.collision_layer & 1) == 0 or bcol.get_child_count() == 0:
			printerr("FAIL missing BuildingColliders ", id)
			failures += 1
		if gbody == null or (gbody.collision_layer & 1) == 0 or gbody.get_child_count() < 5:
			printerr("FAIL missing perimeter GroundBody ", id)
			failures += 1
		# Verify non-empty pooled monster patrols target across every district D1-D11.
		var pool := district.get_node_or_null("EnemyPool")
		var tgt := 0
		if pool != null and pool.has_method(&"_target_count"):
			tgt = int(pool.call(&"_target_count", id))
			if tgt < 4:
				printerr("FAIL patrol target too low ", id, " ", tgt)
				failures += 1
		print("C49_D=%s lamps=%d target_mobs=%d" % [id, inspected - before, tgt])
		district.queue_free()
		await tree.process_frame
	await tree.process_frame
	print("C49 geometry districts=%d lamps=%d failures=%d" % [DistrictSceneFactory.DISTRICTS.size(), inspected, failures])
	tree.quit(1 if failures != 0 else 0)

func _check_lamp(lamp: Node3D, roads: Array[Rect2], walk: float) -> void:
	inspected += 1
	var base := Vector2(lamp.position.x, lamp.position.z)
	var bulb := lamp.transform * (lamp.get_node("SpotLight") as Node3D).position
	var on_kerb := false
	for road in roads:
		if road.grow(walk + 0.235).has_point(base):
			failures += 1
		if road.grow(walk + 0.26).has_point(base) and road.grow(walk - 0.8).has_point(Vector2(bulb.x, bulb.z)):
			on_kerb = true
	var solid := lamp.get_node("TLSVisualBody") as StaticBody3D
	var shape := solid.get_node("TLSVisualBodyShape") as CollisionShape3D
	if not on_kerb or (solid.collision_layer & 1) == 0 or not shape.shape is CylinderShape3D:
		failures += 1
		return
	var centre := lamp.global_position + Vector3.UP * 1.5
	var ray := PhysicsRayQueryParameters3D.create(centre + lamp.global_basis.x * 0.4, centre, 1)
	if lamp.get_world_3d().direct_space_state.intersect_ray(ray).get("collider") != solid:
		failures += 1
