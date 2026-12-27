extends Node

## Глобальный менеджер настроек (autoload "Settings").
## Хранит значения, сохраняет их в user://settings.cfg и сообщает сценам об изменениях.

signal changed(key: String, value)

const SAVE_PATH := "user://settings.cfg"
const SECTION := "settings"

const DEFAULTS := {
	"mouse_sensitivity": 0.0022,
	"fov": 105.0,
	"ps1_filter": false,
	"lens_distortion": 0.16,
	"chromatic_aberration": 0.00055,
	"vignette": 0.7,
	"film_grain": 0.012,
	"auto_reload": false,
	"sfx_volume": 0.8,
	"fullscreen": false,
}

var values: Dictionary = DEFAULTS.duplicate()


func _ready() -> void:
	load_settings()
	_apply_window_mode()


func get_value(key: String):
	return values.get(key, DEFAULTS.get(key))


func set_value(key: String, value, save_now: bool = true) -> void:
	if not DEFAULTS.has(key):
		return
	if values.get(key) == value:
		return
	values[key] = value
	if key == "fullscreen":
		_apply_window_mode()
	changed.emit(key, value)
	if save_now:
		save_settings()


func reset_to_defaults() -> void:
	for key in DEFAULTS.keys():
		if values.get(key) != DEFAULTS[key]:
			values[key] = DEFAULTS[key]
			if key == "fullscreen":
				_apply_window_mode()
			changed.emit(key, values[key])
	save_settings()


func load_settings() -> void:
	values = DEFAULTS.duplicate()
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) != OK:
		return
	for key in DEFAULTS.keys():
		if config.has_section_key(SECTION, key):
			var loaded = config.get_value(SECTION, key)
			if typeof(loaded) == typeof(DEFAULTS[key]):
				values[key] = loaded


func save_settings() -> void:
	var config := ConfigFile.new()
	for key in DEFAULTS.keys():
		config.set_value(SECTION, key, values.get(key, DEFAULTS[key]))
	config.save(SAVE_PATH)


func _apply_window_mode() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var fullscreen: bool = bool(values.get("fullscreen", false))
	var mode := DisplayServer.window_get_mode()
	if fullscreen and mode != DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif not fullscreen and mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
