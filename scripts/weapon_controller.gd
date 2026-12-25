class_name WeaponController
extends Node3D

## Оружие от первого лица в стиле Bodycam.
##
## Нода WeaponRig — дочерняя к камере (Bodycam). Скрипт целиком управляет её
## локальным положением и поворотом в пространстве камеры:
##  1) Free-Aim / Deadzone: отдаёт контроллеру параметры мёртвой зоны,
##     чувствительности и скорости доворота камеры; выравнивает оружие по
##     линии взгляда в ADS;
##  2) две позы прицеливания: CLASSIC (коллиматор) и CANTED (тактический
##     наклон + ЛЦУ + фонарик), переключение — клавишей V;
##  3) пружинная инерция: sway от мыши, покачивание, отдача с overshoot;
##  4) увод от стен: sphere trace от плеча к дулу, оттягивание и подъём ствола;
##  5) выстрел строго по физическому вектору ствола (Muzzle Forward -Z),
##     а не из центра экрана.

signal aim_mode_changed(mode: int)

enum AimMode { CLASSIC = 0, CANTED = 1 }

@export_group("Позы (в пространстве камеры)")
@export var hip_position: Vector3 = Vector3(0.20, -0.18, -0.30)
@export var hip_rotation_degrees: Vector3 = Vector3(0.0, 0.0, -6.0)
## Классический прицел: красная точка коллиматора выводится точно в центр кадра.
@export var ads_classic_position: Vector3 = Vector3(0.0, -0.10, -0.235)
@export var ads_classic_rotation_degrees: Vector3 = Vector3.ZERO
## Тактический наклон: оружие заваливается набок, включаются ЛЦУ и фонарик.
@export var ads_canted_position: Vector3 = Vector3(-0.03, -0.11, -0.25)
@export var ads_canted_rotation_degrees: Vector3 = Vector3(0.0, 0.0, 32.0)

@export_group("Free-Aim / Deadzone")
## Пределы мёртвой зоны в градусах: (yaw, pitch).
@export var deadzone_hip_degrees: Vector2 = Vector2(8.0, 5.0)
@export var deadzone_ads_classic_degrees: Vector2 = Vector2(0.8, 0.5)
@export var deadzone_ads_canted_degrees: Vector2 = Vector2(2.6, 1.8)
## Базовая чувствительность мыши, рад/пиксель.
@export var mouse_sensitivity: float = 0.0022
@export var ads_sensitivity_multiplier_classic: float = 0.6
@export var ads_sensitivity_multiplier_canted: float = 0.8
## Скорость, с которой камера догоняет оружие, 1/с.
@export var camera_follow_speed_hip: float = 12.0
@export var camera_follow_speed_ads: float = 24.0
@export var ads_in_speed: float = 14.0
@export var ads_out_speed: float = 11.0
## Насколько в ADS оружие выравнивается по линии камеры (1 — полностью).
@export var ads_classic_align: float = 1.0
@export var ads_canted_align: float = 0.35

@export_group("Sway / инерция")
@export var sway_stiffness: float = 140.0
## Коэффициент демпфирования: 1 — критическое, <1 — лёгкий overshoot.
@export var sway_damping_ratio: float = 0.42
@export var sway_yaw_per_px_s: float = 0.000045
@export var sway_pitch_per_px_s: float = 0.000035
@export var sway_roll_per_px_s: float = 0.00003
@export var sway_max_angle_deg: float = 6.0
@export var sway_pos_x_per_px_s: float = 0.000012
@export var sway_pos_y_per_px_s: float = 0.000009
@export var sway_max_pos: float = 0.035
@export var ads_sway_multiplier: float = 0.3
@export var breathing_angle_deg: float = 0.15
@export var breathing_pos: float = 0.0012

@export_group("Покачивание при ходьбе")
@export var bob_pos_x: float = 0.010
@export var bob_pos_y: float = 0.014
@export var bob_roll_deg: float = 1.6
@export var bob_yaw_deg: float = 0.9
@export var ads_bob_multiplier: float = 0.22

