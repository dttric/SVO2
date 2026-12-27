class_name ShootingTarget
extends StaticBody3D

## Мишень для стрельбы.
## Игрок попадает в неё лучом и вызывает take_damage(); при нуле здоровья
## мишень складывается. Если задан respawn_time > 0, она появляется снова,
## иначе удаляется из сцены. Мишень может двигаться по синусоиде (move_offset).

@export var max_health: float = 100.0
## Сколько очков начисляется игроку за каждое попадание.
@export var score_value: int = 10
## Через сколько секунд мишень вернётся после уничтожения. 0 — не возвращается.
@export var respawn_time: float = 0.0
## Показывать ли стойку-подставку (для висящих и движущихся мишеней — нет).
@export var show_stand: bool = true
## Амплитуда движения по осям (X, Y, Z) в метрах. Нулевой вектор — мишень неподвижна.
@export var move_offset: Vector3 = Vector3.ZERO
## Скорость движения, рад/с.
@export var move_speed: float = 1.2
## Начальная фаза движения, рад.
@export var move_phase: float = 0.0

@onready var _visual: Node3D = $Visual
@onready var _board: MeshInstance3D = $Visual/Board
@onready var _stand: Node3D = $Visual/Stand
@onready var _collision: CollisionShape3D = $CollisionShape3D

## Состояние сетевой реплики (клиент): движение/урон/возрождение приходят от хоста.
var network_replica: bool = false

var _health: float = 0.0
var _material: ShaderMaterial
var _base_position: Vector3
var _elapsed: float = 0.0
var _dead: bool = false
var _flash_time_left: float = 0.0
var _hinge := Node3D.new()
var _punch_tween: Tween
var _mp_target_position: Vector3 = Vector3.ZERO
var _mp_has_position: bool = false


func _ready() -> void:
	# The steel plate pivots at its lower edge, independently of the stand.
	_visual.add_child(_hinge)
	_hinge.position.y = -0.65
	_board.reparent(_hinge)
	$Visual/Backing.reparent(_hinge)
	_health = max_health
	_base_position = global_position
	_elapsed = move_phase
	if not show_stand:
		_stand.hide()
	var active_material := _board.get_active_material(0)
	if active_material is ShaderMaterial:
		_material = active_material.duplicate()
		_board.material_override = _material


func _physics_process(delta: float) -> void:
	if network_replica:
		# Реплика клиента: плавно догоняем позицию, присланную хостом.
		if _mp_has_position and move_offset != Vector3.ZERO:
			global_position = global_position.lerp(_mp_target_position, 1.0 - exp(-18.0 * delta))
		return
	if _dead or move_offset == Vector3.ZERO:
		return
	_elapsed += delta
	global_position = _base_position + move_offset * sin(_elapsed * move_speed)


func _process(delta: float) -> void:
	if _flash_time_left > 0.0:
		_flash_time_left -= delta
		if _flash_time_left <= 0.0 and _material != null:
			_material.set_shader_parameter("flash", 0.0)


## Вызывается игроком/хостом при попадании. Возвращает true, если урон был засчитан.
## На клиентских репликах урон не применяется — состояние приходит от хоста.
func take_damage(amount: float, _hit_position: Vector3 = Vector3.ZERO, _hit_normal: Vector3 = Vector3.ZERO) -> bool:
	if network_replica or _dead:
		return false
	_health -= amount
	_flash()
	if _health <= 0.0:
		_die()
	return true


func get_score_value() -> int:
	return score_value


func get_health() -> float:
	return _health


func is_dead() -> bool:
	return _dead


## Применяет состояние мишени, присланное хостом (вызывается только на клиентах).
func apply_network_state(pos: Vector3, health: float, dead: bool) -> void:
	network_replica = true
	_mp_target_position = pos
	var first_sync := not _mp_has_position
	_mp_has_position = true
	if move_offset == Vector3.ZERO:
		global_position = pos
	elif first_sync or global_position.distance_to(pos) > 6.0:
		global_position = pos

	if health < _health - 0.01:
		_flash()
	_health = maxf(health, 0.0)

	if dead and not _dead:
		_become_dead_remote()
	elif not dead and _dead:
		_become_alive_remote()


func _become_dead_remote() -> void:
	_dead = true
	_collision.set_deferred("disabled", true)
	if _punch_tween != null and _punch_tween.is_valid():
		_punch_tween.kill()
	var tween := create_tween()
	tween.tween_property(_hinge, "rotation:x", -1.60, 0.31).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(_stop_plate)
	tween.tween_property(_hinge, "rotation:x", -1.48, 0.055)
	tween.tween_property(_hinge, "rotation:x", -PI * 0.5, 0.09)


func _become_alive_remote() -> void:
	_dead = false
	_health = max_health
	_collision.set_deferred("disabled", false)
	if _punch_tween != null and _punch_tween.is_valid():
		_punch_tween.kill()
	_hinge.rotation.x = -PI * 0.5
	var tween := create_tween()
	tween.tween_property(_hinge, "rotation:x", 0.0, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _flash() -> void:
	_flash_time_left = 0.12
	if _material != null:
		_material.set_shader_parameter("flash", 1.0)

	if _punch_tween != null and _punch_tween.is_valid():
		_punch_tween.kill()
	_hinge.rotation.x = -0.11
	_punch_tween = create_tween()
	_punch_tween.tween_property(_hinge, "rotation:x", 0.0, 0.21).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _die() -> void:
	_dead = true
	_collision.set_deferred("disabled", true)
	if _punch_tween != null and _punch_tween.is_valid():
		_punch_tween.kill()
	var tween := create_tween()
	tween.tween_property(_hinge, "rotation:x", -1.60, 0.31).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(_stop_plate)
	tween.tween_property(_hinge, "rotation:x", -1.48, 0.055)
	tween.tween_property(_hinge, "rotation:x", -PI * 0.5, 0.09)
	if respawn_time > 0.0:
		tween.tween_callback(_respawn_after_delay)
	else:
		tween.tween_callback(queue_free)


func _respawn_after_delay() -> void:
	await get_tree().create_timer(respawn_time).timeout
	if not is_inside_tree():
		return
	_dead = false
	_health = max_health
	_collision.set_deferred("disabled", false)
	_hinge.rotation.x = -PI * 0.5
	var tween := create_tween()
	tween.tween_property(_hinge, "rotation:x", 0.0, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _stop_plate() -> void:
	var sfx := get_node_or_null("/root/SoundFX")
	if sfx != null and sfx.has_method("play_3d_named"):
		sfx.play_3d_named("hit_metal", global_position, -9.0, 0.66, 6.0, 52.0)
