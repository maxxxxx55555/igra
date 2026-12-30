extends Node3D
## What goes dark goes dark in the same call, what is refused is tried again, what is thrown is thrown from a fixed pool,
## and the night's notes reach the disk. Headless: --headless res://tests/c56_systems/check.tscn

const _GUARD := preload("res://scripts/core/qa_launch_guard.gd")
const _PLAYER := preload("res://scenes/player/player_3d.tscn")
const _PROP := preload("res://scripts/world/destructible_prop.gd")
const _VFX := preload("res://scripts/effects/vfx_pool.gd")
const _BENCH := preload("res://scripts/ui/workbench.gd")
const _STORE := preload("res://scripts/core/save_system.gd")

var passed := 0
var failed := 0
var player: CharacterBody3D


func expect(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		printerr("FAIL [C56] ", label)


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
	get_tree().create_timer(120.0, true, false, true).timeout.connect(func() -> void:
		printerr("C56_SYSTEMS_CHECKS timeout")
		GameManager.quit_game(2))
	_run.call_deferred()


func _run() -> void:
	SettingsManager.set_graphics_tier(1)
	PowerGrid.reset()
	GameManager.current_state = GameManager.GameState.PLAYING
	UIManager._clear_boot_curtain(false)
	UIManager.close(&"main_menu")
	get_tree().paused = false
	_check_meta()
	player = _PLAYER.instantiate()
	player.position = Vector3(0.0, 0.9, 0.0)
	add_child(player)
	GameManager.player = player
	for step: Callable in [_check_ripple, _check_blackout, _check_music, _check_shards, _check_kit]:
		await step.call()
		if not is_inside_tree():
			return
	if DisplayServer.get_name() != "headless":
		await _check_mirror()
		if not is_inside_tree():
			return
	print("C56_SYSTEMS_CHECKS pass=%d fail=%d" % [passed, failed])
	GameManager.quit_game(1 if failed > 0 else 0)


func _check_meta() -> void:
	MetaLoop.wipe()
	MetaLoop._process(2.5)
	EventBus.player_detected.emit(&"shadow")
	expect(MetaLoop._dirty, "time and sightings are owed to the disk")
	var here := String(DistrictManager.current_district)
	MetaLoop._run[here]["bad"] = self  # what cannot be written: the disk refuses
	MetaLoop._flush()
	expect(MetaLoop._dirty, "a refused write is still owed")
	MetaLoop._run[here].erase("bad")
	EventBus.game_saved.emit()
	expect(not MetaLoop._dirty, "the next checkpoint writes it")
	MetaLoop._restore(_STORE.read_signed(MetaLoop.PATH))
	var entry: Dictionary = MetaLoop._run.get(here, {})
	print("[C56_META] ", entry)
	expect(int(entry.get("sec", 0)) == 2 and int(entry.get("seen", 0)) == 1, "seconds and sightings come back: %s" % entry)
	MetaLoop.grant_relic("copper_coil")
	var bare := MetaLoop.mult("em_range")
	MetaLoop.wear("copper_coil")
	var worn := MetaLoop.mult("em_range")
	var held: Dictionary = MetaLoop._mods
	MetaLoop.mult("battery")
	expect(is_equal_approx(bare, 1.0) and worn > 1.0 and held.is_read_only() and is_same(held, MetaLoop._mods), "the belt is worked out once (%.2f, %.2f)" % [bare, worn])
	MetaLoop.wear("copper_coil")
	expect(is_equal_approx(MetaLoop.mult("em_range"), 1.0), "a relic taken off stops working")


func _check_ripple() -> void:
	var road := StaticBody3D.new()
	road.name = "RoadAsphalt"
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(20.0, 0.4, 20.0)
	road.add_child(shape)
	road.position.y = -0.2
	add_child(road)
	for kind in WeatherSystem.RAIN_STRENGTH.size():
		if WeatherSystem.RAIN_STRENGTH[kind] >= 0.9:
			WeatherSystem.current = kind
	for i in 3:
		if is_inside_tree():
			await get_tree().physics_frame
	if not is_inside_tree():
		return
	player.global_position = Vector3(0.0, 0.9, 0.0)
	var steps: Node = player._footstep_system
	var cap: int = AudioManager._voice_limit
	AudioManager._voice_limit = 0
	steps.play_step(1, 3.0, 0.0)
	AudioManager._voice_limit = cap
	var rings: MultiMeshInstance3D = _VFX._ripples
	expect(is_instance_valid(rings), "water moves under the sole with every voice taken")
	if is_instance_valid(rings):
		expect(absf(rings._spots[0].y - 0.025) < 0.004, "the ring lies on the road (%.3f)" % rings._spots[0].y)
		expect((rings.material_override as StandardMaterial3D).vertex_color_use_as_albedo, "the ring fades with its colour")


func _check_blackout() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var hands := FirstPersonHandsRig.new()
	add_child(hands)
	hands.setup(player)
	var field := EMAnomalyDirector.new()
	add_child(field)
	field.set_process(false)
	var ash := EmAshMotes.new()
	add_child(ash)
	for i in 4:
		if is_inside_tree():
			await get_tree().process_frame
	if not is_inside_tree():
		return
	player.gameplay_active = true
	var ways := {
		"the switch": func() -> void: player.toggle_flashlight(),
		"an empty battery": func() -> void: player.consume_battery(100000.0),
		"a checkpoint": func() -> void: player.restore_checkpoint_pose({"beam_on": false}),
	}
	for way: String in ways:
		player.battery = player.battery_max
		player._sync_battery_power()
		player.flashlight_enabled = true
		player._beam_ramp = 1.0
		player._apply_flashlight_visuals(true)
		player._publish_flashlight_state()
		field._scan()
		for i in 3:
			if is_inside_tree():
				await get_tree().process_frame
		if not is_inside_tree():
			return
		var before: bool = EMAnomalyDirector.ash_visible and ash._particles.visible and hands._torch_node.visible and hands._rendered_fill > 0.0
		expect(before, "%s: the torch burns, the ash is seen (%s %s %s %.2f)" % [way, EMAnomalyDirector.ash_visible, ash._particles.visible, hands._torch_node.visible, hands._rendered_fill])
		(ways[way] as Callable).call()
		# Not one frame later: here.
		var beam: float = hands._lens_mat.get_shader_parameter(&"beam_intensity")
		var fill: float = hands._body_mat.get_shader_parameter(&"fill")
		var pipe: float = hands._pipe_mat.get_shader_parameter(&"fill")
		expect(is_zero_approx(beam) and is_zero_approx(fill) and is_zero_approx(pipe) and is_zero_approx(hands._beam_ramp), "%s: no light is left on the hands (%.2f %.2f %.2f)" % [way, beam, fill, pipe])
		expect(not hands._torch_node.visible and not hands._cone_mesh.visible, "%s: torch and dust are gone" % way)
		expect(not EMAnomalyDirector.ash_visible and not ash._particles.visible, "%s: the ash is gone" % way)
	PowerGrid.get_district(&"suburbs").stage = DistrictData.Stage.STREETS
	EventBus.district_stage_changed.emit(&"suburbs", DistrictData.Stage.STREETS)
	expect(EMAnomalyDirector.ash_visible, "a lit street shows the ash at once")
	PowerGrid.reset()
	EventBus.district_stage_changed.emit(&"suburbs", DistrictData.Stage.DARK)
	expect(not EMAnomalyDirector.ash_visible and EMAnomalyDirector.strength() == 0.0, "a dead street takes it back at once")
	for node: Node in [ash, field, hands, camera]:
		node.free()


func _check_music() -> void:
	MusicManager._audio_unlocked = true
	var cap: int = AudioManager._voice_limit
	MusicManager.set_mood(MusicManager.Mood.AMBIENT, true, true)
	AudioManager._voice_limit = 0
	MusicManager.enter_boss()
	var refused: AudioStream = MusicManager._active.stream
	for i in 40:
		MusicManager._collect_preloads()
		if is_inside_tree():
			await get_tree().process_frame
	if not is_inside_tree():
		return
	MusicManager._evaluate()
	expect(MusicManager.mood == MusicManager.Mood.BOSS and MusicManager._awaits_voice and MusicManager._active.stream == refused, "the boss waits for a voice")
	AudioManager._voice_limit = cap
	var end := Time.get_ticks_msec() + 6000
	while is_inside_tree() and Time.get_ticks_msec() < end and (MusicManager._awaits_voice or MusicManager._active.stream == refused):
		await get_tree().process_frame
	if not is_inside_tree():
		return
	expect(not MusicManager._awaits_voice and MusicManager._active.stream != refused and MusicManager._active.playing, "and comes in by itself with the first free one")
	MusicManager._boss_active = false


## Every piece of debris in the tree, thrown or resting.
func _pieces() -> int:
	var count := 0
	for pool in get_tree().root.find_children("DestructibleShards*", "Node3D", true, false):
		count += pool.get_child_count()
	return count


func _check_shards() -> void:
	var host := Node3D.new()
	add_child(host)
	var live := 0
	var made := 0
	for k in 20:
		_PROP.spawn(host, k % 4, Vector3(k * 0.5, 0.0, 0.0)).shatter(Vector3.UP)
		live = maxi(live, _PROP.active_shard_count())
		made = maxi(made, _pieces())
	print("[C56_SHARDS] live=%d made=%d" % [live, made])
	expect(live == 24 and made == 24, "twenty breaks in one tick: %d in the air, %d made" % [live, made])
	await get_tree().create_timer(2.8).timeout
	if not is_inside_tree():
		return
	expect(_PROP.active_shard_count() == 0 and _pieces() <= 24, "nothing lies about after 2.8 s (%d, %d)" % [_PROP.active_shard_count(), _pieces()])
	host.free()
	_PROP.clear_shared_cache()


## With a window only: the mirror in the puddles follows a changed light and a still street, and never faster than 20 Hz.
func _check_mirror() -> void:
	SettingsManager.set_graphics_tier(2)
	PowerGrid.get_district(&"suburbs").stage = DistrictData.Stage.STREETS
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var mirror := PlanarPuddleReflection.new()
	add_child(mirror)
	mirror.set_process(false)
	mirror.bind_puddle_material(ShaderMaterial.new())
	mirror._process(0.1)
	expect(_drawn(mirror) == 1, "the mirror wakes in the rain")
	var still := 0
	for tick in 60:  # one second before a camera that does not move
		mirror._process(1.0 / 60.0)
		still += _drawn(mirror)
	expect(still in [2, 3], "a still camera gets a slow mirror (%d a second)" % still)
	var flicker := 0
	for tick in 60:
		EventBus.flashlight_state_changed.emit(tick % 2 == 0)
		mirror._process(1.0 / 60.0)
		flicker += _drawn(mirror)
	expect(flicker > 10 and flicker <= 20, "a flickering light is followed at 20 Hz at most (%d)" % flicker)
	WeatherSystem.current = 0
	mirror._process(1.0)
	expect(_drawn(mirror) == 0, "a dry street has no mirror")
	mirror.free()
	camera.free()
	PowerGrid.reset()


func _drawn(mirror: PlanarPuddleReflection) -> int:
	var asked := int(mirror._vp.render_target_update_mode == SubViewport.UPDATE_ONCE)
	mirror._vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return asked


func _check_kit() -> void:
	for i in 4:
		get_window().size = [Vector2i(800, 360), Vector2i(720, 405)][i % 2]
		LocalizationManager.set_language("en" if i < 2 else "ru", false)
		var bench: Control = _BENCH.new()
		bench.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var layer := CanvasLayer.new()
		layer.add_child(bench)
		add_child(layer)
		bench._switch_tab(2)
		for wait in 4:
			if is_inside_tree():
				await get_tree().process_frame
		if not is_inside_tree():
			return
		var where := "%s %s" % [get_window().size, LocalizationManager.current_lang]
		var drawn := get_window().size.x / get_viewport().get_visible_rect().size.x
		var rail: Rect2 = bench._kit_scroll.get_global_rect()
		for section in 4:
			var jump: Button = bench._kit_panel.find_child("KitJump%d" % section, true, false)
			var box := jump.get_global_transform() * Rect2(Vector2.ZERO, jump.size)
			expect(minf(box.size.x, box.size.y) * drawn >= 48.0 and get_viewport().get_visible_rect().encloses(box), "%s: %s is a full key (%s px)" % [where, jump.text, box.size * drawn])
			var words := jump.get_theme_font(&"font").get_string_size(tr(jump.text), HORIZONTAL_ALIGNMENT_LEFT, -1.0, jump.get_theme_font_size(&"font_size")).x
			expect(words <= jump.size.x, "%s: the word fits its key (%.0f of %.0f)" % [where, words, jump.size.x])
			jump.pressed.emit()
			await get_tree().process_frame
			if not is_inside_tree():
				return
			var head: Control = bench._kit_heads[section]
			expect(head.global_position.y >= rail.position.y - 1.0 and head.global_position.y < rail.end.y, "%s: %s shows its section" % [where, jump.text])
		expect(bench._kit_scroll.scroll_vertical > 0, "%s: the last section is below the first" % where)
		bench._reset_view()
		expect(bench._kit_scroll.scroll_vertical == 0, "%s: opened again, the kit starts at the top" % where)
		layer.free()
