extends Node

enum GameState { BOOT, MENU, PLAYING, PAUSED, DEAD, WIN }

var current_state: GameState = GameState.BOOT
var current_level: int = 1
var attempt_time: float = 0.0
var play_time: float = 0.0
var enemies_killed: int = 0
var _quitting := false
var _app_paused := false
var _focus_lost := false
var _pause_on_arrival := false
var _pause_behind_sheet := false
var _changing_run := false
var restored_run := false
## HUD, экономика и инвентарь обращаются к GameManager.player. Ссылку не храним
## жёстко: сцена перезагружается при новой игре и старый узел становится битым —
## ищем по группе "player" и кэшируем, пока экземпляр валиден.
var _player_cache: Node = null
var player: Node:
	get:
		if is_instance_valid(_player_cache) and _player_cache.is_inside_tree() and not _player_cache.is_queued_for_deletion():
			return _player_cache
		var tree := get_tree()
		_player_cache = null
		if tree != null:
			for candidate in tree.get_nodes_in_group("player"):
				if not candidate.is_queued_for_deletion():
					_player_cache = candidate
					break
		return _player_cache

func is_menu() -> bool: return current_state == GameState.MENU
func is_playing() -> bool: return current_state == GameState.PLAYING
func is_paused() -> bool: return current_state == GameState.PAUSED
func is_dead() -> bool: return current_state == GameState.DEAD
func is_win() -> bool: return current_state == GameState.WIN
func is_changing_run() -> bool: return _quitting or _changing_run

func _run_locked() -> bool:
	return is_changing_run() or Routes.is_changing()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().auto_accept_quit = false
	if OS.has_feature("android") and Engine.has_singleton("MapRewardAds"):
		add_child.call_deferred(load("res://scripts/ui/play_review.gd").new())
	# Master-шина раньше глушилась здесь безусловно и нигде не размьючивалась —
	# игра запускалась полностью беззвучной. Громкостью владеет SettingsManager.
	AudioServer.set_bus_mute(0, false)
	EventBus.enemy_killed.connect(func(_id: StringName) -> void: enemies_killed += 1)
	# Смерть игрока не была ни с чем связана: player_3d.take_damage() при hp <= 0
	# шлёт EventBus.game_over, но подписчик на него был только в game_over.gd,
	# который живёт в scenes/ui/game_over.tscn и в игру не инстанцируется.
	# В итоге игрок умирал, а игра продолжалась как ни в чём не бывало.
	# trigger_death() переводит состояние в DEAD, и UIManager открывает экран.
	EventBus.game_over.connect(_on_player_game_over)
	_change_state(GameState.MENU)

func _notification(what: int) -> void:
	if _quitting or not is_node_ready():
		return
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			if what == NOTIFICATION_APPLICATION_FOCUS_OUT and QaLaunchGuard.qa_launch:
				return
			# Flush debounced user settings before Android can kill the backgrounded process.
			SettingsManager.flush_pending_settings()
			# Android can deliver either edge first. AudioManager and InputService
			# own their matching suspend flags, including the previous Master mute.
			var suspended := _app_paused or _focus_lost
			if what == NOTIFICATION_APPLICATION_PAUSED:
				_app_paused = true
			else:
				_focus_lost = true
			if not suspended or (is_playing() and not _pause_on_arrival):
				_suspend_run()
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			if what == NOTIFICATION_APPLICATION_RESUMED:
				_app_paused = false
			else:
				_focus_lost = false
			if not _app_paused and not _focus_lost:
				# Foregrounding never resumes combat without a player decision.
				_restore_pause_screen()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if not _app_paused and not _focus_lost and not _run_locked():
				_handle_back()
		NOTIFICATION_WM_CLOSE_REQUEST:
			if not _app_paused and not _focus_lost:
				checkpoint_run()
			quit_game()

