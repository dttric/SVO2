extends PanelContainer

## Панель «Сетевая игра» главного меню:
## выбор режима (стрельбище / дезматч), создание лобби, быстрый поиск,
## подключение по ID лобби/адресу, список игроков и запуск матча хостом.
## EOS упоминается только в строке статуса сети. Вся сетевая логика — в autoload Online.

signal closed

const UIStyle = preload("res://scripts/ui_style.gd")

var _online: Node
var _busy: bool = false

var _transport_label: Label
var _version_label: Label
var _status_label: Label
var _help_label: Label
var _retry_btn: Button
var _name_edit: LineEdit
var _actions_box: VBoxContainer
var _lobby_box: VBoxContainer
var _mode_range_btn: Button
var _mode_dm_btn: Button
var _host_btn: Button
var _quick_btn: Button
var _join_btn: Button
var _join_edit: LineEdit
var _lobby_title: Label
var _id_edit: LineEdit
var _copy_btn: Button
var _players_label: Label
var _start_btn: Button
var _waiting_label: Label
var _leave_btn: Button
var _back_btn: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_online = get_node_or_null("/root/Online")
	UIStyle.style_panel(self)
	custom_minimum_size = Vector2(760, 0)
	_build()
	if _online != null:
		if _online.has_signal("status_changed"):
			_online.status_changed.connect(_on_online_event)
		if _online.has_signal("lobby_changed"):
			_online.lobby_changed.connect(_on_online_event)
		if _online.has_signal("players_changed"):
			_online.players_changed.connect(_on_online_event)
		if _online.has_signal("lobby_mode_changed"):
			_online.lobby_mode_changed.connect(_on_online_event)
		if _online.has_signal("session_ended"):
			_online.session_ended.connect(_on_session_ended)
	var build_guard := get_node_or_null("/root/BuildGuard")
	if build_guard != null and build_guard.has_signal("manifest_changed"):
		build_guard.manifest_changed.connect(_on_online_event)
	_refresh()


