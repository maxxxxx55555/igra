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
	var key := "%s_%s_%d_%d" % [DistrictManager.current_district, mh.name, int(roundf(mh.global_position.x)), int(roundf(mh.global_position.z))]
	var plate := _find_cover_mesh(mh)
	var base_y: float = plate.position.y if plate != null else 0.05
	if _opened_keys.has(key):
		_apply_already_open(mh, plate)
		_armed[id] = {"state": 2, "timer": 0.0, "base_y": base_y, "key": key}
		return
	_armed[id] = {"state": 0, "timer": 0.0, "base_y": base_y, "key": key}


func get_manhole_state(mh: Node3D) -> int:
	if mh == null or not _armed.has(mh.get_instance_id()):
		return -1
	return int((_armed[mh.get_instance_id()] as Dictionary).get("state", -1))


func _physics_process(delta: float) -> void:
	if get_tree().paused:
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
			continue
		# Another restoration path may already have opened this registered lid.
		# Do not recreate a cover over its ladder or disable its fall sensor.
		if bool(mh.get("open_well")):
			entry["state"] = 2
			_opened_keys[String(entry["key"])] = true
			continue
		if state == 0:
			if player.global_position.distance_squared_to(mh.global_position) <= TRIGGER_RADIUS_M * TRIGGER_RADIUS_M:
				entry["state"] = 1
				entry["timer"] = KNOCK_DURATION_SEC
				_play_3d(mh.global_position, _sfx_knock, -4.0)
				_pulse_steam(mh, true)
		elif state == 1:
			entry["timer"] = float(entry["timer"]) - delta
			var cover := mh.get_node_or_null("Cover") as Node3D
			var plate := _find_cover_mesh(mh)
			var rattle: float = absf(sin(float(entry["timer"]) * 24.0)) * 0.04
			if plate != null:
				plate.position.y = float(entry["base_y"]) + rattle
			if cover != null:
				cover.rotation.z = sin(float(entry["timer"]) * 30.0) * 0.065
			if float(entry["timer"]) <= 0.0:
				entry["state"] = 2
				_opened_keys[String(entry.get("key", ""))] = true
				_burst_open_manhole(mh, player)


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
		plate.position = Vector3(1.22, 0.04, 0.44)
		plate.rotation_degrees = Vector3(12.0, 38.0, -86.0)
	var fall := mh.get_node_or_null("FallTrigger") as Area3D
	if fall != null:
		fall.set_deferred("monitoring", true)
	if mh.has_method("open_well_permanently"):
		mh.call("open_well_permanently")
	elif "open_well" in mh:
		mh.set("open_well", true)


func _burst_open_manhole(mh: Node3D, player: Node3D) -> void:
	_play_3d(mh.global_position, _sfx_burst, -2.5)
	_pulse_steam(mh, false)
	var cover := mh.get_node_or_null("Cover") as StaticBody3D
	if cover != null:
		cover.collision_layer = 0
		cover.collision_mask = 0
	var plate := _find_cover_mesh(mh)
	if plate != null:
		var tw := plate.create_tween()
		tw.set_parallel(true)
		tw.tween_property(plate, "position", Vector3(0.75, 0.62, 0.28), 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(plate, "rotation_degrees", Vector3(24.0, 26.0, -52.0), 0.18)
		tw.chain().set_parallel(true)
		tw.tween_property(plate, "position", Vector3(1.22, 0.04, 0.44), 0.22).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.tween_property(plate, "rotation_degrees", Vector3(12.0, 38.0, -86.0), 0.22)
	var fall := mh.get_node_or_null("FallTrigger") as Area3D
	if fall != null:
		fall.set_deferred("monitoring", true)
	if mh.has_method("open_well_permanently"):
		mh.call("open_well_permanently")
	elif "open_well" in mh:
		mh.set("open_well", true)
	if player.global_position.distance_squared_to(mh.global_position) <= EVADE_RADIUS_M * EVADE_RADIUS_M:
		_launch_ambush_mob(mh.global_position, player.global_position)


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
		if m is Node3D and (m as Node3D).visible:
			var d2: float = (m as Node3D).global_position.distance_squared_to(origin)
			if d2 > 49.0 and d2 < best_d2:
				best_d2 = d2
				mob = m as Node3D
	if mob == null:
		return
	var instance := mob.get_instance_id()
	var tw := mob.create_tween()
	_jumping[instance] = { "was_active": mob.is_physics_processing(), "tween": tw }
	mob.tree_exiting.connect(_end_jump.bind(instance), CONNECT_ONE_SHOT)
	mob.set_physics_process(false)
	mob.global_position = origin + Vector3(0.0, -1.65, 0.0)
	var mid := origin.lerp(landing, 0.5) + Vector3(0.0, 1.48, 0.0)
	tw.tween_property(mob, "global_position", mid, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(mob, "global_position", landing, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(_end_jump.bind(instance))


func _end_jump(instance: int) -> void:
	if not _jumping.has(instance):
		return
	var jump: Dictionary = _jumping[instance]
	_jumping.erase(instance)
	var tween: Tween = jump.tween
	if tween.is_valid():
		tween.kill()
	var mob := instance_from_id(instance) as Node3D
	if is_instance_valid(mob):
		mob.set_physics_process(bool(jump.was_active))
		var cleanup := _end_jump.bind(instance)
		if mob.tree_exiting.is_connected(cleanup):
			mob.tree_exiting.disconnect(cleanup)


func _play_3d(pos: Vector3, stream: AudioStream, db: float) -> void:
	if stream == null or get_tree().current_scene == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = db
	p.max_distance = 28.0
	p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()

func _exit_tree() -> void:
	for id: int in _jumping.keys():
		_end_jump(id)
	for child: Node in get_children():
		if child is AudioStreamPlayer3D:
			(child as AudioStreamPlayer3D).stop()
			(child as AudioStreamPlayer3D).stream = null
	_sfx_knock = null
	_sfx_burst = null
	_armed.clear()
	_opened_keys.clear()