func _handle_back() -> void:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene) or scene.scene_file_path in [Routes.BOOT, Routes.LOADING]:
		return
	var intro := get_tree().get_first_node_in_group(&"onboarding_open")
	if intro != null:
		intro.finish_back()
		return
	# Reset and key remapping are independent CanvasLayers. Hiding Settings
	# alone would leave the dialog intercepting touches over the game.
	var settings := scene if scene.scene_file_path == Routes.SETTINGS else UIManager._cache.get(&"settings") as Node
	if is_instance_valid(settings) and settings.is_visible_in_tree():
		var children := settings.get_children()
		children.reverse()
		for child in children:
			if child is CanvasLayer and child.visible and not child.is_queued_for_deletion():
				child.hide()
				child.queue_free()
				return
	if is_menu():
		# The root is locked while it propagates Android notifications.
		_menu_back.call_deferred(scene.get_instance_id())
		return
	var log_panel := scene.get_node_or_null("ToastManager")
	if log_panel != null and log_panel.is_log_open():
		log_panel.close_log()
		return
	var hud := scene.get_node_or_null("HUD")
	if is_playing() and get_tree().paused and hud != null:
		var wheel: Variant = hud.get("_quick_wheel")
		if is_instance_valid(wheel) and wheel.visible:
			wheel.close(false)
			return
	var pause_screen: Variant = UIManager._cache.get(&"pause")
	if is_paused() and is_instance_valid(pause_screen) and pause_screen._guard.is_visible_in_tree():
		pause_screen._cancel.pressed.emit()
		return
	if is_paused() and UIManager._open_blocking.is_empty() and not get_tree().has_group(&"modal_screens"):
		resume_game()
		return
	UIManager.back()
	_restore_pause_screen()

## Back in the menus: the main menu asks to quit, the quit question answers No, the other menu screens return to the main menu; the boot and loading screens ignore it.
func _menu_back(source_id: int) -> void:
	var scene: Node = get_tree().current_scene
	if not is_instance_valid(scene) or scene.get_instance_id() != source_id or not is_menu() or _quitting:
		return
	var path := scene.scene_file_path
	if path == Routes.MENU:
		var confirm := scene.get("_confirm") as ConfirmationDialog
		if is_instance_valid(confirm) and confirm.visible:
			confirm.hide()
			confirm.canceled.emit()
			return
		Routes.goto("res://scenes/ui/confirm_quit.tscn")
	elif path in ["res://scenes/ui/confirm_quit.tscn", Routes.SETTINGS, Routes.DIFFICULTY, Routes.CREDITS]:
		Routes.to_menu()

func _suspend_run() -> void:
	if not is_playing() and not is_paused():
		return
	if not checkpoint_run():
		_pause_on_arrival = true
		return
	_pause_for_background()

func _pause_for_background() -> void:
	if not is_playing() or get_tree().has_group(&"onboarding_open"):
		return
	pause_game()
	if not is_paused():
		return
	_pause_behind_sheet = true
	_restore_pause_screen()

func _restore_pause_screen() -> void:
	if not _pause_behind_sheet or not is_paused():
		return
	# Let an existing Inventory, map or Shop keep Back until it closes.
	if get_tree().has_group(&"modal_screens") or not UIManager._open_blocking.is_empty():
		return
	_pause_behind_sheet = false
	UIManager.open(&"pause")

func district_ready() -> void:
	if _pause_on_arrival:
		_pause_on_arrival = false
		_pause_for_background()
	checkpoint_run()

## False until a coherent snapshot is available. Never overwrite Continue's
## pending pose and vitals with the loading screen or a half-built district.
func checkpoint_run() -> bool:
	var scene := get_tree().current_scene
	if _run_locked() or not (is_playing() or is_paused()) or not is_instance_valid(scene):
		return false
	if scene.scene_file_path == Routes.LOADING:
		return false
	if scene.scene_file_path == Routes.GAME:
		var world := scene.get_node_or_null("WorldRuntime")
		if world == null or not world.has_placed_player():
			return false
		world.checkpoint_player()
	else:
		SaveSystem.autosave()
	return true

func reset_run() -> void:
	attempt_time = 0.0
	play_time = 0.0
	enemies_killed = 0
	run_hardcore = false
	_clear_pending_respawn()

func run_data() -> Dictionary:
	return {"play_time": play_time, "kills": enemies_killed, "hardcore": run_hardcore}

func restore_run(raw: Variant) -> void:
	var data: Dictionary = raw if raw is Dictionary else {}
	var elapsed: Variant = data.get("play_time", ProgressTracker.time_played)
	var kills: Variant = data.get("kills", ProgressTracker.kills)
	var hardcore: Variant = data.get("hardcore", SettingsManager.get_setting("hardcore", false))
	attempt_time = 0.0
	play_time = 0.0
	enemies_killed = 0
	if (elapsed is float or elapsed is int) and is_finite(float(elapsed)):
		play_time = clampf(float(elapsed), 0.0, 315360000.0)
	if (kills is float or kills is int) and is_finite(float(kills)):
		enemies_killed = int(clampf(float(kills), 0.0, 2147483647.0))
	run_hardcore = hardcore if hardcore is bool else false
	_clear_pending_respawn()

