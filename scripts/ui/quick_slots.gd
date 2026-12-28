extends RefCounted
## The six keys of the quick bar (GDD 24.1 and 9.7) and the item each one uses. The defaults are the bar's own order; the
## player rewires a key by dragging an item from the inventory onto its slot, and SettingsManager keeps the six ids as one
## setting. Whatever it holds is checked on every read: a hand-edited or old file falls back to the defaults.
## C8 (v1.0.0-ship): the bar shows only what the player has (visible_slots): the flashlight, then the guns and items as they are found.

const KEY: String = "quick_slots"
const SLOTS: int = 6
## Weapon x2, battery, medkit, area-denial throw, flashlight. Preserve established bindings.
const DEFAULTS: Array = [&"pistol", &"rifle", &"battery", &"medkit", &"molotov", &"flashlight"]
## The two weapon slots and the guns each one cycles through (GDD 18: pistol, rifle, shotgun); hud_3d.gd keeps the same list as _WEAPON_SLOTS.
const GUN_GROUPS: Array = [[&"pistol"], [&"rifle", &"shotgun"]]

## The mark on a cell that what it holds is in the hands.
const HELD: StringName = &"held"

## A plate of dark glass under every cell in use, the one in the hands in a sodium rim. All of them come from the picture of the touch
## keys, so the row costs one draw.
static func glass(bar: HBoxContainer) -> void:
	bar.sort_children.connect(bar.queue_redraw)
	bar.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	bar.draw.connect(func() -> void:
		for cell: Node in bar.get_children():
			if cell is Control and (cell as Control).visible:
				var face := PubgTouchArcLayout.face(&"SlotHeld" if cell.get_meta(HELD, false) else &"Slot")
				bar.draw_texture_rect_region(face.atlas, (cell as Control).get_rect().grow(1.0), face.region))

## What lies in a cell: a silhouette from the same picture as the plate under it, so a full row still goes out in one batch.
static func draw_mark(art: Control, item_id: StringName) -> void:
	var face := PubgTouchArcLayout.face(StringName("Item_" + ItemDatabase.ICON_ALIASES.get(item_id, item_id)))
	if face == null:  # nothing else can be bound today; the painted picture of the bag is the answer to a new item
		preload("res://scripts/ui/item_icons.gd").draw_icon(art, item_id, 38.0)
		return
	var mark := TextureRect.new()
	mark.name = "Mark_" + item_id
	mark.texture = face
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.position = -art.position - Vector2.ONE
	mark.size = PubgTouchArcLayout.SLOT_SIZE + Vector2(2.0, 2.0)
	art.add_child(mark)

## The answer to a tap or a key: the item gives under the finger and springs back. The art moves, not the
## cell, because the bar's container owns the cell. Reduce UI Motion keeps it still.
static func pulse(slot: Control, calm: bool) -> void:
	var art := slot.get_node_or_null("IconParent") as Control if slot != null else null
	if art == null or calm or not art.is_visible_in_tree():
		return
	if art.has_meta(&"slot_pulse"):
		var old: Variant = art.get_meta(&"slot_pulse")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	art.pivot_offset = art.size * 0.5
	art.scale = Vector2.ONE * 0.88
	var tween := art.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.tween_property(art, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	art.set_meta(&"slot_pulse", tween)

## Stateless: the inventory screen owns the settings signal and disconnects on
## exit. Keep no session snapshot here; every read validates the six bindings.
static func read() -> Array:
	var saved: Variant = SettingsManager.get_setting(KEY, null)
	if typeof(saved) != TYPE_ARRAY or (saved as Array).size() != SLOTS:
		return DEFAULTS.duplicate()
	var bound: Array = []
	for entry in (saved as Array):
		if not (entry is String or entry is StringName):
			return DEFAULTS.duplicate()
		var item_id := StringName(entry)
		if item_id != DEFAULTS[bound.size()] and not can_bind(item_id):
			return DEFAULTS.duplicate()
		bound.append(item_id)
	return bound

## Do not bind a material or a nominal consumable without a Use action.
static func can_bind(item_id: StringName) -> bool:
	var data := ItemDatabase.get_item(item_id)
	return InventoryManager.supports_use(data)

static func bind(index: int, item_id: StringName) -> void:
	if index < 0 or index >= SLOTS or (item_id != DEFAULTS[index] and not can_bind(item_id)):
		return
	var bound: Array = read()
	if bound[index] == item_id:
		return
	bound[index] = item_id
	SettingsManager.set_setting(KEY, bound)

## Puts a slot back to its default item.
static func clear(index: int) -> void:
	if index >= 0 and index < SLOTS:
		bind(index, DEFAULTS[index])

## The guns a weapon id cycles through (GUN_GROUPS); empty for anything that is not a gun.
static func group_of(item_id: StringName) -> Array:
	for group: Array in GUN_GROUPS:
		if group.has(item_id):
			return group
	return []

## The item a slot stands for right now: of its guns the drawn one, else the first one owned. A lone shotgun is not a rifle.
static func shown_item(item_id: StringName, held: StringName) -> StringName:
	var group: Array = group_of(item_id)
	if group.has(held):
		return held
	for gun: StringName in group:
		if ProgressTracker.has_weapon(String(gun)):
			return gun
	return item_id

## P1-04.01: Primary held weapon only — never return flashlight as a competing held weapon
## (off-hand torch beam state is shown distinctly via active torch styling).
static func held_item(player: Node) -> StringName:
	if player == null:
		return &""
	var weapons := player.get_node_or_null(^"WeaponManager") as WeaponManager
	if weapons != null and weapons.has_weapon_equipped():
		return weapons.equipped
	return &""

static func owns(item_id: StringName) -> bool:
	var group: Array = group_of(item_id)
	if group.is_empty():
		return item_id == &"flashlight" or InventoryManager.count_of(item_id) > 0
	return group.any(func(gun: StringName) -> bool: return ProgressTracker.has_weapon(String(gun)))

## The count under a slot, the same on the bar and in the pack: the rounds `shown` can still fire, or the stack. The flashlight has none.
static func count_text(shown: StringName, player: Node) -> String:
	if shown == &"flashlight":
		return ""
	if group_of(shown).is_empty():
		return str(InventoryManager.count_of(shown))
	if not owns(shown):
		return "-"
	var weapons := player.get_node_or_null(^"WeaponManager") as WeaponManager if player != null else null
	return str(weapons.rounds(shown) if weapons != null else maxi(0, ProgressTracker.ammo))

## The slots the bar shows, as indices of the six: the flashlight always, a gun slot once a gun of its group is owned (ProgressTracker), any other once the player holds one of its item or bound
## it themselves (a binding that is not the default stays when the stack is gone). The key N of the bar is the Nth of these.
static func visible_slots() -> Array[int]:
	var bound: Array = read()
	var bound_by_player: bool = SettingsManager.get_setting(KEY, null) is Array
	var shown: Array[int] = []
	for i in SLOTS:
		var item_id := StringName(bound[i])
		var group: Array = group_of(item_id)
		var has: bool
		if item_id == &"flashlight":
			has = true
		elif not group.is_empty():
			has = group.any(func(id: StringName) -> bool: return ProgressTracker.has_weapon(String(id)))
		else:
			has = item_id != &"" and (InventoryManager.count_of(item_id) > 0 or (bound_by_player and item_id != DEFAULTS[i]))
		if has:
			shown.append(i)
	return shown

## The items of visible_slots, in their order: [flashlight] at the start of a run.
static func visible_defaults() -> Array:
	var bound: Array = read()
	return visible_slots().map(func(i: int) -> StringName: return bound[i])
