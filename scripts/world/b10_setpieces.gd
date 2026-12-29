extends Node3D
## B10 zone set pieces (2026-11-16): the three content-plan zones the store
## recipes need, wired as visual-only world dressing (no collision, no
## navigation, no interactable): the residential playground (yard swing,
## sandbox, chalk sun), the park Keeper's shed (work bench, brass work lamp,
## shortwave radio, papers) and the industrial Workshop B bench under its
## overhead lamp. Both work lights follow their district's power.

const _PBR := preload("res://scripts/world/pbr_sets.gd")
const _PICKUP := preload("res://scripts/art/pickup_meshes.gd")
const _VEHICLES := preload("res://scripts/art/soviet_vehicles.gd")
const BRASS := Color("#c9a24a")
const SODIUM := Color("#ffb36a")
const CHALK := Color(0.72, 0.72, 0.68)
const GROUND_Y: float = 0.06
const ALBEDO_SET_MEAN: float = 0.38

var _models: Script
var _district_id: StringName
var _lamp: Light3D
var _lamp_energy: float
var _bulb_mat: StandardMaterial3D
var _bulb_energy: float
var _lens_mat: StandardMaterial3D
var _totem_mat: StandardMaterial3D

func build(district_id: StringName, clear: Array[Vector2], grid: float) -> void:
	# Discover the sibling package only when installed.
	var library_path := "res://scripts/world".path_join("glb_asset_library.gd")
	if ResourceLoader.exists(library_path):
		_models = load(library_path) as Script
		_upgrade_production(district_id)
	var limit: float = grid * 1.5 + 8.0 - 0.5
	match district_id:
		&"residential":
			var at := _spot(Vector3(-grid * 1.7, 0.0, 0.0), clear, Rect2(-1.8, -0.8, 5.1, 4.8), limit)
			if at != Vector3.INF:
				_playground(at)
		&"park":
			var at := _spot(Vector3(grid * 1.7, 0.0, -grid), clear, Rect2(-2.2, -2.2, 4.4, 4.4), limit)
			if at != Vector3.INF:
				_keeper_shed(at)
		&"industrial":
			var at := _spot(Vector3(grid * 1.7, 0.0, 0.0), clear, Rect2(-1.6, -0.4, 3.2, 2.4), limit)
			if at != Vector3.INF:
				_workshop_b(at)
	_street_story(district_id, clear, limit)
	if _lamp != null or _totem_mat != null:
		_district_id = district_id
		_on_stage_changed(district_id, PowerGrid.get_stage(district_id))
		if not EventBus.district_stage_changed.is_connected(_on_stage_changed):
			EventBus.district_stage_changed.connect(_on_stage_changed)

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_stage_changed)

func _on_stage_changed(id: StringName, stage: int) -> void:
	if id != _district_id:
		return
	var powered := stage > 0
	if _lamp != null:
		_lamp.light_energy = _lamp_energy if powered else 0.0
		_bulb_mat.emission_energy_multiplier = _bulb_energy if powered else 0.0
	if _totem_mat != null:
		_totem_mat.emission_energy_multiplier = 0.48 if powered else 0.0
	if _lens_mat != null:
		_lens_mat.emission_energy_multiplier = 1.4 if powered else 0.0

## The first bounded footprint at least 1.8 m from every clear point.
func _spot(base: Vector3, clear: Array[Vector2], footprint: Rect2, limit: float) -> Vector3:
	var offsets: Array[Vector3] = [Vector3.ZERO]
	for z in range(-6, 7, 3):
		for x in range(-6, 7, 3):
			if x != 0 or z != 0:
				offsets.append(Vector3(float(x), 0.0, float(z)))
	for off in offsets:
		var at: Vector3 = base + off
		var bounds := Rect2(Vector2(at.x, at.z) + footprint.position, footprint.size)
		if bounds.position.x < -limit or bounds.position.y < -limit or bounds.end.x > limit or bounds.end.y > limit:
			continue
		var free := true
		for c in clear:
			var closest := Vector2(clampf(c.x, bounds.position.x, bounds.end.x), clampf(c.y, bounds.position.y, bounds.end.y))
			if c.distance_to(closest) < 1.8:
				free = false
				break
		if free:
			return at
	return Vector3.INF

