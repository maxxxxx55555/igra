extends Node
## Routes — единственная таблица сцен и единственный способ их менять.
##
## До этого маршруты были разбросаны по 13 файлам и половина вела в
## res://scenes/main_3d.tscn, которого в проекте вообще нет —
## кнопка «Играть» просто ничего не делала. Теперь любой переход идёт
## через goto(); несуществующий путь ловится здесь, а не молча падает.

const BOOT: String = "res://scenes/ui/boot_loading.tscn"
const MENU: String = "res://scenes/ui/main_menu.tscn"
const LOADING: String = "res://scenes/ui/pre_loading.tscn"
## Единственная боевая сцена: игровой мир собирается в ней из районов.
const GAME: String = "res://scenes/main_3d.tscn"
const SETTINGS: String = "res://scenes/ui/settings_screen.tscn"
const DIFFICULTY: String = "res://scenes/ui/difficulty_screen.tscn"
const CREDITS: String = "res://scenes/ui/credits.tscn"

signal route_changed(path: String)

var pending_path := ""
var _pending_new_run := false
var _draining: Array[RefCounted] = []

func _ready() -> void:
	get_tree().scene_changed.connect(_on_scene_changed)

func _on_scene_changed() -> void:
	pending_path = ""

func is_changing() -> bool:
	return not pending_path.is_empty()

## Keep only unfinished loader handles across a scene swap. Never wait on
## storage on the menu button's call stack, even with a paused SceneTree.
func retire_preloader(loader: RefCounted) -> void:
	loader.retire()
	if not loader.has_pending():
		return
	if _draining.is_empty():
		get_tree().process_frame.connect(_collect_pending)
	_draining.append(loader)

func _collect_pending() -> void:
	for i in range(_draining.size() - 1, -1, -1):
		_draining[i].collect_ready()
		if not _draining[i].has_pending():
			_draining.remove_at(i)
	if _draining.is_empty():
		get_tree().process_frame.disconnect(_collect_pending)

func _exit_tree() -> void:
	for loader in _draining:
		loader.clear()
	_draining.clear()

func exists(path: String) -> bool:
	return ResourceLoader.exists(path)

## Основной переход. Снимает паузу и возвращает курсор в корректный режим,
## иначе после смерти/паузы новая сцена стартовала замороженной.
func goto(path: String) -> void:
	var new_run := _pending_new_run
	_pending_new_run = false
	# Continue enters by the loading screen, like New game: straight from the menu the picture froze for as long as the street took to build.
	var here := get_tree().current_scene
	if path == GAME and is_instance_valid(here) and here.scene_file_path == MENU and exists(LOADING):
		path = LOADING
	_change_scene(path, new_run)

func goto_packed(scene: PackedScene, path: String) -> void:
	var new_run := _pending_new_run
	_pending_new_run = false
	if is_changing() or GameManager.is_changing_run() or scene == null:
		return
	if new_run:
		GameManager.start_new_game()
	pending_path = path
	var tree := get_tree()
	var err := tree.change_scene_to_packed(scene)
	if err != OK:
		pending_path = ""
		push_error("[Routes] переход не удался (%d): %s" % [err, path])
		return
	tree.paused = false
	route_changed.emit(path)
	if has_node("/root/InputService"):
		get_node("/root/InputService").call_deferred("refresh_mouse_mode")

func _change_scene(path: String, new_run: bool) -> void:
	if is_changing() or GameManager.is_changing_run():
		return
	if not exists(path):
		push_error("[Routes] нет сцены: %s" % path)
		return
	# GameManager holds the lock through game_started. Take it over before
	# tree_exiting and keep it through the frame where current_scene is null.
	if new_run:
		GameManager.start_new_game()
	pending_path = path
	var tree := get_tree()
	var err := tree.change_scene_to_file(path)
	if err != OK:
		pending_path = ""
		push_error("[Routes] переход не удался (%d): %s" % [err, path])
		return
	tree.paused = false
	route_changed.emit(path)
	if has_node("/root/InputService"):
		get_node("/root/InputService").call_deferred("refresh_mouse_mode")

## Старт новой игры: через экран загрузки в единственный игровой мир.
func start_game() -> void:
	if is_changing() or GameManager.is_changing_run():
		return
	var scene := get_tree().current_scene
	if is_instance_valid(scene) and scene.scene_file_path == LOADING:
		return
	_pending_new_run = true
	goto(LOADING if exists(LOADING) else GAME)

func to_menu() -> void:
	goto(MENU)

func restart_game() -> void:
	goto(GAME)
