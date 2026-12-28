class_name WeaponController
extends Node3D

## Оружие от первого лица в стиле Bodycam.
##
## Нода WeaponRig — дочерняя к камере (Bodycam). Скрипт целиком управляет её
## локальным положением и поворотом в пространстве камеры:
##  1) Free-Aim / Deadzone: отдаёт контроллеру параметры мёртвой зоны,
##     чувствительности и скорости доворота камеры; выравнивает оружие по
##     линии взгляда в ADS;
##  2) классический ADS (коллиматор): поза оружия вскидывается к центру кадра,
##     красная точка в центре, маленькая мёртвая зона и пониженная
##     чувствительность; плюс пружинные анимации наклонов Q/E;
##  3) пружинная инерция: sway от мыши, покачивание, отдача и наклоны с overshoot;
##  4) увод от стен: sphere trace от основания оружия к дулу; при упоре ствол
##     оттягивается назад вдоль оси камеры, без доворота и подъёма ствола;
##  5) выстрел строго по физическому вектору ствола (Muzzle Forward -Z),
##     а не из центра экрана.

signal aim_mode_changed(mode: int)
## Текущее количество патронов в магазине и в запасе (для HUD).
signal ammo_changed(current: int, reserve: int)
signal reload_started(duration: float)
signal reload_finished()
signal dry_fired()
## Сменилось текущее оружие (после apply_weapon_data).
signal weapon_changed(weapon_id: String)

## Каталог оружия и GLB-модели оружия/рук.
const WEAPON_DATA := preload("res://scripts/weapon_data.gd")
const WEAPON_MODELS := preload("res://scripts/weapon_models.gd")
const SHELL_CASING := preload("res://scripts/shell_casing.gd")
const DEBUFF_DATA := preload("res://scripts/debuff_data.gd")
## Статические меши WeaponRig из player.tscn (исходная модель винтовки):
## на старте скрываются и заменяются моделями из weapon_models.gd.
## RedDotMesh, RedDot, Muzzle, MuzzleFlash, LaserOrigin, Flashlight,
## LaserBeam и LaserDot остаются общими для всех видов оружия.
const ORIGINAL_VISUAL_NODES: Array[String] = [
	"Receiver", "Handguard", "Barrel", "Stock", "Grip", "Magazine",
	"SightBase", "SightPostLeft", "SightPostRight", "SightTop",
	"Foregrip", "LaserModule", "LightModule",
	"RightHand", "RightForearm", "LeftHand", "LeftForearm",
]

@export_group("Позы (в пространстве камеры)")
@export var hip_position: Vector3 = Vector3(0.20, -0.18, -0.30)
@export var hip_rotation_degrees: Vector3 = Vector3(0.0, 0.0, -6.0)
## Классический прицел: красная точка коллиматора выводится точно в центр кадра.
@export var ads_classic_position: Vector3 = Vector3(0.0, -0.10, -0.235)
@export var ads_classic_rotation_degrees: Vector3 = Vector3.ZERO

@export_group("Free-Aim / Deadzone")
## Пределы мёртвой зоны в градусах: (yaw, pitch).
## Hip-зона (свободный ход оружия до поворота камеры) увеличена в 1.7 раза: 8°×5° → 13.6°×8.5°.
@export var deadzone_hip_degrees: Vector2 = Vector2(13.6, 8.5)
## В ADS зона маленькая: оружие прибито к камере, доводит прицел сама камера.
@export var deadzone_ads_classic_degrees: Vector2 = Vector2(0.8, 0.5)
## Базовая чувствительность мыши, рад/пиксель.
@export var mouse_sensitivity: float = 0.0022
@export var ads_sensitivity_multiplier_classic: float = 0.6
## Скорость, с которой камера догоняет оружие, 1/с.
@export var camera_follow_speed_hip: float = 12.0
@export var camera_follow_speed_ads: float = 24.0
@export var ads_in_speed: float = 25.0
@export var ads_out_speed: float = 20.0
## Насколько в ADS оружие выравнивается по линии камеры (1 — полностью).
@export var ads_classic_align: float = 1.0
## Скорость слежения оружия (и прицела) за мышью внутри Free-Aim, 1/с.
## Меньше — оружие перемещается медленнее/плавнее; камера при этом не двигается.
@export var weapon_aim_follow_speed: float = 14.0
## Чувствительность в оптике: 1.0 — строго 1/зум, 0.0 — как обычный ADS.
@export_range(0.0, 1.0) var scope_sensitivity_scale: float = 1.0

@export_group("Вес оружия")
## Опорный вес (кг): относительно него считаются множители тяжести из data/weapons.json.
@export var weight_reference_kg: float = 3.0
## Влияние веса на скорость вскидывания/опускания ADS (больше — тяжелее поднимается).
@export_range(0.0, 1.0) var weight_ads_speed_exponent: float = 0.35
## Влияние веса на амплитуду sway/покачивания и скорость слежения оружия.
@export_range(0.0, 1.0) var weight_sway_exponent: float = 0.30
## Влияние веса на инерцию торможения/стрейфа/приземления.
@export_range(0.0, 1.0) var weight_lag_exponent: float = 0.45
## Влияние веса на пружину отдачи (тяжелее — мягче и дольше возвращается).
@export_range(0.0, 1.0) var weight_recoil_exponent: float = 0.35
## Замедление ходьбы в ADS: лёгкое оружие — ближе к light, тяжёлое — к heavy.
@export var ads_move_multiplier_light: float = 0.82
@export var ads_move_multiplier_heavy: float = 0.55
## Импульс инерции оружия при торможении/стрейфе/приземлении.
@export var lag_impulse: float = 0.09
@export var lag_spring: float = 145.0
@export var lag_damping: float = 13.5

@export_group("Наклоны (анимация оружия Q/E)")
## Смещение и доворот оружия в пространстве камеры при полном наклоне.
@export var lean_weapon_shift: Vector3 = Vector3(-0.028, -0.018, 0.0)
@export var lean_weapon_rot_degrees: Vector3 = Vector3(2.0, 2.5, -9.0)
@export var lean_spring_stiffness: float = 140.0
@export var lean_spring_damping: float = 15.0
@export_group("Sway / инерция")
## Жёстче и быстрее: наводка должна быть резкой, без заметного отставания оружия.
@export var sway_stiffness: float = 720.0
## Коэффициент демпфирования: 1 — критическое, <1 — лёгкий overshoot.
@export var sway_damping_ratio: float = 0.8
@export var sway_yaw_per_px_s: float = 0.000006
@export var sway_pitch_per_px_s: float = 0.000005
@export var sway_roll_per_px_s: float = 0.000003
@export var sway_max_angle_deg: float = 1.8
@export var sway_pos_x_per_px_s: float = 0.000002
@export var sway_pos_y_per_px_s: float = 0.0000015
@export var sway_max_pos: float = 0.012
@export var ads_sway_multiplier: float = 0.32
@export var breathing_angle_deg: float = 0.15
@export var breathing_pos: float = 0.0012

@export_group("Покачивание при ходьбе")
@export var bob_pos_x: float = 0.010
@export var bob_pos_y: float = 0.014
@export var bob_roll_deg: float = 1.6
@export var bob_yaw_deg: float = 0.9
@export var ads_bob_multiplier: float = 0.25

@export_group("Отдача")
@export var fire_rate: float = 8.0
@export var damage: float = 25.0
@export var max_range: float = 100.0
## Импульс пружине отдачи (рад/с для поворота, м/с для отката).
@export var recoil_pitch_impulse: float = 0.85
@export var recoil_yaw_impulse: float = 0.22
@export var recoil_back_impulse: float = 0.9
@export var recoil_stiffness: float = 205.0
@export var recoil_damping_ratio: float = 0.78
@export var camera_recoil_kick: float = 0.28
@export var camera_recoil_trauma: float = 0.10

