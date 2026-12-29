class_name PsychologicalHorrorDirector
extends Node
## Dread without a jump: a figure at the edge of sight that is gone the moment the
## torch finds it, a payphone ringing in an unlit street, and the breath the wind
## holds before a strike. One pooled figure, pure black and unlit: it can hide a
## lighter background but never adds a pixel of light to a dark one.

const GLIMPSE_REST := Vector2(45.0, 90.0)
const RING_REST := Vector2(140.0, 260.0)
const NEAR_M := 14.0
const FAR_M := 24.0
const OFF_AXIS := Vector2(22.0, 40.0)
const CAUGHT_DEG := 11.0
const BACKDROP_M := 6.0
const VANISH_SEC := 0.18
const LINGER_SEC := 9.0
const AIR_DB := -7.0
const AIR_ATTACK := 0.25
const AIR_HOLD := 0.9
const AIR_SEC := 1.75 # Attack, hold and the ducker's own 0.6 s release.
const AIR_REST := 8.0
const RETRY_SEC := 2.0
## Rings of the figure from the ground up: height, half width, half depth.
const PROFILE: Array[Vector3] = [
	Vector3(0.0, 0.15, 0.11), Vector3(0.5, 0.18, 0.13), Vector3(0.95, 0.19, 0.14), Vector3(1.2, 0.17, 0.12), Vector3(1.5, 0.26, 0.13),
	Vector3(1.62, 0.21, 0.1), Vector3(1.68, 0.065, 0.065), Vector3(1.75, 0.08, 0.09), Vector3(1.86, 0.1, 0.115), Vector3(1.97, 0.075, 0.09), Vector3(2.02, 0.01, 0.01),
]

var _figure: MeshInstance3D
var _paint: StandardMaterial3D
var _fade: Tween
var _shown_sec := 0.0
var _rest := GLIMPSE_REST.x
var _ring_rest := RING_REST.x
var _air_left := 0.0
var _air_rest := 0.0


func _ready() -> void:
	add_to_group(&"horror_director")
	_paint = StandardMaterial3D.new()
	_paint.albedo_color = Color.BLACK
	_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_figure = MeshInstance3D.new()
	_figure.name = "Glimpse"
	_figure.mesh = _cast_figure()
	_figure.material_override = _paint
	_figure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_figure.hide()
	add_child(_figure)
	EventBus.game_state_changed.connect(_on_state)
	EventBus.player_died.connect(_calm_down)
	EventBus.district_entered.connect(func(_id: StringName) -> void: _calm_down())


func _exit_tree() -> void:
	_restore_air()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_restore_air()


func _on_state(_state: int) -> void:
	if not GameManager.is_playing():
		_calm_down()


func _calm_down() -> void:
	_restore_air()
	if is_instance_valid(_fade):
		_fade.kill()
	if is_instance_valid(_figure):
		_figure.hide()
	_rest = randf_range(GLIMPSE_REST.x, GLIMPSE_REST.y)


## The wind and the rain hold their breath right before an ambush or a holdout surge.
func dead_air() -> void:
	if _air_rest > 0.0 or not GameManager.is_playing():
		return
	_air_rest = AIR_REST
	_air_left = AIR_SEC
	AudioManager.get_node("Ducker").duck(AIR_DB, AIR_HOLD, AIR_ATTACK)


func _restore_air() -> void:
	if _air_left <= 0.0:
		return
	_air_left = 0.0
	var ducker := AudioManager.get_node_or_null("Ducker")
	if ducker != null:
		ducker.reset_duck()


func is_showing() -> bool:
	return _figure.visible


func _process(delta: float) -> void:
	_air_left = maxf(0.0, _air_left - delta)
	_air_rest = maxf(0.0, _air_rest - delta)
	var actor := GameManager.player as Node3D
	var calm := _is_calm(actor)
	if _figure.visible:
		_shown_sec += delta
		if not calm or _shown_sec > LINGER_SEC or _figure.global_position.distance_to(actor.global_position) < NEAR_M * 0.6:
			vanish(false)
		elif _is_caught(actor):
			vanish(true)
		return
	if not calm or not SaveSystem.is_onboard_done():
		return
	_rest -= delta
	_ring_rest -= delta
	if _rest <= 0.0:
		_rest = randf_range(GLIMPSE_REST.x, GLIMPSE_REST.y) if glimpse() else RETRY_SEC
	elif _ring_rest <= 0.0:
		_ring_rest = randf_range(RING_REST.x, RING_REST.y) if _ring_nearby(actor) else RETRY_SEC * 5.0


## Never during a fight, a warning, or while the keeper is hidden or standing in lamplight.
func _is_calm(actor: Node3D) -> bool:
	return GameManager.is_playing() and not UIManager.is_hud_blocked() and is_instance_valid(actor) and actor.is_inside_tree() \
		and actor.get("gameplay_active") == true and actor.get("_in_hiding") != true and not actor.get_meta(&"inside_well", false) \
		and not MusicManager.is_in_combat() and not get_tree().has_group(HorrorTension.WARNING_VOICES) \
		and not LightGrid.is_lit(actor.global_position, 0.3)


func _ring_nearby(actor: Node3D) -> bool:
	if PowerGrid.is_powered(StringName(DistrictManager.current_district)):
		return false
	for phone: WiredPayphone in get_tree().get_nodes_in_group(&"payphones"):
		var gap := phone.global_position.distance_to(actor.global_position)
		if gap > 10.0 and gap < 40.0 and not MetaLoop.answered(String(phone.home_district)):
			return phone.ring()
	return false


