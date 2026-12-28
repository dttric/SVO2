class_name FPSPlayer
extends CharacterBody3D

## Контроллер игрока для шутера от первого лица в стиле Bodycam.
##
##  - движение WASD с плавным разгоном/торможением, спринт только вперёд;
##  - приседание на Ctrl (удержание или переключатель) с проверкой потолка;
##  - наклоны корпуса/камеры на Q/E (с плавной анимацией);
##  - реалистичный прыжок с кулдауном после приземления и без бхопа;
##  - свободное прицеливание (Free-Aim / Deadzone): мышь двигает направление
##    оружия (aim_yaw/aim_pitch), а камера (cam_yaw/cam_pitch) стоит на месте,
##    пока оружие внутри мёртвой зоны, и плавно догоняет его только у границы;
##  - походка: фаза шагов для боббинга/тряски камеры и приземление.
##
## Камера — BodycamCamera (грудь/правое плечо), оружие — WeaponController
## (дочерний узел камеры, см. scripts/weapon_controller.gd).
## Во время дезматча у игрока есть здоровье с дебаффами (CombatHealth)
## и хитбоксы по частям тела (Area3D на слое 3).

const COMBAT_HEALTH_SCRIPT := preload("res://scripts/combat_health.gd")
const HITBOX_LAYER: int = 4  # слой 3 (битовая маска 4) — хитбоксы игроков

## Сигнал для HUD: игрок попал по мишени, начислено points очков.
signal target_hit(points: int)
## Сигнал для HUD: сменился режим прицеливания (0 — коллиматор, 1 — наклон).
signal aim_mode_changed(mode: int)

@export_group("Движение")
@export var walk_speed: float = 5.0
@export var sprint_speed: float = 7.2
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

@export_group("Наклоны (Q/E)")
## Скорость плавного перехода в наклон и обратно (1/с).
@export var lean_speed: float = 9.0

# --- Публичное состояние наклона (-1 влево .. +1 вправо) ---
var lean_input: float = 0.0
var lean_blend: float = 0.0

var health: Node
var _hitboxes_root: Node3D
var _hitbox_areas: Array[Area3D] = []
var _hitbox_rids: Array[RID] = []
var _combat_enabled: bool = false


