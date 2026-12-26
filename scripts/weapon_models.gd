extends RefCounted

## Процедурные низкополигональные модели оружия в стиле PS1 (без внешних ассетов).
## Строятся в локальном пространстве WeaponRig: -Z — вперёд (ствол), +Y — вверх.
## Общая красная точка коллиматора (RedDotMesh в player.tscn) остаётся на
## фиксированной позиции (0, 0.1, -0.025), поэтому у каждой модели есть
## прицельная рамка/оптика вокруг неё, а Muzzle/LaserOrigin/Flashlight
## переставляются под длину конкретного ствола.

const SPECS := {
	"pistol": {
		"muzzle": Vector3(0.0, -0.002, -0.285),
		"laser_origin": Vector3(-0.024, 0.012, -0.25),
		"flashlight": Vector3(0.024, 0.024, -0.25),
	},
	"smg": {
		"muzzle": Vector3(0.0, 0.005, -0.40),
		"laser_origin": Vector3(-0.042, 0.016, -0.305),
		"flashlight": Vector3(0.04, 0.03, -0.305),
	},
	"shotgun": {
		"muzzle": Vector3(0.0, 0.015, -0.652),
		"laser_origin": Vector3(-0.04, 0.015, -0.332),
		"flashlight": Vector3(0.04, 0.02, -0.34),
	},
	"rifle": {
		"muzzle": Vector3(0.0, 0.015, -0.545),
		"laser_origin": Vector3(-0.045, 0.02, -0.36),
		"flashlight": Vector3(0.04, 0.035, -0.37),
	},
	"sniper": {
		"muzzle": Vector3(0.0, 0.015, -0.76),
		"laser_origin": Vector3(-0.045, 0.012, -0.62),
		"flashlight": Vector3(0.045, 0.012, -0.62),
	},
}


static func get_spec(weapon_id: String) -> Dictionary:
	if SPECS.has(weapon_id):
		return SPECS[weapon_id]
	return SPECS["rifle"]


static func build(weapon_id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Model_" + weapon_id
	var m := _make_materials()
	match weapon_id:
		"pistol":
			_build_pistol(root, m)
		"smg":
			_build_smg(root, m)
		"shotgun":
			_build_shotgun(root, m)
		"sniper":
			_build_sniper(root, m)
		_:
			_build_rifle(root, m)
	return root


static func _make_materials() -> Dictionary:
	return {
		"metal": _mat(Color(0.12, 0.125, 0.135), 0.6, 0.42),
		"polymer": _mat(Color(0.11, 0.11, 0.115), 0.0, 0.7),
		"wood": _mat(Color(0.38, 0.31, 0.2), 0.1, 0.7),
		"steel": _mat(Color(0.24, 0.25, 0.26), 0.65, 0.35),
		"glove": _mat(Color(0.09, 0.085, 0.08), 0.0, 0.8),
		"sleeve": _mat(Color(0.21, 0.22, 0.18), 0.0, 0.9),
		"brass": _mat(Color(0.52, 0.16, 0.09), 0.3, 0.55),
	}


static func _mat(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material


static func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, material: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _add_cyl(parent: Node3D, node_name: String, radius: float, height: float, pos: Vector3, material: Material, rot_deg: Vector3 = Vector3(90.0, 0.0, 0.0), segments: int = 12, top_radius: float = -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Прицельная рамка вокруг общей красной точки (0, 0.1, -0.025): база, две
## стойки и верхняя планка. Точка остаётся видимой со стороны камеры (+Z).
static func _add_sight(parent: Node3D, m: Dictionary) -> void:
	_add_box(parent, "SightBase", Vector3(0.036, 0.024, 0.11), Vector3(0.0, 0.048, -0.025), m["metal"])
	_add_box(parent, "SightPostL", Vector3(0.006, 0.05, 0.035), Vector3(-0.023, 0.085, -0.025), m["polymer"])
	_add_box(parent, "SightPostR", Vector3(0.006, 0.05, 0.035), Vector3(0.023, 0.085, -0.025), m["polymer"])
	_add_box(parent, "SightTop", Vector3(0.05, 0.006, 0.035), Vector3(0.0, 0.112, -0.025), m["polymer"])


static func _add_glove(parent: Node3D, node_name: String, pos: Vector3, rot_deg: Vector3, m: Dictionary) -> void:
	_add_box(parent, node_name, Vector3(0.075, 0.085, 0.11), pos, m["glove"], rot_deg)


## Рукав-капсула от кисти к локтю (direction_offset задаёт направление и длину).
static func _add_forearm(parent: Node3D, node_name: String, hand_pos: Vector3, elbow_offset: Vector3, m: Dictionary) -> void:
	var dir := elbow_offset.normalized()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.045
	mesh.height = 0.42
	mesh.radial_segments = 12
	mesh.rings = 4
	mesh.material = m["sleeve"]
	mi.mesh = mesh
	mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, dir)), hand_pos + dir * 0.18)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