@export_group("Отдача")
@export var fire_rate: float = 8.0
@export var damage: float = 25.0
@export var max_range: float = 100.0
## Импульс пружине отдачи (рад/с для поворота, м/с для отката).
@export var recoil_pitch_impulse: float = 0.85
@export var recoil_yaw_impulse: float = 0.22
@export var recoil_back_impulse: float = 0.9
@export var recoil_stiffness: float = 130.0
@export var recoil_damping_ratio: float = 0.74
@export var camera_recoil_kick: float = 0.28
@export var camera_recoil_trauma: float = 0.10

@export_group("Коллизии со стенами (Weapon Avoidance)")
@export var wall_enabled: bool = true
@export var wall_probe_radius: float = 0.07
## Выступ дула за препятствие (м), при котором увод максимален.
@export var wall_block_distance: float = 0.2
## Максимальное оттягивание оружия назад (+Z к камере), м.
@export var wall_max_retract: float = 0.24
## Максимальный подъём оружия вверх, м.
@export var wall_max_raise: float = 0.1
## Максимальный подъём ствола вверх, градусы.
@export var wall_max_pitch_deg: float = 68.0
@export var wall_margin: float = 0.05
@export var wall_retract_speed: float = 28.0
@export var wall_return_speed: float = 9.0

@export_group("ЛЦУ и фонарик")
@export var laser_enabled_in_canted_ads: bool = true
@export var laser_max_range: float = 60.0
@export var laser_beam_width: float = 0.012

# --- Публичное состояние (читают камера, игрок, HUD, тесты) ---
var ads_blend: float = 0.0
var aim_mode: int = AimMode.CLASSIC
## Текущая интенсивность увода от стены (0..1) и фактическое оттягивание (м).
var wall_block: float = 0.0
var wall_retract: float = 0.0
var last_shot_origin: Vector3 = Vector3.ZERO
var last_shot_direction: Vector3 = Vector3.ZERO

const MUZZLE_FLASH_DURATION: float = 0.05
const TRACER_DURATION: float = 0.1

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
var _ads_canted_rot: Vector3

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


func _ready() -> void:
	_camera = get_parent() as Camera3D
	_player = _camera.get_parent() if _camera != null else null

	_hip_rot = _to_radians(hip_rotation_degrees)
	_ads_classic_rot = _to_radians(ads_classic_rotation_degrees)
	_ads_canted_rot = _to_radians(ads_canted_rotation_degrees)

	_wall_shape = SphereShape3D.new()
	_wall_shape.radius = wall_probe_radius

	muzzle_flash.visible = false
	laser_beam.visible = false
	laser_dot.visible = false
	flashlight.visible = false

	position = hip_position
	rotation = _hip_rot


func _to_radians(degrees: Vector3) -> Vector3:
	return Vector3(deg_to_rad(degrees.x), deg_to_rad(degrees.y), deg_to_rad(degrees.z))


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
func get_deadzone_radians() -> Vector2:
	var dz_hip := Vector2(deg_to_rad(deadzone_hip_degrees.x), deg_to_rad(deadzone_hip_degrees.y))
	var dz_ads_deg := deadzone_ads_classic_degrees if aim_mode == AimMode.CLASSIC else deadzone_ads_canted_degrees
	var dz_ads := Vector2(deg_to_rad(dz_ads_deg.x), deg_to_rad(dz_ads_deg.y))
	return dz_hip.lerp(dz_ads, ads_blend)


func get_camera_follow_speed() -> float:
	return lerpf(camera_follow_speed_hip, camera_follow_speed_ads, ads_blend)


func get_sensitivity_multiplier() -> float:
	var ads_mult := ads_sensitivity_multiplier_classic if aim_mode == AimMode.CLASSIC else ads_sensitivity_multiplier_canted
	return lerpf(1.0, ads_mult, ads_blend)


## Насколько оружие выравнивается по камере: 0 — полностью следует за aim,
## 1 — смотрит строго туда же, куда камера.
func get_ads_align() -> float:
	var align := ads_classic_align if aim_mode == AimMode.CLASSIC else ads_canted_align
	return ads_blend * align