@export_group("Коллизии со стенами (Weapon Avoidance)")
@export var wall_enabled: bool = true
## Радиус щупа у ствола, м (толщина ствола + небольшой зазор).
@export var wall_probe_radius: float = 0.04
## Максимальное оттягивание оружия назад (+Z к камере), м. Реальное оттягивание
## дополнительно ограничивается длиной текущего оружия до плоскости камеры.
@export var wall_max_retract: float = 0.85
@export var wall_margin: float = 0.04
@export var wall_retract_speed: float = 34.0
@export var wall_return_speed: float = 16.0

@export_group("Патроны и перезарядка")
## Ёмкость магазина (без патрона в патроннике).
@export var magazine_size: int = 30
## Начальный запас патронов.
@export var reserve_ammo_start: int = 120
## Время перезарядки, сек.
@export var reload_time: float = 2.0
## +1 патрон в патроннике при тактической перезарядке (магазин был непуст).
@export var chamber_round_enabled: bool = true
## Автоматически начинать перезарядку после опустошения магазина.
@export var auto_reload_on_empty: bool = false
## Бесконечный запас патронов (режим тира): reserve_ammo = -1, HUD показывает «∞».
@export var infinite_reserve_ammo: bool = false

@export_group("ЛЦУ и фонарик")
@export var laser_max_range: float = 60.0
@export var laser_beam_width: float = 0.012

# --- Публичное состояние (читают камера, игрок, HUD, тесты) ---
var ads_blend: float = 0.0
## Оставлено для совместимости сетевых флагов; режим прицеливания теперь один.
var aim_mode: int = 0
## Текущая интенсивность оттягивания от стены (0..1) и фактическое оттягивание (м).
var wall_block: float = 0.0
var wall_retract: float = 0.0
var last_shot_origin: Vector3 = Vector3.ZERO
var last_shot_direction: Vector3 = Vector3.ZERO

# --- Патроны и оружие ---
# Счётчики патронов хранятся в обфусцированном виде с контрольными тегами:
# простое сканирование/замена значения магазина через Cheat Engine ломает тег
# и сбрасывает счётчик (для мультиплеера дополнительно есть проверка на хосте).
var _ammo_key: int = 0
var _reserve_key: int = 0
var _ammo_enc: int = 0
var _ammo_tag: int = 0
var _reserve_enc: int = 0
var _reserve_tag: int = 0
const _AMMO_OFFSET: int = 0x1F3A5C7
const _RESERVE_OFFSET: int = 0x2B4D6E9
const _VAL_MASK: int = 0x7fffffff

var current_ammo: int:
	get:
		var cap := maxi(get_magazine_capacity(), 0)
		var v := _decode_int(_ammo_enc, _ammo_key, _AMMO_OFFSET)
		if _ammo_tag != _int_tag(v, _ammo_key) or v < 0 or v > cap:
			_ammo_enc = _encode_int(0, _ammo_key, _AMMO_OFFSET)
			_ammo_tag = _int_tag(0, _ammo_key)
			return 0
		return v
	set(value):
		var cap := maxi(get_magazine_capacity(), 0)
		var v := clampi(value, 0, cap)
		_ammo_enc = _encode_int(v, _ammo_key, _AMMO_OFFSET)
		_ammo_tag = _int_tag(v, _ammo_key)

var reserve_ammo: int:
	get:
		var v := _decode_int(_reserve_enc, _reserve_key, _RESERVE_OFFSET)
		var min_v := -1 if infinite_reserve_ammo else 0
		if _reserve_tag != _int_tag(v, _reserve_key) or v < min_v or v > 10000000:
			v = -1 if infinite_reserve_ammo else 0
			_reserve_enc = _encode_int(v, _reserve_key, _RESERVE_OFFSET)
			_reserve_tag = _int_tag(v, _reserve_key)
			return v
		return -1 if infinite_reserve_ammo else v
	set(value):
		var v := -1 if infinite_reserve_ammo else maxi(value, 0)
		_reserve_enc = _encode_int(v, _reserve_key, _RESERVE_OFFSET)
		_reserve_tag = _int_tag(v, _reserve_key)

var is_reloading: bool = false
var current_weapon_id: String = "rifle"
var current_weapon_name: String = "Винтовка АК"
var head_multiplier: float = 2.5
var current_pellets: int = 1
var current_spread_deg: float = 0.0
var current_automatic: bool = true
var current_hip_spread: float = 0.0
var current_move_spread: float = 0.0
var current_air_spread: float = 0.0
var current_aim_recoil_pitch_deg: float = 0.0
var current_aim_recoil_yaw_deg: float = 0.0
## Вес оружия из data/weapons.json (кг) и множители тяжести относительно него.
var current_weight: float = 3.0
var current_ads_fov: float = 82.0
## Оптика: текущая кратность (>0 — снайперский прицел-труба) и доступные ступени.
var current_scope_zoom: float = 0.0
var scope_zoom_steps: Array = []
var _weight_factor: float = 1.0
var _weapon_models: Dictionary = {}
var _model_root: Node3D

const MUZZLE_FLASH_DURATION: float = 0.025
const SURFACE_FX := preload("res://scripts/surface_fx.gd")

@onready var muzzle: Marker3D = $Muzzle
@onready var muzzle_flash: Node3D = $Muzzle/MuzzleFlash
@onready var laser_origin: Marker3D = $LaserOrigin
@onready var flashlight: SpotLight3D = $Flashlight
@onready var laser_beam: MeshInstance3D = $LaserBeam
@onready var laser_dot: MeshInstance3D = $LaserDot

var _camera: Camera3D
var _player: Node
var _hip_rot: Vector3
var _ads_classic_rot: Vector3
var _lean_anim: float = 0.0
var _lean_vel: float = 0.0
var _smoothed_local_yaw: float = 0.0
var _smoothed_local_pitch: float = 0.0
var _aim_smoothing_ready: bool = false

var _time: float = 0.0
var _mouse_motion_buffer: Vector2 = Vector2.ZERO
var _sway_rot: Vector3 = Vector3.ZERO
var _sway_rot_vel: Vector3 = Vector3.ZERO
var _sway_pos: Vector2 = Vector2.ZERO
var _sway_pos_vel: Vector2 = Vector2.ZERO

var _recoil_pitch: float = 0.0
var _recoil_yaw: float = 0.0
var _recoil_back: float = 0.0
var _recoil_pitch_vel: float = 0.0
var _recoil_yaw_vel: float = 0.0
var _recoil_back_vel: float = 0.0

var _base_position: Vector3 = Vector3.ZERO
var _base_euler: Vector3 = Vector3.ZERO

var _wall_shape: SphereShape3D
var _fire_cooldown: float = 0.0
var _muzzle_flash_time_left: float = 0.0

var _chambered: bool = false
var _shot_age := 10.0
var _ejection_delay := -1.0
var _carry := 0.0
var _previous_velocity := Vector3.ZERO
var _lag := Vector3.ZERO
var _lag_speed := Vector3.ZERO
var _draw_time := 0.0
var _stride_gain := 0.0
var _air_pose := 0.0
var _reload_time_left: float = 0.0
var _reload_total_time: float = 1.0
var _reload_needed: int = 0
var _reload_target_capacity: int = 0
var _reload_chamber_after: bool = false

# --- Звук (autoload SoundFX) ---
var _sound: Node
var _shot_sound: Dictionary = {}
var _sound_queue: Array[Dictionary] = []