# ---------------------------------------------------------------------------
# Модели
# ---------------------------------------------------------------------------

## Пистолет P-9: компактный затвор, короткий ствол, хват двумя руками.
static func _build_pistol(root: Node3D, m: Dictionary) -> void:
	_add_box(root, "Slide", Vector3(0.046, 0.05, 0.215), Vector3(0.0, 0.0, -0.115), m["steel"])
	_add_box(root, "SlideRail", Vector3(0.03, 0.012, 0.19), Vector3(0.0, 0.028, -0.115), m["metal"])
	_add_box(root, "Frame", Vector3(0.04, 0.034, 0.18), Vector3(0.0, -0.043, -0.095), m["polymer"])
	_add_cyl(root, "Barrel", 0.011, 0.07, Vector3(0.0, -0.002, -0.245), m["metal"])
	_add_box(root, "MuzzleCrown", Vector3(0.03, 0.032, 0.02), Vector3(0.0, -0.002, -0.272), m["metal"])
	for i in 3:
		_add_box(root, "Serration%d" % i, Vector3(0.049, 0.043, 0.008), Vector3(0.0, 0.0, -0.025 - i * 0.016), m["metal"])
	_add_box(root, "TriggerGuard", Vector3(0.016, 0.012, 0.06), Vector3(0.0, -0.075, -0.03), m["polymer"])
	_add_box(root, "Trigger", Vector3(0.01, 0.028, 0.012), Vector3(0.0, -0.06, -0.02), m["metal"], Vector3(12.0, 0.0, 0.0))
	_add_box(root, "Grip", Vector3(0.042, 0.135, 0.07), Vector3(0.0, -0.12, 0.0), m["polymer"], Vector3(-12.0, 0.0, 0.0))
	_add_box(root, "MagBase", Vector3(0.05, 0.018, 0.085), Vector3(0.0, -0.19, 0.02), m["metal"], Vector3(-12.0, 0.0, 0.0))
	_add_box(root, "UnderRail", Vector3(0.028, 0.016, 0.075), Vector3(0.0, -0.048, -0.2), m["metal"])
	_add_sight(root, m)
	_add_glove(root, "RightHand", Vector3(0.008, -0.115, 0.015), Vector3(-12.0, 0.0, 0.0), m)
	_add_forearm(root, "RightForearm", Vector3(0.008, -0.125, 0.04), Vector3(0.13, -0.26, 0.34), m)
	_add_glove(root, "LeftHand", Vector3(-0.012, -0.125, -0.005), Vector3(-10.0, 0.0, 8.0), m)
	_add_forearm(root, "LeftForearm", Vector3(-0.02, -0.135, 0.02), Vector3(-0.12, -0.28, 0.32), m)


