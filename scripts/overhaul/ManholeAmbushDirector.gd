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
# The iron recording peaks at 0.06, 0.46 and 0.86 s. Hold the lid
# through its tail and leave a short breath of silence before the burst.
const KNOCK_DURATION_SEC: float = 1.60
const LID_CLEAR_SEC := 0.42
const STEP_CLEAR_M := 2.4
const LID_REST := Vector3(1.55, 0.10, 0.47)
const LID_ANGLE := Vector3(0.0, 38.0, -181.0)
const SFX_KNOCK: String = "res://assets/audio/sfx/interact/sfx_manhole_knock_metal.ogg"
const SFX_BURST: String = "res://assets/audio/sfx/interact/sfx_manhole_burst_open.ogg"

# Include the third recorded strike (0.86 s), even on catch-up frames.
const WARNING_MIN_MS := 950
const _AMBUSH_RECRUIT_M := 36.0
const _AMBUSH_LANDING_COOLDOWN := 0.95
const NEAR_RECHECK := 0.20
var _near: Dictionary[int, bool] = {}
var _wake: Timer
var _range: SphereShape3D
var _active := 0
var _monsters: Array[BaseMonster] = []
var _district := &""
var _armed: Dictionary = {}  # instance_id -> {"state": int, "timer": float, "base_y": float, "key": String}
var _opened_keys: Dictionary = {}  # persistent per-run manhole keys so burst manholes stay open
var _jumping: Dictionary = {}
var _still := false
var _sfx_knock: AudioStream = null
## The first lid has knocked in this run: the HUD says once what that means.
var has_knocked := false
var _sfx_burst: AudioStream = null


func _ready() -> void:
	name = "ManholeAmbushDirector"
	add_to_group(&"manhole_ambush_directors")
	set_physics_process(false)
	_range = SphereShape3D.new()
	_range.radius = TRIGGER_RADIUS_M + 0.5
	_wake = Timer.new()
	_wake.wait_time = NEAR_RECHECK
	_wake.process_callback = Timer.TIMER_PROCESS_PHYSICS
	add_child(_wake)
	_wake.timeout.connect(_check_near)
	EventBus.game_state_changed.connect(_on_state_changed)
	EventBus.district_entered.connect(_on_district_entered)
	EventBus.enemy_spawned.connect(_remember_monster)
	for mob in get_tree().get_nodes_in_group(&"monsters"):
		_remember_monster(mob)
	_discover_manholes()
	_on_setting("reduce_flash", false)
	EventBus.settings_changed.connect(_on_setting)
	EventBus.player_died.connect(_cancel_attacks)
	if ResourceLoader.exists(SFX_KNOCK):
		_sfx_knock = load(SFX_KNOCK) as AudioStream
	if ResourceLoader.exists(SFX_BURST):
		_sfx_burst = load(SFX_BURST) as AudioStream


func _on_setting(key: String, _value: Variant) -> void:
	if key != "reduce_ui_motion" and key != "reduce_flash":
		return
	_still = bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_flash", false))
	if _still:
		for id: int in _armed:
			_settle_lid(id, _armed[id])


func _remember_monster(mob: Node3D) -> void:
	if mob is BaseMonster and not _monsters.has(mob):
		_monsters.append(mob)
		mob.tree_exiting.connect(_forget_monster.bind(mob), CONNECT_ONE_SHOT)


func _forget_monster(mob: BaseMonster) -> void:
	_monsters.erase(mob)


func _warning_active() -> bool:
	if get_tree().has_group(HorrorTension.WARNING_VOICES):
		return true
	for mob in _monsters:
		if is_instance_valid(mob) and mob.is_inside_tree() and mob.is_visible_in_tree() and not mob.is_queued_for_deletion() and mob.has_attack_warning():
			return true
	return false


func _on_state_changed(_state: int) -> void:
	if not GameManager.is_playing():
		_cancel_attacks()
		if GameManager.is_menu():
			_opened_keys.clear()
	_refresh_wake()


func _on_district_entered(id: StringName) -> void:
	if id != _district:
		_district = id
		_cancel_attacks()
		_refresh_wake()


