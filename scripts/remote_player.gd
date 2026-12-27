extends Node3D

## Визуальный аватар удалённого игрока для сетевой игры.
## Строится процедурно из низкополигональных боксов в стиле PS1 (без внешних моделей).
## Позиция, поворот и прицел плавно интерполируются к последнему состоянию от хоста.

const HITBOX_LAYER: int = 4

var peer_id: int = 0
var display_name: String = ""

var _built: bool = false
var _body: Node3D
var _head: Node3D
var _weapon: Node3D
var _name_label: Label3D
var _flash_light: OmniLight3D
var _combat_hitboxes: Array[Area3D] = []
var _combat_hitbox_rids: Array[RID] = []

var _target_position: Vector3 = Vector3.ZERO
var _target_yaw: float = 0.0
var _target_aim_yaw: float = 0.0
var _target_aim_pitch: float = 0.0
var _target_pitch: float = 0.0
var _has_state: bool = false
var _flash_timer: float = 0.0


## Вызывается до добавления в дерево: задаёт ник, слот, точку спавна.
## combat = true — создаёт хитбоксы частей тела (для дезматча).
func setup(pid: int, pname: String, spawn_position: Vector3, combat: bool = false) -> void:
	peer_id = pid
	display_name = pname
	position = spawn_position
	_target_position = spawn_position
	_target_yaw = 0.0
	_target_aim_yaw = 0.0
	_target_aim_pitch = 0.0
	_target_pitch = 0.0
	if not _built:
		_build_visual()
	if combat and _combat_hitboxes.is_empty():
		_build_combat_hitboxes()
	set_display_name(pname)


func _build_combat_hitboxes() -> void:
	if _body == null:
		return
	var specs: Array[Dictionary] = [
		{"part": "head", "size": Vector3(0.30, 0.32, 0.30), "pos": Vector3(0.0, 1.63, 0.0)},
		{"part": "torso", "size": Vector3(0.50, 0.68, 0.32), "pos": Vector3(0.0, 1.13, 0.0)},
		{"part": "arm_left", "size": Vector3(0.18, 0.50, 0.24), "pos": Vector3(-0.31, 1.14, -0.05)},
		{"part": "arm_right", "size": Vector3(0.18, 0.50, 0.24), "pos": Vector3(0.31, 1.14, -0.05)},
		{"part": "leg_left", "size": Vector3(0.20, 0.84, 0.24), "pos": Vector3(-0.11, 0.42, 0.0)},
		{"part": "leg_right", "size": Vector3(0.20, 0.84, 0.24), "pos": Vector3(0.11, 0.42, 0.0)},
	]
	for spec in specs:
		var area := Area3D.new()
		area.collision_layer = HITBOX_LAYER
		area.collision_mask = 0
		area.monitoring = false
		area.monitorable = true
		area.set_meta("body_part", str(spec["part"]))
		area.set_meta("owner_peer_id", peer_id)
		var shape_node := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = spec["size"]
		shape_node.shape = box
		shape_node.position = spec["pos"]
		area.add_child(shape_node)
		_body.add_child(area)
		_combat_hitboxes.append(area)
		_combat_hitbox_rids.append(area.get_rid())


func get_hitbox_rids() -> Array[RID]:
	return _combat_hitbox_rids


## Принудительно поставить аватара в точку (респавн).
func force_position(pos: Vector3, yaw: float = 0.0) -> void:
	global_position = pos
	_target_position = pos
	rotation.y = yaw
	_target_yaw = yaw
	_target_aim_yaw = yaw
	_has_state = true


## Скрыть/показать аватара убитого игрока и отключить его хитбоксы.
func set_alive_visual(alive: bool) -> void:
	visible = alive
	for area in _combat_hitboxes:
		area.collision_layer = HITBOX_LAYER if alive else 0


func _ready() -> void:
	if not _built:
		_build_visual()


func set_display_name(new_name: String) -> void:
	display_name = new_name
	if _name_label != null:
		_name_label.text = new_name


## Состояние от хоста: позиция, yaw камеры, направление прицела, флаги (ADS/наклон/спринт).
func apply_network_state(pos: Vector3, cam_yaw: float, aim_yaw: float, aim_pitch: float, cam_pitch: float, _flags: int) -> void:
	_target_position = pos
	_target_yaw = cam_yaw
	_target_aim_yaw = aim_yaw
	_target_aim_pitch = aim_pitch
	_target_pitch = cam_pitch
	if not _has_state or global_position.distance_to(pos) > 8.0:
		global_position = pos
		rotation.y = cam_yaw
		_has_state = true


func _physics_process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0 and _flash_light != null:
			_flash_light.visible = false

	if not _has_state:
		return
	var k := 1.0 - exp(-16.0 * delta)
	global_position = global_position.lerp(_target_position, k)
	rotation.y = lerp_angle(rotation.y, _target_yaw, k)
	if _weapon != null:
		var local_yaw := wrapf(_target_aim_yaw - _target_yaw, -PI, PI)
		_weapon.rotation = Vector3(_target_aim_pitch, local_yaw, 0.0)
	if _head != null:
		_head.rotation.x = _target_pitch * 0.5


