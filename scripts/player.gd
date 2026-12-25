class_name FPSPlayer
extends CharacterBody3D

## Контроллер игрока для шутера от первого лица в стиле Bodycam.
##
##  - движение WASD с плавным разгоном/торможением, спринт только вперёд;
##  - приседание на Ctrl (удержание или переключатель) с проверкой потолка;
##  - реалистичный прыжок с кулдауном после приземления и без бхопа;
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
## Ускорение разгона на земле, м/с² (плавный старт, не мгновенный).
@export var ground_acceleration: float = 18.0
## Замедление/торможение на земле, м/с².
@export var ground_friction: float = 24.0
## Слабый контроль в воздухе, м/с² (не даёт резко менять траекторию).
@export var air_acceleration: float = 3.0
@export var gravity_scale: float = 1.0
## Гравитация на подъёме (множитель к стандартной 9.8) — прыжок быстрый и тяжёлый.
@export var rise_gravity_scale: float = 1.4
## Гравитация при падении (множитель) — без «лунного» зависания.
@export var fall_gravity_scale: float = 2.0
@export var max_fall_speed: float = 32.0
## Скорость отрыва от земли. При 9.8*1.4 даёт высоту ~0.95 м.
@export var jump_velocity: float = 5.1
## Задержка перед следующим прыжком после приземления, сек (анти-бхоп).
@export var jump_cooldown: float = 0.25
## Минимальная проекция направления ввода на «вперёд» для спринта (0.8 ≈ 37°).
@export_range(0.0, 1.0) var sprint_min_forward_dot: float = 0.8

@export_group("Приседание")
@export var crouch_height: float = 1.0
## Множитель скорости в приседе (0.5 — половина ходьбы).
@export var crouch_speed_multiplier: float = 0.5
## Время плавного перехода стоя ↔ присед, сек.
@export var crouch_transition_time: float = 0.18
## На сколько опускается камера (Bodycam) в полном приседе, м.
@export var crouch_camera_drop: float = 0.52
## false — присед по удержанию Ctrl, true — переключение по нажатию.
@export var crouch_toggle_mode: bool = false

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
var is_crouching: bool = false
var crouch_blend: float = 0.0
var strafe_input: float = 0.0
var step_phase: float = 0.0

var _gravity: float = 9.8
var _mouse_motion: Vector2 = Vector2.ZERO
var _was_on_floor: bool = true
var _fall_speed: float = 0.0
var _jump_cooldown_left: float = 0.0
var _current_max_speed: float = 5.0

var _collision: CollisionShape3D
var _capsule: CapsuleShape3D
var _stand_height: float = 1.8
var _stand_radius: float = 0.35
var _stand_camera_offset: Vector3 = Vector3.ZERO
var _crouch_requested: bool = false


func _ready() -> void:
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))

	# Копия капсулы, чтобы менять высоту при приседе независимо от ресурса сцены.
	_collision = $CollisionShape3D
	_capsule = (_collision.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
	_collision.shape = _capsule
	_stand_height = _capsule.height
	_stand_radius = _capsule.radius
	_stand_camera_offset = camera.rest_offset
	_apply_crouch_geometry(0.0)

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

	# 2. Присед, прыжок, гравитация и движение тела.
	_update_crouch(delta)
	_jump_cooldown_left = maxf(_jump_cooldown_left - delta, 0.0)
	_handle_jump()
	_apply_gravity(delta)
	_handle_movement(delta)

	_was_on_floor = is_on_floor()
	_fall_speed = -velocity.y
	move_and_slide()

	# 3. Приземление: гасим лишнюю инерцию и запускаем кулдаун прыжка.
	if is_on_floor() and not _was_on_floor:
		_on_landed()

	# 4. Корпус поворачивается за камерой; фаза шагов — для тряски.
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


# ---------------------------------------------------------------------------
# Приседание
# ---------------------------------------------------------------------------

func _update_crouch(delta: float) -> void:
	if input_enabled:
		if crouch_toggle_mode:
			if Input.is_action_just_pressed("crouch"):
				_crouch_requested = not _crouch_requested
		else:
			_crouch_requested = Input.is_action_pressed("crouch")

	var target := 1.0 if _crouch_requested else 0.0
	# Не встаём, если над головой потолок/препятствие: держим текущую высоту,
	# пока игрок не выйдет из-под него.
	if target < 0.5 and crouch_blend > 0.001 and not _can_stand_up():
		target = crouch_blend

	if not is_equal_approx(crouch_blend, target):
		crouch_blend = move_toward(crouch_blend, target, delta / maxf(crouch_transition_time, 0.01))
		_apply_crouch_geometry(crouch_blend)

	is_crouching = _crouch_requested or crouch_blend > 0.05


func _apply_crouch_geometry(blend: float) -> void:
	var height := lerpf(_stand_height, crouch_height, blend)
	_capsule.height = maxf(height, _stand_radius * 2.0 + 0.01)
	# Низ капсулы остаётся на уровне ног, центр поднимается на половину высоты.
	_collision.position.y = _capsule.height * 0.5
	# Опускаем Bodycam-камеру вместе с корпусом.
	camera.rest_offset = _stand_camera_offset - Vector3(0.0, crouch_camera_drop * blend, 0.0)


## Проверка потолка: можно ли выпрямиться в полный рост на текущем месте.
func _can_stand_up() -> bool:
	if not is_inside_tree():
		return true
	var probe := CapsuleShape3D.new()
	probe.radius = _stand_radius * 0.95
	probe.height = _stand_height * 0.97
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = probe
	params.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0.0, 0.02 + probe.height * 0.5, 0.0))
	params.collide_with_bodies = true
	params.collide_with_areas = false
	params.exclude = [get_rid()]
	var hits := get_world_3d().direct_space_state.intersect_shape(params, 1)
	return hits.is_empty()


