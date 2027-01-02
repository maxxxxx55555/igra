extends Node3D
## What stands in the street is solid, stands ahead of the arrival and leaves the walk open.
## godot --headless --path . res://tests/c56_world/check.tscn -- suburbs,park 1
## The arguments are the districts (all eleven without them) and the graphics tier.

const _GUARD := preload("res://scripts/core/qa_launch_guard.gd")
const WALK_M := 1.4
const TILE_M := 24.0
## Drawn solids of the first route: name of the mesh, and the height at which a walking body meets it.
const HEROES := {
	&"school": ["SchoolWing"],
	&"hospital": ["WardFront", "HeroAmbulance"],
	&"police": ["PrecinctFront", "HeroPoliceSedan"],
	&"warehouses": ["LoadingDockDeck"],
	&"industrial": ["FactoryHall"],
	&"substation": ["BallastPad", "YardFenceF"],
	&"power_station": ["TurbineHall"],
	&"gas_station": ["GasStationCanopy", "GasStationKiosk"],
}

var passed := 0
var failed := 0
var _id: StringName
var _root: Node3D
var _space: PhysicsDirectSpaceState3D


func expect(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		printerr("FAIL [C56] ", _id, " ", label)


func _ready() -> void:
	if not OS.is_debug_build():
		get_tree().quit(2)
		return
	if OS.get_environment("TLS_UDG_GUARDED") != "1" and QaLaunchGuard._owned_snapshot.is_empty():
		var base := OS.get_user_data_dir()
		var snapshot := base + QaLaunchGuard.SNAPSHOT_SUFFIX
		if DirAccess.dir_exists_absolute(snapshot) or not _GUARD.snapshot(base, snapshot, OS.get_process_id()):
			get_tree().quit(2)
			return
		QaLaunchGuard._owned_snapshot = snapshot
	get_tree().create_timer(300.0, true, false, true).timeout.connect(func() -> void:
		printerr("C56_WORLD_CHECKS timeout")
		GameManager.quit_game(2))
	_run.call_deferred()


func _run() -> void:
	seed(5656)
	var args := OS.get_cmdline_user_args()
	var ids: Array[StringName] = DistrictSceneFactory.DISTRICTS.duplicate()
	if not args.is_empty() and not args[0].is_empty():
		ids.assign(Array(args[0].split(",")).map(func(n: String) -> StringName: return StringName(n)))
	SettingsManager.set_graphics_tier(int(args[1]) if args.size() > 1 else 1)
	QaLaunchGuard.qa_launch = true
	SaveSystem.mark_onboard_done()
	GameManager._change_state(GameManager.GameState.PLAYING)
	DistrictManager.current_district = String(ids[0])
	var world := preload("res://scenes/main_3d.tscn").instantiate()
	add_child(world)
	var runtime := world.get_node("WorldRuntime")
	for id in ids:
		_id = id
		runtime.load_district(id)
		for tick in 14:
			if is_inside_tree():
				await get_tree().physics_frame
		if not is_inside_tree() or not is_instance_valid(runtime):
			return
		_root = runtime._district_root
		if GameManager.player is CharacterBody3D:
			(GameManager.player as CharacterBody3D).set_physics_process(false)
		for enemy in get_tree().get_nodes_in_group(&"enemies"):
			enemy.set_physics_process(false)
		_space = _root.get_world_3d().direct_space_state
		_check_relays()
		_check_walks()
		_check_heroes()
		_check_period()
		_check_tiles()
		if DisplayServer.get_name() != "headless":
			await _check_picture()
			if not is_inside_tree():
				return
		if _id == &"suburbs":
			_check_opening()
	print("C56_WORLD_CHECKS pass=%d fail=%d" % [passed, failed])
	GameManager.quit_game(1 if failed > 0 else 0)


func _roads() -> Array[Rect2]:
	return (_root.get_node("StreetBuilder") as StreetBuilder).road_footprints()


func _flat(box: AABB) -> Rect2:
	return Rect2(box.position.x, box.position.z, box.size.x, box.size.z)


func _on_road(area: Rect2, margin := 0.0) -> bool:
	for road in _roads():
		if road.grow(margin).intersects(area):
			return true
	return false


## The dummy renderer forgets the poses of a MultiMesh: read what the builder kept beside it.
func _spots(batch: Node) -> Array:
	return batch.get_meta(&"spots", []) if batch != null else []


func _check_relays() -> void:
	var cases := _root.get_node("Props/DistrictDressing/Crates") as MultiMeshInstance3D
	var shell := cases.multimesh.mesh.get_aabb()
	var stands := _spots(cases)
	var rooms: Array = _root.get_meta(&"district_rooms", [])
	var slot := 0
	var on_road := 0
	var apart := 0
	for i in Wave2GameBridge.RELAY_OFFSETS.size():
		if i >= 2 and i - 2 < rooms.size():
			continue
		var stand: AABB = (stands[slot] as Transform3D) * shell
		slot += 1
		var part := _root.get_node_or_null("Wave2Content/RelayPart_%02d" % (i + 1)) as Node3D
		on_road += int(_on_road(_flat(stand)))
		if part == null or Vector2(part.position.x, part.position.z).distance_to(Vector2(stand.get_center().x, stand.get_center().z)) > 0.05:
			apart += 1
		elif _on_road(Rect2(part.position.x, part.position.z, 0.0, 0.0).grow(0.05)):
			on_road += 1
	print("[C56_RELAY] %s stands=%d on_road=%d apart=%d" % [_id, slot, on_road, apart])
	expect(on_road == 0, "%d relay stands on the road" % on_road)
	expect(apart == 0, "%d relays without their stand" % apart)


## Nothing solid within 1.4 m of the carriageway: the walk along every road stays open in one piece.
func _check_walks() -> void:
	var tight := {}
	var props := _root.get_node("Props/DistrictDressing")
	var batches: Array[Node] = []
	for kind: String in ["Crates", "Barrels", "Bins", "Hydrants"]:
		batches.append(props.get_node_or_null(kind))
	batches.append_array(props.find_children("Period*", "MultiMeshInstance3D", true, false))
	for batch in batches:
		if batch == null:
			continue
		var shell := (batch as MultiMeshInstance3D).multimesh.mesh.get_aabb()
		for pose: Transform3D in _spots(batch):
			if _on_road(_flat(pose * shell), WALK_M - 0.001):
				tight[String(batch.name)] = int(tight.get(String(batch.name), 0)) + 1
				print("[C56_TIGHT] %s %s #%d box=%s" % [_id, batch.name, _spots(batch).find(pose), _flat(pose * shell)])
	print("[C56_WALK] %s %s" % [_id, tight])
	expect(tight.is_empty(), "walk narrower than %.1f m: %s" % [WALK_M, tight])


func _hits(shape: Shape3D, at: Transform3D, under: Node) -> int:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = at
	query.collision_mask = 1
	var found := 0
	for hit in _space.intersect_shape(query, 32):
		if under == null or under.is_ancestor_of(hit["collider"]):
			found += 1
	return found


func _check_heroes() -> void:
	var holder := _root.get_node_or_null("Props/DistrictDressing/FirstRouteIdentity") as Node3D
	if not HEROES.has(_id):
		return
	expect(holder != null, "first landmark missing")
	if holder == null:
		return
	var arrival := Vector3(-8.0, 0.0, -8.0)
	var way := (holder.get_node(String(HEROES[_id][0])) as Node3D).global_position - arrival
	way.y = 0.0
	var off := rad_to_deg(way.angle_to(Vector3.FORWARD))
	print("[C56_HERO] %s %.1f m, %.1f deg off the arrival view" % [_id, way.length(), off])
	expect(way.length() >= 12.0 and way.length() <= 25.0 and off <= 40.0, "landmark %.1f m away, %.1f deg off the arrival view" % [way.length(), off])
	# From the first look the way to it is open: the first solid on the line is the landmark itself.
	var eye := arrival + Vector3.UP * 1.7
	var sight := _space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, holder.global_position + Vector3.UP * 2.4, 1))
	expect(sight.is_empty() or holder.is_ancestor_of(sight["collider"]), "landmark hidden behind %s" % ("" if sight.is_empty() else String(_root.get_path_to(sight["collider"]))))
	var body := CapsuleShape3D.new()
	body.radius = 0.3
	body.height = 1.5
	for hero: String in HEROES[_id]:
		var mesh := holder.get_node(hero) as MeshInstance3D
		var box := mesh.global_transform * mesh.get_aabb()
		if box.size.y < 0.3:
			var ray := PhysicsRayQueryParameters3D.create(box.get_center() + Vector3.UP, box.get_center() + Vector3.DOWN, 1)
			var hit := _space.intersect_ray(ray)
			expect(not hit.is_empty() and absf((hit["position"] as Vector3).y - box.end.y) < 0.02, hero + " does not carry a step")
		else:
			var at := Vector3(box.get_center().x, box.position.y + 0.95, box.get_center().z)
			expect(_hits(body, Transform3D(Basis.IDENTITY, at), holder) > 0, hero + " can be walked through")
	if _id == &"gas_station":
		var pumps := _root.get_node("Props/DistrictDressing/D11PeriodProps").find_children("FuelPump1980s", "MeshInstance3D", true, false)
		expect(pumps.size() == 2, "D6 fuel pump GLBs missing")
		for pump: MeshInstance3D in pumps:
			var solids := pump.get_parent().find_children("Solids*", "StaticBody3D", true, false)
			expect(not solids.is_empty() and ((solids[0] as StaticBody3D).collision_layer & 1) != 0, "FuelPump1980s lacks Layer-1 collision")
			var pump_box := pump.global_transform * pump.get_aabb()
			expect(_hits(body, Transform3D(Basis.IDENTITY, pump_box.get_center() + Vector3.UP * 0.45), pump.get_parent()) > 0, "FuelPump1980s can be walked through")


