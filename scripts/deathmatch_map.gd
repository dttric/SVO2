extends Node3D

## Карта для дезматча: компактная тёмная арена 26×26 м в стиле PS1.
## Строится кодом из статических боксов/цилиндров (пол, стены, укрытия,
## центральная платформа, ящики, бочки, светильники). Точки респавна — в
## scripts/deathmatch_rules.gd (SPAWN_POINTS).

const FLOOR_SHADER := preload("res://shaders/floor_grid.gdshader")
const WALL_SHADER := preload("res://shaders/wall_grime.gdshader")

var _built: bool = false
var _floor_mat: ShaderMaterial
var _wall_mat: ShaderMaterial
var _concrete: StandardMaterial3D
var _metal: StandardMaterial3D
var _crate: StandardMaterial3D
var _barrel: StandardMaterial3D
var _lamp: StandardMaterial3D


func _ready() -> void:
	if not _built:
		_build()


func _build() -> void:
	_built = true
	_floor_mat = ShaderMaterial.new()
	_floor_mat.shader = FLOOR_SHADER
	_wall_mat = ShaderMaterial.new()
	_wall_mat.shader = WALL_SHADER
	_concrete = _make_material(Color(0.23, 0.23, 0.22), 0.93)
	_metal = _make_material(Color(0.12, 0.13, 0.14), 0.55, 0.5)
	_crate = _make_material(Color(0.28, 0.2, 0.12), 0.88)
	_barrel = _make_material(Color(0.16, 0.19, 0.15), 0.6, 0.35)
	_lamp = _make_material(Color(0.3, 0.27, 0.21), 0.6)
	_lamp.emission_enabled = true
	_lamp.emission = Color(1.0, 0.84, 0.62)
	_lamp.emission_energy_multiplier = 1.6

	# Пол и периметр.
	_add_box("Floor", Vector3(26.0, 0.5, 26.0), Vector3(0.0, -0.25, 0.0), _floor_mat)
	_add_box("WallNorth", Vector3(26.5, 5.0, 0.5), Vector3(0.0, 2.5, -13.25), _wall_mat)
	_add_box("WallSouth", Vector3(26.5, 5.0, 0.5), Vector3(0.0, 2.5, 13.25), _wall_mat)
	_add_box("WallWest", Vector3(0.5, 5.0, 26.5), Vector3(-13.25, 2.5, 0.0), _wall_mat)
	_add_box("WallEast", Vector3(0.5, 5.0, 26.5), Vector3(13.25, 2.5, 0.0), _wall_mat)

	# Центральная платформа (высота 0.9 м — запрыгивается) с укрытием сверху.
	_add_box("CenterPlatform", Vector3(5.0, 0.9, 5.0), Vector3(0.0, 0.45, 0.0), _metal)
	_add_box("CenterCover", Vector3(2.4, 0.7, 0.5), Vector3(0.0, 1.25, 0.0), _concrete)

	# Укрытия по углам и сторонам (образуют коридоры и линии обзора).
	_add_box("CoverNW", Vector3(5.5, 2.0, 0.5), Vector3(-5.2, 1.0, 6.0), _concrete)
	_add_box("CoverNW2", Vector3(0.5, 2.0, 4.0), Vector3(-8.0, 1.0, 4.2), _concrete)
	_add_box("CoverSE", Vector3(5.5, 2.0, 0.5), Vector3(5.2, 1.0, -6.0), _concrete)
	_add_box("CoverSE2", Vector3(0.5, 2.0, 4.0), Vector3(8.0, 1.0, -4.2), _concrete)
	_add_box("CoverSW", Vector3(4.0, 1.2, 0.5), Vector3(-5.0, 0.6, -6.2), _concrete)
	_add_box("CoverNE", Vector3(4.0, 1.2, 0.5), Vector3(5.0, 0.6, 6.2), _concrete)
	_add_box("CoverWest", Vector3(0.5, 1.4, 4.0), Vector3(-10.0, 0.7, 0.0), _concrete)
	_add_box("CoverEast", Vector3(0.5, 1.4, 4.0), Vector3(10.0, 0.7, 0.0), _concrete)
	_add_box("CoverNorth", Vector3(3.2, 1.3, 0.5), Vector3(0.0, 0.65, -9.0), _concrete)
	_add_box("CoverSouth", Vector3(3.2, 1.3, 0.5), Vector3(0.0, 0.65, 9.0), _concrete)

	# Ящики (в т.ч. штабеля).
	_add_box("CrateN1", Vector3(1.2, 1.2, 1.2), Vector3(-2.6, 0.6, 8.8), _crate)
	_add_box("CrateN2", Vector3(1.2, 1.2, 1.2), Vector3(-2.6, 1.8, 8.8), _crate)
	_add_box("CrateS1", Vector3(1.2, 1.2, 1.2), Vector3(2.6, 0.6, -8.8), _crate)
	_add_box("CrateS2", Vector3(1.2, 1.2, 1.2), Vector3(2.6, 1.8, -8.8), _crate)
	_add_box("CrateW", Vector3(1.2, 1.2, 1.2), Vector3(-10.7, 0.6, 2.9), _crate)
	_add_box("CrateE", Vector3(1.2, 1.2, 1.2), Vector3(10.7, 0.6, -2.9), _crate)
	_add_box("CrateCenterW", Vector3(1.2, 1.2, 1.2), Vector3(-4.1, 0.6, -3.4), _crate)
	_add_box("CrateCenterE", Vector3(1.2, 1.2, 1.2), Vector3(4.1, 0.6, 3.4), _crate)

	# Бочки.
	_add_barrel("Barrel1", Vector3(3.4, 0.525, 10.5))
	_add_barrel("Barrel2", Vector3(4.05, 0.525, 10.8))
	_add_barrel("Barrel3", Vector3(-3.4, 0.525, -10.5))
	_add_barrel("Barrel4", Vector3(-4.05, 0.525, -10.8))

	# Светящиеся потолочные светильники (декор).
	for lamp_pos in [
		Vector3(-6.5, 4.75, 7.0), Vector3(6.5, 4.75, 7.0),
		Vector3(-6.5, 4.75, -3.0), Vector3(6.5, 4.75, -3.0),
		Vector3(-6.5, 4.75, -9.0), Vector3(6.5, 4.75, -9.0),
	]:
		var fixture := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(5.0, 0.07, 0.2)
		box.material = _lamp
		fixture.mesh = box
		fixture.position = lamp_pos
		fixture.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fixture)


func _make_material(color: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


func _add_box(node_name: String, size: Vector3, pos: Vector3, material: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = pos
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	shape_node.shape = shape
	body.add_child(shape_node)
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	mesh_instance.mesh = mesh
	body.add_child(mesh_instance)
	add_child(body)
	return body


func _add_barrel(node_name: String, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = pos
	var shape_node := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.36
	shape.height = 1.05
	shape_node.shape = shape
	body.add_child(shape_node)
	var mesh_instance := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.36
	mesh.bottom_radius = 0.36
	mesh.height = 1.05
	mesh.radial_segments = 20
	mesh.material = _barrel
	mesh_instance.mesh = mesh
	body.add_child(mesh_instance)
	add_child(body)
	return body
