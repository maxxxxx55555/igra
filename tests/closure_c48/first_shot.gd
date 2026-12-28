extends Node
## A shot and a burning bottle open the dark edge of the torch beam in the first picture that shows them, not in the second.
## Run on an empty disposable APPDATA. In a window it also reads the picture itself; TLS_SHOT_OUT names a folder to keep it in.

var checks := 0
var failures := 0
var film: CanvasLayer
var live := DisplayServer.get_name() != "headless"
var _job := Callable()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000  # The overlay has had its turn: no shot can come later in a frame.
	get_tree().create_timer(120.0).timeout.connect(get_tree().quit.bind(1))  # A script error ends _run without a verdict.
	# Keep this runner alive through the real scene changes.
	get_tree().current_scene = null
	_run.call_deferred()


func _process(_delta: float) -> void:
	if _job.is_valid():
		var job := _job
		_job = Callable()
		job.call()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _until(ready_now: Callable, sec: float) -> bool:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while not ready_now.call():
		if Time.get_ticks_msec() > end:
			return false
		await get_tree().process_frame
	return true


## The strongest dark edge in the two passes that draw it.
func _dim() -> float:
	var most := 0.0
	for pass_rect: ColorRect in [film._vignette, film._grade]:
		var mat := pass_rect.material as ShaderMaterial
		if mat == null:
			continue
		var raw: Variant = mat.get_shader_parameter(&"torch_dim")
		if raw != null:
			most = maxf(most, float(raw))
	return most


## Calls back when the running frame is on the screen; without a screen, when its nodes are done.
func _after_picture(then: Callable) -> void:
	if live:
		RenderingServer.frame_post_draw.connect(then, CONNECT_ONE_SHOT)
	else:
		then.call_deferred()


## The mean light of the road where the dark edge lies, just under the beam, 0 to 255. No gun, hand or slot is there.
func _edge_light(tag: String) -> float:
	var shot := get_viewport().get_texture().get_image()
	var out := OS.get_environment("TLS_SHOT_OUT")
	if out != "":
		shot.save_png(out.path_join(tag + ".png"))
	var size := shot.get_size()
	var sum := 0.0
	var seen := 0
	for y in range(int(size.y * 0.74), int(size.y * 0.86), 4):
		for x in range(int(size.x * 0.40), int(size.x * 0.60), 4):
			sum += shot.get_pixel(x, y).get_luminance() * 255.0
			seen += 1
	return sum / seen


func _run() -> void:
	var tree := get_tree()
	SaveSystem.mark_onboard_done()
	QualityManager.enabled = false
	SettingsManager.set_graphics_tier(2)
	Routes.to_menu()
	var in_menu := func() -> bool: return is_instance_valid(tree.current_scene) and tree.current_scene.scene_file_path == Routes.MENU
	_check(await _until(in_menu, 30.0), "the menu opens")
	Routes.start_game()
	var in_street := func() -> bool: return is_instance_valid(tree.current_scene) and tree.current_scene.scene_file_path == Routes.GAME \
			and GameManager.is_playing() and not UIManager.is_boot_curtain_active()
	_check(await _until(in_street, 60.0), "the street opens")
	if not is_inside_tree() or not is_instance_valid(tree) or not is_instance_valid(tree.current_scene):
		return
	var street := tree.current_scene
	film = street.get_node("PostProcessOverlay")
	for creature: Node in tree.get_nodes_in_group(&"enemies"):
		creature.process_mode = Node.PROCESS_MODE_DISABLED
	var player := tree.get_first_node_in_group(&"player")
	var guns := player.get_node("WeaponManager") as WeaponManager
	guns.unlock(&"rifle")
	guns.equip(&"rifle")
	if not player.flashlight_enabled:
		InputService.request_flashlight()
	await tree.create_timer(1.5).timeout
	var gun := guns.get_current_weapon()
	_check(is_zero_approx(_dim()), "no legacy black donut edge before the shot: %.3f" % _dim())
	var before := -1.0
	if live:
		await RenderingServer.frame_post_draw
		before = _edge_light("0_before")
	var had := gun.current_ammo
	var shot := {}
	_job = func() -> void:
		shot.fired = guns.fire()
		_after_picture(func() -> void:
			shot.dim = _dim()
			if live:
				shot.light = _edge_light("1_first_picture"))
	_check(await _until(func() -> bool: return shot.has("light" if live else "dim"), 5.0), "the shot was drawn")
	_check(shot.get("fired", false) and had == 30 and gun.current_ammo == 29, "the weapon manager fired, %d to %d" % [had, gun.current_ammo])
	_check(is_zero_approx(shot.get("dim", 1.0)), "no dark edge in the first picture of a shot: torch_dim %.3f" % shot.get("dim", 1.0))
	if live:
		_check(shot.light > before * 1.5 and shot.light > before + 4.0, "the first picture shows the lit street: %.1f, before %.1f" % [shot.light, before])
	# G8-P2-01: Sample Frame 1, peak (+2), mid-decay (+6), and post-expiry (+18) proving zero black donut throughout.
	for step_frames: int in [2, 4, 12]:
		for _f in step_frames:
			if not is_inside_tree():
				return
			await tree.process_frame
		_check(is_zero_approx(_dim()), "no black donut edge after +%d frames: torch_dim %.3f" % [step_frames, _dim()])
	var fire := {}
	var lit := func(node: Node) -> void:
		if node is Light3D and node.is_in_group(&"open_fire") and not fire.has("seen"):
			fire.seen = true
			_after_picture(func() -> void: fire.dim = _dim())
	tree.node_added.connect(lit)
	_check(player._throw_tactical_item(&"molotov"), "a bottle is thrown")
	_check(await _until(func() -> bool: return fire.has("dim"), 5.0), "it burns")
	_check(is_zero_approx(fire.get("dim", 1.0)), "no dark edge in the first picture of a fire: torch_dim %.3f" % fire.get("dim", 1.0))
	tree.node_added.disconnect(lit)
	print("FIRST_SHOT failures=%d checks=%d first=%s fire=%s before=%.1f" % [failures, checks, shot, fire, before])
	GameManager.quit_game(0 if failures == 0 else 1)