func _cancel_attacks() -> void:
	_active = 0
	set_physics_process(false)
	if is_instance_valid(_wake):
		_wake.stop()
	for id: int in _jumping.keys():
		_end_jump(id)
	for id: int in _armed:
		var entry: Dictionary = _armed[id]
		_settle_lid(id, entry)
		_stop_voice(entry)
		entry.erase("launch")
		if entry.state == 1:
			entry.state = 0
			entry.timer = 0.0


func reset_run_state() -> void:
	has_knocked = false
	_cancel_attacks()
	for id: int in _armed.keys():
		_forget_well(id)
	_opened_keys.clear()
	_near.clear()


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
	if _opened_keys.has(key) or bool(mh.get("open_well")):
		_apply_already_open(mh, plate)
		_armed[id] = {"state": 2, "timer": 0.0, "base_y": base_y, "key": key}
		return
	# An Area never participates in solid collisions or navigation. Its native
	# overlap events replace a full-tree discovery and per-well scan every tick.
	var sensor := Area3D.new()
	sensor.collision_layer = 0
	sensor.collision_mask = 1
	sensor.monitorable = false
	var shape := CollisionShape3D.new()
	shape.shape = _range
	sensor.add_child(shape)
	var arrival := preload("res://scripts/world/world_runtime.gd").PLAYER_SPAWN_POS
	var district := mh.get_parent_node_3d()
	while district != null and not district.has_node(^"StreetBuilder"):
		district = district.get_parent_node_3d()
	if district != null:
		var marker := district.get_node_or_null(^"PlayerSpawn") as Node3D
		arrival = marker.global_position if marker != null else district.to_global(arrival)
	_armed[id] = {"state": 0, "timer": 0.0, "base_y": base_y, "key": key,
		"sensor": sensor, "spawn": arrival, "site": mh.global_position, "home": StringName(DistrictManager.current_district)}
	sensor.body_entered.connect(_on_near.bind(id))
	sensor.body_exited.connect(_on_far.bind(id))
	mh.add_child(sensor)


func _on_near(body: Node3D, id: int) -> void:
	if body == GameManager.player and _armed.has(id) and _armed[id].state == 0:
		_near[id] = true
		_refresh_wake()


func _on_far(body: Node3D, id: int) -> void:
	if body == GameManager.player:
		_near.erase(id)
		_refresh_wake()


func _refresh_wake() -> void:
	if not is_instance_valid(_wake):
		return
	if _active != 0 or _near.is_empty() or not GameManager.is_playing():
		_wake.stop()
	elif _wake.is_stopped():
		_wake.start()


func _safe(actor: Node3D, entry: Dictionary) -> bool:
	var spawn: Vector3 = entry.spawn
	var site: Vector3 = entry.site
	var at := actor.global_position
	return _spawn_buffer(at, spawn) or _spawn_buffer(site, spawn) or actor.get_meta(&"inside_well", false) \
		or actor.get("_in_hiding") == true or LightGrid.is_lit(at, 0.3) or LightGrid.is_lit(site, 0.3)


func _spawn_buffer(at: Vector3, spawn: Vector3) -> bool:
	var limit := Wave2DistrictFlow.MIN_MOB_SPAWN_DIST_M
	return Vector2(at.x - spawn.x, at.z - spawn.z).length_squared() < limit * limit