func _ready() -> void:
	_camera = get_parent() as Camera3D
	_player = _camera.get_parent() if _camera != null else null

	_hip_rot = _to_radians(hip_rotation_degrees)
	_ads_classic_rot = _to_radians(ads_classic_rotation_degrees)
	_weight_factor = clampf(current_weight / maxf(weight_reference_kg, 0.01), 0.55, 1.6)

	_wall_shape = SphereShape3D.new()
	_wall_shape.radius = wall_probe_radius

	muzzle_flash.visible = false
	laser_beam.visible = false
	laser_dot.visible = false
	flashlight.visible = false

	# Модели всех видов оружия (пистолет, ПП, дробовик, винтовка, снайперка).
	_init_weapon_models()
	_snap_weapon_aim()

	# Патроны и звуковая система (выстрелы, перезарядка, пустой магазин, гильзы, эхо).
	_init_ammo()
	_sound = get_node_or_null("/root/SoundFX")
	if _sound != null:
		_shot_sound = _sound.get_profile(current_weapon_id)
		_sound.prepare_weapon(current_weapon_id)

	position = hip_position
	rotation = _hip_rot
	ammo_changed.emit(current_ammo, reserve_ammo)


func _init() -> void:
	_ammo_key = (randi() & _VAL_MASK) | 1
	_reserve_key = (randi() & _VAL_MASK) | 1
	if _reserve_key == _ammo_key:
		_reserve_key = (_reserve_key + 7919) & _VAL_MASK | 1


func _encode_int(v: int, key: int, offset: int) -> int:
	return ((v ^ key) + offset) & _VAL_MASK


func _decode_int(enc: int, key: int, offset: int) -> int:
	return (((enc - offset) & _VAL_MASK) ^ key) & _VAL_MASK


func _int_tag(v: int, key: int) -> int:
	return ((v * 1103515245 + key * 12345) ^ 0x5A5A5A5A) & _VAL_MASK


func _to_radians(degrees: Vector3) -> Vector3:
	return Vector3(deg_to_rad(degrees.x), deg_to_rad(degrees.y), deg_to_rad(degrees.z))


# ---------------------------------------------------------------------------
# Модели оружия
# ---------------------------------------------------------------------------

func _init_weapon_models() -> void:
	for node_name in ORIGINAL_VISUAL_NODES:
		var original := get_node_or_null(NodePath(node_name)) as Node3D
		if original != null:
			original.visible = false
	$RedDotMesh.hide()
	var online := get_node_or_null("/root/Online")
	var local_id := int(online.get_local_peer_id()) if online else 1
	_model_root = Node3D.new()
	_model_root.name = "WeaponModels"
	add_child(_model_root)
	for weapon_id in WEAPON_DATA.get_order():
		var model: Node3D = WEAPON_MODELS.build(weapon_id, true, local_id)
		_model_root.add_child(model)
		_weapon_models[weapon_id] = model
	_apply_weapon_visuals()


## Точное выставление сглаженного прицела (сразу после старта/смены оружия).
func _snap_weapon_aim() -> void:
	if _player == null:
		_aim_smoothing_ready = false
		return
	_smoothed_local_yaw = wrapf(float(_player.aim_yaw) - float(_player.cam_yaw), -PI, PI)
	_smoothed_local_pitch = float(_player.aim_pitch) - float(_player.cam_pitch)
	_aim_smoothing_ready = true


## Показывает модель текущего оружия и переставляет дуло/ЛЦУ/фонарик под неё.
func _apply_weapon_visuals() -> void:
	for weapon_id in _weapon_models.keys():
		var model: Node3D = _weapon_models[weapon_id]
		if is_instance_valid(model):
			model.visible = weapon_id == current_weapon_id
	var spec: Dictionary = WEAPON_MODELS.get_spec(current_weapon_id)
	if muzzle != null:
		muzzle.position = spec.get("muzzle", Vector3(0.0, 0.015, -0.545))
	if laser_origin != null:
		laser_origin.position = spec.get("laser_origin", Vector3(-0.045, 0.02, -0.36))
	if flashlight != null:
		flashlight.position = spec.get("flashlight", Vector3(0.04, 0.035, -0.37))


# ---------------------------------------------------------------------------
# Публичный интерфейс для игрока, камеры и HUD
# ---------------------------------------------------------------------------

## Вызывается Player при каждом событии движения мыши (нужно для sway).
func add_mouse_motion(relative: Vector2) -> void:
	_mouse_motion_buffer += relative


## Сбрасывает накопленное движение мыши (при открытии меню паузы).
func clear_motion_buffer() -> void:
	_mouse_motion_buffer = Vector2.ZERO


## Текущие пределы мёртвой зоны в радианах: (yaw, pitch).
## В ADS зона плавно сужается с 13.6°×8.5° до 0.8°×0.5°.
func get_deadzone_radians() -> Vector2:
	var dz_hip := Vector2(deg_to_rad(deadzone_hip_degrees.x), deg_to_rad(deadzone_hip_degrees.y))
	var dz_ads := Vector2(deg_to_rad(deadzone_ads_classic_degrees.x), deg_to_rad(deadzone_ads_classic_degrees.y))
	return dz_hip.lerp(dz_ads, ads_blend)


func get_camera_follow_speed() -> float:
	return lerpf(camera_follow_speed_hip, camera_follow_speed_ads, ads_blend)


func get_sensitivity_multiplier() -> float:
	if is_scope_weapon():
		# В оптике чувствительность привязана к FOV: ~1/кратность (3× → ×0.33 и т.д.).
		return lerpf(1.0, lerpf(1.0, 1.0 / maxf(current_scope_zoom, 0.01), scope_sensitivity_scale), ads_blend)
	return lerpf(1.0, ads_sensitivity_multiplier_classic, ads_blend)


## Насколько оружие выравнивается по камере: 0 — полностью следует за aim,
## 1 — смотрит строго туда же, куда камера.
func get_ads_align() -> float:
	return ads_blend * ads_classic_align


## Множитель тяжести оружия относительно опорного веса (weight_reference_kg).
func get_weight_factor() -> float:
	return _weight_factor


## Скорость ходьбы в ADS: тяжёлое оружие замедляет сильнее.
func get_ads_move_multiplier() -> float:
	var w01 := clampf((_weight_factor - 0.55) / 1.0, 0.0, 1.0)
	return lerpf(ads_move_multiplier_light, ads_move_multiplier_heavy, w01)


## Целевой FOV в ADS: свой у каждого оружия; у оптики считается из кратности.
func get_ads_fov() -> float:
	if is_scope_weapon():
		var base := 105.0
		if _camera != null and _camera.get("base_fov") != null:
			base = float(_camera.base_fov)
		return rad_to_deg(2.0 * atan(tan(deg_to_rad(base * 0.5)) / maxf(current_scope_zoom, 0.01)))
	return current_ads_fov


## Есть ли у текущего оружия оптический прицел (труба с кратностью).
func is_scope_weapon() -> bool:
	return current_scope_zoom > 0.001


func get_scope_zoom() -> float:
	return current_scope_zoom


func _weight_ads_scale() -> float:
	return 1.0 / pow(_weight_factor, weight_ads_speed_exponent)


func _weight_sway_scale() -> float:
	return pow(_weight_factor, weight_sway_exponent)


func _weight_lag_scale() -> float:
	return pow(_weight_factor, weight_lag_exponent)


func _weight_recoil_scale() -> float:
	return 1.0 / pow(_weight_factor, weight_recoil_exponent)


## Колесо мыши в оптике: переключает кратность по scope_zoom_steps.
func _unhandled_input(event: InputEvent) -> void:
	if not is_scope_weapon() or scope_zoom_steps.size() < 2:
		return
	if _player == null or not _player.input_enabled or ads_blend < 0.5 or is_reloading:
		return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cycle_scope_zoom(-1)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cycle_scope_zoom(1)
			get_viewport().set_input_as_handled()


func _cycle_scope_zoom(step: int) -> void:
	if scope_zoom_steps.is_empty():
		return
	var index := 0
	for i in scope_zoom_steps.size():
		if absf(float(scope_zoom_steps[i]) - current_scope_zoom) < absf(float(scope_zoom_steps[index]) - current_scope_zoom):
			index = i
	index = wrapi(index + step, 0, scope_zoom_steps.size())
	current_scope_zoom = float(scope_zoom_steps[index])