func _mat(material_set: String, tint: Color, rough: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat = _PBR.apply(mat, material_set)
	if mat.albedo_texture != null:
		mat.albedo_color = Color(
			minf(tint.r / ALBEDO_SET_MEAN, 1.0),
			minf(tint.g / ALBEDO_SET_MEAN, 1.0),
			minf(tint.b / ALBEDO_SET_MEAN, 1.0),
			tint.a
		)
	else:
		mat.albedo_color = tint
	mat.roughness = rough
	mat.metallic = 0.0
	return mat

func _plain(tint: Color, rough: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = rough
	mat.metallic = 0.0
	return mat

func _add_prim_collider(parent: Node3D, shape: Shape3D, at: Vector3, rot: Vector3) -> void:
	var host := parent.get_node_or_null("CanonSolids") as StaticBody3D
	if host == null:
		host = StaticBody3D.new()
		host.name = "CanonSolids"
		host.set_meta(&"tls_b10_solids", true)
		host.collision_layer = 1
		host.collision_mask = 0
		parent.add_child(host)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = at
	cs.rotation = rot
	host.add_child(cs)

func _is_solid_part(node_name: String, size: Vector3) -> bool:
	# P0-A3-01: Explicit solid collision for swing seats (float32 0.04 < float64 0.04).
	if node_name == "Seat":
		return true
	if maxf(size.x, maxf(size.y, size.z)) < 0.14 or size.y < 0.038:
		return false
	for skip in ["Chalk", "Paper", "Grille", "Tuning", "Volume", "Rope", "Cord", "Bulb", "Shade", "Lens", "Antenna", "SpeakerFace"]:
		if node_name.contains(skip):
			return false
	return true

func _box(parent: Node3D, node_name: String, size: Vector3, at: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat
	mi.position = at
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	if _is_solid_part(node_name, size):
		var col := BoxShape3D.new()
		col.size = Vector3(size.x, maxf(size.y, 0.06) if node_name == "Seat" else size.y, size.z)
		_add_prim_collider(parent, col, at, rot)
	return mi

func _tube(parent: Node3D, node_name: String, r: float, h: float, at: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 8
	m.rings = 1
	mi.mesh = m
	mi.material_override = mat
	mi.position = at
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	if _is_solid_part(node_name, Vector3(r * 2.0, h, r * 2.0)):
		var col := CylinderShape3D.new()
		col.radius = r
		col.height = h
		_add_prim_collider(parent, col, at, rot)
	return mi

func _bulb(parent: Node3D, at: Vector3, glow: Color, energy: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Bulb"
	var m := CylinderMesh.new()
	m.top_radius = 0.032
	m.bottom_radius = 0.05
	m.height = 0.1
	m.radial_segments = 8
	m.rings = 1
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.18, 0.16, 0.13)
	mat.emission_enabled = true
	mat.emission = glow
	mat.emission_energy_multiplier = 0.0
	_bulb_mat = mat
	_bulb_energy = energy
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)
	return mi

# ---------------- residential: the playground ----------------

func _playground(at: Vector3) -> void:
	var root := Node3D.new()
	root.name = "Playground"
	root.position = at
	add_child(root)
	var iron := _mat("rusted_metal", Color(0.30, 0.28, 0.26), 0.6)
	var plank := _mat("plywood", Color(0.42, 0.34, 0.24), 0.85)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(root, "SwingLeg", Vector3(0.07, 2.3, 0.07), Vector3(sx * 1.15, 1.1, sz * 0.55), iron, Vector3(sz * 0.24, 0.0, -sx * 0.24))
	_tube(root, "SwingBar", 0.045, 2.6, Vector3(0.0, 2.2, 0.0), iron, Vector3(0.0, 0.0, PI * 0.5))
	for i in 2:
		var x: float = -0.55 + float(i) * 1.1
		var sway: float = 0.10 if i == 0 else -0.06
		var swing := Node3D.new()
		swing.name = "Swing%d" % i
		swing.position = Vector3(x, 2.2, 0.0)
		swing.rotation.x = sway
		root.add_child(swing)
		for sz in [-1.0, 1.0]:
			_tube(swing, "Rope", 0.012, 1.7, Vector3(0.0, -0.85, sz * 0.16), iron)
		_box(swing, "Seat", Vector3(0.42, 0.04, 0.20), Vector3(0.0, -1.72, 0.0), plank)
	var sand := Node3D.new()
	sand.name = "Sandbox"
	sand.position = Vector3(2.3, 0.0, 1.5)
	root.add_child(sand)
	for sz in [-1.0, 1.0]:
		_box(sand, "SandboxWall", Vector3(1.7, 0.26, 0.09), Vector3(0.0, GROUND_Y + 0.13, sz * 0.85), plank)
		_box(sand, "SandboxWall", Vector3(0.09, 0.26, 1.7), Vector3(sz * 0.85, GROUND_Y + 0.13, 0.0), plank)
	_box(sand, "Sand", Vector3(1.62, 0.05, 1.62), Vector3(0.0, GROUND_Y + 0.16, 0.0), _plain(Color(0.34, 0.31, 0.25), 1.0))
	# the chalk sun of suburbs_note_06 answered: a circle and eight rays
	var chalk := _plain(CHALK, 0.95)
	var sun := Node3D.new()
	sun.name = "ChalkSun"
	sun.position = Vector3(0.4, GROUND_Y + 0.015, 3.1)
	root.add_child(sun)
	for i in 16:
		var a: float = TAU * float(i) / 16.0
		_box(sun, "ChalkRing", Vector3(0.22, 0.006, 0.05), Vector3(cos(a) * 0.55, 0.0, sin(a) * 0.55), chalk, Vector3(0.0, -a, 0.0))
	for i in 8:
		var a2: float = TAU * float(i) / 8.0 + 0.2
		_box(sun, "ChalkRay", Vector3(0.26, 0.006, 0.045), Vector3(cos(a2) * 0.82, 0.0, sin(a2) * 0.82), chalk, Vector3(0.0, -a2, 0.0))

# ---------------- park: the Keeper's shed ----------------

func _keeper_shed(at: Vector3) -> void:
	var root := Node3D.new()
	root.name = "KeeperShed"
	root.position = at
	root.rotation.y = 0.6
	add_child(root)
	# Cycle 54: Dark weathered Soviet timber siding normalized for ALBEDO_SET_MEAN (0.38)
	# so close-up torchlight stays textured (median 90-145/255, never blown-out 233/255 yellow).
	var wood := _mat("wood_siding", Color(0.16, 0.125, 0.095), 0.92)
	var dark := _mat("wood_siding", Color(0.09, 0.072, 0.056), 0.94)
	var plinth_mat := _mat("cracked_concrete", Color(0.28, 0.28, 0.26), 0.90)
	var slate_mat := _mat("cracked_concrete", Color(0.16, 0.17, 0.18), 0.78)
	# Cycle 53: Concrete foundation plinth, corner timber posts, fascia trim & pitched overhanging roof rafters.
	_box(root, "ShedPlinth", Vector3(3.16, 0.16, 2.56), Vector3(0.0, GROUND_Y + 0.08, 0.0), plinth_mat)
	_box(root, "ShedFloor", Vector3(3.0, 0.08, 2.4), Vector3(0.0, GROUND_Y + 0.18, 0.0), dark)
	_box(root, "ShedBack", Vector3(3.0, 2.25, 0.12), Vector3(0.0, GROUND_Y + 1.32, -1.14), wood)
	for sx in [-1.0, 1.0]:
		_box(root, "ShedSide", Vector3(0.12, 2.25, 2.4), Vector3(sx * 1.44, GROUND_Y + 1.32, 0.0), wood)
		for sz in [-1.14, 1.14]:
			_box(root, "ShedCornerPost", Vector3(0.16, 2.38, 0.16), Vector3(sx * 1.46, GROUND_Y + 1.32, sz), dark)
	# Horizontal siding ledger rails breaking up flat walls.
	for ry: float in [0.65, 1.45, 2.28]:
		_box(root, "ShedBackRail", Vector3(3.06, 0.08, 0.06), Vector3(0.0, GROUND_Y + ry, -1.21), dark)
	# Overhanging pitched roof + rafters + front fascia board.
	_box(root, "ShedRoof", Vector3(3.56, 0.09, 2.98), Vector3(0.0, GROUND_Y + 2.58, -0.05), slate_mat, Vector3(0.12, 0.0, 0.0))
	for rx: float in [-1.52, -0.76, 0.0, 0.76, 1.52]:
		_box(root, "ShedRafter", Vector3(0.08, 0.10, 2.92), Vector3(rx, GROUND_Y + 2.48, -0.05), dark, Vector3(0.12, 0.0, 0.0))
	_box(root, "ShedFascia", Vector3(3.60, 0.14, 0.06), Vector3(0.0, GROUND_Y + 2.42, 1.42), dark)
	var bench := Node3D.new()
	bench.name = "WorkBench"
	bench.position = Vector3(0.0, 0.0, -0.75)
	root.add_child(bench)
	_box(bench, "BenchTop", Vector3(1.9, 0.08, 0.65), Vector3(0.0, GROUND_Y + 0.86, 0.0), wood)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(bench, "BenchLeg", Vector3(0.08, 0.82, 0.08), Vector3(sx * 0.85, GROUND_Y + 0.41, sz * 0.24), dark)
	# the brass work lamp: the single warm source of the shot
	var lamp := Node3D.new()
	lamp.name = "WorkLamp"
	lamp.position = Vector3(-0.35, GROUND_Y + 0.90, 0.25)
	bench.add_child(lamp)
	_tube(lamp, "LampStem", 0.02, 0.34, Vector3(0.0, 0.17, 0.0), _mat("rusted_metal", Color(0.4, 0.35, 0.25), 0.5))
	var shade := MeshInstance3D.new()
	shade.name = "LampShade"
	var cone := CylinderMesh.new()
	cone.top_radius = 0.03
	cone.bottom_radius = 0.14
	cone.height = 0.12
	cone.radial_segments = 10
	shade.mesh = cone
	shade.material_override = _mat("rusted_metal", Color(0.45, 0.38, 0.22), 0.45)
	shade.position = Vector3(0.0, 0.38, 0.0)
	lamp.add_child(shade)
	_bulb(lamp, Vector3(0.0, 0.33, 0.0), BRASS, 2.5)
	var light := OmniLight3D.new()
	light.name = "WorkLampLight"
	light.light_color = BRASS
	light.light_energy = 0.0
	_lamp = light
	_lamp_energy = 1.6
	light.omni_range = 3.2
	light.position = Vector3(0.0, 0.30, 0.0)
	lamp.add_child(light)
	# the shortwave radio and the work orders
	var radio := Node3D.new()
	radio.name = "ShortwaveRadio"
	radio.position = Vector3(0.20, GROUND_Y + 0.96, 0.02)
	radio.rotation.y = -0.15
	bench.add_child(radio)
	var casing := _mat("rusted_metal", Color(0.22, 0.23, 0.21), 0.65)
	var speaker := _plain(Color(0.075, 0.08, 0.07), 0.95)
	var grille := _plain(Color(0.11, 0.12, 0.11), 0.7)
	grille.metallic = 0.3
	var glass := _plain(Color(0.12, 0.16, 0.15), 0.18)
	var dial_brass := _plain(Color(0.47, 0.38, 0.20), 0.6)
	var knob := _plain(Color(0.16, 0.17, 0.15), 0.55)
	_box(radio, "Casing", Vector3(0.46, 0.24, 0.20), Vector3(0.0, 0.12, 0.0), casing)
	_box(radio, "SpeakerFace", Vector3(0.25, 0.16, 0.014), Vector3(-0.085, 0.12, 0.107), speaker)
	for i in 8:
		_box(radio, "GrilleBar%d" % i, Vector3(0.004, 0.142, 0.003), Vector3(-0.19 + float(i) * 0.03, 0.12, 0.1155), grille)
	_box(radio, "TuningGlass", Vector3(0.12, 0.045, 0.014), Vector3(0.135, 0.17, 0.109), glass)
	_box(radio, "TuningMark", Vector3(0.002, 0.026, 0.002), Vector3(0.135, 0.17, 0.118), dial_brass)
	_box(radio, "TuningNeedle", Vector3(0.033, 0.002, 0.002), Vector3(0.13, 0.166, 0.12), dial_brass)
	_tube(radio, "VolumeKnob", 0.021, 0.024, Vector3(0.095, 0.075, 0.12), knob, Vector3(PI * 0.5, 0.0, 0.0))
	_tube(radio, "TuningKnob", 0.021, 0.024, Vector3(0.175, 0.075, 0.12), knob, Vector3(PI * 0.5, 0.0, 0.0))
	_tube(radio, "Antenna", 0.006, 0.34, Vector3(-0.16, 0.37, -0.04), grille)
	var paper := _plain(Color(0.60, 0.58, 0.52), 0.95)
	for i in 3:
		_box(bench, "Paper%d" % i, Vector3(0.21, 0.004, 0.29), Vector3(-0.15 + float(i) * 0.22, GROUND_Y + 0.905 + float(i) * 0.004, 0.12 - float(i) * 0.06), paper, Vector3(0.0, 0.4 * float(i) - 0.3, 0.0))
	for i in 2:
		_box(root, "PartsShelf", Vector3(0.9, 0.05, 0.3), Vector3(1.3, GROUND_Y + 1.1 + float(i) * 0.5, -0.6), wood)
		_box(root, "PartsBox", Vector3(0.22, 0.16, 0.18), Vector3(1.25, GROUND_Y + 1.21 + float(i) * 0.5, -0.6), dark)

# ---------------- industrial: Workshop B, the 23:15 room ----------------

func _workshop_b(at: Vector3) -> void:
	var root := Node3D.new()
	root.name = "WorkshopB"
	root.position = at
	add_child(root)
	var steel := _mat("rusted_metal", Color(0.30, 0.30, 0.32), 0.55)
	var wood := _mat("plywood", Color(0.36, 0.30, 0.22), 0.85)
	_box(root, "BenchTop", Vector3(2.0, 0.09, 0.7), Vector3(0.0, GROUND_Y + 0.9, 0.0), wood)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(root, "BenchLeg", Vector3(0.09, 0.86, 0.09), Vector3(sx * 0.9, GROUND_Y + 0.43, sz * 0.26), steel)
	# the impossible overhead: it burns with no feeder, full and warm
	_tube(root, "LampCord", 0.018, 0.9, Vector3(0.0, GROUND_Y + 3.85, 0.0), steel)
	var shade := MeshInstance3D.new()
	shade.name = "LampShade"
	var cone := CylinderMesh.new()
	cone.top_radius = 0.05
	cone.bottom_radius = 0.34
	cone.height = 0.26
	cone.radial_segments = 12
	shade.mesh = cone
	shade.material_override = steel
	shade.position = Vector3(0.0, GROUND_Y + 3.35, 0.0)
	root.add_child(shade)
	# The lit lens under the shade: from below the lamp has to read as a lamp
	# and not as a white speck in the dark, so the burning part is a warm disc.
	var lens := MeshInstance3D.new()
	lens.name = "LampLens"
	var disc := CylinderMesh.new()
	disc.top_radius = 0.30
	disc.bottom_radius = 0.30
	disc.height = 0.015
	disc.radial_segments = 16
	lens.mesh = disc
	var lens_mat := StandardMaterial3D.new()
	lens_mat.albedo_color = Color(0.18, 0.16, 0.13)
	lens_mat.emission_enabled = true
	lens_mat.emission = SODIUM
	lens_mat.emission_energy_multiplier = 0.0
	_lens_mat = lens_mat
	lens_mat.roughness = 0.4
	lens.material_override = lens_mat
	lens.position = Vector3(0.0, GROUND_Y + 3.22, 0.0)
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(lens)
	_bulb(root, Vector3(0.0, GROUND_Y + 3.28, 0.0), SODIUM, 3.0)
	var spot := SpotLight3D.new()
	spot.name = "BenchLight"
	spot.light_color = SODIUM
	spot.light_energy = 0.0
	_lamp = spot
	_lamp_energy = 4.0
	spot.spot_range = 8.0
	spot.spot_angle = 55.0
	spot.spot_angle_attenuation = 1.2
	spot.position = Vector3(0.0, GROUND_Y + 3.25, 0.0)
	spot.rotation.x = -PI * 0.5
	root.add_child(spot)
	# the conveyor tail sorting brass lamp shells
	var conv := Node3D.new()
	conv.name = "ConveyorTail"
	conv.position = Vector3(0.0, 0.0, 1.7)
	root.add_child(conv)
	_box(conv, "ConveyorFrame", Vector3(3.0, 0.12, 0.5), Vector3(0.0, GROUND_Y + 0.72, 0.0), steel)
	for i in 6:
		_tube(conv, "Roller", 0.05, 0.46, Vector3(-1.25 + float(i) * 0.5, GROUND_Y + 0.82, 0.0), steel, Vector3(PI * 0.5, 0.0, 0.0))
	for sx in [-1.0, 1.0]:
		_box(conv, "ConveyorLeg", Vector3(0.08, 0.7, 0.08), Vector3(sx * 1.3, GROUND_Y + 0.35, 0.0), steel)
	for i in 3:
		_tube(conv, "LampShell", 0.09, 0.1, Vector3(-0.8 + float(i) * 0.7, GROUND_Y + 0.92, 0.0), _mat("rusted_metal", Color(0.5, 0.4, 0.2), 0.4))
	var toolbox := MeshInstance3D.new()
	toolbox.name = "Toolbox"
	toolbox.mesh = _PICKUP.mesh_for(&"repair_kit")
	var tmats: Array[Material] = _PICKUP.materials_for(&"repair_kit")
	if tmats.size() > 0:
		toolbox.material_override = tmats[0]
	toolbox.position = Vector3(0.7, GROUND_Y + 1.0, 0.1)
	root.add_child(toolbox)


const _Physics := preload("res://scripts/world/physics_props.gd")
const _Ground := _Physics.Ground
const _PARTS := preload("res://scripts/art/prop_meshes.gd")
const _STORIES := {
	&"suburbs": "LastMail", &"residential": "CourtyardRail", &"park": "ParkTurnstile",
	&"school": "SchoolyardGate", &"hospital": "TriageGurney", &"gas_station": "FuelIsland",
	&"police": "CheckpointBarrier", &"warehouses": "LoadingPallets", &"industrial": "WorksMusterPoint",
	&"substation": "InsulatorBank", &"power_station": "SteamMain",
}
# Sightlines down the actual avenues (origin at the kerb, vector toward
# the next block). An art anchor is a preference, never a placement.
const _AVENUES := {
	&"suburbs": Vector3(-6.65, -15.0, 0.0),
	&"residential": Vector3(6.55, -5.75, 7.0),
	&"park": Vector3(-15.45, -17.55, -20.0),
	&"school": Vector3(9.60, -8.81, 11.0),
	&"hospital": Vector3(-12.32, -18.36, -18.0),
	&"gas_station": Vector3(-20.32, -15.4, -17.0),
	&"police": Vector3(0.35, -19.72, -3.0),
	&"warehouses": Vector3(17.51, -12.95, 21.0),
	&"industrial": Vector3(-7.17, -20.4, -7.0),
	&"substation": Vector3(-19.15, -29.48, -15.0),
	&"power_station": Vector3(31.35, -25.83, 22.0),
}
const STEEL := Color("#465257")
const CONCRETE := Color("#858880")
const WOOD := Color("#806047")
const OXIDE := Color("#90482e")
const ENAMEL := Color("#b6af8d")
const SHADE := Color("#293338")
const OCHRE := Color("#aa813d")


class _StreetMesh:
	var st := SurfaceTool.new()
	var solids: Array[Dictionary] = []

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func box(at: Vector3, size: Vector3, paint: Color, turn: Vector3 = Vector3.ZERO) -> void:
		var mesh := BoxMesh.new()
		mesh.size = size
		var xf := Transform3D(Basis.from_euler(turn * (PI / 180.0)), at)
		_PARTS.append_surface_to_tool(st, mesh, 0, xf, paint, true)
		if maxf(size.x, maxf(size.y, size.z)) >= 0.14 and minf(size.x, minf(size.y, size.z)) >= 0.035 and at.y + size.y * 0.5 >= 0.10:
			solids.append({"kind": "box", "size": size, "xf": xf})

	func tube(at: Vector3, radius: float, length: float, paint: Color, axis: Vector3 = Vector3.UP, top: float = -1.0) -> void:
		var mesh := CylinderMesh.new()
		mesh.top_radius = top if top >= 0.0 else radius
		mesh.bottom_radius = radius
		mesh.height = length
		mesh.radial_segments = 8
		mesh.rings = 1
		var xf := Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), at)
		_PARTS.append_surface_to_tool(st, mesh, 0, xf, paint, true)
		var eff_r := maxf(radius, top if top >= 0.0 else radius)
		if maxf(eff_r * 2.0, length) >= 0.16 and eff_r >= 0.024:
			solids.append({"kind": "cyl", "r": eff_r, "h": length, "xf": xf})

	func ring(at: Vector3, radius: float, metal: Color) -> void:
		var mesh := TorusMesh.new()
		mesh.inner_radius = radius - 0.027
		mesh.outer_radius = radius
		mesh.rings = 12
		mesh.ring_segments = 4
		_PARTS.append_surface_to_tool(st, mesh, 0, Transform3D(Basis.IDENTITY, at), metal, true)

	func build(host: Node3D, node_name: String, material: Material) -> void:
		var m := MeshInstance3D.new()
		m.name = node_name
		m.mesh = st.commit()
		m.material_override = material
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(m)
		if not solids.is_empty():
			var body := StaticBody3D.new()
			body.name = "Solids_" + node_name
			body.set_meta(&"tls_b10_solids", true)
			body.collision_layer = 1
			body.collision_mask = 0
			for spec: Dictionary in solids:
				var cs := CollisionShape3D.new()
				if spec["kind"] == "box":
					var b := BoxShape3D.new()
					b.size = spec["size"]
					cs.shape = b
				else:
					var c := CylinderShape3D.new()
					c.radius = float(spec["r"])
					c.height = float(spec["h"])
					cs.shape = c
				cs.transform = spec["xf"]
				body.add_child(cs)
			host.add_child(body)


# Keep the original arrival landmark/clearance for player routes. Add a
# second reading of the kit on the avenue, using the same two surfaces.
func _street_story(id: StringName, clear: Array[Vector2], limit: float) -> void:
	var props := get_node_or_null("../..") as CityStreetProps
	if props == null or props.ground == null:
		return
	var ground := props.ground
	var streets := props.get_node_or_null("../StreetBuilder") as StreetBuilder
	if streets == null:
		return
	var avoid := clear.duplicate()
	for point in Wave2GameBridge.RELAY_OFFSETS:
		avoid.append(Vector2(point.x, point.z))
	avoid.append(Vector2(Wave2GameBridge.FUSEBOX_POS.x, Wave2GameBridge.FUSEBOX_POS.z))
	avoid.append(Vector2(Wave2GameBridge.GATE_POS.x, Wave2GameBridge.GATE_POS.z))

	var story := Node3D.new()
	story.name = _STORIES[id]
	add_child(story)
	var canon: bool = id in [&"residential", &"park", &"industrial"]
	if not canon:
		var arrival := _arrival_pose(id, avoid, limit, props, streets)
		if arrival.origin == Vector3.INF:
			story.queue_free()
			return
		story.transform = arrival
		_arrival_detail(story, id)
	var pose := _avenue_pose(id, ground, streets, avoid, limit)
	if pose.origin == Vector3.INF:
		pose = _pocket_pose(id, ground, avoid)
	if pose.origin == Vector3.INF:
		if canon:
			story.queue_free()
		return
	if canon:
		# Parent under the existing assembly, so the original canon plot,
		# exclusion box and two powered work lamps are untouched.
		var original := get_child(0) as Node3D
		if original != story:
			story.reparent(original, false)
	var front := Node3D.new()
	front.name = "Avenue"
	story.add_child(front)
	var world_from_story := story.transform
	if canon:
		world_from_story = story.get_parent().transform * story.transform
	front.transform = world_from_story.affine_inverse() * pose
	var kit := _StreetMesh.new()
	if pose.basis.x.length() < 0.5 and id in [&"school", &"police"]:
		_build_narrow(kit, front, id)
	else:
		_build_avenue(kit, front, id)
	kit.build(front, "PaintedAssembly", _street_material(id))


func _street_material(id: StringName) -> StandardMaterial3D:
	# Match existing opaque street dressing signatures. The district's
	# compactor preserves the vertex palette in its original material
	# buckets; this does not start a render pass per part.
	var surface := "plywood" if id in [&"suburbs", &"park"] else "rusted_metal"
	var mat := _mat(surface, Color.WHITE, 1.0)
	mat.vertex_color_use_as_albedo = true
	return mat


func _arrival_pose(id: StringName, avoid: Array[Vector2], limit: float, props: CityStreetProps, streets: StreetBuilder) -> Transform3D:
	if props.frontage != Transform3D.IDENTITY:
		return props.frontage
	var ground := props.ground
	var cover: Array[Vector3] = []
	if id == &"warehouses":
		for spot in get_tree().get_nodes_in_group(&"hiding_spot"):
			if spot is Node3D and props.get_parent().is_ancestor_of(spot):
				cover.append(to_local(spot.global_position))
	var closest := INF
	var site := Vector3.INF
	var yaw := 0.0
	for road: Dictionary in streets.roads:
		var lateral: bool = road.dir == "h"
		var across := Vector3.BACK if lateral else Vector3.RIGHT
		var span := Vector2(2.8, 1.3) if lateral else Vector2(1.3, 2.8)
		var offset: float = streets.road_width * 0.5 + streets.sidewalk_width + 1.28
		for step in range(2, floori(road.length) - 1, 2):
			var center := streets.road_pos_at(road, step)
			for side: float in [-1.0, 1.0]:
				var at := center - across * side * offset
				var xz := Vector2(at.x, at.z)
				var d := xz.distance_squared_to(Vector2(ground.arrival.x, ground.arrival.z))
				if d < 5.5 * 5.5 or maxf(absf(at.x), absf(at.z)) + 1.4 > limit:
					continue
				if not cover.is_empty():
					d = INF
					for anchor in cover:
						d = minf(d, xz.distance_squared_to(Vector2(anchor.x, anchor.z)))
				if d >= closest or not _clear_lot(ground, Rect2(xz - span * 0.5, span), avoid):
					continue
				site = at
				closest = d
				yaw = atan2(across.x * side, across.z * side)
	if site != Vector3.INF:
		site.y = ground.height(site)
	return Transform3D(Basis(Vector3.UP, yaw), site)


func _avenue_pose(id: StringName, ground: _Ground, streets: StreetBuilder, avoid: Array[Vector2], limit: float) -> Transform3D:
	var axis: Vector3 = _AVENUES[id]
	var eye := Vector2(axis.x, axis.y)
	var forward := Vector2(-sin(deg_to_rad(axis.z)), -cos(deg_to_rad(axis.z)))
	var right := Vector2(-forward.y, forward.x)
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(id))
	var extent := half.min(Vector2.ONE * limit) - Vector2.ONE * 0.6
	var best := INF
	var pose := Transform3D(Basis.IDENTITY, Vector3.INF)
	# Roadside first, then short diagonal pockets on the same frontage.
	# Score actual beam depth and angle. Allow a narrower footprint in
	# tight lots, but retain the tall facade/profile.
	for road: Dictionary in streets.roads:
		var along_x: bool = road.dir == "h"
		var across := Vector3.BACK if along_x else Vector3.RIGHT
		var curb := streets.road_width * 0.5 + streets.sidewalk_width
		for metre in range(1, floori(road.length)):
			var center := streets.road_pos_at(road, metre)
			for side: float in [-1.0, 1.0]:
				for inset: float in [1.08, 1.55, 2.17, 2.80, 3.45]:
					var a := center + across * side * (curb + inset)
					var xz := Vector2(a.x, a.z)
					if absf(a.x) > extent.x or absf(a.z) > extent.y:
						continue
					var ray := xz - eye
					var depth := ray.dot(forward)
					var lateral := absf(ray.dot(right))
					if depth < 3.7 or depth > 19.0 or lateral > depth * 0.62:
						continue
					var score := absf(depth - 7.4) + lateral * 0.43 + 2.4 * lateral / depth + 0.16 * inset
					if score >= best:
						continue
					for size: float in [1.0, 0.84, 0.68]:
						var span := (Vector2(3.60, 1.68) if along_x else Vector2(1.68, 3.60)) * size
						var cost := score + (1.0 - size) * 3.5
						if cost >= best or not _clear_lot(ground, Rect2(xz - span * 0.5, span), avoid, 0.24):
							continue
						var toward := -across * side
						if Vector2(toward.x, toward.z).dot(-ray) < 0.0:
							toward = -toward
						a.y = ground.height(a)
						var orient := Basis(Vector3.UP, atan2(toward.x, toward.z))
						pose = Transform3D(orient.scaled_local(Vector3(size, sqrt(size), size)), a)
						best = cost
						break
	return pose