func _check_near() -> void:
	var actor := GameManager.player as Node3D
	if _active != 0 or not GameManager.is_playing() or not is_instance_valid(actor) or not actor.is_inside_tree() or actor.is_queued_for_deletion():
		return
	for id: int in _near.keys():
		if not _armed.has(id):
			_near.erase(id)
			continue
		var entry: Dictionary = _armed[id]
		var well := instance_from_id(id) as Node3D
		if entry.state != 0 or not is_instance_valid(well) or well.is_queued_for_deletion():
			continue
		if bool(well.get("open_well")):
			entry.state = 2
			_opened_keys[entry.key] = true
			_near.erase(id)
			_refresh_wake()
			return
		if entry.home != StringName(DistrictManager.current_district) or _safe(actor, entry):
			continue
		var idx := DistrictSceneFactory.DISTRICTS.find(StringName(entry.home))
		var dark_yard := idx >= 2 and PowerGrid.get_stage(entry.home) < DistrictData.Stage.STREETS
		var trigger := TRIGGER_RADIUS_M
		if dark_yard and actor.get("flashlight_enabled") == false and actor.has_method(&"is_sneaking") and actor.call(&"is_sneaking"):
			trigger = 5.0
		if actor.global_position.distance_squared_to(well.global_position) > trigger * trigger or _warning_active():
			continue
		if not _play_3d(well, _sfx_knock, -4.0, entry):
			continue
		get_tree().call_group(&"horror_director", &"dead_air")
		has_knocked = true
		entry.evaded = false
		entry.state = 1
		# Shorten only the silence after the three metal knocks.
		entry.windup = lerpf(1.48, 1.16, float(idx - 2) / 8.0) if dark_yard else KNOCK_DURATION_SEC
		entry.timer = entry.windup
		entry.warn_ms = Time.get_ticks_msec()
		entry.start = actor.global_position
		entry.actor = actor.get_instance_id()
		entry.plate = _find_cover_mesh(well)
		_pulse_steam(well, not _still)
		_active = id
		_wake.stop()
		set_physics_process(true)
		return



func _settle_lid(id: int, entry: Dictionary) -> void:
	var tw := entry.get("lid_tween") as Tween
	if is_instance_valid(tw):
		tw.kill()
	entry.erase("lid_tween")
	if is_instance_valid(entry.get("plate")):
		var plate := entry.plate as MeshInstance3D
		plate.position = LID_REST if entry.state == 2 else Vector3.UP * float(entry.base_y)
		plate.rotation_degrees = LID_ANGLE if entry.state == 2 else Vector3.ZERO
	var mh := instance_from_id(id) as Node3D
	if is_instance_valid(mh):
		_pulse_steam(mh, false)


func _stop_voice(entry: Dictionary) -> void:
	if is_instance_valid(entry.get("voice")):
		var voice := entry.voice as AudioStreamPlayer3D
		voice.stop()
		voice.queue_free()
	entry.erase("voice")


func _forget_well(id: int) -> void:
	if not _armed.has(id):
		return
	var entry: Dictionary = _armed[id]
	_settle_lid(id, entry)
	_stop_voice(entry)
	if is_instance_valid(entry.get("sensor")):
		entry.sensor.queue_free()
	_near.erase(id)
	_armed.erase(id)
	if _active == id:
		_active = 0
		set_physics_process(false)
	_refresh_wake()
	for instance: int in _jumping.keys():
		if _jumping[instance].source == id:
			_end_jump(instance)
	var mh := instance_from_id(id) as Node3D
	var listener := _forget_well.bind(id)
	if is_instance_valid(mh) and mh.tree_exiting.is_connected(listener):
		mh.tree_exiting.disconnect(listener)


func get_manhole_state(mh: Node3D) -> int:
	if mh == null or not _armed.has(mh.get_instance_id()):
		return -1
	return int((_armed[mh.get_instance_id()] as Dictionary).get("state", -1))


