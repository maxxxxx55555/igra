class_name ManholeAmbushDirector
extends Node

## Unexpected Street Manhole Ambush System (Pack 2A Extra).
## - Normal mobs NEVER jump during regular gameplay.
## - Armed manholes stay shut until the player enters TRIGGER_RADIUS_M (7.5 m).
## - Sequence: 3 hollow cast-iron knocks from below (lid rattles + steam burst) ->
##   heavy lid flips & bounces onto nearby asphalt and stays there -> manhole stays permanently OPEN
##   (player can descend into the well shaft!). If the player stays within EVADE_RADIUS_M,
##   an ambush mob leaps out and resumes standard grounded pursuit.

const TRIGGER_RADIUS_M: float = 7.5
const EVADE_RADIUS_M: float = TRIGGER_RADIUS_M + 2.2
const KNOCK_DURATION_SEC: float = 1.35
const LID_CLEAR_SEC := 0.42
const STEP_CLEAR_M := 2.4
const LID_REST := Vector3(1.55, 0.10, 0.47)
const LID_ANGLE := Vector3(0.0, 38.0, -181.0)
const SFX_KNOCK: String = "res://assets/audio/sfx/interact/sfx_manhole_knock_metal.ogg"
const SFX_BURST: String = "res://assets/audio/sfx/interact/sfx_manhole_burst_open.ogg"

var _scan_timer: float = 0.0
var _armed: Dictionary = {}  # instance_id -> {"state": int, "timer": float, "base_y": float, "key": String}
var _opened_keys: Dictionary = {}  # persistent per-run manhole keys so burst manholes stay open
var _jumping: Dictionary = {}
var _sfx_knock: AudioStream = null
var _sfx_burst: AudioStream = null


func _ready() -> void:
	name = "ManholeAmbushDirector"
	if ResourceLoader.exists(SFX_KNOCK):
		_sfx_knock = load(SFX_KNOCK) as AudioStream
	if ResourceLoader.exists(SFX_BURST):
		_sfx_burst = load(SFX_BURST) as AudioStream


func reset_run_state() -> void:
	for id: int in _jumping.keys():
		_end_jump(id)
	_opened_keys.clear()
	_armed.clear()


## Choose a service pocket beyond the outer road and sidewalk, but inside
## the district boundary. Set this at spawn, before any ground is carved.
static func place_roadside_well(well: Node3D) -> bool:
	var dressing := well.get_parent()
	var streets := dressing.get_node_or_null("../../StreetBuilder") as StreetBuilder
	if streets == null:
		return false
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(streets.district_id))
	var side := -1.0 if well.name == &"Manhole1" else 1.0
	var keepouts: Array[Rect2] = []
	for road: Rect2 in streets.road_footprints():
		keepouts.append(road.grow(streets.sidewalk_width + 1.35))
	for room: Dictionary in streets.get_parent().get_meta("district_rooms", []):
		var box: AABB = room.aabb
		keepouts.append(Rect2(Vector2(box.position.x, box.position.z), Vector2(box.size.x, box.size.z)).grow(1.6))
	var clear: Array = dressing.get("_clear")
	for spot: Vector2 in clear:
		keepouts.append(Rect2(spot - Vector2.ONE * 2.5, Vector2.ONE * 5.0))
	for relay: Vector3 in Wave2GameBridge.RELAY_OFFSETS:
		keepouts.append(Rect2(Vector2(relay.x, relay.z) - Vector2.ONE * 2.5, Vector2.ONE * 5.0))
	for fraction: float in [0.32, -0.32, 0.55, -0.55, 0.72, -0.72, 0.18, -0.18]:
		var at := Vector2(side * (half.x - 2.45), side * half.y * fraction)
		var reserved := false
		for rect: Rect2 in keepouts:
			if rect.has_point(at):
				reserved = true
				break
		if not reserved:
			well.position = Vector3(at.x, 0.0, at.y)
			clear.append(at) # Later dressing and Manhole3 must also reserve this pocket.
			well.add_to_group(&"roadside_ambush_wells")
			return true
	# If a future district has no clear pocket, leave a solid decorative lid.
	return false


