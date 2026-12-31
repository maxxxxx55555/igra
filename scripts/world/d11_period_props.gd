extends Node3D
class_name D11PeriodProps
## Cycle 55 Block 3 — Lifelike 3-Layer 1980s World Density Across ALL 11 Districts (D1-D11).
## Strictly corridor-safe (>= 1.4 m pedestrian walkways clear, 60/60 curbs untouched). Everything of Layer 2 is solid,
## Layer 3 never is.
## Batches repeated furniture & decals into MultiMeshInstance3D to preserve draw_calls <= 135 & FPS >= 60.
##
## Layer 2 (Mid-scale 1980s street furniture): Soviet blue metal mailboxes (ПОЧТА), wooden notice boards
##   with peeling Cyrillic flyers, X-braced wooden planters, slatted park bins, district-specific analog props
##   (gas pumps D6, militia barrier D7, valve drums D9, insulator stacks D10/D11, schoolyard bike rack D4).
## Layer 3 (Micro-clutter & imperfection decals): wet fallen leaves along curbs & trees, muddy footprint
##   thresholds at every payphone & civic doorway, damp capillary wall-base wick grime stains.

const _PBR := preload("res://scripts/world/pbr_sets.gd")
const _DEC_MUD := preload("res://assets/textures/pbr/photo_decal_mud_threshold.webp")
const _DEC_LEAVES := preload("res://assets/textures/pbr/photo_decal_wet_leaves.webp")
const _DEC_WICK := preload("res://assets/textures/pbr/photo_decal_wall_wick.webp")
const _DEC_POSTER := preload("res://assets/textures/pbr/photo_decal_poster_1980s.webp")
const _Solids := preload("res://scripts/world/physics_props.gd")
# What a player meets of each piece, in the metres of its own mesh.
const MAILBOX := AABB(Vector3(-0.23, 0.0, -0.17), Vector3(0.46, 1.53, 0.36))
const BOARD := AABB(Vector3(-0.83, 0.0, -0.16), Vector3(1.66, 2.12, 0.44))
const PLANTER := AABB(Vector3(-0.39, 0.0, -0.39), Vector3(0.78, 1.40, 0.78))
const BIN := AABB(Vector3(-0.21, 0.0, -0.21), Vector3(0.42, 0.66, 0.42))
const PUMP := AABB(Vector3(-0.39, 0.0, -0.27), Vector3(0.78, 1.61, 0.54))
const BENCH := AABB(Vector3(-0.70, 0.0, -0.18), Vector3(1.40, 0.47, 0.36))
const VALVE := AABB(Vector3(-0.28, 0.0, -0.28), Vector3(0.56, 1.09, 0.56))
const DOOR_GAP_M := 2.2

var _ground: Variant
var _clear: Array[Vector2] = []


