extends SubViewportContainer

const AVATAR := preload("res://scripts/remote_player.gd")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	anchor_left = 0.34
	stretch = true
	var stage := SubViewport.new()
	stage.transparent_bg = true
	stage.own_world_3d = true
	stage.msaa_3d = Viewport.MSAA_4X
	add_child(stage)
	var camera := Camera3D.new()
	camera.fov = 41.0
	camera.position = Vector3(-0.09, 1.11, 2.26)
	stage.add_child(camera)
	for id in [1, 2]:
		var actor := AVATAR.new()
		var pos := Vector3(-0.30, 0, 0) if id == 1 else Vector3(0.37, 0, -0.32)
		var yaw := PI - 0.31 if id == 1 else PI + 0.37
		actor.setup(id, "", pos)
		stage.add_child(actor)
		actor.apply_network_state(pos, yaw, yaw, -0.58 if id == 1 else -0.48, -0.09, (2 if id == 1 else 4) << 5)
	_light(stage, Vector3(-32, -40, 0), Color("c6deff"), 1.7)
	_light(stage, Vector3(-16, 132, 0), Color("95cfff"), 4.2)
	_light(stage, Vector3(-26, -115, 0), Color("ff9965"), 3.2)
	var composite := ShaderMaterial.new()
	composite.shader = preload("res://shaders/cast_fade.gdshader")
	material = composite


func _light(stage: SubViewport, angles: Vector3, tint: Color, energy: float) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = angles
	light.light_color = tint
	light.light_energy = energy
	stage.add_child(light)
