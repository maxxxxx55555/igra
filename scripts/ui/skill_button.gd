extends Button
class_name SkillButton

const KIT := preload("res://scripts/ui/inv_kit.gd")
const ITEM_ICONS := preload("res://scripts/ui/item_icons.gd")
## The thing that stands for a skill: the same painted pictures as in the pack.
const PICTURES: Dictionary[StringName, StringName] = {
	&"damage_boost_1": &"pistol", &"damage_boost_2": &"shotgun", &"crit_chance": &"scope_lens", &"fire_rate": &"rifle", &"reload_speed": &"icon_ammo",
	&"max_health": &"icon_health", &"health_regen": &"medkit", &"stamina_boost": &"icon_stamina", &"move_speed": &"icon_boot",
	&"battery_capacity": &"icon_battery", &"light_radius": &"flashlight", &"inventory_space": &"backpack", &"loot_luck": &"lockpick", &"xp_boost": &"document",
	&"stealth": &"icon_eye", &"silent_steps": &"rag_cloth", &"quiet_pace": &"fabric", &"low_profile": &"makeshift_lamp", &"cold_trail": &"icon_watch",
}

signal unlock_requested(skill_id: StringName)

@onready var name_label: Label = $VBoxContainer/NameLabel
@onready var desc_label: Label = $VBoxContainer/DescLabel
@onready var cost_label: Label = $VBoxContainer/HBoxContainer/CostLabel
@onready var level_label: Label = $VBoxContainer/HBoxContainer/LevelLabel
@onready var req_label: Label = $VBoxContainer/ReqLabel

var _skill_id: StringName
var _skill_data: Dictionary

func setup(skill_id: StringName, skill_data: Dictionary) -> void:
	_skill_id = skill_id
	_skill_data = skill_data
	# Wave 2: larger centred cards on the tactical panel, using only the
	# canonical type scale so UI_CONSISTENCY stays green.
	custom_minimum_size = Vector2(236.0, 128.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var body := $VBoxContainer as VBoxContainer
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.offset_left = 16.0
	body.offset_right = -16.0
	body.offset_top = 8.0
	body.offset_bottom = -8.0
	body.add_theme_constant_override("separation", 6)
	name_label.add_theme_font_override("font", ThemeProvider.heading_font())
	desc_label.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	for label: Label in [cost_label, req_label]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	level_label.autowrap_mode = TextServer.AUTOWRAP_OFF  # one word: it takes its width, the price wraps
	body.minimum_size_changed.connect(_fit_card)
	$VBoxContainer/HBoxContainer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_BUTTON)
	name_label.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_BUTTON)
	desc_label.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_BODY)
	req_label.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_SMALL)

	var picture := ITEM_ICONS.lit(PICTURES[skill_id], 0.0)
	picture.name = "IconTex"
	picture.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	add_child(picture)
	fit(false)

	pressed.connect(_on_pressed)
	refresh()

## The same card in a short window: smaller picture, closer lines, one full row plus the top of the next.
func fit(compact: bool) -> void:
	var body := $VBoxContainer as VBoxContainer
	body.add_theme_constant_override("separation", 2 if compact else 6)
	var side := 56.0 if compact else 104.0
	body.offset_left = side + (14.0 if compact else 26.0)
	body.offset_right = -10.0 if compact else -16.0
	var picture := get_node_or_null(^"IconTex") as Control
	if picture != null:
		picture.offset_left = 8.0 if compact else 16.0
		picture.offset_right = picture.offset_left + side
		picture.offset_top = -side * 0.5
		picture.offset_bottom = side * 0.5
	name_label.add_theme_font_size_override("font_size", 16 if compact else ThemeProvider.FONT_SIZE_BUTTON)
	for label: Label in [desc_label, cost_label, level_label]:
		label.add_theme_font_size_override("font_size", 16 if compact else ThemeProvider.FONT_SIZE_BODY)
	req_label.add_theme_font_size_override("font_size", 16 if compact else ThemeProvider.FONT_SIZE_SMALL)
	_fit_card()


func _fit_card() -> void:
	var body := $VBoxContainer as VBoxContainer
	custom_minimum_size.y = maxf(104.0, ceilf(body.get_combined_minimum_size().y) + 16.0)