## Prepare exact, synchronous reward values for the signed checkpoint.
func bonus_target(id: StringName) -> Dictionary:
	var p := get_tree().get_first_node_in_group("player")
	if id == &"revive":
		if not is_dead() or p == null or not p.has_method("heal") or run_hardcore or SettingsManager.difficulty_scale("revive") <= 0:
			return {}
		var maximum: float = p.stats.max_hp if "stats" in p and p.stats != null else 100.0
		return {"hp": clampf(float(p.hp) + maximum * RESPAWN_HP_RATIO, 0.0, maximum),
			"battery": float(p.battery), "stamina": float(p.stamina)}
	if not is_playing() and not is_paused():
		return {}
	if id == &"extra_battery" and p != null and p.has_method("add_battery") and p.battery < p.battery_max:
		return {"battery": minf(float(p.battery) + 50.0, float(p.battery_max))}
	if id == &"bonus_coins" and CoinWallet.get_coins() <= CoinWallet.MAX_COINS - 100:
		return {"coins": CoinWallet.get_coins() + 100}
	return {}

func apply_saved_bonus(id: StringName, target: Dictionary) -> void:
	match id:
		&"revive":
			revive_player()
		&"extra_battery":
			var p := get_tree().get_first_node_in_group("player")
			p.add_battery(float(target.battery) - float(p.battery))
		&"bonus_coins":
			CoinWallet.apply_saved_balance(int(target.coins))

func revive_player() -> void:
	if current_state != GameState.DEAD:
		return
	var p := get_tree().get_first_node_in_group("player")
	if p == null:
		return
	if p.has_method("heal"):
		var max_hp: float = p.stats.max_hp if ("stats" in p and p.stats) else 100.0
		p.heal(max_hp * 0.5)
	p.set("gameplay_active", true)
	if p.has_method("grant_iframes"):
		p.grant_iframes(2.0)  # a breath before the fight can kill them again
	attempt_time = 0.0
	_change_state(GameState.PLAYING)
	get_tree().paused = false
	UIManager.close_all_blocking()

## Защита от повторного входа: урон может прийти несколько раз за кадр.
func _on_player_game_over() -> void:
	if current_state == GameState.DEAD:
		return
	trigger_death()

func _process(delta: float) -> void:
	if _pause_behind_sheet:
		_restore_pause_screen()
	if is_playing() and not get_tree().paused:
		play_time += delta
		attempt_time += delta

func _change_state(new_state: GameState) -> void:
	if new_state == current_state:
		return
	current_state = new_state
	if new_state != GameState.PAUSED:
		_pause_behind_sheet = false
	if new_state != GameState.PLAYING:
		_pause_on_arrival = false
	EventBus.game_state_changed.emit(int(new_state))

## Hardcore belongs to the run, not to the live setting: it is read when a run starts or is loaded, so unticking it in the
## pause menu cannot cancel the wipe and ticking it before the last boss cannot buy Iron Man.
var run_hardcore: bool = false

func start_new_game() -> void:
	if _run_locked():
		return
	_start_run(true)
	if get_tree().current_scene == null:
		# Routes.start_game owns normal menu/loading transitions. Give a pending
		# scene swap the end of this frame before handling a bare programmatic start.
		var tree := get_tree()
		await tree.process_frame
		if not is_instance_valid(self) or not is_inside_tree() or _quitting or not is_instance_valid(tree):
			return
		if tree.current_scene == null and is_playing():
			Routes.goto(Routes.GAME)

func _start_run(new_run: bool) -> void:
	_changing_run = true
	_clear_pending_respawn()
	SaveSystem.reset_all(new_run)
	run_hardcore = bool(SettingsManager.get_setting("hardcore", false))
	_enter_play_and_reload()

## GDD.md:147 (G16): respawn at the district entry with 50% HP, battery NOT
## restored. The death screen's Retry used to call start_new_game(), which
## reset ALL progress on every death in normal mode (and made Hardcore's
## save wipe meaningless). No save (Hardcore just wiped it, or none yet) ->
## a genuinely new game, which is what Hardcore's one life means.
const RESPAWN_HP_RATIO: float = 0.5
## The battery is not refilled by a death (GDD 5.4), but it never comes back below one battery's worth (GDD 3.2): a flashlight that is dead at the district entry is a death spiral, not a retry.
const RESPAWN_BATTERY_FLOOR: float = 25.0
var _respawn_battery: float = -1.0
var _retry_lens := Vector2.ZERO

