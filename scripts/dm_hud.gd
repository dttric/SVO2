extends CanvasLayer

## HUD дезматча: прицел, HP и состояние частей тела с дебаффами, деньги,
## оружие/патроны, таблица счёта, килл-фид, экраны смерти/конца матча и
## магазин оружия в стиле CS2 (открывается по B). Интерфейс строится кодом.

signal buy_requested(weapon_id: String)
signal sell_requested
signal close_shop_requested
signal leave_requested

const UIStyle = preload("res://scripts/ui_style.gd")
const WeaponData = preload("res://scripts/weapon_data.gd")
const DM_RULES = preload("res://scripts/deathmatch_rules.gd")
const CROSSHAIR_SCRIPT = preload("res://scripts/crosshair.gd")
const HP_INDICATOR = preload("res://scripts/hp_indicator.gd")
const DEBUFF_CHIP = preload("res://scripts/debuff_chip.gd")

@export var player_path: NodePath = ^"../Player"

var _crosshair: Control
var _title_label: Label
var _match_label: Label
var _scoreboard_label: Label
var _killfeed_label: Label
var _hp_widget: Control
var _debuff_box: VBoxContainer
var _debuff_chips: Dictionary = {}
var _money_label: Label
var _weapon_label: Label
var _ammo_label: Label
var _hint_label: Label
var _respawn_label: Label

var _shop_root: Control
var _shop_money_label: Label
var _shop_status_label: Label
var _shop_slots_label: Label
var _buy_buttons: Dictionary = {}
var _buy_price_labels: Dictionary = {}
var _sell_btn: Button

var _death_root: Control
var _death_title: Label
var _death_sub: Label

var _end_root: Control
var _end_title: Label
var _end_board: Label
var _end_leave_btn: Button

var _killfeed: Array = []   # [{text, ttl}]
var _last_state: Dictionary = {}


func _ready() -> void:
	layer = 2
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_crosshair()
	_build_hud()
	_build_health_widget()
	_build_shop()
	_build_death_overlay()
	_build_end_overlay()


func _process(delta: float) -> void:
	var changed := false
	for entry in _killfeed:
		entry["ttl"] = float(entry["ttl"]) - delta
		if float(entry["ttl"]) <= 0.0:
			changed = true
	_killfeed = _killfeed.filter(func(e) -> bool: return float(e["ttl"]) > 0.0)
	if changed or not _killfeed.is_empty():
		_refresh_killfeed()


func _build_crosshair() -> void:
	_crosshair = Control.new()
	_crosshair.set_script(CROSSHAIR_SCRIPT)
	add_child(_crosshair)
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Здоровье в стиле референса: карточка с полосой HP и чистым силуэтом тела,
## пришвартованная к левому нижнему углу. Дебаффы-пилюли — на якоре слева снизу
## от карточки здоровья (дочерний контейнер карточки, растёт вниз от её низа).
func _build_health_widget() -> void:
	_hp_widget = HP_INDICATOR.new()
	_hp_widget.name = "HealthWidget"
	_hp_widget.anchor_left = 0.0
	_hp_widget.anchor_top = 1.0
	_hp_widget.anchor_right = 0.0
	_hp_widget.anchor_bottom = 1.0
	_hp_widget.offset_left = 24.0
	_hp_widget.offset_top = -300.0
	_hp_widget.offset_right = 24.0 + HP_INDICATOR.CARD_SIZE.x
	_hp_widget.offset_bottom = -152.0
	_hp_widget.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_widget)

	_debuff_box = VBoxContainer.new()
	_debuff_box.name = "DebuffBox"
	_debuff_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debuff_box.add_theme_constant_override("separation", 4)
	_debuff_box.anchor_left = 0.0
	_debuff_box.anchor_top = 1.0
	_debuff_box.anchor_right = 0.0
	_debuff_box.anchor_bottom = 1.0
	_debuff_box.offset_left = 0.0
	_debuff_box.offset_top = 6.0
	_debuff_box.offset_right = 260.0
	_debuff_box.offset_bottom = 6.0 + 86.0
	_hp_widget.add_child(_debuff_box)

	for kind in [DEBUFF_CHIP.Kind.HIT, DEBUFF_CHIP.Kind.RELOAD, DEBUFF_CHIP.Kind.SPEED]:
		var chip = DEBUFF_CHIP.new()
		chip.setup(kind, "")
		chip.visible = false
		_debuff_box.add_child(chip)
		_debuff_chips[_chip_key(kind)] = chip


