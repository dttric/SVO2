extends Node3D

## Визуальный аватар удалённого игрока для сетевой игры.
const MODELS := preload("res://scripts/weapon_models.gd")
const DATA := preload("res://scripts/weapon_data.gd")
var _rig: Node3D
var _model: Node3D
var _equipped := ""
var _pending_hits: Array[Vector3] = []
var _phase := 0.0
var _stride := Vector2.ZERO
var _shot_age := 10.0
var _flags := 0
var _crouch := 0.0
var _air := 0.0
var _reload := 0.0
var _clock := 0.0
var _ads := 0.0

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
func apply_network_state(pos: Vector3, cam_yaw: float, aim_yaw: float, aim_pitch: float, cam_pitch: float, flags: int) -> void:
	_flags = flags
	var slot := ((flags >> 5) & 7) - 1
	if slot >= 0 and slot < DATA.DEFAULT_ORDER.size():
		_equip(DATA.DEFAULT_ORDER[slot])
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
	while not _pending_hits.is_empty():
		var start: Vector3 = _pending_hits.pop_front()
		var end: Vector3 = _pending_hits.pop_front()
		var ray := PhysicsRayQueryParameters3D.create(start, end + start.direction_to(end) * 0.03, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty() and end.distance_to(hit.position) < 0.12:
			preload("res://scripts/surface_fx.gd").strike(hit, get_node_or_null("/root/SoundFX"), true)
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0 and _flash_light != null:
			_flash_light.visible = false

	if not _has_state:
		return
	var k := 1.0 - exp(-16.0 * delta)
	var previous := global_position
	global_position = global_position.lerp(_target_position, k)
	rotation.y = lerp_angle(rotation.y, _target_yaw, k)
	if visible:
		_animate(delta, basis.inverse() * (global_position - previous))


## Показывает вспышку и трассер выстрела удалённого игрока и проигрывает
## 3D-звук выстрела его оружия в точке дула.
func play_fire_fx(origin: Vector3, end_point: Vector3, weapon_id: String = "rifle") -> void:
	_equip(weapon_id)
	_shot_age = 0.0
	if _flash_light != null:
		_flash_light.visible = true
		_flash_timer = 0.06
	if _pending_hits.size() < 12:
		_pending_hits.append(origin)
		_pending_hits.append(end_point)
	preload("res://scripts/surface_fx.gd").puff(get_tree().current_scene, _flash_light.global_position, -_weapon.global_basis.z, "gas")
	var sfx := get_node_or_null("/root/SoundFX")
	if sfx != null and sfx.has_method("play_gunshot_3d"):
		sfx.play_gunshot_3d(weapon_id, origin)


func _build_visual() -> void:
	_built = true
	_body = Node3D.new()
	add_child(_body)
	_rig = MODELS.avatar(peer_id).instantiate()
	preload("res://scripts/facility.gd").dress(_rig)
	add_child(_rig)
	_head = _rig.get_node("Head")
	for side in ["Left", "Right"]:
		for part in ["Upper", "Sleeve"]:
			var mesh := _rig.get_node(part).duplicate()
			mesh.name = side + part
			_rig.add_child(mesh)
	_rig.get_node("Upper").hide()
	_rig.get_node("Sleeve").hide()
	_weapon = Node3D.new()
	_rig.add_child(_weapon)
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.78, 0.42)
	_flash_light.light_energy = 2.4
	_flash_light.omni_range = 6.0
	_flash_light.visible = false
	_weapon.add_child(_flash_light)
	_equip("rifle")
	_animate(0.0, Vector3.ZERO)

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


func _equip(id: String) -> void:
	if _equipped == id or not MODELS.MODELS.has(id):
		return
	if _model:
		_model.queue_free()
	_equipped = id
	_model = MODELS.build(id, false)
	_weapon.add_child(_model)
	_flash_light.position = MODELS.get_spec(id).muzzle
	_shot_age = 10.0
	_reload = 0.0


