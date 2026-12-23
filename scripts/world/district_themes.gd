extends Node

signal theme_changed(district_id: StringName)

var current_id: StringName = &"suburbs"

## Fog density is authored at High quality. Wick is damp course height in metres.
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
	&"suburbs": {"primary": Color("#545f54"), "accent": _SODIUM_CANON, "sky": Color("#0a1012"),
		"fog": Color("#19262b"), "dark_fog": Color("#050709"), "fog_density": 0.0140, "moon": Color("#9eb4c6"),
		"wick": 1.25, "oxide": Color("#664334"), "ambient": Color("#253545"), "weather": "clear", "display_name": "Пригород"},
	&"residential": {"primary": Color("#4b5559"), "accent": _SODIUM_CANON, "sky": Color("#0e151a"),
		"fog": Color("#242c32"), "dark_fog": Color("#05060a"), "fog_density": 0.0145, "moon": Color("#a7acc6"),
		"wick": 1.56, "oxide": Color("#654c3c"), "ambient": Color("#2b3043"), "weather": "clear", "display_name": "Жилые"},
	&"park": {"primary": Color("#3b5249"), "accent": _SODIUM_CANON, "sky": Color("#0d160d"),
		"fog": Color("#202f1e"), "dark_fog": Color("#030708"), "fog_density": 0.0156, "moon": Color("#96b8b3"),
		"wick": 2.12, "oxide": Color("#475440"), "ambient": Color("#203b38"), "weather": "clear", "display_name": "Парк"},
	&"school": {"primary": Color("#54545c"), "accent": _SODIUM_CANON, "sky": Color("#101215"),
		"fog": Color("#26292e"), "dark_fog": Color("#07090b"), "fog_density": 0.0135, "moon": Color("#b3bfc8"),
		"wick": 1.17, "oxide": Color("#704433"), "ambient": Color("#303c46"), "weather": "clear", "display_name": "Школа"},
	&"hospital": {"primary": Color("#526065"), "accent": _SODIUM_CANON, "sky": Color("#081516"),
		"fog": Color("#182f30"), "dark_fog": Color("#04090a"), "fog_density": 0.0148, "moon": Color("#a0bec8"),
		"wick": 0.87, "oxide": Color("#545558"), "ambient": Color("#233b42"), "weather": "clear", "display_name": "Больница"},
	&"gas_station": {"primary": Color("#584a3e"), "accent": _SODIUM_CANON, "sky": Color("#170e06"),
		"fog": Color("#392716"), "dark_fog": Color("#070807"), "fog_density": 0.0137, "moon": Color("#beafa0"),
		"wick": 0.95, "oxide": Color("#794930"), "ambient": Color("#39332b"), "weather": "clear", "display_name": "АЗС"},
	&"police": {"primary": Color("#414e59"), "accent": _SODIUM_CANON, "sky": Color("#0c141b"),
		"fog": Color("#202b34"), "dark_fog": Color("#030609"), "fog_density": 0.0131, "moon": Color("#93afc9"),
		"wick": 1.42, "oxide": Color("#535364"), "ambient": Color("#213247"), "weather": "clear", "display_name": "Полиция"},
	&"warehouses": {"primary": Color("#554e46"), "accent": _SODIUM_CANON, "sky": Color("#140e0b"),
		"fog": Color("#36231c"), "dark_fog": Color("#070708"), "fog_density": 0.0152, "moon": Color("#bca8a1"),
		"wick": 1.82, "oxide": Color("#844630"), "ambient": Color("#3a302e"), "weather": "fog", "display_name": "Склады"},
	&"industrial": {"primary": Color("#514745"), "accent": _SODIUM_CANON, "sky": Color("#101519"),
		"horizon": Color("#382b22"), "fog": Color("#272d30"), "dark_fog": Color("#070707"), "fog_density": 0.0159, "moon": Color("#b5a99c"),
		"wick": 1.98, "oxide": Color("#93442e"), "ambient": Color("#342f2a"), "weather": "fog", "display_name": "Промзона"},
	&"substation": {"primary": Color("#4d5555"), "accent": _SODIUM_CANON, "sky": Color("#07141d"),
		"fog": Color("#182d42"), "dark_fog": Color("#04080c"), "fog_density": 0.0127, "moon": Color("#99b8d0"),
		"wick": 1.04, "oxide": Color("#4a6054"), "ambient": Color("#24374a"), "weather": "fog", "display_name": "Подстанция"},
	&"power_station": {"primary": Color("#4b555b"), "accent": _SODIUM_CANON, "sky": Color("#0c1116"),
		"fog": Color("#222931"), "dark_fog": Color("#030507"), "fog_density": 0.0150, "moon": Color("#90a6bb"),
		"wick": 2.28, "oxide": Color("#5d4b46"), "ambient": Color("#1f2d3d"), "weather": "fog", "display_name": "Станция"},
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

## The late industrial yards light their wet asphalt with actual street lamps.
## Two overlapping brass floor masks flatten the concrete and outline every pole.
func uses_pbr_ground_spill(district_id: StringName) -> bool:
	return district_id in [&"industrial", &"substation", &"power_station"]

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