func register_manhole(mh: Node3D) -> void:
	if mh == null or not is_instance_valid(mh):
		return
	var id: int = mh.get_instance_id()
	if _armed.has(id):
		return
	var forget := _forget_well.bind(id)
	if not mh.tree_exiting.is_connected(forget):
		mh.tree_exiting.connect(forget, CONNECT_ONE_SHOT)
	var key := "%s_%s_%d_%d" % [DistrictManager.current_district, mh.name, int(roundf(mh.global_position.x)), int(roundf(mh.global_position.z))]
	var plate := _find_cover_mesh(mh)
	var base_y: float = plate.position.y if plate != null else 0.05
	if _opened_keys.has(key):
		_apply_already_open(mh, plate)
		_armed[id] = {"state": 2, "timer": 0.0, "base_y": base_y, "key": key}
		return
	_armed[id] = {"state": 0, "timer": 0.0, "base_y": base_y, "key": key}


func _forget_well(id: int) -> void:
	_armed.erase(id)


func get_manhole_state(mh: Node3D) -> int:
	if mh == null or not _armed.has(mh.get_instance_id()):
		return -1
	return int((_armed[mh.get_instance_id()] as Dictionary).get("state", -1))


func _physics_process(delta: float) -> void:
	if get_tree().paused or not GameManager.is_playing():
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null or not is_instance_valid(player):
		return

	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = 1.2
		_discover_manholes()

	for id: int in _armed.keys():
		var mh := instance_from_id(id) as Node3D
		if mh == null or not is_instance_valid(mh) or not mh.is_inside_tree():
			_armed.erase(id)
			continue
		var entry: Dictionary = _armed[id]
		var state: int = int(entry.get("state", 0))
		if state == 2:
			if entry.has("launch"):
				entry.launch -= delta
				if entry.launch <= 0.0:
					entry.erase("launch")
					if _still_exposed(player, mh, entry):
						_launch_ambush_mob(mh.global_position, player.global_position)
			continue
		# Another restoration path may already have opened this registered lid.
		# Do not recreate a cover over its ladder or disable its fall sensor.
		if bool(mh.get("open_well")):
			if state == 1:
				var moving_lid := entry.get("plate") as MeshInstance3D
				if is_instance_valid(moving_lid):
					moving_lid.position = LID_REST
					moving_lid.rotation_degrees = LID_ANGLE
				_pulse_steam(mh, false)
			entry["state"] = 2
			_opened_keys[String(entry["key"])] = true
			continue
		if state == 0:
			if player.get_meta("inside_well", false) or player.get("_in_hiding") == true or LightGrid.is_lit(player.global_position, 0.3):
				continue
			if player.global_position.distance_squared_to(mh.global_position) <= TRIGGER_RADIUS_M * TRIGGER_RADIUS_M:
				entry["state"] = 1
				entry["timer"] = KNOCK_DURATION_SEC
				entry["start"] = player.global_position
				entry["actor"] = player.get_instance_id()
				entry["plate"] = _find_cover_mesh(mh)
				_play_3d(mh, _sfx_knock, -4.0)
				_pulse_steam(mh, true)
		elif state == 1:
			entry["timer"] = float(entry["timer"]) - delta
			var plate := entry.get("plate") as MeshInstance3D
			if is_instance_valid(plate):
				# Match the three transients in the 1.35 s iron clip. Only
				# the visible lid moves, never the collider under the player.
				var elapsed := KNOCK_DURATION_SEC - float(entry["timer"])
				var strike := clampi(int(elapsed / 0.40), 0, 2)
				var age := maxf(0.0, elapsed - strike * 0.40 - 0.05)
				var ring := sin(age * 44.0) * exp(-age * 10.0) * (1.0 + strike * 0.32)
				plate.position.y = float(entry["base_y"]) + absf(ring) * 0.085
				plate.rotation.z = ring * 0.14
			if float(entry["timer"]) <= 0.0:
				entry["state"] = 2
				_opened_keys[String(entry.get("key", ""))] = true
				_burst_open_manhole(mh, player)
				entry["launch"] = LID_CLEAR_SEC


func _still_exposed(player: Node3D, mh: Node3D, entry: Dictionary) -> bool:
	if player.get_instance_id() != entry.actor or player.get("_in_hiding") == true or player.get_meta("inside_well", false):
		return false
	var offset := player.global_position - mh.global_position
	if offset.length_squared() > EVADE_RADIUS_M * EVADE_RADIUS_M or LightGrid.is_lit(player.global_position, 0.3):
		return false
	# A clean sideways dodge works even from the centre of the trigger.
	var step: Vector3 = player.global_position - entry.start
	step.y = 0.0
	if step.length_squared() >= STEP_CLEAR_M * STEP_CLEAR_M:
		return false
	var ray := PhysicsRayQueryParameters3D.create(mh.global_position + Vector3.UP, player.global_position, 1)
	var hit := mh.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or hit.collider == player


