extends SceneTree
## Headless verification for Pack 3 (Manhole runtime open_well_permanently bridge + ProgressiveBlueprint).
## Run: godot --headless --path . --script res://scripts/tools/_pack3_bridge_verify.gd

var _fails: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)
		push_error("PACK3_VERIFY FAIL: " + msg)


func _initialize() -> void:
	# The root window is not inside the tree yet while _initialize() runs, so a node added here never
	# reaches _ready(); the body is deferred to the first idle frame, when the tree is live.
	_run.call_deferred()


func _run() -> void:
	var mh_scr := load("res://scripts/world/manhole.gd") as Script
	_assert(mh_scr != null, "Cannot load manhole.gd")
	var mh: Node3D = mh_scr.new() as Node3D
	mh.name = "ManholeAmbushTest"
	root.add_child(mh)
	_assert(not bool(mh.get("open_well")), "Default manhole must start closed")
	_assert(mh.get_node_or_null("Cover") != null, "Closed manhole must have Cover collider")
	_assert(mh.has_method("open_well_permanently"), "manhole.gd missing open_well_permanently()")

	mh.call("open_well_permanently")
	_assert(bool(mh.get("open_well")), "open_well_permanently() did not set open_well=true")
	_assert(mh.get_node_or_null("ShaftWalls") != null, "open_well_permanently() did not build ShaftWalls")
	_assert(mh.get_node_or_null("FallTrigger") != null, "open_well_permanently() did not build FallTrigger")
	_assert(mh.get_node_or_null("Ladder") != null, "open_well_permanently() did not build Ladder")
	_assert(mh.is_in_group(&"open_well"), "open_well_permanently() did not add to open_well group")

	# Idempotency check
	var child_count_before: int = mh.get_child_count()
	mh.call("open_well_permanently")
	_assert(mh.get_child_count() == child_count_before, "open_well_permanently() is not idempotent")

	# ProgressiveBlueprint check (loaded at run time: a class-name reference here would be compiled before
	# the autoloads exist, and progressive_blueprint.gd names DistrictManager/Cartography)
	var bp_scr := load("res://scripts/ui/progressive_blueprint.gd") as Script
	_assert(bp_scr != null, "Cannot load progressive_blueprint.gd")
	var bp = bp_scr.new()
	var ctrl := Control.new()
	root.add_child(ctrl)
	bp._rebuild(ctrl, {Vector2i(0, 0): true, Vector2i(1, 0): true})
	_assert(bp._texture != null, "ProgressiveBlueprint failed to build cached atlas texture")
	_assert(bp._texture.get_width() == int(bp.LIMIT) * 2 * int(bp.PIXELS), "Unexpected blueprint atlas width")

	mh.queue_free()
	ctrl.queue_free()

	if _fails.is_empty():
		print("PACK3_VERIFY: PASS | checks=9/9 | errors=0")
		quit(0)
	else:
		print("PACK3_VERIFY: FAIL | failures=%d" % _fails.size())
		quit(1)
