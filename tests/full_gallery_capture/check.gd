extends Node
## Launch directly with --windowed --resolution 1280x720 --rendering-method gl_compatibility.
## Use an empty APPDATA for repeatable profile state.
const Shot := preload("res://scripts/tools/shot_tool.gd")
const Checks := preload("res://scripts/tools/rc16/engine_checks.gd")
const GAME := preload("res://scenes/main_3d.tscn")
const MENU := preload("res://scenes/ui/main_menu.tscn")
const SIZE := Vector2i(1280, 720)
const LIMIT_MS := 40000
const DOCUMENT := "doc_blackout_news"
# Street x/z, yaw and upward pitch in degrees. Landmarks rise north of the grid.
const VIEWS := {
	&"suburbs": Vector4(-7.9, -15.0, 1, 4),
	&"residential": Vector4(6.9, -4.1, 6, 7),
	&"park": Vector4(-16.2, -15.75, -20, 6),
	&"school": Vector4(13.1, -12.0, 6, 5),
	&"hospital": Vector4(-18.0, -23.0, -12, 5),
	&"gas_station": Vector4(-19.0, -20.5, -15, 6),
	&"police": Vector4(-17.0, -24.0, -17, 6),
	&"warehouses": Vector4(17.51, -11.8, 19, 5),
	&"industrial": Vector4(-8.5, -32.5, -6, 7),
	&"substation": Vector4(-19.15, -36.5, -15, 7),
	&"power_station": Vector4(29.35, -31.5, 21, 8),
}
var _spy := Checks.Spy.new()
var _out := OS.get_environment("TLS_GALLERY_OUT_DIR").strip_edges().replace("\\", "/")
var _tree: SceneTree
var _start: int
var _count := 0
var _writer := Thread.new()

func _ready() -> void:
	if not scene_file_path.is_empty():
		get_tree().root.add_child.call_deferred(get_script().new())
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_tree = get_tree()
	_start = Time.get_ticks_msec()
	preload("res://scripts/tools/qa_watchdog.gd").arm(self, "full_gallery_capture", 80000)
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != &"gl_compatibility":
		printerr("GALLERY requires a live GL Compatibility window")
		get_tree().quit(2)
		return
	if _out.is_empty() or not Shot.prepare_dir(_out) or not _protect_profile():
		printerr("GALLERY invalid TLS_GALLERY_OUT_DIR or unprotected profile")
		get_tree().quit(2)
		return
	QaLaunchGuard.qa_launch = true
	OS.add_logger(_spy)
	_run.call_deferred()

func _protect_profile() -> bool:
	if not OS.is_debug_build():
		return false
	if OS.get_environment("TLS_UDG_GUARDED") == "1" or not QaLaunchGuard._owned_snapshot.is_empty():
		return true
	var base := OS.get_user_data_dir()
	var snap := base + QaLaunchGuard.SNAPSHOT_SUFFIX
	if DirAccess.dir_exists_absolute(snap) or not preload("res://scripts/core/qa_launch_guard.gd").snapshot(base, snap, OS.get_process_id()):
		return false
	QaLaunchGuard._owned_snapshot = snap
	return true

func _run() -> void:
	seed(7644)
	AudioServer.set_bus_mute(0, true)
	_tree.root.size = SIZE
	_tree.root.content_scale_size = SIZE
	QualityManager.enabled = false
	# Building each district stalls the main thread. Avoid simulating a burst
	# of catch-up ticks before the next deliberately posed screenshot.
	Engine.max_physics_steps_per_frame = 1
	SettingsManager.set_graphics_tier(0)
	SettingsManager.set_setting("reduce_ui_motion", true)
	await _tree.process_frame
	await _tree.process_frame
	var baseline := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	# Skip expensive intermediate world draws during scene transitions.
	var viewport := _tree.root.get_viewport_rid()
	RenderingServer.viewport_set_update_mode(viewport, RenderingServer.VIEWPORT_UPDATE_DISABLED)
	var complete := await _capture()
	if not _finish_write():
		complete = false
	RenderingServer.viewport_set_update_mode(viewport, RenderingServer.VIEWPORT_UPDATE_ALWAYS)
	GameManager.return_to_menu()
	if _tree.current_scene != null and _tree.current_scene.scene_file_path != Routes.MENU:
		Routes.to_menu()
	await _wait(Routes.MENU)
	await _tree.process_frame
	var delta := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - baseline
	var elapsed := Time.get_ticks_msec() - _start
	OS.remove_logger(_spy)
	print("GALLERY png=%d errors=%d orphan_delta=%d elapsed_ms=%d" % [_count, _spy.seen.size(), delta, elapsed])
	var success := complete and _count == 2 * VIEWS.size() + 6 and _spy.seen.is_empty() and delta == 0 and elapsed < LIMIT_MS
	GameManager.quit_game(0 if success else 1)

func _wait(path: String, id: StringName = &"") -> void:
	while true:
		var scene := _tree.current_scene
		if is_instance_valid(scene) and scene.scene_file_path == path:
			if id == &"":
				return
			var world := scene.get_node_or_null("WorldRuntime")
			if world and world.call("current_district") == id and not world.get("_loading") and GameManager.is_playing() and not _tree.paused:
				return
		await _tree.process_frame

