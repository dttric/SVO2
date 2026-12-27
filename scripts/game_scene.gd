extends Node3D

## Связывает настройки из главного меню / меню паузы (autoload Settings)
## с игровой сценой: чувствительность, FOV, PS1-фильтр, параметры линзы,
## автоэкспозиция. Применяется при старте и на каждое изменение настроек.

const WEAPON_DATA := preload("res://scripts/weapon_data.gd")
## Клавиши 1-5 в тире: свободный выбор любого оружия без слотов.
const RANGE_WEAPON_ACTIONS: Array[String] = ["slot_primary", "slot_secondary", "slot_third", "weapon_4", "weapon_5"]
## Через сколько секунд после последней прокрутки мыши панель-колесо скрывается.
const WHEEL_SCROLL_CLOSE_DELAY: float = 0.8

@onready var player: FPSPlayer = $Player
@onready var lens_rect: ColorRect = $Lens/BodycamLens

var _settings: Node
var _online: Node
var _hud: Node
var _range_score: int = 0
var _current_range_index: int = 0
var _wheel_auto_close_left: float = 0.0


func _ready() -> void:
	preload("res://scripts/facility.gd").setup(self, true)
	# Звуковое окружение тира: гулкое помещение, эхо выстрелов.
	var sfx := get_node_or_null("/root/SoundFX")
	if sfx != null and sfx.has_method("set_environment"):
		sfx.set_environment("range")
	# Не ставим всей сцене PROCESS_MODE_ALWAYS: иначе пауза не останавливает
	# игрока, камеру, оружие и мишени. Сигнальные колбэки работают и на паузе,
	# а меню паузы и Online имеют собственный PROCESS_MODE_ALWAYS.
	_settings = get_node_or_null("/root/Settings")
	if _settings != null and _settings.has_signal("changed"):
		_settings.changed.connect(_on_setting_changed)
	_apply_settings()

	# Одиночная игра — исключительно стрельбище: бесконечный запас патронов,
	# без хитбоксов и урона по игроку.
	if player != null:
		if player.has_method("set_combat_enabled"):
			player.set_combat_enabled(false)
		if player.has_method("reset_health"):
			player.reset_health()
		if player.weapon != null:
			player.weapon.set_infinite_reserve(true)
		if player.has_signal("target_hit"):
			player.target_hit.connect(_on_range_target_hit)
	_hud = get_node_or_null("HUD")
	if _hud != null:
		if _hud.has_signal("weapon_wheel_selected"):
			_hud.weapon_wheel_selected.connect(_on_weapon_wheel_selected)
		if _hud.has_signal("weapon_wheel_close_requested"):
			_hud.weapon_wheel_close_requested.connect(_close_weapon_wheel)
	_setup_range_weapons()

	# Сетевая игра (EOS): сообщаем менеджеру о входе в сцену и подписываемся
	# на завершение сессии (хост покинул игру / потеря соединения).
	_online = get_node_or_null("/root/Online")
	if _online != null:
		if _online.has_signal("session_ended"):
			_online.session_ended.connect(_on_session_ended)
		if _online.has_method("on_game_scene_ready"):
			_online.on_game_scene_ready(self)
		if _online.has_method("set_range_score"):
			_online.set_range_score(_range_score)
		if not _online.is_online() and _online.has_method("set_solo_activity"):
			_online.set_solo_activity("Стрельбище")


func _exit_tree() -> void:
	var sound := get_node_or_null("/root/SoundFX")
	if sound:
		sound.set_environment("menu")
	if _online != null:
		if _online.has_method("set_range_score"):
			_online.set_range_score(0)
		if _online.has_method("set_solo_activity"):
			_online.set_solo_activity("")
		if _online.has_method("on_game_scene_exit"):
			_online.on_game_scene_exit(self)


## Выбор оружия в тире — только через панель по B: пока она открыта, B/Esc
## закрывают её, клик, 1–5 или прокрутка колеса мыши выбирают оружие.
## В обычной игре (панель закрыта) 1–5 и колесо мыши ничего не делают.
func _input(event: InputEvent) -> void:
	if player == null or get_tree() == null or get_tree().paused:
		return
	var wheel_open := false
	if _hud != null and _hud.has_method("is_weapon_wheel_open"):
		wheel_open = bool(_hud.is_weapon_wheel_open())
	if event.is_action_pressed("buy_menu"):
		if wheel_open:
			_close_weapon_wheel()
		elif player.input_enabled:
			_open_weapon_wheel()
		get_viewport().set_input_as_handled()
		return
	if not wheel_open:
		return
	if event.is_action_pressed("ui_cancel"):
		_close_weapon_wheel()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cycle_range_weapon(1)
			get_viewport().set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cycle_range_weapon(-1)
			get_viewport().set_input_as_handled()
			return
	var order: Array[String] = WEAPON_DATA.get_order()
	for i in mini(RANGE_WEAPON_ACTIONS.size(), order.size()):
		if event.is_action_pressed(RANGE_WEAPON_ACTIONS[i]):
			_on_weapon_wheel_selected(order[i])
			get_viewport().set_input_as_handled()
			return


