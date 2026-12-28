extends Node
## Run with an empty user profile and -- cold|warm|settings. Continue reuses a saved cold profile.
const FX := preload("res://scripts/effects/vfx_pool.gd")
var mode := "cold"
var stage := 0
var began := 0
var frames := 0
var failed := 0
var preload_id := 0
var intro: Node
var lang := "en"
var last := 0
var longest := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		mode = args[0]
	if args.size() > 1:
		lang = args[1]
	get_window().size = Vector2i(800, 360)
	TutorialSystem.harness = true  # Verifies harness-only Skip button sizing alongside Next.
	LocalizationManager.set_language(lang, false)
	# Keep this runner alive through real scene replacements.
	get_tree().current_scene = null
	Routes.to_menu()

func check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		print("FAIL ", what)

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if began > 0 and stage == 3:
		longest = maxi(longest, now - last)
	last = now
	var scene := get_tree().current_scene
	if scene == null:
		return
	var path := scene.scene_file_path
	match stage:
		0, 2:
			if path != Routes.MENU:
				return
			var ahead := WorldBootstrap._ahead
			if stage == 0 and mode != "cold" and (ahead == null or ahead.scene_status(Routes.GAME) != ResourceLoader.THREAD_LOAD_LOADED):
				return
			if stage == 0 and mode == "settings":
				preload_id = ahead.get_instance_id()
				stage = 1
				Routes.goto(Routes.SETTINGS)
				return
			if stage == 2:
				check(ahead != null and ahead.get_instance_id() == preload_id, "same preload after Back")
			began = now
			stage = 3
			if mode == "continue":
				scene.call("_continue_saved")
			else:
				scene.call("_on_play_pressed")
		1:
			if path == Routes.SETTINGS:
				check(is_instance_valid(WorldBootstrap._ahead) and WorldBootstrap._ahead.get_instance_id() == preload_id, "preload in Settings")
				stage = 2
				scene._back.pressed.emit()
		3:
			if path != Routes.GAME:
				return
			if intro == null and get_tree().has_group(&"onboarding_open"):
				intro = get_tree().get_first_node_in_group(&"onboarding_open")
				check(not TutorialSystem._skip_btn.is_visible_in_tree(), "single Skip at focus")
			if UIManager._boot_manual_release:
				return
			print("REVEAL ", mode, " ms=", now - began, " worst_ms=", longest, " ", scene.get_node("WorldRuntime").get_last_load_stats())
			_check_effects()
			var district: Node = scene.get_node("WorldRuntime")._district_root
			var lamps := get_tree().get_nodes_in_group(&"streetlights").filter(func(n: Node) -> bool: return district.is_ancestor_of(n) and n.has_method(&"is_powered"))
			var relays := district.get_node("Wave2Content").get_children().filter(func(n: Node) -> bool: return n is Wave2Interactable and n.kind == &"relay")
			print("READY lamps=", lamps.size(), " relays=", relays.size())
			check(lamps.size() == 57 and relays.size() == 8, "street ready")
			stage = 4
		4:
			if UIManager.is_boot_curtain_active():
				return
			print("PLAYABLE ", mode, " ms=", now - began)
			_check_effects()
			if mode == "continue":
				check(GameManager.restored_run, "Continue restored save")
				_done()
				return
			if intro == null:
				intro = get_tree().get_first_node_in_group(&"onboarding_open")
			check(is_instance_valid(intro), "onboarding present")
			if intro == null:
				_done()
				return
			check(not TutorialSystem._skip_btn.is_visible_in_tree(), "single Skip on reveal")
			stage = 5
		5:
			frames += 1
			if frames == 2:
				_measure("fresh")
				get_window().size = Vector2i(1200, 540)
			if frames == 5:
				get_window().size = Vector2i(800, 360)
			if frames < 9:
				return
			_measure("resized")
			var env := scene.get_node("WorldEnvSetup")
			var camera := get_viewport().get_camera_3d()
			# Headless skips shader warmup. Exercise both exits with the real paused pool.
			for deadline in [false, true]:
				env.set("_rehearsing", true)
				FX.rehearse(get_tree(), camera)
				check(is_instance_valid(FX._arc) and FX._arc.visible, "arc started")
				if deadline:
					UIManager._boot_env = env
					UIManager._finish_boot_curtain()
				else:
					env.call("_end_rehearsal")
				_check_effects()
			intro._next.pressed.emit()
			stage = 6
		6:
			if get_tree().paused:
				return
			check(SaveSystem.autosave(), "saved D1")
			_done()

func _done() -> void:
	stage = 7
	print("FIRST_FRAME errors=", failed)
	get_tree().quit(int(failed > 0))

func _check_effects() -> void:
	var arc := FX._arc
	if is_instance_valid(arc):
		print("ARC visible=", arc.is_visible_in_tree(), " energy=", arc._light.light_energy)
		check(not arc.visible and not arc.is_processing() and not arc._light.visible and arc._light.light_energy == 0.0, "arc parked")
	for list: Array in FX._bursts.values():
		for burst: Variant in list:
			check(not is_instance_valid(burst) or (burst.parked and not burst.emitting and not burst.visible), "burst parked")
	check(not is_instance_valid(FX._traces) or not FX._traces.visible, "tracer parked")
	check(not is_instance_valid(FX._haze) or not FX._haze.visible, "haze parked")

func _measure(phase: String) -> void:
	check(get_window().size == Vector2i(800, 360), "window size")
	check(intro._skip.is_visible_in_tree() and not TutorialSystem._skip_btn.is_visible_in_tree(), "only onboarding Skip")
	var rects: Array[Rect2] = []
	for button: Button in [intro._skip, intro._next]:
		var rect := button.get_global_rect()
		var ratio := Vector2(get_window().size) / get_viewport().get_visible_rect().size
		rect = Rect2(rect.position * ratio, rect.size * ratio)
		rects.append(rect)
		check(rect.size.y >= 48.0 and Rect2(0, 0, 800, 360).encloses(rect), "height and bounds")
		check(button.autowrap_mode == TextServer.AUTOWRAP_OFF and button.size.x >= button.get_combined_minimum_size().x, "whole words")
	var gap := maxf(rects[1].position.x - rects[0].end.x, rects[1].position.y - rects[0].end.y)
	print("TOUCH ", lang, " ", phase, " ", rects, " gap=", gap)
	check(gap >= 8.0, "button gap")
