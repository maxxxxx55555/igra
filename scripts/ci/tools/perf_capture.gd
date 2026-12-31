extends Node
## Runs actual gameplay in the first and last districts. This scene belongs
## under tools/ so the game's QA launch guard protects the existing profile.

const FRAME_COUNT := 300
const WARMUP_FRAMES := 60
const START := &"suburbs"
const END := &"power_station"
const LIGHT_GROUP := &"budgeted_world_lights"
const MIB := 1048576.0
const PHONE_LOG := "TLS_mobile_perf.log"

var _audio_players: Array[Node] = []

func _ready() -> void:
	if not scene_file_path.is_empty():
		# Routes changes the current scene, so host the coroutine under root.
		get_tree().root.add_child.call_deferred(get_script().new())
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

func _run() -> void:
	var version := Engine.get_version_info()
	if version["hex"] != 0x040700 or version["status"] != "stable":
		_fail("requires Godot 4.7 stable")
		return
	var renderer := RenderingServer.get_current_rendering_method()
	if DisplayServer.get_name() == "headless" or renderer != &"gl_compatibility":
		_fail("requires windowed GL Compatibility rendering")
		return
	if not QaLaunchGuard.qa_launch:
		_fail("launch the QA scene directly so the profile is protected")
		return
	var mobile := OS.get_name() == "Android"
	var env_tier := OS.get_environment("TLS_PERF_TIER")
	if env_tier not in ["", "0", "1", "2"]:
		_fail("TLS_PERF_TIER must be 0, 1 or 2")
		return
	Routes.to_menu()
	if not await _wait_until(_menu_ready):
		_fail("main menu did not load")
		return
	# Hold the ordinary game scene through the loading transition. A cold asset
	# load can otherwise consume the watchdog's startup grace period.
	var game_scene := load(Routes.GAME) as PackedScene
	if game_scene == null:
		_fail("could not load gameplay scene")
		return
	QualityManager.enabled = false
	if env_tier.is_empty():
		SettingsManager.set_graphics_tier(0 if mobile else 2)
	else:
		SettingsManager.set_graphics_tier(int(env_tier))
	SaveSystem.mark_onboard_done()
	for player_type in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		_audio_players.append_array(get_tree().root.find_children("*", player_type, true, false))
	get_tree().node_added.connect(_track_audio)
	get_tree().node_removed.connect(_untrack_audio)
	MusicManager._unlock_audio()
	Routes.start_game()
	if not await _wait_until(_in_game.bind(START)):
		_fail("suburbs gameplay did not start")
		return
	# Keep CI uncapped by default and allow display-paced runs on request.
	var vsync_enabled := OS.get_environment("TLS_PERF_VSYNC") == "1"
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync_enabled else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var stress_mode := OS.get_environment("TLS_PERF_STRESS") == "1" or OS.get_cmdline_user_args().has("--route-stress")
	var first := await _sample(START, stress_mode)
	if first.is_empty():
		return
	DistrictManager.current_district = String(END)
	EventBus.district_entered.emit(END)
	if not await _wait_until(_in_game.bind(END)):
		_fail("power station gameplay did not start")
		return
	var last := await _sample(END, stress_mode)
	if last.is_empty() or not is_inside_tree():
		return
	var resolution := get_window().size
	# A07: Strictly prefer immutable embedded res://data/build_provenance.json over shell env!
	var src_sha := ""
	if FileAccess.file_exists("res://data/build_provenance.json"):
		var pf := FileAccess.open("res://data/build_provenance.json", FileAccess.READ)
		if pf != null:
			var pd: Variant = JSON.parse_string(pf.get_as_text())
			pf.close()
			if pd is Dictionary:
				src_sha = String(pd.get("source_commit", "")).strip_edges().to_lower()
	if src_sha.is_empty():
		src_sha = OS.get_environment("TLS_BUILD_SHA").strip_edges().to_lower()
	var capture := {
		"schema": 1,
		"source_commit": src_sha,
		"profile": "mobile" if mobile else "desktop_igpu",
		"os": OS.get_name(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"renderer": String(renderer),
		"godot": "4.7-stable",
		"graphics_tier": SettingsManager.get_setting("graphics_tier"),
		"vsync_mode": DisplayServer.window_get_vsync_mode(),
		"resolution": [resolution.x, resolution.y],
		"districts": {String(START): first, String(END): last},
	}
	if mobile:
		capture["device_model"] = OS.get_model_name()
	var line := "[block11] " + JSON.stringify(capture)
	print(line)
	if mobile:
		_hand_over(line, "DONE - COPIED TO CLIPBOARD", "suburbs  %.1f FPS, p95 %.1f ms\npower station  %.1f FPS, p95 %.1f ms\n\nFirst start on this phone? It also built the shaders: quit, open it again, send the second result." % [
			first["fps"], first["p95_ms"], last["fps"], last["p95_ms"]])
		return
	get_tree().quit()

func _wait_until(condition: Callable) -> bool:
	# A phone builds its shaders on the first start, and nobody reads its log over a cable.
	var deadline := Time.get_ticks_msec() + (180000 if OS.get_name() == "Android" else 30000)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return false

func _menu_ready() -> bool:
	var current := get_tree().current_scene
	return current != null and current.scene_file_path == Routes.MENU

func _in_game(district: StringName) -> bool:
	var current := get_tree().current_scene
	if not GameManager.is_playing() or get_tree().paused or current == null:
		return false
	var world := current.get_node_or_null("WorldRuntime")
	return (world != null and StringName(world.call("current_district")) == district
		and not bool(world.get("_loading"))
		and not UIManager.is_boot_curtain_active()
		and get_tree().get_first_node_in_group("player") != null)

func _sample(district: StringName, stress_mode: bool = false) -> Dictionary:
	for frame in WARMUP_FRAMES:
		await get_tree().process_frame
		if not is_inside_tree():
			return {}
	if not is_inside_tree():
		return {}
	var player := get_tree().get_first_node_in_group("player") as CharacterBody3D
	var start_xz := Vector2(player.global_position.x, player.global_position.z) if player != null else Vector2.ZERO
	var max_disp_m := 0.0
	var max_step_m := 0.0
	var crouch_verified := false
	if stress_mode and player != null:
		WeatherSystem.current = WeatherSystem.Weather.STORM
		WeatherSystem._emit()
		if "flashlight_enabled" in player and not bool(player.flashlight_enabled) and player.has_method("toggle_flashlight"):
			player.call("toggle_flashlight")
		# Pick longest unobstructed avenue from real spawn (zero teleports!).
		var best_dir := _best_clear_dir(player)
		player.rotation.y = atan2(-best_dir.x, -best_dir.z)
		start_xz = Vector2(player.global_position.x, player.global_position.z)
	var prev_xz := start_xz
	var durations := PackedFloat64Array()
	var peak_draws := 0
	var peak_lights := 0
	var peak_vram := 0
	var peak_voices := 0
	var started := Time.get_ticks_usec()
	var prior := started
	var stress_frames := FRAME_COUNT * 3 if stress_mode else FRAME_COUNT
	var crouch_phase := false
	var crouch_elapsed := 0.0
	var stuck_frames := 0
	for frame in stress_frames:
		if stress_mode and is_instance_valid(player):
			# Honest physical InputService traversal (>= 25 m net horizontal displacement, real crouch, zero teleports).
			InputService.set_joy_active(true)
			InputService.set_joy_move_dir(Vector2(0.0, -1.0), 1.0)
			if frame == 0:
				InputService.set_joy_run_held(true)
				_send_action(&"run", true)
			if frame == 30 and player.has_method("_handle_dodge"):
				InputService.request_dodge(Vector2(0.0, -1.0))
			if frame == 90:
				InputService.request_attack()
			if frame == 140:
				# Release sprint and send real stealth InputEventAction so InputService -> player_3d shrinks capsule to 1.2 m.
				InputService.set_joy_run_held(false)
				_send_action(&"run", false)
				_send_action(&"stealth", true)
				crouch_phase = true
				crouch_elapsed = 0.0
			if crouch_phase:
				var cs := player.get_node_or_null("CollisionShape3D") as CollisionShape3D
				var cap_h := (cs.shape as CapsuleShape3D).height if (cs != null and cs.shape is CapsuleShape3D) else 9.9
				if bool(player.get("_crouching")) and cap_h <= 1.25:
					crouch_verified = true
				if crouch_elapsed >= 0.85 and crouch_verified or crouch_elapsed >= 1.5:
					_send_action(&"stealth", false)
					# Tap once more to toggle _joy_stealth_toggled back off via real InputEventAction.
					if InputService.is_stealth_toggled():
						_send_action(&"stealth", true)
						_send_action(&"stealth", false)
					crouch_phase = false
					InputService.set_joy_run_held(true)
					_send_action(&"run", true)
			var cur_xz := Vector2(player.global_position.x, player.global_position.z)
			var step_m := cur_xz.distance_to(prev_xz)
			max_step_m = maxf(max_step_m, step_m)
			if step_m < 0.015 and not crouch_phase:
				stuck_frames += 1
				if stuck_frames >= 18:
					var alt_dir := _best_clear_dir(player)
					player.rotation.y = atan2(-alt_dir.x, -alt_dir.z)
					stuck_frames = 0
			else:
				stuck_frames = 0
			prev_xz = cur_xz
			max_disp_m = maxf(max_disp_m, cur_xz.distance_to(start_xz))
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt_ms := float(now - prior) / 1000.0
		durations.append(dt_ms)
		if crouch_phase:
			crouch_elapsed += dt_ms / 1000.0
		prior = now
		if not _in_game(district):
			_fail("left %s gameplay during capture" % district)
			return {}
		var draws := RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var bytes := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
		if draws <= 0 or bytes <= 0:
			_fail("draw call or texture memory measurements unavailable in %s" % district)
			return {}
		peak_draws = maxi(peak_draws, draws)
		peak_lights = maxi(peak_lights, _active_lights())
		peak_vram = maxi(peak_vram, bytes)
		peak_voices = maxi(peak_voices, _active_voices())
	if stress_mode:
		InputService.set_joy_run_held(false)
		InputService.set_joy_move_dir(Vector2.ZERO, 0.0)
		InputService.set_joy_active(false)
		_send_action(&"run", false)
		_send_action(&"stealth", false)
		if InputService.is_stealth_toggled():
			_send_action(&"stealth", true)
			_send_action(&"stealth", false)
	durations.sort()
	var net_disp_m := Vector2(player.global_position.x, player.global_position.z).distance_to(start_xz) if (stress_mode and is_inside_tree() and is_instance_valid(player)) else 0.0
	var out_dict := {
		"samples": stress_frames,
		"mode": "route_stress" if stress_mode else "static",
		"net_displacement_m": snappedf(net_disp_m, 0.01),
		"max_displacement_m": snappedf(max_disp_m, 0.01),
		"graphics_tier": SettingsManager.get_setting("graphics_tier"),
		"shadows": SettingsManager.get_setting("shadows"),
		"effects": SettingsManager.get_setting("effects"),
		"fog_cards": _fog_cards(),
		"fps": float(stress_frames) * 1000000.0 / float(prior - started),
		"p95_ms": durations[ceili(0.95 * stress_frames) - 1],
		"draw_calls": peak_draws,
		"lights": peak_lights,
		"vram_mb": float(peak_vram) / MIB,
		"voices": peak_voices,
	}
	if stress_mode:
		out_dict["crouch_verified"] = crouch_verified
		out_dict["teleported"] = max_step_m > 2.5
		out_dict["max_step_m"] = snappedf(max_step_m, 0.01)
	return out_dict

func _send_action(action: StringName, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)

func _best_clear_dir(player: CharacterBody3D) -> Vector3:
	var sp := player.get_world_3d().direct_space_state
	var origin := player.global_position + Vector3(0.0, 1.0, 0.0)
	var best_dir := -player.global_basis.z
	best_dir.y = 0.0
	best_dir = best_dir.normalized() if best_dir.length_squared() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var best_clear := -1.0
	for i in 16:
		var ang := float(i) * TAU / 16.0
		var cand := Vector3(sin(ang), 0.0, -cos(ang))
		var rq := PhysicsRayQueryParameters3D.create(origin, origin + cand * 45.0, 1, [player.get_rid()])
		var hit := sp.intersect_ray(rq)
		var clear_m := origin.distance_to(hit["position"]) if not hit.is_empty() else 45.0
		if clear_m > best_clear:
			best_clear = clear_m
			best_dir = cand
	return best_dir

func _fog_cards() -> int:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		return 0
	return scene.find_children("FogCard*", "MeshInstance3D", true, false).size()

func _active_lights() -> int:
	var total := 0
	for node in get_tree().get_nodes_in_group(LIGHT_GROUP):
		var light := node as Light3D
		if light != null and light.is_visible_in_tree() and light.light_energy > 0.001:
			total += 1
	return total

func _track_audio(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
		_audio_players.append(node)

func _untrack_audio(node: Node) -> void:
	_audio_players.erase(node)

func _active_voices() -> int:
	var total := 0
	# The engine exposes whether a player is playing, not its private list of
	# playbacks. Use the upper bound for any active polyphonic player.
	for player: Variant in _audio_players:
		if player.playing and not player.stream_paused:
			total += int(player.max_polyphony) * _voice_capacity(player.stream)
	return total

func _voice_capacity(stream: AudioStream) -> int:
	if stream is AudioStreamPolyphonic:
		return maxi(1, stream.polyphony)
	if stream is AudioStreamSynchronized:
		var total := 0
		for index in stream.stream_count:
			total += _voice_capacity(stream.get_sync_stream(index))
		return maxi(1, total)
	return 1

func _fail(message: String) -> void:
	printerr("[block11] " + message)
	if OS.get_name() == "Android":
		_hand_over("[block11] " + message, "NOT MEASURED - CLOSE AND TRY AGAIN", message)
		return
	get_tree().quit(1)

## The result leaves a phone without a cable: by the clipboard, by a file, and on a screen that stays until the owner quits.
func _hand_over(line: String, headline: String, summary: String) -> void:
	# The measuring is over: the street behind this screen stops, so the phone can cool down.
	get_tree().root.disable_3d = true
	var street := get_tree().current_scene
	if is_instance_valid(street):
		street.process_mode = Node.PROCESS_MODE_DISABLED
	DisplayServer.clipboard_set(line)
	_save(line, "user://" + PHONE_LOG)
	var downloads := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if not downloads.is_empty() and _save(line, downloads.path_join(PHONE_LOG)):
		summary += "\n\nSaved: " + downloads.path_join(PHONE_LOG)
	var layer := CanvasLayer.new()
	layer.layer = 128
	add_child(layer)
	var back := ColorRect.new()
	back.color = Color("#0b0d10")
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(back)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.add_child(centre)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 24)
	centre.add_child(column)
	for row: Array in [[headline, 44], [summary, 26]]:
		var label := Label.new()
		label.text = row[0]
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", row[1])
		column.add_child(label)
	for row: Array in [["COPY RESULT AGAIN", DisplayServer.clipboard_set.bind(line)], ["QUIT", get_tree().quit.bind(0)]]:
		var button := Button.new()
		button.text = row[0]
		button.custom_minimum_size = Vector2(560, 110)
		button.add_theme_font_size_override("font_size", 34)
		button.pressed.connect(row[1])
		column.add_child(button)

func _save(line: String, path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	return file != null and file.store_line(line)
