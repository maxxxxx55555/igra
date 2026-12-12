extends RefCounted
## Wall time, not game time: still expires during a pause or Engine.time_scale = 0.
## Parent the watchdog to the persistent runner, not the scene under test.
class Guard extends Node:
	var deadline: int
	var label: String

	func _process(_delta: float) -> void:
		if Time.get_ticks_msec() >= deadline:
			set_process(false)
			printerr("QA_TIMEOUT ", label)
			get_tree().quit(124)

static func arm(runner: Node, label: String, timeout_ms: int = 55000) -> void:
	var guard := Guard.new()
	guard.label = label
	guard.deadline = Time.get_ticks_msec() + timeout_ms
	guard.process_mode = Node.PROCESS_MODE_ALWAYS
	runner.add_child(guard)