# ---------------------------------------------------------------------------
# Патроны и перезарядка
# ---------------------------------------------------------------------------

func _init_ammo() -> void:
	reserve_ammo = -1 if infinite_reserve_ammo else maxi(reserve_ammo_start, 0)
	_chambered = chamber_round_enabled
	current_ammo = get_magazine_capacity()
	is_reloading = false
	_reload_time_left = 0.0


## Включает/выключает бесконечный запас (тир) и пересчитывает патроны.
func set_infinite_reserve(enabled: bool) -> void:
	if infinite_reserve_ammo == enabled:
		return
	infinite_reserve_ammo = enabled
	_init_ammo()
	ammo_changed.emit(current_ammo, reserve_ammo)


## Дозаправка до полного (респавн в дезматче / смена оружия).
func refill_ammo() -> void:
	_init_ammo()
	ammo_changed.emit(current_ammo, reserve_ammo)


## Строка запаса для HUD: «∞» при бесконечном запасе.
func get_reserve_display() -> String:
	return "∞" if reserve_ammo < 0 else str(reserve_ammo)


## Состояние патронов текущего оружия (для слотов 1/2 в дезматче).
func get_weapon_state() -> Dictionary:
	return {
		"id": current_weapon_id,
		"ammo": current_ammo,
		"reserve": reserve_ammo,
		"chambered": _chambered,
	}


## Отменяет текущую перезарядку (смена оружия / смерть).
func cancel_reload() -> void:
	_clear_sound_queue()
	if not is_reloading:
		return
	is_reloading = false
	_reload_time_left = 0.0
	_reload_needed = 0
	ammo_changed.emit(current_ammo, reserve_ammo)


## Применяет характеристики оружия из каталога (WeaponData).
## saved_state — сохранённые патроны этого же оружия при переключении слота.
func apply_weapon_data(data: Dictionary, infinite_reserve: bool = false, saved_state: Dictionary = {}) -> void:
	_clear_sound_queue()
	current_weapon_id = str(data.get("id", "pistol"))
	current_weapon_name = str(data.get("name", "Оружие"))
	current_weight = float(data.get("weight", 3.0))
	current_ads_fov = float(data.get("ads_fov", 82.0))
	scope_zoom_steps = []
	var raw_steps = data.get("scope_zoom_steps", [])
	if raw_steps is Array:
		for z in raw_steps:
			scope_zoom_steps.append(float(z))
	current_scope_zoom = float(data.get("scope_zoom", 0.0))
	if current_scope_zoom <= 0.0 and not scope_zoom_steps.is_empty():
		current_scope_zoom = float(scope_zoom_steps[scope_zoom_steps.size() - 1])
	_weight_factor = clampf(current_weight / maxf(weight_reference_kg, 0.01), 0.55, 1.6)
	damage = float(data.get("damage", 25.0))
	head_multiplier = float(data.get("head_multiplier", 2.0))
	current_pellets = WEAPON_DATA.get_pellets(data)
	current_spread_deg = float(data.get("spread_deg", 0.0))
	current_automatic = bool(data.get("automatic", true))
	current_hip_spread = float(data.get("hip_spread_deg", 0.0))
	current_move_spread = float(data.get("move_spread_deg", 0.0))
	current_air_spread = float(data.get("air_spread_deg", 0.0))
	current_aim_recoil_pitch_deg = float(data.get("aim_recoil_pitch_deg", 0.0))
	current_aim_recoil_yaw_deg = float(data.get("aim_recoil_yaw_deg", 0.0))
	fire_rate = float(data.get("fire_rate", 8.0))
	magazine_size = int(data.get("magazine", 30))
	reserve_ammo_start = int(data.get("reserve", 120))
	reload_time = float(data.get("reload_time", 2.0))
	chamber_round_enabled = bool(data.get("chamber", true))
	recoil_pitch_impulse = float(data.get("recoil_pitch", 0.85))
	recoil_yaw_impulse = float(data.get("recoil_yaw", 0.22))
	recoil_back_impulse = float(data.get("recoil_back", 0.9))
	camera_recoil_kick = float(data.get("camera_recoil", 0.28))
	infinite_reserve_ammo = infinite_reserve
	_fire_cooldown = 0.0
	_recoil_pitch = 0.0
	_recoil_yaw = 0.0
	_recoil_back = 0.0
	_recoil_pitch_vel = 0.0
	_recoil_yaw_vel = 0.0
	_recoil_back_vel = 0.0
	_init_ammo()
	if not saved_state.is_empty() and str(saved_state.get("id", "")) == current_weapon_id:
		current_ammo = clampi(int(saved_state.get("ammo", current_ammo)), 0, get_magazine_capacity())
		if infinite_reserve_ammo:
			reserve_ammo = -1
		else:
			reserve_ammo = maxi(int(saved_state.get("reserve", reserve_ammo)), 0)
		_chambered = bool(saved_state.get("chambered", _chambered))
	_apply_weapon_visuals()
	_snap_weapon_aim()
	if _sound != null:
		_shot_sound = _sound.get_profile(current_weapon_id)
		_sound.prepare_weapon(current_weapon_id)
	ammo_changed.emit(current_ammo, reserve_ammo)
	_ejection_delay = -1.0
	_shot_age = 10.0
	_draw_time = 0.0
	weapon_changed.emit(current_weapon_id)
	_notify_online_weapon()


## Применяет авторитетное количество патронов от хоста (клиент).
func set_ammo_from_server(new_ammo: int) -> void:
	current_ammo = clampi(new_ammo, 0, maxi(get_magazine_capacity(), 0))
	ammo_changed.emit(current_ammo, reserve_ammo)


func _notify_online_weapon() -> void:
	var online := get_node_or_null("/root/Online")
	if online != null and online.has_method("notify_local_weapon"):
		online.notify_local_weapon(current_weapon_id)


func _notify_online_reload() -> void:
	var online := get_node_or_null("/root/Online")
	if online != null and online.has_method("notify_local_reload"):
		online.notify_local_reload(current_weapon_id, _reload_total_time)


## Текущая ёмкость: magazine_size (+1, если включён патрон в патроннике и он дослан).
func get_magazine_capacity() -> int:
	return maxi(magazine_size, 0) + (1 if chamber_round_enabled and _chambered else 0)


## Можно ли сейчас начать перезарядку.
func can_reload() -> bool:
	if is_reloading or reserve_ammo == 0:
		return false
	return current_ammo < _potential_reload_capacity()


func _potential_reload_capacity() -> int:
	# При непустом магазине тактическая перезарядка досылает патрон в патронник (+1).
	var tactical := current_ammo > 0
	return maxi(magazine_size, 0) + (1 if chamber_round_enabled and tactical else 0)


## Начать перезарядку (R). Возвращает true, если перезарядка запущена.
## Тактическая (current_ammo > 0): из запаса берётся только недостающее до
## magazine_size + 1. Пустая: до magazine_size.
func start_reload() -> bool:
	if is_reloading or reserve_ammo == 0:
		return false
	var tactical := current_ammo > 0
	var target_capacity := _potential_reload_capacity()
	var needed := target_capacity - current_ammo
	if needed <= 0:
		return false
	if reserve_ammo > 0:
		needed = mini(needed, reserve_ammo)
	_reload_needed = needed
	_reload_target_capacity = target_capacity
	_reload_chamber_after = chamber_round_enabled and tactical
	# Торс и руки увеличивают время перезарядки в сумме до +90% (CombatHealth).
	var reload_mult := 1.0
	if _player != null and _player.has_method("get_reload_time_multiplier"):
		reload_mult = float(_player.get_reload_time_multiplier())
	_reload_total_time = maxf(reload_time * reload_mult, 0.05)
	_reload_time_left = _reload_total_time
	is_reloading = true
	reload_started.emit(_reload_total_time)
	_queue_reload_sequence(tactical, needed, _reload_total_time)
	_notify_online_reload()
	return true