func _physics_process(delta: float) -> void:
	if _active == 0 or not _armed.has(_active):
		set_physics_process(false)
		return
	var entry: Dictionary = _armed[_active]
	var mh := instance_from_id(_active) as Node3D
	var player := GameManager.player as Node3D
	if not GameManager.is_playing() or not is_instance_valid(mh) or mh.is_queued_for_deletion() \
			or not is_instance_valid(player) or player.is_queued_for_deletion() or player.get_instance_id() != entry.actor \
			or _safe(player, entry) or _warning_active():
		_cancel_attacks()
		_refresh_wake()
		return
	var step: Vector3 = player.global_position - entry.start
	if Vector2(step.x, step.z).length_squared() >= STEP_CLEAR_M * STEP_CLEAR_M:
		entry.evaded = true
	if entry.state == 2:
		entry.launch -= delta
		if entry.launch <= 0.0:
			var source := _active
			entry.erase("launch")
			_active = 0
			set_physics_process(false)
			_refresh_wake()
			if _still_exposed(player, mh, entry):
				_launch_ambush_mob(mh.global_position, player.global_position, source)
		return
	if bool(mh.get("open_well")):
		entry.state = 2
		_opened_keys[entry.key] = true
		_near.erase(_active)
		_cancel_attacks()
		_refresh_wake()
		return
	entry.timer = maxf(0.0, float(entry.timer) - delta)
	if not _still and is_instance_valid(entry.get("plate")):
		var plate := entry.plate as MeshInstance3D
		var elapsed := float(entry.windup) - float(entry.timer)
		var strike := clampi(int(elapsed / 0.40), 0, 2)
		var age := elapsed - strike * 0.40
		var lift := smoothstep(0.0, 0.06, age) * (1.0 - smoothstep(0.06, 0.30, age))
		plate.position.y = float(entry.base_y) + lift * (0.044 + 0.024 * strike)
		plate.rotation.z = lift * (-0.10 if strike == 1 else 0.12)
	# Fixed-physics catch-up after a stall cannot compress the warning.
	if entry.timer <= 0.0 and Time.get_ticks_msec() - int(entry.warn_ms) >= WARNING_MIN_MS:
		entry.state = 2
		_opened_keys[entry.key] = true
		_near.erase(_active)
		_burst_open_manhole(mh, entry)
		entry.launch = LID_CLEAR_SEC


func _still_exposed(player: Node3D, mh: Node3D, entry: Dictionary) -> bool:
	if entry.evaded or player.get_instance_id() != entry.actor or player.get("_in_hiding") == true or player.get_meta("inside_well", false):
		return false
	var offset := player.global_position - mh.global_position
	if offset.length_squared() > EVADE_RADIUS_M * EVADE_RADIUS_M or LightGrid.is_lit(player.global_position, 0.3):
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
		# An already carved shaft has a ladder, never reconstruct a cap.
		return null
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


