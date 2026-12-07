extends Node

signal theme_changed(district_id: StringName)

var current_id: StringName = &"suburbs"

## Keep the same slate-teal air across districts while retaining a readable ambient lift.
const _FOG_CANON := Color("#0f1314")
const _SKY_CANON := Color("#060f13")
const _AMBIENT_CANON := Color("#1c292e")
const _SODIUM_CANON := MenuCanonAtmosphereDirector.SODIUM_KEY_COLOR
## Static audit 2026-09-08: each entry used to carry a "music" key that
## disagreed with music_manager.gd's own AMBIENT_BY_DISTRICT for school/
## hospital/gas_station (e.g. this dict said "residential.ogg" for
## school, music_manager said "abandoned_hallways_alt.mp3"). Traced both:
## nothing anywhere ever read THEMES[...]["music"] (get_theme()/
## the since-deleted apply_to_environment() only used sky/ambient/accent) - it was dead
## weight, and its values were suspicious copy-paste anyway (5 unrelated
## districts all said "residential.ogg"). The one actually-live per-
## district track selection is music_manager.gd's AMBIENCE_DARK_BY_
## DISTRICT/AMBIENCE_LIT_BY_DISTRICT (covers all 11, checked by district
## stage); AMBIENT_BY_DISTRICT there is its own documented unreachable-
## in-practice fallback. Deleted the dead key here rather than pick a
## "winning" value for a field nothing consumes.
const THEMES := {
	&"suburbs": {"primary": Color("#545f54"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Пригород"},
	&"residential": {"primary": Color("#4b5559"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Жилые"},
	&"park": {"primary": Color("#3b5249"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Парк"},
	&"school": {"primary": Color("#54545c"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Школа"},
	&"hospital": {"primary": Color("#526065"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Больница"},
	&"gas_station": {"primary": Color("#584a3e"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "АЗС"},
	&"police": {"primary": Color("#414e59"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Полиция"},
	&"warehouses": {"primary": Color("#554e46"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "fog", "display_name": "Склады"},
	&"industrial": {"primary": Color("#514745"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "fog", "display_name": "Промзона"},
	&"substation": {"primary": Color("#4d5555"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "fog", "display_name": "Подстанция"},
	&"power_station": {"primary": Color("#4b555b"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": _FOG_CANON, "ambient": _AMBIENT_CANON, "weather": "fog", "display_name": "Станция"},
}

func get_theme(district_id: StringName) -> Dictionary:
	return THEMES.get(district_id, THEMES[&"suburbs"])

func get_district_color(district_id: StringName) -> Color:
	var t: Dictionary = get_theme(district_id)
	return t.get("accent", _SODIUM_CANON)

func has(district_id: StringName) -> bool:
	return THEMES.has(district_id)