# Keep the authored landmark bearing. If a new block cuts across it, try
# nearby camera positions before drawing either half of the DARK/LIT pair.
func _street_view(id: StringName, player: Node3D) -> Vector4:
	var view: Vector4 = VIEWS[id]
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(id))
	var space := player.get_world_3d().direct_space_state
	var forward := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(view.z))
	var right := forward.cross(Vector3.UP)
	var origin := Vector3(view.x, 1.7, view.y)
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + forward, 1)
	ray.exclude = [(player as CharacterBody3D).get_rid()]
	ray.hit_from_inside = true
	# Batched poles have no individual physics shapes.
	var poles := _tree.current_scene.find_child("StreetlightPolesBatched", true, false) as Node3D
	var spots: Array = poles.get_meta("spots", []) if poles else []
	var best := -1.0
	for shift: float in [0.0, -1.5, 1.5, -3.0, 3.0, -5.0, 5.0]:
		var eye := origin + right * shift
		if absf(eye.x) >= half.x or absf(eye.z) >= half.y:
			continue
		ray.from = eye
		var depth := 16.0
		for side: float in [0.0, -0.22, 0.22]:
			ray.to = eye + (forward + right * side) * 16.0
			var hit := space.intersect_ray(ray)
			if not hit.is_empty():
				depth = minf(depth, eye.distance_to(hit.position))
		for spot: Vector3 in spots:
			var delta := poles.to_global(spot) - eye
			var along := delta.dot(forward)
			if along > 0.0 and along < 9.0 and absf(delta.dot(right)) < maxf(0.9, along * 0.24):
				depth = minf(depth, along)
		if depth > best:
			best = depth
			view.x = eye.x
			view.y = eye.z
		if best >= 12.0:
			break
	return view


func _capture() -> bool:
	if not Shot.apply_locale("en"):
		return false
	Routes.to_menu()
	await _wait(Routes.MENU)
	SaveSystem.mark_onboard_done()
	TutorialSystem.call("_skip_tutorial")
	Routes.start_game()
	var upgrades := FlashlightUpgradeManager.to_dict()
	for i in DistrictManager.DISTRICTS.size():
		var id := StringName(DistrictManager.DISTRICTS[i])
		if i > 0:
			DistrictManager.current_district = String(id)
			EventBus.district_entered.emit(id)
		await _wait(Routes.GAME, id)
		await _tree.physics_frame
		if not is_instance_valid(_tree) or not is_inside_tree():
			return false
		var player := _tree.get_first_node_in_group(&"player") as Node3D
		var camera := _tree.root.get_camera_3d()
		if player == null or camera == null:
			return false
		if i == 0:
			SettingsManager.set_setting("trailer_mode", true)
			# Use the game's wider spill and full brightness for the longer eye-level throw.
			FlashlightUpgradeManager.from_dict({"brightness": FlashlightUpgradeManager.get_max_level(), "angle": 1})
		var view := _street_view(id, player)
		# Keep the skyline above the flashlight pool in the same first-person view.
		var dark_pitch := deg_to_rad(-16.0 if view.w >= 7.0 else -19.0)
		player.global_position = Vector3(view.x, 0.55, view.y)
		player.call("mark_spawn_as_grounded", player.global_position)
		player.set("battery", 100.0)
		player.call("restore_checkpoint_pose", {
			"yaw": deg_to_rad(view.z), "pitch": dark_pitch, "beam_on": true,
		})
		# Snap the independent follow camera before its smoothing crosses other blocks.
		camera.global_position = player.global_position + Vector3.UP * float(camera.get("fps_eye_height"))
		camera.call("set_pitch", dark_pitch)
		# The held torch is camera-relative. Omit its layer while retaining the world spotlight.
		camera.set_cull_mask_value(2, false)
		camera.reset_physics_interpolation()
		var stem := "%02d_%s" % [i + 1, id]
		if PowerGrid.get_stage(id) != DistrictData.Stage.DARK:
			PowerGrid._set_stage_direct(id, DistrictData.Stage.DARK)
		var beam := player.get("flashlight") as SpotLight3D
		if not player.get("flashlight_enabled") or beam == null or not await _save(stem, view, 1, beam):
			return false
		if not is_instance_valid(player) or not is_instance_valid(camera):
			return false
		PowerGrid._set_stage_direct(id, DistrictData.Stage.STREETS)
		player.call("restore_checkpoint_pose", {"yaw": deg_to_rad(view.z), "pitch": deg_to_rad(view.w), "beam_on": false})
		camera.call("set_pitch", deg_to_rad(view.w))
		var lit := await _save(stem + "_lit", view, 2)
		var stage := PowerGrid.get_stage(id)
		PowerGrid._set_stage_direct(id, DistrictData.Stage.DARK)
		if not lit or stage != DistrictData.Stage.STREETS:
			return false
	FlashlightUpgradeManager.from_dict(upgrades)
	SettingsManager.set_setting("trailer_mode", false)
	for id in [&"inventory", &"workbench", &"journal", &"achievements"]:
		if id == &"journal":
			# Load a one-document profile without unlock toasts or album captures.
			var original := ProgressTracker.to_dict()
			var sample := original.duplicate(true)
			sample.docs = [DOCUMENT]
			ProgressTracker.from_dict(sample)
			var captured := await _capture_journal()
			ProgressTracker.from_dict(original)
			if not captured:
				return false
			continue
		UIManager.open(id)
		var key: StringName = &"codex" if id == &"achievements" else id
		var screen := UIManager._cache.get(key) as Control
		if screen == null or not screen.is_visible_in_tree():
			return false
		if key == &"codex" and screen.call("current_tab") != id:
			return false
		if not await _save("sec_" + String(id)):
			return false
		UIManager.back()
		await _tree.process_frame
	GameManager.trigger_death()
	var death := UIManager._cache.get(&"death") as Control
	if death == null or not death.is_visible_in_tree() or not await _save("sec_death"):
		return false
	GameManager.respawn_after_death()
	await _tree.process_frame
	var scene := _tree.current_scene
	if not is_instance_valid(scene):
		return false
	var ending := scene.get_node("EndingScreen")
	ending.call("show_ending", "win")
	return await _save("sec_ending")