func _chip_key(kind: int) -> String:
	match kind:
		DEBUFF_CHIP.Kind.HIT:
			return "hit"
		DEBUFF_CHIP.Kind.RELOAD:
			return "reload"
		_:
			return "speed"


func _update_debuff_chips(state: Dictionary) -> void:
	var hit_slow := float(state.get("hit_slow", 0.0))
	var hit_left := maxf(float(state.get("hit_slow_left", 0.0)), 0.0)
	var leg_slow := float(state.get("leg_slow", 0.0))
	var torso_slow := float(state.get("torso_slow", 0.0))

	var hit_chip = _debuff_chips.get("hit")
	if hit_chip != null:
		hit_chip.visible = hit_slow > 0.0
		if hit_slow > 0.0:
			hit_chip.set_label("Удар −%d%% (%.1fс)" % [int(round(hit_slow * 100.0)), hit_left])

	var reload_chip = _debuff_chips.get("reload")
	if reload_chip != null:
		reload_chip.visible = torso_slow > 0.0
		if torso_slow > 0.0:
			reload_chip.set_label("Перезарядка −%d%%" % int(round(torso_slow * 100.0)))

	var speed_chip = _debuff_chips.get("speed")
	if speed_chip != null:
		speed_chip.visible = leg_slow > 0.0
		if leg_slow > 0.0:
			var total_slow := clampf(leg_slow + (hit_slow if hit_slow > 0.0 else 0.0), 0.0, 0.7)
			speed_chip.set_label("Скорость −%d%% (итого −%d%%)" % [int(round(leg_slow * 100.0)), int(round(total_slow * 100.0))])


func _build_hud() -> void:
	_title_label = _make_label("SVO2 // ДЕЗМАТЧ", 22, UIStyle.COLOR_ACCENT, 8)
	_title_label.position = Vector2(28, 22)
	add_child(_title_label)

	_match_label = _make_label("", 15, UIStyle.COLOR_TEXT, 6)
	_match_label.position = Vector2(28, 52)
	add_child(_match_label)

	_scoreboard_label = _make_label("", 16, UIStyle.COLOR_TEXT, 6)
	_scoreboard_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_scoreboard_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_scoreboard_label.position = Vector2(-380, 22)
	_scoreboard_label.size = Vector2(352, 170)
	add_child(_scoreboard_label)

	_killfeed_label = _make_label("", 15, Color(0.86, 0.82, 0.72), 6)
	_killfeed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_killfeed_label.position = Vector2(900, 200)
	_killfeed_label.size = Vector2(352, 140)
	add_child(_killfeed_label)

	_money_label = _make_label("$0", 26, Color(0.7, 0.9, 0.55), 8)
	_money_label.position = Vector2(28, 92)
	add_child(_money_label)

	_weapon_label = _make_label("", 18, UIStyle.COLOR_TEXT, 6)
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_weapon_label.position = Vector2(-420, -118)
	_weapon_label.size = Vector2(392, 26)
	add_child(_weapon_label)

	_ammo_label = _make_label("", 34, Color(0.9, 0.88, 0.8), 8)
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_ammo_label.position = Vector2(-420, -92)
	_ammo_label.size = Vector2(392, 40)
	add_child(_ammo_label)

	_hint_label = _make_label("WASD — движение   Space — прыжок   Ctrl — присед   B — магазин   1/2/3 — оружие   R — перезарядка   Esc — пауза", 14, UIStyle.COLOR_TEXT_DIM, 5)
	_hint_label.position = Vector2(28, 690)
	_hint_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hint_label.position = Vector2(24, -30)
	add_child(_hint_label)

	_respawn_label = _make_label("", 18, Color(0.95, 0.6, 0.4), 6)
	_respawn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_respawn_label.position = Vector2(440, 640)
	_respawn_label.size = Vector2(400, 30)
	add_child(_respawn_label)


