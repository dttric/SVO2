extends Control

## Компактная боковая панель выбора оружия (открывается по B в тире и дезматче).
## Прямоугольный список сбоку (слева внизу): номер клавиши, название, подсветка
## текущего/наведённого ствола и его ТТХ. Выбор — кликом по строке или клавишами
## 1–5 (клавиши обрабатывает сцена). После выбора панель скрывается.

signal weapon_selected(weapon_id: String)
signal close_requested

const WEAPON_DATA := preload("res://scripts/weapon_data.gd")
const UIStyle := preload("res://scripts/ui_style.gd")

const PANEL_SIZE := Vector2(288.0, 196.0)
const SCREEN_MARGIN_LEFT: float = 20.0
## Панель прижата к левому краю и чуть выше вертикального центра — не мешает
## виджету здоровья в дезматче и подсказкам внизу.
const SCREEN_OFFSET_Y: float = -50.0

const COLOR_BACKDROP := Color(0.008, 0.01, 0.013, 0.42)
const COLOR_PANEL := Color(0.02, 0.023, 0.027, 0.9)
const COLOR_PANEL_BORDER := Color(0.24, 0.22, 0.18, 0.92)
const COLOR_ROW := Color(0.06, 0.065, 0.07, 0.55)
const COLOR_ROW_BORDER := Color(0.16, 0.15, 0.13, 0.6)
const COLOR_ROW_CURRENT := Color(0.17, 0.135, 0.08, 0.96)
const COLOR_ROW_HOVER := Color(0.24, 0.185, 0.095, 0.97)
const COLOR_ACCENT := Color(0.85, 0.68, 0.4, 1.0)
const COLOR_TEXT := Color(0.87, 0.85, 0.79, 1.0)
const COLOR_TEXT_ACTIVE := Color(0.98, 0.86, 0.62, 1.0)
const COLOR_TEXT_DIM := Color(0.6, 0.58, 0.52, 0.95)
const COLOR_STATS := Color(0.72, 0.7, 0.64, 0.95)

var _ids: Array[String] = []
var _current_id: String = ""
var _hover_index: int = -1
var _panel: PanelContainer
var _list: VBoxContainer
var _stats_label: Label
var _rows: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func _build_ui() -> void:
	# Затемнение фона (клик мимо панели закрывает её).
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = COLOR_BACKDROP
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_panel = PanelContainer.new()
	_panel.name = "Panel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.anchor_left = 0.0
	_panel.anchor_top = 0.5
	_panel.anchor_right = 0.0
	_panel.anchor_bottom = 0.5
	_panel.offset_left = SCREEN_MARGIN_LEFT
	_panel.offset_right = SCREEN_MARGIN_LEFT + PANEL_SIZE.x
	_panel.offset_top = SCREEN_OFFSET_Y - PANEL_SIZE.y * 0.5
	_panel.offset_bottom = SCREEN_OFFSET_Y + PANEL_SIZE.y * 0.5
	_panel.add_theme_stylebox_override("panel", UIStyle.make_box(COLOR_PANEL, COLOR_PANEL_BORDER, 1, 10.0, 7.0))
	add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(box)

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(header)
	var header_label := Label.new()
	header_label.text = "ОРУЖИЕ · 1–5"
	header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIStyle.style_label(header_label, 10, COLOR_TEXT_DIM)
	header.add_child(header_label)
	var close_label := Label.new()
	close_label.text = "B / Esc"
	close_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	close_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIStyle.style_label(close_label, 10, COLOR_TEXT_DIM)
	header.add_child(close_label)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 1)
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_list)

	_stats_label = Label.new()
	_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_label.custom_minimum_size = Vector2(0, 24)
	_stats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIStyle.style_label(_stats_label, 9, COLOR_STATS)
	box.add_child(_stats_label)