## Every trunk and every period prop has its own body, and none stands inside another solid.
func _check_period() -> void:
	var props := _root.get_node("Props/DistrictDressing")
	var bare := {}
	var inside := {}
	var total := 0
	for layer: String in ["D1ForestOutskirts", "D11PeriodProps"]:
		var holder := props.get_node_or_null(layer)
		if holder == null:
			continue
		for body: StaticBody3D in holder.find_children("Solids*", "StaticBody3D", true, false):
			for shape: CollisionShape3D in body.get_children():
				total += 1
				var query := PhysicsShapeQueryParameters3D.new()
				query.shape = shape.shape
				query.transform = shape.global_transform.translated(Vector3.UP * 0.12)
				query.collision_mask = 1
				query.margin = 0.0
				query.exclude = [body.get_rid()]
				for hit in _space.intersect_shape(query, 8):
					var other := hit["collider"] as Node
					if other is CharacterBody3D or String(other.name) in ["GroundBody", "StreetCollision"]:
						continue
					var key := "%s in %s" % [body.name, _root.get_path_to(other)]
					inside[key] = int(inside.get(key, 0)) + 1
		var needs := holder.find_children("Period*", "MultiMeshInstance3D", true, false) + holder.find_children("*GroveMM*", "MultiMeshInstance3D", true, false)
		for batch: MultiMeshInstance3D in needs:
			var probe := SphereShape3D.new()
			probe.radius = 0.12
			for pose: Transform3D in _spots(batch):
				if _hits(probe, Transform3D(Basis.IDENTITY, batch.global_transform * pose.origin + Vector3.UP * 0.4), holder) == 0:
					bare[String(batch.name)] = int(bare.get(String(batch.name), 0)) + 1
			if _spots(batch).is_empty():
				bare[String(batch.name)] = -1
	print("[C56_SOLID] %s shapes=%d bare=%s inside=%s" % [_id, total, bare, inside])
	expect(bare.is_empty(), "props without a body: %s" % bare)
	expect(inside.is_empty(), "props inside other solids: %s" % inside)
	expect(total > 0, "no solid period props")


