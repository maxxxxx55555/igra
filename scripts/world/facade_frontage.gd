extends Node3D
## Four shared mesh/material batches give the skyline human scale without new
## lights, collision or navigation. All projection stays within the ring's apron.

const _PBR := preload("res://scripts/world/pbr_sets.gd")
const SERVICE_DISTRICTS: Array[StringName] = [&"warehouses", &"industrial", &"substation", &"power_station", &"gas_station"]

var _frames: Array[Transform3D] = []
var _recesses: Array[Transform3D] = []
var _metal: Array[Transform3D] = []
var _roof: Array[Transform3D] = []
var _rng := RandomNumberGenerator.new()
var _service: bool = false
var _block_index := 0
var _district: StringName
var _bay_index := 0
# Run, depth, pitch: the same shared iron/concrete meshes, distinct civic eaves.
const EAVES := {
	&"residential": Vector3(0.89, 0.78, 0.0), &"school": Vector3(1.17, 0.97, 14.0),
	&"hospital": Vector3(1.48, 1.16, 0.0), &"gas_station": Vector3(1.27, 1.17, 0.0),
	&"police": Vector3(1.02, 0.79, 0.0), &"warehouses": Vector3(0.50, 1.09, -10.0),
	&"industrial": Vector3(0.69, 0.94, -8.0), &"substation": Vector3(0.41, 0.68, 18.0),
	&"power_station": Vector3(0.60, 0.90, 0.0),
}

func begin(district_id: StringName) -> void:
	_rng.seed = hash("frontage_" + String(district_id))
	_service = district_id in SERVICE_DISTRICTS
	_district = district_id
	_block_index = 0
	_bay_index = 0
	# Where the doors are, for what waits at them (scripts/enemies/starukha_3d.gd).
	add_to_group(&"doorways")
	set_meta(&"spots", [])

## Return the entry's horizontal interval so the caller can leave windows clear.
func add_block(frame: Transform3D, size: Vector3) -> Vector2:
	var width: float = 3.4 if _service else 1.22
	var height: float = 2.8 if _service else 2.25
	var x: float = -size.x * 0.5 + 2.3 if not _service else 0.0
	var door := frame.translated_local(Vector3(x, 0.0, 0.0))
	_doorway(door, width, height)
	var spec: Vector3 = EAVES.get(_district, Vector3(0.9, 1.0, 0.0))
	var run := width + spec.x
	var canopy_y := height + 0.42
	var pitch := deg_to_rad(spec.z)
	var front := spec.y * cos(pitch)
	var lip_y := canopy_y - spec.y * sin(pitch)
	_box(_metal, door, Vector3(0, (lip_y + canopy_y) * 0.5, front * 0.5), Vector3(run, 0.105, spec.y), Vector3(spec.z, 0, 0))
	_box(_frames, door, Vector3(0, lip_y - 0.045, front), Vector3(run, 0.14, 0.075))
	for side: float in [-1.0, 1.0]:
		var x_brace := side * (run * 0.5 - 0.10)
		var wall_y := height + 0.04
		var dz := maxf(front - 0.14, 0.1)
		var dy := lip_y - 0.10 - wall_y
		_box(_metal, door, Vector3(x_brace, wall_y + dy * 0.5, 0.14 + dz * 0.5), Vector3(0.060, 0.060, Vector2(dz, dy).length()), Vector3(-rad_to_deg(atan2(dy, dz)), 0, 0))
	if _service:
		# Broad shutter slats, side guides and a central latch read as a service bay.
		for row: int in 13:
			_box(_metal, door, Vector3(0.0, 0.18 + row * 0.20, 0.32), Vector3(width - 0.10, 0.055, 0.08))
		_box(_metal, door, Vector3(0.0, 0.42, 0.38), Vector3(0.42, 0.06, 0.06))
	else:
		_box(_metal, door, Vector3(width * 0.32, 1.02, 0.36), Vector3(0.055, 0.28, 0.08))
		_box(_metal, door, Vector3(0.0, height * 0.68, 0.32), Vector3(width - 0.12, 0.05, 0.06))
		# A second blank panel is a sealed display window, not a false interaction.
		var display_x: float = size.x * 0.5 - 2.0
		_box(_recesses, frame, Vector3(display_x, 1.05, 0.24), Vector3(1.5, 1.34, 0.08))
		for y: float in [0.42, 1.06, 1.69]:
			_box(_metal, frame, Vector3(display_x, y, 0.34), Vector3(1.58, 0.08, 0.12))
	if not _service:
		_box(_frames, door, Vector3(0.0, height + 0.21, 0.32), Vector3(width + 0.65, 0.07, 0.51))
		_box(_metal, door, Vector3(0.0, 0.49, 0.30), Vector3(width - 0.16, 0.39, 0.025))
	if _block_index % 3 == 0 or _block_index == 1:
		_district_bay(frame, size, x, width)
	_block_index += 1
	_roofline(frame, size)
	# A few district-specific silhouettes must survive mobile LOD.
	# Use the existing frame batch, and leave some quiet roofs between.
	if _rng.randf() < 0.47:
		_profile(frame, size)
	return Vector2(x, width)