func _animate(delta: float, movement: Vector3) -> void:
	_clock += delta
	var before_shot := _shot_age
	_shot_age += delta
	if _equipped == "shotgun" and before_shot < 0.20 and _shot_age >= 0.20:
		_mechanism("pump_shotgun")
	if _equipped == "sniper" and before_shot < 0.14 and _shot_age >= 0.14:
		_mechanism("sniper_bolt_cycle")
	var sprint := (_flags & 4) != 0
	var flying := (_flags & 16) != 0
	_crouch = move_toward(_crouch, float((_flags & 8) != 0), delta * 6.0)
	_air = move_toward(_air, float(flying), delta * 9.0)
	var horizontal := Vector2(movement.x, movement.z)
	var speed := minf(7.2, horizontal.length() / maxf(delta, 0.001))
	var step := lerpf(1.5, 2.4, speed / 7.2)
	var prev := _phase
	if not flying and speed > 0.15:
		_phase += PI * speed * delta / step
		if floori(prev / PI) != floori(_phase / PI):
			var audio := get_node_or_null("/root/SoundFX")
			if audio:
				var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP*0.2, global_position + Vector3.DOWN*0.3, 1)
				var floor_hit := get_world_3d().direct_space_state.intersect_ray(query)
				audio.play_3d_named(audio.floor_key(floor_hit.get("collider")), global_position, (-5.0 if sprint else -9.0) - 7.0 * _crouch, randf_range(0.94, 1.04), 3.0, 27.0)
	var target := horizontal.normalized() * minf(speed / 5.0, 1.32) if not flying else Vector2.ZERO
	_stride = _stride.lerp(target, 1.0 - exp(-12.0 * delta))
	var bob := 0.005 * sin(_clock * 2.1) - 0.036 * absf(sin(_phase)) * _stride.length()
	var sink := 0.47 * _crouch - bob
	_body.scale.y = lerpf(1.0, 1.0 / 1.8, _crouch)
	_rig.get_node("Vest").scale.y = 1.0 - 0.18 * _crouch
	_rig.get_node("Vest").position.y = 0.83 - sink
	_rig.get_node("Vest").rotation.x = -0.25 * _crouch
	_head.position = Vector3(0, 1.59 - sink - 0.20 * _crouch, -0.02 - 0.19 * _crouch)
	_head.rotation.x = _target_pitch * 0.5
	var progress := float((_flags >> 8) & 255) / 255.0
	var before_reload := _reload
	_reload = lerpf(_reload, progress, 1.0 - exp(-32.0 * delta)) if progress > 0.0 else 0.0
	_reload_cues(before_reload, _reload)
	var tilt := sin(_reload * PI)
	var kick := exp(-18.0 * _shot_age)
	_ads = lerpf(_ads, float((_flags & 1) != 0), 1.0 - exp(-14.0 * delta))
	_weapon.position = Vector3(0.105 - 0.055 * _ads, 1.33 - sink - 0.16 * _crouch + 0.065 * _ads, -0.40 - 0.10 * _crouch + kick * 0.05)
	_weapon.rotation = Vector3(_target_aim_pitch + 0.12 * kick, wrapf(_target_aim_yaw - _target_yaw, -PI, PI), 0.62 * tilt - 0.28 * _stride.length() * float(sprint) + 0.56 * _ads * float((_flags & 2) != 0))
	MODELS.pose(_model, _reload, (_flags >> 16) & 15, _shot_age, (_flags & (1 << 20)) != 0)
	for sign_x in [-1, 1]:
		var side := "Left" if sign_x < 0 else "Right"
		var swing: float = sin(_phase) * sign_x
		var lift := maxf(0.0, cos(_phase) * sign_x) * _stride.length()
		var thigh := _rig.get_node(side + "Thigh") as Node3D
		var shin := _rig.get_node(side + "Shin") as Node3D
		thigh.position.y = 0.833 - sink
		thigh.rotation = Vector3(-swing * _stride.y * 0.53 + 0.38 * lift + 1.15 * _crouch + 0.52 * _air, 0, swing * _stride.x * 0.35)
		shin.rotation = thigh.rotation - Vector3(0.85 * lift + 2.27 * _crouch + 1.0 * _air, 0, 0)
		# Keep the planted boot at floor level through the stride.
		var knee := thigh.transform * Vector3(0, -0.398, 0)
		var sole := knee + shin.basis * Vector3(0, -0.434, -0.041)
		thigh.position.y += (0.105 * lift - sole.y) * (1.0 - _air)
		shin.position = thigh.transform * Vector3(0, -0.398, 0)
		var shoulder := Vector3(sign_x * 0.24, 1.35 - sink - 0.16 * _crouch, -0.06 - _crouch * 0.12)
		var hand: Vector3 = _weapon.transform * _model.get_node(side).position
		var elbow := shoulder.lerp(hand, 0.48) + Vector3(sign_x * 0.085, -0.21, 0.065)
		MODELS.limb(_rig.get_node(side + "Upper"), shoulder, elbow)
		MODELS.limb(_rig.get_node(side + "Sleeve"), elbow, hand)

func _mechanism(key: String) -> void:
	var sfx := get_node_or_null("/root/SoundFX")
	if sfx != null and sfx.has_method("play_3d_named"):
		sfx.play_3d_named(key, _weapon.global_position, -11.0, randf_range(0.97,1.03), 2.8, 24.0)


func _reload_cues(previous: float, current: float) -> void:
	if current <= previous:
		return
	if _equipped == "shotgun":
		var shells := clampi((_flags >> 16) & 15, 1, 8)
		for i in shells:
			var beat := 0.08 + 0.50 * i / maxi(1, shells - 1)
			if previous < beat and current >= beat:
				_mechanism("shell_insert_shotgun")
		if previous < 0.69 and current >= 0.69:
			_mechanism("pump_shotgun")
	else:
		var insert := 0.16 if _equipped == "sniper" else 0.36
		if previous < 0.06 and current >= 0.06:
			_mechanism(_equipped + "_mag_out")
		if previous < insert and current >= insert:
			_mechanism(_equipped + "_mag_in")
