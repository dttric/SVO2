extends Node3D

## Связывает настройки из главного меню / меню паузы (autoload Settings)
## с игровой сценой: чувствительность, FOV, PS1-фильтр, параметры линзы,
## автоэкспозиция. Применяется при старте и на каждое изменение настроек.

const WEAPON_DATA := preload("res://scripts/weapon_data.gd")
## Клавиши 1-5 в тире: свободный выбор любого оружия без слотов.
const RANGE_WEAPON_ACTIONS: Array[String] = ["slot_primary", "slot_secondary", "slot_third", "weapon_4", "weapon_5"]

@onready var player: FPSPlayer = $Player
@onready var lens_rect: ColorRect = $Lens/BodycamLens

var _settings: Node
var _online: Node
var _hud: Node
var _range_score: int = 0


func _ready() -> void:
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
	if _online != null:
		if _online.has_method("set_range_score"):
			_online.set_range_score(0)
		if _online.has_method("set_solo_activity"):
			_online.set_solo_activity("")
		if _online.has_method("on_game_scene_exit"):
			_online.on_game_scene_exit(self)


## Свободный выбор оружия в тире по клавишам 1-5 (без слотов и денег).
func _unhandled_input(event: InputEvent) -> void:
	if player == null or not player.input_enabled:
		return
	if get_tree() != null and get_tree().paused:
		return
	for i in RANGE_WEAPON_ACTIONS.size():
		if event.is_action_pressed(RANGE_WEAPON_ACTIONS[i]):
			_select_range_weapon(i)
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
	_select_range_weapon(index)


func _select_range_weapon(index: int) -> void:
	if player == null or player.weapon == null:
		return
	var order: Array[String] = WEAPON_DATA.get_order()
	if order.is_empty():
		return
	var idx := posmod(index, order.size())
	var weapon_id: String = order[idx]
	player.weapon.apply_weapon_data(WEAPON_DATA.get_weapon(weapon_id), true)
	if _hud != null and _hud.has_method("set_weapon_name"):
		_hud.set_weapon_name(str(player.weapon.current_weapon_name))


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
	var ps1_filter := true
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
