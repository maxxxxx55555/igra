extends SceneTree
## Headless automated verification suite for Pack 2A + Pack 2A Extra.
## Run: godot --headless --path . --script res://scripts/tools/_pack2a_verify.gd

var _fails: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)
		push_error("PACK2A_VERIFY FAIL: " + msg)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	# 1. Verify all new PBR / item / FX / UI textures exist on disk
	var required_res: Array[String] = [
		"res://assets/textures/items/rag_cloth.webp",
		"res://assets/textures/pbr/organic_wet_albedo.webp",
		"res://assets/textures/pbr/organic_wet_normal.webp",
		"res://assets/textures/pbr/organic_wet_rough.webp",
		"res://assets/textures/fx/flashlight_cookie_256.webp",
		"res://assets/audio/sfx/interact/sfx_manhole_knock_metal.ogg",
		"res://assets/audio/sfx/interact/sfx_manhole_burst_open.ogg",
		"res://assets/audio/sfx/interact/sfx_rag_wipe_glass.ogg",
	]
	for p: String in required_res:
		_assert(ResourceLoader.exists(p), "Missing required resource: " + p)

	# 2. Verify RainLens shader & wetness/wipe setters
	var rl_script := load("res://scripts/effects/rain_lens.gd") as Script
	_assert(rl_script != null, "Failed to load rain_lens.gd")
	var rl := ColorRect.new()
	rl.set_script(rl_script)
	root.add_child(rl)
	rl.call("set_lens_wetness", 0.65)
	rl.call("set_wipe_state", true, 0.5)
	_assert(rl.material is ShaderMaterial, "RainLens missing ShaderMaterial")

	# 3. Verify RainLensWipeDirector wetness & wipe trigger
	var wd_script := load("res://scripts/overhaul/RainLensWipeDirector.gd") as Script
	_assert(wd_script != null, "Failed to load RainLensWipeDirector.gd")
	var wd: Node = wd_script.new()
	root.add_child(wd)
	wd.set("wetness", 0.55)
	var wiped: bool = bool(wd.call("try_wipe_lens"))
	_assert(wiped, "RainLensWipeDirector.try_wipe_lens() failed with rag_count=1 and wetness=0.55")

	# 4. Verify ManholeAmbushDirector registration & state tracking
	var ma_script := load("res://scripts/overhaul/ManholeAmbushDirector.gd") as Script
	_assert(ma_script != null, "Failed to load ManholeAmbushDirector.gd")
	var ma: Node = ma_script.new()
	root.add_child(ma)
	var dummy_mh := Node3D.new()
	dummy_mh.name = "Manhole1"
	root.add_child(dummy_mh)
	ma.call("register_manhole", dummy_mh)
	_assert(int(ma.call("get_manhole_state", dummy_mh)) == 0, "ManholeAmbushDirector initial state != 0")

	# 5. Verify FirstPersonHandsRig setup & wipe trigger
	var fr_script := load("res://scripts/overhaul/FirstPersonHandsRig.gd") as Script
	_assert(fr_script != null, "Failed to load FirstPersonHandsRig.gd")
	var fr: Node3D = fr_script.new()
	var dummy_p := Node3D.new()
	root.add_child(dummy_p)
	dummy_p.add_child(fr)
	fr.call("setup", dummy_p)
	fr.call("trigger_rag_wipe", 0.5)
	_assert(fr.get_node_or_null("HeldFlashlight") != null and fr.get_node_or_null("HeldRag") != null, "FirstPersonHandsRig missing child meshes")

	# 6. Verify MonsterOrganicMaterialPass applies cached PBR material cleanly
	var mp_script := load("res://scripts/overhaul/MonsterOrganicMaterialPass.gd") as Script
	_assert(mp_script != null, "Failed to load MonsterOrganicMaterialPass.gd")
	var mp: Node = mp_script.new()
	root.add_child(mp)
	var dummy_mob := Node3D.new()
	dummy_mob.name = "ShadowTest"
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	dummy_mob.add_child(mi)
	root.add_child(dummy_mob)
	mp.call("upgrade_monster", dummy_mob)
	_assert(mi.material_override is StandardMaterial3D, "MonsterOrganicMaterialPass did not apply material_override")

	# Clean up test nodes
	for n: Node in [rl, wd, ma, dummy_mh, dummy_p, mp, dummy_mob]:
		if is_instance_valid(n):
			n.queue_free()

	await process_frame
	await create_timer(0.1).timeout
	if _fails.is_empty():
		print("PACK2A_VERIFY: PASS | checks=6/6 | errors=0")
		quit(0)
	else:
		print("PACK2A_VERIFY: FAIL | failures=%d" % _fails.size())
		quit(1)
