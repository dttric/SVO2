class_name BodycamCamera
extends Camera3D

## Камера «нательной камеры» (Bodycam).
##
## Объектив закреплён не на уровне глаз, а на груди / правом плече персонажа
## (rest_offset в локальных координатах Player). Если камера должна висеть на
## сокете скелета — достаточно сделать эту ноду дочерней к BoneAttachment3D
## и выставить rest_offset по сокету.
##
## Модуль отвечает за:
##  - позиционирование и наклон объектива (pitch приходит из player.cam_pitch);
##  - покачивание при ходьбе (bobbing), наклон при стрейфе и боевые наклоны
##    корпуса влево/вправо (Q/E) с плавной пружинной анимацией;
##  - процедурную тряску (trauma-based camera shake) от шагов, спринта,
##    приземления и выстрелов — без искусственной стабилизации;
##  - пружинный кик камеры от отдачи;
##  - FOV: широкий угол в hip, сужение в ADS, небольшой бонус на спринте.
##    В ADS покачивание и стрейф-наклон приглушаются (устойчивее прицел).

@export_group("Сокет камеры")
## Позиция объектива в локальных координатах Player: грудь, правое плечо.
@export var rest_offset: Vector3 = Vector3(0.16, 1.38, -0.02)

@export_group("FOV (линза)")
@export var base_fov: float = 105.0
@export var sprint_fov_bonus: float = 3.0
@export var ads_fov_classic: float = 82.0
@export var fov_smoothing: float = 10.0

@export_group("Ходьба и стрейф")
@export var walk_bob_height: float = 0.022
@export var walk_bob_lateral: float = 0.016
@export var sprint_bob_multiplier: float = 1.55
@export var walk_bob_roll_deg: float = 0.6
@export var strafe_lean_offset: float = 0.022
@export var strafe_lean_roll_deg: float = 2.6
@export var lean_smoothing: float = 8.0
@export var bob_smoothing: float = 14.0

@export_group("Наклоны (Q/E)")
## Боковое смещение и крен камеры при полном наклоне.
@export var lean_side_offset: float = 0.32
@export var lean_roll_deg: float = 13.0
## Пружина анимации наклона (лёгкий доворот с перелётом).
@export var lean_spring_stiffness: float = 150.0
@export var lean_spring_damping: float = 16.0

@export_group("Тряска (Camera Shake)")
@export var shake_max_pitch_deg: float = 2.4
@export var shake_max_yaw_deg: float = 1.8
@export var shake_max_roll_deg: float = 2.0
@export var shake_max_offset: float = 0.014
@export var trauma_decay: float = 1.5
@export var step_trauma_walk: float = 0.16
@export var step_trauma_sprint: float = 0.30
@export var landing_trauma: float = 0.35
@export var shake_noise_speed: float = 26.0

@export_group("Отдача камеры")
@export var recoil_stiffness: float = 240.0
@export var recoil_damping: float = 24.0

@export_group("Реакция на урон")
## Минимальная/максимальная «травма» тряски за одно попадание (амплитуда = trauma^2).
@export var damage_trauma_min: float = 0.34
@export var damage_trauma_max: float = 0.78
## Потеря скольких HP за один удар даёт максимальную реакцию.
@export var damage_full_at_hp: float = 55.0
## Импульс пружины камеры (рад/с): камера клюёт вниз и слегка уходит вбок.
@export var damage_flinch_pitch_vel: float = 1.25
@export var damage_flinch_yaw_vel: float = 1.05

# Публичная статистика (используется тестами и отладкой).
var footsteps_count: int = 0
var landings_count: int = 0

var _trauma: float = 0.0
var _shake_clock: float = 0.0
var _noise: FastNoiseLite
var _sprint_blend: float = 0.0
var _lean_offset: float = 0.0
var _lean_roll: float = 0.0
var _side_lean: float = 0.0
var _side_lean_vel: float = 0.0
var _bob_pos: Vector3 = Vector3.ZERO
var _bob_roll: float = 0.0
var _land_offset: float = 0.0
var _land_vel: float = 0.0
var _recoil_pitch: float = 0.0
var _recoil_yaw: float = 0.0
var _recoil_pitch_vel: float = 0.0
var _recoil_yaw_vel: float = 0.0