func _clear_pending_respawn() -> void:
	_respawn_battery = -1.0
	_retry_lens = Vector2.ZERO

func respawn_after_death() -> void:
	if _run_locked():
		return
	_changing_run = true
	if not SaveSystem.has_save():
		_start_run(false)
		return
	var p := get_tree().get_first_node_in_group("player")
	var bat: float = float(p.get("battery")) if is_instance_valid(p) else 0.0
	if not SaveSystem.load_all():
		_start_run(false)
		return
	# District entry, not wherever the last periodic autosave caught the
	# player (usually mid-fight, next to whatever killed them).
	SaveSystem.consume_pending_player_pos()
	_respawn_battery = maxf(bat, 0.0) if is_finite(bat) else 0.0
	# Keep only two numbers across the scene swap, never the old camera or
	# room. This hand-off is consumed once and is not part of a save.
	var camera := get_viewport().get_camera_3d()
	if is_instance_valid(camera) and camera.has_method("get_zoom_factor"):
		_retry_lens = Vector2(camera.fov, float(camera.call("get_zoom_factor")))
	_enter_play_and_reload(true)

## Called by WorldRuntime right after it places the player in the district.
func apply_pending_respawn(respawning_player: Node) -> void:
	var retry := _respawn_battery >= 0.0 and respawning_player != null and float(respawning_player.get("hp")) > 0.0
	# WorldRuntime places the body before this call, including ordinary travel.
	if respawning_player is CharacterBody3D and respawning_player.is_inside_tree():
		var camera := respawning_player.get_viewport().get_camera_3d()
		if is_instance_valid(camera) and camera.has_method("settle_after_placement"):
			camera.call("settle_after_placement", respawning_player, _retry_lens if retry else Vector2.ZERO)
	# The scene being left still holds the dead player and rebuilds its district around it when game_started fires:
	# that player took the respawn, then the reload put a fresh one in with full health and a full battery.
	if not retry:
		return
	var max_hp: float = respawning_player.stats.max_hp if ("stats" in respawning_player and respawning_player.stats) else 100.0
	respawning_player.set("hp", max_hp * RESPAWN_HP_RATIO)
	respawning_player.set("battery", minf(maxf(_respawn_battery, RESPAWN_BATTERY_FLOOR), float(respawning_player.get("battery_max"))))
	if respawning_player.has_method("grant_iframes"):
		respawning_player.call("grant_iframes", 2.0)
	if respawning_player.has_method("_sync_battery_power"):
		respawning_player.call("_sync_battery_power")
		EventBus.player_battery_changed.emit(float(respawning_player.battery) / maxf(0.001, float(respawning_player.battery_max)))
	EventBus.player_health_changed.emit(RESPAWN_HP_RATIO)
	_clear_pending_respawn()

func continue_slot(slot: int) -> bool:
	if _run_locked():
		return false
	_changing_run = true
	if not SaveSystem.load_slot(slot):
		_changing_run = false
		return false
	_clear_pending_respawn()
	_enter_play_and_reload(true)
	return true

func continue_game() -> void:
	if _run_locked():
		return
	_changing_run = true
	_clear_pending_respawn()
	if not SaveSystem.load_all():
		_changing_run = false
		EventBus.inventory_notice.emit(LocalizationManager.t("NO_SAVE"))
		return
	_enter_play_and_reload(true)

## Pause > Restart: back to the last save the way the menu's Continue goes (its pack, quests and vitals), a new game while no save
## exists yet. True when the game is playing again; the caller reloads the scene that holds the world, as after a death.
func restart_from_save() -> bool:
	if _run_locked():
		return false
	if SaveSystem.has_save():
		continue_game()
	else:
		_start_run(false)
	if is_playing():
		get_tree().paused = false
	return is_playing()

## Переводит автолоады в боевое состояние, но НЕ трогает дерево сцен.
## Раньше здесь стоял reload_current_scene(): при старте из меню он
## перезагружал само меню, а игровой мир так и не появлялся.
func _enter_play_and_reload(restored := false) -> void:
	restored_run = restored
	get_tree().paused = false
	attempt_time = 0.0
	_change_state(GameState.PLAYING)
	UIManager.close_all_blocking()
	InputService.refresh_mouse_mode()
	EventBus.game_started.emit()
	_changing_run = false