func _rebuild_rows() -> void:
	for row in _rows:
		var node: Control = row.get("panel")
		if node != null and is_instance_valid(node):
			_list.remove_child(node)
			node.queue_free()
	_rows.clear()
	_ids = WEAPON_DATA.get_order()
	for i in _ids.size():
		var data: Dictionary = WEAPON_DATA.get_weapon(_ids[i])
		var row_panel := PanelContainer.new()
		row_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		row_panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		row_panel.custom_minimum_size = Vector2(0, 23)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 7)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_panel.add_child(line)
		var key_label := Label.new()
		key_label.text = str(i + 1)
		key_label.custom_minimum_size = Vector2(15, 0)
		key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		key_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UIStyle.style_label(key_label, 12, COLOR_TEXT_DIM)
		line.add_child(key_label)
		var name_label := Label.new()
		name_label.text = str(data.get("name", _ids[i]))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UIStyle.style_label(name_label, 13, COLOR_TEXT)
		line.add_child(name_label)
		row_panel.mouse_entered.connect(_on_row_hover.bind(i, true))
		row_panel.mouse_exited.connect(_on_row_hover.bind(i, false))
		row_panel.gui_input.connect(_on_row_gui_input.bind(i))
		_list.add_child(row_panel)
		_rows.append({"panel": row_panel, "key": key_label, "name": name_label})


## Открыть панель с подсветкой текущего оружия.
func open(current_weapon_id: String) -> void:
	_current_id = current_weapon_id
	_hover_index = -1
	_rebuild_rows()
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_refresh_styles()


## Скрыть панель.
func close() -> void:
	if not visible and _hover_index == -1:
		return
	visible = false
	_hover_index = -1
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Обновить подсветку текущего оружия без пересоздания строк (прокрутка мыши).
func set_current(weapon_id: String) -> void:
	if _current_id == weapon_id and _hover_index == -1:
		return
	_current_id = weapon_id
	_hover_index = -1
	if visible:
		_refresh_styles()


func is_open() -> bool:
	return visible


func get_weapon_ids() -> Array[String]:
	return _ids.duplicate()


## Программный выбор по индексу (для клавиш 1–5 из сцены).
func select_index(index: int) -> bool:
	if index < 0 or index >= _ids.size():
		return false
	weapon_selected.emit(_ids[index])
	return true


func _row_box(state: int) -> StyleBoxFlat:
	# state: 0 — обычная, 1 — текущее оружие, 2 — наведение.
	var bg := COLOR_ROW
	var border := COLOR_ROW_BORDER
	var width := 1
	if state == 2:
		bg = COLOR_ROW_HOVER
		border = COLOR_ACCENT
		width = 1
	elif state == 1:
		bg = COLOR_ROW_CURRENT
		border = COLOR_ACCENT
		width = 1
	return UIStyle.make_box(bg, border, width, 8.0, 2.0)


func _refresh_styles() -> void:
	for i in _rows.size():
		var row: Dictionary = _rows[i]
		var is_current := _ids[i] == _current_id
		var is_hover := i == _hover_index
		var state := 2 if is_hover else (1 if is_current else 0)
		var panel: PanelContainer = row.get("panel")
		var key_label: Label = row.get("key")
		var name_label: Label = row.get("name")
		if panel != null and is_instance_valid(panel):
			panel.add_theme_stylebox_override("panel", _row_box(state))
		var key_color := COLOR_ACCENT if (is_hover or is_current) else COLOR_TEXT_DIM
		var name_color := COLOR_TEXT_ACTIVE if (is_hover or is_current) else COLOR_TEXT
		if key_label != null and is_instance_valid(key_label):
			UIStyle.style_label(key_label, 12, key_color)
		if name_label != null and is_instance_valid(name_label):
			UIStyle.style_label(name_label, 13, name_color)
	if _stats_label != null:
		var focus_id := _current_id
		if _hover_index >= 0 and _hover_index < _ids.size():
			focus_id = _ids[_hover_index]
		if focus_id != "":
			var data: Dictionary = WEAPON_DATA.get_weapon(focus_id)
			_stats_label.text = WEAPON_DATA.format_stats(data)


func _on_row_hover(index: int, entered: bool) -> void:
	if entered:
		_hover_index = index
	elif _hover_index == index:
		_hover_index = -1
	_refresh_styles()


func _on_row_gui_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and index >= 0 and index < _ids.size():
			weapon_selected.emit(_ids[index])
			accept_event()


func _gui_input(event: InputEvent) -> void:
	# Клик вне панели — закрыть.
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close_requested.emit()
			accept_event()
