class_name RainLensWipeDirector
extends Node

## Camera Rain-Wetness & Damp-Rag Screen Wipe System (Pack 2A Extra).
## - Outdoors in rain: droplets accumulate (0 -> 1 over ~42s); indoors under shelter roof: dries slightly.
## - Spawns 3 ground-snapped collectible cleaning rags (`rag_cloth`) per district synced to InventorySystem.
## - Wipe via using `rag_cloth` in inventory OR pressing G (zero extra HUD clutter buttons).

const WET_ACCUM_PER_SEC: float = 1.0 / 42.0
const DRY_SHELTER_PER_SEC: float = 1.0 / 90.0
const WIPE_DURATION_SEC: float = 0.75
const RAG_ICON: String = "res://assets/textures/items/rag_cloth.webp"
const SFX_WIPE: String = "res://assets/audio/sfx/interact/sfx_rag_wipe_glass.ogg"

var wetness: float = 0.0
var _standalone_rags: int = 1
var rag_count: int:
	get:
		var inv := get_tree().root.find_child("InventorySystem", true, false) if is_inside_tree() else null
		if inv != null:
			var count: int = 0
			for slot: Dictionary in inv.get("inventory_slots"):
				if slot.get("item_id") == "rag_cloth":
					count += int(slot.get("quantity", 0))
			return count
		return _standalone_rags
	set(value):
		_standalone_rags = value
var _wiping: bool = false
var _wipe_t: float = 0.0
var _sfx_wipe: AudioStream = null
var _spawned_district: String = ""
var _collected: Dictionary = {}
var _shelter_timer: float = 0.0
var _cached_sheltered: bool = false
var _lens: Node
var _roof_ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _roof_player_rid: RID


func _ready() -> void:
	name = "RainLensWipeDirector"
	if ResourceLoader.exists(SFX_WIPE):
		_sfx_wipe = load(SFX_WIPE) as AudioStream
	if EventBus != null and EventBus.has_signal("item_consumed"):
		EventBus.item_consumed.connect(_on_item_consumed)


func _physics_process(delta: float) -> void:
	delta = AntiTunnelCollisionGuard.safe_delta(delta)
	if delta <= 0.0 or get_tree().paused:
		return
	var district: String = DistrictManager.current_district
	if district != _spawned_district:
		_spawned_district = district
		for pickup: Node in get_children():
			if pickup is Area3D:
				pickup.queue_free()
		call_deferred("_spawn_district_rags")

	if _wiping:
		_wipe_t += delta / WIPE_DURATION_SEC
		_push_wipe_shader(true, _wipe_t)
		if _wipe_t >= 1.0:
			_wiping = false
			_wipe_t = 0.0
			wetness = 0.0
			_push_wipe_shader(false, 0.0)
			_push_wetness()
		return

	_shelter_timer -= delta
	if _shelter_timer <= 0.0:
		_shelter_timer = 0.25
		_cached_sheltered = _is_player_sheltered()

	var rain_s: float = 0.75
	var ws := get_node_or_null("/root/WeatherSystem")
	if ws != null and ws.has_method("rain_strength"):
		rain_s = float(ws.call("rain_strength"))
	if rain_s > 0.20 and not _cached_sheltered:
		wetness = clampf(wetness + WET_ACCUM_PER_SEC * rain_s * delta, 0.0, 1.0)
		_push_wetness()
	elif _cached_sheltered and wetness > 0.0:
		wetness = maxf(0.0, wetness - DRY_SHELTER_PER_SEC * delta)
		_push_wetness()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_G:
			try_wipe_lens()


func _on_item_consumed(item_id: Variant, _effect: Variant = "", _value: Variant = 0.0) -> void:
	if String(item_id) == "rag_cloth":
		try_wipe_lens(true)


func add_rag(amount: int = 1) -> bool:
	var accepted := mini(maxi(amount, 0), maxi(0, 5 - rag_count))
	if accepted == 0:
		return false
	var inv := get_tree().root.find_child("InventorySystem", true, false)
	if inv != null:
		return bool(inv.call("add_item", "rag_cloth", accepted))
	_standalone_rags += accepted
	return true