func _discover_manholes() -> void:
	for node: Node in get_tree().get_nodes_in_group(&"roadside_ambush_wells"):
		var mh := node as Node3D
		if is_instance_valid(mh) and not bool(mh.get("open_well")):
			register_manhole(mh)


func _find_cover_mesh(mh: Node3D) -> MeshInstance3D:
	if mh.get_node_or_null("ShaftWalls") != null:
		var lid := mh.get_node_or_null("AmbushLid") as MeshInstance3D
		if lid == null:
			lid = MeshInstance3D.new()
			lid.name = "AmbushLid"
			var disc := CylinderMesh.new()
			disc.top_radius = 1.0
			disc.bottom_radius = 1.0
			disc.height = 0.04
			disc.radial_segments = 16
			var iron := StandardMaterial3D.new()
			iron.albedo_color = Color(0.15, 0.12, 0.09)
			iron.roughness = 0.72
			disc.material = iron
			lid.mesh = disc
			lid.position.y = 0.07
			mh.add_child(lid)
			var body := StaticBody3D.new()
			body.name = "Cover"
			var shape := CollisionShape3D.new()
			var cylinder := CylinderShape3D.new()
			cylinder.radius = 1.04
			cylinder.height = 0.10
			shape.shape = cylinder
			shape.position.y = 0.07
			body.add_child(shape)
			mh.add_child(body)
			var fall := mh.get_node_or_null("FallTrigger") as Area3D
			if fall != null:
				fall.set_deferred("monitoring", false)
		return lid
	for ch: Node in mh.get_children():
		if ch is MeshInstance3D:
			return ch as MeshInstance3D
	return null


func _pulse_steam(mh: Node3D, boosted: bool) -> void:
	var steam := mh.get_node_or_null("Steam") as GPUParticles3D
	if steam != null:
		steam.speed_scale = 2.4 if boosted else 1.0


func _apply_already_open(mh: Node3D, plate: MeshInstance3D) -> void:
	var cover := mh.get_node_or_null("Cover") as StaticBody3D
	if cover != null:
		cover.collision_layer = 0
		cover.collision_mask = 0
	if plate != null:
		plate.position = LID_REST
		plate.rotation_degrees = LID_ANGLE
	var fall := mh.get_node_or_null("FallTrigger") as Area3D
	if fall != null:
		fall.set_deferred("monitoring", true)
	if mh.has_method("open_well_permanently"):
		mh.call("open_well_permanently")
	elif "open_well" in mh:
		mh.set("open_well", true)