func _finish_reload() -> void:
	is_reloading = false
	_reload_time_left = 0.0
	var loaded := _reload_needed
	if reserve_ammo > 0:
		loaded = mini(_reload_needed, reserve_ammo)
		reserve_ammo -= loaded
	current_ammo = mini(current_ammo + loaded, _reload_target_capacity)
	_chambered = _reload_chamber_after
	_reload_needed = 0
	ammo_changed.emit(current_ammo, reserve_ammo)
	reload_finished.emit()


func reload_progress() -> float:
	return clampf(1.0 - _reload_time_left / _reload_total_time, 0.0, 1.0) if is_reloading else 0.0


func presentation_flags() -> int:
	# Bits 5–7 weapon, 8–15 reload fraction, 16–19 shells, 20 empty.
	var slot := WEAPON_DATA.DEFAULT_ORDER.find(current_weapon_id) + 1
	return (slot << 5) | (roundi(reload_progress() * 255.0) << 8) | (clampi(_reload_needed, 0, 8) << 16) | (int(current_ammo == 0) << 20)


func _update_reload(delta: float) -> void:
	if Input.is_action_just_pressed("reload") and _player != null and _player.input_enabled:
		start_reload()
	if not is_reloading:
		return
	_reload_time_left -= delta
	if _reload_time_left <= 0.0:
		_finish_reload()


func _play_dry_fire() -> void:
	dry_fired.emit()
	if _sound != null:
		_sound.play_dry_fire(_mech_pitch(), current_weapon_id)


# ---------------------------------------------------------------------------
# Звуковая система: очередь событий, выстрел, перезарядка, гильзы, попадания
# ---------------------------------------------------------------------------

## Питч механических звуков оружия (сэмплы уже записаны с нужного ствола).
func _mech_pitch() -> float:
	return 1.0


