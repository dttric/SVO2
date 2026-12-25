extends Control

## Главное меню игры: «Играть», «Настройки», «Выход».
## Тёмный PS1-фон рисуется шейдером menu_background, интерфейс строится кодом.

const MENU_BG_SHADER := preload("res://shaders/menu_background.gdshader")
const UIStyle = preload("res://scripts/ui_style.gd")
const SettingsPanel = preload("res://scripts/settings_panel.gd")

var _bg_material: ShaderMaterial
var _menu_box: VBoxContainer
var _settings_holder: CenterContainer
var _settings_panel
var _play_button: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_background()
	_build_menu()
	_build_settings()
	_play_button.call_deferred("grab_focus")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _settings_holder.visible:
		_close_settings()
		get_viewport().set_input_as_handled()


func _build_background() -> void:
	var bg := ColorRect.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_material = ShaderMaterial.new()
	_bg_material.shader = MENU_BG_SHADER
	bg.material = _bg_material
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_update_bg_aspect()
	resized.connect(_update_bg_aspect)


func _update_bg_aspect() -> void:
	if _bg_material == null:
		return
	var aspect := size.x / maxf(size.y, 1.0)
	_bg_material.set_shader_parameter("aspect", aspect)


func _build_menu() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 88)
	margin.add_theme_constant_override("margin_right", 60)
	margin.add_theme_constant_override("margin_top", 64)
	margin.add_theme_constant_override("margin_bottom", 40)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	margin.add_child(column)

	var title := Label.new()
	title.text = "SVO2"
	UIStyle.style_title(title, 136, Color(0.84, 0.81, 0.72))
	column.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "ТАКТИЧЕСКИЙ ТИР // BODYCAM"
	UIStyle.style_label(subtitle, 21, UIStyle.COLOR_ACCENT)
	column.add_child(subtitle)

	var tag := Label.new()
	tag.text = "ТЁМНЫЙ РЕАЛИЗМ · ГРАФИКА УРОВНЯ PS1 · СОВРЕМЕННОЕ РАЗРЕШЕНИЕ"
	UIStyle.style_label(tag, 14, UIStyle.COLOR_TEXT_DIM)
	column.add_child(tag)

	var line := ColorRect.new()
	line.color = Color(0.3, 0.27, 0.21, 1.0)
	line.custom_minimum_size = Vector2(420, 2)
	line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(line)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 52)
	column.add_child(gap)

	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 10)
	column.add_child(_menu_box)

	_play_button = _make_button("ИГРАТЬ", _on_play_pressed)
	_menu_box.add_child(_play_button)
	_menu_box.add_child(_make_button("НАСТРОЙКИ", _open_settings))
	_menu_box.add_child(_make_button("ВЫХОД", _on_quit_pressed))

	var expand := Control.new()
	expand.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(expand)

	var footer := Label.new()
	footer.text = "WASD — движение · ПКМ — прицел · V — режим прицела · Esc — пауза   //   v0.5 PS1 EDITION"
	UIStyle.style_label(footer, 14, UIStyle.COLOR_TEXT_DIM)
	column.add_child(footer)


func _make_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(360, 52)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	UIStyle.style_button(button, 24)
	button.pressed.connect(callback)
	return button


func _build_settings() -> void:
	_settings_holder = CenterContainer.new()
	add_child(_settings_holder)
	_settings_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_holder.visible = false

	_settings_panel = SettingsPanel.new()
	_settings_holder.add_child(_settings_panel)
	_settings_panel.closed.connect(_close_settings)


func _open_settings() -> void:
	_menu_box.visible = false
	_settings_holder.visible = true
	_settings_panel.grab_first_control()


func _close_settings() -> void:
	_settings_holder.visible = false
	_menu_box.visible = true
	_play_button.grab_focus()


func _on_play_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _on_quit_pressed() -> void:
	get_tree().quit()
