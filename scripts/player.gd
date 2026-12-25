class_name FPSPlayer
extends CharacterBody3D

## Контроллер игрока для шутера от первого лица.
##
## Управление:
## WASD — движение, Space — прыжок, Shift — бег вперёд,
## ЛКМ — огонь, Esc — освободить курсор, клик — вернуть захват курсора.

## Сигнал для HUD: игрок попал по мишени, начислено points очков.
signal target_hit(points: int)

@export_group("Движение")
@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.0
@export var jump_velocity: float = 5.0
@export var ground_acceleration: float = 50.0
@export var ground_friction: float = 40.0
@export var air_acceleration: float = 12.0
@export var gravity_scale: float = 1.0

@export_group("Камера")
@export var mouse_sensitivity: float = 0.002
@export_range(-89.0, 0.0) var min_pitch_degrees: float = -89.0
@export_range(0.0, 89.0) var max_pitch_degrees: float = 89.0

@export_group("Стрельба")
@export var fire_rate: float = 8.0
@export var damage: float = 25.0
@export var max_range: float = 100.0
@export var recoil_kick: float = 0.05

const MUZZLE_FLASH_DURATION: float = 0.05
const TRACER_DURATION: float = 0.1
const MAX_RECOIL: float = 0.12
const RECOIL_RECOVERY: float = 0.6

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var weapon: Node3D = $Head/Camera3D/Weapon
@onready var muzzle: Marker3D = $Head/Camera3D/Weapon/Muzzle
@onready var muzzle_flash: Node3D = $Head/Camera3D/Weapon/Muzzle/MuzzleFlash

var _gravity: float = 9.8
var _weapon_rest_position: Vector3
var _fire_cooldown: float = 0.0
var _muzzle_flash_time_left: float = 0.0
var _recoil: float = 0.0


func _ready() -> void:
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_weapon_rest_position = weapon.position
	_capture_mouse()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look_at_mouse(event as InputEventMouseMotion)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.is_pressed() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_capture_mouse()
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	_handle_jump()
	_apply_gravity(delta)
	_handle_movement(delta)
	move_and_slide()
	_update_weapon(delta)


func _capture_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _look_at_mouse(motion: InputEventMouseMotion) -> void:
	# Поворот тела по горизонтали, головы — по вертикали с ограничением наклона.
	rotate_y(-motion.relative.x * mouse_sensitivity)
	head.rotate_x(-motion.relative.y * mouse_sensitivity)
	head.rotation.x = clampf(head.rotation.x, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))


func _handle_jump() -> void:
	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * gravity_scale * delta


func _handle_movement(delta: float) -> void:
	var input_direction := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (transform.basis * Vector3(input_direction.x, 0.0, input_direction.y)).normalized()
	var is_sprinting := Input.is_action_pressed("sprint") and input_direction.y < 0.0
	var target_speed := sprint_speed if is_sprinting else walk_speed

	var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)
	if direction != Vector3.ZERO:
		var acceleration := ground_acceleration if is_on_floor() else air_acceleration
		horizontal_velocity = horizontal_velocity.move_toward(direction * target_speed, acceleration * delta)
	elif is_on_floor():
		horizontal_velocity = horizontal_velocity.move_toward(Vector3.ZERO, ground_friction * delta)

	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z


func _update_weapon(delta: float) -> void:
	_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)

	if _muzzle_flash_time_left > 0.0:
		_muzzle_flash_time_left -= delta
		if _muzzle_flash_time_left <= 0.0:
			muzzle_flash.visible = false

	_recoil = move_toward(_recoil, 0.0, RECOIL_RECOVERY * delta)
	weapon.position = _weapon_rest_position + Vector3(0.0, 0.0, _recoil)

	# Стреляем только при захваченном курсоре, чтобы клик по меню не считался выстрелом.
	var can_shoot := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if can_shoot and Input.is_action_pressed("shoot") and _fire_cooldown <= 0.0:
		_fire()
		_fire_cooldown = 1.0 / maxf(fire_rate, 0.01)


func _fire() -> void:
	_show_muzzle_flash()
	_recoil = minf(_recoil + recoil_kick, MAX_RECOIL)

	var ray_start := camera.global_position
	var ray_end := ray_start - camera.global_transform.basis.z * max_range
	var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end)
	query.exclude = [get_rid()]
	query.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)

	var tracer_end := ray_end
	if not hit.is_empty():
		tracer_end = hit["position"]
		var collider := hit["collider"] as Object
		if collider != null and collider.has_method("take_damage"):
			var damaged: bool = bool(collider.call("take_damage", damage, hit["position"], hit["normal"]))
			if damaged and collider.has_method("get_score_value"):
				target_hit.emit(int(collider.call("get_score_value")))

	_spawn_tracer(muzzle.global_position, tracer_end)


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

	var parent: Node = get_tree().current_scene
	if parent == null:
		parent = get_parent()
	parent.add_child(tracer)

	var direction := (to - from).normalized()
	var up := Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT
	tracer.global_transform = Transform3D(Basis.looking_at(direction, up), (from + to) * 0.5)

	var tween := tracer.create_tween()
	tween.tween_property(tracer_material, "albedo_color:a", 0.0, TRACER_DURATION)
	tween.tween_callback(tracer.queue_free)
