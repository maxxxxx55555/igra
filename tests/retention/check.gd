extends Node
## godot --headless --path . res://tests/retention/check.tscn

const Review := preload("res://scripts/ui/play_review.gd")
var checks := 0
var failures := 0

class PlayFixture:
	extends RefCounted
	var calls := 0
	var prepared := 0

	func prepareReview(ticket: int) -> void:
		prepared = ticket

	func reviewReady(ticket: int) -> bool:
		return ticket == prepared

	func cancelReview(_ticket: int) -> void:
		prepared = 0

	func launchReview(ticket: int) -> void:
		if ticket == prepared:
			calls += 1


class Actor:
	extends CharacterBody3D
	var gameplay_active := true
	var hp := 100.0
	var battery := 1.0
	var battery_max := 100.0
	var stamina := 100.0
	var stats: Resource
	var grace := 0.0

	func grant_iframes(duration: float) -> void:
		grace = duration


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		# A full restoration writes a real signed autosave and review preferences.
		var temp := DirAccess.create_temp("tls-retention")
		if temp == null:
			get_tree().quit(1)
			return
		var home := temp.get_current_dir()
		var key: String = {"Windows": "APPDATA", "macOS": "HOME"}.get(OS.get_name(), "XDG_DATA_HOME")
		OS.set_environment(key, home)
		var output: Array = []
		var code := OS.execute(OS.get_executable_path(), PackedStringArray([
			"--headless", "--path", ProjectSettings.globalize_path("res://"), scene_file_path, "--", home]), output, true)
		var log_text := "\n".join(output)
		print(log_text.strip_edges())
		get_tree().quit(int(code != 0 or "ERROR:" in log_text or "WARNING:" in log_text or "failures=0" not in log_text))
		return
	if not OS.get_user_data_dir().simplify_path().begins_with(args[0].simplify_path() + "/"):
		get_tree().quit(1)
		return
	_run.call_deferred()


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", description)


func _run() -> void:
	GameManager._change_state(GameManager.GameState.PLAYING)
	UIManager.close_all_blocking()
	SaveSystem.mark_onboard_done()
	SettingsManager.set_setting("autosave", true)
	var actor := Actor.new()
	add_child(actor)
	actor.add_to_group(&"player")
	_check_retry(actor)
	var review := Review.new()
	add_child(review)
	check(review._bridge == null and not review.is_processing(), "headless has no Play dependency")
	var play := PlayFixture.new()
	review._bridge = play
	var banner := preload("res://scenes/ui/district_banner.tscn").instantiate()
	add_child(banner)
	Wave2Flow.start_district(0)
	check(PowerGrid.advance_district(&"suburbs", DistrictData.Stage.FULL), "full restoration")
	Wave2Flow.sync_restored_grid()
	check(banner.visible and banner._restored == 1 and banner._xp > 0 and not banner._saved, "reward before deferred save")
	check(banner.mouse_filter == Control.MOUSE_FILTER_IGNORE and not get_tree().paused, "payoff is non-modal")
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(banner) or not is_instance_valid(review):
		return
	check(banner._saved and banner._stage.text.contains(tr(&"GRID_SAVED")) and SaveSystem.has_save(), "real autosave confirmed")
	check(not review.is_processing(), "first restoration never prompts")
	check(not PowerGrid.advance_district(&"suburbs", DistrictData.Stage.FULL), "no duplicate restoration")
	banner._process(4.0)
	check(not banner.visible and not banner.is_processing(), "banner retires")
	DistrictManager.current_district = "residential"
	Wave2Flow.start_district(1)
	SettingsManager.set_setting("autosave", false)
	check(PowerGrid.advance_district(&"residential", DistrictData.Stage.FULL), "second restoration")
	Wave2Flow.sync_restored_grid()
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(banner) or not is_instance_valid(review):
		return
	check(not banner._saved and not review.is_processing(), "no save claim or review on a skipped write")
	SettingsManager.set_setting("autosave", true)
	SaveSystem._save_restoration(&"residential", DistrictData.Stage.FULL)
	check(banner._saved and banner._stage.text.contains("2/11"), "full district tally")
	banner._process(4.0)
	_check_review(review, play)
	print("RETENTION checks=", checks, " failures=", failures)
	GameManager.quit_game(int(failures != 0))