# Outer reveals shade the actual door plane. Kickplates and the two
# pressed jambs share the existing recess and frame batches.
func _doorway(door: Transform3D, width: float, height: float) -> void:
	(get_meta(&"spots", []) as Array).append(door)
	# Sit ahead of the existing base course (0.18 m) but behind the entry jambs.
	_box(_recesses, door, Vector3(0.0, height * 0.5, 0.24), Vector3(width, height, 0.08))
	for side: float in [-1.0, 1.0]:
		_box(_frames, door, Vector3(side * (width * 0.5 + 0.16), height * 0.5, 0.20), Vector3(0.26, height, 0.38))
	_box(_frames, door, Vector3(0.0, height + 0.13, 0.20), Vector3(width + 0.58, 0.26, 0.38))
	_box(_frames, door, Vector3(0.0, 0.09, 0.30), Vector3(width + 0.6, 0.18, 0.58))

## The door of a cottage or a shop (scripts/world/house_row.gd): lower, and under a roof or an awning that is already there.
func add_door(frame: Transform3D, x: float, low := true) -> void:
	var door := frame.translated_local(Vector3(x, 0.0, -0.12))
	var width := 0.92 if low else 1.12
	var height := 1.98 if low else 2.18
	_doorway(door, width, height)
	_box(_metal, door, Vector3(width * 0.34, 1.0, 0.32), Vector3(0.05, 0.22, 0.09))
	_box(_metal, door, Vector3(0.0, 0.34, 0.29), Vector3(width - 0.14, 0.30, 0.025))

## The pot and its cap on a cottage stack.
func add_flue(frame: Transform3D, at: Vector3, girth: float) -> void:
	for side: float in ([-0.2, 0.2] if girth > 0.7 else [0.0]):
		_box(_roof, frame, at + Vector3(side, 0.17, 0.0), Vector3(0.24, 0.36, 0.24))
		_box(_recesses, frame, at + Vector3(side, 0.36, 0.0), Vector3(0.17, 0.03, 0.17))

func _profile(frame: Transform3D, size: Vector3) -> void:
	var roof := frame.translated_local(Vector3(_rng.randf_range(-0.18, 0.18) * size.x, size.y, -0.42 * size.z))
	match _district:
		&"residential", &"hospital", &"school":
			# Lift head-house, flat ventilation gallery or a shallow cornice.
			var h := 2.3 if _district == &"residential" else (1.0 if _district == &"hospital" else 0.34)
			var span := size.x * (0.34 if _district == &"residential" else 0.58)
			_box(_frames, roof, Vector3(0.0, h * 0.5, 0.0), Vector3(span, h, 2.3))
			_box(_frames, roof, Vector3(0.0, h + 0.11, 0.0), Vector3(span + 0.5, 0.22, 2.8))
		&"warehouses", &"industrial":
			# Sawtooth north lights on the long roofs.
			var run := minf(size.x * 0.25, 3.6)
			for side: float in [-0.5, 0.5]:
				_box(_frames, roof, Vector3(side * run, 0.40, 0.0), Vector3(run * 1.07, 0.25, 2.5), Vector3(0.0, 0.0, 21.0))
				_box(_frames, roof, Vector3((side + 0.47) * run, 0.48, 0.0), Vector3(0.20, 1.0, 2.5))
		&"gas_station":
			_box(_frames, frame, Vector3(0.0, size.y, 0.36), Vector3(size.x, 0.42, 0.85))
		&"police", &"substation", &"power_station":
			var h := 3.8 if _district == &"police" else 2.2
			_box(_frames, roof, Vector3(0.0, h * 0.5, 0.0), Vector3(0.19, h, 0.19))
			_box(_frames, roof, Vector3(0.0, h - 0.48, 0.0), Vector3(2.6, 0.13, 0.13))

