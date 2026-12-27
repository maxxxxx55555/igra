extends Node
## Финал игры: появление Архитектора и настоящая победа.
##
## Босс The Architect был полностью написан (boss_3d.gd — три фазы,
## телепорты, призыв теней, обвал балок, экран победы в _trigger_death),
## но во всём проекте не было ни одной строчки, которая бы его создавала.
## Дойти до него было невозможно.
##
## Второй разрыв: PowerGrid._check_victory() объявлял победу в ту же секунду,
## когда последний район дошёл до FULL. Игрок побеждал, не увидев ни босса,
## ни финальной ночи, ни концовки за документы.
##
## Здесь эти два конца связаны так, как описано в GDD §6.3 и §12.4:
##   все 11 районов FULL -> финальная ночь -> Архитектор на электростанции
##   -> его смерть -> GameManager.trigger_win() -> EndingsManager выбирает
##   концовку по документам и секретам.

const BOSS_SCENE: PackedScene = preload("res://scenes/enemies/boss_architect_3d.tscn")

## Где босс появляется относительно игрока, если в районе нет метки BossSpawn.
const SPAWN_OFFSET: Vector3 = Vector3(0.0, 0.0, -14.0)

const ARRIVAL_SEC := 0.9
var _arrival_left := 0.0
var _boss: Node3D = null
var _triggered: bool = false
var _spawn_retries: int = 0
var _spawn_pending: bool = false
var _resolved := false
const DEFEAT_PENDING: StringName = &"runtime_architect_defeat_pending"
var _retry_left := 0.0
## BREAK_REPORT B1: district_entered fires once from DistrictManager.transition_to
## (before WorldRuntime's own deferred load_district swaps in the new district)
## and again from DistrictSceneFactory.build, synchronously, after the new
## district root is already parented. Both reach _on_district_entered.
## Diagnostic-confirmed: FinaleDirector (autoload) connects before WorldRuntime
## (scene node), so its deferred _spawn_boss is queued and runs first, landing
## the boss in the OLD district root a frame before it's queue_free()'d. The
## report predicted this permanently loses the boss (assuming is_instance_valid
## stays true through end-of-frame after queue_free); confirmed instead that
## Godot invalidates it immediately once queue_free() runs on the ancestor, so
## the second (post-rebuild) emit's "already spawned?" check sees false and
## retries into the now-correct district. That's an accident of engine timing,
## not a designed guarantee - anything that changes the order or timing of
## either deferred call would silently reintroduce the loss. Removed the
## dependence on it entirely: _spawn_boss now verifies the resolved root's own
## identity (scene_file_path) before parenting into it, regardless of when or
## how many times it's called. Capped so a genuinely broken transition can't
## retry forever.
const MAX_SPAWN_RETRIES: int = 120
const POWER_STATION_SCENE_PATH: String = "res://scenes/districts/power_station.tscn"

func _ready() -> void:
	name = "FinaleDirector"
	process_mode = Node.PROCESS_MODE_PAUSABLE
	EventBus.district_restored.connect(_on_district_restored)
	EventBus.district_entered.connect(_on_district_entered)
	EventBus.boss_defeated.connect(_on_boss_defeated)
	EventBus.game_started.connect(_on_game_started)

## A new game or a Continue starts from the grid as it is: the flag only says "the night was announced this run".
func _on_game_started() -> void:
	_arrival_left = 0.0
	_triggered = false
	_resolved = false
	SecurityVault.set_guarded_int(DEFEAT_PENDING, 0)
	_retry_left = 0.0
	_spawn_retries = 0
	_spawn_pending = false
	_boss = null

func _on_district_restored(_id: StringName, _stage: int) -> void:
	_begin_final_night()