func _build_shop() -> void:
	_shop_root = Control.new()
	_shop_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_shop_root.visible = false
	add_child(_shop_root)
	_shop_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.012, 0.015, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_shop_root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shop_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	UIStyle.style_panel(panel)
	panel.custom_minimum_size = Vector2(1040, 0)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	box.add_child(header)
	var title := Label.new()
	title.text = "МАГАЗИН ОРУЖИЯ"
	UIStyle.style_title(title, 26, UIStyle.COLOR_ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_shop_money_label = Label.new()
	_shop_money_label.text = "$0"
	UIStyle.style_label(_shop_money_label, 24, Color(0.7, 0.9, 0.55))
	header.add_child(_shop_money_label)

	_shop_status_label = Label.new()
	_shop_status_label.text = ""
	UIStyle.style_label(_shop_status_label, 14, UIStyle.COLOR_TEXT_DIM)
	box.add_child(_shop_status_label)

	var sep := ColorRect.new()
	sep.color = Color(0.28, 0.26, 0.22, 1.0)
	sep.custom_minimum_size = Vector2(0, 2)
	box.add_child(sep)

	var current_category := ""
	for weapon_id in WeaponData.get_order():
		var data: Dictionary = WeaponData.get_weapon(weapon_id)
		if str(data["category"]) != current_category:
			current_category = str(data["category"])
			var cat_label := Label.new()
			cat_label.text = current_category
			UIStyle.style_label(cat_label, 13, UIStyle.COLOR_ACCENT)
			box.add_child(cat_label)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		box.add_child(row)
		var name_label := Label.new()
		name_label.text = str(data["name"])
		name_label.custom_minimum_size = Vector2(215, 0)
		UIStyle.style_label(name_label, 16, UIStyle.COLOR_TEXT)
		row.add_child(name_label)
		var stats_label := Label.new()
		stats_label.text = WeaponData.format_stats(data)
		stats_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIStyle.style_label(stats_label, 13, UIStyle.COLOR_TEXT_DIM)
		row.add_child(stats_label)
		var price_label := Label.new()
		price_label.text = "$%d" % int(data["price"])
		price_label.custom_minimum_size = Vector2(64, 0)
		price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		UIStyle.style_label(price_label, 16, Color(0.7, 0.9, 0.55))
		row.add_child(price_label)
		var buy_btn := Button.new()
		buy_btn.text = "КУПИТЬ"
		buy_btn.custom_minimum_size = Vector2(140, 38)
		UIStyle.style_button(buy_btn, 15, HORIZONTAL_ALIGNMENT_CENTER)
		buy_btn.pressed.connect(_on_buy_pressed.bind(weapon_id))
		row.add_child(buy_btn)
		_buy_buttons[weapon_id] = buy_btn
		_buy_price_labels[weapon_id] = price_label

	box.add_child(_spacer(4))
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	box.add_child(footer)
	_shop_slots_label = Label.new()
	_shop_slots_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyle.style_label(_shop_slots_label, 15, UIStyle.COLOR_TEXT)
	footer.add_child(_shop_slots_label)
	_sell_btn = Button.new()
	_sell_btn.text = "ПРОДАТЬ ТЕКУЩЕЕ (50%)"
	_sell_btn.custom_minimum_size = Vector2(250, 40)
	UIStyle.style_button(_sell_btn, 15, HORIZONTAL_ALIGNMENT_CENTER)
	_sell_btn.pressed.connect(func() -> void: sell_requested.emit())
	footer.add_child(_sell_btn)
	var close_btn := Button.new()
	close_btn.text = "ЗАКРЫТЬ [B]"
	close_btn.custom_minimum_size = Vector2(160, 40)
	UIStyle.style_button(close_btn, 15, HORIZONTAL_ALIGNMENT_CENTER)
	close_btn.pressed.connect(func() -> void: close_shop_requested.emit())
	footer.add_child(close_btn)


func _build_death_overlay() -> void:
	_death_root = Control.new()
	_death_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_root.visible = false
	add_child(_death_root)
	_death_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	UIStyle.style_panel(panel)
	panel.custom_minimum_size = Vector2(440, 0)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	_death_title = Label.new()
	_death_title.text = "ВЫ УБИТЫ"
	UIStyle.style_title(_death_title, 40, Color(0.92, 0.3, 0.22))
	_death_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_death_title)
	_death_sub = Label.new()
	_death_sub.text = "ВОЗРОЖДЕНИЕ..."
	UIStyle.style_label(_death_sub, 18, UIStyle.COLOR_TEXT)
	_death_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_death_sub)


