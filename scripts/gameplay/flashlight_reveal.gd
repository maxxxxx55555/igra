extends "res://scripts/effects/edge_highlight.gd"

const REVEAL_GROUPS: Array[StringName] = [&"pickup", &"inspectable", &"interactable"]
const CORE_DOT := 0.975

func _ready() -> void:
	set_process(false)

func _physics_process(delta: float) -> void:
	super._process(minf(delta, 0.05))

func wanted() -> Array[MeshInstance3D]:
	var meshes := super.wanted()
	if not is_instance_valid(player) or not player.get("flashlight_enabled"):
		return meshes
	var light := player.get("flashlight") as SpotLight3D
	if light == null or not light.is_visible_in_tree():
		return meshes
	var origin := light.global_position
	var forward := -light.global_basis.z
	var reach := minf(light.spot_range, 24.0 if player.is_beam_focused() else 12.0)
	var space := light.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(origin, origin, 1, [player.get_rid()])
	for group in REVEAL_GROUPS:
		for candidate in get_tree().get_nodes_in_group(group):
			var target := candidate as Node3D
			if target == null or not target.is_visible_in_tree():
				continue
			var end := target.global_position + Vector3.UP * 0.15
			var offset := end - origin
			if offset.length_squared() > reach * reach or forward.dot(offset.normalized()) < CORE_DOT:
				continue
			ray.to = end
			var collider: Node = space.intersect_ray(ray).get("collider")
			if collider != null and collider != target and not target.is_ancestor_of(collider):
				continue
			for mesh in target.find_children("*", "MeshInstance3D", true, false):
				if mesh.mesh != null and (mesh.material_overlay == null or mesh.material_overlay == _rim) and not meshes.has(mesh):
					meshes.append(mesh)
	return meshes
