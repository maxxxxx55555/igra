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
var _warm: RefCounted
var _curtain: Control
var _bar: ProgressBar
var _held := false
var _deadline_ms := 0
var _warm_view: SubViewport
var _warmed := false
var _quest: QuestTrackerHUD

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -32
	set_process(false)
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
	if scene.scene_file_path == Routes.GAME:
		# The world's _ready/deferred builders now own their textures. Never
		# carry a second district cache into gameplay or back to the menu.
		_release_samples()
	elif not _warmed and _warm == null and scene.scene_file_path == Routes.BOOT:
		if DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_method() == "gl_compatibility":
			_curtain = scene as Control
			_bar = scene.get_node_or_null(^"BootCurtain/Panel/VBox/Bar") as ProgressBar
			_deadline_ms = Time.get_ticks_msec() + 8500
			_warm = _LOADER.new()
			_warm.request_material_samples()
			if is_instance_valid(_curtain) and _curtain.has_method("set_stage"):
				_curtain.set_stage(20.0, "LOADING_STAGE_BOOT")
			set_process(true)

func _process(_delta: float) -> void:
	# Drive real monotonic shader warmup progress without ever snapping to 100%
	# before the MaterialWarmup draw completes. A deadline prevents trapping input.
	if Time.get_ticks_msec() >= _deadline_ms:
		if is_instance_valid(_curtain) and _curtain.has_method("set_stage"):
			_curtain.set_stage(100.0, "LOADING_STAGE_READY")
		_release_samples()
		return
	if is_instance_valid(_warm_view):
		return
	_warm.collect_ready()
	var total := maxi(1, int(_warm.wanted_count()))
	var pending := int(_warm.pending_count())
	var ratio := clampf(float(total - pending) / float(total), 0.0, 1.0)
	if is_instance_valid(_curtain) and _curtain.has_method("set_stage"):
		var stage_key := "LOADING_STAGE_BOOT" if ratio < 0.35 else "LOADING_STAGE_WARMUP"
		_curtain.set_stage(20.0 + ratio * 55.0, stage_key)
	if _warm.has_pending():
		return
	var materials: Array[ShaderMaterial] = _warm.material_samples()
	if materials.is_empty():
		if is_instance_valid(_curtain) and _curtain.has_method("set_stage"):
			_curtain.set_stage(100.0, "LOADING_STAGE_READY")
		_release_samples()
		return
	if is_instance_valid(_curtain) and _curtain.has_method("set_stage"):
		_curtain.set_stage(88.0, "LOADING_STAGE_WARMUP")
	# Loading artwork stays in the main viewport. UPDATE_ONCE submits real
	# surfaces in a separate world even though nobody samples its output.
	_warm_view = SubViewport.new()
	_warm_view.name = "MaterialWarmup"
	_warm_view.size = Vector2i(96, 64)
	_warm_view.world_3d = World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.fog_enabled = true
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_warm_view.world_3d.environment = env
	_warm_view.positional_shadow_atlas_size = 512
	_warm_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 4.0
	_warm_view.add_child(camera)
	var key := DirectionalLight3D.new()
	_warm_view.add_child(key)
	var spot := SpotLight3D.new()
	spot.spot_range = 14.0
	spot.shadow_enabled = int(SettingsManager.get_setting("shadows", 2)) > 0
	_warm_view.add_child(spot)
	var glow := OmniLight3D.new()
	glow.omni_range = 14.0
	glow.light_energy = 0.05
	glow.shadow_enabled = false
	_warm_view.add_child(glow)
	var cube := BoxMesh.new()
	for i in materials.size():
		var item: GeometryInstance3D
		if i < 4 or i == 12:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.use_colors = true
			batch.use_custom_data = true
			batch.mesh = cube
			batch.instance_count = 1
			batch.set_instance_transform(0, Transform3D.IDENTITY)
			batch.set_instance_color(0, Color.WHITE)
			batch.set_instance_custom_data(0, Color(1, 1, 0, 0.5))
			var instanced := MultiMeshInstance3D.new()
			instanced.multimesh = batch
			item = instanced
		else:
			var single := MeshInstance3D.new()
			single.mesh = cube
			item = single
		item.material_override = materials[i]
		item.position = Vector3(float(i % 4) * 1.25 - 1.875, 0.77 if i < 4 else -0.77, -9.0)
		item.rotation.x = 0.2
		_warm_view.add_child(item)
	# Warm StandardMaterial3D PBR variants actually rendered in D1 (vertex-colored bark/props + normal-mapped world triplanar)
	for v in 2:
		var pbr := StandardMaterial3D.new()
		pbr.normal_enabled = true
		pbr.roughness = 0.85
		if v == 0:
			pbr.vertex_color_use_as_albedo = true
			pbr.vertex_color_is_srgb = true
		else:
			pbr.uv1_world_triplanar = true
		var sm := MeshInstance3D.new()
		sm.mesh = cube
		sm.material_override = pbr
		sm.position = Vector3(-0.75 + float(v) * 1.5, 0.0, -9.0)
		_warm_view.add_child(sm)
	add_child(_warm_view)
	RenderingServer.frame_post_draw.connect(_finish_draw, CONNECT_ONE_SHOT)

func _finish_draw() -> void:
	if is_instance_valid(_warm_view):
		_warm_view.queue_free()
		_warm_view = null
		_warmed = true
		set_process(false)
		if is_instance_valid(_curtain) and _curtain.has_method("set_stage"):
			_curtain.set_stage(100.0, "LOADING_STAGE_READY")
		_release_curtain()

func _release_curtain() -> void:
	if _held and is_instance_valid(_curtain) and _curtain.is_inside_tree() and not _curtain.is_queued_for_deletion():
		_curtain.set_process(true)
	_held = false
	_curtain = null
	_bar = null

func _release_samples() -> void:
	set_process(false)
	_release_curtain()
	if is_instance_valid(_warm_view):
		_warm_view.queue_free()
		_warm_view = null
	if _warm != null:
		Routes.retire_preloader(_warm)
		_warm = null

func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_finish_draw):
		RenderingServer.frame_post_draw.disconnect(_finish_draw)
	if _warm != null:
		_warm.clear()
		_warm = null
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