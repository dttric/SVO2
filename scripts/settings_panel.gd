extends PanelContainer

## Панель настроек (используется в главном меню и в меню паузы).
## Строит элементы по списку параметров, сразу применяет изменения через
## autoload Settings и сохраняет их. Если autoload недоступен (например,
## при запуске сцены в тестовом режиме), работает с локальными значениями.
## Подключается через preload("res://scripts/settings_panel.gd").

signal closed

const UIStyle = preload("res://scripts/ui_style.gd")

const FALLBACK_DEFAULTS := {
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

var _settings: Node
var _local_values: Dictionary = FALLBACK_DEFAULTS.duplicate()
var _box: VBoxContainer
var _controls: Dictionary = {}
var _value_labels: Dictionary = {}
var _formatters: Dictionary = {}
var _first_control: Control


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_settings = get_node_or_null("/root/Settings")
	UIStyle.style_panel(self)
	custom_minimum_size = Vector2(700, 0)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 8)
	add_child(_box)
	_build()


func grab_first_control() -> void:
	if _first_control != null and is_instance_valid(_first_control):
		_first_control.grab_focus()


func _build() -> void:
	var title := Label.new()
	title.text = "НАСТРОЙКИ"
	UIStyle.style_title(title, 28, UIStyle.COLOR_ACCENT)
	_box.add_child(title)

	var line := ColorRect.new()
	line.color = Color(0.3, 0.27, 0.21, 1.0)
	line.custom_minimum_size = Vector2(0, 2)
	_box.add_child(line)
	_box.add_child(_spacer(4))

	_add_slider("mouse_sensitivity", "ЧУВСТВИТЕЛЬНОСТЬ МЫШИ", 0.0008, 0.005, 0.0001,
		func(v: float) -> String: return "×%.2f" % (v / 0.0022))
	_add_slider("fov", "УГОЛ ОБЗОРА (FOV)", 85.0, 115.0, 1.0,
		func(v: float) -> String: return "%d°" % int(round(v)))
	_add_slider("sfx_volume", "ГРОМКОСТЬ ЗВУКА", 0.0, 1.0, 0.05,
		func(v: float) -> String: return "%d%%" % int(round(v * 100.0)))
	_add_check("ps1_filter", "РЕТРО-ФИЛЬТР PS1 (ПИКСЕЛИ + ДИЗЕРИНГ)")
	_add_slider("lens_distortion", "ДИСТОРСИЯ ОБЪЕКТИВА", 0.0, 0.6, 0.01,
		func(v: float) -> String: return "%.2f" % v)
	_add_slider("chromatic_aberration", "ХРОМАТИЧЕСКАЯ АБЕРРАЦИЯ", 0.0, 0.012, 0.0005,
		func(v: float) -> String: return "%.4f" % v)
	_add_slider("vignette", "ВИНЬЕТКА", 0.0, 1.0, 0.05,
		func(v: float) -> String: return "%.2f" % v)
	_add_slider("film_grain", "ЗЕРНО ПЛЁНКИ", 0.0, 0.2, 0.005,
		func(v: float) -> String: return "%.3f" % v)
	_add_check("auto_reload", "АВТОПЕРЕЗАРЯДКА (ПРИ ПУСТОМ МАГАЗИНЕ)")
	_add_check("fullscreen", "ПОЛНЫЙ ЭКРАН")

	_box.add_child(_spacer(6))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	_box.add_child(buttons)

	var back := Button.new()
	back.text = "НАЗАД"
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyle.style_button(back, 19, HORIZONTAL_ALIGNMENT_CENTER)
	back.pressed.connect(func() -> void: closed.emit())
	buttons.add_child(back)

	var reset := Button.new()
	reset.text = "СБРОСИТЬ"
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyle.style_button(reset, 19, HORIZONTAL_ALIGNMENT_CENTER)
	reset.pressed.connect(_on_reset_pressed)
	buttons.add_child(reset)


func _spacer(height: float) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, height)
	return spacer


func _add_slider(key: String, title_text: String, min_value: float, max_value: float, step: float, formatter: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var label := Label.new()
	label.text = title_text
	label.custom_minimum_size = Vector2(300, 0)
	UIStyle.style_label(label, 15, UIStyle.COLOR_TEXT)
	row.add_child(label)

	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.value = float(_get_value(key))
	UIStyle.style_slider(slider)
	row.add_child(slider)

	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(72, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	UIStyle.style_label(value_label, 15, UIStyle.COLOR_ACCENT)
	value_label.text = formatter.call(slider.value)
	row.add_child(value_label)

	slider.value_changed.connect(func(v: float) -> void:
		value_label.text = formatter.call(v)
		_set_value(key, v))

	_controls[key] = slider
	_value_labels[key] = value_label
	_formatters[key] = formatter
	if _first_control == null:
		_first_control = slider
	_box.add_child(row)


func _add_check(key: String, title_text: String) -> void:
	var check := CheckBox.new()
	check.text = title_text
	check.button_pressed = bool(_get_value(key))
	UIStyle.style_checkbox(check, 15)
	check.toggled.connect(func(on: bool) -> void: _set_value(key, on))
	_controls[key] = check
	_box.add_child(check)


func _get_value(key: String):
	if _settings != null and _settings.has_method("get_value"):
		return _settings.get_value(key)
	return _local_values.get(key, FALLBACK_DEFAULTS.get(key))


func _set_value(key: String, value) -> void:
	if _settings != null and _settings.has_method("set_value"):
		_settings.set_value(key, value)
	else:
		_local_values[key] = value


func _on_reset_pressed() -> void:
	if _settings != null and _settings.has_method("reset_to_defaults"):
		_settings.reset_to_defaults()
	else:
		_local_values = FALLBACK_DEFAULTS.duplicate()
	_sync_controls()


## После сброса выставляет переключатели и ползунки в актуальные значения.
func _sync_controls() -> void:
	for key in _controls.keys():
		var control = _controls[key]
		var value = _get_value(key)
		if control is HSlider:
			var slider := control as HSlider
			slider.set_value_no_signal(float(value))
			if _value_labels.has(key) and _formatters.has(key):
				(_value_labels[key] as Label).text = (_formatters[key] as Callable).call(slider.value)
		elif control is CheckBox:
			(control as CheckBox).set_pressed_no_signal(bool(value))