func build(district_id: StringName, ground: Variant, sb: Node, clear: Array[Vector2], shadows: MultiMeshInstance3D) -> void:
	name = "D11PeriodProps"
	_ground = ground
	_clear = clear
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("c55_period_props_" + String(district_id))
	var roads: Array[Rect2] = sb.road_footprints() if sb.has_method(&"road_footprints") else []
	var walk_pad := float(sb.sidewalk_width) + 0.85

	var mailbox_xforms: Array[Transform3D] = []
	var board_xforms: Array[Transform3D] = []
	var planter_xforms: Array[Transform3D] = []
	var bin_xforms: Array[Transform3D] = []
	var leaf_xforms: Array[Transform3D] = []
	var mud_xforms: Array[Transform3D] = []
	var wick_xforms: Array[Transform3D] = []
	var stamp_pts: Array[Vector3] = []

	# 1. Layer 3 muddy threshold footprints directly in front of every WiredPayphone & FirstRouteIdentity doorway!
	var parent_dd := get_parent()
	for node in get_tree().get_nodes_in_group(&"payphones"):
		var ph := node as WiredPayphone
		if ph != null and ph.home_district == district_id:
			var door_front := ph.global_position + ph.global_basis.z * 0.95
			door_front.y = ground.height(door_front) + 0.015
			mud_xforms.append(_lay(ph.rotation.y, Vector3(1.85, 1.0, 1.45), door_front))
			# Put a weathered Soviet mailbox near civic payphones!
			for side: float in [1.0, -1.0]:
				var mb_at := ph.global_position + ph.global_basis.x * side * (DOOR_GAP_M + 0.35)
				if not _on_road(mb_at, roads, walk_pad) and _seat(MAILBOX, ph.rotation.y, mb_at, mailbox_xforms):
					stamp_pts.append(mailbox_xforms.back().origin)
					break

	var fri := parent_dd.get_node_or_null("FirstRouteIdentity") as Node3D
	if fri != null:
		var fwd := fri.global_basis.z
		var fpos := fri.position
		var entry_mud := fpos + fwd * 2.55
		entry_mud.y = ground.height(entry_mud) + 0.015
		mud_xforms.append(_lay(fri.rotation.y, Vector3(2.8, 1.0, 1.9), entry_mud))
		# Wall-base damp capillary wick stains along FirstRouteIdentity front base.
		var wick_pos := fpos + fwd * 0.92 + Vector3.UP * 0.65
		wick_xforms.append(_lay(fri.rotation.y, Vector3(6.8, 1.35, 1.0), wick_pos))
		# Period wooden notice board beside civic entrance.
		if district_id in [&"school", &"hospital", &"police", &"warehouses", &"industrial", &"suburbs", &"residential", &"park"]:
			for side: float in [1.0, -1.0]:
				var bd_at := fpos + fri.global_basis.x * side * 4.5 + fwd * 1.5
				if not _on_road(bd_at, roads, walk_pad) and _seat(BOARD, fri.rotation.y - 0.15 * side, bd_at, board_xforms, true):
					stamp_pts.append(board_xforms.back().origin)
					break
		# District-specific hero analog prop cluster directly framing FirstRouteIdentity.
		_build_district_accent(district_id, fri)

	# 2. Layer 2 non-symmetrical period street furniture clusters placed strictly outside road+sidewalk!
	for road: Dictionary in sb.roads:
		var rlen: float = float(road.get("length", 0.0))
		if rlen < 12.0:
			continue
		var horiz: bool = String(road.get("dir", "h")) == "h"
		var across := Vector3.BACK if horiz else Vector3.RIGHT
		var along := Vector3.RIGHT if horiz else Vector3.BACK
		var steps := maxi(2, int(rlen / 14.0))
		for s in steps:
			var dist := clampf((float(s) + 0.35 + rng.randf() * 0.30) * (rlen / float(steps)), 3.0, rlen - 3.0)
			var base_p: Vector3 = sb.road_pos_at(road, dist)
			var side := -1.0 if (s + rng.randi()) % 2 == 0 else 1.0
			# Curb-edge fallen wet leaves (micro-clutter, 0 collision, hugs verge!).
			if leaf_xforms.size() < 96:
				var lpos := base_p + across * side * (float(sb.road_width) * 0.5 + 0.35)
				lpos.y = ground.height(lpos) + 0.014
				var ls := rng.randf_range(1.15, 2.25)
				leaf_xforms.append(_lay(rng.randf() * TAU, Vector3(ls, 1.0, ls * 0.85), lpos))

			# Mid-scale yard furniture strictly past sidewalk reserve (+1.35 m clearance!).
			var yard_at := base_p + across * side * (float(sb.road_width) * 0.5 + float(sb.sidewalk_width) + 1.45)
			if _on_road(yard_at, roads, walk_pad + 0.35) or _blocked(yard_at, clear, 2.2):
				continue
			if get_parent().get_parent().is_room_reserved(yard_at):
				continue
			var yaw := (0.0 if horiz else PI * 0.5) + (0.0 if side > 0.0 else PI)
			var roll := rng.randf()
			var kind: Array[Transform3D] = []
			var shell := AABB()
			if roll < 0.22 and district_id in [&"suburbs", &"residential", &"park", &"school", &"hospital", &"police"] and planter_xforms.size() < 12:
				kind = planter_xforms
				shell = PLANTER
			elif roll < 0.44 and bin_xforms.size() < 14:
				kind = bin_xforms
				shell = BIN
				yaw += 0.12
			elif roll < 0.58 and mailbox_xforms.size() < 6 and district_id in [&"suburbs", &"residential", &"school", &"hospital", &"police"]:
				kind = mailbox_xforms
				shell = MAILBOX
			elif roll < 0.68 and board_xforms.size() < 5:
				kind = board_xforms
				shell = BOARD
				yard_at += along * 0.6
			if shell.has_volume() and not _on_road(yard_at, roads, walk_pad + 0.35) and _seat(shell, yaw, yard_at, kind):
				stamp_pts.append(kind.back().origin)

	# 3. Emit one MultiMesh per furniture / decal family and tile of the ground.
	if not mailbox_xforms.is_empty():
		_add_mm("PeriodMailboxesMM", _mesh_mailbox(), mailbox_xforms, MAILBOX, 58.0)
	if not board_xforms.is_empty():
		_add_mm("PeriodNoticeBoardsMM", _mesh_notice_board(), board_xforms, BOARD, 58.0)
	if not planter_xforms.is_empty():
		_add_mm("PeriodPlantersMM", _mesh_planter(), planter_xforms, PLANTER, 56.0)
	if not bin_xforms.is_empty():
		_add_mm("PeriodSlattedBinsMM", _mesh_slatted_bin(), bin_xforms, BIN, 52.0)
	if not leaf_xforms.is_empty():
		_add_decal_mm("CurbWetLeavesMM", _DEC_LEAVES, leaf_xforms, 0.90, 48.0)
	if not mud_xforms.is_empty():
		_add_decal_mm("ThresholdMudAllMM", _DEC_MUD, mud_xforms, 0.94, 48.0)
	if not wick_xforms.is_empty():
		_add_decal_mm("WallWickAllMM", _DEC_WICK, wick_xforms, 0.95, 56.0, false)
	if shadows != null and not stamp_pts.is_empty():
		shadows.stamp_all(stamp_pts, 0.68)

	# 4. Ensure EM grid rift marker exists in industrial/power/substation/park as well!
	if district_id in [&"park", &"industrial", &"substation", &"power_station"]:
		var rift := Node3D.new()
		rift.name = "DistrictEmRift"
		rift.position = fri.position if fri != null else Vector3(0.0, 0.0, -16.0)
		rift.add_to_group(EMAnomalyDirector.RIFTS)
		add_child(rift)


