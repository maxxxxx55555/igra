class_name RagdollComponent
extends Node

@export var ragdoll_scene: PackedScene
@export var despawn_time: float = 5.0

func trigger_ragdoll(body: CharacterBody3D) -> void:
	if not ragdoll_scene or not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion():
		return
	var parent := body.get_parent()
	if not is_instance_valid(parent) or parent.is_queued_for_deletion():
		return
	var ragdoll: Node3D = ragdoll_scene.instantiate()
	parent.add_child(ragdoll)
	ragdoll.global_transform = body.global_transform
	# The component may be a child of the retiring body; bind to its replacement.
	body.get_tree().create_timer(despawn_time).timeout.connect(ragdoll.queue_free, CONNECT_ONE_SHOT)
	body.queue_free()
