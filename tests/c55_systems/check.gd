extends Node3D
## Kerbs at walking pace, the utility tray, the field, the payphone, the figure and what
## MetaLoop keeps. Headless: --headless --fixed-fps 60 res://tests/c55_systems/check.tscn

const _HUD_SCN := preload("res://scenes/ui/hud_3d.tscn")
const _PLAYER := preload("res://scenes/player/player_3d.tscn")
const _LAMP := preload("res://scenes/props/streetlight_3d.tscn")
const _MOB := preload("res://scenes/enemies/shadow_3d.tscn")
const _GUARD := preload("res://scripts/core/qa_launch_guard.gd")

var passed := 0
var failed := 0
var player: CharacterBody3D


func expect(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		printerr("FAIL [C55] ", label)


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
	_run.call_deferred()
	get_tree().create_timer(300.0).timeout.connect(func() -> void:
		printerr("C55_SYSTEMS_CHECKS timeout")
		GameManager.quit_game(2))


func _run() -> void:
	SettingsManager.set_graphics_tier(0)
	GameManager.current_state = GameManager.GameState.PLAYING
	get_tree().paused = false
	_check_meta()
	for step: Callable in [_check_kerbs, _check_tray, _check_field, _check_figure, _check_payphone]:
		await step.call()
		if not is_inside_tree():
			return
	print("C55_SYSTEMS_CHECKS pass=%d fail=%d" % [passed, failed])
	GameManager.quit_game(1 if failed > 0 else 0)


func _ticks(count: int) -> void:
	for i in count:
		if is_inside_tree():
			await get_tree().physics_frame


func _slab(size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = at
	add_child(body)


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)


## Ten starts up a 16 cm kerb and ten down it per gait, in a running game and with the keys a player holds.
func _check_kerbs() -> void:
	_slab(Vector3(60.0, 1.0, 60.0), Vector3(0.0, -0.5, 0.0))
	_slab(Vector3(60.0, 0.16, 28.0), Vector3(0.0, 0.08, -16.0))
	player = _PLAYER.instantiate()
	add_child(player)
	player.gameplay_active = true
	player.can_move = true
	await _ticks(3)
	if not is_inside_tree():
		return
	UIManager._clear_boot_curtain(false)  # no street loads here that would lift it
	UIManager.close(&"main_menu")
	expect(GameManager.is_playing() and not UIManager.is_hud_blocked(), "the kerb trials run in a live game")
	var capsule := (player.get_node(^"CollisionShape3D") as CollisionShape3D).shape as CapsuleShape3D
	for gait: String in ["walk", "sprint", "crouch"]:
		var over := 0
		for trial in 20:
			var up := trial < 10
			var held: Array[Key] = [KEY_W if up else KEY_S]
			if gait != "walk":
				held.push_front(KEY_SHIFT if gait == "sprint" else KEY_CTRL)
			# The middle of the body stands 0.85 m over the ground, 1.01 m over the kerb.
			var ends := func() -> bool: return player.global_position.z < -2.6 and player.global_position.y > 0.95 if up else player.global_position.z > -1.4 and player.global_position.y < 0.90
			player.global_position = Vector3(-9.0 + (trial % 10) * 1.8, 0.86 if up else 1.02, 0.0 if up else -4.0)
			player.velocity = Vector3.ZERO
			player.rotation = Vector3.ZERO
			player.stamina = player.stats.stamina_max
			await _ticks(2)
			for code in held:
				_key(code, true)
				if code == KEY_CTRL:
					await _ticks(40)  # a held key ducks after half a second, a short one toggles the quiet walk
				if not is_inside_tree() or not is_instance_valid(player):
					return
			var low := gait == "crouch"
			for i in 240:
				await _ticks(1)
				if not is_inside_tree() or not is_instance_valid(player):
					return
				if gait == "crouch" and i > 5:
					low = low and InputService._stealth_held and player.current_state == player.State.CROUCH and is_equal_approx(capsule.height, 1.2)
				if ends.call():
					break
			var good: bool = ends.call()
			held.reverse()
			for code in held:
				_key(code, false)
			held.reverse()
			await _ticks(2)
			if not is_inside_tree() or not is_instance_valid(player):
				return
			if gait == "crouch":
				expect(low, "crouched all the way %s the kerb, trial %d (held %s, state %d, capsule %.2f)" % ["up" if up else "down", trial, InputService._stealth_held, player.current_state, capsule.height])
			over += int(good)
		print("[C55_KERB] %s %d/20" % [gait, over])
		expect(over == 20, "kerb %s %d/20" % [gait, over])


func _check_tray() -> void:
	ProgressTracker.from_dict({"weapons": ["pistol", "rifle", "shotgun"], "ammo": 24})
	for i in 6:
		var size: Vector2i = [Vector2i(800, 360), Vector2i(720, 405), Vector2i(1600, 720)][i % 3]
		LocalizationManager.set_language("en" if i < 3 else "ru", false)
		get_window().size = size
		var hud := _HUD_SCN.instantiate()
		add_child(hud)
		await _ticks(2)
		if not is_inside_tree():
			return
		hud._build_utility_tray()
		hud._refresh_utility_tray()
		hud._utility_tray.show()
		await _ticks(3)
		if not is_inside_tree():
			return
		# What a thumb needs is measured on the glass, not on the canvas.
		var drawn: float = size.x / get_viewport().get_visible_rect().size.x
		var least := INF
		for button: Button in hud._utility_tray.find_children("*", "Button", true, false):
			least = minf(least, minf(button.size.x, button.size.y) * drawn)
		var glass := get_viewport().get_visible_rect()
		print("[C55_TRAY] %s %s least=%.1f px tray=%s" % [size, LocalizationManager.current_lang, least, hud._utility_tray.get_global_rect()])
		expect(least >= 48.0, "every tray button is 48 px at %s (%.1f)" % [size, least])
		expect(glass.encloses(hud._utility_tray.get_global_rect()), "the tray is on the screen at %s" % size)
		var seen := 0
		for slot: Button in hud._utility_tray.find_children("TraySlot*", "Button", true, false):
			var icon := slot.get_node_or_null("Icon") as Control
			if icon != null:
				seen += 1
				expect(slot.get_global_rect().encloses(icon.get_global_rect()), "tray icon inside %s at %s: %s in %s" % [slot.name, size, icon.get_global_rect(), slot.get_global_rect()])
				expect(icon.get_global_rect().size.x >= 24.0, "tray icon readable in %s at %s" % [slot.name, size])
		expect(seen >= 6, "tray draws six icons at %s (got %d)" % [size, seen])
		hud.free()


func _check_field() -> void:
	var field := EMAnomalyDirector.new()
	add_child(field)
	field.set_process(false)
	var lamp := _LAMP.instantiate()
	lamp.force_on = true
	lamp.position = Vector3(30.0, 0.0, 20.0)
	add_child(lamp)
	player.global_position = Vector3(12.0, 0.9, 20.0)
	var mob := _MOB.instantiate()
	mob.position = Vector3(20.0, 0.9, 20.0)
	add_child(mob)
	mob.set_physics_process(false)
	await _ticks(2)
	if not is_inside_tree():
		return
	player.global_position = Vector3(12.0, 0.9, 20.0)
	mob.global_position = Vector3(20.0, 0.9, 20.0)
	field._scan()
	expect(is_equal_approx(field._target, 1.0), "a lit lamp near a monster wakes the field")
	expect(absf(EMAnomalyDirector.radar - (1.0 - 8.0 / 22.0)) < 0.08, "static follows distance (%.2f)" % EMAnomalyDirector.radar)
	expect(EMAnomalyDirector.anomaly_density > 0.4 and EMAnomalyDirector.anomaly_density <= 1.0, "ash density in range")
	for i in 40:
		field._process(0.05)
	var least := 1.0
	for i in 40:
		field._process(0.02)
		least = minf(least, EMAnomalyDirector.gain_at(lamp.global_position))
	expect(least < 0.75 and least >= 0.2, "the lamp dips but never dies (%.2f)" % least)
	expect(is_equal_approx(EMAnomalyDirector.gain_at(mob.global_position + Vector3(23.0, 0.0, 0.0)), 1.0), "nothing moves beyond 22 m")
	# Total blackout: no lit bulb, so the field is exactly zero and the ash is gone without a torch.
	lamp.force_on = false
	lamp.set_restoration_preview(0, false)
	player.flashlight_enabled = false
	field._scan()
	for i in 40:
		field._process(0.05)
	expect(EMAnomalyDirector.strength() == 0.0, "the field is zero in a blackout")
	expect(not EMAnomalyDirector.ash_visible, "no ash in a blackout without a torch")
	player.flashlight_enabled = true
	mob.free()
	field._scan()
	expect(EMAnomalyDirector.radar == 0.0, "no static without a stalker")
	lamp.free()
	field.free()


func _check_figure() -> void:
	var director := PsychologicalHorrorDirector.new()
	add_child(director)
	director.set_process(false)
	var camera := Camera3D.new()
	add_child(camera)
	camera.global_position = Vector3(0.0, 1.7, 24.0)
	camera.make_current()
	player.global_position = Vector3(0.0, 0.9, 24.0)
	await _ticks(2)
	if not is_inside_tree():
		return
	expect(director.glimpse(), "the figure finds a place")
	var offset: Vector3 = director._figure.global_position - camera.global_position
	offset.y = 0.0
	var off := rad_to_deg(offset.angle_to(Vector3.FORWARD))
	expect(offset.length() >= 13.9 and offset.length() <= 24.1 and off >= 21.9 and off <= 40.1, "14-24 m, 22-40 degrees (%.1f m, %.1f)" % [offset.length(), off])
	var at := director._figure.global_position
	expect(director._backdrop(at, camera.global_position) == 0.0, "open ground is no backdrop")
	var away := (at - camera.global_position) * Vector3(1.0, 0.0, 1.0)
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(8.0, 4.0, 0.3)
	wall.add_child(shape)
	add_child(wall)
	wall.look_at_from_position(at + away.normalized() * 4.0, at)
	await _ticks(2)
	if not is_inside_tree():
		return
	expect(director._backdrop(at, camera.global_position) > 0.9, "a wall four metres behind is a backdrop")
	wall.free()
	expect(director._paint.albedo_color.v == 0.0 and not director._paint.emission_enabled, "the figure adds no light")
	director.vanish(true)
	await get_tree().create_timer(0.2).timeout
	if not is_inside_tree():
		return
	expect(not director.is_showing(), "gone within 180 ms")
	director.dead_air()
	await get_tree().create_timer(0.6).timeout
	if not is_inside_tree():
		return
	var ducker := AudioManager.get_node("Ducker")
	expect(ducker._db <= -6.0 and ducker._db >= -8.0, "dead air dips the weather (%.1f dB)" % ducker._db)
	EventBus.player_died.emit()
	expect(is_zero_approx(ducker._db), "death gives the weather back")
	expect(AudioServer.get_bus_effect_count(AudioServer.get_bus_index(&"SFX")) == 0, "no effect on the SFX bus")
	camera.free()
	director.free()


func _check_payphone() -> void:
	DistrictManager.current_district = "suburbs"
	MetaLoop.wipe()
	GameManager.player = player
	var phone := WiredPayphone.spawn(self, Vector3(0.0, 0.0, 20.0), 0.0, &"suburbs")
	player.global_position = Vector3(0.0, 0.9, 21.8)
	await _ticks(2)
	if not is_inside_tree():
		return
	expect(phone.find_children("*", "Light3D", true, false).is_empty(), "the booth carries no light")
	expect(phone.ring() and phone.state == WiredPayphone.State.RINGING, "it rings")
	EventBus.district_entered.emit(&"residential")
	expect(phone.state == WiredPayphone.State.IDLE and not phone._voice.playing, "it falls silent when the district is left")
	expect(phone.can_interact(), "the receiver can be lifted")
	phone.interact(player)
	expect(phone.state == WiredPayphone.State.LINE and not phone.can_interact(), "one call at a time")
	await get_tree().create_timer(8.0).timeout
	if not is_inside_tree():
		return
	expect(phone.state == WiredPayphone.State.IDLE, "the call ends by itself")
	expect(MetaLoop.answered("suburbs") and MetaLoop.owns("copper_coil"), "an answered call counts and leaves the coil")
	phone.free()


func _check_meta() -> void:
	MetaLoop.wipe()
	DistrictManager.current_district = "suburbs"
	PowerGrid.reset()
	expect(is_equal_approx(MetaLoop.mult("battery"), 1.0) and not MetaLoop.wear("copper_coil"), "nothing is worn that was not found")
	expect(MetaLoop.sign_contract("no_mercy") and MetaLoop.mult("regen") == 0.0, "a contract holds in its district")
	for id: String in ["copper_coil", "bakelite_fuse", "dispatcher_tape", "hand_dynamo"]:
		MetaLoop.grant_relic(id)
		MetaLoop.wear(id)
	expect(MetaLoop.worn_count() == 3 and not MetaLoop.worn("hand_dynamo"), "three slots")
	expect(is_equal_approx(MetaLoop.mult("outage"), 0.42), "a full set adds its own share")
	expect(is_equal_approx(22.0 * MetaLoop.mult("em_range"), 28.0), "the coil hears six metres further")
	MetaLoop.payphone_answered("suburbs")
	expect(MetaLoop.mastery_xp("suburbs") == 120 and not MetaLoop.payphone_answered("suburbs"), "mastery counts double and once (%d)" % MetaLoop.mastery_xp("suburbs"))
	MetaLoop._on_restored(&"suburbs", 3)
	expect(MetaLoop.mastery_xp("suburbs") > 600 and MetaLoop.rank_of("suburbs") == 4 and MetaLoop.streak() == 1, "a clean night reaches the top rank (%d)" % MetaLoop.mastery_xp("suburbs"))
	PowerGrid.get_district(&"suburbs").stage = DistrictData.Stage.STREETS
	expect(not MetaLoop.sign_contract("dead_grid"), "a lit district offers no contract")
	PowerGrid.reset()
	var kept := JSON.stringify(MetaLoop.to_dict())
	MetaLoop._restore({})
	expect(MetaLoop.total_ranks() == 0, "an empty profile is empty")
	MetaLoop._restore(preload("res://scripts/core/save_system.gd").read_signed(MetaLoop.PATH))
	expect(JSON.stringify(MetaLoop.to_dict()) == kept, "the profile comes back from the signed file")
	MetaLoop._restore({"relics": ["copper_coil", "copper_coil", "sword", 4], "belt": ["camera_lens", "copper_coil"], "tint": 99, "streak": -5,
		"best": {"suburbs": 1.0e30, "moon": 500}, "run": {"suburbs": {"xp": NAN, "marks": "all", "contract": "free"}}, "run_id": {}})
	expect(MetaLoop._relics == ["copper_coil"] and MetaLoop._belt == ["copper_coil"] and MetaLoop.tint() == 0 and MetaLoop.streak() == 0, "edited names and numbers are dropped")
	expect(MetaLoop.mastery_xp("suburbs") <= MetaLoop.XP_MAX and not MetaLoop._best.has("moon"), "mastery stays in bounds")
	MetaLoop.wipe()
