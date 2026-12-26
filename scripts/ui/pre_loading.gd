extends "res://scripts/boot_loading.gd"

const _PRELOADER := preload("res://scripts/world/district_preloader.gd")

var _loader: RefCounted
var _scene_progress: Array = []
var _threaded := false
var _preloading := false
var _started := false
var _handed_off := false

func _ready() -> void:
	duration = 1.0
	title_key = "LOADING_ENTERING_CITY"
	tilt = 1.0
	_stage_key = "LOADING_STAGE_SCENE"
	super()
	set_stage(12.0, "LOADING_STAGE_SCENE")
	bar.value = 12.0
	if OS.get_name() != "Web" and Routes.exists(Routes.GAME):
		# Let frame 1 render at 12% immediately before stepping script preloads.
		_preloading = true
	else:
		set_stage(60.0, "LOADING_STAGE_DISTRICT")
		_handed_off = true
		call_deferred("_finish")

func _exit_tree() -> void:
	_retire_loader()
	super()

func _retire_loader() -> void:
	if _loader == null:
		return
	if is_instance_valid(Routes):
		Routes.retire_preloader(_loader)
	else:
		_loader.clear()
	_loader = null

func _process(delta: float) -> void:
	_pulse(delta)
	if _handed_off:
		return
	if _preloading:
		if not _started:
			_started = true
			return
		if _loader == null:
			_loader = WorldBootstrap.take_ahead()
			if _loader == null:
				_loader = _PRELOADER.new()
			if not _loader.scene_status(Routes.GAME) in [ResourceLoader.THREAD_LOAD_IN_PROGRESS, ResourceLoader.THREAD_LOAD_LOADED] \
					and not _loader.resume_scene_preload(Routes.GAME):
				_retire_loader()
				_preloading = false
				_handed_off = true
				set_process(false)
				_finish()
				return
		var frac_scripts: float = float(_loader.step_scene_preload(18.0))
		set_stage(12.0 + frac_scripts * 23.0, "LOADING_STAGE_SCENE")
		var sstep := maxf(delta * 80.0, (_target_progress - bar.value) * minf(1.0, delta * 10.0))
		bar.value = maxf(bar.value, minf(_target_progress, bar.value + sstep))
		if frac_scripts >= 1.0:
			_preloading = false
			_threaded = bool(_loader.finish_scene_request(Routes.GAME))
			if not _threaded:
				_retire_loader()
				_handed_off = true
				set_process(false)
				_finish()
		return
	if not _threaded or _loader == null:
		return
	var status: int = _loader.scene_status(Routes.GAME, _scene_progress)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		var frac := float(_scene_progress[0]) if not _scene_progress.is_empty() else 0.0
		set_stage(35.0 + clampf(frac, 0.0, 1.0) * 23.0, "LOADING_STAGE_SCENE")
		var step := maxf(delta * 70.0, (_target_progress - bar.value) * minf(1.0, delta * 9.0))
		bar.value = maxf(bar.value, minf(_target_progress, bar.value + step))
		return
	_handed_off = true
	set_process(false)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		var packed: PackedScene = _loader.take_scene(Routes.GAME)
		_retire_loader()
		if packed != null:
			# Keep the curtain up across district build & street warmup; never fake 100% before control is ready.
			set_stage(60.0, "LOADING_STAGE_DISTRICT")
			bar.value = maxf(bar.value, 60.0)
			UIManager.hold_boot_curtain($BootCurtain, true)
			Routes.goto_packed(packed, Routes.GAME)
			if not Routes.is_changing():
				UIManager._clear_boot_curtain()
			return
	_retire_loader()
	_finish()

func _finish() -> void:
	_retire_loader()
	set_stage(60.0, "LOADING_STAGE_DISTRICT")
	bar.value = maxf(bar.value, 60.0)
	UIManager.hold_boot_curtain($BootCurtain, true)
	Routes.goto(Routes.GAME)
	if not Routes.is_changing():
		UIManager._clear_boot_curtain()