func _queue_sound(stream_name: String, delay: float, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	_sound_queue.append({
		"name": stream_name,
		"left": maxf(delay, 0.0),
		"vol": volume_db,
		"pitch": pitch,
	})


func _clear_sound_queue() -> void:
	_sound_queue.clear()


func _update_sound_queue(delta: float) -> void:
	if _sound_queue.is_empty():
		return
	var i := 0
	while i < _sound_queue.size():
		var event: Dictionary = _sound_queue[i]
		event["left"] = float(event.get("left", 0.0)) - delta
		if float(event["left"]) <= 0.0:
			_sound_queue.remove_at(i)
			if _sound != null:
				_sound.play_2d_named(str(event.get("name", "")), float(event.get("vol", 0.0)), float(event.get("pitch", 1.0)))
		else:
			i += 1


## План звуков перезарядки: у каждого оружия своя механика и свои реальные
## сэмплы (магазин, затворная рама, затвор-защёлка, помпа, дозарядка дробовика).
## События привязаны к прогрессу перезарядки (с учётом замедления от дебаффов).
func _queue_reload_sequence(tactical: bool, needed: int, total: float) -> void:
	_clear_sound_queue()
	_queue_sound("gear", 0.01, -15.0, 1.05)
	_queue_sound("gear", total * 0.84, -18.0, 0.96)
	var mp := _mech_pitch()
	var duration := maxf(total, 0.05)
	match current_weapon_id:
		"pistol":
			_queue_sound("pistol_mag_release", 0.02 * duration, -4.0, mp)
			_queue_sound("pistol_mag_out", 0.10 * duration, -3.0, mp)
			_queue_sound("pistol_mag_in", 0.36 * duration, -2.0, mp)
			if tactical:
				# Тактическая: передёрнуть затвор (назад) и отпустить.
				_queue_sound("pistol_slide_rack", 0.62 * duration, -2.0, mp)
				_queue_sound("pistol_slide_release", 0.62 * duration + 0.30, -2.0, mp)
			else:
				_queue_sound("pistol_slide_release", 0.76 * duration, -1.5, mp)
		"smg":
			_queue_sound("smg_mag_out", 0.06 * duration, -3.0, mp)
			_queue_sound("smg_mag_in", 0.36 * duration, -2.0, mp)
			_queue_sound("smg_bolt_release", 0.66 * duration, -2.0, mp)
			_queue_sound("smg_mag_in", 0.86 * duration, -8.0, mp + 0.04)
		"shotgun":
			# Трубчатый магазин: патроны досылаются по одному, в конце — помпа.
			var shells := clampi(needed, 1, 8)
			var first_at := 0.08 * duration
			var span := 0.50 * duration
			for i in shells:
				var frac := float(i) / float(maxi(shells - 1, 1)) if shells > 1 else 0.0
				_queue_sound("shell_insert_shotgun", first_at + span * frac, -2.5, mp + randf_range(-0.03, 0.03))
			_queue_sound("pump_shotgun", 0.69 * duration, -3.0, mp)
		"sniper":
			_queue_sound("sniper_mag_out", 0.03 * duration, -3.0, mp)
			_queue_sound("sniper_mag_in", 0.16 * duration, -2.0, mp)
			_queue_sound("sniper_bolt_cycle", 0.36 * duration, -2.0, mp)
		_:
			# Винтовка АК: снятие магазина, установка и передёргивание затворной рамы.
			_queue_sound("rifle_mag_out", 0.05 * duration, -3.0, mp)
			_queue_sound("rifle_mag_in", 0.35 * duration, -2.0, mp)
			_queue_sound("rifle_bolt_rack", 0.58 * duration, -2.0, mp)


## Звуки после выстрела: помпа дробовика, цикл затвора снайперки, лязг затвора
## ПП, защёлка последнего патрона у оружия с задержкой затвора.
func _queue_shot_mechanics() -> void:
	if bool(_shot_sound.get("pump", false)):
		_queue_sound("pump_shotgun", 0.20, -7.0, _mech_pitch())
	elif bool(_shot_sound.get("bolt", false)):
		_queue_sound("sniper_bolt_cycle", 0.14, -5.0, _mech_pitch())
	else:
		var mech_name := str(_shot_sound.get("mech_sound", ""))
		if mech_name != "":
			_queue_sound(mech_name, float(_shot_sound.get("mech_delay", 0.04)), float(_shot_sound.get("mech_db", -8.0)), _mech_pitch())
		if current_ammo == 0 and bool(_shot_sound.get("last_round", false)):
			_queue_sound("last_round_" + current_weapon_id, 0.04, -4.5, _mech_pitch())


func _play_gunshot_sound() -> void:
	if _sound != null:
		_sound.play_gunshot(current_weapon_id)


## Выбрасывает из окна выброса гильзу (визуал + физика + звон при падении).
func _eject_casing() -> void:
	if _camera == null:
		return
	var tree := get_tree()
	if tree == null:
		return
	var scene: Node = tree.current_scene
	if scene == null and _player != null:
		scene = _player.get_parent()
	if scene == null:
		return
	var shell_type := str(_shot_sound.get("shell", current_weapon_id))
	var pos := to_global(Vector3(0.044, 0.014, -0.034))
	# Скорость: вправо, вверх и немного назад (к стрелку), плюс инерция игрока.
	var local_velocity := Vector3(randf_range(1.5, 2.3), randf_range(0.9, 1.5), randf_range(0.05, 0.45))
	var velocity := global_basis * local_velocity + Vector3(0.0, 0.35, 0.0)
	if _player is CharacterBody3D:
		velocity += (_player as CharacterBody3D).velocity * 0.9
	var spin := Vector3(randf_range(-14.0, 14.0), randf_range(-10.0, 10.0), randf_range(-14.0, 14.0))
	var casing: RigidBody3D = SHELL_CASING.new()
	var exclude_body: PhysicsBody3D = _player as PhysicsBody3D if _player is PhysicsBody3D else null
	casing.configure(shell_type, exclude_body)
	scene.add_child(casing)
	casing.launch(pos, velocity, spin)


## Экранная точка, куда смотрит физический ствол (для прицела HUD).
func get_aim_screen_position() -> Vector2:
	if _camera == null or muzzle == null:
		return Vector2.ZERO
	var origin := muzzle.global_position
	var direction := -muzzle.global_transform.basis.z.normalized()
	var aim_point := origin + direction * 30.0
	var viewport_size := _camera.get_viewport().get_visible_rect().size
	if _camera.is_position_behind(aim_point):
		return viewport_size * 0.5
	var screen_pos := _camera.unproject_position(aim_point)
	return Vector2(
		clampf(screen_pos.x, 20.0, viewport_size.x - 20.0),
		clampf(screen_pos.y, 20.0, viewport_size.y - 20.0)
	)


# ---------------------------------------------------------------------------
# Основной цикл
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _player == null or delta <= 0.0:
		return

	_update_ads(delta)
	_update_lean_anim(delta)
	_update_sway(delta)
	_update_recoil(delta)
	_update_pose_and_transform(delta)
	_update_wall_avoidance(delta)
	_update_flash(delta)
	_update_reload(delta)
	_update_sound_queue(delta)
	_update_fire(delta)
	_update_laser_and_light()
	_update_scope_visibility()


func _update_scope_visibility() -> void:
	if _model_root == null:
		return
	# В оптике модель прячется, чтобы труба и руки не перекрывали обзор.
	var scoped := is_scope_weapon() and ads_blend > 0.55
	_model_root.visible = not scoped
	if scoped and muzzle_flash != null:
		muzzle_flash.visible = false


func _update_ads(delta: float) -> void:
	var want_ads: bool = _player.input_enabled and not is_reloading and Input.is_action_pressed("aim")
	var target := 1.0 if want_ads else 0.0
	var speed := (ads_in_speed if target > ads_blend else ads_out_speed) * _weight_ads_scale()
	ads_blend += (target - ads_blend) * (1.0 - exp(-speed * delta))
	if absf(target - ads_blend) < 0.001:
		ads_blend = target
	ads_blend = clampf(ads_blend, 0.0, 1.0)


## Пружинная анимация наклона оружия (Q/E): лёгкое запаздывание и перелёт.
func _update_lean_anim(delta: float) -> void:
	var target := 0.0
	if _player != null:
		var lean_value = _player.get("lean_blend")
		if lean_value != null:
			target = float(lean_value)
	_lean_vel += (target - _lean_anim) * lean_spring_stiffness * delta
	_lean_vel *= exp(-lean_spring_damping * delta)
	_lean_anim = clampf(_lean_anim + _lean_vel * delta, -1.2, 1.2)

## Пружинный sway: цель зависит от скорости мыши в пикселях/с.
## При остановке мыши цель становится нулевой, а недодемпфированная пружина
## проскакивает ноль и возвращается — оружие «догоняет» и слегка перелетает.
func _update_sway(delta: float) -> void:
	var mouse_velocity := _mouse_motion_buffer / delta
	_mouse_motion_buffer = Vector2.ZERO

	var sway_scale := _weight_sway_scale()
	var ads_damp := lerpf(1.0, ads_sway_multiplier, ads_blend) * sway_scale
	var max_angle := deg_to_rad(sway_max_angle_deg)

	var target_rot := Vector3(
		clampf(mouse_velocity.y * sway_pitch_per_px_s, -max_angle, max_angle),
		clampf(mouse_velocity.x * sway_yaw_per_px_s, -max_angle, max_angle),
		clampf(mouse_velocity.x * sway_roll_per_px_s, -max_angle * 0.8, max_angle * 0.8)
	) * ads_damp

	var target_pos := Vector2(
		clampf(-mouse_velocity.x * sway_pos_x_per_px_s, -sway_max_pos, sway_max_pos),
		clampf(-mouse_velocity.y * sway_pos_y_per_px_s, -sway_max_pos, sway_max_pos)
	) * ads_damp

	# Тяжёлое оружие раскачивается мягче и дольше успокаивается.
	var stiffness := sway_stiffness / maxf(sway_scale, 0.01)
	var damping := 2.0 * sway_damping_ratio * sqrt(stiffness)
	var decay := exp(-damping * delta)

	_sway_rot_vel += (target_rot - _sway_rot) * stiffness * delta
	_sway_rot_vel *= decay
	_sway_rot += _sway_rot_vel * delta

	_sway_pos_vel += (target_pos - _sway_pos) * stiffness * delta
	_sway_pos_vel *= decay
	_sway_pos += _sway_pos_vel * delta

	# Ограничитель на случай экстремальных значений delta.
	_sway_rot = _sway_rot.limit_length(deg_to_rad(sway_max_angle_deg) * 2.5)
	_sway_pos = _sway_pos.limit_length(sway_max_pos * 2.5)


## Пружины отдачи: ствол подбрасывает вверх/в сторону и тянет назад (откат).
func _update_recoil(delta: float) -> void:
	var stiffness := recoil_stiffness * _weight_recoil_scale()
	var damping := 2.0 * recoil_damping_ratio * sqrt(stiffness)
	var decay := exp(-damping * delta)

	_recoil_pitch_vel += (0.0 - _recoil_pitch) * stiffness * delta
	_recoil_pitch_vel *= decay
	_recoil_pitch += _recoil_pitch_vel * delta

	_recoil_yaw_vel += (0.0 - _recoil_yaw) * stiffness * delta
	_recoil_yaw_vel *= decay
	_recoil_yaw += _recoil_yaw_vel * delta

	_recoil_back_vel += (0.0 - _recoil_back) * stiffness * delta
	_recoil_back_vel *= decay
	_recoil_back += _recoil_back_vel * delta


## Собирает позу оружия в пространстве камеры:
## hip/ADS поза + свободный прицел (aim - camera) + sway + bob + дыхание + отдача.
func _update_pose_and_transform(delta: float) -> void:
	_time += delta

	var aim_yaw: float = _player.aim_yaw
	var aim_pitch: float = _player.aim_pitch
	var cam_yaw: float = _player.cam_yaw
	var cam_pitch: float = _player.cam_pitch

	# Свободный прицел: насколько ствол ушёл от оптической оси камеры (внутри deadzone).
	# Оружие и прицел догоняют цель чуть медленнее мыши (сглаживание), камера стоит.
	var target_local_yaw := wrapf(aim_yaw - cam_yaw, -PI, PI)
	var target_local_pitch := aim_pitch - cam_pitch
	if not _aim_smoothing_ready:
		_smoothed_local_yaw = target_local_yaw
		_smoothed_local_pitch = target_local_pitch
		_aim_smoothing_ready = true
	else:
		var follow := 1.0 - exp(-maxf(weapon_aim_follow_speed / maxf(_weight_sway_scale(), 0.01), 0.0) * delta)
		_smoothed_local_yaw = lerp_angle(_smoothed_local_yaw, target_local_yaw, follow)
		_smoothed_local_pitch = lerpf(_smoothed_local_pitch, target_local_pitch, follow)
	var local_aim_yaw := _smoothed_local_yaw
	var local_aim_pitch := _smoothed_local_pitch

	# Поза: hip -> классический ADS (коллиматор).
	var pose_pos := hip_position.lerp(ads_classic_position, ads_blend)
	var pose_rot := _hip_rot.lerp(_ads_classic_rot, ads_blend)

	# В ADS оружие выравнивается по линии взгляда камеры: красная точка всегда в центре.
	# Вместе со свободным прицелом гасим и анимацию наклона Q/E — иначе в оптике
	# доворот оружия на пару градусов уводит перекрестие на десятки пикселей.
	var aim_influence := 1.0 - get_ads_align()
	var aim_rot := Vector3(local_aim_pitch, local_aim_yaw, 0.0) * aim_influence

	# Дыхание: едва заметное покачивание в покое, в ADS приглушено.
	var breath_gain := 1.0 - ads_blend * 0.5
	var breath_angle := deg_to_rad(breathing_angle_deg) * breath_gain
	var breath_rot := Vector3(
		sin(_time * 1.3) * 0.6,
		sin(_time * 0.9 + 1.3) * 1.0,
		sin(_time * 1.1 + 0.4) * 0.5
	) * breath_angle
	var breath_pos := Vector3(sin(_time * 1.3 + 0.5), sin(_time * 0.9), 0.0) * breathing_pos * breath_gain

	# Покачивание при ходьбе — в фазе с шагами камеры, но со своим масштабом.
	var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
	var grounded: bool = _player.is_on_floor()
	var gain := clampf(speed / maxf(_player.walk_speed, 0.01), 0.0, 1.7) if grounded else 0.0
	gain *= 1.45 if _player.is_sprinting else 1.0
	_stride_gain = lerpf(_stride_gain, gain, 1.0 - exp(-13.0 * delta))
	gain = _stride_gain * lerpf(1.0, ads_bob_multiplier, ads_blend) * _weight_sway_scale()
	var phase: float = _player.step_phase + PI * 0.5
	var bob_pos := Vector3(sin(phase) * bob_pos_x, -absf(sin(phase)) * bob_pos_y, 0.0) * gain
	var bob_rot := Vector3(
		deg_to_rad(0.3) * sin(phase * 2.0),
		deg_to_rad(bob_yaw_deg) * sin(phase),
		deg_to_rad(bob_roll_deg) * sin(phase)
	) * gain

	# A damped spring reacts to braking, strafing and landing impulses.
	var velocity: Vector3 = _player.get_real_velocity()
	var impulse := _camera.global_basis.inverse() * (velocity - _previous_velocity)
	_previous_velocity = velocity
	_lag_speed -= impulse.limit_length(9.0) * lag_impulse * _weight_lag_scale()
	_lag_speed = (_lag_speed - _lag * lag_spring * delta) * exp(-lag_damping * delta)
	_lag = (_lag + _lag_speed * delta).limit_length(0.054)
	var sprinting: bool = _player.is_sprinting and not is_reloading and not Input.is_action_pressed("shoot")
	var carry_value := minf(speed / 6.0, 1.0) if sprinting else 0.0
	_carry = lerpf(_carry, carry_value, 1.0 - exp(-10.0 * delta))
	# Инерция торможения и занос на спринте в ADS приглушаются.
	var motion := 1.0 - ads_blend
	bob_pos += (_lag + Vector3(-0.049, -0.035, 0.022) * _carry) * motion
	bob_rot += Vector3(_lag.y, _lag.x, -_lag.x) * motion
	bob_rot.z -= 0.35 * _carry * motion
	_shot_age += delta
	if _ejection_delay >= 0.0:
		_ejection_delay -= delta
		if _ejection_delay <= 0.0:
			_ejection_delay = -1.0
			_eject_casing()
	_draw_time += delta
	var t := reload_progress()
	var model := _weapon_models.get(current_weapon_id) as Node3D
	if model:
		WEAPON_MODELS.pose(model, t, _reload_needed, _shot_age, current_ammo == 0)
		# Draw and airborne offsets only move the mesh, never the firing ray.
		var draw := 1.0 - smoothstep(0.0, 0.26, _draw_time)
		_air_pose = lerpf(_air_pose, 0.0 if grounded else clampf(_player.velocity.y / 6.0, -1.0, 1.0), 1.0 - exp(-10.0 * delta))
		var air_offset := _air_pose * (1.0 - ads_blend)
		model.position = Vector3(0, -0.18 * draw - 0.021 * air_offset, 0.055 * draw)
		model.rotation = Vector3(-0.49 * draw, 0.0, -0.21 * draw + 0.046 * air_offset)
	var reload_anim := smoothstep(0.0, 0.17, t) * (1.0 - smoothstep(0.78, 1.0, t))
	var reload_pos := Vector3(-0.09, 0.093, -0.115) * reload_anim
	var reload_rot := Vector3(0.22, 0.33, -0.74 if current_weapon_id == "shotgun" else 0.62) * reload_anim

	# Травма головы: дрожание прицела/оружия (растёт с травмой, действует и в ADS).
	var head_trauma := _get_head_trauma_fraction()
	var head_tremor := Vector3.ZERO
	if head_trauma > 0.0:
		var amp := deg_to_rad(DEBUFF_DATA.head_aim_tremor_deg()) * head_trauma
		head_tremor = Vector3(
			sin(_time * 7.3) * 0.6 + sin(_time * 13.1 + 0.7) * 0.4,
			sin(_time * 5.9 + 1.1) * 0.65 + sin(_time * 11.7 + 2.3) * 0.35,
			sin(_time * 6.7 + 0.3) * 0.5
		) * amp

	# Итоговая поза в пространстве камеры (порядок Эйлера YXZ: ry * rx * rz).
	# Наклон Q/E в hip анимирует оружие, а в ADS камера сама кренится и смещается,
	# поэтому доворот/сдвиг оружия от наклона плавно сходят на нет.
	var lean_pos := lean_weapon_shift * _lean_anim * aim_influence
	var lean_rot := _to_radians(lean_weapon_rot_degrees) * _lean_anim * aim_influence
	_base_position = pose_pos + Vector3(_sway_pos.x, _sway_pos.y, 0.0) + bob_pos + breath_pos + lean_pos + Vector3(0.0, 0.0, _recoil_back) + reload_pos
	_base_euler = pose_rot + aim_rot + _sway_rot + bob_rot + breath_rot + head_tremor + lean_rot + Vector3(_recoil_pitch, _recoil_yaw, 0.0) + reload_rot

	position = _base_position
	rotation = _base_euler


## Максимально полезное оттягивание для текущего оружия в его базовой позе:
## не дальше плоскости камеры (дальше оружие просто уходит за камеру).
func _get_wall_max_retract() -> float:
	if _camera == null or muzzle == null:
		return maxf(wall_max_retract, 0.0)
	var muzzle_forward := -_camera.to_local(muzzle.global_position).z
	return clampf(minf(wall_max_retract, muzzle_forward), 0.0, 2.0)


## Увод оружия от стен: sphere trace от основания оружия к дулу в базовой позе.
## Если ствол упирается в геометрию — оружие только оттягивается назад вдоль
## оптической оси камеры (+Z). Поворот не меняется, поэтому прицел, красная
## точка в ADS и направление выстрела (Muzzle -Z) остаются прежними.
## Базовая поза (после _update_pose_and_transform) уже учитывает присед, наклон
## и покачивание камеры, поэтому за низким укрытием в приседе щуп не режет
## край укрытия «грудью стоящего игрока».
func _update_wall_avoidance(delta: float) -> void:
	var max_retract := _get_wall_max_retract()
	var desired_retract := 0.0
	if wall_enabled and _wall_shape != null and max_retract > 0.0:
		var probe_origin: Vector3 = global_position
		var muzzle_world: Vector3 = muzzle.global_position
		var motion := muzzle_world - probe_origin
		var motion_length := motion.length()
		if motion_length > 0.01:
			var space := get_world_3d().direct_space_state
			var params := PhysicsShapeQueryParameters3D.new()
			params.shape = _wall_shape
			params.transform = Transform3D(Basis.IDENTITY, probe_origin)
			params.motion = motion
			params.collide_with_bodies = true
			params.collide_with_areas = false
			params.exclude = [_player.get_rid()]
			var fractions := space.cast_motion(params)
			if fractions.size() >= 2:
				var safe_fraction := fractions[0]
				if safe_fraction < 1.0:
					var overhang := motion_length * (1.0 - safe_fraction)
					desired_retract = clampf(overhang + wall_margin, 0.0, max_retract)

	# Быстро оттягиваем при приближении к стене, плавно возвращаем при отходе.
	var speed := wall_retract_speed if desired_retract > wall_retract else wall_return_speed
	wall_retract = lerpf(wall_retract, desired_retract, 1.0 - exp(-speed * delta))
	if wall_retract < 0.0005 and desired_retract == 0.0:
		wall_retract = 0.0
	wall_block = clampf(wall_retract / maxf(max_retract, 0.01), 0.0, 1.0)

	position = _base_position + Vector3(0.0, 0.0, wall_retract)
	rotation = _base_euler


func _update_flash(delta: float) -> void:
	if _muzzle_flash_time_left > 0.0:
		_muzzle_flash_time_left -= delta
		if _muzzle_flash_time_left <= 0.0:
			muzzle_flash.visible = false


func _update_fire(delta: float) -> void:
	_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)
	if is_reloading or _player == null or not _player.input_enabled or _fire_cooldown > 0.0:
		return
	# Полуавтомат (пистолет): один выстрел на нажатие; автоматическое оружие
	# стреляет, пока зажата ЛКМ.
	var shoot_now := Input.is_action_pressed("shoot") if current_automatic else Input.is_action_just_pressed("shoot")
	if not shoot_now:
		return
	var fired := fire()
	if fired:
		_fire_cooldown = 1.0 / maxf(fire_rate, 0.01)
		if current_ammo == 0 and auto_reload_on_empty:
			start_reload()
	else:
		# Пустой магазин: щелчок не чаще ~4 раз/с.
		_fire_cooldown = 0.25


