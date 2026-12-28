extends Control

## Главное меню игры: «Стрельбище», «Сетевая игра», «Настройки», «Выход».
## Тёмный фон рисуется шейдером menu_background, 3D-персонажи — menu_cast, интерфейс строится кодом.

const MENU_BG_SHADER := preload("res://shaders/menu_background.gdshader")
const UIStyle = preload("res://scripts/ui_style.gd")
const SettingsPanel = preload("res://scripts/settings_panel.gd")
const NetworkPanel = preload("res://scripts/network_panel.gd")

var _bg_material: ShaderMaterial
var _menu_box: VBoxContainer
var _settings_holder: CenterContainer
var _settings_panel
var _network_holder: CenterContainer
var _network_panel
var _notice_label: Label
var _play_button: Button
var _online: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var sfx := get_node_or_null("/root/SoundFX")
	if sfx != null and sfx.has_method("set_environment"):
		sfx.set_environment("menu")
	_online = get_node_or_null("/root/Online")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_background()
	add_child(preload("res://scripts/menu_cast.gd").new())
	_build_menu()
	_build_settings()
	_build_network()
	_refresh_notice()
	_play_button.call_deferred("grab_focus")


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _settings_holder.visible:
		_close_settings()
		get_viewport().set_input_as_handled()
	elif _network_holder.visible:
		_close_network()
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
	margin.add_theme_constant_override("margin_top", 56)
	margin.add_theme_constant_override("margin_bottom", 32)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	margin.add_child(column)

	var title := Label.new()
	title.text = "SVO2"
	UIStyle.style_title(title, 112, Color("edf1f2"))
	column.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "ОПЕРАТИВНАЯ КАМЕРА   /   01"
	UIStyle.style_label(subtitle, 21, UIStyle.COLOR_ACCENT)
	column.add_child(subtitle)

	var tag := Label.new()
	tag.text = "СТРЕЛЬБИЩЕ     /     ДЕЗМАТЧ     /     СЕТЬ"
	UIStyle.style_label(tag, 14, UIStyle.COLOR_TEXT_DIM)
	column.add_child(tag)

	var line := ColorRect.new()
	line.color = Color("59666f")
	line.custom_minimum_size = Vector2(380, 1)
	line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(line)

	_notice_label = Label.new()
	_notice_label.custom_minimum_size = Vector2(0, 22)
	UIStyle.style_label(_notice_label, 15, Color(0.8, 0.62, 0.42))
	column.add_child(_notice_label)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 26)
	column.add_child(gap)

	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 10)
	column.add_child(_menu_box)

	_play_button = _make_button("СТРЕЛЬБИЩЕ", _on_play_pressed)
	_menu_box.add_child(_play_button)
	_menu_box.add_child(_make_button("ДЕЗМАТЧ (СОЛО)", _on_solo_deathmatch_pressed))
	_menu_box.add_child(_make_button("СЕТЕВАЯ ИГРА", _open_network))
	_menu_box.add_child(_make_button("НАСТРОЙКИ", _open_settings))
	_menu_box.add_child(_make_button("ВЫХОД", _on_quit_pressed))

	var expand := Control.new()
	expand.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(expand)

	var footer := Label.new()
	footer.text = "WASD — движение · ПКМ — прицел · Q/E — наклоны · Esc — пауза · SVO2 // v%s" % str(ProjectSettings.get_setting("application/config/version", "0.8.0"))
	UIStyle.style_label(footer, 14, UIStyle.COLOR_TEXT_DIM)
	column.add_child(footer)


func _make_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(380, 48)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	UIStyle.style_button(button, 19)
	var focus := UIStyle.make_box(Color("e4eaed"), Color.TRANSPARENT, 0, 20, 10)
	focus.border_width_left = 5
	focus.border_color = Color("ff5948")
	for state in ["hover", "focus", "pressed"]:
		button.add_theme_stylebox_override(state, focus)
		button.add_theme_color_override("font_" + state + "_color", Color("11161a"))
	button.add_theme_stylebox_override("normal", UIStyle.make_box(Color("141a20c9"), Color("42505b"), 1, 24, 9))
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


func _build_network() -> void:
	_network_holder = CenterContainer.new()
	add_child(_network_holder)
	_network_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_network_holder.visible = false

	_network_panel = NetworkPanel.new()
	_network_holder.add_child(_network_panel)
	_network_panel.closed.connect(_on_network_closed)


func _refresh_notice() -> void:
	if _online == null or _notice_label == null:
		return
	var notice := str(_online.last_notice)
	_notice_label.text = ("СЕТЬ: " + notice) if notice != "" else ""
	_notice_label.visible = notice != ""


func _open_settings() -> void:
	_menu_box.visible = false
	_settings_holder.visible = true
	_settings_panel.grab_first_control()


func _close_settings() -> void:
	_settings_holder.visible = false
	_menu_box.visible = true
	_play_button.grab_focus()


func _open_network() -> void:
	_notice_label.visible = false
	if _online != null:
		_online.last_notice = ""
		_menu_box.visible = false
		_network_holder.visible = true
		if _online.has_method("ensure_ready_async"):
			_online.ensure_ready_async()
		_network_panel.grab_first_control()
	else:
		_menu_box.visible = false
		_network_holder.visible = true
		_network_panel.grab_first_control()


func _on_network_closed() -> void:
	_close_network()


func _close_network() -> void:
	_network_holder.visible = false
	_menu_box.visible = true
	if _online != null and _online.has_method("is_online") and _online.is_online():
		await _online.leave_session()
	if _play_button != null:
		_play_button.grab_focus()


func _leave_if_online() -> void:
	if _online != null and _online.has_method("is_online") and _online.is_online():
		await _online.leave_session()


func _on_play_pressed() -> void:
	await _leave_if_online()
	# Одиночный режим — стрельбище.
	if _online != null:
		_online.current_mode = 0
		_online.game_mode = 0
	get_tree().change_scene_to_file("res://scenes/main.tscn")


## Одиночный дезматч (локальная песочница) без EOS и сетевой панели:
## сразу запускаем сцену дезматча, Online остаётся offline (in_lobby = false).
func _on_solo_deathmatch_pressed() -> void:
	await _leave_if_online()
	if _online != null:
		_online.current_mode = 1
		_online.game_mode = 1
	get_tree().change_scene_to_file("res://scenes/deathmatch.tscn")


func _on_quit_pressed() -> void:
	await _leave_if_online()
	get_tree().quit()
