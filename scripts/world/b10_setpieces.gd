extends Node3D
## B10 zone set pieces (2026-11-16): the three content-plan zones the store
## recipes need, wired as visual-only world dressing (no collision, no
## navigation, no interactable): the residential playground (yard swing,
## sandbox, chalk sun), the park Keeper's shed (work bench, brass work lamp,
## shortwave radio, papers) and the industrial Workshop B bench under its
## overhead lamp. Both work lights follow their district's power.

const _PBR := preload("res://scripts/world/pbr_sets.gd")
const _PICKUP := preload("res://scripts/art/pickup_meshes.gd")
const BRASS := Color("#c9a24a")
const SODIUM := Color("#ffb36a")
const CHALK := Color(0.72, 0.72, 0.68)
const GROUND_Y: float = 0.06
const ALBEDO_SET_MEAN: float = 0.38

var _district_id: StringName
var _lamp: Light3D
var _lamp_energy: float
var _bulb_mat: StandardMaterial3D
var _bulb_energy: float
var _lens_mat: StandardMaterial3D
var _totem_mat: StandardMaterial3D

func build(district_id: StringName, clear: Array[Vector2], grid: float) -> void:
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
	var wood := _mat("plywood", Color(0.32, 0.27, 0.20), 0.88)
	var dark := _mat("plywood", Color(0.22, 0.19, 0.15), 0.9)
	_box(root, "ShedFloor", Vector3(3.0, 0.10, 2.4), Vector3(0.0, GROUND_Y + 0.05, 0.0), dark)
	_box(root, "ShedBack", Vector3(3.0, 2.3, 0.10), Vector3(0.0, GROUND_Y + 1.2, -1.15), wood)
	for sx in [-1.0, 1.0]:
		_box(root, "ShedSide", Vector3(0.10, 2.3, 2.4), Vector3(sx * 1.45, GROUND_Y + 1.2, 0.0), wood)
	_box(root, "ShedRoof", Vector3(3.3, 0.08, 2.7), Vector3(0.0, GROUND_Y + 2.42, -0.1), dark, Vector3(0.10, 0.0, 0.0))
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


const _Ground := preload("res://scripts/world/physics_props.gd").Ground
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

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func box(at: Vector3, size: Vector3, paint: Color, turn: Vector3 = Vector3.ZERO) -> void:
		var mesh := BoxMesh.new()
		mesh.size = size
		_PARTS.append_surface_to_tool(st, mesh, 0, Transform3D(Basis.from_euler(turn * (PI / 180.0)), at), paint, true)

	func tube(at: Vector3, radius: float, length: float, paint: Color, axis: Vector3 = Vector3.UP, top: float = -1.0) -> void:
		var mesh := CylinderMesh.new()
		mesh.top_radius = top if top >= 0.0 else radius
		mesh.bottom_radius = radius
		mesh.height = length
		mesh.radial_segments = 8
		mesh.rings = 1
		var xf := Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), at)
		_PARTS.append_surface_to_tool(st, mesh, 0, xf, paint, true)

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