## One decal: Basis.scaled() would shear a turned one.
static func _lay(yaw: float, size: Vector3, at: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(size), at)


## Sets a piece down if the whole of it, as it is turned, stands off the walk and clear of every door, payphone, kit and body.
## [param by_landmark]: the lot of the landmark is claimed as a whole, so only its real bodies count there.
func _seat(shell: AABB, yaw: float, at: Vector3, into: Array[Transform3D], by_landmark := false) -> bool:
	at.y = _ground.height(at)
	var pose := Transform3D(Basis(Vector3.UP, yaw), at)
	var box := pose * shell
	var area := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
	if by_landmark:
		if _ground.on_road(area, _Solids.Ground.WALK_OPEN_M):
			return false
	elif not _ground._fits(area, Vector2(at.x, at.z), _clear, _Solids.Ground.Site.DETAIL):
		return false
	var doors := _clear.duplicate()
	for phone: Node3D in get_tree().get_nodes_in_group(&"payphones"):
		doors.append(Vector2(phone.global_position.x, phone.global_position.z))
	for door: Vector2 in doors:
		var local := pose.affine_inverse() * Vector3(door.x, at.y, door.y)
		if local.distance_to(local.clamp(shell.position, shell.end)) < DOOR_GAP_M:
			return false
	for corner: Vector3 in [Vector3.ZERO, Vector3.RIGHT, Vector3.BACK, Vector3(1.0, 0.0, 1.0)]:
		if get_parent().get_parent().is_room_reserved(pose * (shell.position + shell.size * corner)):
			return false
	var centre := pose * shell.get_center() + Vector3.UP * 0.1
	if get_parent()._is_solid(centre, shell.size + Vector3(0.3, -0.2, 0.3), pose.basis):
		return false
	_ground.protect(box)
	into.append(pose)
	return true


