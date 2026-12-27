extends RigidBody3D

## Выброшенная гильза (латунная для пистолета/ПП/винтовки/снайперки или
## пластиковая гильза дробовика). Простая физика RigidBody3D: гильза вылетает
## из окна выброса, падает, отскакивает от пола/стен с затухающим звоном
## (AudioStreamPlayer3D на шине SFX) и через несколько секунд плавно исчезает.
## Количество одновременно существующих гильз ограничено (старые удаляются).

const MAX_CASINGS: int = 44
const LIFETIME: float = 9.0
const FADE_TIME: float = 1.2
const MAX_BOUNCE_SOUNDS: int = 1

const TYPE_SPECS := {
	"pistol": {"radius": 0.0048, "length": 0.020, "hull": false},
	"smg": {"radius": 0.0048, "length": 0.023, "hull": false},
	"rifle": {"radius": 0.0056, "length": 0.039, "hull": false},
	"sniper": {"radius": 0.0062, "length": 0.052, "hull": false},
	"shotgun": {"radius": 0.0098, "length": 0.058, "hull": true},
}

var shell_type: String = "rifle"

var _visual: Node3D
var _audio: AudioStreamPlayer3D
var _exclude_body: PhysicsBody3D
var _sound_fx: Node
var _age: float = 0.0
var _rest_time: float = 0.0
var _fade_left: float = FADE_TIME
var _bounce_count: int = 0
var _last_sound_ms: int = -10000
var _frozen: bool = false


## Вызывается до add_child: выбирает тип гильзы и строит меш/коллизию.
func configure(kind: String, exclude_body: PhysicsBody3D = null) -> void:
	shell_type = kind if TYPE_SPECS.has(kind) else "rifle"
	_exclude_body = exclude_body
	_build_casing()


## Задаёт начальное положение, скорость и вращение (после add_child).
func launch(pos: Vector3, velocity: Vector3, spin: Vector3) -> void:
	global_position = pos
	rotation = Vector3(randf() * TAU, randf() * TAU, PI * 0.5 + randf_range(-0.35, 0.35))
	linear_velocity = velocity
	angular_velocity = spin


func _ready() -> void:
	add_to_group("shell_casings")
	_trim_old_casings()
	_sound_fx = get_node_or_null("/root/SoundFX")
	if _exclude_body != null and is_instance_valid(_exclude_body):
		add_collision_exception_with(_exclude_body)
	_audio = AudioStreamPlayer3D.new()
	_audio.name = "CasingAudio"
	_audio.bus = "SFX"
	_audio.unit_size = 2.5
	_audio.max_distance = 24.0
	_audio.volume_db = -6.0
	_audio.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(_audio)
	body_entered.connect(_on_body_entered)


func _trim_old_casings() -> void:
	var existing := get_tree().get_nodes_in_group("shell_casings")
	var overflow := existing.size() - MAX_CASINGS
	if overflow <= 0:
		return
	for i in existing.size():
		if overflow <= 0:
			break
		var old = existing[i]
		if old == self or not is_instance_valid(old):
			continue
		old.queue_free()
		overflow -= 1


func _physics_process(delta: float) -> void:
	_age += delta
	if global_position.y < -30.0:
		queue_free()
		return
	if _age > LIFETIME:
		_fade_left -= delta
		var k := clampf(_fade_left / FADE_TIME, 0.0, 1.0)
		if _visual != null:
			_visual.scale = Vector3.ONE * maxf(k, 0.01)
		if _fade_left <= 0.0:
			queue_free()
		return
	if _frozen:
		return
	# Гильза успокоилась — замораживаем, чтобы не тратить физику.
	if _age > 0.2 and linear_velocity.length_squared() < 0.03 and angular_velocity.length_squared() < 0.8:
		_rest_time += delta
		if _rest_time > 0.7:
			_frozen = true
			freeze = true
	else:
		_rest_time = 0.0


func _on_body_entered(_body: Node) -> void:
	if _frozen or _bounce_count >= MAX_BOUNCE_SOUNDS:
		return
	var now := Time.get_ticks_msec()
	if now - _last_sound_ms < 30:
		return
	# Скорость в момент после удара: чем сильнее удар, тем громче звон.
	var speed := linear_velocity.length()
	if speed < 0.3:
		return
	_last_sound_ms = now
	_bounce_count += 1
	if _sound_fx == null or _audio == null:
		return
	var key := "casing_hull_%d" % (randi() % 3) if shell_type == "shotgun" else "casing_brass_%d" % (randi() % 3)
	var stream: AudioStream = _sound_fx.get_stream_by_name(key)
	if stream == null:
		return
	var base_pitch := 1.0
	if _sound_fx.has_method("get_stream_pitch"):
		base_pitch = float(_sound_fx.get_stream_pitch(key))
	_audio.stream = stream
	# Один сэмпл — это уже целая запись падения гильзы на бетон (несколько отскоков).
	_audio.volume_db = clampf(linear_to_db(maxf(speed, 0.1)) - 5.0, -20.0, 0.0)
	_audio.pitch_scale = base_pitch * randf_range(0.96, 1.05)
	_audio.play()


# ---------------------------------------------------------------------------
# Процедурная модель гильзы (ось цилиндра — локальная X)
# ---------------------------------------------------------------------------

func _build_casing() -> void:
	var spec: Dictionary = TYPE_SPECS.get(shell_type, TYPE_SPECS["rifle"])
	var radius: float = float(spec.get("radius", 0.005))
	var length: float = float(spec.get("length", 0.03))
	var is_hull: bool = bool(spec.get("hull", false))

	mass = 0.009 if is_hull else clampf(length * 0.18, 0.003, 0.012)
	collision_layer = 0
	collision_mask = 1
	contact_monitor = true
	max_contacts_reported = 2
	continuous_cd = true
	can_sleep = true
	linear_damp = 0.15
	angular_damp = 0.5
	var physics := PhysicsMaterial.new()
	physics.bounce = 0.21 if is_hull else 0.39
	physics.friction = 0.63 if is_hull else 0.42
	physics_material_override = physics

	# Коллизия — цилиндр вдоль локальной оси X.
	var shape_node := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = length
	shape_node.shape = shape
	shape_node.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	add_child(shape_node)

	# Визуал: дочерний узел повёрнут так, чтобы ось Y мешей легла вдоль X.
	_visual = Node3D.new()
	_visual.name = "Visual"
	_visual.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	add_child(_visual)

	var brass := _make_material(Color(0.82, 0.66, 0.3), 0.85, 0.3)
	if is_hull:
		var hull := _make_material(Color(0.55, 0.07, 0.07), 0.0, 0.65)
		var base_len := 0.014
		var hull_len := maxf(length - base_len, 0.01)
		_add_cylinder("Hull", radius, hull_len, Vector3(0.0, base_len * 0.5 + hull_len * 0.5 - length * 0.5, 0.0), hull)
		_add_cylinder("Base", radius * 1.04, base_len, Vector3(0.0, -length * 0.5 + base_len * 0.5, 0.0), brass)
	else:
		_add_cylinder("Body", radius, length, Vector3.ZERO, brass)
		_add_cylinder("Rim", radius * 1.12, length * 0.14, Vector3(0.0, -length * 0.5 + length * 0.07, 0.0), brass)


func _add_cylinder(node_name: String, radius: float, height: float, pos: Vector3, material: Material) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 1
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = pos
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual.add_child(instance)


func _make_material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material
