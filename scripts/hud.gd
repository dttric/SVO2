extends CanvasLayer

## HUD стрельбища: счёт, режим прицеливания, счётчик патронов, хит-маркер,
## сетевой счёт и колесо выбора оружия (открывается по B, скрывается после
## выбора оружия; клавиши 1–5 и колесо мыши работают и без открытия колеса).

const WEAPON_WHEEL := preload("res://scripts/weapon_wheel.gd")
const AMMO_COUNTER = preload("res://scripts/ammo_counter.gd")
const SCOPE_OVERLAY = preload("res://scripts/scope_overlay.gd")

signal weapon_wheel_selected(weapon_id: String)
signal weapon_wheel_close_requested

@export var player_path: NodePath = ^"../Player"

@onready var _score_label: Label = $ScoreLabel
@onready var _mode_label: Label = $ModeLabel
@onready var _net_label: Label = get_node_or_null("NetLabel")
@onready var _crosshair: Control = $Crosshair

var _score: int = 0
var _online: Node
var _ammo_counter: Control
var _ammo_current: int = 0
var _ammo_reserve: int = 0
var _weapon_reloading: bool = false
var _weapon_name: String = "Винтовка АК"
var _weapon_wheel: Control


func _ready() -> void:
	$TitleLabel.hide()
	add_child(preload("res://scripts/camera_overlay.gd").new())
	# Оптика снайперки — поверх 3D, но под прицелом, текстами и оверлеями HUD.
	var scope_overlay: Control = SCOPE_OVERLAY.new()
	scope_overlay.name = "ScopeOverlay"
	add_child(scope_overlay)
	scope_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	move_child(scope_overlay, 0)
	_mode_label.position.x = 33
	_mode_label.add_theme_color_override("font_color", Color("bdcbd3"))
	_score_label.add_theme_font_size_override("font_size", 20)
	_score_label.add_theme_color_override("font_color", Color("e1e9ed"))
	_score_label.offset_right = -33
	_build_ammo_counter()
	_build_weapon_wheel()
	var player := get_node_or_null(player_path)
	if player != null:
		if player.has_signal("target_hit"):
			player.target_hit.connect(_on_target_hit)
		if player.has_signal("aim_mode_changed"):
			player.aim_mode_changed.connect(_on_aim_mode_changed)
		if player.has_method("get_aim_mode"):
			_on_aim_mode_changed(player.get_aim_mode())
		# Патроны и перезарядка.
		var weapon = player.get("weapon")
		if weapon != null:
			if weapon.has_signal("ammo_changed"):
				weapon.ammo_changed.connect(_on_ammo_changed)
			if weapon.has_signal("reload_started"):
				weapon.reload_started.connect(_on_reload_started)
			if weapon.has_signal("reload_finished"):
				weapon.reload_finished.connect(_on_reload_finished)
			_weapon_reloading = bool(weapon.get("is_reloading"))
			_weapon_name = str(weapon.get("current_weapon_name"))
			_on_ammo_changed(int(weapon.get("current_ammo")), int(weapon.get("reserve_ammo")))
	_score_label.text = _format_score()

	_online = get_node_or_null("/root/Online")
	if _online != null:
		if _online.has_signal("roster_changed"):
			_online.roster_changed.connect(_on_network_event)
		if _online.has_signal("scores_changed"):
			_online.scores_changed.connect(_on_network_event)
		if _online.has_signal("session_ended"):
			_online.session_ended.connect(_on_network_event)
	_refresh_network()


func _on_network_event(_arg = null) -> void:
	_refresh_network()


## Название текущего оружия (обновляется при свободном выборе в тире).
func set_weapon_name(text: String) -> void:
	_weapon_reloading = false
	_weapon_name = text
	_refresh_ammo()
	_refresh_mode_label()


## Тёмная панель счётчика патронов в правом нижнем углу: название оружия,
## крупно текущий магазин, справа «запас» и «/ N».
func _build_ammo_counter() -> void:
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


# --- Колесо выбора оружия (B) ---

func _build_weapon_wheel() -> void:
	_weapon_wheel = WEAPON_WHEEL.new()
	_weapon_wheel.name = "WeaponWheel"
	add_child(_weapon_wheel)
	_weapon_wheel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_weapon_wheel.visible = false
	_weapon_wheel.weapon_selected.connect(_on_wheel_weapon_selected)
	_weapon_wheel.close_requested.connect(_on_wheel_close_requested)


func _on_wheel_weapon_selected(weapon_id: String) -> void:
	weapon_wheel_selected.emit(weapon_id)


func _on_wheel_close_requested() -> void:
	weapon_wheel_close_requested.emit()


func open_weapon_wheel(current_weapon_id: String) -> void:
	if _weapon_wheel != null:
		_weapon_wheel.open(current_weapon_id)


func close_weapon_wheel() -> void:
	if _weapon_wheel != null:
		_weapon_wheel.close()


func set_weapon_wheel_current(weapon_id: String) -> void:
	if _weapon_wheel != null and _weapon_wheel.has_method("set_current"):
		_weapon_wheel.set_current(weapon_id)


func is_weapon_wheel_open() -> bool:
	return _weapon_wheel != null and _weapon_wheel.is_open()


# --- Патроны и перезарядка ---

func _on_ammo_changed(current: int, reserve: int) -> void:
	_ammo_current = current
	_ammo_reserve = reserve
	_refresh_ammo()


func _on_reload_started(_duration: float) -> void:
	_weapon_reloading = true
	_refresh_ammo()


func _on_reload_finished() -> void:
	_weapon_reloading = false
	_refresh_ammo()


func _refresh_ammo() -> void:
	if _ammo_counter == null:
		return
	var reserve_text := "∞" if _ammo_reserve < 0 else str(_ammo_reserve)
	_ammo_counter.set_state(_weapon_name, _ammo_current, reserve_text, _weapon_reloading)


func _refresh_network() -> void:
	if _net_label == null:
		return
	if _online == null or not _online.has_method("is_in_game") or not _online.is_in_game():
		_net_label.text = ""
		return
	var lines: Array[String] = []
	lines.append("СЕТЬ" if _online.is_eos_transport() else "СЕТЬ · ENET")
	var local_id: int = int(_online.get_local_peer_id())
	for entry in _online.get_roster():
		var pid := int(entry.get("peer_id", 0))
		var name_str := str(entry.get("name", "?"))
		if pid == local_id:
			name_str = "> " + name_str
		lines.append("%s  ·  %d" % [name_str, int(_online.get_score(pid))])
	_net_label.text = "\n".join(lines)


func _on_target_hit(points: int) -> void:
	_score += points
	_score_label.text = _format_score()

	# Подсвечиваем счёт тёплым цветом и плавно возвращаем белый.
	_score_label.modulate = Color(1.0, 0.82, 0.4)
	var tween := create_tween()
	tween.tween_property(_score_label, "modulate", Color.WHITE, 0.25)

	if _crosshair.has_method("show_hit_marker"):
		_crosshair.show_hit_marker()


func _on_aim_mode_changed(_mode: int) -> void:
	_refresh_mode_label()


func _refresh_mode_label() -> void:
	if _mode_label == null:
		return
	var player := get_node_or_null(player_path)
	var scope: bool = player != null and player.has_method("is_scope_weapon") and bool(player.is_scope_weapon())
	_mode_label.text = "ПРИЦЕЛ · ОПТИКА" if scope else "ПРИЦЕЛ · КОЛЛИМАТОР"
	_mode_label.modulate = Color.WHITE


func _format_score() -> String:
	return "СЧЁТ  %04d" % _score
