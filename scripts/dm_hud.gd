extends CanvasLayer

## HUD дезматча: прицел, HP и состояние частей тела с дебаффами,
## оружие/патроны, таблица счёта, килл-фид, экраны смерти/конца матча и
## колесо бесплатного выбора оружия (открывается по B). Интерфейс строится кодом.

signal buy_requested(weapon_id: String)
signal close_shop_requested
signal leave_requested

const UIStyle = preload("res://scripts/ui_style.gd")
const DM_RULES = preload("res://scripts/deathmatch_rules.gd")
const CROSSHAIR_SCRIPT = preload("res://scripts/crosshair.gd")
const HP_INDICATOR = preload("res://scripts/hp_indicator.gd")
const DEBUFF_CHIP = preload("res://scripts/debuff_chip.gd")
const AMMO_COUNTER = preload("res://scripts/ammo_counter.gd")
const WEAPON_WHEEL = preload("res://scripts/weapon_wheel.gd")
const DAMAGE_OVERLAY = preload("res://scripts/damage_overlay.gd")
const SCOPE_OVERLAY = preload("res://scripts/scope_overlay.gd")

@export var player_path: NodePath = ^"../Player"

var _crosshair: Control
var _match_label: Label
var _scoreboard_label: Label
var _killfeed_label: Label
var _damage_overlay: Control
var _hp_flash_tween: Tween
var _hp_widget: Control
var _debuff_box: VBoxContainer
var _debuff_chips: Dictionary = {}
var _head_overlay: ColorRect
var _ammo_counter: Control
var _respawn_label: Label

var _weapon_wheel: Control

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
	_build_damage_overlay()
	_build_head_overlay()
	_build_crosshair()
	_build_hud()
	_build_health_widget()
	_build_weapon_wheel()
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
	# Оптика снайперки — поверх прицела, но под остальным HUD.
	var scope_overlay: Control = SCOPE_OVERLAY.new()
	scope_overlay.name = "ScopeOverlay"
	add_child(scope_overlay)
	scope_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Здоровье в стиле референса: полоса HP и блочный силуэт тела, закреплённые
## справа снизу над панелью патронов. Дебафф-плашки остаются на прежнем месте —
## слева снизу (якорь bottom-left).
func _build_health_widget() -> void:
	_hp_widget = HP_INDICATOR.new()
	_hp_widget.name = "HealthWidget"
	_hp_widget.anchor_left = 1.0
	_hp_widget.anchor_top = 1.0
	_hp_widget.anchor_right = 1.0
	_hp_widget.anchor_bottom = 1.0
	var ammo_top := -26.0 - AMMO_COUNTER.PANEL_SIZE.y
	var widget_bottom := ammo_top - 12.0
	_hp_widget.offset_left = -24.0 - HP_INDICATOR.CARD_SIZE.x
	_hp_widget.offset_right = -24.0
	_hp_widget.offset_top = widget_bottom - HP_INDICATOR.CARD_SIZE.y
	_hp_widget.offset_bottom = widget_bottom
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
	_debuff_box.offset_left = 24.0
	_debuff_box.offset_top = -146.0
	_debuff_box.offset_right = 284.0
	_debuff_box.offset_bottom = -46.0
	add_child(_debuff_box)

	for kind in [DEBUFF_CHIP.Kind.HIT, DEBUFF_CHIP.Kind.RELOAD, DEBUFF_CHIP.Kind.SPEED, DEBUFF_CHIP.Kind.HEAD]:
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
		DEBUFF_CHIP.Kind.HEAD:
			return "head"
		_:
			return "speed"