func toggle_aim_mode() -> void:
	set_aim_mode(AimMode.CANTED if aim_mode == AimMode.CLASSIC else AimMode.CLASSIC)


func set_aim_mode(mode: int) -> void:
	if mode == aim_mode:
		return
	aim_mode = mode
	aim_mode_changed.emit(aim_mode)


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

	# Переключение режима прицеливания (V).
	if Input.is_action_just_pressed("toggle_aim_mode") and _player.input_enabled:
		toggle_aim_mode()

	_update_ads(delta)
	_update_sway(delta)
	_update_recoil(delta)
	_update_pose_and_transform(delta)
	_update_wall_avoidance(delta)
	_update_flash(delta)
	_update_fire(delta)
	_update_laser_and_light()


func _update_ads(delta: float) -> void:
	var want_ads: bool = _player.input_enabled and Input.is_action_pressed("aim")
	var target := 1.0 if want_ads else 0.0
	var speed := ads_in_speed if target > ads_blend else ads_out_speed
	ads_blend += (target - ads_blend) * (1.0 - exp(-speed * delta))
	if absf(target - ads_blend) < 0.001:
		ads_blend = target
	ads_blend = clampf(ads_blend, 0.0, 1.0)


## Пружинный sway: цель зависит от скорости мыши в пикселях/с.
## При остановке мыши цель становится нулевой, а недодемпфированная пружина
## проскакивает ноль и возвращается — оружие «догоняет» и слегка перелетает.
func _update_sway(delta: float) -> void:
	var mouse_velocity := _mouse_motion_buffer / delta
	_mouse_motion_buffer = Vector2.ZERO

	var ads_damp := lerpf(1.0, ads_sway_multiplier, ads_blend)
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

	var damping := 2.0 * sway_damping_ratio * sqrt(sway_stiffness)
	var decay := exp(-damping * delta)

	_sway_rot_vel += (target_rot - _sway_rot) * sway_stiffness * delta
	_sway_rot_vel *= decay
	_sway_rot += _sway_rot_vel * delta

	_sway_pos_vel += (target_pos - _sway_pos) * sway_stiffness * delta
	_sway_pos_vel *= decay
	_sway_pos += _sway_pos_vel * delta

	# Ограничитель на случай экстремальных значений delta.
	_sway_rot = _sway_rot.limit_length(deg_to_rad(sway_max_angle_deg) * 2.5)
	_sway_pos = _sway_pos.limit_length(sway_max_pos * 2.5)


## Пружины отдачи: ствол подбрасывает вверх/в сторону и тянет назад (откат).
func _update_recoil(delta: float) -> void:
	var damping := 2.0 * recoil_damping_ratio * sqrt(recoil_stiffness)
	var decay := exp(-damping * delta)

	_recoil_pitch_vel += (0.0 - _recoil_pitch) * recoil_stiffness * delta
	_recoil_pitch_vel *= decay
	_recoil_pitch += _recoil_pitch_vel * delta

	_recoil_yaw_vel += (0.0 - _recoil_yaw) * recoil_stiffness * delta
	_recoil_yaw_vel *= decay
	_recoil_yaw += _recoil_yaw_vel * delta

	_recoil_back_vel += (0.0 - _recoil_back) * recoil_stiffness * delta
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
	var local_aim_yaw := wrapf(aim_yaw - cam_yaw, -PI, PI)
	var local_aim_pitch := aim_pitch - cam_pitch

	# Поза: hip -> выбранный ADS.
	var mode_f := float(aim_mode)
	var ads_pos := ads_classic_position.lerp(ads_canted_position, mode_f)
	var ads_rot := _ads_classic_rot.lerp(_ads_canted_rot, mode_f)
	var pose_pos := hip_position.lerp(ads_pos, ads_blend)
	var pose_rot := _hip_rot.lerp(ads_rot, ads_blend)

	# В ADS оружие выравнивается по линии взгляда камеры (полностью или частично).
	var aim_influence := 1.0 - get_ads_align()
	var aim_rot := Vector3(local_aim_pitch, local_aim_yaw, 0.0) * aim_influence

	# Дыхание: едва заметное покачивание в покое.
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
	gain *= lerpf(1.0, ads_bob_multiplier, ads_blend)
	var phase: float = _player.step_phase + PI * 0.5
	var bob_pos := Vector3(sin(phase) * bob_pos_x, -absf(sin(phase)) * bob_pos_y, 0.0) * gain
	var bob_rot := Vector3(
		deg_to_rad(0.3) * sin(phase * 2.0),
		deg_to_rad(bob_yaw_deg) * sin(phase),
		deg_to_rad(bob_roll_deg) * sin(phase)
	) * gain

	# Итоговая поза в пространстве камеры (порядок Эйлера YXZ: ry * rx * rz).
	_base_position = pose_pos + Vector3(_sway_pos.x, _sway_pos.y, 0.0) + bob_pos + breath_pos + Vector3(0.0, 0.0, _recoil_back)
	_base_euler = pose_rot + aim_rot + _sway_rot + bob_rot + breath_rot + Vector3(_recoil_pitch, _recoil_yaw, 0.0)

	position = _base_position
	rotation = _base_euler


