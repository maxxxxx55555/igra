extends Node

## P0 (EMISSIVE FIX wave): this used to also spawn a "Windows" node running
## scripts/world/emissive_windows.gd, whose populate() searched its own
## subtree for wall MeshInstance3D children to project window quads onto.
## That subtree was always empty - not because of a wrong search path, but
## because no script anywhere in the project spawns wall/building geometry
## (CityStreetProps.make_wall_mesh() exists but is never called). The
## dynamic node did nothing in every district, every session. Real window
## lighting was already delivered a different way: each district .tscn
## hand-wires its own MultiMeshInstance3D running scripts/visual/
## emissive_windows.gd, which builds a self-contained lit/dark window grid
## in _ready() with no dependency on wall geometry. Deleted the dead
## duplicate instead of inventing wall-tagging for meshes that don't exist.
const _LOADER := preload("res://scripts/world/district_preloader.gd")
## What the first street shows, the dearest first: whether many are drawn at once, and the shader or the switches of a plain material.
const LOOKS := "res://data/first_looks.json"
## The boot picture stays no longer than this for them. The menu does the rest, one at a time, while nobody touches it.
const BOOT_MS := 2500
const HUSH_MS := 350
## What the first street reads from disk besides the scene of the run.
const FILES := "res://data/first_files.json"
const BREATH := 3
var _curtain: Control
var _bench: SubViewport
var _pieces: Array[Node] = []
var _looks: Array = []
var _built: Array[Material] = []  # a program lives as long as a material that uses it
var _deadline_ms := 0
var _touched_ms := 0
var _breath := 0
var _quest: QuestTrackerHUD
## The scene of the run, read before anybody asks for it: its scripts behind the boot picture, the rest on the loader thread while the menu
## is up. The loading screen takes it over with take_ahead(), at whatever step it is.
var _ahead: RefCounted
## The files of the first street, read one after the other once that scene is on its way and let go when the loading picture is gone.
var _shelf: RefCounted
var _files: Array = []
var _arrived := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -32
	set_process(false)
	set_process_input(false)
	call_deferred("_wire_all")
	call_deferred("_bind_bootstrap")

func _bind_bootstrap() -> void:
	if not is_inside_tree():
		return
	var quest_hits := UIManager.find_children("QuestHUD", "", true, false)
	_quest = quest_hits[0] as QuestTrackerHUD if not quest_hits.is_empty() else null
	if is_instance_valid(_quest):
		_quest.visibility_changed.connect(_guard_quest)
	Routes.route_changed.connect(_route_changing)
	get_tree().scene_changed.connect(_scene_ready)
	_scene_ready()

## The objective is an autoload overlay: it can outlive the map between
## start_new_game() and the first frame of the 3D scene.
func hud_can_draw() -> bool:
	var tree := get_tree()
	if tree == null or tree.paused or not GameManager.is_playing() or Routes.is_changing():
		return false
	var scene := tree.current_scene
	return is_instance_valid(scene) and not scene.scene_file_path.begins_with("res://scenes/ui/") \
		and not UIManager.is_hud_blocked() and not tree.has_group(&"onboarding_open")

func _guard_quest() -> void:
	if is_instance_valid(_quest) and _quest.visible and not hud_can_draw():
		_quest.hide()

func _route_changing(_path: String) -> void:
	_guard_quest()

func _scene_ready() -> void:
	_guard_quest()
	var scene := get_tree().current_scene
	if scene == null:
		return
	var menu := scene.scene_file_path in [Routes.MENU, Routes.SETTINGS, Routes.CREDITS, Routes.DIFFICULTY]
	_arrived = not menu and scene.scene_file_path not in [Routes.BOOT, Routes.LOADING]
	if menu or scene.scene_file_path == Routes.BOOT:
		_begin_ahead()
	elif scene.scene_file_path != Routes.LOADING:
		_drop_ahead()
		_files.clear()
	if scene.scene_file_path == Routes.BOOT and _open_bench():
		_curtain = scene as Control
		_deadline_ms = Time.get_ticks_msec() + BOOT_MS
		_curtain.set_stage(20.0, "LOADING_STAGE_WARMUP")
	elif menu:
		_open_bench()
	else:
		_close_bench()

func _begin_ahead() -> void:
	if _ahead != null or OS.get_name() == "Web":
		return
	_ahead = _LOADER.new()
	if _ahead.begin_scene_preload(Routes.GAME):
		get_tree().process_frame.connect(_step_ahead)
	else:
		_ahead = null


func _step_ahead() -> void:
	# A step is one script or a few: the big ones stop the boot picture, and only the small ones are left for the menu.
	if float(_ahead.step_scene_preload(4.0)) >= 1.0:
		get_tree().process_frame.disconnect(_step_ahead)
		if not _ahead.finish_scene_request(Routes.GAME):
			_ahead = null
		if _shelf == null:
			_shelf = _LOADER.new()
			_files = (load(FILES) as JSON).data.duplicate()
			get_tree().process_frame.connect(_step_shelf)


func _step_shelf() -> void:
	_shelf.collect_ready()
	if _shelf.has_pending():
		return
	if not _files.is_empty():
		_shelf.keep(_files.pop_front())
	elif _arrived and not UIManager.is_boot_curtain_active():
		_clear_shelf()


func _clear_shelf() -> void:
	if _shelf == null:
		return
	get_tree().process_frame.disconnect(_step_shelf)
	_shelf.clear()
	_shelf = null


