extends SceneTree
## godot --headless --path . --script res://tools/blender/check_hero_catalog.gd
## Holds the catalog of D4-D11 against the baked models: size, foot, triangles, maps with mipmaps, solids inside the model.

const MAX_TRIS := 2200
const SLACK := 0.004

var _bad := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var catalog := DistrictHeroAccentsCatalog
	for district: StringName in catalog.HEROES:
		var hero: Dictionary = catalog.HEROES[district]
		if not ResourceLoader.exists("res://assets/models/period_1980s/%s.glb" % hero["prop"]):
			_need(false, district, "the model is not imported")
			continue
		var node := catalog.place(district)
		var mesh := (node as MeshInstance3D).mesh as ArrayMesh
		var found := mesh.get_aabb()
		var told: AABB = hero["aabb"]
		_need(found.position.distance_to(told.position) < SLACK and found.size.distance_to(told.size) < SLACK, district, "size is %s, the catalog says %s" % [found, told])
		_need(absf(found.position.y) < 0.0005, district, "does not stand on y = 0")
		var tris := 0
		for i in mesh.get_surface_count():
			tris += mesh.surface_get_array_index_len(i) / 3
			var skin := mesh.surface_get_material(i) as StandardMaterial3D
			_need(not skin.emission_enabled, district, "gives light")
			for map: Texture2D in [skin.albedo_texture, skin.normal_texture, skin.roughness_texture]:
				_need(map != null and map.get_image().has_mipmaps(), district, "a map is missing or has no mipmaps")
		_need(tris <= MAX_TRIS, district, "%d triangles" % tris)
		var room := told.grow(0.012)
		for solid: AABB in hero["solids"]:
			_need(room.encloses(solid), district, "a solid stands out of the model: %s" % solid)
			_need(not (hero["walk"] as AABB).grow(-0.05).intersects(solid) or solid.size.y <= 0.16, district, "a solid blocks the walk: %s" % solid)
		_need((node.get_node("Solids") as StaticBody3D).collision_layer == 1, district, "solids are not on layer 1")
		print("HERO %s tris=%d aabb=%s solids=%d" % [district, tris, found, (hero["solids"] as Array).size()])
		node.free()
	print("HERO_CATALOG bad=%d" % _bad)
	quit(mini(_bad, 1))


func _need(ok: bool, district: StringName, what: String) -> void:
	if not ok:
		_bad += 1
		printerr("HERO %s: %s" % [district, what])
