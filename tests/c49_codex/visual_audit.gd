extends Node
## Cycle 49 live GL Compatibility visual audit of all 11 districts (DARK + LIT), plus manhole & pole close-ups.
## Run with: --windowed --resolution 1280x720 --rendering-method gl_compatibility
## Set TLS_C49_SHOT_DIR to an output folder outside the repo.

const SIZE := Vector2i(1280, 720)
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

var _out := OS.get_environment("TLS_C49_SHOT_DIR").strip_edges().replace("\\", "/")
var _count := 0


func _ready() -> void:
	if not scene_file_path.is_empty():
		get_tree().root.add_child.call_deferred(get_script().new())
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().create_timer(170.0).timeout.connect(func() -> void:
		printerr("C49_VISUAL_AUDIT timeout")
		get_tree().quit(2))
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		printerr("C49_VISUAL_AUDIT requires windowed mode and TLS_C49_SHOT_DIR")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	QaLaunchGuard.qa_launch = true
	_run.call_deferred()


func _wait_curtain_and_district(id: StringName, timeout_sec: float = 70.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if not is_inside_tree():
			return false
		var tree := get_tree()
		var scene := tree.current_scene
		if is_instance_valid(scene) and scene.scene_file_path == Routes.GAME:
			var world := scene.get_node_or_null("WorldRuntime")
			if (world != null and StringName(world.call("current_district")) == id
					and not bool(world.get("_loading"))
					and GameManager.is_playing()
					and not tree.paused
					and not UIManager.is_boot_curtain_active()):
				return true
		await tree.process_frame
	return false


func _wait_menu(timeout_sec: float = 30.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if not is_inside_tree():
			return false
		var tree := get_tree()
		var scene := tree.current_scene
		if is_instance_valid(scene) and scene.scene_file_path == Routes.MENU:
			return true
		await tree.process_frame
	return false


func _wait_sec(sec: float) -> void:
	if not is_inside_tree():
		return
	await get_tree().create_timer(sec).timeout


func _settle_frames(n: int = 4) -> void:
	for _i in n:
		if not is_inside_tree():
			return
		await get_tree().process_frame
	if not is_inside_tree():
		return
	await RenderingServer.frame_post_draw


func _save(stem: String) -> bool:
	if not is_inside_tree():
		return false
	var img := get_viewport().get_texture().get_image()
	if img == null or img.get_width() < 64:
		printerr("C49_VISUAL_AUDIT null image for ", stem)
		return false
	var err := img.save_png(_out.path_join(stem + ".png"))
	if err != OK:
		printerr("C49_VISUAL_AUDIT save failed ", stem, " err=", err)
		return false
	_count += 1
	print("C49_SHOT ", stem, " ", img.get_size())
	return true


func _pose(player: Node3D, camera: Camera3D, x: float, z: float, yaw_deg: float, pitch_deg: float, beam_on: bool) -> void:
	player.global_position = Vector3(x, 0.55, z)
	player.call("mark_spawn_as_grounded", player.global_position)
	player.set("battery", 100.0)
	player.call("restore_checkpoint_pose", {
		"yaw": deg_to_rad(yaw_deg),
		"pitch": deg_to_rad(pitch_deg),
		"beam_on": beam_on,
	})
	camera.global_position = player.global_position + Vector3.UP * float(camera.get("fps_eye_height"))
	camera.call("set_pitch", deg_to_rad(pitch_deg))
	camera.reset_physics_interpolation()


func _pick_spot(id: StringName, player: Node3D) -> Vector4:
	var view: Vector4 = VIEWS[id]
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(id))
	var space := player.get_world_3d().direct_space_state
	var fwd := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(view.z))
	var right := fwd.cross(Vector3.UP)
	var origin := Vector3(view.x, 1.7, view.y)
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + fwd, 1)
	ray.exclude = [(player as CharacterBody3D).get_rid()]
	ray.hit_from_inside = true
	var best := -1.0
	for shift: float in [0.0, -2.0, 2.0, -4.0, 4.0]:
		var eye := origin + right * shift
		if absf(eye.x) >= half.x or absf(eye.z) >= half.y:
			continue
		ray.from = eye
		var depth := 16.0
		for side: float in [0.0, -0.22, 0.22]:
			ray.to = eye + (fwd + right * side) * 16.0
			var hit := space.intersect_ray(ray)
			if not hit.is_empty():
				depth = minf(depth, eye.distance_to(hit.position))
		if depth > best:
			best = depth
			view.x = eye.x
			view.y = eye.z
		if best >= 12.0:
			break
	return view


func _run() -> void:
	AudioServer.set_bus_mute(0, true)
	var root := get_tree().root
	root.size = SIZE
	root.content_scale_size = SIZE
	QualityManager.enabled = false
	SettingsManager.set_graphics_tier(0)
	SettingsManager.set_setting("reduce_ui_motion", true)
	SaveSystem.mark_onboard_done()
	Routes.to_menu()
	if not await _wait_menu():
		printerr("C49_VISUAL_AUDIT menu failed")
		GameManager.quit_game(1)
		return
	if not is_inside_tree():
		return
	Routes.start_game()
	var ok := true
	for i in DistrictManager.DISTRICTS.size():
		var id := StringName(DistrictManager.DISTRICTS[i])
		if i > 0:
			DistrictManager.current_district = String(id)
			EventBus.district_entered.emit(id)
		if not await _wait_curtain_and_district(id, 75.0 if i == 0 else 45.0):
			printerr("C49_VISUAL_AUDIT district timeout ", id)
			ok = false
			break
		if not is_inside_tree():
			return
		# Allow any crossfade/photo shutter/banner transition to complete cleanly.
		await _wait_sec(1.5)
		if not is_inside_tree():
			return
		var tree := get_tree()
		for creature: Node in tree.get_nodes_in_group(&"enemies"):
			if is_instance_valid(creature):
				creature.process_mode = Node.PROCESS_MODE_DISABLED
		var player := tree.get_first_node_in_group(&"player") as Node3D
		var camera := root.get_camera_3d()
		if player == null or camera == null:
			ok = false
			break
		var view := _pick_spot(id, player)
		var stem := "%02d_%s" % [i + 1, id]
		PowerGrid._set_stage_direct(id, DistrictData.Stage.DARK)
		_pose(player, camera, view.x, view.y, view.z, -8.0, true)
		await _settle_frames(6)
		if not is_inside_tree() or not is_instance_valid(player) or not is_instance_valid(camera):
			return
		ok = _save(stem + "_dark") and ok
		PowerGrid._set_stage_direct(id, DistrictData.Stage.STREETS)
		_pose(player, camera, view.x, view.y, view.z, 2.0, false)
		await _settle_frames(6)
		if not is_inside_tree() or not is_instance_valid(player) or not is_instance_valid(camera):
			return
		ok = _save(stem + "_lit") and ok
		PowerGrid._set_stage_direct(id, DistrictData.Stage.DARK)
	print("C49_VISUAL_AUDIT count=%d ok=%s" % [_count, str(ok)])
	GameManager.quit_game(0 if ok else 1)