func _build_end_overlay() -> void:
	_end_root = Control.new()
	_end_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_end_root.visible = false
	add_child(_end_root)
	_end_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.012, 0.015, 0.78)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_end_root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	_end_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	UIStyle.style_panel(panel)
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	_end_title = Label.new()
	_end_title.text = "МАТЧ ЗАВЕРШЁН"
	UIStyle.style_title(_end_title, 34, UIStyle.COLOR_ACCENT)
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_end_title)
	_end_board = Label.new()
	_end_board.add_theme_font_size_override("font_size", 18)
	_end_board.add_theme_color_override("font_color", UIStyle.COLOR_TEXT)
	_end_board.custom_minimum_size = Vector2(0, 180)
	box.add_child(_end_board)
	_end_leave_btn = Button.new()
	_end_leave_btn.text = "В ГЛАВНОЕ МЕНЮ"
	_end_leave_btn.custom_minimum_size = Vector2(0, 48)
	UIStyle.style_button(_end_leave_btn, 20, HORIZONTAL_ALIGNMENT_CENTER)
	_end_leave_btn.pressed.connect(func() -> void: leave_requested.emit())
	box.add_child(_end_leave_btn)


func _make_label(text: String, font_size: int, color: Color, outline_size: int) -> Label:
	var label := Label.new()
	label.text = text
	UIStyle.style_label(label, font_size, color)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override("outline_size", outline_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _spacer(height: float) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, height)
	return spacer


func _on_buy_pressed(weapon_id: String) -> void:
	buy_requested.emit(weapon_id)


func flash_hit_marker() -> void:
	if _crosshair != null and _crosshair.has_method("show_hit_marker"):
		_crosshair.show_hit_marker()


func push_killfeed(text: String) -> void:
	_killfeed.append({"text": text, "ttl": 6.0})
	if _killfeed.size() > 5:
		_killfeed.pop_front()
	_refresh_killfeed()


func _refresh_killfeed() -> void:
	if _killfeed_label == null:
		return
	var lines: Array[String] = []
	for entry in _killfeed:
		lines.append(str(entry["text"]))
	_killfeed_label.text = "\n".join(lines)