# Each pier is a surveyed support, not an obstacle placement request. Coordinates
# are X/Z in the district; site two turns through 90 degrees on a cross street.
# Asymmetric bearings leave the existing clinics, school thresholds and north
# junctions intact. The span follows those bearings; no paving is re-authored.
const _CORRIDORS := {
	&"suburbs": [Vector4(-15.0, -29.5, -1.80, -20.5), Vector4(-14, 3.30, -14, 16.50), Vector4(0.86, 3.35, 0.76, 0.76)],
	&"residential": [Vector4(-1.04, -15.75, 12.16, -15.75), Vector4(10.5, 17, 10.5, 29), Vector4(1.18, 1.8, 1, 1)],
	&"park": [Vector4(-21.84, -31.5, -8.64, -31.5), Vector4(8, -10.05, 8, 2.85), Vector4(0.99, 2.35, 1, 1)],
	&"school": [Vector4(2.72, -21.75, 15.62, -13.0), Vector4(16.5, 3.76, 16.5, 16.66), Vector4(0.99, 2.30, 0.76, 0.40)],
	&"hospital": [Vector4(-18.60, -38.25, -5.40, -27.50), Vector4(19, -1.12, 19, 12.08), Vector4(1.14, 2.05, 1, 1)],
	&"gas_station": [Vector4(-26.67, -24.75, -13.47, -20.75), Vector4(11, 7.85, 11, 21.05), Vector4(1.28, 3.42, 1, 1)],
	&"police": [Vector4(-6, -27.25, 7.20, -27.25), Vector4(12.5, -6.30, 12.5, 7.20), Vector4(1.16, 3.05, 1, 1)],
	&"warehouses": [Vector4(9.96, -21.75, 23.46, -22.25), Vector4(23.5, 5.01, 23.5, 18.51), Vector4(2.12, 5.75, 1, 1)],
	&"industrial": [Vector4(-13.52, -26.75, -0.32, -28.25), Vector4(8, -9.20, 8, 2.80), Vector4(1.57, 3.30, 0.55, 1)],
	&"substation": [Vector4(-25.50, -39.25, -12.30, -39.25), Vector4(12, 3.36, 12, 17.76), Vector4(1.44, 3.16, 1, 1)],
	&"power_station": [Vector4(20.89, -35.5, 34.09, -35.5), Vector4(12, 19.48, 12, 31.48), Vector4(1.65, 3.42, 1, 1)],
}
const LIMESTONE := Color("#cbc1a8")
const MASONRY := Color("#ad6d51")
const PORCELAIN := Color("#ded8c2")
const PETROL := Color("#537478")
const IRON := Color("#657078")
const TAR := Color("#313b3f")

# One array surface for BOTH crossings. Bake in district space; the render
# thread never sees the ribs, flanges, slats or bolt collars as separate nodes.
class _CorridorMesh extends _StreetMesh:
	var pose := Transform3D.IDENTITY
	var _cube := BoxMesh.new()
	var _bar := CylinderMesh.new()

	func _init() -> void:
		super()
		_bar.height = 1.0
		_bar.top_radius = 0.5
		_bar.bottom_radius = 0.5
		_bar.radial_segments = 10
		_bar.rings = 0

	func slab(at: Vector3, size: Vector3, tint: Color) -> void:
		_PARTS.append_surface_to_tool(st, _cube, 0, pose * Transform3D(Basis.from_scale(size), at), tint, true)

	func spar(a: Vector3, b: Vector3, thick: float, deep: float, tint: Color) -> void:
		var d := b - a
		var turn := Basis(Quaternion(Vector3.UP, d.normalized()))
		var xf := Transform3D(turn.scaled_local(Vector3(thick, d.length(), deep)), (a + b) * 0.5)
		_PARTS.append_surface_to_tool(st, _cube, 0, pose * xf, tint, true)

	func bar(a: Vector3, b: Vector3, diameter: float, tint: Color) -> void:
		var d := b - a
		var turn := Basis(Quaternion(Vector3.UP, d.normalized()))
		var xf := Transform3D(turn.scaled_local(Vector3(diameter, d.length(), diameter)), (a + b) * 0.5)
		_PARTS.append_surface_to_tool(st, _bar, 0, pose * xf, tint, true)

	func plate(xs: Vector2, low: Vector2, high: Vector2, z: float, depth: float, tint: Color) -> void:
		var p := Vector3(xs.x, low.x, z + depth * 0.5)
		var q := Vector3(xs.x, high.x, p.z)
		var r := Vector3(xs.y, high.y, p.z)
		var s := Vector3(xs.y, low.y, p.z)
		var back := Vector3.FORWARD * depth
		_quad(p, q, r, s, tint)
		_quad(s + back, r + back, q + back, p + back, tint)
		_quad(q, q + back, r + back, r, tint)
		_quad(s, s + back, p + back, p, tint)
		_quad(p, p + back, q + back, q, tint)
		_quad(r, r + back, s + back, s, tint)

	func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
		var n := (pose.basis * (c - a)).cross(pose.basis * (b - a)).normalized()
		var tangent := (pose.basis * (b - a)).normalized()
		for p: Vector3 in [a, b, c, a, c, d]:
			st.set_normal(n)
			st.set_tangent(Plane(tangent, 1.0))
			st.set_uv(Vector2(p.x + p.z, p.y))
			st.set_color(tint)
			st.add_vertex(pose * p)

	func truss(h: float, low: float, high: float, z: float, thick: float, bays: int, tint: Color) -> void:
		for y: float in [low, high]:
			slab(Vector3(0, y, z), Vector3(h * 2.0 + thick, thick, thick * 1.6), tint)
		for i in bays:
			var a := Vector3(lerpf(-h, h, float(i) / bays), low if i % 2 == 0 else high, z)
			var b := Vector3(lerpf(-h, h, float(i + 1) / bays), high if i % 2 == 0 else low, z)
			spar(a, b, thick * 0.78, thick, tint)

	func main_pipe(h: float, y: float, z: float, dia: float, paint: Color) -> void:
		bar(Vector3(-h, y, z), Vector3(h, y, z), dia, paint)
		for f: float in [-0.78, -0.28, 0.31, 0.80]:
			var x := h * f
			bar(Vector3(x - 0.075, y, z), Vector3(x + 0.075, y, z), dia * 1.23, IRON)