## The finale follows the grid, not a flag set when the last district was restored: a game loaded with all eleven FULL
## never sees that moment again, and the Architect never came. A new game starts DARK, so he cannot come early either.
func _begin_final_night() -> void:
	if _triggered:
		return
	var pg := get_node_or_null("/root/PowerGrid")
	if pg == null or not pg.all_restored():
		return
	_triggered = true
	if not SecurityVault.campaign_ending().is_empty():
		_resolved = true
		return
	EventBus.final_night_started.emit()
	EventBus.toast_requested.emit(LocalizationManager.t("FINAL_NIGHT_BEGINS"), "objective")
	EventBus.inventory_notice.emit(LocalizationManager.t("FINAL_NIGHT_GOTO_STATION"))
	# Give the restoration cue room before the Architect takes over.
	var dm := get_node_or_null("/root/DistrictManager")
	if dm != null and String(dm.current_district) == "power_station":
		_arrival_left = ARRIVAL_SEC
		_spawn_pending = true

## Босс ждёт игрока на электростанции: приходить туда нужно самому.
func _on_district_entered(district_id: StringName) -> void:
	_begin_final_night()
	if not _triggered or _resolved or district_id != &"power_station":
		_spawn_pending = false
		return
	if not _spawn_pending:
		_arrival_left = ARRIVAL_SEC
	# The first signal may still see the outgoing root. Resolve ownership
	# on the next physics tick, after WorldRuntime swaps its district.
	_spawn_retries = 0
	_spawn_pending = true

# Crossing the final gate requests the encounter. It never manufactures a death
# signal. After a completed save, the same gate can reopen the earned ending
# without emitting game_won or paying its listeners a second time.
func request_encounter() -> bool:
	if not GameManager.is_playing() or DistrictManager.current_district != "power_station" or not PowerGrid.all_restored():
		return false
	var district := _district_root()
	if not is_instance_valid(district) or district.is_queued_for_deletion() or district.scene_file_path != POWER_STATION_SCENE_PATH:
		return false
	_begin_final_night()
	var ending := SecurityVault.campaign_ending()
	if not ending.is_empty():
		_resolved = true
		Wave2Flow.mirror_architect_victory()
		Endings.mark_ended()
		EndingsManager.restore_victory_ending(ending)
		var player := GameManager.player
		if is_instance_valid(player):
			player.set("gameplay_active", false)
		GameManager._change_state(GameManager.GameState.WIN)
		return true
	if has_verified_defeat():
		return _publish_defeat()
	_spawn_pending = true
	_spawn_retries = 0
	return true


func has_verified_defeat() -> bool:
	return _triggered and not _resolved and GameManager.is_playing() and PowerGrid.all_restored() and DistrictManager.current_district == "power_station" and SecurityVault.get_guarded_int(DEFEAT_PENDING) == 1


func _physics_process(delta: float) -> void:
	if not _triggered or _resolved or not GameManager.is_playing() or get_tree().paused:
		return
	if DistrictManager.current_district != "power_station":
		return
	# Continue/rebuild or a late root after the bounded retry burst: only
	# reacquire a genuinely missing actor, never a second live Architect.
	if not _spawn_pending:
		if is_instance_valid(_boss) and _boss.is_inside_tree() and not _boss.is_queued_for_deletion():
			return
		_retry_left -= delta
		if _retry_left > 0.0:
			return
		_retry_left = 1.0
	var player := GameManager.player
	if is_instance_valid(player) and player.is_inside_tree() and not bool(player.get_meta("inside_well", false)) and player.get("_in_hiding") != true:
		if UIManager.is_hud_blocked() or get_tree().has_group(&"onboarding_open") or player.is_queued_for_deletion():
			return
		if _arrival_left > 0.0:
			_arrival_left -= delta
			return
		_spawn_pending = false
		_spawn_boss()