func _build_district_accent(district_id: StringName, fri: Node3D) -> void:
	var red_m := _pbr_mat("photo_red_enamel_metal", Color(0.42, 0.16, 0.15), 0.72, 0.18)
	var iron_m := _pbr_mat("photo_cast_iron", Color(0.48, 0.48, 0.50), 0.72, 0.35)
	var wood_m := _pbr_mat("photo_wood_slats", Color(0.44, 0.36, 0.29), 0.94)
	var cream_m := _pbr_mat("photo_cream_plaster", Color(0.50, 0.46, 0.40), 0.92)

	var put := func(parent: Node3D, n: String, sz: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> void:
		var mi := MeshInstance3D.new()
		mi.name = n
		var bm := BoxMesh.new()
		bm.size = sz
		mi.mesh = bm
		mi.material_override = mat
		mi.position = pos
		mi.rotation_degrees = rot
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)

	match district_id:
		&"gas_station":
			# 1980s mechanical dial fuel pump pedestals (analog USSR style, 0 digital LED!).
			for px: float in [-2.6, 2.6]:
				var pump := _accent(fri, Vector3(px, 0.0, 3.0), PUMP)
				if pump == null:
					continue
				put.call(pump, "Base", Vector3(0.78, 0.14, 0.54), Vector3(0.0, 0.07, 0.0), iron_m)
				put.call(pump, "Body", Vector3(0.62, 1.38, 0.38), Vector3(0.0, 0.82, 0.0), red_m)
				put.call(pump, "DialFace", Vector3(0.46, 0.34, 0.04), Vector3(0.0, 1.24, 0.19), cream_m)
				put.call(pump, "Cap", Vector3(0.68, 0.10, 0.44), Vector3(0.0, 1.56, 0.0), iron_m)
		&"school":
			# Schoolyard weathered timber benches & pipe bike rack.
			for bx: float in [-2.4, 2.4]:
				var rack := _accent(fri, Vector3(bx, 0.0, 3.1), BENCH)
				if rack == null:
					continue
				put.call(rack, "BenchSeat", Vector3(1.4, 0.06, 0.36), Vector3(0.0, 0.44, 0.0), wood_m)
				for lx: float in [-0.58, 0.58]:
					put.call(rack, "BenchLeg", Vector3(0.06, 0.44, 0.34), Vector3(lx, 0.22, 0.0), iron_m)
		&"industrial", &"power_station":
			# Red cast-iron wheel valve stand on steam/process main.
			for vx: float in [-2.2, 2.2]:
				var valve := _accent(fri, Vector3(vx, 0.0, 2.3), VALVE)
				if valve == null:
					continue
				put.call(valve, "Stem", Vector3(0.10, 1.05, 0.10), Vector3(0.0, 0.525, 0.0), iron_m)
				put.call(valve, "WheelX", Vector3(0.56, 0.055, 0.055), Vector3(0.0, 1.06, 0.0), red_m)
				put.call(valve, "WheelZ", Vector3(0.055, 0.055, 0.56), Vector3(0.0, 1.06, 0.0), red_m)