func _build() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)

	var title := Label.new()
	title.text = "СЕТЕВАЯ ИГРА"
	UIStyle.style_title(title, 28, UIStyle.COLOR_ACCENT)
	box.add_child(title)

	var line := ColorRect.new()
	line.color = Color(0.3, 0.27, 0.21, 1.0)
	line.custom_minimum_size = Vector2(0, 2)
	box.add_child(line)

	_transport_label = Label.new()
	UIStyle.style_label(_transport_label, 13, UIStyle.COLOR_TEXT_DIM)
	box.add_child(_transport_label)

	_version_label = Label.new()
	_version_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_version_label.custom_minimum_size = Vector2(700, 0)
	UIStyle.style_label(_version_label, 13, UIStyle.COLOR_TEXT_DIM)
	box.add_child(_version_label)

	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(700, 44)
	UIStyle.style_label(_status_label, 15, UIStyle.COLOR_TEXT)
	box.add_child(_status_label)

	_help_label = Label.new()
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.custom_minimum_size = Vector2(700, 0)
	_help_label.text = "EOS не настроен. Скопируйте eos.cfg.example в eos.cfg рядом с project.godot и укажите Product ID, Sandbox ID, Deployment ID, Client ID и Client Secret из Epic Developer Portal (Product Settings → Clients). Для запуска двух копий на одном ПК используйте Epic Dev Auth Tool и флаг --eos-devtool=Player2. Без EOS-ключей можно тестировать сеть через ENet: запуск с --eosg-transport=enet."
	UIStyle.style_label(_help_label, 13, Color(0.78, 0.66, 0.5))
	box.add_child(_help_label)

	_retry_btn = Button.new()
	_retry_btn.text = "ПОВТОРИТЬ ВХОД"
	_retry_btn.custom_minimum_size = Vector2(0, 42)
	_retry_btn.visible = false
	UIStyle.style_button(_retry_btn, 18, HORIZONTAL_ALIGNMENT_CENTER)
	_retry_btn.pressed.connect(_on_retry_pressed)
	box.add_child(_retry_btn)

	# Имя игрока.
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 12)
	box.add_child(name_row)
	var name_label := Label.new()
	name_label.text = "ИМЯ ИГРОКА"
	name_label.custom_minimum_size = Vector2(170, 0)
	UIStyle.style_label(name_label, 15, UIStyle.COLOR_TEXT)
	name_row.add_child(name_label)
	_name_edit = LineEdit.new()
	_name_edit.max_length = 20
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_line_edit(_name_edit)
	_name_edit.text_changed.connect(_on_name_text_changed)
	_name_edit.text_submitted.connect(_on_name_submitted)
	_name_edit.focus_exited.connect(_on_name_focus_exited)
	name_row.add_child(_name_edit)

	# Выбор режима матча (хост; клиенты видят выбор хоста).
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	box.add_child(mode_row)
	var mode_label := Label.new()
	mode_label.text = "РЕЖИМ МАТЧА"
	mode_label.custom_minimum_size = Vector2(170, 0)
	UIStyle.style_label(mode_label, 15, UIStyle.COLOR_TEXT)
	mode_row.add_child(mode_label)
	_mode_range_btn = Button.new()
	_mode_range_btn.text = "СТРЕЛЬБИЩЕ"
	_mode_range_btn.toggle_mode = true
	_mode_range_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_range_btn.custom_minimum_size = Vector2(0, 42)
	UIStyle.style_button(_mode_range_btn, 17, HORIZONTAL_ALIGNMENT_CENTER)
	_mode_range_btn.pressed.connect(_on_mode_range_pressed)
	mode_row.add_child(_mode_range_btn)
	_mode_dm_btn = Button.new()
	_mode_dm_btn.text = "ДЕЗМАТЧ"
	_mode_dm_btn.toggle_mode = true
	_mode_dm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_dm_btn.custom_minimum_size = Vector2(0, 42)
	UIStyle.style_button(_mode_dm_btn, 17, HORIZONTAL_ALIGNMENT_CENTER)
	_mode_dm_btn.pressed.connect(_on_mode_dm_pressed)
	mode_row.add_child(_mode_dm_btn)

	# Действия в лобби (не в сети).
	_actions_box = VBoxContainer.new()
	_actions_box.add_theme_constant_override("separation", 8)
	box.add_child(_actions_box)

	_host_btn = _make_button("СОЗДАТЬ ЛОББИ (ХОСТ)", _on_host_pressed)
	_actions_box.add_child(_host_btn)
	_quick_btn = _make_button("БЫСТРАЯ ИГРА (АВТОПОИСК)", _on_quick_pressed)
	_actions_box.add_child(_quick_btn)

	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 10)
	_actions_box.add_child(join_row)
	_join_edit = LineEdit.new()
	_join_edit.placeholder_text = "ID лобби или адрес 127.0.0.1 (ENet)"
	_join_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_line_edit(_join_edit)
	join_row.add_child(_join_edit)
	_join_btn = Button.new()
	_join_btn.text = "ПОДКЛЮЧИТЬСЯ"
	UIStyle.style_button(_join_btn, 17, HORIZONTAL_ALIGNMENT_CENTER)
	_join_btn.pressed.connect(_on_join_pressed)
	join_row.add_child(_join_btn)

	# Информация о лобби (в сети).
	_lobby_box = VBoxContainer.new()
	_lobby_box.add_theme_constant_override("separation", 8)
	_lobby_box.visible = false
	box.add_child(_lobby_box)

	_lobby_title = Label.new()
	UIStyle.style_label(_lobby_title, 18, UIStyle.COLOR_ACCENT)
	_lobby_box.add_child(_lobby_title)

	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 10)
	_lobby_box.add_child(id_row)
	var id_label := Label.new()
	id_label.text = "ID ЛОББИ / АДРЕС"
	id_label.custom_minimum_size = Vector2(170, 0)
	UIStyle.style_label(id_label, 15, UIStyle.COLOR_TEXT)
	id_row.add_child(id_label)
	_id_edit = LineEdit.new()
	_id_edit.editable = false
	_id_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_line_edit(_id_edit)
	id_row.add_child(_id_edit)
	_copy_btn = Button.new()
	_copy_btn.text = "КОПИРОВАТЬ"
	UIStyle.style_button(_copy_btn, 15, HORIZONTAL_ALIGNMENT_CENTER)
	_copy_btn.pressed.connect(_on_copy_pressed)
	id_row.add_child(_copy_btn)

	_players_label = Label.new()
	_players_label.add_theme_font_size_override("font_size", 16)
	_players_label.add_theme_color_override("font_color", UIStyle.COLOR_TEXT)
	_players_label.custom_minimum_size = Vector2(0, 110)
	_lobby_box.add_child(_players_label)

	_start_btn = _make_button("НАЧАТЬ МАТЧ", _on_start_pressed, 22)
	_lobby_box.add_child(_start_btn)

	_waiting_label = Label.new()
	_waiting_label.text = "ОЖИДАНИЕ ХОЗЯИНА..."
	UIStyle.style_label(_waiting_label, 17, UIStyle.COLOR_TEXT_DIM)
	_waiting_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_box.add_child(_waiting_label)

	_leave_btn = _make_button("ВЫЙТИ ИЗ ЛОББИ", _on_leave_pressed, 18)
	_lobby_box.add_child(_leave_btn)

	# Кнопка «Назад».
	box.add_child(_spacer(4))
	_back_btn = _make_button("НАЗАД", _on_back_pressed, 20)
	box.add_child(_back_btn)