func _burst_open_manhole(mh: Node3D, entry: Dictionary) -> void:
	_stop_voice(entry)
	_play_3d(mh, _sfx_burst, -2.5, entry)
	_pulse_steam(mh, false)
	var plate := _find_cover_mesh(mh)
	_apply_already_open(mh, plate)
	if not _still and is_instance_valid(plate):
		plate.position = Vector3.UP * float(entry.base_y)
		plate.rotation = Vector3.ZERO
		var tw := plate.create_tween()
		entry["lid_tween"] = tw
		tw.tween_property(plate, "position", Vector3(0.85, 0.86, 0.22), 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(plate, "rotation_degrees", Vector3(11.0, 26.0, -88.0), 0.20)
		tw.tween_property(plate, "position", Vector3(1.48, 0.13, 0.43), 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(plate, "rotation_degrees", Vector3(1.0, 35.0, -172.0), 0.22)
		tw.tween_property(plate, "position", LID_REST + Vector3.UP * 0.12, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(plate, "rotation_degrees", Vector3(0.0, 37.0, -193.0), 0.09)
		tw.tween_property(plate, "position", LID_REST, 0.13).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(plate, "rotation_degrees", LID_ANGLE, 0.13)


func _launch_ambush_mob(origin: Vector3, player_pos: Vector3, source: int = 0) -> void:
	if not is_inside_tree() or not origin.is_finite() or not player_pos.is_finite():
		return
	var dir := (player_pos - origin).slide(Vector3.UP)
	dir = Vector3.FORWARD if dir.length_squared() < 0.01 else dir.normalized()
	var mob: Node3D
	var landing := Vector3.INF
	var best_score := INF
	var world := get_viewport().find_world_3d()
	if world == null:
		return
	for node: Node in get_tree().get_nodes_in_group(&"monsters"):
		var candidate := node as Node3D
		if not is_instance_valid(candidate) or not candidate.is_inside_tree() or candidate.is_queued_for_deletion() or not candidate.is_visible_in_tree():
			continue
		if candidate.get_world_3d() != world or _jumping.has(candidate.get_instance_id()):
			continue
		var d2 := candidate.global_position.distance_squared_to(origin)
		if d2 <= 49.0 or d2 > _AMBUSH_RECRUIT_M * _AMBUSH_RECRUIT_M:
			continue
		var score := d2
		var proposed := Vector3.INF
		if candidate is BaseMonster:
			if candidate.ai_state not in BaseMonster.SEARCH_STATES or candidate.ambush_airborne or candidate.has_attack_warning() or is_instance_valid(candidate._flush_spot):
				continue
			# Keep a nearby viable ambush in late rosters; heavies stay above ground.
			if candidate.is_in_group(&"boss") or candidate.monster_id in [&"brute", &"destroyer", &"tvar"] or candidate.is_perceptible():
				continue
			score *= 0.62 if candidate.monster_id == &"crawler" else 1.0
			if score >= best_score:
				continue
			proposed = _clear_landing(candidate, origin, dir, player_pos)
		else:
			# Motion-only actors can use a clear authored arc. Physical bodies
			# need the monster capsule's checked landing above.
			if candidate is CollisionObject3D or candidate.is_in_group(&"boss") or score >= best_score:
				continue
			proposed = origin + dir * 2.15 + Vector3.UP * 0.08
			var ray := PhysicsRayQueryParameters3D.create(origin + Vector3.UP, proposed + Vector3.UP, 1)
			if not world.direct_space_state.intersect_ray(ray).is_empty():
				continue
		if not proposed.is_finite() or score >= best_score:
			continue
		landing = proposed
		best_score = score
		mob = candidate
	if not is_instance_valid(mob):
		return
	if mob is BaseMonster:
		mob.ambush_airborne = true
		mob.velocity = Vector3.ZERO
		if is_instance_valid(mob._telegraph):
			mob._telegraph.cancel_flash()
		mob.attack_timer = maxf(mob.attack_timer, _AMBUSH_LANDING_COOLDOWN)
	var instance := mob.get_instance_id()
	var tw := create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_jumping[instance] = {"source": source, "was_active": mob.is_physics_processing(), "from": mob.global_position, "tween": tw, "goal": player_pos}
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
	if is_instance_valid(tween) and tween.is_valid():
		tween.kill()
	var mob := instance_from_id(instance) as Node3D
	if is_instance_valid(mob):
		if mob is BaseMonster:
			mob.ambush_airborne = false
			if landed and mob.ai_state in BaseMonster.SEARCH_STATES and mob.is_inside_tree() and not mob.is_queued_for_deletion():
				mob.attack_timer = maxf(mob.attack_timer, _AMBUSH_LANDING_COOLDOWN)
				mob._enter_investigate_at(jump.goal)
		if not landed and mob.is_inside_tree() and not mob.is_queued_for_deletion():
			mob.global_position = jump.from
		mob.set_physics_process(bool(jump.was_active))
		var cleanup := _end_jump.bind(instance)
		if mob.tree_exiting.is_connected(cleanup):
			mob.tree_exiting.disconnect(cleanup)


func _play_3d(well: Node3D, stream: AudioStream, db: float, entry: Dictionary) -> bool:
	if stream == null or not AudioManager.has_voice_room() or not is_instance_valid(well) or not well.is_inside_tree():
		return false
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = db
	p.max_distance = 28.0
	p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	well.add_child(p)
	p.finished.connect(p.queue_free)
	entry["voice"] = p
	p.play()
	if not p.playing:
		_stop_voice(entry)
		return false
	return true


func _exit_tree() -> void:
	if EventBus.game_state_changed.is_connected(_on_state_changed):
		EventBus.game_state_changed.disconnect(_on_state_changed)
	if EventBus.district_entered.is_connected(_on_district_entered):
		EventBus.district_entered.disconnect(_on_district_entered)
	if EventBus.enemy_spawned.is_connected(_remember_monster):
		EventBus.enemy_spawned.disconnect(_remember_monster)
	for mob in _monsters:
		var callback := _forget_monster.bind(mob)
		if mob.tree_exiting.is_connected(callback):
			mob.tree_exiting.disconnect(callback)
	_monsters.clear()
	if EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.disconnect(_on_setting)
	if EventBus.player_died.is_connected(_cancel_attacks):
		EventBus.player_died.disconnect(_cancel_attacks)
	reset_run_state()
	if is_instance_valid(_wake):
		_wake.queue_free()
	_wake = null
	_sfx_knock = null
	_sfx_burst = null
	request_ready()