## Единая точка обновления HUD (вызывается DeathmatchScene каждый кадр).
func set_scene_state(state: Dictionary) -> void:
	_last_state = state
	var alive := bool(state.get("alive", true))
	var match_ended := bool(state.get("match_ended", false))
	var shop_open := bool(state.get("shop_open", false))

	# Прицел и подсказка.
	_crosshair.visible = alive and not match_ended
	_hint_label.visible = alive and not match_ended

	# Матч.
	var mode_name := "СЕТЕВОЙ ДЕЗМАТЧ" if bool(state.get("online", false)) else "ЛОКАЛЬНЫЙ ДЕЗМАТЧ"
	_match_label.text = "%s · ДО %d УБИЙСТВ" % [mode_name, DM_RULES.KILL_LIMIT]

	# HP: виджет с полосой и чистым силуэтом тела + пилюли дебаффов.
	var hp := float(state.get("hp", 100.0))
	var max_hp := float(state.get("max_hp", 100.0))
	var parts: Dictionary = state.get("part_damage", {})
	if _hp_widget != null and _hp_widget.has_method("set_health"):
		_hp_widget.set_health(hp, max_hp, parts)
	_update_debuff_chips(state)

	# Деньги, оружие, патроны.
	_money_label.text = "$%d" % int(state.get("money", 0))
	_weapon_label.text = str(state.get("weapon_name", ""))
	var reserve_text := str(state.get("reserve_text", "0"))
	if bool(state.get("reloading", false)):
		_ammo_label.text = "ПЕРЕЗАРЯДКА  %d / %s" % [int(state.get("ammo", 0)), reserve_text]
		_ammo_label.modulate = Color(0.86, 0.68, 0.4)
	else:
		_ammo_label.text = "%d / %s" % [int(state.get("ammo", 0)), reserve_text]
		_ammo_label.modulate = Color(1.0, 0.34, 0.24) if int(state.get("ammo", 0)) <= 0 else Color(0.9, 0.88, 0.8)

	# Таблица счёта.
	_scoreboard_label.text = _format_scoreboard(state)

	# Экран смерти / респавн.
	_death_root.visible = (not alive) and not match_ended and not shop_open
	if _death_root.visible:
		var t := maxf(float(state.get("respawn_time_left", 0.0)), 0.0)
		_death_sub.text = "ВОЗРОЖДЕНИЕ ЧЕРЕЗ %.1f с" % t

	# Магазин.
	_shop_root.visible = shop_open and not match_ended
	if shop_open and not match_ended:
		_refresh_shop(state)

	# Конец матча.
	_end_root.visible = match_ended
	if match_ended:
		var winner_name := str(state.get("winner_name", ""))
		_end_title.text = "ПОБЕДА: %s" % winner_name if winner_name != "" else "МАТЧ ЗАВЕРШЁН"
		_end_board.text = _format_end_board(state)

	# Во время конца матча прячем лишние элементы.
	if match_ended:
		_death_root.visible = false


func _refresh_shop(state: Dictionary) -> void:
	var money := int(state.get("money", 0))
	var can_buy := bool(state.get("can_buy", false))
	var buy_time := maxf(float(state.get("buy_time_left", 0.0)), 0.0)
	var in_zone := bool(state.get("in_buy_zone", false))
	var loadout: Dictionary = state.get("loadout", {})
	var current_id := str(state.get("weapon_id", "pistol"))
	_shop_money_label.text = "$%d" % money
	if can_buy:
		_shop_status_label.text = "ЗОНА ЗАКУПКИ АКТИВНА · ОСТАЛОСЬ %.1f с (B / Esc — закрыть)" % buy_time
		_shop_status_label.modulate = Color(0.7, 0.9, 0.55)
	elif not in_zone:
		_shop_status_label.text = "ВНЕ ЗОНЫ ЗАКУПКИ · ВЕРНИТЕСЬ К ТОЧКЕ СПАВНА (%.1f с)" % buy_time
		_shop_status_label.modulate = Color(0.9, 0.6, 0.4)
	elif buy_time <= 0.0:
		_shop_status_label.text = "ВРЕМЯ ЗАКУПКИ ИСТЕКЛО (20 с после респавна)"
		_shop_status_label.modulate = Color(0.9, 0.5, 0.35)
	else:
		_shop_status_label.text = ""
	var primary_id := str(loadout.get("primary", ""))
	var secondary_id := str(loadout.get("secondary", "pistol"))
	var third_id := str(loadout.get("third", ""))
	var primary_name := "—" if primary_id == "" else str(WeaponData.get_weapon(primary_id)["name"])
	var secondary_name := str(WeaponData.get_weapon(secondary_id)["name"])
	var third_name := "—" if third_id == "" else str(WeaponData.get_weapon(third_id)["name"])
	_shop_slots_label.text = "СЕЙЧАС: %s  ·  1: %s  ·  2: %s  ·  3: %s" % [
		WeaponData.get_weapon(current_id)["name"],
		primary_name,
		secondary_name,
		third_name,
	]
	var both_primary_full := primary_id != "" and third_id != ""
	for weapon_id in WeaponData.get_order():
		var data: Dictionary = WeaponData.get_weapon(weapon_id)
		var btn: Button = _buy_buttons[weapon_id]
		var price := int(data["price"])
		var already := weapon_id == "pistol" or primary_id == weapon_id or third_id == weapon_id
		var affordable := money >= price
		if weapon_id == "pistol":
			btn.text = "СТАРТОВОЕ"
			btn.disabled = true
		elif already:
			btn.text = "КУПЛЕНО"
			btn.disabled = true
		elif not can_buy:
			btn.text = "НЕДОСТУПНО"
			btn.disabled = true
		elif not affordable:
			btn.text = "НЕ ХВАТАЕТ $%d" % (price - money)
			btn.disabled = true
		else:
			btn.text = "ЗАМЕНИТЬ" if both_primary_full else "КУПИТЬ"
			btn.disabled = false
	var current_slot := str(state.get("current_slot", "secondary"))
	var sell_slot := ""
	if current_slot != "secondary" and str(loadout.get(current_slot, "")) != "":
		sell_slot = current_slot
	elif primary_id != "":
		sell_slot = "primary"
	elif third_id != "":
		sell_slot = "third"
	if sell_slot == "" or not can_buy:
		_sell_btn.disabled = true
		_sell_btn.text = "ПРОДАТЬ ТЕКУЩЕЕ (50%)"
	else:
		var sell_id := str(loadout.get(sell_slot, ""))
		var sell_data: Dictionary = WeaponData.get_weapon(sell_id)
		_sell_btn.disabled = int(sell_data["price"]) <= 0
		_sell_btn.text = "ПРОДАТЬ %s ($%d)" % [str(sell_data["name"]), int(sell_data["price"]) / 2]


