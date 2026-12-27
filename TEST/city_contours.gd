extends Node3D

@export var map_width: float = 160.0
@export var map_depth: float = 98.5
@export var line_height_min: float = 2.5
@export var line_height_max: float = 8.0
@export var outline_color: Color = Color(0.82, 0.88, 0.91, 1.0)
@export var ground_color: Color = Color(0.035, 0.055, 0.065, 1.0)

func _ready() -> void:
    _make_ground()
    _make_building_outlines()
    _make_lighting()

func _make_ground() -> void:
    var ground := MeshInstance3D.new()
    var plane := PlaneMesh.new()
    plane.size = Vector2(map_width, map_depth)
    ground.mesh = plane
    var mat := StandardMaterial3D.new()
    mat.albedo_color = ground_color
    mat.roughness = 1.0
    ground.material_override = mat
    ground.position.y = -0.08
    add_child(ground)

func _make_building_outlines() -> void:
    var file := FileAccess.open("res://data/footprints.json", FileAccess.READ)
    if file == null:
        push_error("Can't open res://data/footprints.json")
        return
    var parsed = JSON.parse_string(file.get_as_text())
    if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("polygons"):
        push_error("Invalid footprints.json")
        return

    var image_size: Array = parsed.get("image_size", [1598, 984])
    var src_w := float(image_size[0])
    var src_h := float(image_size[1])

    var line_mat := StandardMaterial3D.new()
    line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    line_mat.albedo_color = outline_color
    line_mat.no_depth_test = false

    var root := Node3D.new()
    root.name = "BuildingContours"
    add_child(root)

    var index := 0
    for polygon_data in parsed["polygons"]:
        var points := PackedVector2Array()
        for raw_point in polygon_data:
            var px := (float(raw_point[0]) / src_w - 0.5) * map_width
            var pz := (float(raw_point[1]) / src_h - 0.5) * map_depth
            points.append(Vector2(px, pz))
        if points.size() < 3:
            continue

        # A stable height variation gives the outlines a readable 3D profile.
        var center := Vector2.ZERO
        for p in points:
            center += p
        center /= float(points.size())
        var seed_value := abs(int(center.x * 17.0 + center.y * 31.0 + index * 13.0))
        var t := float(seed_value % 1000) / 999.0
        var h := lerpf(line_height_min, line_height_max, t)

        var im := ImmediateMesh.new()
        im.surface_begin(Mesh.PRIMITIVE_LINES, line_mat)
        for i in range(points.size()):
            var a := points[i]
            var b := points[(i + 1) % points.size()]
            # Ground footprint, roof perimeter, and vertical corner edges only.
            im.surface_add_vertex(Vector3(a.x, 0.0, a.y))
            im.surface_add_vertex(Vector3(b.x, 0.0, b.y))
            im.surface_add_vertex(Vector3(a.x, h, a.y))
            im.surface_add_vertex(Vector3(b.x, h, b.y))
            im.surface_add_vertex(Vector3(a.x, 0.0, a.y))
            im.surface_add_vertex(Vector3(a.x, h, a.y))
        im.surface_end()

        var instance := MeshInstance3D.new()
        instance.mesh = im
        instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        instance.name = "BuildingOutline_%04d" % index
        root.add_child(instance)
        index += 1

    print("Created %d building contour meshes" % index)

func _make_lighting() -> void:
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-55.0, -25.0, 0.0)
    sun.light_energy = 0.7
    add_child(sun)
