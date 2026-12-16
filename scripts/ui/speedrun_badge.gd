class_name SpeedrunBadge
extends HBoxContainer

const _ACHIEVEMENT_SCRIPT := preload("res://scripts/systems/achievements_manager.gd")

var _scope: String = ""
var _icon := TextureRect.new()
var _label := Label.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)
	_icon.custom_minimum_size = Vector2(40, 40)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	add_child(_icon)
	var plaque := StyleBoxFlat.new()
	plaque.bg_color = ThemeProvider.COLOR_BG_DARK
	plaque.border_color = ThemeProvider.COLOR_SODIUM
	plaque.border_width_left = 2
	plaque.content_margin_left = 12
	plaque.content_margin_right = 12
	_label.add_theme_stylebox_override("normal", plaque)
	_label.add_theme_font_override("font", ThemeProvider.heading_font())
	_label.size_flags_vertical = Control.SIZE_FILL
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	_label.add_theme_font_size_override("font_size", 18)
	add_child(_label)
	LocalizationManager.language_changed.connect(func(_lang: String) -> void: show_scope(_scope))
	show_scope(_scope)

func show_scope(scope: String) -> void:
	_scope = scope
	var summary := AchievementManager.speedrun_summary(scope)
	visible = not summary.is_empty()
	_label.text = summary
	var elapsed := int(AchievementManager._speedrun_bests.get(scope, 0))
	var tier := _ACHIEVEMENT_SCRIPT.speedrun_tier(elapsed, scope == "city")
	var path := "res://assets/textures/badges/badge_speedrun_%s_128.webp" % tier
	_icon.texture = load(path) as Texture2D if ResourceLoader.exists(path) else null
	_icon.visible = _icon.texture != null
