extends Node3D
## Exercise a live capsule so an instant exit, a shaft obstruction or a repeated fall fails.

var _failures := 0

func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL shaft ", label)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	QaLaunchGuard.qa_launch = true
	SaveSystem.mark_onboard_done()
	GameManager._change_state(GameManager.GameState.PLAYING)
	seed(42173)
	var world := preload("res://scenes/main_3d.tscn").instantiate()
	add_child(world)
	for frame in 12:
		await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(world):
		return
	var actor := GameManager.player as CharacterBody3D
	var well := world.find_child("Manhole0", true, false) as Node3D
	if not is_instance_valid(actor) or not is_instance_valid(well):
		printerr("FAIL missing live D1 well fixture")
		GameManager.quit_game(1)
		return
	var disc := (well.get_node("Cover").get_child(0) as CollisionShape3D).shape as CylinderShape3D
	_check(disc.radius >= 0.40 and disc.radius <= 0.45, "cover diameter")
	well.open_well_permanently()
	for frame in 3:
		await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(well) or not is_instance_valid(actor):
		return
	var wall := well.get_node("ShaftWalls").get_child(0) as CollisionShape3D
	var inside := wall.position.z - (wall.shape as BoxShape3D).size.z * 0.5
	_check(inside >= 0.40 and inside <= 0.45, "clear opening diameter")
	actor.global_position = well.global_position + Vector3.UP
	well._fall_in(actor)
	# P1-A3-06: Wait for continuous 0.48s drop to land at shaft bottom before grabbing ladder.
	for frame in 32:
		await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(well) or not is_instance_valid(actor):
		return
	_check(actor.is_physics_processing() and actor.get_meta("inside_well", false), "entered with physics active")
	var previous := actor.global_position
	well.get_node("Ladder").interact(actor)
	var ticks := 0
	var peak_step := 0.0
	while actor.get_meta("inside_well", false) and ticks < 3 * Engine.physics_ticks_per_second:
		await get_tree().physics_frame
		if not is_inside_tree() or not is_instance_valid(well) or not is_instance_valid(actor):
			return
		ticks += 1
		peak_step = maxf(peak_step, previous.distance_to(actor.global_position))
		previous = actor.global_position
		if ticks == Engine.physics_ticks_per_second:
			_check(previous.y > well.global_position.y - 2.5 and previous.y < well.global_position.y, "midway up the ladder")
			well._request_climb()
	var duration := float(ticks) / Engine.physics_ticks_per_second
	_check(duration >= 1.8 and duration <= 2.4, "climb duration %s" % duration)
	_check(peak_step * Engine.physics_ticks_per_second < 9.0, "continuous step-out")
	for frame in 12:
		if not is_inside_tree():
			return
		await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(well) or not is_instance_valid(actor):
		return
	_check(not actor.get_meta("inside_well", false) and not actor.has_meta("well_exit_position"), "released")
	_check(actor.can_move and actor.global_position.y > well.global_position.y and actor.global_position.distance_to(well.global_position) >= 2.0, "stable landing")
	actor.global_position = well.global_position + Vector3.UP
	well._fall_in(actor)
	well._request_climb()
	for frame in 8:
		if not is_inside_tree():
			return
		await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(well) or not is_instance_valid(actor):
		return
	well.free()
	_check(actor.can_move and actor.global_position.y > 0.0 and not actor.get_meta("inside_well", false), "interrupted climb releases movement")
	print("C49 shaft failures=", _failures)
	GameManager.quit_game(0 if _failures == 0 else 1)