func _ready() -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = 1337
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	fov = base_fov
	near = 0.03
	position = rest_offset


## Добавить «травму» тряски. Амплитуда тряски квадратична: shake = trauma^2.
func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


## Импульс пружине отдачи камеры (рад/с): камера дёргается вверх и возвращается.
func add_recoil(pitch_kick_velocity: float, yaw_kick_velocity: float = 0.0) -> void:
	_recoil_pitch_vel += pitch_kick_velocity
	_recoil_yaw_vel += yaw_kick_velocity


## Реакция объектива на потерю здоровья: тряска + короткий «клевок» вниз/вбок,
## возвращаемый пружиной отдачи. Сила растёт с потерей HP; смертельный удар — максимальный.
func on_damage_taken(health_lost: float, killed: bool = false) -> void:
	if health_lost <= 0.0 and not killed:
		return
	var amount := clampf(health_lost / maxf(damage_full_at_hp, 0.01), 0.0, 1.0)
	var trauma := lerpf(damage_trauma_min, damage_trauma_max, amount)
	if killed:
		trauma = maxf(trauma, damage_trauma_max)
	add_trauma(trauma)
	var flinch := 0.45 + 0.55 * amount
	var side := 1.0 if randf() >= 0.5 else -1.0
	add_recoil(
		-damage_flinch_pitch_vel * flinch,
		side * damage_flinch_yaw_vel * flinch * randf_range(0.55, 1.0)
	)


## Вызывается игроком при каждом шаге.
func on_footstep(sprinting: bool) -> void:
	footsteps_count += 1
	add_trauma(step_trauma_sprint if sprinting else step_trauma_walk)


## Вызывается игроком при приземлении; impact_speed — скорость падения в м/с.
func on_land(impact_speed: float) -> void:
	landings_count += 1
	var strength := clampf(impact_speed / 7.0, 0.25, 1.0)
	add_trauma(landing_trauma * strength)
	_land_vel -= impact_speed * 0.012