# At irregular junctions a shoulder can terminate just before the
# authored landmark. Probe the short gaps beyond the surveyed avenue,
# against the same transformed footprint and all reserved interactions.
func _pocket_pose(id: StringName, ground: _Ground, avoid: Array[Vector2]) -> Transform3D:
	var axis: Vector3 = _AVENUES[id]
	var eye := Vector2(axis.x, axis.y)
	var forward := Vector2(-sin(deg_to_rad(axis.z)), -cos(deg_to_rad(axis.z)))
	var right := Vector2(-forward.y, forward.x)
	var extent := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(id)) - Vector2.ONE
	var best := INF
	var pose := Transform3D(Basis.IDENTITY, Vector3.INF)
	for number in range(7, 39):
		var depth := float(number) * 0.5
		for side in range(-20, 21):
			var lateral := float(side) * 0.35
			if absf(lateral) > depth * 0.65:
				continue
			var at := eye + forward * depth + right * lateral
			if absf(at.x) > extent.x or absf(at.y) > extent.y:
				continue
			var merit := absf(depth - 8.0) + absf(lateral) * 0.48
			if merit >= best:
				continue
			for measure: Vector2 in [Vector2(3.30, 1.48), Vector2(2.19, 0.98), Vector2(1.15, 0.72)]:
				var cost := merit + (3.30 - measure.x) * 2.7
				if cost >= best:
					continue
				for turn in [false, true]:
					var span := Vector2(measure.y, measure.x) if turn else measure
					if not _clear_lot(ground, Rect2(at - span * 0.5, span), avoid, 0.18):
						continue
					var toward := Vector3.RIGHT if turn else Vector3.BACK
					if Vector2(toward.x, toward.z).dot(eye - at) < 0.0:
						toward = -toward
					var width := Vector3(measure.x / 3.60, 0.95, measure.y / 1.68)
					var orient := Basis(Vector3.UP, atan2(toward.x, toward.z)).scaled_local(width)
					var site := Vector3(at.x, 0, at.y)
					site.y = ground.height(site)
					pose = Transform3D(orient, site)
					best = cost
					break
	return pose


