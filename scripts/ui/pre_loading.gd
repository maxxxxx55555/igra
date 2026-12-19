extends "res://scripts/boot_loading.gd"

func _ready() -> void:
	super()
	duration = 1.0
	title.text = LocalizationManager.t("LOADING_ENTERING_CITY")

func _finish() -> void:
	Routes.goto(Routes.GAME)