func _capture_journal() -> bool:
	UIManager.open(&"journal")
	var codex := UIManager._cache.get(&"codex") as Control
	if codex == null or not codex.is_visible_in_tree() or codex.call("current_tab") != &"journal":
		return false
	var journal: Control = codex.get("_pages")[&"journal"]
	var reader := journal.get("_reader_text") as RichTextLabel
	if journal.get("_selected") != DOCUMENT or reader.text != LocalizationManager.t("DOC_BLACKOUT_NEWS_TEXT"):
		return false
	var saved := await _save("sec_codex")
	var readable := reader.is_visible_in_tree() and reader.get_content_height() <= reader.size.y
	UIManager.back()
	await _tree.process_frame
	return saved and readable

func _save(stem: String, view := Vector4.ZERO, frames := 1, beam: SpotLight3D = null) -> bool:
	if frames == 1:
		# Let the camera or UI settle before the single DARK or secondary draw.
		await _tree.process_frame
		await _tree.process_frame
	var original: Transform3D
	if beam != null:
		# Queue the draw before awaiting frame_pre_draw so UPDATE_ONCE cannot stall.
		RenderingServer.viewport_set_update_mode(_tree.root.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ONCE)
		await RenderingServer.frame_pre_draw
		if not is_inside_tree() or not is_instance_valid(_tree) or not is_instance_valid(beam):
			return false
		var lens := _tree.root.get_camera_3d()
		if not is_instance_valid(lens):
			return false
		var pitch := lens.global_rotation_degrees.x
		if pitch < -21.0 or pitch > -15.0:
			printerr("GALLERY unexpected DARK pitch ", stem, " ", pitch)
			return false
		original = beam.transform
		# Include the tops of the landmarks without aiming the beam above the road.
		var original_fov := lens.fov
		var original_position := lens.global_position
		lens.fov = 108.0 if view.w >= 7.0 else 96.0
		if view == VIEWS[&"hospital"] or view == VIEWS[&"police"]:
			lens.fov = 106.0
		lens.global_position.y = float(lens.get("fps_eye_height"))
		beam.global_transform = lens.global_transform
		beam.reset_physics_interpolation()
		await RenderingServer.frame_post_draw
		if is_inside_tree() and is_instance_valid(lens) and lens.is_inside_tree():
			lens.fov = original_fov
			lens.global_position = original_position
		for frame in range(1, frames):
			RenderingServer.viewport_set_update_mode(_tree.root.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ONCE)
			await RenderingServer.frame_post_draw
	else:
		for frame in frames:
			RenderingServer.viewport_set_update_mode(_tree.root.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ONCE)
			await RenderingServer.frame_post_draw
	if is_instance_valid(beam):
		beam.transform = original
		beam.reset_physics_interpolation()
	if not is_inside_tree():
		return false
	if view != Vector4.ZERO:
		var camera := _tree.root.get_camera_3d()
		if not is_instance_valid(camera) or not camera.is_inside_tree():
			return false
		var pos := camera.global_position
		if not pos.is_finite() or Vector2(pos.x, pos.z).distance_to(Vector2(view.x, view.y)) > 0.25:
			printerr("GALLERY displaced camera ", stem, " ", pos)
			return false
	var image := _tree.root.get_texture().get_image()
	if image == null or image.get_size() != SIZE or not _finish_write():
		printerr("GALLERY failed ", stem)
		return false
	# Encode the detached readback while the next screen loads. Only one
	# writer can be active and the final join is inside the timed interval.
	if _writer.start(_write_png.bind(image, _out.path_join(stem + ".png"))) != OK:
		return false
	print("GALLERY ", stem, " ", Time.get_ticks_msec() - _start)
	await _tree.process_frame
	return true

static func _write_png(image: Image, path: String) -> Error:
	return image.save_png(path)

func _finish_write() -> bool:
	if not _writer.is_started():
		return true
	if _writer.wait_to_finish() != OK:
		return false
	_count += 1
	return true
