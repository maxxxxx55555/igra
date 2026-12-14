extends RefCounted
## C6 (the v1.0.0-ship pass): the three guns, each its own shape out of parts (part_mesh.gd) in place of the three boxes the placeholder model scaled to a length. model(id) is the viewmodel in the weapon's frame (the
## muzzle toward -Z, the grip at the origin): a "Body" mesh and the part that works on a shot, "Slide" (pistol), "Bolt" (rifle) or "Pump" (shotgun), which weapon_manager.gd moves back and forward on a shot and a
## reload. mesh_for(id) is the same gun in one mesh, lying on its side, for the one on the ground (weapon_pickup.gd). A gun is 600 triangles at most. Surface 0 is steel, surface 1 the polymer or the wood.

const _Parts := preload("res://scripts/art/part_mesh.gd")
const _FINISH := preload("res://assets/textures/surfaces/streetlight_metal_512.webp")
const _WOOD := preload("res://assets/textures/surfaces/wood_512.webp")
const _ACCENT := {&"pistol": Color(0.10, 0.10, 0.11), &"rifle": Color(0.30, 0.20, 0.12), &"shotgun": Color(0.34, 0.22, 0.12)}
## The model sits this far ahead of the hand: the stock of a rifle would stand a hand from the camera and fill a quarter of the screen.
const HELD_FORWARD_M: float = 0.1
const MOVING: Dictionary = {&"pistol": "Slide", &"rifle": "Bolt", &"shotgun": "Pump"}

static var _materials: Dictionary = {}

static func _p(kind: StringName, size: Vector3, at: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, accent: bool = false) -> Array:
	return _Parts.part(kind, size, at, rot, 1 if accent else 0)

## [parts that stay, parts that move] of a gun.
static func _parts(id: StringName) -> Array:
	match id:
		&"rifle":
			return [[_p(&"box", Vector3(0.044, 0.06, 0.28), Vector3(0, 0.01, -0.14)), _p(&"cyl", Vector3(0.011, 0.4, 0.011), Vector3(0, 0.025, -0.48), Vector3(90, 0, 0)),
				_p(&"box", Vector3(0.046, 0.045, 0.22), Vector3(0, 0, -0.34), Vector3.ZERO, true), _p(&"box", Vector3(0.028, 0.12, 0.05), Vector3(0, -0.085, -0.16), Vector3(14, 0, 0)),
				_p(&"box", Vector3(0.034, 0.09, 0.04), Vector3(0, -0.075, -0.01), Vector3(-18, 0, 0), true), _p(&"box", Vector3(0.04, 0.085, 0.12), Vector3(0, -0.01, 0.1), Vector3(-6, 0, 0), true),
				_p(&"box", Vector3(0.004, 0.03, 0.004), Vector3(0, 0.058, -0.67)), _p(&"box", Vector3(0.02, 0.015, 0.01), Vector3(0, 0.047, -0.05)), _p(&"tor", Vector3(0.01, 0.022, 0), Vector3(0, -0.04, -0.06), Vector3(0, 0, 90))],
				[_p(&"box", Vector3(0.026, 0.02, 0.09), Vector3(0.012, 0.03, -0.17)), _p(&"cyl", Vector3(0.006, 0.04, 0.006), Vector3(0.04, 0.03, -0.14), Vector3(0, 0, 90)), _p(&"sph", Vector3(0.02, 0.02, 0.02), Vector3(0.062, 0.03, -0.14))]]
		&"shotgun":
			return [[_p(&"box", Vector3(0.046, 0.065, 0.17), Vector3(0, 0.005, -0.085)), _p(&"cyl", Vector3(0.014, 0.5, 0.014), Vector3(-0.0155, 0.035, -0.43), Vector3(90, 0, 0)),
				_p(&"cyl", Vector3(0.014, 0.5, 0.014), Vector3(0.0155, 0.035, -0.43), Vector3(90, 0, 0)), _p(&"box", Vector3(0.012, 0.006, 0.5), Vector3(0, 0.052, -0.43)),
				_p(&"box", Vector3(0.042, 0.09, 0.13), Vector3(0, -0.02, 0.105), Vector3(-8, 0, 0), true), _p(&"box", Vector3(0.036, 0.08, 0.04), Vector3(0, -0.065, 0), Vector3(-16, 0, 0), true),
				_p(&"sph", Vector3(0.01, 0.01, 0.01), Vector3(0, 0.058, -0.67)), _p(&"tor", Vector3(0.01, 0.022, 0), Vector3(0, -0.045, -0.07), Vector3(0, 0, 90))],
				[_p(&"cyl", Vector3(0.02, 0.2, 0.02), Vector3(0, -0.005, -0.36), Vector3(90, 0, 0)), _p(&"box", Vector3(0.056, 0.05, 0.2), Vector3(0, -0.015, -0.36), Vector3.ZERO, true)]]
	return [[_p(&"box", Vector3(0.034, 0.028, 0.15), Vector3(0, 0, -0.075)), _p(&"tor", Vector3(0.012, 0.026, 0), Vector3(0, -0.035, -0.07), Vector3(0, 0, 90)), _p(&"box", Vector3(0.008, 0.026, 0.01), Vector3(0, -0.026, -0.065)),
			_p(&"box", Vector3(0.034, 0.10, 0.052), Vector3(0, -0.06, 0.012), Vector3(-14, 0, 0), true)],
			[_p(&"box", Vector3(0.032, 0.036, 0.19), Vector3(0, 0.032, -0.105)), _p(&"cyl", Vector3(0.009, 0.03, 0.009), Vector3(0, 0.033, -0.215), Vector3(90, 0, 0)),
			_p(&"box", Vector3(0.006, 0.01, 0.01), Vector3(0, 0.054, -0.19)), _p(&"box", Vector3(0.018, 0.01, 0.01), Vector3(0, 0.054, -0.015))]]