func _build_narrow(m: _StreetMesh, host: Node3D, id: StringName) -> void:
	if id == &"school":
		# A deep brick pier with a weathered flag and hoop in the sliver
		# between the wall and pavement, not a compressed wide gateway.
		m.box(Vector3(-0.70, 0.94, 0), Vector3(1.30, 1.88, 1.40), OXIDE)
		m.box(Vector3(-0.70, 1.93, 0), Vector3(1.52, 0.14, 1.60), CONCRETE)
		for row in 7:
			m.box(Vector3(-0.70, 0.21 + row * 0.235, 0.72), Vector3(1.31, 0.042, 0.028), SHADE)
		m.box(Vector3(-0.70, 2.39, 0), Vector3(0.26, 0.82, 0.22), STEEL)
		m.box(Vector3(0.22, 2.58, 0), Vector3(1.75, 0.36, 0.08), OXIDE, Vector3(0, 0, -5))
		m.box(Vector3(0.95, 1.12, 0), Vector3(0.34, 2.24, 0.31), STEEL)
		m.box(Vector3(0.95, 2.06, 0.10), Vector3(1.45, 0.44, 0.22), ENAMEL)
		m.ring(Vector3(0.95, 1.86, 0.50), 0.31, OXIDE)
		_sign_face(host, Vector3(-0.70, 1.35, 0.74), 1.28)
	else:
		# A guard's stop box: striping is paint on the prop, not a
		# lamp, and the arm stays in the shoulder envelope.
		m.box(Vector3(-0.57, 0.37, -0.14), Vector3(1.87, 0.74, 1.42), CONCRETE)
		m.box(Vector3(0.91, 1.04, -0.21), Vector3(0.42, 2.08, 0.39), STEEL)
		m.box(Vector3(0.51, 1.69, -0.09), Vector3(1.82, 0.61, 0.27), STEEL)
		m.box(Vector3(0.51, 1.69, 0.065), Vector3(1.58, 0.47, 0.055), ENAMEL)
		m.box(Vector3(-0.09, 1.08, 0.55), Vector3(3.0, 0.17, 0.16), ENAMEL)
		for n in 5:
			m.box(Vector3(-1.25 + n * 0.54, 1.08, 0.66), Vector3(0.22, 0.16, 0.067), OXIDE, Vector3(0, 0, -18))
		_sign_face(host, Vector3(0.51, 1.69, 0.112), 1.52)


