extends RefCounted
## Supplemental UI catalog. Loaded into the same Translation as the base locale.
const MESSAGES := {
	"HUD_FIND_RELAYS": ["Find relay parts", "Найти детали реле"],
	"HUD_REPAIR_GRID": ["Restore power", "Подать ток"],
	"HUD_REACH_GATE": ["Reach gate", "К воротам"],
	"HUD_FPS": ["FPS", "FPS"],
	"HUD_SWIPE": ["Look around on the right", "Обзор — справа"],
	"HUD_MOVE": ["Move the stick toward the coil", "Направь джойстик к катушке"],
	"OPT_AIM": ["Aim assist", "Помощь в прицеливании"],
	"OPT_OFF": ["Off", "Выкл."],
	"OPT_LIGHT": ["Light", "Слабая"],
	"OPT_STANDARD": ["Standard", "Стандартная"],
	"OPT_SPRINT": ["Sprint at full tilt", "Бег при полном наклоне стика"],
	"OPT_HITS": ["Hit markers", "Маркеры попадания"],
	"OPT_FPS": ["Show frame rate", "Показывать FPS"],
	"OPT_LOOK": ["Look sensitivity", "Чувствительность обзора"],
	"OPT_RAMP": ["Adjust until the second bar is just visible.", "Настрой так, чтобы вторая полоска была едва видна."],
	"GRID_LIT": ["Power restored", "Свет включён"],
	"GRID_SAVED": ["Saved", "Сохранено"],
	"GRID_XP": ["+%d XP", "+%d ОП"],
	"AD_TIMEOUT": ["Ad timed out. Try again later.", "Реклама не загрузилась. Попробуй позже."],
	"AD_NO_FILL": ["No ads available. Try again later.", "Сейчас рекламы нет. Попробуй позже."],
	"MAP_TAB_CITY": ["City", "Город"],
	"MAP_TAB_DISTRICT": ["District", "Район"],
	"MAP_LEGEND_CITY": ["Amber · restored     Ring · here     Dark · locked", "Янтарный · пройден     Кольцо · ты здесь     Тёмный · закрыт"],
	"MAP_LEGEND_DISTRICT": ["Light reveals streets and buildings only.", "Свет открывает на карте только улицы и здания."],
	"MAP_STATUS_LOCKED": ["Locked", "Закрыт"],
	"MAP_AD_PRIVACY": ["Ad settings", "О рекламе"],
	"MAP_AD_WATCH": ["Watch ad · +%d (%d left)", "Реклама · +%d (ещё %d)"],
}

static func install(messages: Dictionary, locale: String) -> void:
	var column := 1 if locale == "ru" else 0
	for key in MESSAGES:
		messages[key] = MESSAGES[key][column]