# ---------------------------------------------------------------------------
# Прыжок и гравитация
# ---------------------------------------------------------------------------

func _handle_jump() -> void:
	if not input_enabled:
		return
	if _jump_cooldown_left > 0.0:
		return
	if crouch_blend > 0.05 or _crouch_requested:
		return
	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		return
	# Асимметричная гравитация: быстрый подъём и ещё более быстрое падение.
	var multiplier := rise_gravity_scale if velocity.y > 0.0 else fall_gravity_scale
	velocity.y -= _gravity * gravity_scale * multiplier * delta
	velocity.y = maxf(velocity.y, -max_fall_speed)


func _on_landed() -> void:
	# Анти-бхоп: при приземлении не сохраняем разгон выше текущего лимита
	# (обычная ходьба/бег/присед), а кулдаун не даёт сразу прыгнуть снова.
	var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)
	var cap := _current_max_speed
	if horizontal_velocity.length() > cap:
		horizontal_velocity = horizontal_velocity.normalized() * cap
		velocity.x = horizontal_velocity.x
		velocity.z = horizontal_velocity.z
	_jump_cooldown_left = jump_cooldown
	if _fall_speed > 1.5 and camera != null:
		camera.on_land(_fall_speed)


# ---------------------------------------------------------------------------
# Движение
# ---------------------------------------------------------------------------

func _handle_movement(delta: float) -> void:
	var input_direction := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if not input_enabled:
		input_direction = Vector2.ZERO
	strafe_input = input_direction.x

	# Движение относительно направления камеры (yaw корня = cam_yaw).
	var direction := (Basis(Vector3.UP, cam_yaw) * Vector3(input_direction.x, 0.0, input_direction.y)).normalized()

	# Спринт: только вперёд/под небольшим углом, не в приседе, не в ADS, на земле.
	var forward_dot := 0.0
	if input_direction.length_squared() > 0.0001:
		forward_dot = -input_direction.normalized().y
	var aiming := Input.is_action_pressed("aim") or weapon.ads_blend > 0.15
	var crouched := is_crouching or crouch_blend > 0.05
	is_sprinting = (
		Input.is_action_pressed("sprint")
		and input_enabled
		and is_on_floor()
		and forward_dot >= sprint_min_forward_dot
		and not crouched
		and not aiming
	)

	# Единый лимит горизонтальной скорости (анти-бхоп и присед).
	var speed_limit := sprint_speed if is_sprinting else walk_speed
	speed_limit *= lerpf(1.0, crouch_speed_multiplier, crouch_blend)
	_current_max_speed = speed_limit

	var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)
	if is_on_floor():
		if direction != Vector3.ZERO:
			# Плавный разгон через move_toward (инерция старта).
			horizontal_velocity = horizontal_velocity.move_toward(direction * speed_limit, ground_acceleration * delta)
		else:
			# Плавное торможение (инерция остановки).
			horizontal_velocity = horizontal_velocity.move_toward(Vector3.ZERO, ground_friction * delta)
		# Не превышаем допустимую скорость (после приземления, приседа, ADS и т.п.).
		if horizontal_velocity.length() > speed_limit:
			horizontal_velocity = horizontal_velocity.normalized() * speed_limit
	else:
		# Воздух: слабый контроль, без разгона выше лимита бега.
		var air_cap := sprint_speed * lerpf(1.0, crouch_speed_multiplier, crouch_blend)
		if direction != Vector3.ZERO:
			var desired_speed := minf(maxf(horizontal_velocity.length(), walk_speed), air_cap)
			horizontal_velocity = horizontal_velocity.move_toward(direction * desired_speed, air_acceleration * delta)
		if horizontal_velocity.length() > air_cap:
			horizontal_velocity = horizontal_velocity.normalized() * air_cap

	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z


## Фаза шагов (одна ступня = PI радиан) и события шага для камеры.
func _update_footsteps(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and speed > 0.5:
		var step_length := lerpf(1.5, 2.4, clampf(speed / maxf(sprint_speed, 0.01), 0.0, 1.0))
		var phase_before := step_phase
		step_phase += speed * delta / step_length * PI
		if floori(step_phase / PI) != floori(phase_before / PI):
			if camera != null:
				camera.on_footstep(is_sprinting or speed > walk_speed * 1.15)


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