func _ready() -> void:
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))

	# Копия капсулы, чтобы менять высоту при приседе независимо от ресурса сцены.
	_collision = $CollisionShape3D
	_capsule = (_collision.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
	_collision.shape = _capsule
	_stand_height = _capsule.height
	_stand_radius = _capsule.radius
	_stand_camera_offset = camera.rest_offset
	_build_hitboxes()
	health = COMBAT_HEALTH_SCRIPT.new()
	health.name = "Health"
	add_child(health)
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

	# 2. Присед, наклоны, прыжок, гравитация и движение тела.
	_update_crouch(delta)
	_update_lean(delta)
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


## Free-Aim / Deadzone: камера не двигается, пока оружие внутри мёртвой зоны.
## Как только оружие выходит за границу зоны, камера мгновенно встаёт на
## границу (резкая наводка). Оружие и прицел при этом слегка отстают от мыши
## (сглаживание позы в WeaponController), камера сама к прицелу не тянется.
func _update_free_aim_camera(_delta: float) -> void:
	var dz: Vector2 = weapon.get_deadzone_radians()

	# --- Yaw ---
	var target_cam_yaw := cam_yaw
	var yaw_offset := wrapf(aim_yaw - cam_yaw, -PI, PI)
	if yaw_offset > dz.x:
		target_cam_yaw = aim_yaw - dz.x
	elif yaw_offset < -dz.x:
		target_cam_yaw = aim_yaw + dz.x
	cam_yaw = wrapf(target_cam_yaw, -PI, PI)

	# --- Pitch ---
	var max_pitch := deg_to_rad(max_pitch_degrees)
	var min_pitch := deg_to_rad(min_pitch_degrees)
	var target_cam_pitch := cam_pitch
	var pitch_offset := aim_pitch - cam_pitch
	if pitch_offset > dz.y:
		target_cam_pitch = aim_pitch - dz.y
	elif pitch_offset < -dz.y:
		target_cam_pitch = aim_pitch + dz.y
	cam_pitch = clampf(target_cam_pitch, min_pitch, max_pitch)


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
		if crouch_blend == 0.0 or crouch_blend == 1.0:
			var sfx := get_node_or_null("/root/SoundFX")
			if sfx != null and sfx.has_method("play_2d_named"):
				sfx.play_2d_named("gear", -14.0, randf_range(0.82, 1.04))
		crouch_blend = move_toward(crouch_blend, target, delta / maxf(crouch_transition_time, 0.01))
		_apply_crouch_geometry(crouch_blend)

	is_crouching = _crouch_requested or crouch_blend > 0.05


## Наклоны влево/вправо (Q/E): плавный ввод, который читают камера и оружие.
func _update_lean(delta: float) -> void:
	var target := 0.0
	if input_enabled:
		target = Input.get_axis("lean_left", "lean_right")
	lean_input = target
	lean_blend = lerpf(lean_blend, target, 1.0 - exp(-maxf(lean_speed, 0.0) * delta))
	if absf(lean_blend - target) < 0.001:
		lean_blend = target

func _apply_crouch_geometry(blend: float) -> void:
	var height := lerpf(_stand_height, crouch_height, blend)
	_capsule.height = maxf(height, _stand_radius * 2.0 + 0.01)
	# Низ капсулы остаётся на уровне ног, центр поднимается на половину высоты.
	_collision.position.y = _capsule.height * 0.5
	# Опускаем Bodycam-камеру вместе с корпусом.
	camera.rest_offset = _stand_camera_offset - Vector3(0.0, crouch_camera_drop * blend, 0.0)
	# Хитбоксы частей тела сжимаются по вертикали вместе с приседом.
	if _hitboxes_root != null:
		_hitboxes_root.scale = Vector3(1.0, lerpf(1.0, crouch_height / maxf(_stand_height, 0.1), blend), 1.0)


# ---------------------------------------------------------------------------
# Хитбоксы и здоровье (дезматч)
# ---------------------------------------------------------------------------

func _build_hitboxes() -> void:
	_hitboxes_root = Node3D.new()
	_hitboxes_root.name = "Hitboxes"
	add_child(_hitboxes_root)
	var specs: Array[Dictionary] = [
		{"name": "Head", "part": "head", "size": Vector3(0.28, 0.30, 0.28), "pos": Vector3(0.0, 1.63, 0.0)},
		{"name": "Torso", "part": "torso", "size": Vector3(0.46, 0.62, 0.28), "pos": Vector3(0.0, 1.13, 0.0)},
		{"name": "ArmL", "part": "arm_left", "size": Vector3(0.13, 0.58, 0.16), "pos": Vector3(-0.31, 1.12, 0.0)},
		{"name": "ArmR", "part": "arm_right", "size": Vector3(0.13, 0.58, 0.16), "pos": Vector3(0.31, 1.12, 0.0)},
		{"name": "LegL", "part": "leg_left", "size": Vector3(0.18, 0.80, 0.20), "pos": Vector3(-0.11, 0.40, 0.0)},
		{"name": "LegR", "part": "leg_right", "size": Vector3(0.18, 0.80, 0.20), "pos": Vector3(0.11, 0.40, 0.0)},
	]
	for spec in specs:
		var area := Area3D.new()
		area.name = str(spec["name"])
		area.collision_layer = 0
		area.collision_mask = 0
		area.monitoring = false
		area.monitorable = true
		area.set_meta("body_part", str(spec["part"]))
		area.set_meta("owner_peer_id", 0)
		var shape_node := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = spec["size"]
		shape_node.shape = box
		shape_node.position = spec["pos"]
		area.add_child(shape_node)
		_hitboxes_root.add_child(area)
		_hitbox_areas.append(area)
		_hitbox_rids.append(area.get_rid())


## Включает/выключает хитбоксы (только для дезматча) и задаёт владельца-пира.
func set_combat_enabled(enabled: bool, owner_peer_id: int = 0) -> void:
	_combat_enabled = enabled
	for area in _hitbox_areas:
		area.collision_layer = HITBOX_LAYER if enabled else 0
		area.set_meta("owner_peer_id", owner_peer_id)


func get_hitbox_rids() -> Array[RID]:
	return _hitbox_rids


func apply_server_damage(part: String, final_damage: float, new_hp: float) -> void:
	if health == null:
		return
	var hp_before := float(health.hp)
	health.apply_damage(part, final_damage, new_hp)
	# Реакция камеры на потерю HP: тряска + короткий клевок вниз/вбок.
	var lost := maxf(hp_before - float(health.hp), 0.0)
	if lost > 0.0 and camera != null and camera.has_method("on_damage_taken"):
		camera.on_damage_taken(lost, float(health.hp) <= 0.0)


func reset_health() -> void:
	if health != null:
		health.reset()


func get_move_speed_multiplier() -> float:
	if health != null:
		return float(health.get_move_speed_multiplier())
	return 1.0


func get_reload_speed_multiplier() -> float:
	if health != null:
		return float(health.get_reload_speed_multiplier())
	return 1.0


## Множитель времени перезарядки (1.0 без штрафа, до 1.9 при +90% времени).
func get_reload_time_multiplier() -> float:
	if health != null:
		return float(health.get_reload_time_multiplier())
	return 1.0


## Травма головы (0..1) — для виньетки и штрафа прицеливания.
func get_head_trauma_fraction() -> float:
	if health != null:
		return float(health.get_head_trauma_fraction())
	return 0.0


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
		var sfx := get_node_or_null("/root/SoundFX")
		if sfx != null and sfx.has_method("play_2d_named"):
			sfx.play_2d_named("gear", -12.0, 1.12)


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
		var sfx := get_node_or_null("/root/SoundFX")
		if sfx != null and sfx.has_method("play_landing"):
			sfx.play_landing(_fall_speed, _ground_body())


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

	# Единый множитель замедления (дебаффы от попаданий/ног) действует и на
	# спринт, и на ходьбу, и на воздух — спринт не игнорирует замедление.
	var slow_mult := get_move_speed_multiplier()

	# Единый лимит горизонтальной скорости (анти-бхоп и присед).
	var speed_limit := sprint_speed if is_sprinting else walk_speed
	speed_limit *= lerpf(1.0, crouch_speed_multiplier, crouch_blend)
	speed_limit *= slow_mult
	speed_limit *= lerpf(1.0, weapon.get_ads_move_multiplier(), weapon.ads_blend)
	speed_limit *= lerpf(0.76, 1.0, clampf(forward_dot + 0.6, 0.0, 1.0)) if input_direction != Vector2.ZERO else 1.0
	_current_max_speed = speed_limit

	var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)
	if is_on_floor():
		if direction != Vector3.ZERO:
			# Плавный разгон через move_toward (инерция старта).
			horizontal_velocity = horizontal_velocity.move_toward(direction * speed_limit * input_direction.length(), ground_acceleration * delta)
		else:
			# Плавное торможение (инерция остановки).
			horizontal_velocity = horizontal_velocity.move_toward(Vector3.ZERO, ground_friction * delta)
		# Existing momentum bleeds off through acceleration instead of snapping at ADS.
		horizontal_velocity = horizontal_velocity.limit_length(sprint_speed * slow_mult)
	else:
		# Воздух: слабый контроль, без разгона выше лимита бега, с учётом замедления.
		var air_cap := sprint_speed * lerpf(1.0, crouch_speed_multiplier, crouch_blend) * slow_mult
		var air_walk := walk_speed * slow_mult
		if direction != Vector3.ZERO:
			var desired_speed := minf(maxf(horizontal_velocity.length(), air_walk), air_cap)
			horizontal_velocity = horizontal_velocity.move_toward(direction * desired_speed, air_acceleration * delta)
		if horizontal_velocity.length() > air_cap:
			horizontal_velocity = horizontal_velocity.normalized() * air_cap

	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z