# The ground-storey bay uses the same four instancing arrays as an ordinary
# entry. Keep the relief inside the frontage apron and the door interval free.
func _district_bay(frame: Transform3D, size: Vector3, door_x: float, door_w: float) -> void:
	var dir := 1.0 if door_x <= 0.0 else -1.0
	var free_span := size.x * 0.5 - dir * door_x - door_w * 0.5 - 0.56
	if free_span < 2.0:
		return
	var w := minf(free_span - 0.29, 2.97)
	var x := door_x + dir * (door_w * 0.5 + 0.42 + w * 0.5)
	var bay := frame.translated_local(Vector3(x, 0.0, 0.34))
	match _district:
		&"residential":
			for j in 6:
				_box(_frames, bay, Vector3((j - 2.5) * w / 6.0, 1.43, 0.07), Vector3(0.14, 2.78, 0.35), Vector3(0, 22, 0))
			_box(_frames, bay, Vector3(0, 2.82, 0.09), Vector3(w, 0.18, 0.40))
		&"school":
			for s: float in [-1, 1]:
				_box(_frames, bay, Vector3(s * w * 0.43, 1.18, 0), Vector3(0.27, 2.36, 0.36))
			for j in 3:
				_box(_frames, bay, Vector3(0, 2.30 + j * 0.16, 0), Vector3(w * (1.0 - j * 0.17), 0.16, 0.32))
		&"hospital":
			_box(_frames, bay, Vector3(0, 2.12, 0.13), Vector3(w, 0.14, 0.65))
			_box(_frames, bay, Vector3(0, 2.55, 0), Vector3(0.23, 0.81, 0.23))
			_box(_frames, bay, Vector3(0, 2.55, 0.04), Vector3(0.79, 0.23, 0.23))
			for s: float in [-1, 1]:
				_box(_metal, bay, Vector3(s * w * 0.43, 1.03, 0.22), Vector3(0.10, 2.06, 0.11))
		&"gas_station":
			_box(_frames, bay, Vector3(0, 1.09, 0.08), Vector3(w * 0.67, 2.18, 0.32))
			for j in 4:
				_box(_metal, bay, Vector3(0, 0.61 + j * 0.34, 0.26), Vector3(w * 0.53, 0.19, 0.11))
			_box(_frames, bay, Vector3(0, 2.28, 0.1), Vector3(w, 0.20, 0.54))
		&"police":
			_box(_frames, bay, Vector3(0, 0.44, 0.07), Vector3(w, 0.88, 0.37))
			for j in 5:
				_box(_frames, bay, Vector3((j - 2) * w * 0.19, 1.49, 0.1), Vector3(0.085, 1.25, 0.13))
			_box(_metal, bay, Vector3(0, 2.11, 0.09), Vector3(w, 0.12, 0.25))
		&"warehouses":
			for s: float in [-1, 1]:
				_box(_frames, bay, Vector3(s * w * 0.36, 0.59, 0.10), Vector3(w * 0.21, 1.18, 0.37))
			_box(_frames, bay, Vector3(0, 1.21, 0.17), Vector3(w, 0.19, 0.58))
			for j in 6:
				_box(_metal, bay, Vector3((j - 2.5) * w / 6.0, 1.93, 0.06), Vector3(0.09, 1.21, 0.15))
		&"industrial":
			for j in 3:
				_box(_frames, bay, Vector3(0, 1.14 + j * 0.44, 0.15), Vector3(w, 0.19, 0.24))
			for s: float in [-1, 1]:
				_box(_metal, bay, Vector3(s * w * 0.36, 1.46, 0.23), Vector3(0.17, 1.57, 0.21))
		&"substation":
			for j in 7:
				_box(_frames, bay, Vector3((j - 3) * w / 7.0, 1.18, 0.08), Vector3(0.10, 2.26, 0.43))
			_box(_metal, bay, Vector3(0, 2.34, 0.08), Vector3(w, 0.16, 0.38))
		&"power_station":
			for s: float in [-1, 1]:
				_box(_frames, bay, Vector3(s * w * 0.36, 1.34, 0.10), Vector3(0.27, 2.70, 0.45), Vector3(0, 0, s * 7))
			for j in 4:
				_box(_metal, bay, Vector3(0, 0.73 + j * 0.41, 0.02), Vector3(w * 0.54, 0.19, 0.20), Vector3(18, 0, 0))

func add_balcony(frame: Transform3D, x: float, y: float) -> void:
	_bay_index += 1
	var rail := frame.translated_local(Vector3(x, y - 0.65, 0.0))
	_box(_metal, rail, Vector3(0.0, 0.88, 0.73), Vector3(1.5, 0.06, 0.06))
	_box(_metal, rail, Vector3(0.0, 0.10, 0.73), Vector3(1.5, 0.045, 0.045))
	# Alternate cast panels and open iron rails, with visible end returns.
	# The cast apron survives Medium in the existing masonry frame batch.
	if _district == &"residential" and _bay_index % 3 != 0:
		_box(_frames, rail, Vector3(0.0, 0.35, 0.71), Vector3(1.49, 0.65, 0.085))
		for side: float in [-0.73, 0.73]:
			_box(_frames, rail, Vector3(side, 0.35, 0.39), Vector3(0.058, 0.65, 0.68))
	for post: int in 6:
		_box(_metal, rail, Vector3(-0.73 + post * 0.292, 0.47, 0.73), Vector3(0.035, 0.88, 0.035))
	for side: float in [-0.73, 0.73]:
		_box(_metal, rail, Vector3(side, 0.88, 0.37), Vector3(0.05, 0.06, 0.73))