func _arrival_detail(host: Node3D, id: StringName) -> void:
	var m := _StreetMesh.new()
	match id:
		&"suburbs":
			for i in 3:
				var x := (i - 1) * 0.76
				m.box(Vector3(x, 0.56, 0), Vector3(0.10, 1.12, 0.10), WOOD)
				m.box(Vector3(x, 1.21, 0), Vector3(0.36, 0.28, 0.49), STEEL)
				m.box(Vector3(x, 1.28, 0.256), Vector3(0.22, 0.04, 0.021), ENAMEL)
			m.box(Vector3(0.97, 1.44, 0.13), Vector3(0.042, 0.30, 0.048), OXIDE)
			m.box(Vector3(0.97, 1.55, 0.21), Vector3(0.044, 0.09, 0.17), OXIDE)
			m.box(Vector3(0, 0.73, -0.10), Vector3(2.36, 0.09, 0.10), WOOD)
		&"hospital":
			_stretcher(m, Vector3(0, 0, -0.02))
		&"warehouses":
			_pallets(m, Vector3.ZERO)
		_:
			# A low version at the original approach; the larger silhouette
			# belongs beyond the sidewalk rather than across the footway.
			_build_kerb_detail(m, id)
	m.build(host, "ArrivalAssembly", _street_material(id))


func _build_kerb_detail(m: _StreetMesh, id: StringName) -> void:
	match id:
		&"school":
			_board(m, Vector3(-0.52, 1.29, 0), 1.33, WOOD)
			for x: float in [0.34, 0.76, 1.17]:
				m.tube(Vector3(x, 0.35, 0), 0.028, 0.70, STEEL)
				m.box(Vector3(x, 0.70, 0), Vector3(0.065, 0.053, 0.85), OXIDE)
		&"gas_station":
			_pump(m, Vector3.ZERO)
			for s: float in [-1, 1]:
				m.tube(Vector3(s, 0.42, 0), 0.078, 0.84, OCHRE)
		&"police":
			_roadblock(m, Vector3.ZERO, 2.42)
		&"substation":
			m.box(Vector3(0, 0.48, 0), Vector3(2.39, 0.96, 0.49), STEEL)
			for x: float in [-0.71, 0, 0.71]:
				_insulator(m, Vector3(x, 0.97, 0))
		&"power_station":
			_steam_main(m, 2.56, 0.88, -0.10)
			for x: float in [-0.95, 0.95]:
				m.box(Vector3(x, 0.37, -0.10), Vector3(0.16, 0.74, 0.44), CONCRETE)
			m.tube(Vector3(0, 0.87, 0.18), 0.07, 0.33, OXIDE, Vector3.BACK)
			for n in 8:
				var a := float(n) * TAU / 8.0
				m.box(Vector3(cos(a) * 0.28, 0.87 + sin(a) * 0.28, 0.38), Vector3(0.052, 0.25, 0.06), OXIDE, Vector3(0, 0, rad_to_deg(a)))
			for n in 3:
				m.box(Vector3(0, 0.87, 0.38), Vector3(0.59, 0.042, 0.047), OXIDE, Vector3(0, 0, n * 60))