## The viewmodel of a gun: Node3D "WeaponModel" with the children "Body" and the moving part (MOVING[id]), steel and the gun's accent on them.
static func model(id: StringName) -> Node3D:
	var parts: Array = _parts(id)
	var root := Node3D.new()
	root.name = "WeaponModel"
	root.position.z = -HELD_FORWARD_M
	for i in 2:
		var piece := MeshInstance3D.new()
		piece.name = "Body" if i == 0 else String(MOVING[id])
		piece.mesh = _Parts.build(parts[i])
		var mats: Array[Material] = _gun_materials(id)
		for s in piece.mesh.get_surface_count():
			piece.set_surface_override_material(s, mats[s])
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(piece)
	return root

## The gun on the ground, in one mesh, on its side.
static func mesh_for(id: StringName) -> Mesh:
	var parts: Array = _parts(id)
	return _Parts.build(parts[0] + parts[1], Transform3D(Basis(Vector3.BACK, PI / 2.0), Vector3.ZERO))

static func _gun_materials(id: StringName) -> Array[Material]:
	if not _materials.has(id):
		var steel := StandardMaterial3D.new()
		steel.albedo_color = Color(0.65, 0.80, 0.98)
		steel.albedo_texture = _FINISH
		steel.uv1_scale = Vector3(0.32, 0.23, 1.0)
		steel.uv1_offset = Vector3(0.07, 0.28, 0.0)
		steel.metallic = 0.46
		steel.metallic_specular = 0.24
		steel.roughness = 0.43
		# A very low steel floor keeps the silhouette legible against DARK
		# without changing the world exposure or adding a light.
		steel.emission_enabled = true
		steel.emission = Color(0.040, 0.055, 0.074)
		var accent := StandardMaterial3D.new()
		accent.albedo_color = _ACCENT[id]
		if id != &"pistol":
			accent.albedo_texture = _WOOD
			accent.albedo_color = Color(1.0, 0.90, 0.73) if id == &"shotgun" else Color(0.85, 0.72, 0.58)
			accent.uv1_scale = Vector3(0.40, 0.32, 1.0)
			accent.uv1_offset = Vector3(0.12, 0.28, 0.0)
		accent.roughness = 0.68
		accent.metallic_specular = 0.12
		var pair: Array[Material] = [steel, accent]
		_materials[id] = pair
	return _materials[id]

## In the frame of WeaponModel, not the camera.
static func tip_offset(id: StringName) -> Vector3:
	if id == &"pistol":
		return Vector3(0.0, 0.032, -0.232)
	return Vector3(0.0, 0.035 if id == &"shotgun" else 0.025, -0.683)


## The shared B10 mesh was authored for a single hold. Keep its two LODs,
## colours and grip origin; fit the disconnected cuff rims to each palm and
## bring the support glove forward on the long silhouettes. Never edit the
## imported resource shared with other held items.
static func fit_gloves(weapon: Node3D, id: StringName) -> ShaderMaterial:
	var grip: ShaderMaterial
	if id == &"shotgun":
		# UV2.x is a baked per-vertex follow weight. Move the support palm
		# with the pump, fading to zero at the cuff. Both LODs share one
		# float and the original vertex colours. No per-frame mesh rebuild.
		var shader := Shader.new()
		shader.code = "shader_type spatial;\n" \
			+ "uniform float support_travel = 0.0;\n" \
			+ "void vertex() { VERTEX.z += UV2.x * support_travel; }\n" \
			+ "void fragment() { ALBEDO = COLOR.rgb; ROUGHNESS = 0.78; }"
		grip = ShaderMaterial.new()
		grip.shader = shader
	var reach := -0.035 if id == &"pistol" else (0.19 if id == &"shotgun" else 0.16)
	for path: NodePath in [^"FirstPersonHands", ^"FirstPersonHandsLOD"]:
		var hand := weapon.get_node(path) as MeshInstance3D
		var arrays := hand.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var follow := PackedVector2Array()
		if grip != null:
			follow.resize(vertices.size())
		for i in vertices.size():
			var v := vertices[i]
			var c := colors[i]
			if c.r < 0.105 or c.r > 0.16:
				# The rear cuff edge stays put at the bottom of the frame.
				if v.x < 0.0:
					var fit := clampf((0.16 - v.z) / 0.26, 0.0, 1.0)
					v += Vector3(0.027, 0.094, -0.034 - reach) * fit
					if grip != null:
						follow[i] = Vector2(fit, 0.0)
				else:
					var fit := clampf((0.30 - v.z) / 0.28, 0.0, 1.0)
					v += Vector3(-0.024, 0.067, 0.0) * fit
			elif v.z < -0.08:
				v += Vector3(0.032, -0.005, -reach)
				if grip != null:
					follow[i] = Vector2.RIGHT
			else:
				v.x *= 0.81
			vertices[i] = v
		if grip != null:
			arrays[Mesh.ARRAY_TEX_UV2] = follow
			hand.material_override = grip
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var fitted := ArrayMesh.new()
		fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		hand.mesh = fitted
	return grip
