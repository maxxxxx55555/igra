extends Node
## E41: Fotorezhim - kadr, filtry, ramki, sohranenie

var _active: bool = false
var _filtered_environment: Environment
var _environment_snapshot: Dictionary = {}
var _filter_index: int = 0
var _filters: Array = ["none", "noir", "sepia", "cold", "warm", "vhs"]

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("photo_mode"):
		_toggle()

func _toggle() -> void:
	_active = !_active
	if _active:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_apply_filter()
	else:
		InputService.refresh_mouse_mode()
		_remove_filter()

func toggle() -> void:
	_toggle()

func _apply_filter() -> void:
	var viewport := get_viewport()
	var cam := viewport.get_camera_3d() if is_instance_valid(viewport) else null
	var world := cam.get_world_3d() if is_instance_valid(cam) else null
	var env := world.environment if is_instance_valid(world) else null
	if not is_instance_valid(env):
		return
	_filtered_environment = env
	for key: String in ["adjustment_saturation", "adjustment_contrast", "fog_light_color", "glow_intensity"]:
		_environment_snapshot[key] = env.get(key)
	match _filters[_filter_index]:
		"noir":
			env.adjustment_saturation = 0.0
			env.adjustment_contrast = 1.5
		"sepia":
			env.adjustment_saturation = 0.3
		"cold":
			env.fog_light_color = Color(0.1, 0.15, 0.3)
		"warm":
			env.fog_light_color = Color(0.3, 0.2, 0.1)
		"vhs":
			env.glow_intensity = 1.5

func _remove_filter() -> void:
	if is_instance_valid(_filtered_environment):
		for key: String in _environment_snapshot:
			_filtered_environment.set(key, _environment_snapshot[key])
	_filtered_environment = null
	_environment_snapshot.clear()


func _exit_tree() -> void:
	_remove_filter()
	if _active and is_instance_valid(InputService) and InputService.is_inside_tree():
		InputService.refresh_mouse_mode()
	_active = false


func take_photo() -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	var img := get_viewport().get_texture().get_image()
	var path := "user://screenshots/photo_%d.png" % Time.get_unix_time_from_system()
	if img == null or img.is_empty() or DirAccess.make_dir_recursive_absolute("user://screenshots") != OK:
		return
	if img.save_png(path) == OK:
		EventBus.photo_captured.emit(path)