func take_ahead() -> RefCounted:
	var loader := _ahead
	_ahead = null
	if get_tree().process_frame.is_connected(_step_ahead):
		get_tree().process_frame.disconnect(_step_ahead)
	return loader


func _drop_ahead() -> void:
	var late := take_ahead()
	if late != null:
		Routes.retire_preloader(late)


## A material is built by the driver when it is drawn for the first time, and the picture stands still for it. The first street has seventy.
## Each is drawn here once in the light of that street (scripts/world_env_setup.gd), in the beam of a torch and out of it.
func _open_bench() -> bool:
	if _bench != null or DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return false
	if _built.is_empty():
		_looks = (load(LOOKS) as JSON).data.duplicate()
	if _looks.is_empty():
		return false
	_bench = SubViewport.new()
	_bench.name = "MaterialWarmup"
	_bench.size = Vector2i(96, 64)
	_bench.positional_shadow_atlas_size = 512
	_bench.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_bench.world_3d = World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.fog_enabled = true
	env.glow_enabled = int(SettingsManager.get_setting("effects", 2)) > 0  # tones the picture afterwards instead of in every material
	_bench.world_3d.environment = env
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 4.0
	_bench.add_child(camera)
	var glow := OmniLight3D.new()
	glow.omni_range = 40.0
	_bench.add_child(glow)
	var lamp := SpotLight3D.new()
	lamp.spot_range = 40.0
	lamp.spot_angle = 60.0
	_bench.add_child(lamp)
	if int(SettingsManager.get_setting("shadows", 2)) > 0:
		var torch := SpotLight3D.new()
		torch.position = Vector3(-1.5, 0.0, -7.0)
		torch.spot_range = 2.5
		torch.spot_angle = 20.0
		torch.shadow_enabled = true
		_bench.add_child(torch)
	add_child(_bench)
	set_process(true)
	set_process_input(true)
	return true


func _input(_event: InputEvent) -> void:
	_touched_ms = Time.get_ticks_msec()


func _process(_delta: float) -> void:
	if is_instance_valid(_curtain):
		var done := _looks.is_empty() or Time.get_ticks_msec() >= _deadline_ms
		_curtain.set_stage(100.0 if done else 20.0 + 78.0 * _built.size() / (_built.size() + _looks.size()), "LOADING_STAGE_READY" if done else "LOADING_STAGE_WARMUP")
		if done:
			_curtain = null
	elif Time.get_ticks_msec() - _touched_ms < HUSH_MS:
		return
	else:
		_breath = (_breath + 1) % BREATH
		if _breath > 0:
			return
	for piece in _pieces:
		piece.queue_free()
	_pieces.clear()
	if _looks.is_empty():
		_close_bench()
		return
	var look: Array = _looks.pop_front()
	var material := _material_of(look[1])
	if material == null:
		return
	_built.append(material)
	for x: float in [-1.5, 1.5]:
		var piece: GeometryInstance3D
		if int(look[0]) == 1:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.use_colors = true
			batch.use_custom_data = true
			batch.mesh = BoxMesh.new()
			batch.instance_count = 1
			batch.set_instance_transform(0, Transform3D.IDENTITY)
			piece = MultiMeshInstance3D.new()
			(piece as MultiMeshInstance3D).multimesh = batch
		else:
			piece = MeshInstance3D.new()
			(piece as MeshInstance3D).mesh = BoxMesh.new()
		piece.material_override = material
		piece.position = Vector3(x, 0.0, -9.0)
		_bench.add_child(piece)
		_pieces.append(piece)
	_bench.render_target_update_mode = SubViewport.UPDATE_ONCE


func _material_of(what: Variant) -> Material:
	if what is String:
		var made := ShaderMaterial.new()
		made.shader = load(what) as Shader
		return made if made.shader != null else null
	var plain := StandardMaterial3D.new()
	for switch: String in what:
		plain.set(switch, what[switch])
	return plain


func _close_bench() -> void:
	set_process(false)
	set_process_input(false)
	_curtain = null
	_pieces.clear()
	if is_instance_valid(_bench):
		_bench.queue_free()
	_bench = null


func _exit_tree() -> void:
	if _ahead != null:
		take_ahead().clear()
	_clear_shelf()
	_built.clear()
	_quest = null


func _wire_all() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var districts: Array[Node] = []
	for d in get_tree().get_nodes_in_group(&"district"):
		districts.append(d)
	var root: Node = get_tree().current_scene
	if root != null and not root.is_queued_for_deletion():
		_collect(root, districts)
	for d in districts:
		if is_instance_valid(d) and d.is_inside_tree() and not d.is_queued_for_deletion():
			_wire(d)

func _collect(n: Node, out: Array[Node]) -> void:
	if n.is_in_group(&"district") or String(n.name).begins_with("district_"):
		if not out.has(n):
			out.append(n)
	for c in n.get_children():
		_collect(c, out)

func _wire(d: Node) -> void:
	var sb: Node = _find(d, &"StreetBuilder")
	if sb == null:
		return
	if _find(d, &"Props") == null:
		var ps: Script = load("res://scripts/world/street_props.gd")
		var props: Node = ps.new()
		props.name = "Props"
		props.set("street_builder_path", sb.get_path())
		d.add_child(props)
	if _find(d, &"Grading") == null:
		var gs: Script = load("res://scripts/world/district_grading.gd")
		var grading: Node = gs.new()
		grading.name = "Grading"
		grading.set("district_root_path", d.get_path())
		d.add_child(grading)

func _find(n: Node, nm: StringName) -> Node:
	for c in n.get_children():
		if c.name == nm:
			return c
	return null