func _build_avenue(m: _StreetMesh, host: Node3D, id: StringName) -> void:
	match id:
		&"suburbs":
			for i in 11:
				var x := -1.66 + i * 0.17
				var h := 0.82 if i == 7 else 1.02
				m.box(Vector3(x, h * 0.5, 0.63), Vector3(0.094, h, 0.07), ENAMEL.lerp(WOOD, 0.36 + 0.03 * (i % 3)), Vector3(0, 0, -3 if i == 7 else 0))
			for y: float in [0.26, 0.75]:
				m.box(Vector3(-0.79, y, 0.61), Vector3(1.82, 0.085, 0.11), WOOD)
				m.box(Vector3(-1.66, y, 0.02), Vector3(0.095, 0.10, 1.26), WOOD)
			m.box(Vector3(0.50, 0.60, 0.58), Vector3(0.13, 1.20, 0.13), WOOD)
			m.box(Vector3(0.50, 1.30, 0.58), Vector3(0.41, 0.26, 0.49), OXIDE)
			m.box(Vector3(0.50, 1.36, 0.831), Vector3(0.26, 0.04, 0.022), SHADE)
			for i in 6:
				m.box(Vector3(0.34 + i * 0.224, 0.75, -0.62), Vector3(0.217, 1.49, 0.11), WOOD.lerp(SHADE, 0.08 * (i % 3)))
			m.box(Vector3(1.02, 1.52, -0.20), Vector3(1.49, 0.105, 1.26), STEEL, Vector3(-13, 0, 0))
			m.box(Vector3(1.61, 0.75, 0.30), Vector3(0.12, 1.49, 0.12), WOOD)
			_board(m, Vector3(1.12, 1.40, 0.26), 1.08, STEEL)
			_sign_face(host, Vector3(1.12, 1.40, 0.316), 1.01)
		&"residential":
			# The tenement's exposed concrete stair core distinguishes
			# this corner from a freestanding playground or a park bench.
			m.box(Vector3(-0.72, 1.32, -0.50), Vector3(1.71, 2.64, 0.54), CONCRETE)
			m.box(Vector3(-0.72, 2.69, -0.21), Vector3(1.88, 0.18, 0.79), CONCRETE)
			m.box(Vector3(-0.72, 1.66, -0.214), Vector3(1.31, 1.55, 0.059), SHADE)
			for row in 6:
				m.box(Vector3(-0.72, 1.02 + row * 0.248, -0.12), Vector3(1.32, 0.075, 0.145), STEEL, Vector3(-19, 0, 0))
			for x: float in [-1.39, -0.71, -0.053]:
				m.box(Vector3(x, 1.67, -0.08), Vector3(0.076, 1.66, 0.072), ENAMEL)
			for side: float in [-1, 1]:
				m.box(Vector3(side * 1.57, 0.25, 0.23), Vector3(0.27, 0.50, 0.89), CONCRETE)
				m.box(Vector3(0.93 + side * 0.54, 0.95, 0.08), Vector3(0.11, 1.91, 0.10), STEEL, Vector3(0, 0, side * 16))
			m.box(Vector3(0.93, 1.89, 0.08), Vector3(1.13, 0.087, 0.15), OXIDE)
			m.box(Vector3(0.93, 0.44, 0.08), Vector3(0.51, 0.071, 0.33), WOOD, Vector3(0, 0, -8))
			for x: float in [0.74, 1.12]:
				m.tube(Vector3(x, 1.16, 0.08), 0.019, 1.39, STEEL)
			m.box(Vector3(-0.74, 0.67, 0.28), Vector3(1.76, 0.19, 0.28), CONCRETE)
			_sign_face(host, Vector3(-0.74, 0.67, 0.434), 1.62)
		&"park":
			for x: float in [-1.32, 1.32]:
				m.box(Vector3(x, 1.20, -0.34), Vector3(0.14, 2.40, 0.17), WOOD)
			for i in 8:
				var x := (float(i) - 3.5) * 0.42
				m.box(Vector3(x, 2.39, -0.13), Vector3(0.105, 0.13, 1.35), WOOD)
			m.box(Vector3(0, 2.24, -0.34), Vector3(3.16, 0.17, 0.20), WOOD)
			m.box(Vector3(0, 0.43, -0.06), Vector3(2.29, 0.11, 0.58), WOOD)
			m.box(Vector3(0, 0.76, -0.35), Vector3(2.32, 0.22, 0.08), WOOD, Vector3(11, 0, 0))
			_board(m, Vector3(0, 1.68, -0.34), 2.19, OXIDE)
			_sign_face(host, Vector3(0, 1.68, -0.286), 2.04)
		&"school":
			for s: float in [-1, 1]:
				var x := s * 1.46
				m.box(Vector3(x, 0.95, -0.40), Vector3(0.46, 1.90, 0.53), OXIDE)
				m.box(Vector3(x, 1.95, -0.40), Vector3(0.58, 0.14, 0.61), CONCRETE)
				for i in 6:
					var y := 0.19 + i * 0.27
					m.box(Vector3(x, y, -0.128), Vector3(0.47, 0.033, 0.019), SHADE)
			m.box(Vector3(-0.85, 0.15, 0.40), Vector3(0.40, 0.30, 0.43), CONCRETE)
			m.tube(Vector3(-0.85, 1.57, 0.40), 0.044, 2.88, STEEL)
			m.box(Vector3(-0.53, 2.80, 0.40), Vector3(0.68, 0.30, 0.044), OXIDE, Vector3(0, 0, -8))
			m.box(Vector3(0.83, 1.24, 0.36), Vector3(0.12, 2.48, 0.13), STEEL)
			m.box(Vector3(0.83, 2.31, 0.43), Vector3(0.84, 0.44, 0.082), ENAMEL)
			m.ring(Vector3(0.83, 2.09, 0.62), 0.19, OXIDE)
			_board(m, Vector3(0, 1.35, -0.44), 1.77, ENAMEL)
			_sign_face(host, Vector3(0, 1.35, -0.384), 1.64)
		&"hospital":
			_stretcher(m, Vector3(-0.61, 0, 0.16))
			for x: float in [-1.39, 0.48]:
				m.box(Vector3(x, 0.56, -0.59), Vector3(0.12, 1.11, 0.15), STEEL)
			m.box(Vector3(-0.45, 0.94, -0.59), Vector3(1.92, 0.16, 0.10), ENAMEL)
			for i in 5:
				m.box(Vector3(-1.13 + i * 0.33, 0.94, -0.529), Vector3(0.12, 0.16, 0.04), OXIDE)
			_board(m, Vector3(1.05, 1.50, 0.30), 1.13, ENAMEL)
			m.box(Vector3(1.05, 1.90, 0.36), Vector3(0.44, 0.12, 0.045), OXIDE)
			m.box(Vector3(1.05, 1.90, 0.36), Vector3(0.12, 0.43, 0.045), OXIDE)
			_sign_face(host, Vector3(1.05, 1.49, 0.359), 1.03)
		&"gas_station":
			for x: float in [-0.62, 0.63]:
				_pump(m, Vector3(x, 0, 0.10))
				m.box(Vector3(x, 1.26, -0.62), Vector3(0.13, 2.52, 0.14), STEEL)
			m.box(Vector3(0, 2.61, 0), Vector3(2.44, 0.24, 1.56), OXIDE)
			m.box(Vector3(0, 2.55, 0.79), Vector3(2.42, 0.074, 0.026), ENAMEL)
			_board(m, Vector3(1.43, 2.07, 0.08), 0.63, STEEL)
			m.box(Vector3(1.43, 1.12, 0.08), Vector3(0.37, 2.25, 0.24), STEEL)
			var prices := _StreetMesh.new()
			for row in 3:
				prices.box(Vector3(1.43, 1.97 - row * 0.17, 0.22), Vector3(0.47, 0.094, 0.038), Color("#d49945"))
			_totem_mat = _plain(Color.WHITE, 0.74)
			_totem_mat.vertex_color_use_as_albedo = true
			_totem_mat.emission_enabled = true
			_totem_mat.emission = Color("#b86b24")
			_totem_mat.emission_energy_multiplier = 0.0
			prices.build(host, "PoweredPriceRail", _totem_mat)
			_sign_face(host, Vector3(1.43, 2.30, 0.22), 0.57)
		&"police":
			_roadblock(m, Vector3(-0.68, 0, 0.51), 2.19)
			_roadblock(m, Vector3(-0.55, 0, -0.42), 1.96)
			_board(m, Vector3(1.06, 1.43, -0.07), 1.22, STEEL)
			_sign_face(host, Vector3(1.06, 1.43, -0.014), 1.13)
		&"warehouses":
			var end := Vector3(-0.57, 0, -0.17)
			m.box(end + Vector3.UP * 1.30, Vector3(2.25, 2.56, 0.79), OXIDE)
			for i in 11:
				m.box(end + Vector3(-1.04 + 0.207 * i, 1.31, 0.405), Vector3(0.075, 2.43, 0.06), OXIDE.lerp(SHADE, 0.22 + (i % 2) * 0.09))
			for y: float in [0.10, 2.49]:
				m.box(end + Vector3(0, y, 0.45), Vector3(2.29, 0.12, 0.13), STEEL)
			for x: float in [-0.68, 0.68]:
				m.tube(end + Vector3(x, 1.29, 0.48), 0.037, 2.17, STEEL)
				m.box(end + Vector3(x + 0.16, 1.12, 0.48), Vector3(0.34, 0.048, 0.15), STEEL)
			_pallets(m, Vector3(0.98, 0, 0.11))
			m.box(Vector3(-0.57, 1.80, 0.36), Vector3(1.16, 0.30, 0.042), ENAMEL)
			_sign_face(host, Vector3(-0.57, 1.80, 0.387), 1.12)
		&"industrial":
			_steam_main(m, 3.25, 2.10, -0.37)
			for x: float in [-1.42, 1.42]:
				m.box(Vector3(x, 1.12, -0.37), Vector3(0.24, 2.24, 0.45), STEEL)
				m.box(Vector3(x, 0.22, -0.37), Vector3(0.50, 0.44, 0.54), CONCRETE)
			_board(m, Vector3(0.49, 1.38, 0.34), 1.76, STEEL)
			_sign_face(host, Vector3(0.49, 1.38, 0.394), 1.65)
		&"substation":
			m.box(Vector3(0, 0.76, -0.15), Vector3(1.99, 1.42, 0.92), STEEL)
			for x: float in [-0.79, -0.56, -0.33, -0.10, 0.13, 0.36, 0.59, 0.82]:
				m.box(Vector3(x, 0.78, 0.37), Vector3(0.082, 1.17, 0.32), SHADE)
			for x: float in [-0.68, 0, 0.68]:
				_insulator(m, Vector3(x, 1.48, -0.23))
			for x: float in [-1.63, 1.63]:
				m.box(Vector3(x, 0.72, 0.70), Vector3(0.11, 1.44, 0.10), STEEL)
			for i in 15:
				m.box(Vector3(-1.46 + i * 0.21, 0.52, 0.70), Vector3(0.026, 1.02, 0.037), STEEL)
			for y: float in [0.19, 0.61, 1.02]:
				m.box(Vector3(0, y, 0.70), Vector3(3.26, 0.043, 0.072), STEEL)
			m.box(Vector3(0.79, 1.10, 0.77), Vector3(0.99, 0.35, 0.058), OCHRE)
			_sign_face(host, Vector3(0.79, 1.10, 0.805), 0.92)
		&"power_station":
			for y: float in [2.02, 2.73]:
				_steam_main(m, 3.48, y, -0.36)
			for x: float in [-1.53, 1.53]:
				m.box(Vector3(x, 1.29, -0.38), Vector3(0.27, 2.58, 0.55), CONCRETE)
				m.box(Vector3(x, 0.10, -0.38), Vector3(0.46, 0.20, 0.69), CONCRETE)
			for x: float in [-0.85, 0, 0.85]:
				m.box(Vector3(x, 0.70, 0.32), Vector3(0.81, 1.40, 0.59), STEEL)
				m.box(Vector3(x, 1.23, 0.63), Vector3(0.63, 0.23, 0.046), SHADE)
				m.box(Vector3(x + 0.25, 0.72, 0.68), Vector3(0.044, 0.22, 0.067), OCHRE)
			m.box(Vector3(0, 1.67, 0.45), Vector3(2.53, 0.32, 0.105), ENAMEL)
			_sign_face(host, Vector3(0, 1.67, 0.51), 2.42)


func _sign_face(host: Node3D, at: Vector3, width: float) -> void:
	var marker := Marker3D.new()
	marker.position = at
	marker.set_meta(&"civic_width", width)
	marker.add_to_group(&"civic_sign_face")
	host.add_child(marker)


func _board(m: _StreetMesh, at: Vector3, width: float, paint: Color) -> void:
	var h := at.y - 0.12
	for s: float in [-1.0, 1.0]:
		m.box(Vector3(at.x + s * width * 0.33, h * 0.5, at.z), Vector3(0.08, h, 0.09), STEEL)
	m.box(at, Vector3(width, 0.55, 0.09), paint)
	m.box(at + Vector3(0, 0.30, 0), Vector3(width + 0.08, 0.062, 0.17), STEEL, Vector3(-6, 0, 0))