func _spacer(height: float) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, height)
	return spacer


func _make_button(text: String, callback: Callable, font_size: int = 20) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 46)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyle.style_button(button, font_size, HORIZONTAL_ALIGNMENT_CENTER)
	button.pressed.connect(callback)
	return button


func _style_line_edit(edit: LineEdit) -> void:
	edit.add_theme_font_size_override("font_size", 16)
	edit.add_theme_color_override("font_color", UIStyle.COLOR_TEXT)
	edit.add_theme_color_override("font_placeholder_color", UIStyle.COLOR_TEXT_DIM)
	edit.add_theme_color_override("font_uneditable_color", UIStyle.COLOR_TEXT_DIM)
	edit.add_theme_color_override("font_selected_color", Color(0.05, 0.05, 0.05))
	edit.add_theme_color_override("selection_color", UIStyle.COLOR_ACCENT)
	edit.add_theme_color_override("caret_color", UIStyle.COLOR_ACCENT)
	edit.add_theme_stylebox_override("normal", UIStyle.make_box(Color(0.06, 0.065, 0.065, 1.0), Color(0.24, 0.23, 0.2, 1.0), 1, 10.0, 6.0))
	edit.add_theme_stylebox_override("focus", UIStyle.make_box(Color(0.09, 0.085, 0.075, 1.0), UIStyle.COLOR_ACCENT, 2, 9.0, 5.0))
	edit.add_theme_stylebox_override("read_only", UIStyle.make_box(Color(0.055, 0.058, 0.058, 1.0), Color(0.2, 0.19, 0.17, 1.0), 1, 10.0, 6.0))


func grab_first_control() -> void:
	if _host_btn != null and _host_btn.visible and not _host_btn.disabled:
		_host_btn.grab_focus()
	elif _back_btn != null and not _back_btn.disabled:
		_back_btn.grab_focus()


func _on_session_ended(reason: String) -> void:
	_refresh()
	if reason != "":
		_status_label.text = "СЕССИЯ ЗАВЕРШЕНА: " + reason


func _on_online_event(_a = null, _b = null) -> void:
	_refresh()


func _refresh() -> void:
	var online := _online
	if online == null:
		_transport_label.text = "EOSG НЕДОСТУПЕН"
		_status_label.text = "СЕТЕВОЙ МОДУЛЬ НЕ ЗАГРУЖЕН"
		_help_label.visible = true
		if _retry_btn != null:
			_retry_btn.visible = false
		_actions_box.visible = true
		_lobby_box.visible = false
		for button in [_host_btn, _quick_btn, _join_btn, _back_btn]:
			if button != null:
				button.disabled = true
		return

	_transport_label.text = "СТАТУС СЕТИ: " + ("EOS P2P + EOS ЛОББИ" if online.is_eos_transport() else "ENET · РЕЖИМ РАЗРАБОТКИ")
	var build_guard := get_node_or_null("/root/BuildGuard")
	if build_guard != null:
		_version_label.text = str(build_guard.get_status_line())
		var blocked := str(build_guard.channel) == "release" and not bool(build_guard.online_allowed)
		_version_label.add_theme_color_override("font_color", Color("ff8a6a") if blocked else UIStyle.COLOR_TEXT_DIM)
	else:
		_version_label.text = "СБОРКА: защита версий недоступна"
	_status_label.text = str(online.status_text)
	var code := str(online.status_code)
	_help_label.visible = code == "no_credentials"

	var online_active: bool = online.is_online()
	_actions_box.visible = not online_active
	_lobby_box.visible = online_active
	_name_edit.editable = not _busy
	if not _name_edit.has_focus() and _name_edit.text != str(online.display_name):
		_name_edit.text = str(online.display_name)

	var version_blocked: bool = build_guard != null and str(build_guard.channel) == "release" and not bool(build_guard.online_allowed)
	var can_act: bool = not _busy and code != "connecting" and code != "obsolete" and not version_blocked
	_host_btn.disabled = not can_act
	_quick_btn.disabled = not can_act
	_join_btn.disabled = not can_act
	_join_edit.editable = not _busy
	_back_btn.disabled = _busy
	if _retry_btn != null:
		var show_retry: bool = not online_active and (code == "eos_error" or code == "obsolete" or code == "error" or code == "no_credentials")
		_retry_btn.visible = show_retry
		_retry_btn.text = "ПОВТОРИТЬ ПРОВЕРКУ" if code == "obsolete" else "ПОВТОРИТЬ ВХОД"
		_retry_btn.disabled = _busy or code == "connecting"

	# Режим матча: выбирает хост (или игрок до создания лобби).
	var current_selected_mode: int = int(online.get_game_mode())
	var can_choose_mode: bool = (not online_active) or bool(online.is_hosting)
	_mode_range_btn.disabled = _busy or not can_choose_mode
	_mode_dm_btn.disabled = _busy or not can_choose_mode
	_mode_range_btn.set_pressed_no_signal(current_selected_mode == 0)
	_mode_dm_btn.set_pressed_no_signal(current_selected_mode == 1)

	if online_active:
		var is_host: bool = bool(online.is_hosting)
		_lobby_title.text = "ЛОББИ СОЗДАНО · ВЫ ХОСТ" if is_host else "ПОДКЛЮЧЕНО К ЛОББИ"
		var target: String = str(online.get_join_target())
		if _id_edit.text != target:
			_id_edit.text = target
		_copy_btn.disabled = target == ""
		_start_btn.visible = is_host
		_start_btn.disabled = _busy
		_waiting_label.visible = not is_host
		_leave_btn.disabled = _busy
		_players_label.text = _format_players(online.get_roster(), int(online.get_local_peer_id()))