func refresh() -> void:
	# PHASE 4 (live language switch): name/desc/cost were only set once in
	# setup() and never retranslated - stale after Settings -> Language
	# while this tab stayed open. refresh() already runs on every
	# unlock and on SkillTreeUI's language_changed hook, so redo them here.
	name_label.text = LocalizationManager.t(_skill_data.name)
	desc_label.text = LocalizationManager.t(_skill_data.description)
	if _skill_id == &"loot_luck":
		desc_label.text = LocalizationManager.t("ENC_STAT_LOOT") + "  +1"
	cost_label.text = LocalizationManager.tf("SKILL_COST_SP", [_skill_data.cost])
	var level = SkillTreeManager.get_skill_level(_skill_id)
	var max_level = _skill_data.max_level
	var can_unlock = SkillTreeManager.can_unlock(_skill_id)
	if level < max_level and (can_unlock or _skill_data.requires.is_empty()):
		desc_label.text += "\n" + _preview(level)

	disabled = not can_unlock
	req_label.text = ""
	tooltip_text = ""
	if level > 0:
		level_label.text = LocalizationManager.tf("SKILL_LEVEL_FMT", [level, max_level])
	else:
		level_label.text = LocalizationManager.t("SKILL_AVAILABLE" if can_unlock else "SKILL_LOCKED")
	if level >= max_level:
		tooltip_text = LocalizationManager.t("SKILL_ALREADY_UNLOCKED")
	elif not can_unlock:
		var missing: PackedStringArray = []
		for required in _skill_data.requires:
			if not SkillTreeManager.is_unlocked(required):
				var data := _get_skill_data(required)
				if not data.is_empty():
					missing.append(LocalizationManager.t(data.name))
		req_label.text = LocalizationManager.t("SKILL_NOT_ENOUGH_POINTS") if missing.is_empty() else LocalizationManager.tf("SKILL_REQUIRES", [", ".join(missing)])
	req_label.visible = not req_label.text.is_empty()
	_fit_card()
	# A locked card dims its decoration (the disabled stylebox and the icon), never its text: modulating the whole
	# button dropped the small Requires line under 3:1. The requirement reads in the lifted danger colour instead.
	modulate.a = 1.0
	var icon_rect := get_node_or_null(^"IconTex") as CanvasItem
	if icon_rect != null:
		icon_rect.modulate.a = 0.70 if disabled and level == 0 else 1.0
	req_label.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER_TEXT)
	var owned: bool = level > 0
	var maxed: bool = level >= max_level
	name_label.add_theme_color_override("font_color", UnslopThemeStyler.GOLD_HOT if maxed else (KIT.AMBER if owned else KIT.TEXT))
	level_label.add_theme_color_override("font_color", UnslopThemeStyler.EMERALD.lightened(0.28) if maxed else (KIT.AMBER if can_unlock else KIT.TEXT))
	cost_label.visible = not maxed
	cost_label.add_theme_color_override("font_color", KIT.TEXT)
	for state: StringName in [&"normal", &"disabled", &"hover", &"pressed", &"hover_pressed", &"focus"]:
		var fill := KIT.RAISED if (owned or state == &"hover" or state == &"focus") else (KIT.PANEL if can_unlock else Color(UnslopThemeStyler.COAL, 0.96))
		var edge := UnslopThemeStyler.EMERALD if maxed else (ThemeProvider.COLOR_AMBER_DIM if owned else ThemeProvider.COLOR_BORDER)
		var face := KIT.box(fill, edge, 1, 2)
		if maxed:
			face.border_width_left = 3
			face.border_color = UnslopThemeStyler.EMERALD.lightened(0.18) if state == &"hover" else UnslopThemeStyler.EMERALD
		elif can_unlock:
			face.border_width_left = 4
			face.border_color = UnslopThemeStyler.GOLD_HOT if state in [&"hover", &"focus"] else KIT.AMBER
			face.bg_color = KIT.RAISED if state in [&"hover", &"pressed", &"hover_pressed"] else KIT.PANEL
		elif owned:
			face.border_width_left = 3
			face.border_color = KIT.AMBER if state in [&"hover", &"focus"] else ThemeProvider.COLOR_AMBER_DIM
		if state == &"focus":
			face.set_border_width_all(2)
			face.border_color = UnslopThemeStyler.GOLD_HOT
		face.bg_color = Color(face.bg_color, 1.0)
		add_theme_stylebox_override(state, face)

func _on_pressed() -> void:
	if not self.disabled:
		unlock_requested.emit(_skill_id)

func _get_skill_data(skill_id: StringName) -> Dictionary:
	for tree in SkillTreeManager.get_all_trees().values():
		if tree.skills.has(skill_id):
			return tree.skills[skill_id]
	return {}

func _preview(level: int) -> String:
	var step := float(_skill_data.effect_per_level)
	var before := step * level
	var player := get_tree().get_first_node_in_group("player")
	var stats := player.get("stats") as PlayerStats if player != null else null
	if stats == null:
		stats = preload("res://data/balance/player_stats.tres")
	match _skill_id:
		&"max_health":
			before = stats.max_hp
		&"stamina_boost":
			before = stats.stamina_max
		&"battery_capacity":
			before = float(player.get("battery_max")) if player != null else 100.0 * (1.0 + ProgressTracker.battery_bonus) + before
		&"inventory_space":
			before = InventoryManager.slots.size()
			step = minf(step, InventoryManager.MAX_SAVED_SLOTS - before)
		&"move_speed":
			before = stats.walk_speed
			step *= before
		&"health_regen":
			# Cycle 53 balance: 0.18 HP/s after 25 s out of combat, 22% base cap, +1.5% per rank, max 25%.
			before = minf(25.0, 22.0 + 1.5 * float(level))
			step = minf(1.5, maxf(0.0, 25.0 - before))
		&"loot_luck":
			# DistrictLoot adds one common roll per level.
			before = level
			step = 1.0
		_:
			match _skill_id:
				&"damage_boost_1", &"damage_boost_2":
					var ranks := SkillTreeManager.get_skill_level(&"damage_boost_1") + SkillTreeManager.get_skill_level(&"damage_boost_2")
					var mult := NewGamePlus.get_player_damage_multiplier()
					before = (1.0 + step * ranks) * mult
					step *= mult
				&"xp_boost":
					var mult := NewGamePlus.get_xp_multiplier()
					before = (1.0 + before) * mult
					step *= mult
				&"silent_steps", &"cold_trail", &"low_profile":
					before = 1.0 - before
					step = -step
				&"fire_rate", &"reload_speed":
					# The skills reduce the interval between actions.
					return _percent_delta(1.0 / (1.0 - before), 1.0 / (1.0 - before - step))
				&"crit_chance":
					pass
				_:
					before += 1.0
			return _percent_delta(before, before + step)
	return "%s › %s" % [String.num(before, 2), String.num(before + step, 2)]

func _percent_delta(before: float, after: float) -> String:
	return "%s%% › %s%%" % [String.num(before * 100.0, 1), String.num(after * 100.0, 1)]
