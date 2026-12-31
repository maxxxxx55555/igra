class_name ForestOpening
extends Node
## The first minutes of a first run, at the forest edge (`suburbs`). A string of warm
## bulbs leads from the clearing to the first payphone; the mains shiver along it,
## a figure is gone between the trunks, and the phone rings. Nothing here holds the
## player: every beat also passes by itself, and the relays, the first stalker and
## the first lamp are the game's own.
##
## Art contract: a node in group `keeper_booth` near the arrival point is announced
## as the lit booth. Its bulb may join EMAnomalyDirector.EMITTERS.

enum Beat { OFF, WAIT, WAKE, TRAIL, RIPPLE, RING }

const HOME := &"suburbs"
const POLE_M := 3.2
const STEP_M := 6.5
const BULB_M := 0.72
const SIDE_M := 1.5
const FRESH_RUN_M := 3.0
const WAKE_SEC := 30.0
const TRAIL_SEC := 60.0
const PHONE_M := 18.0
const BULB_ENERGY := 1.1

const _BOARDS := preload("res://scripts/world/destructible_prop.gd")
const _GLASS := preload("res://assets/shaders/garland_bulb.gdshader")

var beat := Beat.OFF

var _phone: WiredPayphone
var _clock := 0.0
var _start := Vector3.ZERO
## One glass for the whole string. The street frees the bulbs; this forgets them with it.
var _glass: ShaderMaterial


func _ready() -> void:
	set_process(false)
	EventBus.district_stage_changed.connect(_on_stage)
	EventBus.game_started.connect(_arm)
	EventBus.player_died.connect(_stop)
	if GameManager.is_playing():
		_arm() # A run counts as started before this scene has loaded.


func _arm() -> void:
	beat = Beat.WAIT
	_clock = 0.0
	set_process(true)


## The string hangs on the mains: in a blackout it is glass and wire.
func _on_stage(id: StringName, stage: int) -> void:
	if id == HOME and _glass != null:
		_glass.set_shader_parameter(&"energy", BULB_ENERGY if stage > DistrictData.Stage.DARK else 0.0)


func _stop() -> void:
	beat = Beat.OFF
	set_process(false)


## Only a fresh first run on a real launch. Test scenes and probes start the same way, so they are told apart by their command line.
static func wanted() -> bool:
	if QaLaunchGuard.qa_launch or DisplayServer.get_name() == "headless":
		return false
	for arg in OS.get_cmdline_args():
		if arg in ["--script", "-s"] or arg.contains("tests/") or arg.contains("tools/"):
			return false
	return is_first_night()


static func is_first_night() -> bool:
	return NewGamePlus.get_current_ng_plus() == 0 and DistrictManager.current_district == String(HOME) \
		and PowerGrid.get_stage(HOME) == DistrictData.Stage.DARK and Wave2Flow.parts_collected() == 0 \
		and ProgressTracker.distance < FRESH_RUN_M


func _process(delta: float) -> void:
	var actor := GameManager.player as Node3D
	if not GameManager.is_playing() or not is_instance_valid(actor) or not actor.is_inside_tree() or UIManager.is_boot_curtain_active():
		return
	# Nobody can walk or look while the story and the tour are read: the beats wait with the player.
	if get_tree().has_group(&"onboarding_open") or get_tree().has_group(&"onboarding_tour"):
		return
	_clock += delta
	if beat == Beat.WAIT:
		# The street is dressed a few frames after the run starts.
		var found := _home_phone()
		if found != null and actor.get("gameplay_active") == true:
			if wanted():
				begin(actor, found)
			else:
				_stop()
		elif _clock > 20.0:
			_stop()
		return
	# Lifting the receiver early ends the opening: nothing may ring after that.
	if not is_instance_valid(_phone) or not _phone.is_inside_tree() or _phone.state == WiredPayphone.State.LINE:
		_stop()
		return
	match beat:
		Beat.WAKE:
			if _clock > WAKE_SEC or actor.global_position.distance_to(_start) > 6.0:
				_next(Beat.TRAIL, "D1_FOREST_GARLAND")
		Beat.TRAIL:
			if _clock > TRAIL_SEC or actor.global_position.distance_to(_phone.global_position) < PHONE_M:
				_next(Beat.RIPPLE, "D1_FOREST_EM_RIPPLE")
				EMAnomalyDirector.surge(_phone.global_position)
				get_tree().call_group(&"horror_director", &"glimpse")
		Beat.RIPPLE:
			if _clock > EMAnomalyDirector.SURGE_SEC:
				_next(Beat.RING, "D1_FOREST_PAYPHONE")
				_phone.ring()
		Beat.RING:
			if _phone.state != WiredPayphone.State.RINGING:
				_stop()


func begin(actor: Node3D, phone: WiredPayphone) -> void:
	_phone = phone
	_start = actor.global_position
	set_process(true)
	var booth := get_tree().has_group(&"keeper_booth")
	_next(Beat.WAKE, "D1_FOREST_KEEPER_BOOTH" if booth else "D1_FOREST_BIRCH")
	_hang_garland(phone.get_parent_node_3d(), _start, phone.global_position)
	var spot := _floor_at(phone.global_position + phone.global_basis.x * 2.4)
	if spot.is_finite() and _clear(phone.global_position + Vector3(0.0, 2.6, 0.0), spot + Vector3.UP * 0.4):
		_BOARDS.spawn(phone.get_parent_node_3d(), _BOARDS.Kind.BARRICADE_BOARD, phone.get_parent_node_3d().to_local(spot), phone.rotation.y)