func _format_players(roster: Array, local_id: int) -> String:
	if roster.is_empty():
		return "ОЖИДАНИЕ ДАННЫХ О ЛОББИ..."
	var lines: Array[String] = []
	for entry in roster:
		var pid := int(entry.get("peer_id", 0))
		var line := "%d. %s" % [lines.size() + 1, str(entry.get("name", "?"))]
		if pid == 1:
			line += "  [ХОСТ]"
		if pid == local_id:
			line += "  [ВЫ]"
		lines.append(line)
	lines.append("")
	lines.append("ИГРОКОВ: %d / 4" % roster.size())
	if roster.size() == 1 and local_id == 1:
		lines.append("ОЖИДАНИЕ ИГРОКОВ... ПОДЕЛИТЕСЬ ID ЛОББИ")
	return "\n".join(lines)


func _on_name_text_changed(new_text: String) -> void:
	if _online == null:
		return
	# До входа в лобби применяем имя сразу; в лобби — по Enter/потере фокуса/действию.
	if not _online.is_online() and new_text.strip_edges() != "":
		_online.set_display_name(new_text)


func _commit_name() -> void:
	if _online == null or _name_edit == null:
		return
	_online.set_display_name(_name_edit.text)
	if _name_edit.text != str(_online.display_name):
		_name_edit.text = str(_online.display_name)


func _on_name_submitted(_text: String) -> void:
	_commit_name()
	_name_edit.release_focus()


func _on_name_focus_exited() -> void:
	_commit_name()


func _run_action(action: Callable) -> void:
	if _busy or _online == null:
		return
	_commit_name()
	_busy = true
	_refresh()
	await action.call()
	_busy = false
	if is_inside_tree():
		_refresh()


func _do_host() -> void:
	await _online.host_game()


func _do_quick() -> void:
	await _online.quick_play()


func _do_join() -> void:
	await _online.join_game(_join_edit.text)


func _do_leave() -> void:
	await _online.leave_session()


func _do_retry() -> void:
	await _online.ensure_ready_async(true)


func _on_retry_pressed() -> void:
	_run_action(_do_retry)


func _on_host_pressed() -> void:
	_run_action(_do_host)


func _on_quick_pressed() -> void:
	_run_action(_do_quick)


func _on_join_pressed() -> void:
	_run_action(_do_join)


func _on_leave_pressed() -> void:
	_run_action(_do_leave)


func _on_mode_range_pressed() -> void:
	if _online != null and (not _online.is_online() or _online.is_hosting):
		_online.set_lobby_mode(0)
	_refresh()


func _on_mode_dm_pressed() -> void:
	if _online != null and (not _online.is_online() or _online.is_hosting):
		_online.set_lobby_mode(1)
	_refresh()


func _on_start_pressed() -> void:
	if _online != null:
		_online.start_match()


func _on_copy_pressed() -> void:
	if _online != null:
		var target := str(_online.get_join_target())
		if target != "":
			DisplayServer.clipboard_set(target)
			_status_label.text = "ID СКОПИРОВАН В БУФЕР ОБМЕНА"


func _on_back_pressed() -> void:
	closed.emit()