func _format_scoreboard(state: Dictionary) -> String:
	var stats: Dictionary = state.get("stats", {})
	var roster: Array = state.get("roster", [])
	var local_id := int(state.get("local_peer_id", 1))
	var lines: Array[String] = ["СЧЁТ МАТЧА:"]
	var entries: Array = []
	for entry in roster:
		var pid := int(entry.get("peer_id", 0))
		var st: Dictionary = stats.get(pid, {})
		entries.append({
			"name": str(entry.get("name", "?")),
			"kills": int(st.get("kills", 0)),
			"deaths": int(st.get("deaths", 0)),
			"local": pid == local_id,
		})
	if entries.is_empty() and not stats.is_empty():
		for pid in stats.keys():
			var st2: Dictionary = stats[pid]
			entries.append({"name": "Игрок %d" % int(pid), "kills": int(st2.get("kills", 0)), "deaths": int(st2.get("deaths", 0)), "local": int(pid) == local_id})
	entries.sort_custom(func(a, b) -> bool: return int(a["kills"]) > int(b["kills"]))
	var place := 1
	for item in entries:
		var prefix := "> " if bool(item["local"]) else "  "
		lines.append("%s%d. %s  %d / %d" % [prefix, place, item["name"], item["kills"], item["deaths"]])
		place += 1
	if entries.is_empty():
		lines.append("  ОЖИДАНИЕ ИГРОКОВ...")
	return "\n".join(lines)


func _format_end_board(state: Dictionary) -> String:
	var stats: Dictionary = state.get("stats", {})
	var roster: Array = state.get("roster", [])
	var local_id := int(state.get("local_peer_id", 1))
	var entries: Array = []
	for entry in roster:
		var pid := int(entry.get("peer_id", 0))
		var st: Dictionary = stats.get(pid, {})
		entries.append({"name": str(entry.get("name", "?")), "kills": int(st.get("kills", 0)), "deaths": int(st.get("deaths", 0)), "local": pid == local_id})
	entries.sort_custom(func(a, b) -> bool: return int(a["kills"]) > int(b["kills"]))
	var lines: Array[String] = []
	var place := 1
	for item in entries:
		lines.append("%d. %s%s  —  убийств: %d, смертей: %d" % [place, item["name"], "  [ВЫ]" if bool(item["local"]) else "", item["kills"], item["deaths"]])
		place += 1
	return "\n".join(lines)