func _stretcher(m: _StreetMesh, at: Vector3) -> void:
	for x: float in [-0.67, 0.67]:
		for z: float in [-0.26, 0.26]:
			m.tube(at + Vector3(x, 0.10, z), 0.093, 0.065, SHADE, Vector3.BACK)
			m.tube(at + Vector3(x, 0.44, z), 0.036, 0.61, STEEL)
	for z: float in [-0.28, 0.28]:
		m.box(at + Vector3(0, 0.45, z), Vector3(1.60, 0.048, 0.05), STEEL, Vector3(0, 0, 17))
		m.box(at + Vector3(0, 0.45, z), Vector3(1.60, 0.048, 0.05), STEEL, Vector3(0, 0, -17))
	m.box(at + Vector3.UP * 0.78, Vector3(1.92, 0.11, 0.71), STEEL)
	m.box(at + Vector3(-0.06, 0.865, 0), Vector3(1.63, 0.066, 0.58), ENAMEL)
	m.box(at + Vector3(-0.37, 0.918, 0), Vector3(0.45, 0.085, 0.49), OXIDE, Vector3(0, 0, -10))


func _pump(m: _StreetMesh, at: Vector3) -> void:
	m.box(at + Vector3.UP * 0.08, Vector3(1.10, 0.16, 0.66), CONCRETE)
	m.box(at + Vector3.UP * 0.70, Vector3(0.53, 1.09, 0.35), OXIDE)
	m.box(at + Vector3.UP * 1.34, Vector3(0.65, 0.39, 0.43), ENAMEL)
	m.box(at + Vector3(0, 1.37, 0.224), Vector3(0.46, 0.17, 0.04), SHADE)
	m.tube(at + Vector3(0.37, 0.70, 0), 0.032, 0.80, STEEL)
	m.box(at + Vector3(0.32, 1.10, 0), Vector3(0.15, 0.052, 0.072), STEEL)


func _roadblock(m: _StreetMesh, at: Vector3, w: float) -> void:
	m.box(at + Vector3.UP * 0.165, Vector3(w, 0.33, 0.57), CONCRETE)
	m.box(at + Vector3.UP * 0.43, Vector3(w - 0.13, 0.38, 0.31), CONCRETE)
	m.box(at + Vector3.UP * 0.78, Vector3(w, 0.15, 0.10), ENAMEL)
	m.box(at + Vector3(-w * 0.45, 0.68, 0), Vector3(0.18, 0.26, 0.24), SHADE)
	for n in 6:
		m.box(at + Vector3((n - 2.5) * w / 7, 0.78, 0.056), Vector3(0.115, 0.14, 0.027), OXIDE, Vector3(0, 0, -24))


func _pallets(m: _StreetMesh, at: Vector3) -> void:
	for level in 3:
		for x: float in [-0.52, 0.52]:
			m.box(at + Vector3(x, 0.055 + level * 0.18, 0), Vector3(0.125, 0.11, 0.83), WOOD)
		for z: float in [-0.34, -0.115, 0.115, 0.34]:
			m.box(at + Vector3(0, 0.144 + level * 0.18, z), Vector3(1.20, 0.068, 0.161), WOOD)
	m.box(at + Vector3(0, 0.77, -0.05), Vector3(0.97, 0.48, 0.67), WOOD)
	for x: float in [-0.33, 0.33]:
		m.box(at + Vector3(x, 0.77, -0.05), Vector3(0.069, 0.50, 0.68), STEEL)


func _insulator(m: _StreetMesh, at: Vector3) -> void:
	m.tube(at + Vector3.UP * 0.31, 0.076, 0.62, OXIDE, Vector3.UP, 0.058)
	for n in 4:
		m.tube(at + Vector3.UP * (0.1 + n * 0.13), 0.164, 0.058, ENAMEL, Vector3.UP, 0.117)


func _steam_main(m: _StreetMesh, w: float, y: float, z: float) -> void:
	m.tube(Vector3(0, y, z), 0.233, w, STEEL, Vector3.RIGHT)
	for x: float in [-0.33, 0.33]:
		m.tube(Vector3(w * x, y, z), 0.329, 0.137, OXIDE, Vector3.RIGHT)
		for bolt in 5:
			var a := bolt * TAU / 5.0
			m.tube(Vector3(w * x + 0.079, y + 0.284 * sin(a), z + 0.284 * cos(a)), 0.034, 0.067, STEEL, Vector3.RIGHT)


static func _clear_lot(ground: _Ground, bounds: Rect2, avoid: Array[Vector2], gap: float = _Ground.FURNITURE_GAP_M) -> bool:
	for block in ground.reserved:
		if bounds.intersects(block):
			return false
	if not ground.separated(bounds, gap):
		return false
	for point in avoid:
		if point.distance_squared_to(point.clamp(bounds.position, bounds.end)) < 1.8 * 1.8:
			return false
	return true


# Upgrade the visible batches before the district's existing static compactor
# consumes them. Physics, saved positions, shader-stage links and slots survive.
func _upgrade_production(id: StringName) -> void:
	var slots := {"B9Fences": &"fence_wood" if id == &"suburbs" else &"fence_iron"}
	for child: String in slots:
		var batch := get_node_or_null("../ProductionProps/" + child) as MultiMeshInstance3D
		if batch == null or batch.multimesh == null or batch.multimesh.mesh == null:
			continue
		var target_box := batch.multimesh.mesh.get_aabb()
		var model := CityStreetProps.fitted_model(_models, slots[child], target_box)
		if model != null:
			batch.multimesh.mesh = model
			batch.material_override = null
	# Cycle 53: Always use uncovered watertight Soviet vehicles (never covered car_sedan.glb).
	var cars_batch := get_node_or_null("../ProductionProps/B9Cars") as MultiMeshInstance3D
	if cars_batch != null and cars_batch.multimesh != null:
		var vk: int = int(_VEHICLES.variant_for_district(id, 0))
		cars_batch.multimesh.mesh = _VEHICLES.build_mesh(vk, absi(hash(String(id))) % _VEHICLES.PAINT_PALETTE.size())
		cars_batch.material_override = null

const _YARD_CAR := preload("res://assets/mesh/mesh_car.res")
const _YARD_SITES := [
	Vector3(-17, -12, 4), Vector3(19, -25, 86), Vector3(-31, 15, -91),
	Vector3(29, 25, 174), Vector3(-23, 34, 7), Vector3(-28, -27, -84),
	Vector3(33, -17, 174), Vector3(18, 31, 88), Vector3(-12, -31, -4)]
const _PARK_SITES := [
	Vector3(-20, -16, -18), Vector3(20, 18, 37), Vector3(-30, 22, -63),
	Vector3(34, -28, 128), Vector3(-19, 33, 22), Vector3(11, -32, -127)]