## With a window only: on dead mains without a torch nothing in the street reaches the glass (the painted sky with its moon
## and stars is left out of the count), and the lit street keeps to its draw calls.
func _check_picture() -> void:
	get_window().size = Vector2i(800, 450)
	UIManager._clear_boot_curtain(false)
	UIManager.close(&"main_menu")
	for layer: CanvasLayer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		layer.hide()
	var eye := get_viewport().get_camera_3d()
	var air: Environment = get_tree().root.find_children("*", "WorldEnvironment", true, false)[0].environment
	var sky := air.sky
	var turned := {}
	if GameManager.player.flashlight_enabled:
		GameManager.player.toggle_flashlight()
	var lit := 0
	var draws := 0
	for stage: int in [DistrictData.Stage.DARK, DistrictData.Stage.FULL]:
		PowerGrid.get_district(_id).stage = stage as DistrictData.Stage
		EventBus.district_stage_changed.emit(_id, stage)
		air.sky = null if stage == DistrictData.Stage.DARK else sky
		air.background_mode = Environment.BG_SKY if air.sky != null else Environment.BG_COLOR
		air.background_color = Color.BLACK
		for view in 8:
			GameManager.player.rotation.y = view * TAU / 8.0
			for tick in 40 if view == 0 else 4:
				if is_inside_tree():
					await get_tree().process_frame
			if not is_inside_tree():
				return
			turned[Vector3i((eye.global_basis.z * 100.0).round())] = true
			var image := get_viewport().get_texture().get_image()
			if stage > 0:
				draws = maxi(draws, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
				continue
			image.convert(Image.FORMAT_RGB8)
			var bytes := image.get_data()
			lit = maxi(lit, bytes.size() - bytes.count(0))  # colour channels above zero
	if not is_inside_tree():
		return
	PowerGrid.reset()
	expect(turned.size() == 8 and eye == get_viewport().get_camera_3d(), "the eye looked all round (%d)" % turned.size())
	expect(lit == 0 and draws <= 150, "nothing glows on dead mains and the lit street is within 150 draws (%d, %d)" % [lit, draws])
	print("[C56_PICTURE] %s lit_channels=%d of %d px draws=%d" % [_id, lit, get_window().size.x * get_window().size.y, draws])


## The first minutes of a run at the forest edge: nothing of them glows on dead mains, and they wait for the reader.
func _check_opening() -> void:
	var dressing := _root.get_node("Props/DistrictDressing")
	var forest := dressing.get_node("D1ForestOutskirts")
	expect(forest.get_node_or_null("BoothCreakTimer") != null, "the booth creaks whether or not the sound was up when it was built")
	var phone: WiredPayphone
	for node: WiredPayphone in get_tree().get_nodes_in_group(&"payphones"):
		phone = node
	expect(phone != null, "the street has its payphone")
	if phone == null:
		return
	var opening := ForestOpening.new()
	add_child(opening)
	opening.begin(_root, phone)
	var bulbs: Array[Node] = get_tree().get_nodes_in_group(EMAnomalyDirector.EMITTERS).filter(func(n: Node) -> bool: return dressing.is_ancestor_of(n))
	var strung := bulbs.filter(func(n: Node) -> bool: return n.get_parent().name == &"Garland")
	expect(strung.size() >= 2, "the string hangs (%d spans)" % strung.size())
	for stage: int in [0, 1, 2, 3, 0]:
		PowerGrid.get_district(&"suburbs").stage = stage as DistrictData.Stage
		EventBus.district_stage_changed.emit(&"suburbs", stage)
		var burning := bulbs.filter(func(n: Node) -> bool: return EMAnomalyDirector.is_burning(n as Node3D)).size()
		expect(burning == (bulbs.size() if stage > 0 else 0), "stage %d: %d of %d bulbs burn" % [stage, burning, bulbs.size()])
		var mist: MultiMeshInstance3D = forest.get("_mist_mm")
		var glow: float = (forest.get("_mist_mat") as ShaderMaterial).get_shader_parameter(&"air_light")
		expect((glow > 0.0) == (stage > 0) and (stage > 0 or not mist.visible), "stage %d: the mist scatters %.2f" % [stage, glow])
	GameManager.player = phone
	GameManager.current_state = GameManager.GameState.PLAYING
	UIManager._clear_boot_curtain(false)
	for group: StringName in [&"onboarding_open", &"onboarding_tour", &""]:
		if group != &"":
			add_to_group(group)
		var before := [opening.beat, opening._clock]
		opening._process(0.5)
		expect(([opening.beat, opening._clock] == before) == (group != &""), "the beats wait for the reader (%s)" % group)
		if group != &"":
			remove_from_group(group)
	GameManager.player = null
	opening.free()


## Visibility ranges are measured from the middle of a batch: a batch as wide as the district pops at its edge.
func _check_tiles() -> void:
	var wide := {}
	var batches := 0
	for layer: String in ["D1ForestOutskirts", "D11PeriodProps"]:
		var holder := _root.get_node_or_null("Props/DistrictDressing/" + layer)
		if holder == null:
			continue
		for batch: MultiMeshInstance3D in holder.find_children("*", "MultiMeshInstance3D", true, false):
			if batch.visibility_range_end <= 0.0 or _spots(batch).is_empty():
				continue
			batches += 1
			var area := Rect2()
			for i in _spots(batch).size():
				var at: Vector3 = (_spots(batch)[i] as Transform3D).origin
				area = Rect2(at.x, at.z, 0.0, 0.0) if i == 0 else area.expand(Vector2(at.x, at.z))
			if maxf(area.size.x, area.size.y) > TILE_M:
				wide[String(batch.name)] = snappedf(maxf(area.size.x, area.size.y), 0.1)
	# What the tiles cost: their draws from the arrival, at the worst of eight views, against one batch per family.
	var eye := Camera3D.new()
	add_child(eye)
	eye.position = Vector3(-8.0, 1.7, -8.0)
	var most := 0
	var merged := 0
	for turn in 8:
		eye.rotation.y = turn * TAU / 8.0
		var planes := eye.get_frustum()
		var draws := 0
		var families := {}
		for layer: String in ["D1ForestOutskirts", "D11PeriodProps"]:
			var holder := _root.get_node_or_null("Props/DistrictDressing/" + layer)
			if holder == null:
				continue
			for batch: MultiMeshInstance3D in holder.find_children("*", "MultiMeshInstance3D", true, false):
				var box := AABB()
				for i in _spots(batch).size():
					var part: AABB = (_spots(batch)[i] as Transform3D) * batch.multimesh.mesh.get_aabb()
					box = part if i == 0 else box.merge(part)
				var surfaces := batch.multimesh.mesh.get_surface_count()
				families[String(batch.name).get_slice("_", 0)] = surfaces
				if box.get_center().distance_to(eye.position) > batch.visibility_range_end or planes.any(func(plane: Plane) -> bool: return plane.is_point_over(box.get_support(-plane.normal))):
					continue
				draws += surfaces
		most = maxi(most, draws)
		merged = families.values().reduce(func(sum: int, n: int) -> int: return sum + n, 0)
	eye.free()
	print("[C56_TILES] %s batches=%d wide=%s draws=%d merged=%d" % [_id, batches, wide, most, merged])
	expect(wide.is_empty(), "batches wider than %.0f m: %s" % [TILE_M, wide])
