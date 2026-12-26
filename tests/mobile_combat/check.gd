extends Node

const STICK := preload("res://scripts/ui/virtual_joystick.gd")

class Target extends Node3D:
	var perceptible := true
	func is_perceptible() -> bool:
		return perceptible

class Motor extends "res://scripts/player/player_3d.gd":
	var taps: Array[int] = []
	var busy := false
	func _can_pulse() -> bool:
		return SettingsManager.haptics_enabled()

	func _try_pulse(ms: int, _gap: int = 0) -> bool:
		if busy:
			return false
		taps.append(ms)
		return true

var checks := 0
var failures := 0

func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("Mobile combat failed: ", label)

func _ready() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_aim()
	_stick()
	_feedback()
	_interruptions()
	print("MOBILE_COMBAT checks=", checks, " failures=", failures)
	GameManager.quit_game(0 if failures == 0 else 1)

func _interruptions() -> void:
	InputService.set_joy_run_held(true)
	InputService.release_touch_input()
	InputService.release_touch_input()
	expect(not InputService.is_joy_run_held() and not InputService.is_run_held(), "repeated touch cancellation clears sprint")

	var previous := GameManager.current_state
	GameManager._change_state(GameManager.GameState.DEAD)
	GameManager.pause_game()
	GameManager.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	expect(GameManager.is_dead() and not get_tree().paused and not GameManager._quitting, "same-frame pause and Back cannot strand death")
	GameManager._change_state(previous)

func _aim() -> void:
	var actor := Node3D.new()
	add_child(actor)
	actor.add_to_group(&"player")
	var gun := WeaponBase.new()
	actor.add_child(gun)
	gun.set_shooter(actor)
	var enemy := Target.new()
	add_child(enemy)
	enemy.add_to_group(&"enemies")
	var eye := Vector3.UP
	var right := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(6.0))
	enemy.position = right * 10.0
	var pulls: Array[float] = []
	for level in 3:
		SettingsManager.set_setting("auto_aim", level > 0)
		SettingsManager.set_setting("aim_assist", level)
		var aim := gun._apply_auto_aim(eye, Vector3.FORWARD)
		pulls.append(rad_to_deg(aim.angle_to(Vector3.FORWARD)))
		expect(is_equal_approx(aim.length(), 1.0) and aim.dot(right) >= Vector3.FORWARD.dot(right), "unit direction toward target")
	expect(is_zero_approx(pulls[0]) and pulls[1] > 0.0 and pulls[1] < pulls[2] and pulls[2] < 3.0, "Off, Light and Standard do not snap")
	var scale := gun.touch_look_scale(eye, right)
	expect(scale >= 0.65 and scale < 1.0, "bounded touch friction")
	enemy.perceptible = false
	expect(gun._apply_auto_aim(eye, Vector3.FORWARD) == Vector3.FORWARD and gun.touch_look_scale(eye, right) == 1.0, "hidden target gives no tell")
	enemy.perceptible = true
	enemy.position = right * (gun.shot_range + 1.0)
	expect(gun._apply_auto_aim(eye, Vector3.FORWARD) == Vector3.FORWARD, "range gate")
	enemy.position = Vector3.RIGHT * 4.0
	expect(gun._apply_auto_aim(eye, Vector3.FORWARD) == Vector3.FORWARD, "cone gate")
	SettingsManager.set_setting("auto_aim", false)
	enemy.free()
	actor.free()

func _stick() -> void:
	var stick := STICK.new()
	stick.size = Vector2(150, 150)
	add_child(stick)
	stick._touch_index = 1
	SettingsManager.set_setting("auto_sprint", true)
	SettingsManager.set_setting("touch_sensitivity", 1.5)
	stick._update_knob(Vector2(75, 30))
	expect(not InputService.is_run_held(), "sensitivity cannot cause an early sprint")
	stick._update_knob(Vector2(75, 27))
	expect(InputService.is_run_held() and not InputService.is_joy_run_held(), "rim locks independently of sprint button")
	stick._update_knob(Vector2(75, 33))
	expect(InputService.is_run_held(), "rim hysteresis")
	stick._update_knob(Vector2(75, 39))
	expect(not InputService.is_run_held(), "returning inward walks")
	stick._update_knob(Vector2(75, 21))
	SettingsManager.set_setting("auto_sprint", false)
	expect(not InputService.is_run_held(), "auto-sprint off immediately")
	InputService.set_joy_run_held(true)
	stick._lift()
	expect(InputService.is_run_held(), "release leaves manual sprint intact")
	InputService.set_joy_run_held(false)
	SettingsManager.set_setting("auto_sprint", true)
	expect(not InputService.is_run_held(), "lift resets rim")
	InputService.release_touch_input()
	stick.free()

func _feedback() -> void:
	var motor := Motor.new()
	SettingsManager.set_setting("haptics", true)
	motor.weapon_fired(13)
	motor.confirm_weapon_hit(17)
	expect(motor.taps == [13] and motor._pending_pulse_ms == 17, "gunshot first, hit waits")
	motor._advance_pulses()
	motor.busy = true
	motor.confirm_weapon_hit(17)
	motor._priority_pulse(55)
	motor.busy = false
	motor._advance_pulses()
	expect(motor.taps == [13, 17, 55], "one separate confirmation, damage replaces a queued hit")
	motor._since_hurt = 1.0
	motor._heartbeat(0.2, 1000)
	motor._heartbeat(0.2, 1150)
	motor._heartbeat(1.0, 3000)
	expect(motor.taps == [13, 17, 55, 8], "heartbeat rate and health gates")
	motor.weapon_reloaded()
	expect(motor.taps.size() == 5 and motor.taps[-1] != motor.taps[-2], "distinct reload click")
	motor._switch_pulse(&"switch", &"district")
	motor.busy = true
	motor._lamp_pulse("lamp")
	motor._fusebox_pulse(1)
	motor.busy = false
	motor._advance_pulses()
	motor._advance_pulses()
	expect(motor.taps.slice(5) == [28, 18, 28], "relay switch and FULL double beat supersede a pending lamp")
	motor.weapon_fired(13)
	motor.confirm_weapon_hit(17)
	motor._on_haptics_setting("haptics", false)
	SettingsManager.set_setting("haptics", false)
	motor._advance_pulses()
	motor.weapon_fired(13)
	motor._heartbeat(0.1, 6000)
	motor.weapon_reloaded()
	motor._fusebox_pulse(1)
	motor._priority_pulse(55)
	expect(motor.taps.size() == 9 and motor._pending_pulse_ms == 0, "haptics off cancels queued and future beats")
	motor.free()
