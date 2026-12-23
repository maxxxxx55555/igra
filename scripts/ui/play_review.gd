extends Node
## An optional Play flow. No pre-prompt, rating request, reward or pause.
## One short opportunity after a real, saved restoration. Never queue it for later.
const HISTORY := "user://play_review.cfg"
const COOLDOWN := 90 * 86400
const RECOVERY_MS := 90000
const SETTLE_MS := 6500
const EXPIRE_MS := 15000

var _bridge: Object
var _district: StringName
var _won_ms := 0
var _death_ms := -RECOVERY_MS
var _ticket := 0
var _requested := false
var _major := int(str(ProjectSettings.get_setting("application/config/version", "0")).get_slice(".", 0))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	if OS.has_feature("android") and DisplayServer.get_name() != "headless" and Engine.has_singleton("MapRewardAds"):
		_bridge = Engine.get_singleton("MapRewardAds")
	SaveSystem.district_checkpoint.connect(_on_checkpoint)
	EventBus.game_state_changed.connect(_on_state)
	EventBus.district_entered.connect(_cancel.unbind(1))
	EventBus.player_damaged.connect(_cancel.unbind(1))
	EventBus.player_detected.connect(_cancel.unbind(1))
	InputService.attack_requested.connect(_cancel)


func _on_state(state: int) -> void:
	if state == GameManager.GameState.DEAD:
		_death_ms = Time.get_ticks_msec()
	if state != GameManager.GameState.PLAYING:
		_cancel()


func _on_checkpoint(id: StringName, saved: bool) -> void:
	if not saved or not is_instance_valid(_bridge):
		return
	for method: StringName in [&"prepareReview", &"reviewReady", &"cancelReview", &"launchReview"]:
		if not _bridge.has_method(method):
			return
	if PowerGrid.get_stage(id) != DistrictData.Stage.FULL or Wave2Flow.get_completed_districts().size() < 2:
		return
	_cancel()
	_district = id
	_won_ms = Time.get_ticks_msec()
	if not _safe_now() or not eligible(_major, int(Time.get_unix_time_from_system()), HISTORY):
		_cancel()
		return
	_ticket += 1
	set_process(true)


static func eligible(major: int, now: int, path: String) -> bool:
	if major < 1 or now < COOLDOWN:
		return false
	if not FileAccess.file_exists(path):
		return true
	var history := ConfigFile.new()
	if history.load(path) != OK:
		return false
	var last: Variant = history.get_value("play", "major", 0)
	var when: Variant = history.get_value("play", "utc", 0)
	return last is int and when is int and major > last and now - when >= COOLDOWN


func _safe_now() -> bool:
	if not GameManager.is_playing() or get_tree().paused or GameManager.is_changing_run() or Routes.is_changing():
		return false
	if _district != StringName(DistrictManager.current_district) or Wave2Flow.get_state() != Wave2Flow.STATE_GATE:
		return false
	if Time.get_ticks_msec() - _death_ms < RECOVERY_MS or UIManager.is_hud_blocked() or MapBonuses.ad_in_progress():
		return false
	if TutorialSystem._tutorial_active or get_tree().has_group(&"onboarding_open") or not SaveSystem.is_onboard_done():
		return false
	if MusicManager.is_in_combat() or InputService.attack_held or get_tree().has_group(&"architect"):
		return false
	var actor := GameManager.player
	if not is_instance_valid(actor) or not actor.gameplay_active or actor.hp <= 0 or actor.get_meta("inside_well", false):
		return false
	for enemy in get_tree().get_nodes_in_group(&"enemies"):
		if enemy is BaseMonster and enemy.ai_state in [BaseMonster.State.CHASE, BaseMonster.State.ATTACK]:
			return false
	return true


func _process(_delta: float) -> void:
	var age := Time.get_ticks_msec() - _won_ms
	if age > EXPIRE_MS or not _safe_now() or not is_instance_valid(_bridge):
		_cancel()
		return
	if age < SETTLE_MS:
		return
	if not _requested:
		var banner := get_tree().get_first_node_in_group(&"district_banner") as Control
		if banner != null and banner.is_visible_in_tree():
			return
		_requested = true
		_bridge.call("prepareReview", _ticket)
		return
	if _bridge.call("reviewReady", _ticket) != true:
		return
	# Commit before launch, even if Play later elects to show no UI.
	var now := int(Time.get_unix_time_from_system())
	if not eligible(_major, now, HISTORY):
		_cancel()
		return
	var history := ConfigFile.new()
	history.set_value("play", "major", _major)
	history.set_value("play", "utc", now)
	if history.save(HISTORY) != OK:
		_cancel()
		return
	_requested = false
	set_process(false)
	_bridge.call("launchReview", _ticket)


func _cancel() -> void:
	if _requested and is_instance_valid(_bridge):
		_bridge.call("cancelReview", _ticket)
	_requested = false
	set_process(false)
