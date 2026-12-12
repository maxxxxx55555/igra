
extends Area3D

@onready 
var light: OmniLight3D = $OmniLight3D

@onready 
var particles: GPUParticles3D = $GPUParticles3D

var _activated: bool = false

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node3D) -> void:
	if _activated:
		return
	if body.is_in_group("player"):
		_activate(body)

func _activate(player: Node3D) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(player):
		return
	var tree := get_tree()
	if tree == null or tree.current_scene == null or tree.current_scene.is_queued_for_deletion():
		return
	if not player.is_inside_tree() or player.is_queued_for_deletion():
		return
	_activated = true
	var tint := Color(0.2, 1.0, 0.4)
	if is_instance_valid(light):
		light.light_color = tint
	# GPUParticles3D has no CanvasItem.modulate. Keep each checkpoint's tint local.
	if is_instance_valid(particles) and particles.process_material is ParticleProcessMaterial:
		var effect := particles.process_material.duplicate() as ParticleProcessMaterial
		effect.color = tint
		particles.process_material = effect
	SaveSystem.set_checkpoint(tree.current_scene.scene_file_path, player.global_position)
	# Дубль в /root/LevelManager убран: чекпоинт уже сохранён строкой выше.
	EventBus.inventory_notice.emit(LocalizationManager.t("CHECKPOINT_SET"))