func _update_debuff_chips(state: Dictionary) -> void:
	var hit_slow := float(state.get("hit_slow", 0.0))
	var hit_left := maxf(float(state.get("hit_slow_left", 0.0)), 0.0)
	var leg_slow := float(state.get("leg_slow", 0.0))
	var reload_slow := float(state.get("reload_slow", 0.0))
	var head_trauma := float(state.get("head_trauma", 0.0))

	var hit_chip = _debuff_chips.get("hit")
	if hit_chip != null:
		hit_chip.visible = hit_slow > 0.0
		if hit_slow > 0.0:
			hit_chip.set_label("Удар −%d%% (%.1fс)" % [int(round(hit_slow * 100.0)), hit_left])

	var reload_chip = _debuff_chips.get("reload")
	if reload_chip != null:
		reload_chip.visible = reload_slow > 0.001
		if reload_slow > 0.001:
			reload_chip.set_label("Перезарядка +%d%%" % int(round(reload_slow * 100.0)))

	var speed_chip = _debuff_chips.get("speed")
	if speed_chip != null:
		var total_slow := clampf(leg_slow + (hit_slow if hit_slow > 0.0 else 0.0), 0.0, 0.7)
		speed_chip.visible = total_slow > 0.001
		if total_slow > 0.001:
			speed_chip.set_label("Скорость −%d%%" % int(round(total_slow * 100.0)))

	var head_chip = _debuff_chips.get("head")
	if head_chip != null:
		head_chip.visible = head_trauma > 0.001
		if head_trauma > 0.001:
			head_chip.set_label("Голова: прицел %d%%" % int(round(head_trauma * 100.0)))


## Экранные эффекты потери здоровья: самый нижний слой HUD, под виньеткой
## травмы головы, прицелом и виджетами.
func _build_damage_overlay() -> void:
	_damage_overlay = DAMAGE_OVERLAY.new()
	_damage_overlay.name = "DamageOverlay"
	add_child(_damage_overlay)


func _build_head_overlay() -> void:
	# Тёмно-красная виньетка от травмы головы: рисуется под остальным HUD.
	_head_overlay = ColorRect.new()
	_head_overlay.name = "HeadTraumaOverlay"
	_head_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_head_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
render_mode unshaded;
uniform float trauma : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec2 p = UV - vec2(0.5);
	float aspect = SCREEN_PIXEL_SIZE.y / max(SCREEN_PIXEL_SIZE.x, 0.0001);
	p.x *= aspect;
	float d = length(p);
	float pulse = 0.86 + 0.14 * sin(TIME * (2.2 + trauma * 4.0));
	float edge = smoothstep(0.16, 0.72, d);
	float alpha = edge * trauma * pulse * 0.94;
	vec3 col = mix(vec3(0.32, 0.0, 0.0), vec3(0.10, 0.0, 0.0), edge);
	COLOR = vec4(col, alpha);
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("trauma", 0.0)
	_head_overlay.material = material
	_head_overlay.visible = false
	add_child(_head_overlay)


func _build_hud() -> void:
	var overlay := preload("res://scripts/camera_overlay.gd").new()
	overlay.mode = "ДЕЗМАТЧ"
	add_child(overlay)

	_match_label = _make_label("", 15, UIStyle.COLOR_TEXT, 6)
	_match_label.position = Vector2(28, 52)
	add_child(_match_label)

	_scoreboard_label = _make_label("", 16, UIStyle.COLOR_TEXT, 6)
	_scoreboard_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_scoreboard_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_scoreboard_label.offset_left = -385
	_scoreboard_label.offset_top = 25
	_scoreboard_label.size = Vector2(352, 170)
	add_child(_scoreboard_label)

	_killfeed_label = _make_label("", 15, Color(0.86, 0.82, 0.72), 6)
	_killfeed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_killfeed_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_killfeed_label.offset_left = -385
	_killfeed_label.offset_top = 200
	_killfeed_label.size = Vector2(352, 140)
	add_child(_killfeed_label)

	_ammo_counter = AMMO_COUNTER.new()
	_ammo_counter.name = "AmmoCounter"
	add_child(_ammo_counter)
	_ammo_counter.anchor_left = 1.0
	_ammo_counter.anchor_top = 1.0
	_ammo_counter.anchor_right = 1.0
	_ammo_counter.anchor_bottom = 1.0
	_ammo_counter.offset_left = -24.0 - AMMO_COUNTER.PANEL_SIZE.x
	_ammo_counter.offset_right = -24.0
	_ammo_counter.offset_top = -26.0 - AMMO_COUNTER.PANEL_SIZE.y
	_ammo_counter.offset_bottom = -26.0


	_respawn_label = _make_label("", 18, Color(0.95, 0.6, 0.4), 6)
	_respawn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_respawn_label.position = Vector2(440, 640)
	_respawn_label.size = Vector2(400, 30)
	add_child(_respawn_label)


func _build_weapon_wheel() -> void:
	_weapon_wheel = WEAPON_WHEEL.new()
	_weapon_wheel.name = "WeaponWheel"
	add_child(_weapon_wheel)
	_weapon_wheel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_weapon_wheel.visible = false
	_weapon_wheel.weapon_selected.connect(_on_wheel_weapon_selected)
	_weapon_wheel.close_requested.connect(_on_wheel_close_requested)


