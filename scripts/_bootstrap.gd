extends Node

func _ready() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if get_tree().current_scene == null or get_tree().current_scene.name == "":
		Routes.goto("res://scenes/ui/splash.tscn")
