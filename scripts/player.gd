class_name FPSPlayer
extends CharacterBody3D

## Контроллер игрока для шутера от первого лица в стиле Bodycam.
##
## Модуль 1 «Контроллер и камера»:
##  - движение WASD, бег, прыжок, гравитация;
##  - свободное прицеливание (Free-Aim / Deadzone): мышь двигает направление
##    оружия (aim_yaw/aim_pitch), а камера (cam_yaw/cam_pitch) стоит на месте,
##    пока оружие внутри мёртвой зоны, и плавно догоняет его только у границы;
##  - походка: фаза шагов для боббинга/тряски камеры и приземление.
##
## Камера — BodycamCamera (грудь/правое плечо), оружие — WeaponController
## (дочерний узел камеры, см. scripts/weapon_controller.gd).

## Сигнал для HUD: игрок попал по мишени, начислено points очков.
signal target_hit(points: int)
## Сигнал для HUD: сменился режим прицеливания (0 — коллиматор, 1 — наклон).
signal aim_mode_changed(mode: int)

@export_group("Движение")
@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.0
@export var jump_velocity: float = 5.0
@export var ground_acceleration: float = 50.0
@export var ground_friction: float = 40.0
@export var air_acceleration: float = 12.0
@export var gravity_scale: float = 1.0

@export_group("Камера / Free-Aim")
@export_range(-89.0, 0.0) var min_pitch_degrees: float = -85.0
@export_range(0.0, 89.0) var max_pitch_degrees: float = 85.0

@onready var camera: BodycamCamera = $Bodycam
@onready var weapon: WeaponController = $Bodycam/WeaponRig

# --- Публичное состояние прицеливания (радианы) ---
## Куда целится оружие (обновляется мышью напрямую).
var aim_yaw: float = 0.0
var aim_pitch: float = 0.0
## Куда смотрит камера (догоняет aim только у границы мёртвой зоны).
var cam_yaw: float = 0.0
var cam_pitch: float = 0.0

# --- Состояние для камеры и оружия ---
var input_enabled: bool = true
var is_sprinting: bool = false
var strafe_input: float = 0.0
var step_phase: float = 0.0

var _gravity: float = 9.8
var _mouse_motion: Vector2 = Vector2.ZERO
var _was_on_floor: bool = true
var _fall_speed: float = 0.0


func _ready() -> void:
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	weapon.aim_mode_changed.connect(_on_weapon_aim_mode_changed)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	# Esc и захват курсора в игре принадлежат меню паузы (PauseMenu).
	if event is InputEventMouseMotion and input_enabled:
		var motion := event as InputEventMouseMotion
		_mouse_motion += motion.relative
		weapon.add_mouse_motion(motion.relative)


## Включает/выключает управление игроком (меню паузы / возврат в игру).
func set_input_enabled(enabled: bool) -> void:
	input_enabled = enabled
	if not enabled:
		_mouse_motion = Vector2.ZERO
		if weapon != null:
			weapon.clear_motion_buffer()


func _physics_process(delta: float) -> void:
	# 1. Ввод мыши двигает прицел оружия; камера подтягивается через deadzone.
	if input_enabled and _mouse_motion != Vector2.ZERO:
		_apply_look_input(_mouse_motion)
		_mouse_motion = Vector2.ZERO
	_update_free_aim_camera(delta)

	# 2. Движение тела.
	_handle_jump()
	_apply_gravity(delta)
	_handle_movement(delta)

	_was_on_floor = is_on_floor()
	_fall_speed = -velocity.y
	move_and_slide()

	# 3. Корпус поворачивается за камерой; фаза шагов и приземление — для тряски.
	rotation.y = cam_yaw
	_update_footsteps(delta)


## Переводит пиксели мыши в углы прицеливания оружия.
func _apply_look_input(relative: Vector2) -> void:
	var sensitivity := weapon.mouse_sensitivity * weapon.get_sensitivity_multiplier()
	aim_yaw = wrapf(aim_yaw - relative.x * sensitivity, -PI, PI)
	aim_pitch = clampf(aim_pitch - relative.y * sensitivity, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))