## Увод оружия от стен: sphere trace от плеча к дулу.
## Если на пути препятствие — оружие оттягивается назад (+Z к камере),
## приподнимается и поднимает ствол, чтобы не пройти сквозь геометрию.
func _update_wall_avoidance(delta: float) -> void:
	var desired_block := 0.0
	if wall_enabled and _wall_shape != null:
		var shoulder_world: Vector3 = _player.to_global(Vector3(0.0, 1.32, 0.0))
		var muzzle_world: Vector3 = muzzle.global_position
		var motion := muzzle_world - shoulder_world
		var motion_length := motion.length()
		if motion_length > 0.01:
			var space := get_world_3d().direct_space_state
			var params := PhysicsShapeQueryParameters3D.new()
			params.shape = _wall_shape
			params.transform = Transform3D(Basis.IDENTITY, shoulder_world)
			params.motion = motion
			params.collide_with_bodies = true
			params.collide_with_areas = false
			params.exclude = [_player.get_rid()]
			var fractions := space.cast_motion(params)
			if fractions.size() >= 2:
				var safe_fraction := fractions[0]
				if safe_fraction < 1.0:
					var hit_distance := safe_fraction * motion_length
					var overhang := motion_length - hit_distance
					desired_block = clampf((overhang + wall_margin) / maxf(wall_block_distance, 0.01), 0.0, 1.0)

	# Быстро уводим при приближении к стене, плавно возвращаем при отходе.
	var speed := wall_retract_speed if desired_block > wall_block else wall_return_speed
	wall_block = lerpf(wall_block, desired_block, 1.0 - exp(-speed * delta))
	if wall_block < 0.0005 and desired_block == 0.0:
		wall_block = 0.0

	wall_retract = wall_block * wall_max_retract
	position = _base_position + Vector3(0.0, wall_block * wall_max_raise, wall_retract)
	rotation = _base_euler + Vector3(deg_to_rad(wall_max_pitch_deg) * wall_block, 0.0, 0.0)


func _update_flash(delta: float) -> void:
	if _muzzle_flash_time_left > 0.0:
		_muzzle_flash_time_left -= delta
		if _muzzle_flash_time_left <= 0.0:
			muzzle_flash.visible = false


func _update_fire(delta: float) -> void:
	_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)
	if Input.is_action_pressed("shoot") and _player.input_enabled and _fire_cooldown <= 0.0:
		fire()
		_fire_cooldown = 1.0 / maxf(fire_rate, 0.01)