func build_corridors(id: StringName, ground: _Ground) -> void:
	if not _CORRIDORS.has(id) or ground == null:
		return
	var survey: Array = _CORRIDORS[id]
	var kit := _CorridorMesh.new()
	for crossing in 2:
		var pair: Vector4 = survey[crossing]
		var feet: Vector4 = survey[2]
		var a := Vector3(pair.x, 0, pair.y)
		var b := Vector3(pair.z, 0, pair.w)
		a.y = ground.height(a)
		b.y = ground.height(b)
		var grade := maxf(a.y, b.y)
		var across := Vector3.RIGHT if crossing == 0 else Vector3.BACK
		var road := Basis(across, Vector3.UP, across.cross(Vector3.UP))
		for side: float in [-1.0, 1.0]:
			var p := a if side < 0 else b
			var lot_scale := (feet.z if side < 0 else feet.w) if crossing == 0 else 1.0
			kit.pose = Transform3D(road, Vector3(p.x, grade, p.z))
			_corridor_foot(kit, id, side, feet.x * lot_scale, feet.y * lot_scale, p.y - grade)
		var delta := b - a
		delta.y = 0
		var width := delta.dot(across)
		var skew := Basis(delta / width, Vector3.UP, road.z)
		var mid := (a + b) * 0.5
		mid.y = grade
		# The forecourt roof is truly rectangular, not a sheared approximation:
		# the skewed column pair lands on opposing ends of its deep soffit.
		kit.pose = Transform3D(road if id == &"gas_station" else skew, mid)
		_corridor_span(kit, id, width * 0.5)
	kit.st.index()
	var texture_set := "rusted_metal"
	if id == &"suburbs":
		texture_set = "plywood"
	elif id in [&"residential", &"school", &"hospital", &"power_station"]:
		texture_set = "cracked_concrete"
	var surface := _mat(texture_set, Color.WHITE, 0.76 if id == &"park" else 0.89)
	surface.vertex_color_use_as_albedo = true
	surface.emission_enabled = false
	surface.uv1_world_triplanar = true
	kit.build(self, "CorridorArchitecture", surface)