func _roofline(frame: Transform3D, size: Vector3) -> void:
	var x: float = size.x * _rng.randf_range(-0.28, 0.28)
	var roof := frame.translated_local(Vector3(x, size.y, -size.z * 0.24))
	var chimney_height: float = _rng.randf_range(1.0, 2.3) if _service else _rng.randf_range(0.8, 1.35)
	_box(_roof, roof, Vector3(0.0, chimney_height * 0.5, 0.0), Vector3(0.72, chimney_height, 0.90))
	_box(_roof, roof, Vector3(0.0, chimney_height + 0.07, 0.0), Vector3(0.92, 0.14, 1.10))
	_box(_recesses, roof, Vector3(0.0, chimney_height + 0.15, 0.0), Vector3(0.53, 0.035, 0.64))
	# Aerial crossbars remain a silhouette; there is no emissive roof ornament.
	var mast := frame.translated_local(Vector3(-size.x * 0.32, size.y, -size.z * 0.55))
	_box(_metal, mast, Vector3(0.0, 1.5, 0.0), Vector3(0.055, 3.0, 0.055))
	_box(_metal, mast, Vector3(0.0, 2.6, 0.0), Vector3(1.8, 0.045, 0.045))
	for crossbar: int in 4:
		_box(_metal, mast, Vector3(-0.7 + crossbar * 0.45, 2.6, 0.0), Vector3(0.035, 0.035, 0.42 + crossbar * 0.13))
	# Thin copings cast a shadow over the face; machine-room louvers sit
	# against the flue and do not float on a taller district's roof.
	if _block_index % 3 == 1:
		_box(_frames, frame, Vector3(0, size.y - 0.07, 0.08), Vector3(size.x + 0.26, 0.18, 0.44))
		if _service or _district == &"residential":
			for slot in 3:
				_box(_metal, roof, Vector3(0, chimney_height * (0.35 + 0.16 * slot), 0.46), Vector3(0.55, 0.052, 0.065))
	# Interrupted parapets add a second roof edge instead of another plain cube.
	for side: float in [-1.0, 1.0]:
		_box(_roof, frame, Vector3(side * size.x * 0.5, size.y + 0.18, -size.z * 0.5), Vector3(0.20, 0.36, size.z))

func finish(detail: float) -> void:
	_batch("EntryFrames", _frames, "cracked_concrete", Color(0.20, 0.20, 0.18))
	_batch("Recesses", _recesses, "rusted_metal", Color(0.075, 0.095, 0.10))
	_batch("Metalwork", _metal, "rusted_metal", Color(0.16, 0.15, 0.13))
	_batch("RoofHardware", _roof, "painted_brick", Color(0.18, 0.17, 0.15))
	set_detail(detail)
	_frames.clear()
	_recesses.clear()
	_metal.clear()
	_roof.clear()

func set_detail(detail: float) -> void:
	for node_name: String in ["Metalwork", "RoofHardware", "Recesses"]:
		var node := get_node_or_null(node_name) as Node3D
		if node != null:
			node.visible = detail >= 2.0

func _box(batch: Array[Transform3D], frame: Transform3D, at: Vector3, size: Vector3, degrees: Vector3 = Vector3.ZERO) -> void:
	var angles := Vector3(deg_to_rad(degrees.x), deg_to_rad(degrees.y), deg_to_rad(degrees.z))
	batch.append(frame * Transform3D(Basis.from_euler(angles) * Basis.from_scale(size), at))

func _batch(node_name: String, transforms: Array[Transform3D], texture_set: String, tint: Color) -> void:
	if transforms.is_empty():
		return
	var mat := _PBR.apply(StandardMaterial3D.new(), texture_set)
	mat.emission_enabled = false
	# Box instances stretch from thin posts to long rails. Anchor the grain in metres.
	mat.uv1_world_triplanar = true
	mat.albedo_color = tint.lightened(0.12)
	# The existing ORM maps modulate these responses. Glancing light
	# catches worn rails and damp jambs but falls away inside the reveal.
	if node_name == "EntryFrames":
		mat.roughness = 0.86
		mat.metallic_specular = 0.28
		mat.normal_scale = 0.74
	elif node_name == "Metalwork":
		mat.roughness = 0.72
		mat.metallic_specular = 0.36
		mat.metallic = 0.24
	elif node_name == "Recesses":
		mat.albedo_color = tint
		mat.normal_scale = 0.38
		mat.metallic_specular = 0.12
		mat.roughness = 0.98
		mat.metallic = 0.06
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = BoxMesh.new()
	mm.instance_count = transforms.size()
	for i: int in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mesh := MultiMeshInstance3D.new()
	mesh.name = node_name
	mesh.multimesh = mm
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