# Plots live outside the vehicle lane. Occupancy is checked against the full
# rotated footprint *after* room entries, wells, sleeping bodies and loot settle.
func build_pockets(id: StringName, props: CityStreetProps, ground: _Ground) -> void:
	if id not in [&"park", &"suburbs"]:
		return
	var avoid: Array[Vector2] = []
	for group: StringName in [&"pickup", &"interactable", &"hiding_spot"]:
		for node in get_tree().get_nodes_in_group(group):
			if node is Node3D and props.get_parent().is_ancestor_of(node):
				var point := to_local(node.global_position)
				avoid.append(Vector2(point.x, point.z))
	var sites := _YARD_SITES if id == &"suburbs" else _PARK_SITES
	var mat := _street_material(id)
	for i in sites.size():
		var marker: Vector3 = sites[i]
		var bearing := Basis(Vector3.UP, deg_to_rad(marker.z))
		var origin := Vector3(marker.x, 0, marker.y)
		var sizes: Array[Vector3] = [Vector3(5.08, 3.73, 1.35), Vector3(4.90, 2.62, 3.12), Vector3(4.65, 1.8, 2.35)]
		if id == &"park":
			sizes = [Vector3(3.79, 3.04, 3.79), Vector3(5.0, 1.55, 1.39), Vector3(2.20, 1.02, 0.78)]
		var size := sizes[i % 3]
		var at := _lawn_site(origin, bearing, size, ground, avoid, DistrictArchitect11.half_size(DistrictArchitect11.blueprint(id)))
		if at == Vector3.INF:
			continue
		var plot := Node3D.new()
		plot.name = ("GardenLot" if id == &"suburbs" else "GroveClearing") + str(i + 1)
		plot.transform = Transform3D(bearing, at)
		add_child(plot)
		var key: StringName
		if id == &"suburbs":
			key = [&"fence_wood", &"shed_suburb", &"car_sedan"][i % 3]
			# W08: Use real multi-material car_sedan.glb in GardenLot6 (missing car_van.glb fell back to solid-rust mesh_car.res).
			if i == 5:
				key = &"car_sedan"
		elif i % 3 == 2:
			key = &"bench_park"
		var desired := Vector3(4.9, 1.27, 0.42) if key == &"fence_wood" else Vector3(3.7, 2.49, 3.1)
		if key in [&"car_sedan", &"car_van"]:
			desired = Vector3(4.2, 1.6, 1.91)
		elif key == &"bench_park":
			desired = Vector3(2.13, 0.99, 0.72)
		var model: Mesh = null
		if key != &"":
			model = CityStreetProps.fitted_model(_models, key, AABB(Vector3(-desired.x * 0.5, 0, -desired.z * 0.5), desired))
		if model != null or key in [&"car_sedan", &"car_van"]:
			var instance := MeshInstance3D.new()
			instance.name = "ParkedVehicle" if key in [&"car_sedan", &"car_van"] else "LotModel"
			if key in [&"car_sedan", &"car_van"]:
				# Cycle 53: Uncovered watertight Soviet vehicle kit (no white sheet, no mesh gaps).
				var lot_kind: int = _VEHICLES.Variant.VAN if i == 5 else int(_VEHICLES.variant_for_district(id, i))
				model = _VEHICLES.build_mesh(lot_kind, (i + 2) % _VEHICLES.PAINT_PALETTE.size())
			instance.mesh = model if model != null else _YARD_CAR
			if model == null:
				instance.material_override = _mat("rusted_metal", [Color("#536262"), Color("#5e5b51"), Color("#59545b")][i % 3], 0.64)
			instance.position.y = -instance.mesh.get_aabb().position.y
			plot.add_child(instance)
			_Physics.add_solids(plot, instance.mesh.get_aabb(), [instance.transform])
		else:
			var kit := _StreetMesh.new()
			if id == &"suburbs":
				_garden_lot(kit, i)
			else:
				_grove_clearing(kit, i)
			kit.build(plot, "LotDetails", mat)
			if key == &"shed_suburb":
				_Physics.add_solids(plot, AABB(Vector3(-1.53, 0, -1.24), Vector3(2.56, 1.96, 2.39)), [Transform3D.IDENTITY])
				_Physics.add_solids(plot, AABB(Vector3(1.19, 0, 0.25), Vector3(0.62, 0.96, 0.62)), [Transform3D.IDENTITY], true)
			elif key in [&"fence_wood", &"bench_park"]:
				_Physics.add_solids(plot, AABB(Vector3(-desired.x * 0.5, 0, -desired.z * 0.5), desired), [Transform3D.IDENTITY])
		for part in plot.get_children():
			if part is GeometryInstance3D:
				part.visibility_range_end = 48.0 if i % 3 == 1 else 36.0
				part.visibility_range_end_margin = 2.0
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# The furniture locator prioritizes narrow sidewalk stations. A shed needs
# the interior of a lawn, not a slightly shifted kerb. Search the bounded lot
# in concentric rings, and reserve only an accepted footprint.
func _lawn_site(origin: Vector3, bearing: Basis, size: Vector3, ground: _Ground, avoid: Array[Vector2], half: Vector2) -> Vector3:
	var shape := Transform3D(bearing, Vector3.ZERO) * AABB(Vector3(-size.x * 0.5, 0, -size.z * 0.5), size)
	var footprint := Rect2(Vector2(shape.position.x, shape.position.z), Vector2(shape.size.x, shape.size.z))
	var outer := Rect2(-half + Vector2.ONE * 1.4, half * 2.0 - Vector2.ONE * 2.8)
	var centre := Vector2(origin.x, origin.z)
	for ring in 21:
		var samples := 1 if ring == 0 else maxi(8, ceili(TAU * ring))
		for k in samples:
			var candidate := centre + Vector2.from_angle(TAU * k / samples + ring * 0.43) * (ring * 1.1)
			var lot := Rect2(candidate + footprint.position, footprint.size)
			if not outer.encloses(lot) or candidate.distance_squared_to(Vector2(ground.arrival.x, ground.arrival.z)) < 42.25:
				continue
			if not _clear_lot(ground, lot, avoid, 1.05):
				continue
			var at := Vector3(candidate.x, 0, candidate.y)
			at.y = ground.height(at)
			ground.protect(AABB(shape.position + at, shape.size))
			return at
	return Vector3.INF


func _garden_lot(m: _StreetMesh, i: int) -> void:
	if i % 3 == 0:
		# Narrow sawn pickets and a separately hinged gate. Alternate lots have
		# horizontal garden rails or staggered salvaged planks.
		for x: float in [-2.33, -0.42, 0.72, 2.38]:
			m.box(Vector3(x, 0.62, 0), Vector3(0.13, 1.24, 0.15), WOOD)
		for y: float in [0.30, 0.82]:
			m.box(Vector3(0, y, 0), Vector3(4.84, 0.085, 0.095), SHADE)
		for k in 21:
			var x := -2.27 + k * 0.225
			var h := 0.89 + 0.18 * absf(cos(k * 0.77 + i)) - (0.14 if k in [9, 10, 11] else 0.0)
			if i != 3 or k in [8, 9, 10, 11, 12]:
				m.box(Vector3(x, 0.07 + h * 0.5, 0.09), Vector3(0.14 if i == 0 else 0.185, h, 0.056), WOOD.lerp(ENAMEL, 0.09 * (k % 5)), Vector3(0, 0, 2 if k == 3 else 0))
		m.box(Vector3(0.34, 0.56, 0.16), Vector3(0.07, 1.05, 0.045), STEEL, Vector3(0, 0, -39))
		m.box(Vector3(0.65, 0.81, 0.19), Vector3(0.18, 0.047, 0.11), STEEL)
		# Ceramic line insulators sit below the crossarm on the property's spur.
		m.tube(Vector3(-2.37, 1.83, -0.5), 0.12, 3.66, WOOD, Vector3.UP, 0.083)
		m.box(Vector3(-2.37, 3.45, -0.5), Vector3(0.88, 0.105, 0.12), WOOD)
		for x: float in [-2.69, -2.06]:
			m.tube(Vector3(x, 3.61, -0.5), 0.064, 0.19, ENAMEL)
	else:
		# Overlapping clapboards, a pitched zinc roof, rain barrel and stacked wood.
		m.box(Vector3(-0.25, 0.98, -0.12), Vector3(2.55, 1.96, 2.23), WOOD)
		for row in 6:
			m.box(Vector3(-0.25, 0.21 + row * 0.30, 1.01), Vector3(2.57, 0.064, 0.065), WOOD.darkened(0.19))
		for side: float in [-1.0, 1.0]:
			m.box(Vector3(-0.25 + side * 0.73, 2.13, -0.12), Vector3(1.59, 0.09, 2.62), STEEL, Vector3(0, 0, -side * 16))
		m.box(Vector3(-0.62, 0.77, 1.043), Vector3(0.91, 1.54, 0.11), SHADE)
		m.box(Vector3(-0.58, 0.83, 1.13), Vector3(0.59, 0.07, 0.05), STEEL)
		m.tube(Vector3(1.50, 0.48, 0.56), 0.31, 0.96, OXIDE)
		for row in 2:
			for col in 3 - row:
				m.tube(Vector3(1.61 + 0.24 * col + 0.12 * row, 0.13 + 0.21 * row, -0.51), 0.134, 1.01, WOOD, Vector3.BACK)

func _grove_clearing(m: _StreetMesh, i: int) -> void:
	if i % 3 == 0:
		# Open octagonal rain shelter, with an eave and a shallow conical roof.
		for n in 8:
			var a := TAU * n / 8.0
			var post := Vector3(cos(a) * 1.51, 1.10, sin(a) * 1.51)
			m.tube(post, 0.076, 2.20, WOOD)
			if n not in [1, 2]:
				var next := Vector3(cos(a + TAU / 8.0) * 1.51, 1.10, sin(a + TAU / 8.0) * 1.51)
				m.box((post + next) * 0.5 + Vector3.DOWN * 0.56, Vector3(post.distance_to(next), 0.12, 0.28), WOOD, Vector3(0, rad_to_deg(atan2(post.z - next.z, next.x - post.x)), 0))
		m.tube(Vector3(0, 2.20, 0), 1.78, 0.10, SHADE)
		m.tube(Vector3(0, 2.57, 0), 1.81, 0.70, STEEL, Vector3.UP, 0.12)
	elif i % 3 == 1:
		# Broken yew hedge with woody stems and overlapping clipped foliage.
		for n in 7:
			var x := -2.0 + 0.63 * n
			var h := 0.75 + 0.20 * cos(n * 0.78)
			m.tube(Vector3(x, 0.26, 0.10 * sin(n)), 0.063, 0.52, WOOD)
			m.tube(Vector3(x, 0.41 + h * 0.5, 0.10 * sin(n)), 0.55, h, Color("#53604f"), Vector3.UP, 0.38 + 0.07 * sin(n))
	else:
		for x: float in [-0.78, 0.78]:
			m.box(Vector3(x, 0.24, 0), Vector3(0.12, 0.48, 0.49), STEEL)
			m.box(Vector3(x, 0.58, -0.21), Vector3(0.085, 0.77, 0.084), STEEL)
		for z: float in [-0.20, 0.0, 0.20]:
			m.box(Vector3(0, 0.48, z), Vector3(2.01, 0.08, 0.15), WOOD)
		m.box(Vector3(0, 0.82, -0.24), Vector3(2.01, 0.19, 0.067), WOOD)

# Kept for districts whose dressing still calls the Cycle 22 extension point.
func build_corridors(_id: StringName, _ground: _Ground) -> void:
	return