func _check_retry(actor: Actor) -> void:
	var hazard := Node3D.new()
	add_child(hazard)
	for group: StringName in [&"open_well", &"boss_hazard", &"enemies"]:
		hazard.add_to_group(group)
		SaveSystem._pending_player_pos = Vector3.UP
		check(SaveSystem.consume_pending_player_pos() == Vector3.INF, "entry fallback for " + str(group))
		check(SaveSystem._read_player_pos().is_empty(), "no unsafe saved coordinate")
		hazard.remove_from_group(group)
	hazard.queue_free()
	SaveSystem._pending_player_pos = Vector3.UP
	check(SaveSystem.consume_pending_player_pos() == Vector3.UP and SaveSystem.pending_player_pos() == Vector3.INF, "safe checkpoint consumed once")
	GameManager._respawn_battery = 0
	GameManager.apply_pending_respawn(actor)
	check(actor.hp == 50.0 and actor.battery == 25.0 and actor.grace >= 2.0, "safe retry health and battery floor")
	actor.hp = 75.0
	GameManager.apply_pending_respawn(actor)
	check(actor.hp == 75.0, "normal entry cannot consume retry twice")
	TutorialSystem._on_game_started()
	TutorialSystem._on_game_state_changed(GameManager.GameState.DEAD)
	GameManager.restored_run = true
	TutorialSystem._on_game_started()
	check(TutorialSystem._tutorial_active, "death before first input resumes the guide")
	TutorialSystem._skip_tutorial()


func _check_review(review: Node, play: PlayFixture) -> void:
	check(review.is_processing() and play.prepared == 0, "second victory waits for the payoff")
	review._won_ms -= Review.SETTLE_MS
	review._process(0)
	check(play.prepared > 0 and play.calls == 0, "preparing never launches UI")
	GameManager.pause_game()
	check(not review.is_processing() and play.prepared == 0, "pause cancels pending Play result")
	GameManager.resume_game()
	TutorialSystem._tutorial_active = true
	review._on_checkpoint(&"residential", true)
	check(not review.is_processing(), "no tutorial interruption")
	TutorialSystem._tutorial_active = false
	MusicManager._combat_hold = 5.0
	review._on_checkpoint(&"residential", true)
	check(not review.is_processing(), "combat blocks trigger")
	MusicManager._combat_hold = 0.0
	review._on_state(GameManager.GameState.DEAD)
	review._on_checkpoint(&"residential", true)
	check(not review.is_processing(), "recent death blocks trigger")
	review._death_ms -= Review.RECOVERY_MS
	review._on_checkpoint(&"residential", true)
	review._won_ms -= Review.SETTLE_MS
	review._process(0)
	MusicManager._combat_hold = 1.0
	review._process(0)
	check(play.calls == 0 and not review.is_processing(), "combat during request cancels launch")
	MusicManager._combat_hold = 0.0
	review._on_checkpoint(&"residential", true)
	review._won_ms -= Review.SETTLE_MS
	review._process(0)
	review._process(0)
	check(play.calls == 1 and not review.is_processing(), "one launch after a safe win")
	var now := int(Time.get_unix_time_from_system())
	check(not Review.eligible(review._major, now + Review.COOLDOWN, Review.HISTORY), "same major stays suppressed")
	check(not Review.eligible(review._major + 1, now, Review.HISTORY), "cooldown across versions")
	check(Review.eligible(review._major + 1, now + Review.COOLDOWN, Review.HISTORY), "next major after cooldown")