## Один выстрел. Луч идёт из дула строго по его физическому Forward (-Z).
func fire() -> void:
	_show_muzzle_flash()

	# Импульс отдаче оружию и камере.
	_recoil_pitch_vel += recoil_pitch_impulse
	_recoil_yaw_vel += randf_range(-recoil_yaw_impulse, recoil_yaw_impulse)
	_recoil_back_vel += recoil_back_impulse
	if _camera != null and _camera.has_method("add_recoil"):
		_camera.add_recoil(camera_recoil_kick, randf_range(-0.35, 0.35) * camera_recoil_kick)
		_camera.add_trauma(camera_recoil_trauma)

	var origin: Vector3 = muzzle.global_position
	var direction: Vector3 = -muzzle.global_transform.basis.z.normalized()
	last_shot_origin = origin
	last_shot_direction = direction

	var ray_end := origin + direction * max_range
	var query := PhysicsRayQueryParameters3D.create(origin, ray_end)
	query.exclude = [_player.get_rid()]
	query.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)

	var tracer_end := ray_end
	if not hit.is_empty():
		tracer_end = hit["position"]

	# В сетевой игре урон применяет только хост (после валидации луча);
	# клиент отправляет запрос хосту и получает очки через RPC.
	var online = get_node_or_null("/root/Online")
	var networked: bool = online != null and online.has_method("is_in_game") and online.is_in_game()
	if networked:
		online.submit_shot(origin, direction, tracer_end)
	elif not hit.is_empty():
		var collider := hit["collider"] as Object
		if collider != null and collider.has_method("take_damage"):
			var damaged: bool = bool(collider.call("take_damage", damage, hit["position"], hit["normal"]))
			if damaged and collider.has_method("get_score_value"):
				_player.report_target_hit(int(collider.call("get_score_value")))

	_spawn_tracer(origin, tracer_end)


func _show_muzzle_flash() -> void:
	muzzle_flash.visible = true
	muzzle_flash.rotation.z = randf() * TAU
	muzzle_flash.scale = Vector3.ONE * randf_range(0.8, 1.2)
	_muzzle_flash_time_left = MUZZLE_FLASH_DURATION


func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	var distance := from.distance_to(to)
	if distance < 0.1:
		return

	var tracer_mesh := BoxMesh.new()
	tracer_mesh.size = Vector3(0.02, 0.02, distance)
	var tracer_material := StandardMaterial3D.new()
	tracer_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer_material.albedo_color = Color(1.0, 0.82, 0.35, 0.9)
	tracer_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tracer_mesh.material = tracer_material

	var tracer := MeshInstance3D.new()
	tracer.mesh = tracer_mesh
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var tree := get_tree()
	var parent: Node = tree.current_scene
	if parent == null:
		parent = _player.get_parent()
	parent.add_child(tracer)

	var direction := (to - from).normalized()
	var up := Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT
	tracer.global_transform = Transform3D(Basis.looking_at(direction, up), (from + to) * 0.5)

	var tween := tracer.create_tween()
	tween.tween_property(tracer_material, "albedo_color:a", 0.0, TRACER_DURATION)
	tween.tween_callback(tracer.queue_free)


## ЛЦУ и фонарик включаются только в тактическом наклонном прицеливании.
func _update_laser_and_light() -> void:
	var canted_active := laser_enabled_in_canted_ads and aim_mode == AimMode.CANTED and ads_blend > 0.5
	flashlight.visible = canted_active
	if not canted_active:
		laser_beam.visible = false
		laser_dot.visible = false
		return

	var origin: Vector3 = laser_origin.global_position
	var direction: Vector3 = -laser_origin.global_transform.basis.z.normalized()
	var end := origin + direction * laser_max_range
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.exclude = [_player.get_rid()]
	query.collide_with_areas = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)

	var hit_position := end
	var hit_normal := Vector3.ZERO
	if not hit.is_empty():
		hit_position = hit["position"]
		hit_normal = hit["normal"]

	var beam_vector := hit_position - origin
	var distance := beam_vector.length()
	if distance > 0.05:
		var beam_direction := beam_vector / distance
		var up := Vector3.UP if absf(beam_direction.y) < 0.99 else Vector3.RIGHT
		var beam_basis := Basis.looking_at(beam_direction, up) * Basis.from_scale(Vector3(laser_beam_width, laser_beam_width, distance))
		laser_beam.global_transform = Transform3D(beam_basis, (origin + hit_position) * 0.5)
		laser_beam.visible = true
	else:
		laser_beam.visible = false

	laser_dot.global_position = hit_position + hit_normal * 0.01
	laser_dot.visible = true
