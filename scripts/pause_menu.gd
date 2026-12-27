extends CanvasLayer

## Меню паузы (Esc в игровой сцене): «Продолжить», «Настройки»,
## «Управление», «В главное меню», «Выход из игры». Работает во время паузы дерева сцены.
## Подсказки по управлению вынесены из игрового HUD в отдельную панель паузы.

const UIStyle = preload("res://scripts/ui_style.gd")
const SettingsPanel = preload("res://scripts/settings_panel.gd")

var _player: Node
var _root: Control
var _menu_center: CenterContainer
var _settings_holder: CenterContainer
var _settings_panel
var _controls_holder: CenterContainer
var _controls_back_button: Button
var _continue_button: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	visible = false
	_player = get_node_or_null("../Player")
	_build_ui()
	visible = false


func _exit_tree() -> void:
	if get_tree() != null and get_tree().paused:
		get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if _settings_holder.visible:
		_close_settings()
	elif _controls_holder.visible:
		_close_controls()
	elif get_tree().paused:
		resume_game()
	else:
		pause_game()


func _build_ui() -> void:
	_root = Control.new()
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.014, 0.017, 0.8)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_menu_center = CenterContainer.new()
	_root.add_child(_menu_center)
	_menu_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	UIStyle.style_panel(panel)
	panel.custom_minimum_size = Vector2(440, 0)
	_menu_center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := Label.new()
	title.text = "ПАУЗА"
	UIStyle.style_title(title, 40, UIStyle.COLOR_ACCENT)
	box.add_child(title)

	var line := ColorRect.new()
	line.color = Color(0.3, 0.27, 0.21, 1.0)
	line.custom_minimum_size = Vector2(0, 2)
	box.add_child(line)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	box.add_child(spacer)

	_continue_button = _make_button("ПРОДОЛЖИТЬ", resume_game)
	box.add_child(_continue_button)
	box.add_child(_make_button("НАСТРОЙКИ", _open_settings))
	box.add_child(_make_button("УПРАВЛЕНИЕ", _open_controls))
	box.add_child(_make_button("В ГЛАВНОЕ МЕНЮ", _go_to_main_menu))
	box.add_child(_make_button("ВЫХОД ИЗ ИГРЫ", _quit_game))

	# Панель настроек поверх меню паузы.
	_settings_holder = CenterContainer.new()
	_root.add_child(_settings_holder)
	_settings_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_holder.visible = false

	_settings_panel = SettingsPanel.new()
	_settings_holder.add_child(_settings_panel)
	_settings_panel.closed.connect(_close_settings)

	# Панель управления поверх меню паузы.
	_controls_holder = CenterContainer.new()
	_root.add_child(_controls_holder)
	_controls_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_controls_holder.visible = false
	_build_controls_panel()


func _build_controls_panel() -> void:
	var panel := PanelContainer.new()
	UIStyle.style_panel(panel)
	panel.custom_minimum_size = Vector2(560, 0)
	_controls_holder.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var title := Label.new()
	title.text = "УПРАВЛЕНИЕ"
	UIStyle.style_title(title, 30, UIStyle.COLOR_ACCENT)
	box.add_child(title)

	var line := ColorRect.new()
	line.color = Color(0.3, 0.27, 0.21, 1.0)
	line.custom_minimum_size = Vector2(0, 2)
	box.add_child(line)

	var lines: Array[String] = [
		"WASD — движение",
		"Shift — спринт",
		"Space — прыжок",
		"Ctrl — присед",
		"ЛКМ — огонь",
		"ПКМ — прицел",
		"Q / E — наклон влево / вправо",
		"R — перезарядка",
		"B — панель оружия (1–5 / клик / колесо мыши)",
		"Esc — пауза",
	]
	for text in lines:
		var label := Label.new()
		label.text = text
		UIStyle.style_label(label, 17, UIStyle.COLOR_TEXT)
		box.add_child(label)

	box.add_child(_spacer(6))
	_controls_back_button = _make_button("НАЗАД", _close_controls)
	box.add_child(_controls_back_button)


func _spacer(height: float) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, height)
	return spacer


func _open_controls() -> void:
	_menu_center.visible = false
	_settings_holder.visible = false
	_controls_holder.visible = true
	_controls_back_button.grab_focus()


func _close_controls() -> void:
	_controls_holder.visible = false
	_menu_center.visible = true
	_continue_button.grab_focus()

func _make_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 50)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyle.style_button(button, 22, HORIZONTAL_ALIGNMENT_CENTER)
	button.pressed.connect(callback)
	return button


func pause_game() -> void:
	if get_tree().paused:
		return
	visible = true
	_settings_holder.visible = false
	_controls_holder.visible = false
	_menu_center.visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _player != null and _player.has_method("set_input_enabled"):
		_player.set_input_enabled(false)
	_continue_button.call_deferred("grab_focus")


func resume_game() -> void:
	get_tree().paused = false
	visible = false
	_settings_holder.visible = false
	_controls_holder.visible = false
	_menu_center.visible = true
	if _player != null and _player.has_method("set_input_enabled"):
		_player.set_input_enabled(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _open_settings() -> void:
	_menu_center.visible = false
	_settings_holder.visible = true
	_settings_panel.grab_first_control()


func _close_settings() -> void:
	_settings_holder.visible = false
	_menu_center.visible = true
	_continue_button.grab_focus()


func _go_to_main_menu() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var online = get_node_or_null("/root/Online")
	if online != null and online.has_method("is_online") and online.is_online():
		await online.leave_session()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _quit_game() -> void:
	get_tree().paused = false
	var online = get_node_or_null("/root/Online")
	if online != null and online.has_method("is_online") and online.is_online():
		await online.leave_session()
	get_tree().quit()