func _setup_range_weapons() -> void:
	if player == null or player.weapon == null:
		return
	var order: Array[String] = WEAPON_DATA.get_order()
	if order.is_empty():
		return
	var current_id := str(player.weapon.current_weapon_id)
	var index := order.find(current_id)
	if index < 0:
		index = order.find("rifle")
	if index < 0:
		index = 0
	_select_range_weapon(index, false)


func _process(delta: float) -> void:
	# Панель, открытая по B: после выбора оружия прокруткой мыши она скрывается
	# через короткую паузу после последней прокрутки.
	if _wheel_auto_close_left <= 0.0:
		return
	if _hud == null or not _hud.has_method("is_weapon_wheel_open") or not _hud.is_weapon_wheel_open():
		_wheel_auto_close_left = 0.0
		return
	_wheel_auto_close_left -= delta
	if _wheel_auto_close_left <= 0.0:
		_close_weapon_wheel()


func _open_weapon_wheel() -> void:
	if player == null or _hud == null or not _hud.has_method("open_weapon_wheel"):
		return
	if _hud.has_method("is_weapon_wheel_open") and _hud.is_weapon_wheel_open():
		return
	_wheel_auto_close_left = 0.0
	player.set_input_enabled(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hud.open_weapon_wheel(str(player.weapon.current_weapon_id))


func _close_weapon_wheel() -> void:
	_wheel_auto_close_left = 0.0
	if _hud != null and _hud.has_method("close_weapon_wheel"):
		_hud.close_weapon_wheel()
	if player != null and get_tree() != null and not get_tree().paused:
		player.set_input_enabled(true)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Прокрутка мыши при открытой панели: перебирает оружие по кругу, сразу
## применяет его и обновляет подсветку; панель скрывается через паузу.
func _cycle_range_weapon(step: int) -> void:
	if player == null or player.weapon == null:
		return
	var order: Array[String] = WEAPON_DATA.get_order()
	if order.is_empty():
		return
	var idx := posmod(_current_range_index + step, order.size())
	_select_range_weapon(idx, true)
	if _hud != null and _hud.has_method("set_weapon_wheel_current"):
		_hud.set_weapon_wheel_current(str(player.weapon.current_weapon_id))
	_wheel_auto_close_left = WHEEL_SCROLL_CLOSE_DELAY


func _on_weapon_wheel_selected(weapon_id: String) -> void:
	var order: Array[String] = WEAPON_DATA.get_order()
	var idx := order.find(weapon_id)
	if idx >= 0:
		_select_range_weapon(idx, true)
	_close_weapon_wheel()


func _select_range_weapon(index: int, play_sound: bool = true) -> void:
	if player == null or player.weapon == null:
		return
	var order: Array[String] = WEAPON_DATA.get_order()
	if order.is_empty():
		return
	var idx := posmod(index, order.size())
	var weapon_id: String = order[idx]
	player.weapon.apply_weapon_data(WEAPON_DATA.get_weapon(weapon_id), true)
	_current_range_index = idx
	if _hud != null and _hud.has_method("set_weapon_name"):
		_hud.set_weapon_name(str(player.weapon.current_weapon_name))
	if play_sound:
		var sfx := get_node_or_null("/root/SoundFX")
		if sfx != null and sfx.has_method("play_2d_named"):
			sfx.play_2d_named("weapon_switch", -7.0, randf_range(0.96, 1.04))


func _on_range_target_hit(points: int) -> void:
	_range_score += points
	if _online != null and _online.has_method("set_range_score"):
		_online.set_range_score(_range_score)


func _on_session_ended(_reason: String) -> void:
	if get_tree() == null:
		return
	get_tree().paused = false
	if get_tree().current_scene == self:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _on_setting_changed(_key: String, _value) -> void:
	_apply_settings()


func _apply_settings() -> void:
	# Значения по умолчанию совпадают с настройками шейдера и оружия.
	var sensitivity := 0.0022
	var fov := 105.0
	var ps1_filter := false
	var distortion := 0.28
	var chromatic := 0.0015
	var vignette := 0.7
	var grain := 0.025
	var auto_reload := false

	if _settings != null:
		sensitivity = float(_settings.get_value("mouse_sensitivity"))
		fov = float(_settings.get_value("fov"))
		ps1_filter = bool(_settings.get_value("ps1_filter"))
		distortion = float(_settings.get_value("lens_distortion"))
		chromatic = float(_settings.get_value("chromatic_aberration"))
		vignette = float(_settings.get_value("vignette"))
		grain = float(_settings.get_value("film_grain"))
		auto_reload = bool(_settings.get_value("auto_reload"))

	if player != null:
		if player.weapon != null:
			player.weapon.mouse_sensitivity = sensitivity
			player.weapon.auto_reload_on_empty = auto_reload
		if player.camera != null:
			player.camera.base_fov = fov
			# Автоэкспозиция полностью отключена: только статичная экспозиция.
			var attributes := player.camera.attributes as CameraAttributesPractical
			if attributes != null:
				attributes.auto_exposure_enabled = false
				attributes.exposure_multiplier = 2.4

	var material := lens_rect.material as ShaderMaterial
	if material != null:
		material.set_shader_parameter("ps1_enabled", 1.0 if ps1_filter else 0.0)
		material.set_shader_parameter("distortion", distortion)
		material.set_shader_parameter("chromatic_aberration", chromatic)
		material.set_shader_parameter("vignette_strength", vignette)
		material.set_shader_parameter("grain_amount", grain)