func _next(step: Beat, line: String) -> void:
	beat = step
	_clock = 0.0
	EventBus.toast_requested.emit(LocalizationManager.t(line), "caption")


func _home_phone() -> WiredPayphone:
	for phone: WiredPayphone in get_tree().get_nodes_in_group(&"payphones"):
		if phone.home_district == HOME and not phone.is_queued_for_deletion():
			return phone
	return null


func _floor_at(spot: Vector3) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 4.0, spot + Vector3.DOWN * 2.0, 1)
	var hit := get_viewport().get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.position if not hit.is_empty() and absf(hit.position.y - spot.y) < 0.8 else Vector3.INF


func _clear(from: Vector3, to: Vector3) -> bool:
	return get_viewport().get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1)).is_empty()


## One pole top per step on one side of the way, moved outward until it stands on open ground.
func _pole_tops(streets: StreetBuilder, from: Vector3, way: Vector3, hand: float) -> Array[Vector3]:
	var tops: Array[Vector3] = []
	var outward := way.normalized().rotated(Vector3.UP, PI * 0.5 * hand)
	var steps := maxi(2, ceili(way.length() / STEP_M))
	for i in steps + 1:
		# The first pole stands three metres out, the last one short of the phone.
		var at := from + way * lerpf(3.0 / way.length(), 1.0 - 1.2 / way.length(), float(i) / steps)
		at.y = _phone.global_position.y
		for shift in 8:
			var spot := at + outward * (SIDE_M + shift * 0.8)
			if streets != null and _on_pavement(streets, streets.to_local(spot)):
				continue
			var foot := _floor_at(spot)
			if foot.is_finite():
				tops.append(foot + Vector3.UP * POLE_M)
				break
	return tops


func _open_spans(tops: Array[Vector3]) -> int:
	var open := 0
	for i in range(1, tops.size()):
		open += int(_clear(tops[i - 1], tops[i]))
	return open


## Poles stand beside the way and never on a road or a pavement; the wire crosses above it.
func _hang_garland(parent: Node3D, from: Vector3, to: Vector3) -> void:
	var way := Vector3(to.x - from.x, 0.0, to.z - from.z)
	var streets := parent.get_node_or_null("../../StreetBuilder") as StreetBuilder
	var left := _pole_tops(streets, from, way, 1.0)
	var right := _pole_tops(streets, from, way, -1.0)
	var tops := left if _open_spans(left) > _open_spans(right) else right
	var holder := Node3D.new()
	holder.name = "Garland"
	parent.add_child(holder)
	var glass := ShaderMaterial.new()
	glass.shader = _GLASS
	if bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		glass.set_shader_parameter(&"sway", 0.0)
	_glass = glass
	_on_stage(HOME, PowerGrid.get_stage(HOME))
	holder.tree_exiting.connect(func() -> void:
		if _glass == glass:
			_glass = null)
	var wire := SurfaceTool.new()
	wire.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in tops.size():
		var pole := BoxMesh.new()
		pole.size = Vector3(0.09, POLE_M + 0.1, 0.09)
		wood.append_from(pole, 0, Transform3D(Basis(Vector3.UP, i * 1.1), tops[i] + Vector3.DOWN * POLE_M * 0.5))
		if i > 0 and _clear(tops[i - 1], tops[i]):
			_string_bulbs(holder, wire, tops[i - 1], tops[i])
	if holder.get_child_count() == 0:
		holder.queue_free()
		return
	var frame := MeshInstance3D.new()
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.03, 0.03, 0.03)
	wire.set_material(cloth)
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.13, 0.10, 0.075)
	bark.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	wood.set_material(bark)
	frame.mesh = wood.commit(wire.commit())
	frame.top_level = true
	frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(frame)


static func _on_pavement(streets: StreetBuilder, at: Vector3) -> bool:
	for road: Rect2 in streets.road_footprints():
		if road.grow(streets.sidewalk_width + 0.1).has_point(Vector2(at.x, at.z)):
			return true
	return false


func _string_bulbs(holder: Node3D, wire: SurfaceTool, a: Vector3, b: Vector3) -> void:
	var length := a.distance_to(b)
	var count := maxi(3, roundi(length / BULB_M))
	var middle := (a + b) * 0.5
	var bulb := SphereMesh.new()
	bulb.radius = 0.042
	bulb.height = 0.105
	bulb.radial_segments = 8
	bulb.rings = 4
	var string := MultiMesh.new()
	string.transform_format = MultiMesh.TRANSFORM_3D
	string.mesh = bulb
	string.instance_count = count - 1
	var last := a
	for i in range(1, count + 1):
		var t := float(i) / count
		var knot := a.lerp(b, t) + Vector3.DOWN * length * 0.32 * t * (1.0 - t)
		var piece := BoxMesh.new()
		piece.size = Vector3(0.012, 0.012, last.distance_to(knot))
		wire.append_from(piece, 0, Transform3D(Basis.looking_at(knot - last), (last + knot) * 0.5))
		if i < count:
			string.set_instance_transform(i - 1, Transform3D(Basis.IDENTITY, knot - middle + Vector3.DOWN * 0.07))
		last = knot
	var span := MultiMeshInstance3D.new()
	span.multimesh = string
	span.material_override = _glass
	span.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	span.visibility_range_end = 70.0
	span.add_to_group(EMAnomalyDirector.EMITTERS)
	holder.add_child(span)
	span.global_transform = Transform3D(Basis.IDENTITY, middle)