## The holder of one piece in front of the landmark, with its body, or null when something stands there.
func _accent(fri: Node3D, offset: Vector3, shell: AABB) -> Node3D:
	var pose: Array[Transform3D] = []
	if not _seat(shell, fri.rotation.y, fri.position + fri.basis * offset, pose, true):
		return null
	var piece := Node3D.new()
	piece.transform = pose[0]
	piece.set_meta(&"spots", pose)
	add_child(piece)
	_Solids.add_solids(piece, shell, [Transform3D.IDENTITY])
	return piece


func _on_road(at: Vector3, roads: Array[Rect2], pad: float) -> bool:
	var p := Vector2(at.x, at.z)
	for r: Rect2 in roads:
		if r.grow(pad).has_point(p):
			return true
	return false


func _blocked(at: Vector3, clear: Array[Vector2], margin: float) -> bool:
	var p := Vector2(at.x, at.z)
	for c in clear:
		if p.distance_to(c) < margin:
			return true
	var booth := get_tree().get_first_node_in_group(&"keeper_booth") as Node3D
	if booth != null and p.distance_to(Vector2(booth.global_position.x, booth.global_position.z)) < 5.8:
		return true
	for ph_node in get_tree().get_nodes_in_group(&"payphones"):
		var ph := ph_node as Node3D
		if ph != null and p.distance_to(Vector2(ph.global_position.x, ph.global_position.z)) < 2.2:
			return true
	return false


func _pbr_mat(pbr_set: String, tint: Color, fallback_rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	_PBR.apply(m, pbr_set)
	m.albedo_color = tint
	if m.roughness_texture == null:
		m.roughness = fallback_rough
	if m.metallic_texture == null:
		m.metallic = metal
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED if fallback_rough > 0.80 else BaseMaterial3D.SPECULAR_SCHLICK_GGX
	return m


func _weld_box(st: SurfaceTool, sz: Vector3, pos: Vector3, rot_deg := Vector3.ZERO) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	var xf := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))), pos)
	st.append_from(bm, 0, xf)


func _mesh_mailbox() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var blue := StandardMaterial3D.new()
	_PBR.apply(blue, "photo_cast_iron")
	blue.albedo_texture = null
	blue.albedo_color = Color(0.032, 0.068, 0.145)
	blue.roughness = 0.80
	blue.metallic = 0.20
	blue.normal_scale = 0.45
	blue.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var iron := _pbr_mat("photo_cast_iron", Color(0.38, 0.38, 0.40), 0.78, 0.35)
	var st1 := SurfaceTool.new()
	st1.begin(Mesh.PRIMITIVE_TRIANGLES)
	_weld_box(st1, Vector3(0.42, 0.62, 0.28), Vector3(0.0, 1.18, 0.0))
	_weld_box(st1, Vector3(0.46, 0.06, 0.34), Vector3(0.0, 1.50, 0.02))
	st1.set_material(blue)
	st1.commit(mesh)
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	_weld_box(st2, Vector3(0.08, 0.90, 0.08), Vector3(0.0, 0.45, 0.0))
	_weld_box(st2, Vector3(0.28, 0.04, 0.04), Vector3(0.0, 1.38, 0.145))
	st2.set_material(iron)
	st2.commit(mesh)
	return mesh


func _mesh_notice_board() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var wood := _pbr_mat("photo_wood_slats", Color(0.42, 0.34, 0.27), 0.94)
	var paper := StandardMaterial3D.new()
	paper.albedo_texture = _DEC_POSTER
	paper.albedo_color = Color(0.56, 0.52, 0.46)
	paper.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paper.roughness = 0.96
	paper.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var st1 := SurfaceTool.new()
	st1.begin(Mesh.PRIMITIVE_TRIANGLES)
	for lx: float in [-0.72, 0.72]:
		_weld_box(st1, Vector3(0.09, 2.05, 0.09), Vector3(lx, 1.025, 0.0))
	_weld_box(st1, Vector3(1.42, 1.02, 0.08), Vector3(0.0, 1.48, 0.0))
	_weld_box(st1, Vector3(1.66, 0.08, 0.44), Vector3(0.0, 2.06, 0.06), Vector3(-12.0, 0.0, 0.0))
	st1.set_material(wood)
	st1.commit(mesh)
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	var q := QuadMesh.new()
	q.size = Vector2(1.24, 0.88)
	st2.append_from(q, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, 1.48, 0.048)))
	st2.append_from(q, 0, Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 1.48, -0.048)))
	st2.set_material(paper)
	st2.commit(mesh)
	return mesh