func _on_wheel_weapon_selected(weapon_id: String) -> void:
	buy_requested.emit(weapon_id)


func _on_wheel_close_requested() -> void:
	close_shop_requested.emit()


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


func flash_hit_marker() -> void:
	if _crosshair != null and _crosshair.has_method("show_hit_marker"):
		_crosshair.show_hit_marker()


## Импульс визуального импакта от потери здоровья (вызывается сценой по попаданию):
## amount — реально потерянные HP, killed — смертельный удар.
func trigger_damage_feedback(amount: float, killed: bool = false) -> void:
	if _damage_overlay != null and _damage_overlay.has_method("apply_damage"):
		_damage_overlay.apply_damage(amount, killed)
	_flash_hp_widget(killed)


func _flash_hp_widget(killed: bool = false) -> void:
	if _hp_widget == null:
		return
	if _hp_flash_tween != null and _hp_flash_tween.is_valid():
		_hp_flash_tween.kill()
	_hp_widget.modulate = Color(1.95, 0.34, 0.28, 1.0) if killed else Color(1.72, 0.42, 0.36, 1.0)
	_hp_flash_tween = create_tween()
	_hp_flash_tween.tween_property(_hp_widget, "modulate", Color.WHITE, 0.5 if killed else 0.38).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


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

	# Прицел.
	_crosshair.visible = alive and not match_ended

	# Матч.
	var mode_name := "СЕТЕВОЙ ДЕЗМАТЧ" if bool(state.get("online", false)) else "ЛОКАЛЬНЫЙ ДЕЗМАТЧ"
	_match_label.text = "%s · ДО %d УБИЙСТВ" % [mode_name, DM_RULES.KILL_LIMIT]

	# HP: виджет с полосой и чистым силуэтом тела + пилюли дебаффов.
	var hp := float(state.get("hp", 100.0))
	var max_hp := float(state.get("max_hp", 100.0))
	var parts: Dictionary = state.get("part_damage", {})
	if _hp_widget != null and _hp_widget.has_method("set_health"):
		_hp_widget.set_health(hp, max_hp, parts)
	if _damage_overlay != null and _damage_overlay.has_method("set_health_state"):
		_damage_overlay.set_health_state(hp, max_hp, alive)
	_update_debuff_chips(state)
	if _head_overlay != null:
		var head_trauma := clampf(float(state.get("head_trauma", 0.0)), 0.0, 1.0)
		_head_overlay.visible = head_trauma > 0.001
		if _head_overlay.visible:
			(_head_overlay.material as ShaderMaterial).set_shader_parameter("trauma", head_trauma)

	# Оружие, патроны.
	if _ammo_counter != null:
		_ammo_counter.set_state(
			str(state.get("weapon_name", "")),
			int(state.get("ammo", 0)),
			str(state.get("reserve_text", "0")),
			bool(state.get("reloading", false))
		)

	# Таблица счёта.
	_scoreboard_label.text = _format_scoreboard(state)

	# Экран смерти / респавн.
	_death_root.visible = (not alive) and not match_ended and not shop_open
	if _death_root.visible:
		var t := maxf(float(state.get("respawn_time_left", 0.0)), 0.0)
		_death_sub.text = "ВОЗРОЖДЕНИЕ ЧЕРЕЗ %.1f с" % t

	# Колесо выбора оружия (B): показать/скрыть; выбор обрабатывает сцена.
	var wheel_visible := shop_open and not match_ended
	if _weapon_wheel != null:
		if wheel_visible:
			if not _weapon_wheel.is_open():
				_weapon_wheel.open(str(state.get("weapon_id", "pistol")))
			else:
				_weapon_wheel.set_current(str(state.get("weapon_id", "pistol")))
		elif _weapon_wheel.is_open():
			_weapon_wheel.close()

	# Конец матча.
	_end_root.visible = match_ended
	if match_ended:
		var winner_name := str(state.get("winner_name", ""))
		_end_title.text = "ПОБЕДА: %s" % winner_name if winner_name != "" else "МАТЧ ЗАВЕРШЁН"
		_end_board.text = _format_end_board(state)

	# Во время конца матча прячем лишние элементы.
	if match_ended:
		_death_root.visible = false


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