## Фаза шагов (одна ступня = PI радиан) и события шага для камеры.
func _ground_body() -> Object:
	for i in get_slide_collision_count():
		var contact := get_slide_collision(i)
		if contact.get_normal().dot(Vector3.UP) > 0.65:
			return contact.get_collider()
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP*0.18, global_position + Vector3.DOWN*0.3, 1, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).get("collider")


func _update_footsteps(delta: float) -> void:
	var actual := get_real_velocity()
	var speed := Vector2(actual.x, actual.z).length()
	if is_on_floor() and speed > 0.5:
		var step_length := lerpf(1.5, 2.4, clampf(speed / maxf(sprint_speed, 0.01), 0.0, 1.0))
		var phase_before := step_phase
		step_phase += speed * delta / step_length * PI
		if floori(step_phase / PI) != floori(phase_before / PI):
			var fast_step := is_sprinting or speed > walk_speed * 1.15
			if camera != null:
				camera.on_footstep(fast_step)
			# Звук шага по бетону: громкость/тон зависят от бега и приседа.
			var sfx := get_node_or_null("/root/SoundFX")
			if sfx != null and sfx.has_method("play_footstep"):
				sfx.play_footstep(fast_step, crouch_blend, _ground_body())


# --- Интерфейс для оружия, HUD и прицела ---

func report_target_hit(points: int) -> void:
	target_hit.emit(points)


func _on_weapon_aim_mode_changed(mode: int) -> void:
	aim_mode_changed.emit(mode)


func get_aim_screen_position() -> Vector2:
	return weapon.get_aim_screen_position()


func get_ads_blend() -> float:
	return weapon.ads_blend


func is_scope_weapon() -> bool:
	return weapon != null and weapon.has_method("is_scope_weapon") and weapon.is_scope_weapon()


func get_scope_zoom() -> float:
	if weapon != null and weapon.has_method("get_scope_zoom"):
		return float(weapon.get_scope_zoom())
	return 0.0


func get_aim_mode() -> int:
	return weapon.aim_mode