# A common foundation detail and nothing else is shared between the silhouettes.
# Work in local metres, with the as-surveyed width and depth of each shoulder.
func _corridor_foot(m: _CorridorMesh, id: StringName, side: float, w: float, d: float, bottom: float) -> void:
	var toe := 0.18
	m.slab(Vector3(0, (toe + bottom) * 0.5, 0), Vector3(w, toe - bottom, d), CONCRETE)
	match id:
		&"suburbs":
			m.slab(Vector3(0, 2.16, 0), Vector3(w * 0.57, 3.96, w * 0.65), WOOD)
			for z: float in [-0.41, 0.41]:
				m.slab(Vector3(0, 0.81, d * z), Vector3(w * 0.39, 1.26, 0.15), WOOD)
			for y: float in [0.49, 0.99]:
				m.slab(Vector3(side * w * 0.17, y, 0), Vector3(0.09, 0.14, d * 0.96), WOOD)
			for i in 12:
				var z := (float(i) / 11.0 - 0.5) * d * 0.9
				var picket := 1.20 + 0.12 * cos(float(i) * 0.55)
				m.slab(Vector3(side * w * 0.28, toe + picket * 0.5, z), Vector3(0.095, picket, d / 16.0), LIMESTONE)
			if side > 0:
				m.bar(Vector3(0, toe, -d * 0.36), Vector3(0, 5.75, -d * 0.36), w * 0.33, WOOD)
				m.slab(Vector3(0, 5.53, -d * 0.36), Vector3(1.90, 0.19, 0.22), WOOD)
				for x: float in [-0.62, 0.62]:
					m.bar(Vector3(x, 5.61, -d * 0.36), Vector3(x, 5.93, -d * 0.36), 0.16, PORCELAIN)
		&"residential":
			m.slab(Vector3(0, 3.57, 0), Vector3(w * 0.82, 6.78, d * 0.86), CONCRETE)
			m.slab(Vector3(0, 2.18, d * 0.44), Vector3(w * 0.82, 3.64, 0.07), TAR)
			for i in 9:
				m.slab(Vector3(0, 0.52 + i * 0.415, d * 0.46), Vector3(w * 0.9, 0.13, d * 0.076), LIMESTONE)
			m.slab(Vector3(0, 6.96, 0), Vector3(w, 0.27, d), LIMESTONE)
		&"park":
			m.slab(Vector3(0, 1.70, 0), Vector3(w * 0.80, 3.04, w * 0.80), LIMESTONE)
			for y: float in [0.41, 2.52, 3.23]:
				m.slab(Vector3(0, y, 0), Vector3(w, 0.17, w), CONCRETE)
			m.bar(Vector3(0, 3.27, 0), Vector3(0, 4.22, 0), w * 0.27, IRON)
			for z: float in [-0.42, 0.42]:
				m.slab(Vector3(0, 1.54, d * z), Vector3(0.14, 2.72, 0.15), WOOD)
			m.slab(Vector3(0, 2.96, 0), Vector3(w, 0.19, d), WOOD)
			m.spar(Vector3(-w * 0.47, 3.05, 0), Vector3(0, 3.33, 0), 0.12, d, PETROL)
			m.spar(Vector3(0, 3.33, 0), Vector3(w * 0.47, 3.05, 0), 0.12, d, PETROL)
		&"school":
			m.slab(Vector3(0, 2.33, 0), Vector3(w * 0.82, 4.30, d * 0.43), MASONRY)
			for j in 3:
				var h := 1.76 - j * 0.38
				m.slab(Vector3(0, toe + h * 0.5, (0.12 + j * 0.13) * d), Vector3(w * 0.64, h, d * 0.22), MASONRY)
			for y: float in [1.13, 2.26, 3.39, 4.48]:
				m.slab(Vector3(0, y, 0), Vector3(w, 0.12, d * 0.48), LIMESTONE)
			if side < 0:
				var stem := Vector3(0, 0, -d * 0.38)
				m.bar(stem + Vector3.UP * toe, stem + Vector3.UP * 3.18, 0.095, IRON)
				m.slab(stem + Vector3(0, 3.16, 0), Vector3(w * 0.96, 0.59, 0.066), PORCELAIN)
				var rim := stem + Vector3(0, 2.97, 0.16)
				for j in 10:
					var a := TAU * j / 10.0
					var b := TAU * (j + 1) / 10.0
					m.bar(rim + Vector3(cos(a), 0, sin(a)) * 0.16, rim + Vector3(cos(b), 0, sin(b)) * 0.16, 0.033, OXIDE)
		&"hospital":
			m.slab(Vector3(0, 2.30, 0), Vector3(w * 0.86, 4.24, d * 0.86), LIMESTONE)
			for z: float in [-0.32, 0.32]:
				m.slab(Vector3(-side * w * 0.45, 2.22, d * z), Vector3(w * 0.09, 3.84, d * 0.16), PETROL)
			m.slab(Vector3(0, 4.21, 0), Vector3(w, 0.34, d), CONCRETE)
		&"gas_station":
			m.slab(Vector3(0, 2.44, -d * 0.17), Vector3(w * 0.46, 4.53, d * 0.26), IRON)
			m.slab(Vector3(-side * w * 0.20, 4.41, -d * 0.17), Vector3(w, 0.36, d * 0.31), IRON)
			var pump := Vector3(0, 0, d * 0.27)
			m.slab(pump + Vector3.UP * 0.75, Vector3(w * 0.61, 1.14, d * 0.24), PETROL)
			m.slab(pump + Vector3.UP * 1.64, Vector3(w * 0.73, 0.64, d * 0.28), PORCELAIN)
			m.slab(pump + Vector3(0, 1.76, d * 0.146), Vector3(w * 0.55, 0.21, 0.035), TAR)
			if side > 0:
				m.slab(Vector3(0, 2.56, -d * 0.41), Vector3(w * 0.68, 4.76, 0.15), MASONRY)
				for j in 4:
					m.slab(Vector3(0, 2.72 + j * 0.40, -d * 0.41 + 0.09), Vector3(w * 0.59, 0.23, 0.038), PORCELAIN)
		&"police":
			m.slab(Vector3(0, 0.73, 0), Vector3(w * 0.9, 1.10, d * 0.91), CONCRETE)
			for z: float in [-0.32, 0.32]:
				m.slab(Vector3(0, 2.85, d * z), Vector3(0.19, 3.16, 0.20), IRON)
			for j in 3:
				var y := 1.29 + j * 1.03
				var start := -0.32 if j % 2 == 0 else 0.32
				m.spar(Vector3(0, y, d * start), Vector3(0, y + 1.03, -d * start), 0.11, 0.12, IRON)
			m.slab(Vector3(0, 4.39, 0), Vector3(w, 0.26, d), SHADE)
			if side < 0:
				var a := Vector3(-w * 0.30, 1.15, d * 0.36)
				var b := a + Vector3(w * 0.62, 3.93, 0)
				m.spar(a, b, 0.20, 0.21, PORCELAIN)
				for j in 5:
					m.spar(a.lerp(b, j * 0.20), a.lerp(b, j * 0.20 + 0.105), 0.211, 0.222, MASONRY)
		&"warehouses":
			for level in 2:
				var y := toe + level * 2.51
				var paint := (PETROL if side < 0 else MASONRY) if level == 0 else (OXIDE if side < 0 else IRON)
				m.slab(Vector3(0, y + 1.23, 0), Vector3(w * 0.93, 2.46, d * 0.96), paint)
				for cap: float in [0.08, 2.44]:
					m.slab(Vector3(0, y + cap, 0), Vector3(w, 0.13, d), SHADE)
				for j in 17:
					m.slab(Vector3(-side * w * 0.471, y + 1.24, (float(j) / 16.0 - 0.5) * d * 0.9), Vector3(w * 0.051, 2.29, 0.088), paint)
				for x: float in [-0.39, -0.24, 0.24, 0.39]:
					m.slab(Vector3(w * x, y + 1.25, d * 0.488), Vector3(0.067, 2.24, 0.071), IRON)
		&"industrial":
			m.bar(Vector3(0, toe, d * 0.21), Vector3(0, 3.86, d * 0.21), w * 0.88, IRON)
			for y: float in [0.47, 2.09, 3.69]:
				m.bar(Vector3(0, y, d * 0.21), Vector3(0, y + 0.12, d * 0.21), w * 0.97, MASONRY)
			for z: float in [-0.38, 0.39]:
				m.slab(Vector3(side * w * 0.33, 3.29, d * z), Vector3(w * 0.20, 6.22, 0.18), IRON)
			m.slab(Vector3(0, 4.37, 0), Vector3(w, 0.26, d * 0.94), OXIDE)
			m.slab(Vector3(0, 6.41, 0), Vector3(w, 0.26, d * 0.94), IRON)
		&"substation":
			for x: float in [-0.30, 0.30]:
				m.slab(Vector3(w * x, 3.98, -d * 0.12), Vector3(0.15, 7.60, 0.20), IRON)
			for j in 7:
				var x := w * (0.30 if j % 2 == 0 else -0.30)
				m.spar(Vector3(x, 0.42 + j * 1.02, -d * 0.12), Vector3(-x, 1.44 + j * 1.02, -d * 0.12), 0.092, 0.10, IRON)
			m.slab(Vector3(0, 1.10, d * 0.22), Vector3(w * 0.74, 1.84, d * 0.39), PETROL)
			for j in 8:
				m.slab(Vector3(0, 1.09, d * (0.04 + j * 0.05)), Vector3(w * 0.91, 1.46, 0.061), IRON)
			for z: float in [-0.45, 0.45]:
				m.slab(Vector3(-side * w * 0.46, 0.98, d * z), Vector3(0.075, 1.60, 0.075), IRON)
			for y: float in [0.53, 1.13, 1.68]:
				m.slab(Vector3(-side * w * 0.46, y, 0), Vector3(0.067, 0.056, d * 0.91), IRON)
		&"power_station":
			m.slab(Vector3(side * w * 0.20, 3.87, 0), Vector3(w * 0.53, 7.38, d * 0.69), CONCRETE)
			for z: float in [-0.32, 0.32]:
				m.spar(Vector3(-side * w * 0.35, toe, d * z), Vector3(side * w * 0.22, 7.48, d * z), w * 0.23, d * 0.21, LIMESTONE)
			for y: float in [0.72, 4.54, 6.92]:
				m.slab(Vector3(0, y, 0), Vector3(w, 0.19, d * 0.96), IRON)


