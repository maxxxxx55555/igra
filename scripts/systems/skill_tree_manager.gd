extends Node

signal skill_unlocked(skill_id: StringName)
signal skill_xp_gained(skill_id: StringName, amount: int)

const SKILL_TREES: Dictionary = {
	"combat": {
		"name": "Combat",
		"skills": {
			"damage_boost_1": {
				"name": "SKILL_DAMAGE_BOOST_1_NAME",
				"description": "SKILL_DAMAGE_BOOST_1_DESC",
				"cost": 1,
				"requires": [],
				"max_level": 3,
				"effect_per_level": 0.1
			},
			"damage_boost_2": {
				"name": "SKILL_DAMAGE_BOOST_2_NAME",
				"description": "SKILL_DAMAGE_BOOST_2_DESC",
				"cost": 2,
				"requires": ["damage_boost_1"],
				"max_level": 3,
				"effect_per_level": 0.1
			},
			"crit_chance": {
				"name": "SKILL_CRIT_CHANCE_NAME",
				"description": "SKILL_CRIT_CHANCE_DESC",
				"cost": 2,
				"requires": ["damage_boost_1"],
				"max_level": 3,
				"effect_per_level": 0.05
			},
			"fire_rate": {
				"name": "SKILL_FIRE_RATE_NAME",
				"description": "SKILL_FIRE_RATE_DESC",
				"cost": 2,
				"requires": [],
				"max_level": 2,
				"effect_per_level": 0.15
			},
			"reload_speed": {
				"name": "SKILL_RELOAD_SPEED_NAME",
				"description": "SKILL_RELOAD_SPEED_DESC",
				"cost": 1,
				"requires": ["fire_rate"],
				"max_level": 2,
				"effect_per_level": 0.25
			},
		}
	},
	"survival": {
		"name": "Survival",
		"skills": {
			"max_health": {
				"name": "SKILL_MAX_HEALTH_NAME",
				"description": "SKILL_MAX_HEALTH_DESC",
				"cost": 1,
				"requires": [],
				"max_level": 3,
				"effect_per_level": 20
			},
			"health_regen": {
				"name": "SKILL_HEALTH_REGEN_NAME",
				"description": "SKILL_HEALTH_REGEN_DESC",
				"cost": 2,
				"requires": ["max_health"],
				"max_level": 2,
				"effect_per_level": 2
			},
			"stamina_boost": {
				"name": "SKILL_STAMINA_BOOST_NAME",
				"description": "SKILL_STAMINA_BOOST_DESC",
				"cost": 1,
				"requires": [],
				"max_level": 2,
				"effect_per_level": 30
			},
			"battery_capacity": {
				"name": "SKILL_BATTERY_CAPACITY_NAME",
				"description": "SKILL_BATTERY_CAPACITY_DESC",
				"cost": 1,
				"requires": [],
				"max_level": 2,
				"effect_per_level": 25
			},
			"light_radius": {
				"name": "SKILL_LIGHT_RADIUS_NAME",
				"description": "SKILL_LIGHT_RADIUS_DESC",
				"cost": 1,
				"requires": ["battery_capacity"],
				"max_level": 2,
				"effect_per_level": 0.2
			},
		}
	},
	"utility": {
		"name": "Utility",
		"skills": {
			"inventory_space": {
				"name": "SKILL_INVENTORY_SPACE_NAME",
				"description": "SKILL_INVENTORY_SPACE_DESC",
				"cost": 1,
				"requires": [],
				"max_level": 3,
				"effect_per_level": 5
			},
			"move_speed": {
				"name": "SKILL_MOVE_SPEED_NAME",
				"description": "SKILL_MOVE_SPEED_DESC",
				"cost": 1,
				"requires": [],
				"max_level": 2,
				"effect_per_level": 0.1
			},
			"xp_boost": {
				"name": "SKILL_XP_BOOST_NAME",
				"description": "SKILL_XP_BOOST_DESC",
				"cost": 2,
				"requires": [],
				"max_level": 2,
				"effect_per_level": 0.15
			},
			"loot_luck": {
				"name": "SKILL_LOOT_LUCK_NAME",
				"description": "SKILL_LOOT_LUCK_DESC",
				"cost": 2,
				"requires": ["xp_boost"],
				"max_level": 2,
				"effect_per_level": 0.2
			},
		}
	},
	## PLAN.md Stage 3: 4th branch (GDD §8 wants 4, project had 3). Built on
	## the two real, already-live stealth mechanics (player_3d.gd's noise
	## emission, base_monster.gd's investigate-timer) rather than a new
	## visibility-multiplier system that doesn't exist anywhere in the
	## codebase yet - reuse before writing.
	"stealth": {
		"name": "Stealth",
		"skills": {
			"silent_steps": {
				"name": "SKILL_SILENT_STEPS_NAME",
				"description": "SKILL_SILENT_STEPS_DESC",
				"cost": 1,
				"requires": [],
				"max_level": 3,
				"effect_per_level": 0.15
			},
			"cold_trail": {
				"name": "SKILL_COLD_TRAIL_NAME",
				"description": "SKILL_COLD_TRAIL_DESC",
				"cost": 2,
				"requires": ["silent_steps"],
				"max_level": 2,
				"effect_per_level": 0.2
			},
			## docs/DESIGN_AUDIT_ARENA.md P2: avoidance-only choices, not combat
			## replacements. requires silent_steps (unlocked, not maxed).
			"low_profile": {
				"name": "SKILL_LOW_PROFILE_NAME",
				"description": "SKILL_LOW_PROFILE_DESC",
				"cost": 2,
				"requires": ["silent_steps"],
				"max_level": 2,
				"effect_per_level": 0.10
			},
			"quiet_pace": {
				"name": "SKILL_QUIET_PACE_NAME",
				"description": "SKILL_QUIET_PACE_DESC",
				"cost": 1,
				"requires": ["silent_steps"],
				"max_level": 2,
				"effect_per_level": 0.10
			},
		}
	}
}

