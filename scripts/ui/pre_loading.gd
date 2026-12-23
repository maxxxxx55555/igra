extends "res://scripts/boot_loading.gd"

func _ready() -> void:
	duration = 1.0
	title_key = "LOADING_ENTERING_CITY"
	tilt = 1.0
	super()

func _finish() -> void:
	Routes.goto(Routes.GAME)