func _burst_open_manhole(mh: Node3D, _player: Node3D) -> void:
	_play_3d(mh, _sfx_burst, -2.5)
	_pulse_steam(mh, false)
	var cover := mh.get_node_or_null("Cover") as StaticBody3D
	if cover != null:
		cover.collision_layer = 0
		cover.collision_mask = 0
	var plate := _find_cover_mesh(mh)
	if plate != null:
		var tw := plate.create_tween()
		tw.tween_property(plate, "position", Vector3(0.85, 0.86, 0.22), 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(plate, "rotation_degrees", Vector3(11.0, 26.0, -88.0), 0.20)
		tw.tween_property(plate, "position", Vector3(1.48, 0.13, 0.43), 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(plate, "rotation_degrees", Vector3(1.0, 35.0, -172.0), 0.22)
		tw.tween_property(plate, "position", LID_REST + Vector3.UP * 0.12, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(plate, "rotation_degrees", Vector3(0.0, 37.0, -193.0), 0.09)
		tw.tween_property(plate, "position", LID_REST, 0.13).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(plate, "rotation_degrees", LID_ANGLE, 0.13)
	var fall := mh.get_node_or_null("FallTrigger") as Area3D
	if fall != null:
		fall.set_deferred("monitoring", true)
	if mh.has_method("open_well_permanently"):
		mh.call("open_well_permanently")
	elif "open_well" in mh:
		mh.set("open_well", true)


func _launch_ambush_mob(origin: Vector3, player_pos: Vector3) -> void:
	var dir := player_pos - origin
	dir.y = 0.0
	dir = Vector3.FORWARD if dir.length_squared() < 0.01 else dir.normalized()
	var landing := origin + dir * 2.15
	landing.y = origin.y + 0.08
	var mob: Node3D = null
	var best_d2: float = 99999.0
	for m: Node in get_tree().get_nodes_in_group("monsters"):
		if not is_instance_valid(m) or m.is_queued_for_deletion() or _jumping.has(m.get_instance_id()):
			continue
		if m is BaseMonster:
			if m.ai_state not in BaseMonster.SEARCH_STATES or m.is_in_group(&"boss") or m.ambush_airborne or m._notice_left > 0.0 or is_instance_valid(m._flush_spot):
				continue
			var camera := get_viewport().get_camera_3d()
			if camera != null and camera.is_position_in_frustum(m.global_position) and m.is_perceptible():
				continue
		if m is Node3D and (m as Node3D).is_visible_in_tree():
			var d2: float = (m as Node3D).global_position.distance_squared_to(origin)
			if d2 > 49.0 and d2 < best_d2:
				best_d2 = d2
				mob = m as Node3D
	if mob == null:
		return
	if mob is BaseMonster:
		landing = _clear_landing(mob, origin, dir, player_pos)
		if not landing.is_finite():
			return
		mob.ambush_airborne = true
		mob.velocity = Vector3.ZERO
		mob._telegraph.cancel_flash()
		mob.attack_timer = maxf(mob.attack_timer, 0.85)
	var instance := mob.get_instance_id()
	var tw := create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_jumping[instance] = {"was_active": mob.is_physics_processing(), "from": mob.global_position, "tween": tw, "goal": player_pos}
	mob.tree_exiting.connect(_end_jump.bind(instance), CONNECT_ONE_SHOT)
	mob.set_physics_process(false)
	mob.global_position = origin + Vector3(0.0, -1.65, 0.0)
	var mid := origin.lerp(landing, 0.5) + Vector3(0.0, 1.48, 0.0)
	tw.tween_property(mob, "global_position", mid, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(mob, "global_position", landing, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(_end_jump.bind(instance, true))


func _clear_landing(mob: BaseMonster, origin: Vector3, dir: Vector3, player_pos: Vector3) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(origin + Vector3.UP, origin, 1, [mob.get_rid()])
	for angle: float in [0.0, 1.25, -1.25, PI]:
		var at := origin + dir.rotated(Vector3.UP, angle) * 2.15 + Vector3.UP
		if at.distance_squared_to(player_pos) < 2.4 * 2.4 or LightGrid.is_lit(at, 0.3):
			continue
		ray.to = at
		var space := mob.get_world_3d().direct_space_state
		if not space.intersect_ray(ray).is_empty():
			continue
		var floor_ray := PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * 1.55, 1, [mob.get_rid()])
		if space.intersect_ray(floor_ray).is_empty():
			continue
		var landing := mob._teleport_landing(at)
		if landing.is_finite():
			return landing
	return Vector3.INF


func _end_jump(instance: int, landed: bool = false) -> void:
	if not _jumping.has(instance):
		return
	var jump: Dictionary = _jumping[instance]
	_jumping.erase(instance)
	var tween: Tween = jump.tween
	if tween.is_valid():
		tween.kill()
	var mob := instance_from_id(instance) as Node3D
	if is_instance_valid(mob):
		if mob is BaseMonster:
			mob.ambush_airborne = false
			if landed and mob.ai_state in BaseMonster.SEARCH_STATES and mob.is_inside_tree():
				mob._enter_investigate_at(jump.goal)
		if not landed and mob.is_inside_tree() and not mob.is_queued_for_deletion():
			mob.global_position = jump.from
		mob.set_physics_process(bool(jump.was_active))
		var cleanup := _end_jump.bind(instance)
		if mob.tree_exiting.is_connected(cleanup):
			mob.tree_exiting.disconnect(cleanup)


func _play_3d(well: Node3D, stream: AudioStream, db: float) -> void:
	if stream == null or not AudioManager.has_voice_room() or not is_instance_valid(well) or not well.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = db
	p.max_distance = 28.0
	p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	well.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

func _exit_tree() -> void:
	for id: int in _jumping.keys():
		_end_jump(id)
	_sfx_knock = null
	_sfx_burst = null
	_armed.clear()
	_opened_keys.clear()