func _spawn_boss() -> void:
	if not _triggered or _resolved or DistrictManager.current_district != "power_station" or not PowerGrid.all_restored() or has_verified_defeat():
		return
	var parent: Node = _district_root()
	if is_instance_valid(_boss) and _boss.is_inside_tree() and not _boss.is_queued_for_deletion() and _boss.get_parent() == parent:
		return
	if not is_instance_valid(parent) or parent.is_queued_for_deletion() or parent.scene_file_path != POWER_STATION_SCENE_PATH:
		# The rebuild that swaps in the power_station scene hasn't finished
		# yet - wait one more idle frame instead of spawning into whatever
		# district is still WorldRuntime's last child (the one about to be
		# freed).
		_spawn_retries += 1
		if _spawn_retries <= MAX_SPAWN_RETRIES:
			_spawn_pending = true
		return
	_spawn_retries = 0
	for existing in parent.get_children():
		if existing is BossMonster and not existing.is_queued_for_deletion() and existing.ai_state != BaseMonster.State.DEAD:
			_boss = existing
			return
	var boss := BOSS_SCENE.instantiate() as BossMonster
	if boss == null:
		return
	parent.add_child(boss)
	boss.player_ref = GameManager.player
	var spawn := boss._teleport_landing(_spawn_position(parent))
	if spawn.is_finite():
		boss.global_position = spawn
	else:
		boss.global_position = _spawn_position(parent)
		boss._teleport_near_player()
	_boss = boss
	# Fade in only the boss's beam reflections. No extra light or global exposure change.
	var eyes := boss._glint_mat
	if eyes != null and not bool(SettingsManager.get_setting("reduce_flash", false)):
		var shine: float = eyes.get_shader_parameter(&"shine")
		eyes.set_shader_parameter(&"shine", 0.0)
		boss.create_tween().set_trans(Tween.TRANS_SINE).tween_property(eyes, "shader_parameter/shine", shine, 1.2)
	EventBus.enemy_spawned.emit(boss)
	EventBus.boss_spawned.emit()
	EventBus.toast_requested.emit(LocalizationManager.t("BOSS_APPEARS"), "danger")

func _district_root() -> Node:
	if not is_inside_tree() or is_queued_for_deletion():
		return null
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var wr = tree.root.find_child("WorldRuntime", true, false)
	if wr != null and "_district_root" in wr:
		return wr.get("_district_root") as Node
	return tree.current_scene

func _spawn_position(parent: Node) -> Vector3:
	var marker := parent.get_node_or_null("BossSpawn")
	if marker is Node3D:
		return (marker as Node3D).global_position
	var player := get_tree().get_first_node_in_group("player")
	if player is Node3D:
		var p: Node3D = player as Node3D
		return p.global_position + p.global_transform.basis * SPAWN_OFFSET
	return Vector3(0.0, 0.0, -14.0)

func _on_boss_defeated() -> void:
	if not _triggered or _resolved or not GameManager.is_playing() or DistrictManager.current_district != "power_station":
		return
	var actor := _boss as BossMonster
	if not is_instance_valid(actor) or not actor.is_inside_tree() or actor.get_parent() != _district_root():
		return
	if actor.hp > 0.0 or actor.phase != BossMonster.Phase.P3 or not actor._encounter_ended or not PowerGrid.all_restored():
		return
	SecurityVault.set_guarded_int(DEFEAT_PENDING, 1)
	_publish_defeat()

func _publish_defeat() -> bool:
	if not has_verified_defeat():
		return false
	if not SecurityVault.record_architect_defeat(EndingsManager.preview_victory_ending()):
		EventBus.toast_requested.emit(LocalizationManager.t("SAVE_FAILED_STORAGE"), "danger")
		return false
	_resolved = true
	SecurityVault.set_guarded_int(DEFEAT_PENDING, 0)
	_spawn_pending = false
	_boss = null
	_arrival_left = 0.0
	Wave2Flow.mirror_architect_victory()
	SaveSystem.autosave()
	if UIManager.is_hud_blocked():
		UIManager.close_all_blocking()
	GameManager.trigger_win()
	return true

func _exit_tree() -> void:
	for pair: Array in [[EventBus.district_restored, _on_district_restored], [EventBus.district_entered, _on_district_entered], [EventBus.boss_defeated, _on_boss_defeated], [EventBus.game_started, _on_game_started]]:
		var event: Signal = pair[0]
		var handler: Callable = pair[1]
		if event.is_connected(handler):
			event.disconnect(handler)
	_spawn_pending = false
	_boss = null