## ПП «Вектор»: короткий корпус, глушитель, магазин впереди спусковой скобы,
## складной рамочный приклад.
static func _build_smg(root: Node3D, m: Dictionary) -> void:
	_add_box(root, "Receiver", Vector3(0.066, 0.088, 0.25), Vector3(0.0, -0.008, -0.07), m["polymer"])
	_add_box(root, "Upper", Vector3(0.05, 0.03, 0.22), Vector3(0.0, 0.045, -0.07), m["metal"])
	_add_box(root, "Handguard", Vector3(0.052, 0.062, 0.15), Vector3(0.0, -0.02, -0.23), m["polymer"])
	_add_cyl(root, "Barrel", 0.011, 0.12, Vector3(0.0, 0.005, -0.31), m["metal"])
	_add_cyl(root, "Suppressor", 0.022, 0.13, Vector3(0.0, 0.005, -0.325), m["metal"], Vector3(90.0, 0.0, 0.0), 14)
	_add_cyl(root, "SuppressorTip", 0.017, 0.02, Vector3(0.0, 0.005, -0.39), m["steel"])
	_add_box(root, "Grip", Vector3(0.05, 0.115, 0.062), Vector3(0.0, -0.115, 0.05), m["polymer"], Vector3(-15.0, 0.0, 0.0))
	_add_box(root, "Magazine", Vector3(0.04, 0.18, 0.06), Vector3(0.0, -0.165, -0.10), m["metal"], Vector3(8.0, 0.0, 0.0))
	_add_box(root, "TriggerGuard", Vector3(0.015, 0.012, 0.06), Vector3(0.0, -0.08, -0.005), m["polymer"])
	_add_box(root, "StockRodTop", Vector3(0.022, 0.02, 0.20), Vector3(0.0, 0.01, 0.16), m["metal"])
	_add_box(root, "StockRodBottom", Vector3(0.018, 0.016, 0.18), Vector3(0.0, -0.045, 0.15), m["metal"])
	_add_box(root, "ButtPad", Vector3(0.042, 0.12, 0.022), Vector3(0.0, -0.04, 0.265), m["polymer"], Vector3(-6.0, 0.0, 0.0))
	_add_box(root, "LaserModule", Vector3(0.026, 0.026, 0.07), Vector3(-0.042, 0.016, -0.27), m["metal"])
	_add_box(root, "LightModule", Vector3(0.026, 0.026, 0.07), Vector3(0.04, 0.03, -0.27), m["metal"])
	_add_sight(root, m)
	_add_glove(root, "RightHand", Vector3(0.005, -0.115, 0.06), Vector3(-14.0, 0.0, 0.0), m)
	_add_forearm(root, "RightForearm", Vector3(0.005, -0.12, 0.085), Vector3(0.125, -0.255, 0.335), m)
	_add_glove(root, "LeftHand", Vector3(-0.015, -0.065, -0.225), Vector3(0.0, 0.0, 6.0), m)
	_add_forearm(root, "LeftForearm", Vector3(-0.015, -0.07, -0.2), Vector3(-0.10, -0.30, 0.285), m)


## Дробовик «Кулак»: длинный ствол, подствольный магазин, деревянный цевьё-помпа
## и приклад, патроны на боку ствольной коробки.
static func _build_shotgun(root: Node3D, m: Dictionary) -> void:
	_add_box(root, "Receiver", Vector3(0.07, 0.09, 0.26), Vector3(0.0, -0.012, -0.02), m["metal"])
	_add_box(root, "ReceiverTop", Vector3(0.052, 0.018, 0.24), Vector3(0.0, 0.04, -0.02), m["metal"])
	_add_cyl(root, "Barrel", 0.019, 0.46, Vector3(0.0, 0.015, -0.42), m["metal"], Vector3(90.0, 0.0, 0.0), 14)
	_add_cyl(root, "BarrelBand", 0.023, 0.025, Vector3(0.0, 0.015, -0.36), m["steel"])
	_add_cyl(root, "MagTube", 0.0155, 0.38, Vector3(0.0, -0.03, -0.38), m["metal"])
	_add_box(root, "Pump", Vector3(0.06, 0.06, 0.18), Vector3(0.0, -0.028, -0.34), m["wood"])
	_add_box(root, "PumpRingFront", Vector3(0.066, 0.066, 0.015), Vector3(0.0, -0.028, -0.425), m["steel"])
	_add_box(root, "TriggerGuard", Vector3(0.016, 0.012, 0.07), Vector3(0.0, -0.08, -0.02), m["polymer"])
	_add_box(root, "Grip", Vector3(0.05, 0.11, 0.062), Vector3(0.0, -0.11, 0.075), m["polymer"], Vector3(-15.0, 0.0, 0.0))
	_add_box(root, "StockCombo", Vector3(0.05, 0.06, 0.12), Vector3(0.0, -0.005, 0.11), m["wood"], Vector3(-8.0, 0.0, 0.0))
	_add_box(root, "Stock", Vector3(0.055, 0.085, 0.24), Vector3(0.0, -0.045, 0.22), m["wood"], Vector3(-8.0, 0.0, 0.0))
	_add_box(root, "ButtPad", Vector3(0.058, 0.115, 0.022), Vector3(0.0, -0.075, 0.345), m["polymer"], Vector3(-8.0, 0.0, 0.0))
	for i in 3:
		_add_cyl(root, "Shell%d" % i, 0.009, 0.048, Vector3(-0.043, -0.03, -0.02 - i * 0.022), m["brass"], Vector3.ZERO, 8)
	_add_box(root, "LaserModule", Vector3(0.026, 0.026, 0.06), Vector3(-0.04, 0.015, -0.30), m["metal"])
	_add_box(root, "LightModule", Vector3(0.03, 0.03, 0.075), Vector3(0.04, 0.02, -0.30), m["metal"])
	_add_sight(root, m)
	_add_glove(root, "RightHand", Vector3(0.005, -0.115, 0.085), Vector3(-14.0, 0.0, 0.0), m)
	_add_forearm(root, "RightForearm", Vector3(0.005, -0.12, 0.11), Vector3(0.125, -0.255, 0.335), m)
	_add_glove(root, "LeftHand", Vector3(-0.015, -0.055, -0.34), Vector3(0.0, 0.0, 5.0), m)
	_add_forearm(root, "LeftForearm", Vector3(-0.015, -0.06, -0.31), Vector3(-0.10, -0.30, 0.285), m)


