extends Node3D

func _ready() -> void:

	_setup_nav_region()
	_setup_world_runtime()
	_setup_pack2a_directors()
	_gp_proof()
	_final_integration()
	_auto_start_from_main()
	_setup_multiplayer()

	var GM = get_node_or_null("/root/GameManager")
	if GM:
		var m = get_tree().get_first_node_in_group("monsters")
		if m:
			var nr = get_tree().get_first_node_in_group("nav_region")
			var nav_ok = nr != null
			var mesh_verts = 0
			if nr:
				var nm = nr.navigation_mesh
				if nm:
					mesh_verts = nm.get_vertices().size()
			var agent_set = false
			var na = m.find_child("NavigationAgent3D", true, false)
			if na:
				agent_set = na.target_position.distance_to(Vector3.ZERO) > 0.01




func _auto_start_from_main() -> void:
	var GM = get_node_or_null("/root/GameManager")
	if GM and GM.has_method("is_playing") and GM.is_playing():
		return
	# Главное меню открывает UIManager по событию game_state_changed(MENU).
	# Раньше здесь ещё искали узел Screens по пути "/root/Screens" — его там
	# никогда не было (Screens — потомок Main3D), так что ветка была мёртвой;
	# заодно она грозила вторым меню поверх первого.
	if GM and GM.has_method("_change_state"):
		GM._change_state(GM.GameState.MENU)

## Виртуальный джойстик живёт в hud_3d.tscn (BottomLeft/JoystickRing) и
## включается там же по has_touch_ui(). Раньше здесь создавался второй,
## поверх первого — два кольца в одном углу.

## Districts никогда не появлялись в игре: фабрика была, вызова не было.
## WorldRuntime — единственная точка, которая строит и переключает районы.
func _setup_world_runtime() -> void:
	if get_node_or_null("WorldRuntime") != null:
		return
	var wr := Node3D.new()
	wr.set_script(load("res://scripts/world/world_runtime.gd"))
	wr.name = "WorldRuntime"
	add_child(wr)

func _setup_pack2a_directors() -> void:
	for spec: Array in [
		["ManholeAmbushDirector", "res://scripts/overhaul/ManholeAmbushDirector.gd"],
		["RainLensWipeDirector", "res://scripts/overhaul/RainLensWipeDirector.gd"],
		["MonsterOrganicMaterialPass", "res://scripts/overhaul/MonsterOrganicMaterialPass.gd"],
		["EMAnomalyDirector", "res://scripts/systems/em_anomaly_director.gd"],
		["PsychologicalHorrorDirector", "res://scripts/systems/psychological_horror_director.gd"],
		["ForestOpening", "res://scripts/systems/forest_opening.gd"],
	]:
		var node_name: String = spec[0]
		var script_path: String = spec[1]
		if get_node_or_null(node_name) == null and ResourceLoader.exists(script_path):
			var scr := load(script_path) as Script
			if scr != null:
				var n: Node = scr.new()
				n.name = node_name
				add_child(n)

func _setup_multiplayer() -> void:
	var nm := get_node_or_null("/root/NetworkManager")
	if nm == null or nm.multiplayer.multiplayer_peer == null:
		return
	var mm := Node3D.new()
	mm.set_script(load("res://scripts/multiplayer/multiplayer_manager.gd"))
	mm.name = "MultiplayerManager"
	mm.set("player_scene", preload("res://scenes/player/player_3d.tscn"))
	add_child(mm)

	var ss = get_node_or_null("ScreenShake")
	var cam = get_node_or_null("Camera3D")
	if ss and cam:
		ss.setup(cam)

func _setup_nav_region() -> void:
	var nreg := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	var S := 40.0
	nm.vertices = PackedVector3Array([Vector3(-S,0,-S),Vector3(S,0,-S),Vector3(S,0,S),Vector3(-S,0,S)])
	nm.add_polygon(PackedInt32Array([0,1,2,3]))
	nreg.navigation_mesh = nm
	nreg.add_to_group("nav_region")
	add_child(nreg)


func _gp_proof() -> void:
	var p = get_tree().get_first_node_in_group("player")
	var p_ok = p != null and p.is_inside_tree()
	var c_ok = false
	if p_ok:
		var cone = p.get_node_or_null("ModelPivot/FlashlightPivot/Flashlight")
		c_ok = cone != null and p.is_ancestor_of(cone)
	var m = get_tree().get_first_node_in_group("monsters")
	var m_ok = m != null and m.is_inside_tree()
	var nav_ok = false
	if m_ok:
		nav_ok = m.find_child("NavigationAgent3D", true, false) != null
	var nr = get_tree().get_first_node_in_group("nav_region")
	var nav_region_ok = nr != null
	if not nav_region_ok:
		nav_region_ok = get_tree().get_nodes_in_group("navigation").size() > 0



func _final_integration() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	await get_tree().create_timer(4.0).timeout
	if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
		return
	var checks := {
		"PuzzleSystem": "/root/PuzzleSystem",
	}
	var ok: int = 0
	for nm in checks:
		if get_node_or_null(checks[nm]) != null:
			ok += 1

