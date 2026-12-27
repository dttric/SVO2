extends RefCounted

const MARK_LIMIT := 96
static var mark_material: StandardMaterial3D
static var cloud_material: StandardMaterial3D


static func radial(smoke: bool) -> StandardMaterial3D:
	var texture := GradientTexture2D.new()
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.99, 0.5)
	texture.gradient = Gradient.new()
	if smoke:
		texture.gradient.colors = PackedColorArray([Color(1,1,1,0.42), Color(1,1,1,0)])
	else:
		texture.gradient.offsets = PackedFloat32Array([0.0,0.30,0.43,0.60,1.0])
		texture.gradient.colors = PackedColorArray([Color.BLACK,Color("100e0b"),Color("65584b"),Color("37312aaf"),Color.TRANSPARENT])
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = texture
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	if smoke:
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


static func puff(scene: Node, pos: Vector3, direction: Vector3, kind: String) -> void:
	if scene == null:
		return
	var sparks := kind == "metal"
	var gas := kind == "gas"
	var cloud := CPUParticles3D.new()
	cloud.emitting = false
	cloud.one_shot = true
	cloud.amount = 7 if sparks else 5
	cloud.lifetime = 0.23 if sparks else (0.53 if gas else 0.36)
	cloud.explosiveness = 0.94
	cloud.direction = direction
	cloud.spread = 58.0 if not gas else 18.0
	cloud.initial_velocity_min = 1.8 if sparks else 0.26
	cloud.initial_velocity_max = 4.7 if sparks else 1.25
	cloud.gravity = Vector3.DOWN * (9.8 if sparks else (-0.9 if gas else 1.3))
	cloud.scale_amount_min = 0.52
	cloud.scale_amount_max = 1.26
	var fade := Gradient.new()
	var tint := Color("bd9569") if kind == "wood" else Color("aba69e")
	if sparks:
		tint = Color(1,0.56,0.17)
	fade.colors = PackedColorArray([tint, Color(tint,0)])
	cloud.color_ramp = fade
	var mesh := QuadMesh.new()
	if not cloud_material:
		cloud_material = radial(true)
	if sparks:
		mesh.size = Vector2(0.014,0.063)
		cloud.particle_flag_align_y = true
		var hot := cloud_material.duplicate() as StandardMaterial3D
		hot.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
		hot.cull_mode = BaseMaterial3D.CULL_DISABLED
		hot.albedo_color = Color(5,2,0.4)
		mesh.material = hot
	else:
		mesh.size = Vector2.ONE * (0.19 if gas else 0.14)
		mesh.material = cloud_material
		var expansion := Curve.new()
		expansion.add_point(Vector2(0,0.15))
		expansion.add_point(Vector2(1,1))
		cloud.scale_amount_curve = expansion
	cloud.mesh = mesh
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.add_child(cloud)
	cloud.global_position = pos
	cloud.finished.connect(cloud.queue_free)
	cloud.emitting = true


static func strike(hit: Dictionary, sound: Node, loud: bool) -> void:
	var body := hit.collider as StaticBody3D
	var normal: Vector3 = hit.normal
	if not body or normal.is_zero_approx():
		return
	var target := body.has_method("take_damage")
	var kind := "metal" if target else str(body.get_meta("surface", "concrete"))
	var point: Vector3 = hit.position + normal * 0.003
	if loud:
		puff(body.get_tree().current_scene, point, normal, kind)
		if sound:
			sound.play_3d_named("hit_" + kind, point, -4.5, randf_range(0.88,1.12), 5.0, 55.0)
	if target:
		return
	var marks := body.get_tree().get_nodes_in_group("strike_marks")
	if marks.size() >= MARK_LIMIT:
		marks.front().free()
	var mark := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * randf_range(0.058,0.09)
	if not mark_material:
		mark_material = radial(false)
	quad.material = mark_material
	mark.mesh = quad
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mark)
	mark.add_to_group("strike_marks")
	mark.global_transform = Transform3D(Basis(Quaternion(Vector3.BACK,normal)), point)