## Винтовка АК: исходный облик (деревянное цевьё и приклад, изогнутый магазин).
static func _build_rifle(root: Node3D, m: Dictionary) -> void:
	_add_box(root, "Receiver", Vector3(0.075, 0.1, 0.28), Vector3(0.0, -0.012, -0.02), m["metal"])
	_add_box(root, "ReceiverTop", Vector3(0.05, 0.018, 0.2), Vector3(0.0, 0.042, -0.03), m["metal"])
	_add_box(root, "Handguard", Vector3(0.062, 0.075, 0.24), Vector3(0.0, -0.004, -0.275), m["wood"])
	_add_cyl(root, "GasTube", 0.012, 0.2, Vector3(0.0, 0.04, -0.29), m["metal"])
	_add_box(root, "GasBlock", Vector3(0.036, 0.05, 0.035), Vector3(0.0, 0.03, -0.42), m["metal"])
	_add_cyl(root, "Barrel", 0.013, 0.19, Vector3(0.0, 0.015, -0.45), m["metal"])
	_add_cyl(root, "MuzzleBrake", 0.018, 0.05, Vector3(0.0, 0.015, -0.525), m["steel"])
	_add_box(root, "Stock", Vector3(0.055, 0.085, 0.2), Vector3(0.0, -0.025, 0.2), m["wood"])
	_add_box(root, "ButtPlate", Vector3(0.06, 0.11, 0.02), Vector3(0.0, -0.03, 0.31), m["polymer"])
	_add_box(root, "Grip", Vector3(0.05, 0.12, 0.062), Vector3(0.0, -0.115, 0.075), m["polymer"], Vector3(-15.0, 0.0, 0.0))
	_add_box(root, "Magazine", Vector3(0.045, 0.14, 0.075), Vector3(0.0, -0.135, -0.08), m["metal"], Vector3(8.0, 0.0, 0.0))
	_add_box(root, "MagazineLower", Vector3(0.043, 0.075, 0.068), Vector3(0.0, -0.225, -0.095), m["metal"], Vector3(22.0, 0.0, 0.0))
	_add_box(root, "TriggerGuard", Vector3(0.016, 0.012, 0.07), Vector3(0.0, -0.082, 0.0), m["polymer"])
	_add_box(root, "Foregrip", Vector3(0.04, 0.07, 0.1), Vector3(0.0, -0.078, -0.28), m["polymer"])
	_add_box(root, "LaserModule", Vector3(0.03, 0.03, 0.085), Vector3(-0.045, 0.02, -0.31), m["metal"])
	_add_box(root, "LightModule", Vector3(0.03, 0.03, 0.085), Vector3(0.04, 0.035, -0.33), m["metal"])
	_add_sight(root, m)
	_add_glove(root, "RightHand", Vector3(0.005, -0.115, 0.085), Vector3(-14.0, 0.0, 0.0), m)
	_add_forearm(root, "RightForearm", Vector3(0.005, -0.12, 0.11), Vector3(0.125, -0.255, 0.335), m)
	_add_glove(root, "LeftHand", Vector3(-0.015, -0.06, -0.275), Vector3(0.0, 0.0, 0.0), m)
	_add_forearm(root, "LeftForearm", Vector3(-0.015, -0.065, -0.245), Vector3(-0.10, -0.30, 0.285), m)