## Один выстрел. Луч идёт из дула строго по его физическому Forward (-Z).
## Возвращает true, если выстрел состоялся (был патрон и не шла перезарядка).
func fire() -> bool:
	if is_reloading:
		return false
	if current_ammo <= 0:
		_play_dry_fire()
		return false
	_shot_age = 0.0
	current_ammo -= 1
	if current_ammo <= 0:
		_chambered = false
	ammo_changed.emit(current_ammo, reserve_ammo)

	_show_muzzle_flash()
	_play_gunshot_sound()
	if current_weapon_id in ["shotgun", "sniper"]:
		_ejection_delay = 0.32 if current_weapon_id == "shotgun" else 0.28
	else:
		_eject_casing()
	_queue_shot_mechanics()

	# Импульс отдаче оружию и камере.
	_recoil_pitch_vel += recoil_pitch_impulse
	_recoil_yaw_vel += randf_range(-recoil_yaw_impulse, recoil_yaw_impulse)
	_recoil_back_vel += recoil_back_impulse
	if _camera != null and _camera.has_method("add_recoil"):
		_camera.add_recoil(camera_recoil_kick, randf_range(-0.35, 0.35) * camera_recoil_kick)
		_camera.add_trauma(camera_recoil_trauma)
	# Реальная отдача: подбрасывает сам прицел (aim_pitch/aim_yaw), а не только
	# визуальную пружину оружия — нужно компенсировать мышью.
	_apply_aim_recoil()

	var origin: Vector3 = muzzle.global_position
	var direction: Vector3 = -muzzle.global_transform.basis.z.normalized()
	last_shot_origin = origin
	last_shot_direction = direction

	# Дробь/очередь: одно направление для пуль, конус направлений для дробовика.
	# Seed отправляется хосту, чтобы разброс дроби/от бедра совпал на клиенте и сервере.
	var shot_seed := randi()
	var spread_bonus := _get_current_spread_bonus()
	var pellet_dirs: Array[Vector3] = WEAPON_DATA.get_pellet_directions(direction, current_weapon_id, shot_seed, spread_bonus)

	var exclude_rids: Array[RID] = [_player.get_rid()]
	if _player.has_method("get_hitbox_rids"):
		exclude_rids.append_array(_player.get_hitbox_rids())

	# В сетевой игре урон применяет только хост (после валидации лучей);
	# клиент отправляет запрос хосту и получает очки/урон через RPC.
	var online = get_node_or_null("/root/Online")
	var networked: bool = online != null and online.has_method("is_in_game") and online.is_in_game()
	var first_tracer_end := origin + direction * max_range

	for i in pellet_dirs.size():
		var pellet_dir: Vector3 = pellet_dirs[i]
		var ray_end := origin + pellet_dir * max_range
		var query := PhysicsRayQueryParameters3D.create(origin, ray_end)
		query.exclude = exclude_rids
		query.collide_with_areas = true
		var hit := get_world_3d().direct_space_state.intersect_ray(query)

		var tracer_end := ray_end
		if not hit.is_empty():
			tracer_end = hit["position"]
		if i == 0:
			first_tracer_end = tracer_end

		if not networked and not hit.is_empty():
			var collider := hit["collider"] as Object
			if collider != null and collider.has_method("take_damage"):
				var damaged: bool = bool(collider.call("take_damage", damage, hit["position"], hit["normal"]))
				if damaged and collider.has_method("get_score_value"):
					_player.report_target_hit(int(collider.call("get_score_value")))

		if not hit.is_empty():
			SURFACE_FX.strike(hit, _sound, i == 0)

	if networked:
		online.submit_shot(origin, direction, first_tracer_end, current_weapon_id, shot_seed, spread_bonus)
	return true