func pause_game() -> void:
	if current_state == GameState.PLAYING:
		get_tree().paused = true
		_change_state(GameState.PAUSED)

func resume_game() -> void:
	if current_state == GameState.PAUSED:
		get_tree().paused = false
		_change_state(GameState.PLAYING)

func trigger_death() -> void:
	# a won game is over: a beam or a shadow still in the air after the Architect fell must not turn the victory into a death
	if current_state == GameState.DEAD or current_state == GameState.WIN:
		return
	Endings.mark_ended()
	# GDD §12.4: death resolves the Dark / Survivor ending (was never
	# evaluated on death before — only game_won reached EndingsManager).
	EndingsManager.evaluate_death_ending()
	get_tree().paused = false
	if is_paused():
		UIManager.close(&"pause", true)
	_change_state(GameState.DEAD)
	# GDD.md:148 (G17): Hardcore - 1 life, death deletes the save. Evaluated
	# after the ending above so a Hardcore death still resolves an ending
	# on this run before the profile is wiped for the next one, and after
	# the state change: the death screen reads the run's districts and
	# documents as it opens, and the wipe resets them (0 of 11 after a boss run).
	if run_hardcore:
		SaveSystem.wipe_all_saves()
	# game_over здесь НЕ переизлучаем: этот сигнал шлёт сам игрок, когда у него
	# кончилось здоровье, и именно он нас сюда и привёл. Повторный emit гонял бы
	# сигнал по кругу через _on_player_game_over.

func trigger_win() -> void:
	if is_win() or is_dead():
		return
	Endings.mark_ended()
	var winner := get_tree().get_first_node_in_group("player")
	if winner != null:
		winner.set("gameplay_active", false)
	get_tree().paused = false
	_change_state(GameState.WIN)
	EndingsManager.evaluate_victory_ending()
	EventBus.game_won.emit()

func return_to_menu() -> void:
	var scene := get_tree().current_scene
	# A direct menu route (e.g. Reset Progress) calls back from MainMenu._ready.
	# Finish its state change without saving an empty world over the profile.
	var arriving := is_instance_valid(scene) and scene.scene_file_path == Routes.MENU
	if is_changing_run() or (Routes.is_changing() and not arriving):
		return
	_clear_pending_respawn()
	if not arriving:
		checkpoint_run()
	_changing_run = true
	restored_run = false
	get_tree().paused = false
	var was_menu := current_state == GameState.MENU
	var leaving_world := is_instance_valid(scene) and scene.scene_file_path == Routes.GAME
	UIManager.close_all_blocking(leaving_world)
	# Detach Main3D before MENU listeners can build a second menu over it.
	if leaving_world:
		_changing_run = false
		Routes.to_menu()
	_change_state(GameState.MENU)
	# Сплэш закрывается вызовом return_to_menu(), когда состояние УЖЕ MENU.
	# _change_state в этом случае молчит, а close_all_blocking() выше успевает
	# закрыть главное меню — игрок оставался на пустом экране с одним фоном.
	# Поэтому при переходе MENU->MENU шлём событие вручную.
	if was_menu:
		EventBus.game_state_changed.emit(int(GameState.MENU))
	_changing_run = false

## Give the audio mixer real time to retire stopped playbacks, even under fixed FPS.
func quit_game(code: int = 0) -> void:
	if _quitting:
		return
	_quitting = true
	var tree := get_tree()
	_stop_playbacks(tree)
	tree.paused = true
	var deadline := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
			return
	tree.quit(code)

func _stop_playbacks(tree: SceneTree) -> void:
	MusicManager.prepare_audio_shutdown()
	AudioManager.prepare_audio_shutdown()
	for type_name in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for voice in tree.root.find_children("*", type_name, true, false):
			voice.stop()
			voice.stream = null

# A direct SceneTree.quit can tear down the tree in the same frame as
# the first sound. Give the mixer time to release its last buffers too.
func _exit_tree() -> void:
	if not is_inside_tree() or _quitting or not is_instance_valid(MusicManager) or not MusicManager._audio_unlocked:
		return
	var tree := get_tree()
	if tree != null and tree.root != null:
		_stop_playbacks(tree)
		OS.delay_msec(90)