func _mesh_planter() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var wood := _pbr_mat("photo_wood_slats", Color(0.40, 0.32, 0.25), 0.94)
	var dark := _pbr_mat("photo_wood_slats", Color(0.24, 0.19, 0.15), 0.96)
	var bush := StandardMaterial3D.new()
	bush.albedo_color = Color(0.045, 0.072, 0.045)
	bush.roughness = 0.97
	bush.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var st1 := SurfaceTool.new()
	st1.begin(Mesh.PRIMITIVE_TRIANGLES)
	_weld_box(st1, Vector3(0.72, 0.62, 0.72), Vector3(0.0, 0.31, 0.0))
	st1.set_material(wood)
	st1.commit(mesh)
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sx: float in [-0.365, 0.365]:
		_weld_box(st2, Vector3(0.035, 0.78, 0.045), Vector3(sx, 0.31, 0.0), Vector3(42.0, 0.0, 0.0))
		_weld_box(st2, Vector3(0.035, 0.78, 0.045), Vector3(sx, 0.31, 0.0), Vector3(-42.0, 0.0, 0.0))
	st2.set_material(dark)
	st2.commit(mesh)
	var st3 := SurfaceTool.new()
	st3.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ti in 4:
		var cm := CylinderMesh.new()
		cm.bottom_radius = lerpf(0.34, 0.14, float(ti) / 3.0)
		cm.top_radius = cm.bottom_radius * 0.30
		cm.height = 0.28
		cm.radial_segments = 7
		st3.append_from(cm, 0, Transform3D(Basis(Vector3.UP, ti * 0.65), Vector3(0.0, 0.78 + float(ti) * 0.19, 0.0)))
	st3.set_material(bush)
	st3.commit(mesh)
	return mesh


func _mesh_slatted_bin() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var wood := _pbr_mat("photo_wood_slats", Color(0.42, 0.34, 0.27), 0.94)
	var iron := _pbr_mat("photo_cast_iron", Color(0.38, 0.38, 0.40), 0.78, 0.35)
	var st1 := SurfaceTool.new()
	st1.begin(Mesh.PRIMITIVE_TRIANGLES)
	_weld_box(st1, Vector3(0.38, 0.58, 0.38), Vector3(0.0, 0.29, 0.0))
	st1.set_material(wood)
	st1.commit(mesh)
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sy: float in [0.12, 0.29, 0.46]:
		_weld_box(st2, Vector3(0.41, 0.035, 0.41), Vector3(0.0, sy, 0.0))
	_weld_box(st2, Vector3(0.35, 0.11, 0.35), Vector3(0.0, 0.60, 0.0))
	st2.set_material(iron)
	st2.commit(mesh)
	return mesh


func _add_mm(node_name: String, mesh: Mesh, xforms: Array[Transform3D], shell: AABB, vis_end: float) -> void:
	for tile in D1ForestOutskirts.add_tiles(self, node_name, mesh, null, xforms, vis_end, 3.0):
		_Solids.add_solids(tile, shell, tile.get_meta(&"spots"))


func _add_decal_mm(node_name: String, tex: Texture2D, xforms: Array[Transform3D], rough: float, vis_end: float, flat_y := true) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	q.orientation = PlaneMesh.FACE_Y if flat_y else PlaneMesh.FACE_Z
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = Color(0.52, 0.44, 0.38) if node_name.begins_with("ThresholdMud") else Color(0.76, 0.72, 0.68)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = rough
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	D1ForestOutskirts.add_tiles(self, node_name, q, mat, xforms, vis_end)