var _unlocked_skills: Dictionary = {}  # skill_id -> level
var _skill_points: int = 0

var _publishing := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Restore the authoritative ranks before the first periodic integrity check.
	_skill_points = SecurityVault.get_guarded_int(&"skill_points")
	sync_from_vault()


# Loading an authenticated legacy slot may seed the run once, not overwrite a newer transaction.
func clean_skills(raw: Variant) -> Dictionary:
	var ranks := {}
	if not raw is Dictionary:
		return ranks
	for tree: Dictionary in SKILL_TREES.values():
		for id: String in tree.skills:
			var level := ProgressTracker.bounded_count(raw.get(id, 0), int(tree.skills[id].max_level))
			if level > 0:
				ranks[id] = level
	for tree: Dictionary in SKILL_TREES.values():
		for id: String in tree.skills:
			for prerequisite: String in tree.skills[id].requires:
				if not ranks.has(prerequisite):
					ranks.erase(id)
	return ranks


func sync_from_vault() -> void:
	var row := SecurityVault.run_economy()
	if row.is_empty():
		return
	_skill_points = int(row.points)
	_unlocked_skills = row.ranks.duplicate()


func reconcile_ranks() -> bool:
	if _publishing:
		return true
	var row := SecurityVault.run_economy()
	if row.is_empty() or (row.ranks == _unlocked_skills and int(row.points) == _skill_points):
		return true
	sync_from_vault()
	return false


func _ensure_bound() -> bool:
	return not SecurityVault.run_economy().is_empty() or SaveSystem.ensure_live_economy()


func add_skill_points(amount: Variant) -> void:
	if _publishing or not (amount is int or amount is float) or not is_finite(float(amount)) or absf(float(amount)) > 9999.0 or floorf(float(amount)) != float(amount):
		return
	if not _ensure_bound():
		return
	sync_from_vault()
	var next := clampi(_skill_points + int(amount), 0, 9999)
	if next == _skill_points:
		return
	var paid_level := XpManager.get_level() if int(amount) == 1 and IntegrityGuard.awarding_xp else -1
	if not SecurityVault.adjust_skill_points(int(amount), _skill_points, paid_level):
		return
	_skill_points = next
	_publishing = true
	EventBus.settings_changed.emit("skill_points", _skill_points)
	_publishing = false


func get_skill_points() -> int:
	return _skill_points


func is_unlocked(skill_id: StringName) -> bool:
	return get_skill_level(skill_id) > 0


func get_skill_level(skill_id: StringName) -> int:
	return _unlocked_skills.get(skill_id, 0)


