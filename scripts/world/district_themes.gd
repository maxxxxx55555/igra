extends Node

signal theme_changed(district_id: StringName)

var current_id: StringName = &"suburbs"

## Fog is the colour of scattered light, NOT the sky's black point.
## WorldEnvSetup meters it at .08 energy in DARK. Wick is the damp
## course height in metres; oxide colours the rain run on the parapet.
const _SKY_CANON := Color("#05070c")
const _AMBIENT_CANON := Color("#0b111a")
const _SODIUM_CANON := Color("#d4a94e")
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
	&"suburbs": {"primary": Color("#545f54"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#94b8cf"),
		"wick": 1.25, "oxide": Color("#664334"), "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Пригород"},
	&"residential": {"primary": Color("#4b5559"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#a9adcf"),
		"wick": 1.56, "oxide": Color("#654c3c"), "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Жилые"},
	&"park": {"primary": Color("#3b5249"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#80bbae"),
		"wick": 2.12, "oxide": Color("#475440"), "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Парк"},
	&"school": {"primary": Color("#54545c"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#b6b4c6"),
		"wick": 1.17, "oxide": Color("#704433"), "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Школа"},
	&"hospital": {"primary": Color("#526065"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#97c4d6"),
		"wick": 0.87, "oxide": Color("#545558"), "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Больница"},
	&"gas_station": {"primary": Color("#584a3e"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#c5b4a3"),
		"wick": 0.95, "oxide": Color("#794930"), "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "АЗС"},
	&"police": {"primary": Color("#414e59"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#819fd3"),
		"wick": 1.42, "oxide": Color("#535364"), "ambient": _AMBIENT_CANON, "weather": "clear", "display_name": "Полиция"},
	&"warehouses": {"primary": Color("#554e46"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#afb7ae"),
		"wick": 1.82, "oxide": Color("#844630"), "ambient": _AMBIENT_CANON, "weather": "fog", "display_name": "Склады"},
	&"industrial": {"primary": Color("#514745"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#b9a6af"),
		"wick": 1.98, "oxide": Color("#93442e"), "ambient": _AMBIENT_CANON, "weather": "fog", "display_name": "Промзона"},
	&"substation": {"primary": Color("#4d5555"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#8ebebf"),
		"wick": 1.04, "oxide": Color("#4a6054"), "ambient": _AMBIENT_CANON, "weather": "fog", "display_name": "Подстанция"},
	&"power_station": {"primary": Color("#4b555b"), "accent": _SODIUM_CANON, "sky": _SKY_CANON, "fog": Color("#82afd7"),
		"wick": 2.28, "oxide": Color("#5d4b46"), "ambient": _AMBIENT_CANON, "weather": "fog", "display_name": "Станция"},
}

# Contribution of the district lamp tint, edge exponent and downward
# extinction. Foggy yards get a soft foot; civic streets get a tighter beam.
const LAMP_BEAMS := {
	&"suburbs": Vector3(0.23, 2.45, 1.90),
	&"residential": Vector3(0.37, 2.67, 2.05),
	&"park": Vector3(0.29, 2.24, 1.82),
	&"school": Vector3(0.38, 2.62, 1.95),
	&"hospital": Vector3(0.43, 2.76, 2.10),
	&"gas_station": Vector3(0.19, 2.49, 2.03),
	&"police": Vector3(0.34, 2.72, 2.14),
	&"warehouses": Vector3(0.31, 2.31, 1.86),
	&"industrial": Vector3(0.21, 2.38, 1.83),
	&"substation": Vector3(0.45, 2.41, 1.91),
	&"power_station": Vector3(0.33, 2.28, 1.80),
}

func activate(district_id: StringName) -> void:
	if not has(district_id) or district_id == current_id:
		return
	current_id = district_id
	theme_changed.emit(current_id)

func get_theme(district_id: StringName) -> Dictionary:
	return THEMES.get(district_id, THEMES[&"suburbs"])

func get_district_color(district_id: StringName) -> Color:
	var t: Dictionary = get_theme(district_id)
	return t.get("accent", _SODIUM_CANON)

func has(district_id: StringName) -> bool:
	return THEMES.has(district_id)