## Free-Aim / Deadzone.
## Пока разница между aim и cam внутри мёртвой зоны — камера неподвижна.
## Как только оружие выходит за границу, цель камеры ставится на границу
## (aim - deadzone) и камера плавно догоняет её (экспоненциальный сглаживатель).
func _update_free_aim_camera(delta: float) -> void:
	var dz: Vector2 = weapon.get_deadzone_radians()
	var follow_speed: float = weapon.get_camera_follow_speed()
	var follow := 1.0 - exp(-follow_speed * delta)

	# --- Yaw ---
	var target_cam_yaw := cam_yaw
	var yaw_offset := wrapf(aim_yaw - cam_yaw, -PI, PI)
	if yaw_offset > dz.x:
		target_cam_yaw = aim_yaw - dz.x
	elif yaw_offset < -dz.x:
		target_cam_yaw = aim_yaw + dz.x
	cam_yaw = wrapf(lerp_angle(cam_yaw, target_cam_yaw, follow), -PI, PI)

	# --- Pitch ---
	var max_pitch := deg_to_rad(max_pitch_degrees)
	var min_pitch := deg_to_rad(min_pitch_degrees)
	var target_cam_pitch := cam_pitch
	var pitch_offset := aim_pitch - cam_pitch
	if pitch_offset > dz.y:
		target_cam_pitch = aim_pitch - dz.y
	elif pitch_offset < -dz.y:
		target_cam_pitch = aim_pitch + dz.y
	cam_pitch = clampf(lerpf(cam_pitch, target_cam_pitch, follow), min_pitch, max_pitch)


func _handle_jump() -> void:
	if input_enabled and Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * gravity_scale * delta


func _handle_movement(delta: float) -> void:
	var input_direction := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if not input_enabled:
		input_direction = Vector2.ZERO
	strafe_input = input_direction.x

	# Движение относительно направления камеры (yaw корня = cam_yaw).
	var direction := (Basis(Vector3.UP, cam_yaw) * Vector3(input_direction.x, 0.0, input_direction.y)).normalized()
	is_sprinting = Input.is_action_pressed("sprint") and input_direction.y < 0.0 and input_enabled
	var target_speed := sprint_speed if is_sprinting else walk_speed

	var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)
	if direction != Vector3.ZERO:
		var acceleration := ground_acceleration if is_on_floor() else air_acceleration
		horizontal_velocity = horizontal_velocity.move_toward(direction * target_speed, acceleration * delta)
	elif is_on_floor():
		horizontal_velocity = horizontal_velocity.move_toward(Vector3.ZERO, ground_friction * delta)

	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z


## Фаза шагов (одна ступня = PI радиан) и события шага/приземления для камеры.
func _update_footsteps(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and speed > 0.5:
		var step_length := lerpf(1.5, 2.4, clampf(speed / maxf(sprint_speed, 0.01), 0.0, 1.0))
		var phase_before := step_phase
		step_phase += speed * delta / step_length * PI
		if floori(step_phase / PI) != floori(phase_before / PI):
			if camera != null:
				camera.on_footstep(is_sprinting or speed > walk_speed * 1.15)

	if is_on_floor() and not _was_on_floor and _fall_speed > 1.5:
		if camera != null:
			camera.on_land(_fall_speed)


# --- Интерфейс для оружия, HUD и прицела ---

func report_target_hit(points: int) -> void:
	target_hit.emit(points)


func _on_weapon_aim_mode_changed(mode: int) -> void:
	aim_mode_changed.emit(mode)


func get_aim_screen_position() -> Vector2:
	return weapon.get_aim_screen_position()


func get_ads_blend() -> float:
	return weapon.ads_blend


func get_aim_mode() -> int:
	return weapon.aim_mode
