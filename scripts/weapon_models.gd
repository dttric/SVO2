extends RefCounted

## Низкополигональные модели оружия из models/*.glb.
## Строятся в локальном пространстве WeaponRig: -Z — вперёд (ствол), +Y — вверх.
## Центр линзы коллиматора остаётся на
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

const MODELS := {
	"pistol": preload("res://models/pistol.glb"),
	"smg": preload("res://models/smg.glb"),
	"shotgun": preload("res://models/shotgun.glb"),
	"rifle": preload("res://models/rifle.glb"),
	"sniper": preload("res://models/sniper.glb"),
}
const OPERATOR := preload("res://models/operator.glb")


const RAIDER := preload("res://models/raider.glb")
const REFLEX := preload("res://shaders/reflex.gdshader")


static func avatar(peer_id: int) -> PackedScene:
	return OPERATOR if peer_id % 2 != 0 else RAIDER


static func add_glass(model: Node3D, id: String) -> void:
	var lens := MeshInstance3D.new()
	lens.name = "OpticalGlass"
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * (0.066 if id == "sniper" else 0.047)
	lens.position = Vector3(0, 0.1, 0.052 if id == "sniper" else -0.022)
	var glass := ShaderMaterial.new()
	glass.shader = REFLEX
	var muzzle: Vector3 = get_spec(id).muzzle
	glass.set_shader_parameter("zero_point", muzzle + Vector3.FORWARD * 30.0 - lens.position)
	quad.material = glass
	lens.mesh = quad
	model.add_child(lens)


static func build(weapon_id: String, first_person := true, peer_id := 1) -> Node3D:
	var scene: PackedScene = MODELS.get(weapon_id, MODELS.rifle)
	var model := scene.instantiate() as Node3D
	preload("res://scripts/facility.gd").dress(model)
	model.name = "Model_" + weapon_id
	model.set_meta("weapon", weapon_id)
	for hand in [model.get_node("Left"), model.get_node("Right")]:
		hand.set_meta("rest", hand.position)
	if first_person:
		# У снайперки настоящая оптика-труба без коллиматорной красной точки.
		if weapon_id != "sniper":
			add_glass(model, weapon_id)
		var body := avatar(peer_id).instantiate()
		preload("res://scripts/facility.gd").dress(body)
		for side in ["Left", "Right"]:
			var sleeve := body.get_node("Sleeve").duplicate()
			sleeve.name = side + "Sleeve"
			model.add_child(sleeve)
		body.free()
		for mesh in model.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pose(model, 0.0, 0, 10.0)
	return model


# Limb meshes run along local Z and have a nominal length of 329 mm.
static func limb(mesh: Node3D, start: Vector3, end: Vector3, width := 1.0) -> void:
	var axis := end - start
	var basis := Basis(Quaternion(Vector3.BACK, axis.normalized()))
	mesh.transform = Transform3D(basis.scaled_local(Vector3(width, width, maxf(axis.length(), 0.01) / 0.329)), (start + end) * 0.5)


static func pulse(t: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start, peak, t) * (1.0 - smoothstep(peak, end, t))


# Normalized reload time follows the sound cues even when damage slows reloading.
static func pose(model: Node3D, t: float, rounds: int, shot_age: float, empty := false) -> void:
	var id: String = model.get_meta("weapon")
	var left := model.get_node("Left") as Node3D
	var right := model.get_node("Right") as Node3D
	var action := model.get_node("Action") as Node3D
	left.position = left.get_meta("rest")
	right.position = right.get_meta("rest")
	var travel := pulse(shot_age, 0.0, 0.026, 0.087)
	if id == "shotgun":
		travel = maxf(pulse(shot_age, 0.20, 0.37, 0.53), pulse(t, 0.69, 0.78, 0.88))
		model.get_node("Pump").position.z = travel * 0.093
		left.position.z += travel * 0.093
		var shell := model.get_node("Shell") as Node3D
		var last := 0.58 if rounds > 1 else 0.08
		var reach := smoothstep(0.0, 0.065, t) * (1.0 - smoothstep(last, last + 0.11, t))
		var push := 0.0
		for i in clampi(rounds, 1, 8):
			var beat := 0.08 + 0.50 * i / maxi(1, rounds - 1)
			push = maxf(push, pulse(t, beat - 0.06, beat, beat + 0.045))
		shell.visible = reach > 0.45 and push < 0.96
		shell.position = Vector3(-0.02, -0.126, -0.033).lerp(Vector3(0, -0.051, -0.111), push)
		left.position = left.position.lerp(shell.position + Vector3(-0.026, -0.04, 0.02), reach)
	else:
		var mag := model.get_node("Magazine") as Node3D
		var pistol := id == "pistol"
		var sniper := id == "sniper"
		var out := 0.10 if pistol else (0.03 if sniper else 0.055)
		var seat := 0.16 if sniper else 0.36
		var drop := pulse(t, out, (out + seat) * 0.5, seat)
		mag.position = Vector3(-0.075 * drop * drop, -0.32 * drop, 0.073 * drop)
		mag.rotation.z = -0.21 * drop
		var grasp := smoothstep(0.0, out, t) * (1.0 - smoothstep(seat, seat + 0.13, t))
		var grip := Vector3(-0.03, -0.19, 0.015) if pistol else Vector3(-0.032, -0.119 if sniper else -0.18, -0.10)
		left.position = left.position.lerp(mag.transform * grip, grasp)
		var rack := 0.36 if sniper else (0.62 if pistol else 0.58)
		var cycle := pulse(t, rack, rack + 0.095, rack + 0.18)
		if sniper:
			travel = pulse(shot_age, 0.14, 0.34, 0.54)
		if pistol and empty:
			travel = maxf(travel, 1.0 - smoothstep(0.75, 0.79, t))
		travel = maxf(travel, cycle)
		var reach := pulse(t, rack - 0.12, rack, rack + 0.29)
		if sniper:
			action.rotation.z = travel * 0.68
			right.position = right.position.lerp(Vector3(0.081, 0.01 + travel * 0.045, travel * 0.08), maxf(reach, pulse(shot_age, 0.02, 0.15, 0.64)))
		else:
			left.position = left.position.lerp(Vector3(-0.031, 0.008, -0.025 + travel * 0.045), reach)
	action.position.z = travel * (0.046 if id == "pistol" else 0.08)
	if model.has_node("LeftSleeve"):
		limb(model.get_node("LeftSleeve"), left.position + Vector3(-0.02, -0.046, 0.059), Vector3(-0.24, -0.33, 0.22), 0.73)
		limb(model.get_node("RightSleeve"), right.position + Vector3(0.018, -0.04, 0.057), Vector3(0.17, -0.29, 0.36), 0.73)