## Отдача прицела: подброс aim_pitch вверх и случайное отклонение aim_yaw.
func _apply_aim_recoil() -> void:
	if _player == null:
		return
	var pitch_delta := deg_to_rad(current_aim_recoil_pitch_deg * randf_range(0.85, 1.15))
	var yaw_delta := deg_to_rad(randf_range(-current_aim_recoil_yaw_deg, current_aim_recoil_yaw_deg))
	var min_pitch := deg_to_rad(float(_player.min_pitch_degrees))
	var max_pitch := deg_to_rad(float(_player.max_pitch_degrees))
	_player.aim_pitch = clampf(float(_player.aim_pitch) + pitch_delta, min_pitch, max_pitch)
	_player.aim_yaw = wrapf(float(_player.aim_yaw) + yaw_delta, -PI, PI)


## Дополнительный разброс от бедра (градусы): чем меньше ADS и чем быстрее
## движение/в воздухе, тем сложнее попасть. В полном ADS бонус = 0.
func _get_current_spread_bonus() -> float:
	var hip_factor := clampf(1.0 - ads_blend, 0.0, 1.0)
	var bonus := 0.0
	if hip_factor > 0.001:
		bonus = current_hip_spread
		if _player != null:
			var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
			var walk := maxf(float(_player.walk_speed), 0.01)
			bonus += current_move_spread * clampf(speed / walk, 0.0, 1.6)
			if not _player.is_on_floor():
				bonus += current_air_spread
		bonus *= hip_factor
	# Травма головы добавляет разброс даже в полном ADS.
	bonus += DEBUFF_DATA.head_spread_deg() * _get_head_trauma_fraction()
	return maxf(bonus, 0.0)


func _get_head_trauma_fraction() -> float:
	if _player != null and _player.has_method("get_head_trauma_fraction"):
		return clampf(float(_player.get_head_trauma_fraction()), 0.0, 1.0)
	return 0.0


func _show_muzzle_flash() -> void:
	muzzle_flash.visible = true
	muzzle_flash.rotation.z = randf() * TAU
	var flash_size := 0.18 if current_weapon_id == "smg" else randf_range(0.54, 0.89)
	muzzle_flash.scale = Vector3(0.60, 0.60, 1.48) * flash_size
	muzzle_flash.get_node("FlashLight").light_energy = flash_size * 3.2
	_muzzle_flash_time_left = MUZZLE_FLASH_DURATION
	SURFACE_FX.puff(get_tree().current_scene, muzzle.global_position, -muzzle.global_basis.z, "gas")


## В классическом ADS работает только коллиматор: ЛЦУ и фонарик не включаются.
func _update_laser_and_light() -> void:
	if flashlight != null:
		flashlight.visible = false
	if laser_beam != null:
		laser_beam.visible = false
	if laser_dot != null:
		laser_dot.visible = false