## Снайперка СВ: тяжёлый длинный ствол с тормозом, деревянный приклад,
## открытая оптика (полый квадратный кожух вокруг красной точки), затвор, сошки.
static func _build_sniper(root: Node3D, m: Dictionary) -> void:
	_add_box(root, "Receiver", Vector3(0.06, 0.085, 0.32), Vector3(0.0, -0.012, -0.02), m["metal"])
	_add_box(root, "ReceiverTop", Vector3(0.042, 0.018, 0.30), Vector3(0.0, 0.038, -0.02), m["metal"])
	_add_cyl(root, "Barrel", 0.014, 0.48, Vector3(0.0, 0.015, -0.50), m["metal"])
	_add_cyl(root, "MuzzleBrake", 0.022, 0.07, Vector3(0.0, 0.015, -0.725), m["steel"])
	_add_box(root, "ForeEnd", Vector3(0.055, 0.05, 0.28), Vector3(0.0, -0.028, -0.30), m["wood"])
	_add_box(root, "ForeEndTip", Vector3(0.05, 0.036, 0.05), Vector3(0.0, -0.026, -0.46), m["wood"])
	_add_box(root, "Magazine", Vector3(0.05, 0.085, 0.09), Vector3(0.0, -0.095, -0.08), m["metal"])
	_add_box(root, "TriggerGuard", Vector3(0.016, 0.012, 0.07), Vector3(0.0, -0.085, 0.02), m["polymer"])
	_add_box(root, "GripWrist", Vector3(0.05, 0.07, 0.14), Vector3(0.0, -0.06, 0.11), m["wood"], Vector3(-7.0, 0.0, 0.0))
	_add_box(root, "Stock", Vector3(0.05, 0.08, 0.26), Vector3(0.0, -0.03, 0.25), m["wood"], Vector3(-6.0, 0.0, 0.0))
	_add_box(root, "CheekRest", Vector3(0.045, 0.032, 0.13), Vector3(0.0, 0.02, 0.2), m["wood"])
	_add_box(root, "ButtPad", Vector3(0.055, 0.125, 0.022), Vector3(0.0, -0.055, 0.385), m["polymer"], Vector3(-6.0, 0.0, 0.0))
	_add_box(root, "BoltHandle", Vector3(0.055, 0.012, 0.014), Vector3(0.045, 0.015, 0.03), m["steel"])
	_add_box(root, "BoltKnob", Vector3(0.022, 0.022, 0.022), Vector3(0.075, 0.005, 0.03), m["steel"])
	_add_cyl(root, "BipodLegL", 0.007, 0.22, Vector3(-0.02, -0.05, -0.50), m["metal"], Vector3(70.0, 0.0, -12.0), 8)
	_add_cyl(root, "BipodLegR", 0.007, 0.22, Vector3(0.02, -0.05, -0.50), m["metal"], Vector3(70.0, 0.0, 12.0), 8)
	# Полый квадратный кожух оптики вокруг красной точки (0, 0.1, -0.025).
	_add_box(root, "ScopeTop", Vector3(0.072, 0.012, 0.26), Vector3(0.0, 0.136, -0.04), m["steel"])
	_add_box(root, "ScopeBottom", Vector3(0.072, 0.012, 0.26), Vector3(0.0, 0.064, -0.04), m["steel"])
	_add_box(root, "ScopeLeft", Vector3(0.012, 0.072, 0.26), Vector3(-0.036, 0.1, -0.04), m["steel"])
	_add_box(root, "ScopeRight", Vector3(0.012, 0.072, 0.26), Vector3(0.036, 0.1, -0.04), m["steel"])
	_add_box(root, "ScopeFrontTop", Vector3(0.09, 0.014, 0.06), Vector3(0.0, 0.15, -0.19), m["metal"])
	_add_box(root, "ScopeFrontBottom", Vector3(0.09, 0.014, 0.06), Vector3(0.0, 0.05, -0.19), m["metal"])
	_add_box(root, "ScopeFrontLeft", Vector3(0.014, 0.1, 0.06), Vector3(-0.045, 0.1, -0.19), m["metal"])
	_add_box(root, "ScopeFrontRight", Vector3(0.014, 0.1, 0.06), Vector3(0.045, 0.1, -0.19), m["metal"])
	_add_box(root, "ScopeMountRear", Vector3(0.05, 0.045, 0.03), Vector3(0.0, 0.06, 0.03), m["metal"])
	_add_box(root, "ScopeMountFront", Vector3(0.05, 0.045, 0.03), Vector3(0.0, 0.06, -0.10), m["metal"])
	_add_box(root, "LaserModule", Vector3(0.026, 0.026, 0.07), Vector3(-0.045, 0.012, -0.585), m["metal"])
	_add_box(root, "LightModule", Vector3(0.026, 0.026, 0.07), Vector3(0.045, 0.012, -0.585), m["metal"])
	_add_glove(root, "RightHand", Vector3(0.005, -0.115, 0.10), Vector3(-14.0, 0.0, 0.0), m)
	_add_forearm(root, "RightForearm", Vector3(0.005, -0.12, 0.125), Vector3(0.125, -0.255, 0.335), m)
	_add_glove(root, "LeftHand", Vector3(-0.015, -0.055, -0.30), Vector3(0.0, 0.0, 5.0), m)
	_add_forearm(root, "LeftForearm", Vector3(-0.015, -0.06, -0.27), Vector3(-0.10, -0.30, 0.285), m)
