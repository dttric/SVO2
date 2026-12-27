extends RefCounted

const FINISH := preload("res://shaders/finish.gdshader")
static var surfaces := {}


static func finish(color: Color, roughness: float, metallic: float, kind: int) -> ShaderMaterial:
	var key := "%s/%s/%s/%s" % [color.to_html(), roughness, metallic, kind]
	if surfaces.has(key):
		return surfaces[key]
	var material := ShaderMaterial.new()
	material.shader = FINISH
	material.set_shader_parameter("pigment", color)
	material.set_shader_parameter("metal", metallic)
	material.set_shader_parameter("rough", roughness)
	material.set_shader_parameter("surface_kind", kind)
	surfaces[key] = material
	return material


static func dress(root: Node3D) -> void:
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for index in mesh.mesh.get_surface_count():
			var base := mesh.mesh.surface_get_material(index) as StandardMaterial3D
			if base == null:
				continue
			var kind := 0
			if base.resource_name in ["Finish995332", "Finish633421"]:
				kind = 1
			elif base.roughness > 0.65:
				kind = 2
			mesh.set_surface_override_material(index, finish(base.albedo_color, base.roughness, base.metallic, kind))


static func part(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	piece.mesh = box
	piece.position = pos
	parent.add_child(piece)
	return piece


static func setup(scene: Node3D, range_map: bool) -> void:
	var steel := finish(Color("42494d"), 0.46, 0.59, 0)
	var timber := finish(Color("8e6845"), 0.81, 0.0, 1)
	var trim := finish(Color("604733"), 0.73, 0.0, 1)
	var stripe := finish(Color("b18640"), 0.61, 0.04, 0)
	var wall := ShaderMaterial.new()
	wall.shader = preload("res://shaders/wall_grime.gdshader")
	var root: Node3D = scene.get_node("Arena" if range_map else "Map")
	for body: StaticBody3D in root.find_children("*", "StaticBody3D", true, false):
		var meshes := body.find_children("*", "MeshInstance3D", true, false)
		if meshes.is_empty():
			continue
		var mesh := meshes[0] as MeshInstance3D
		var id := str(body.name)
		if id.begins_with("Crate"):
			body.set_meta("surface", "wood")
			mesh.material_override = timber
			for side in [-1, 1]:
				for offset in [-0.52, 0.52]:
					part(body, Vector3(1.23,0.115,0.04),Vector3(0,offset,side*0.605),trim)
					part(body, Vector3(0.04,0.115,1.23),Vector3(side*0.605,offset,0),trim)
					part(body, Vector3(0.078,1.23,1.25),Vector3(offset,0,0),steel)
				part(body, Vector3(1.31,0.10,0.034),Vector3(0,0,side*0.604),trim).rotation.z = 0.75
		elif id.begins_with("Barrel"):
			body.set_meta("surface", "metal")
			for h in [-0.506,-0.19,0.19,0.506]:
				var ring := MeshInstance3D.new()
				var drum := CylinderMesh.new()
				drum.top_radius = 0.373
				drum.bottom_radius = 0.373
				drum.height = 0.032
				drum.material = steel
				ring.mesh = drum
				ring.position.y = h
				body.add_child(ring)
			part(body, Vector3(0.22,0.11,0.025),Vector3(0,0,0.354),stripe)
		elif id.contains("Platform") or id == "Ramp":
			body.set_meta("surface", "metal")
			mesh.material_override = steel
		elif id.contains("Cover") or id.begins_with("Barrier"):
			mesh.material_override = wall
			var size: Vector3 = mesh.mesh.size
			part(body, Vector3(size.x+0.006,0.067,size.z+0.006),Vector3(0,size.y*0.5-0.112,0),stripe)
	var width := 30.0 if range_map else 26.0
	var depth := 50.0 if range_map else 26.0
	var center := -5.0 if range_map else 0.0
	# Ceiling and overhead services are visual dressing outside the play volume.
	var ceiling := part(root, Vector3(width,0.14,depth), Vector3(0,5.13,center), finish(Color("34383b"), 0.94, 0.04, 0))
	ceiling.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in range(-4, 5):
		var z := center + i * depth / 9.0
		part(root,Vector3(width,0.23,0.13),Vector3(0,4.92,z),steel)
		part(root,Vector3(width,0.046,0.36),Vector3(0,4.81,z),steel)
	for side in [-1,1]:
		for offset in [0.46, 0.80]:
			part(root, Vector3(0.18,0.18,depth),Vector3(side*(width*0.5-offset),4.34,center),steel)
	for lamp: OmniLight3D in scene.get_node("Lights").get_children():
		lamp.shadow_enabled = true
		lamp.shadow_bias = 0.055
		lamp.light_size = 0.35
		lamp.light_energy *= 1.22
		lamp.omni_range *= 0.86
	if range_map:
		for x in [-4.6, -1.55, 1.55, 4.6]:
			part(root,Vector3(0.052,0.003,41),Vector3(x,0.001,-5),stripe).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for z in [-24,-19,-14,-9,-4,1,6]:
			for x in [-3.08,0,3.08]:
				part(root,Vector3(1.12,0.003,0.069),Vector3(x,0.001,z),stripe)

