class_name ShootingTarget
extends StaticBody3D

## Мишень для проверки стрельбы.
## Игрок попадает в неё лучом и вызывает take_damage(); при нуле здоровья мишень исчезает.

@export var max_health: float = 100.0

@onready var _mesh: MeshInstance3D = $MeshInstance3D

var _health: float = 0.0
var _material: StandardMaterial3D
var _base_color: Color = Color.WHITE
var _flash_time_left: float = 0.0
var _flash_tween: Tween


func _ready() -> void:
	_health = max_health
	var active_material := _mesh.get_active_material(0)
	if active_material is StandardMaterial3D:
		_material = active_material.duplicate()
		_base_color = _material.albedo_color
		_mesh.material_override = _material


func _process(delta: float) -> void:
	if _flash_time_left > 0.0:
		_flash_time_left -= delta
		if _flash_time_left <= 0.0 and _material != null and _health > 0.0:
			_material.albedo_color = _base_color


func take_damage(amount: float, _hit_position: Vector3 = Vector3.ZERO, _hit_normal: Vector3 = Vector3.ZERO) -> void:
	if _health <= 0.0:
		return
	_health -= amount
	_flash()
	if _health <= 0.0:
		_die()


func _flash() -> void:
	if _material != null:
		_material.albedo_color = Color.WHITE
	_flash_time_left = 0.1

	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_mesh.scale = Vector3(1.08, 0.94, 1.08)
	_flash_tween = create_tween()
	_flash_tween.tween_property(_mesh, "scale", Vector3.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _die() -> void:
	set_process(false)
	$CollisionShape3D.set_deferred("disabled", true)
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	var tween := create_tween()
	tween.tween_property(_mesh, "scale", Vector3(0.01, 0.01, 0.01), 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)