## Показывает вспышку и трассер выстрела удалённого игрока и проигрывает
## 3D-звук выстрела его оружия в точке дула.
func play_fire_fx(origin: Vector3, end_point: Vector3, weapon_id: String = "rifle") -> void:
	if _flash_light != null:
		_flash_light.visible = true
		_flash_timer = 0.06
	_spawn_tracer(origin, end_point)
	var sfx := get_node_or_null("/root/SoundFX")
	if sfx != null and sfx.has_method("play_gunshot_3d"):
		sfx.play_gunshot_3d(weapon_id, origin)


func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	var distance := from.distance_to(to)
	if distance < 0.1:
		return
	var fade_time := 0.16
	var tracer_mesh := BoxMesh.new()
	tracer_mesh.size = Vector3(0.018, 0.018, distance)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.8, 0.36, 0.85)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tracer_mesh.material = material

	var tracer := MeshInstance3D.new()
	tracer.mesh = tracer_mesh
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var parent: Node = null
	if get_tree() != null:
		parent = get_tree().current_scene
	if parent == null:
		parent = get_parent()
	if parent == null:
		return
	parent.add_child(tracer)

	var direction := (to - from).normalized()
	var up := Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT
	tracer.global_transform = Transform3D(Basis.looking_at(direction, up), (from + to) * 0.5)
	# Плавное затухание яркости и сужение трассера, затем удаление.
	var tween := tracer.create_tween()
	tween.set_parallel(true)
	tween.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(material, "albedo_color:a", 0.0, fade_time)
	tween.tween_property(tracer, "scale", Vector3(0.12, 0.12, 1.0), fade_time)
	tween.chain().tween_callback(tracer.queue_free)


# --- Процедурная низкополигональная модель бойца ---

func _build_visual() -> void:
	_built = true
	var mat_olive := _make_material(Color(0.2, 0.22, 0.17), 0.9)
	var mat_dark := _make_material(Color(0.09, 0.095, 0.09), 0.85)
	var mat_skin := _make_material(Color(0.46, 0.36, 0.28), 0.9)
	var mat_metal := _make_material(Color(0.1, 0.105, 0.11), 0.5, 0.55)
	var mat_tan := _make_material(Color(0.34, 0.28, 0.18), 0.75)

	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)

	# Ноги и ботинки.
	_add_box(_body, Vector3(0.16, 0.8, 0.18), Vector3(-0.11, 0.4, 0.0), mat_dark)
	_add_box(_body, Vector3(0.16, 0.8, 0.18), Vector3(0.11, 0.4, 0.0), mat_dark)
	_add_box(_body, Vector3(0.17, 0.12, 0.26), Vector3(-0.11, 0.06, -0.03), mat_metal)
	_add_box(_body, Vector3(0.17, 0.12, 0.26), Vector3(0.11, 0.06, -0.03), mat_metal)

	# Торс, куртка и разгрузочный жилет.
	_add_box(_body, Vector3(0.44, 0.62, 0.24), Vector3(0.0, 1.11, 0.0), mat_olive)
	_add_box(_body, Vector3(0.47, 0.34, 0.29), Vector3(0.0, 1.15, 0.0), mat_dark)

	# Голова и каска.
	_head = Node3D.new()
	_head.name = "Head"
	_head.position = Vector3(0.0, 1.5, 0.0)
	_body.add_child(_head)
	_add_box(_head, Vector3(0.22, 0.24, 0.22), Vector3(0.0, 0.1, 0.0), mat_skin)
	_add_box(_head, Vector3(0.27, 0.14, 0.27), Vector3(0.0, 0.22, 0.0), mat_olive)

	# Руки, вытянутые к оружию.
	_add_box(_body, Vector3(0.12, 0.14, 0.46), Vector3(-0.24, 1.25, -0.14), mat_olive)
	_add_box(_body, Vector3(0.12, 0.14, 0.42), Vector3(0.22, 1.2, -0.2), mat_olive)

	# Оружие (собственная ось: -Z — дуло).
	_weapon = Node3D.new()
	_weapon.name = "Weapon"
	_weapon.position = Vector3(0.14, 1.23, -0.25)
	_body.add_child(_weapon)
	_add_box(_weapon, Vector3(0.06, 0.09, 0.42), Vector3(0.0, 0.0, -0.05), mat_metal)
	_add_box(_weapon, Vector3(0.065, 0.075, 0.24), Vector3(0.0, 0.0, -0.32), mat_tan)
	_add_box(_weapon, Vector3(0.04, 0.04, 0.22), Vector3(0.0, 0.015, -0.5), mat_metal)
	_add_box(_weapon, Vector3(0.05, 0.09, 0.07), Vector3(0.0, -0.08, 0.08), mat_dark)

	var muzzle := Marker3D.new()
	muzzle.position = Vector3(0.0, 0.015, -0.62)
	_weapon.add_child(muzzle)

	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.78, 0.42)
	_flash_light.light_energy = 2.4
	_flash_light.omni_range = 6.0
	_flash_light.visible = false
	muzzle.add_child(_flash_light)

	# Ник над головой (billboard).
	_name_label = Label3D.new()
	_name_label.position = Vector3(0.0, 2.08, 0.0)
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.font_size = 40
	_name_label.pixel_size = 0.0035
	_name_label.outline_size = 10
	_name_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	_name_label.modulate = Color(0.86, 0.78, 0.6)
	_name_label.text = display_name
	add_child(_name_label)


func _make_material(color: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	parent.add_child(instance)
	return instance