func _corridor_span(m: _CorridorMesh, id: StringName, h: float) -> void:
	match id:
		&"suburbs":
			# Open king-post gable. The long roof slopes, not an advertising
			# billboard, carry the silhouette and cast a dark reveal below.
			for side: float in [-1.0, 1.0]:
				var eave := Vector3(side * (h + 0.35), 4.24, 0)
				m.spar(eave, Vector3(0, 6.14, 0), 0.24, 2.64, WOOD)
				m.spar(eave + Vector3.BACK * 1.29, Vector3(0, 6.14, 1.29), 0.23, 0.14, LIMESTONE)
				m.spar(Vector3(side * h, 4.06, 0.88), Vector3(side * h * 0.56, 4.98, 0.88), 0.17, 0.20, WOOD)
			m.slab(Vector3(0, 4.18, 0.88), Vector3(h * 2.0, 0.24, 0.25), WOOD)
			m.slab(Vector3(0, 5.10, 0.88), Vector3(0.24, 1.85, 0.23), WOOD)
			m.slab(Vector3(0, 6.21, 0), Vector3(0.29, 0.11, 2.77), IRON)
		&"residential":
			# Precast spandrel. The actual curved soffit remains open; each
			# narrow construction joint catches torchlight at a different angle.
			for i in 12:
				var a := float(i) / 12.0
				var b := float(i + 1) / 12.0
				var x := Vector2(lerpf(-h, h, a), lerpf(-h, h, b))
				var y := Vector2(4.00 + 1.02 * sin(PI * a), 4.00 + 1.02 * sin(PI * b))
				m.plate(x, y, Vector2(7.06, 7.06), 0.0, 2.65, LIMESTONE if i % 3 == 0 else CONCRETE)
			for i in 7:
				var x := (i - 3) * h * 0.257
				m.slab(Vector3(x, 6.20, 1.34), Vector3(h * 0.20, 0.73, 0.06), SHADE)
				m.slab(Vector3(x, 5.83, 1.39), Vector3(h * 0.226, 0.105, 0.18), LIMESTONE)
				m.slab(Vector3(x, 6.20, 1.39), Vector3(0.089, 0.74, 0.10), CONCRETE)
			m.slab(Vector3(0, 7.10, 0), Vector3(h * 2.0 + 0.29, 0.17, 2.84), LIMESTONE)
		&"park":
			# Concentric forged bows with open sky between them, leaves and
			# curved double scrolls (no transparent metalwork textures).
			for i in 16:
				var t := float(i) / 16.0
				var u := float(i + 1) / 16.0
				var a := Vector3(lerpf(-h, h, t), 4.06 + 1.22 * sin(PI * t), 0)
				var b := Vector3(lerpf(-h, h, u), 4.06 + 1.22 * sin(PI * u), 0)
				m.bar(a, b, 0.21, IRON)
				m.bar(a + Vector3.UP * 0.63, b + Vector3.UP * 0.63, 0.17, OCHRE)
				var tip := (a + b) * 0.5 + Vector3(0, 0.60, 0.03)
				m.bar(a, tip, 0.10, IRON)
				m.bar(tip, b, 0.10, IRON)
				if i % 2 == 0:
					m.spar(tip - Vector3.UP * 0.035, tip + Vector3.UP * 0.17, 0.075, 0.075, OCHRE)
			for s: float in [-1, 1]:
				for j in 7:
					var a := float(j) * PI * 1.60 / 7.0
					var b := float(j + 1) * PI * 1.60 / 7.0
					var p := Vector3(s * (0.53 + 0.43 * cos(a)), 5.64 + 0.31 * sin(a), 0.08)
					var q := Vector3(s * (0.53 + 0.43 * cos(b)), 5.64 + 0.31 * sin(b), 0.08)
					m.bar(p, q, 0.098, OCHRE)
			m.plate(Vector2(-0.16, 0.16), Vector2(5.72, 5.72), Vector2(5.98, 6.19), 0, 0.19, OCHRE)
		&"school":
			for z: float in [-0.55, 0.55]:
				m.truss(h, 4.34, 5.58, z, 0.165, 10, PETROL)
			for i in 6:
				m.slab(Vector3((i - 2.5) * h / 3.0, 5.57, 0), Vector3(0.12, 0.13, 1.19), IRON)
			m.slab(Vector3(0, 4.99, 0.63), Vector3(h * 0.83, 1.09, 0.13), MASONRY)
			for y: float in [4.47, 5.51]:
				m.slab(Vector3(0, y, 0.72), Vector3(h * 0.85, 0.079, 0.08), LIMESTONE)
			# Enamel open-book relief; nothing textual to localize.
			for side: float in [-1.0, 1.0]:
				m.spar(Vector3(0, 4.75, 0.73), Vector3(side * 0.80, 4.96, 0.73), 0.12, 0.14, PORCELAIN)
				m.spar(Vector3(0, 4.97, 0.73), Vector3(side * 0.80, 5.18, 0.73), 0.12, 0.14, PORCELAIN)
			m.slab(Vector3(0, 5.73, 0), Vector3(1.73, 0.26, 1.15), MASONRY)
		&"hospital":
			m.slab(Vector3(0, 4.32, 0), Vector3(2.0 * h + 0.40, 0.39, 3.37), LIMESTONE)
			m.slab(Vector3(0, 5.29, 0), Vector3(h * 2.0, 1.60, 2.79), PETROL)
			for z: float in [-1.42, 1.42]:
				for i in 9:
					var x := lerpf(-h, h, i / 8.0)
					m.slab(Vector3(x, 5.29, z), Vector3(0.20, 1.64, 0.15), LIMESTONE)
				m.slab(Vector3(0, 5.03, z), Vector3(h * 2.0, 0.13, 0.15), PORCELAIN)
				m.slab(Vector3(0, 5.45, z * 1.047), Vector3(2.50, 2.15, 0.25), PORCELAIN)
				m.slab(Vector3(0, 5.45, z * 1.16), Vector3(1.52, 0.47, 0.09), OXIDE)
				m.slab(Vector3(0, 5.45, z * 1.20), Vector3(0.47, 1.54, 0.086), OXIDE)
			m.slab(Vector3(0, 6.15, 0), Vector3(2.0 * h + 0.42, 0.20, 3.17), LIMESTONE)
		&"gas_station":
			m.slab(Vector3(0, 4.72, 0), Vector3(13, 0.69, 7), PORCELAIN)
			for z: float in [-3.45, 3.45]:
				m.slab(Vector3(0, 4.89, z), Vector3(13, 0.32, 0.115), MASONRY)
			for x: float in [-6.44, 6.44]:
				m.slab(Vector3(x, 4.89, 0), Vector3(0.12, 0.32, 6.79), MASONRY)
			m.slab(Vector3(0, 5.17, 0), Vector3(12.92, 0.24, 6.91), IRON)
			for i in 7:
				m.slab(Vector3((i - 3) * 1.69, 4.358, 0), Vector3(0.12, 0.059, 6.73), IRON)
		&"police":
			m.truss(h, 4.25, 5.41, -0.30, 0.20, 8, IRON)
			m.slab(Vector3(0, 4.23, 0), Vector3(h * 2.0, 0.27, 1.54), SHADE)
			m.slab(Vector3(0, 5.41, 0.67), Vector3(2.0 * h, 0.14, 0.15), IRON)
			for i in 9:
				m.slab(Vector3((i - 4) * h / 4.0, 4.84, 0.67), Vector3(0.089, 1.06, 0.11), IRON)
			m.slab(Vector3(h * 0.36, 4.95, 0.69), Vector3(h * 0.83, 0.90, 0.15), PETROL)
			for i in 5:
				m.slab(Vector3(-h * 0.54 + i * 0.40, 4.27, 0.79), Vector3(0.21, 0.22, 0.065), OCHRE)
		&"warehouses":
			for y: float in [5.17, 6.28]:
				m.slab(Vector3(0, y, 0), Vector3(2.0 * h + 0.47, 0.22, 0.85), OCHRE)
			m.slab(Vector3(0, 5.73, 0), Vector3(h * 2.0, 0.97, 0.23), OXIDE)
			for i in 9:
				m.slab(Vector3((i - 4) * h / 4.0, 5.74, 0), Vector3(0.14, 1.06, 0.71), OCHRE)
			m.slab(Vector3(-h * 0.28, 5.11, 0), Vector3(1.73, 0.43, 1.04), IRON)
			m.bar(Vector3(-h * 0.28, 4.84, 0), Vector3(-h * 0.28, 5.11, 0), 0.22, IRON)
		&"industrial":
			# Three distinct pipe diameters on one rack; a maintenance walk
			# sits above them and its guard rail breaks the upper skyline.
			m.main_pipe(h, 4.90, 0.75, 0.89, OXIDE)
			m.main_pipe(h, 5.26, -0.77, 0.61, IRON)
			m.main_pipe(h, 5.91, -0.04, 0.98, PETROL)
			m.truss(h, 4.42, 6.37, -0.95, 0.20, 6, IRON)
			m.slab(Vector3(0, 6.40, 0), Vector3(2 * h + 0.38, 0.19, 2.09), IRON)
			m.slab(Vector3(0, 7.32, 1), Vector3(2 * h, 0.115, 0.13), IRON)
			m.slab(Vector3(0, 6.87, 1), Vector3(2 * h, 0.088, 0.10), IRON)
			for i in 9:
				m.slab(Vector3((i - 4) * h / 4.0, 6.88, 1), Vector3(0.09, 0.97, 0.10), IRON)
		&"substation":
			for z: float in [-0.44, 0.44]:
				m.truss(h, 7.24, 8.08, z, 0.16, 10, IRON)
			for i in 3:
				var x := (i - 1) * h * 0.68
				m.slab(Vector3(x, 7.31, 0), Vector3(0.19, 0.18, 1.15), IRON)
				m.bar(Vector3(x, 5.22, 0), Vector3(x, 7.30, 0), 0.15, IRON)
				for j in 7:
					var y := 5.63 + j * 0.217
					m.bar(Vector3(x, y, 0), Vector3(x, y + 0.12, 0), 0.52, PORCELAIN)
				m.slab(Vector3(x, 5.19, 0), Vector3(0.22, 0.20, 0.93), OCHRE)
			for z: float in [-0.38, 0.38]:
				m.bar(Vector3(-h, 5.11, z), Vector3(h, 5.11, z), 0.19, OCHRE)
		&"power_station":
			# Heavy haunches leave the centre of the twin mains exposed.
			m.plate(Vector2(-h, -h * 0.47), Vector2(4.67, 7.40), Vector2(7.93, 7.93), -0.45, 2.63, LIMESTONE)
			m.plate(Vector2(h * 0.47, h), Vector2(7.40, 4.67), Vector2(7.93, 7.93), -0.45, 2.63, LIMESTONE)
			m.slab(Vector3(0, 7.69, -0.45), Vector3(h * 2.0 + 0.88, 0.58, 2.72), CONCRETE)
			m.slab(Vector3(0, 8.18, -0.45), Vector3(h * 2.0 + 0.57, 0.42, 2.54), LIMESTONE)
			m.main_pipe(h, 5.53, 0.61, 1.22, IRON)
			m.main_pipe(h, 6.83, -0.24, 1.09, OXIDE)
			for x: float in [-0.58, 0.58]:
				m.slab(Vector3(h * x, 6.33, 0.58), Vector3(0.24, 2.67, 0.28), IRON)
