extends RefCounted
## Supplemental UI catalog. Loaded into the same Translation as the base locale.
const MESSAGES := {
	"HUD_FIND_RELAYS": ["Find relays", "Найти реле"],
	"HUD_REPAIR_GRID": ["Restore power", "Подать ток"],
	"HUD_REACH_GATE": ["Reach gate", "К воротам"],
	"HUD_FPS": ["FPS", "FPS"],
	"HUD_SWIPE": ["Drag right side to look", "Веди справа для обзора"],
	"HUD_MOVE": ["Drag stick toward the coil", "Веди джойстик к катушке"],
	"OPT_AIM": ["Aim assist", "Помощь в прицеливании"],
	"OPT_OFF": ["Off", "Выкл."],
	"OPT_LIGHT": ["Light", "Слабая"],
	"OPT_STANDARD": ["Standard", "Стандартная"],
	"OPT_SPRINT": ["Sprint at stick edge", "Бег на краю джойстика"],
	"OPT_HITS": ["Hit markers", "Маркеры попадания"],
	"OPT_FPS": ["Show frame rate", "Показывать FPS"],
	"OPT_LOOK": ["Look sensitivity", "Чувствительность обзора"],
	"OPT_RAMP": ["Adjust until the second bar is just visible.", "Настрой так, чтобы вторая полоска была едва видна."],
	"GRID_LIT": ["Power restored", "Свет включён"],
	"GRID_SAVED": ["Saved", "Сохранено"],
	"GRID_XP": ["+%d XP", "+%d ОП"],
	"AD_TIMEOUT": ["Ad timed out. Try again later.", "Время ожидания истекло. Попробуйте позже."],
	"AD_NO_FILL": ["No ads available right now. Try later.", "Сейчас нет доступной рекламы. Попробуйте позже."],
}

static func install(messages: Dictionary, locale: String) -> void:
	var column := 1 if locale == "ru" else 0
	for key in MESSAGES:
		messages[key] = MESSAGES[key][column]