func price_for_rank(skill_id: StringName, ranks: Dictionary, points: int) -> int:
	for tree: Dictionary in SKILL_TREES.values():
		if tree.skills.has(skill_id):
			var skill: Dictionary = tree.skills[skill_id]
			if not skill.cost is int or skill.cost <= 0 or int(ranks.get(skill_id, 0)) >= int(skill.max_level) or points < int(skill.cost):
				return 0
			for req: String in skill.requires:
				if int(ranks.get(req, 0)) <= 0:
					return 0
			return int(skill.cost)
	return 0


func can_unlock(skill_id: StringName) -> bool:
	return not _publishing and price_for_rank(skill_id, _unlocked_skills, _skill_points) > 0


func unlock_skill(skill_id: StringName) -> bool:
	if _publishing or not _ensure_bound() or not SecurityVault.purchase_skill(skill_id):
		return false
	_publishing = true
	sync_from_vault()
	_apply_skill_effect(skill_id, get_skill_level(skill_id))
	skill_unlocked.emit(skill_id)
	EventBus.settings_changed.emit("skill_points", _skill_points)
	_publishing = false
	return true


## BREAK_REPORT B3: is_replay distinguishes the two callers. unlock_skill()
## (a player spending a real skill point) always passes false - the effect
## needs to actually happen. reapply_all_effects() (every player _ready(),
## i.e. every New Game/Restart/Continue) passes true, replaying every
## unlocked skill from level 1 so effects that live on the player node or
## its (now resource_local_to_scene) stats resource - which are genuinely
## fresh each time - get restored. Effects that target persistent AUTOLOAD
## state (InventoryManager.add_slots()) must NOT replay: that state was
## already permanently applied the one time the skill was bought and never
## resets on its own, so replaying it stacked +5 slots on every restart.
func _apply_skill_effect(skill_id: StringName, level: int, is_replay: bool = false) -> void:
	# Apply effects to player
	var player = get_tree().get_first_node_in_group("player")
	if not player:
		return

	match skill_id:
		"max_health":
			if player.stats:
				player.stats.max_hp += 20
		"stamina_boost":
			if player.stats:
				player.stats.stamina_max += 30
		"battery_capacity":
			if player.has_method("refresh_battery_max"):
				player.refresh_battery_max()
		"light_radius":
			if player.has_method("refresh_flashlight_range"):
				player.refresh_flashlight_range()
		"inventory_space":
			var per_level: int = int(SKILL_TREES["utility"]["skills"]["inventory_space"]["effect_per_level"])
			if is_replay:
				# the loaded pack already has them; a pack saved before the skill was bought still gets them
				InventoryManager.ensure_slots(InventoryManager.stats.base_slots + per_level * level)
			else:
				InventoryManager.add_slots(per_level)
		"move_speed":
			if player.stats:
				player.stats.walk_speed *= 1.1
				player.stats.run_speed *= 1.1

## Static audit 2026-09-08: load_data() below used to call
## _apply_skill_effect() itself, at a moment (SaveSystem's data-parse phase)
## that runs BEFORE the player node exists - it silently no-op'd for every
## "push once" skill above every single time a save was loaded, since
## get_tree().get_first_node_in_group("player") was always empty. Split out
## so player_3d.gd can call this once its own _ready() confirms the player
## actually exists. Also fixes a second bug in the same loop: a stored
## level N only replayed the per-level effect once instead of N times.
func reapply_all_effects() -> void:
	for skill_id in _unlocked_skills:
		var level: int = int(_unlocked_skills[skill_id])
		for lvl in range(1, level + 1):
			_apply_skill_effect(skill_id, lvl, true)

func get_tree_data(tree_id: StringName) -> Dictionary:
	return SKILL_TREES.get(tree_id, {}).duplicate(true)

func get_all_trees() -> Dictionary:
	return SKILL_TREES.duplicate(true)

func get_unlocked_skills() -> Dictionary:
	return _unlocked_skills.duplicate()

## Тот же пробел, что и у XpManager: reset_all() никогда сюда не заглядывал —
## очки/разблокированные скиллы переживали "новую игру".
func reset() -> void:
	sync_from_vault()


func save_data() -> Dictionary:
	return {"unlocked_skills": _unlocked_skills.duplicate(), "skill_points": _skill_points}


func load_data(_data: Dictionary) -> void:
	# The save owner bound a fresh, migrated, or already-recorded run before hydration.
	sync_from_vault()

func _max_level_for(skill_id: StringName) -> int:
	for tree: Dictionary in SKILL_TREES.values():
		if tree.skills.has(skill_id):
			return int(tree.skills[skill_id].max_level)
	return 0