func _physics_process(delta: float) -> void:
	if delta <= 0.0:
		return
	var player := get_parent()
	if player == null:
		return

	# --- Состояние от оружия: ADS (классический коллиматор) ---
	var weapon = player.get("weapon")
	var ads_blend: float = 0.0
	if weapon != null:
		ads_blend = weapon.ads_blend

	var on_floor: bool = player.is_on_floor()
	var velocity: Vector3 = player.velocity
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var walk_speed: float = maxf(player.walk_speed, 0.01)

	# --- Спринт: плавный множитель для FOV и амплитуды покачивания ---
	var sprinting: bool = player.is_sprinting and on_floor and horizontal_speed > walk_speed * 0.9
	_sprint_blend = lerpf(_sprint_blend, 1.0 if sprinting else 0.0, 1.0 - exp(-6.0 * delta))

	# --- Наклон при стрейфе (камера чуть уходит в сторону движения) ---
	var strafe_input: float = player.strafe_input
	var ads_damp := 1.0 - ads_blend * 0.4
	_lean_offset = lerpf(_lean_offset, strafe_input * strafe_lean_offset * ads_damp, 1.0 - exp(-lean_smoothing * delta))
	_lean_roll = lerpf(_lean_roll, -strafe_input * deg_to_rad(strafe_lean_roll_deg) * (1.0 - ads_blend * 0.3), 1.0 - exp(-lean_smoothing * delta))

	# --- Боевой наклон (Q/E): пружинная анимация бокового смещения и крена ---
	var target_side_lean := 0.0
	var lean_value = player.get("lean_blend")
	if lean_value != null:
		target_side_lean = float(lean_value)
	_side_lean_vel += (target_side_lean - _side_lean) * lean_spring_stiffness * delta
	_side_lean_vel *= exp(-lean_spring_damping * delta)
	_side_lean += _side_lean_vel * delta

	# --- Покачивание при ходьбе (фаза шагов приходит из Player) ---
	var ground_factor := clampf(horizontal_speed / walk_speed, 0.0, 1.7) if on_floor else 0.0
	var bob_gain := ground_factor * lerpf(1.0, sprint_bob_multiplier, _sprint_blend) * ads_damp
	var phase: float = player.step_phase
	var target_bob := Vector3(
		sin(phase) * walk_bob_lateral * bob_gain,
		-absf(sin(phase)) * walk_bob_height * bob_gain,
		0.0
	)
	var target_bob_roll := deg_to_rad(walk_bob_roll_deg) * sin(phase) * bob_gain
	_bob_pos = _bob_pos.lerp(target_bob, 1.0 - exp(-bob_smoothing * delta))
	_bob_roll = lerpf(_bob_roll, target_bob_roll, 1.0 - exp(-bob_smoothing * delta))

	# --- Пружина «проседания» камеры при приземлении ---
	_land_vel += (0.0 - _land_offset) * 190.0 * delta
	_land_vel *= exp(-15.0 * delta)
	_land_offset += _land_vel * delta

	# --- Пружины отдачи камеры ---
	var recoil_decay := exp(-recoil_damping * delta)
	_recoil_pitch_vel += (0.0 - _recoil_pitch) * recoil_stiffness * delta
	_recoil_pitch_vel *= recoil_decay
	_recoil_pitch += _recoil_pitch_vel * delta
	_recoil_yaw_vel += (0.0 - _recoil_yaw) * recoil_stiffness * delta
	_recoil_yaw_vel *= recoil_decay
	_recoil_yaw += _recoil_yaw_vel * delta

	# --- Тряска: trauma затухает, амплитуда = trauma^2, шум Перлина ---
	_trauma = maxf(_trauma - trauma_decay * delta, 0.0)
	_shake_clock += delta * shake_noise_speed
	var shake := _trauma * _trauma
	var n_pitch := _noise.get_noise_2d(_shake_clock, 1.7)
	var n_yaw := _noise.get_noise_2d(_shake_clock, 17.3)
	var n_roll := _noise.get_noise_2d(_shake_clock, 33.1)
	var n_x := _noise.get_noise_2d(_shake_clock, 51.9)
	var n_y := _noise.get_noise_2d(_shake_clock, 67.4)

	var pitch_shake := n_pitch * deg_to_rad(shake_max_pitch_deg) * shake
	var yaw_shake := n_yaw * deg_to_rad(shake_max_yaw_deg) * shake
	var roll_shake := n_roll * deg_to_rad(shake_max_roll_deg) * shake
	var pos_shake := Vector3(n_x, n_y, 0.0) * shake_max_offset * shake

	# --- Итоговое положение и поворот объектива ---
	var cam_pitch: float = player.cam_pitch
	var bob_pitch := deg_to_rad(walk_bob_roll_deg) * 0.3 * sin(phase * 2.0) * ground_factor * ads_damp
	position = rest_offset + Vector3(-_lean_offset + _side_lean * lean_side_offset + _bob_pos.x, _bob_pos.y + _land_offset, 0.0) + pos_shake
	rotation = Vector3(
		cam_pitch + _recoil_pitch + pitch_shake + bob_pitch,
		yaw_shake + _recoil_yaw,
		_lean_roll - _side_lean * deg_to_rad(lean_roll_deg) + _bob_roll + roll_shake
	)

	# --- FOV: 105° в hip, бонус на спринте, сужение в ADS ---
	# Свой FOV у каждого оружия; у снайперки он зависит от кратности оптики.
	var ads_fov := ads_fov_classic
	if weapon != null and weapon.has_method("get_ads_fov"):
		ads_fov = float(weapon.get_ads_fov())
	var target_fov := lerpf(base_fov + sprint_fov_bonus * _sprint_blend * (1.0 - ads_blend), ads_fov, ads_blend)
	fov = lerpf(fov, target_fov, 1.0 - exp(-fov_smoothing * delta))
