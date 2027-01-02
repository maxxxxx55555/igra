extends SceneTree

const _VEH := preload("res://scripts/art/soviet_vehicles.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var fails := 0
	# Sedan, police, ambulance, van. Only service vehicles retain markings and beacon.
	var expected := [2, 4, 4, 2]
	for v in [0, 1, 2, 3]:
		var m: ArrayMesh = _VEH.build_mesh(v, 0)
		var bb: AABB = m.get_aabb()
		var ok: bool = m.get_surface_count() == expected[v] and absf(bb.position.y) <= 0.03 and bb.size.x >= 3.8
		if not ok:
			fails += 1
		print("[W08_VEH] v=%d surf=%d min_y=%.4f ok=%s" % [v, m.get_surface_count(), bb.position.y, str(ok)])
	quit(0 if fails == 0 else 1)