## Stands the figure somewhere the keeper could see but is not looking. False when no place fits.
func glimpse() -> bool:
	var actor := GameManager.player as Node3D
	var camera := get_viewport().get_camera_3d()
	if _figure.visible or camera == null or not is_instance_valid(actor):
		return false
	var ahead := -camera.global_basis.z
	ahead.y = 0.0
	if ahead.length_squared() < 0.05:
		return false
	ahead = ahead.normalized()
	var spots: Array[Vector3] = []
	for phone: Node3D in get_tree().get_nodes_in_group(&"payphones"):
		spots.append(phone.global_position + phone.global_basis.x * 1.1)
	for i in 24:
		var angle := deg_to_rad(randf_range(OFF_AXIS.x, OFF_AXIS.y)) * (1.0 if randf() < 0.5 else -1.0)
		spots.append(camera.global_position + ahead.rotated(Vector3.UP, angle) * randf_range(NEAR_M, FAR_M))
	var best := Vector3.INF
	var best_score := -1.0
	for spot in spots:
		var at := _stand_at(spot, camera.global_position, ahead)
		if not at.is_finite():
			continue
		var score := _backdrop(at, camera.global_position)
		if score > best_score:
			best = at
			best_score = score
	if best.is_finite():
		_show_at(best, camera.global_position)
	return best.is_finite()


## Black on black is nothing at all: a near wall close behind is what the torch lights around the outline. 0 for none, up to 2.
func _backdrop(at: Vector3, eye: Vector3) -> float:
	var chest := at + Vector3.UP * 1.3
	var beyond := (chest - eye).normalized()
	var hit := get_viewport().get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(chest, chest + beyond * BACKDROP_M, 1))
	if hit.is_empty() or absf((hit.normal as Vector3).y) > 0.5:
		return 0.0
	return maxf(0.0, (hit.normal as Vector3).dot(-beyond)) * (2.0 - eye.distance_to(hit.position) / (FAR_M + BACKDROP_M))


## The floor under `spot` when it is the right way off, dark, empty and in plain sight, otherwise INF.
func _stand_at(spot: Vector3, eye: Vector3, ahead: Vector3) -> Vector3:
	var flat := Vector3(spot.x - eye.x, 0.0, spot.z - eye.z)
	var off := rad_to_deg(ahead.angle_to(flat))
	if flat.length() < NEAR_M or flat.length() > FAR_M or off < OFF_AXIS.x or off > OFF_AXIS.y or LightGrid.is_lit(spot, 0.3):
		return Vector3.INF
	var space := get_viewport().get_world_3d().direct_space_state
	var down := PhysicsRayQueryParameters3D.create(Vector3(spot.x, eye.y + 0.6, spot.z), Vector3(spot.x, eye.y - 3.0, spot.z), 1)
	down.hit_from_inside = true
	var floor_hit := space.intersect_ray(down)
	if floor_hit.is_empty() or (floor_hit.normal as Vector3).y < 0.7:
		return Vector3.INF
	var at: Vector3 = floor_hit.position
	var sight := PhysicsRayQueryParameters3D.create(eye, at + Vector3.UP * 1.5, 1)
	var actor := GameManager.player as CollisionObject3D
	if actor != null:
		sight.exclude = [actor.get_rid()]
	return at if space.intersect_ray(sight).is_empty() else Vector3.INF


func _show_at(at: Vector3, eye: Vector3) -> void:
	_shown_sec = 0.0
	_paint.albedo_color.a = 1.0
	_figure.global_position = at
	_figure.rotation = Vector3(0.0, atan2(eye.x - at.x, eye.z - at.z), 0.0)
	_figure.show()


func _is_caught(actor: Node3D) -> bool:
	var beam := actor.get_node_or_null("ModelPivot/FlashlightPivot/Flashlight") as SpotLight3D
	if beam == null or not beam.is_visible_in_tree() or beam.light_energy <= 0.1:
		return false
	var toward := _figure.global_position + Vector3.UP * 1.3 - beam.global_position
	return rad_to_deg((-beam.global_basis.z).angle_to(toward)) <= CAUGHT_DEG


## `heard`: the torch found it. It slips aside and leaves one low breath behind.
func vanish(heard: bool) -> void:
	if is_instance_valid(_fade) and _fade.is_running():
		return
	_fade = create_tween().set_parallel(true)
	_fade.tween_property(_paint, "albedo_color:a", 0.0, VANISH_SEC)
	if not bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		_fade.tween_property(_figure, "global_position", _figure.global_position + _figure.global_basis.x * 0.7, VANISH_SEC)
	_fade.chain().tween_callback(_figure.hide)
	if heard:
		AudioManager.play_sound_3d(AudioManager.BREATH_SFX, _figure.global_position + Vector3.UP * 1.6, -11.0, &"Environment", Vector2(0.1, 1.1), 0.5)


## A narrow coat, a neck and a head, with two long arms: one surface, seen only as an outline.
static func _cast_figure() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SIDES := 10
	for ring in PROFILE.size() - 1:
		for side in SIDES:
			var quad: Array[Vector3] = []
			for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var cut := PROFILE[ring + corner.x]
				var turn := TAU * float(side + corner.y) / SIDES
				quad.append(Vector3(cos(turn) * cut.y, cut.x, sin(turn) * cut.z))
			for index: int in [0, 1, 2, 0, 2, 3]:
				tool.add_vertex(quad[index])
	tool.index() # append_from() writes indices, and would drop loose vertices.
	for hand: float in [-1.0, 1.0]:
		var arm := BoxMesh.new()
		arm.size = Vector3(0.075, 0.92, 0.09)
		tool.append_from(arm, 0, Transform3D(Basis(Vector3.BACK, hand * 0.07), Vector3(hand * 0.275, 1.05, 0.02)))
	return tool.commit()