func try_wipe_lens(from_inventory: bool = false) -> bool:
	if _wiping or wetness < 0.06 or (not from_inventory and rag_count <= 0):
		return false
	if not from_inventory:
		var inv := get_tree().root.find_child("InventorySystem", true, false)
		if inv != null:
			var slots: Array = inv.get("inventory_slots")
			for index in slots.size():
				if slots[index].get("item_id") == "rag_cloth" and int(slots[index].get("quantity", 0)) > 0:
					inv.call("_use_item", "rag_cloth", index)
					return _wiping
			return false
	if not from_inventory and get_tree().root.find_child("InventorySystem", true, false) == null:
		_standalone_rags = maxi(0, _standalone_rags - 1)
	_wiping = true
	_wipe_t = 0.0
	if _sfx_wipe != null:
		var p := AudioStreamPlayer.new()
		p.stream = _sfx_wipe
		p.volume_db = -3.0
		p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
		add_child(p)
		p.finished.connect(p.queue_free)
		p.play()
	var hands := get_tree().root.find_child("FirstPersonHandsRig", true, false)
	if hands != null and hands.has_method("trigger_rag_wipe"):
		hands.call("trigger_rag_wipe", WIPE_DURATION_SEC)
	return true


func _is_player_sheltered() -> bool:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null or not is_instance_valid(player) or not player.is_inside_tree():
		return true
	_roof_ray.from = player.global_position + Vector3.UP * 1.4
	_roof_ray.to = _roof_ray.from + Vector3.UP * 5.5
	var rid: RID = (player as CollisionObject3D).get_rid() if player is CollisionObject3D else RID()
	if rid != _roof_player_rid:
		_roof_player_rid = rid
		_roof_ray.exclude = [rid] if rid.is_valid() else []
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(_roof_ray)
	return not hit.is_empty()


func _find_rain_lens() -> Node:
	if not is_instance_valid(_lens) or not _lens.is_inside_tree() or _lens.is_queued_for_deletion():
		_lens = get_tree().root.find_child("RainLens", true, false)
	return _lens


func _push_wetness() -> void:
	var rl := _find_rain_lens()
	if rl != null and rl.has_method("set_lens_wetness"):
		rl.call("set_lens_wetness", wetness)


func _push_wipe_shader(active: bool, progress: float) -> void:
	var rl := _find_rain_lens()
	if rl != null and rl.has_method("set_wipe_state"):
		rl.call("set_wipe_state", active, progress)


func _snap_to_ground(scene: Node, pos: Vector3) -> Vector3:
	if not (scene is Node3D) or not (scene as Node3D).is_inside_tree():
		return pos
	var w3d := (scene as Node3D).get_world_3d()
	if w3d == null:
		return pos
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0.0, 3.0, 0.0), pos + Vector3(0.0, -4.0, 0.0))
	var hit := w3d.direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		return Vector3(hp.x, hp.y + 0.08, hp.z)
	return pos


func _spawn_district_rags() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var anchors: Array[Vector3] = [Vector3(6.5, 0.14, -8.0), Vector3(-11.0, 0.14, 14.0), Vector3(14.5, 0.14, 18.0)]
	for i: int in range(anchors.size()):
		var pickup_key := "%s_%d" % [_spawned_district, i]
		if _collected.has(pickup_key) or get_node_or_null("RagPickup_%d" % i) != null:
			continue
		var area := Area3D.new()
		area.name = "RagPickup_%d" % i
		var cs := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = 1.15
		cs.shape = sph
		area.add_child(cs)
		var mesh_i := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.28, 0.045, 0.22)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.62, 0.60, 0.54)
		mat.roughness = 0.94
		if ResourceLoader.exists(RAG_ICON):
			mat.albedo_texture = load(RAG_ICON) as Texture2D
		box.material = mat
		mesh_i.mesh = box
		mesh_i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		area.add_child(mesh_i)
		area.body_entered.connect(func(body: Node) -> void:
			if body.is_in_group("player") and not area.is_queued_for_deletion() and add_rag(1):
				_collected[pickup_key] = true
				area.queue_free())
		add_child(area)
		area.global_position = _snap_to_ground(scene, anchors[i])

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.item_consumed.is_connected(_on_item_consumed):
		EventBus.item_consumed.disconnect(_on_item_consumed)
	_lens = null
	for child: Node in get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	_sfx_wipe = null
