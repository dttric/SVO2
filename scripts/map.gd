@tool
extends Node3D
## Отдельная сцена-карта участка «Площадь Маркса» (Новосибирск).
##
## Строит из map/map_data.json только дороги, зелёные зоны и КОНТУРЫ зданий
## (самих зданий нет). Данные: © OpenStreetMap contributors, ODbL 1.0.
## Камера MapCamera смотрит строго сверху (ортографическая проекция),
## север — сверху, 1 единица = 1 метр.

const DEFAULT_DATA_PATH := "res://map/map_data.json"

# Высота слоёв (метры). Камера смотрит сверху, поэтому слои только решают,
# какой слой рисуется поверх какого.
const Y_GROUND := 0.0
const Y_PATH := 1.8
const Y_CASING := 2.0
const Y_ROAD := 3.0
const Y_BUILDING := 6.0
const Y_OUTLINE := 7.0
const Y_LABEL := 9.0

const AREA_STYLES := {
	"residential": {"color": Color("242b2e"), "y": 0.2},
	"commercial": {"color": Color("2c2b30"), "y": 0.3},
	"industrial": {"color": Color("282c2e"), "y": 0.4},
	"garages": {"color": Color("2b2e2f"), "y": 0.5},
	"cemetery": {"color": Color("20312a"), "y": 0.6},
	"park": {"color": Color("1c3528"), "y": 0.8},
	"forest": {"color": Color("192e24"), "y": 0.9},
	"sport": {"color": Color("1e3c2c"), "y": 1.0},
	"water": {"color": Color("183650"), "y": 1.1},
}

const ROAD_STYLES := {
	"service": {"width": 4.0, "color": Color("8d8872"), "casing_width": 0.0, "casing": Color("3a382e")},
	"pedestrian": {"width": 5.0, "color": Color("c9b877"), "casing_width": 2.0, "casing": Color("5a5140")},
	"residential": {"width": 9.0, "color": Color("e3ce6c"), "casing_width": 3.0, "casing": Color("6b5a1e")},
	"tertiary": {"width": 11.0, "color": Color("ecd052"), "casing_width": 3.5, "casing": Color("6b5a1e")},
	"secondary": {"width": 13.0, "color": Color("f1d246"), "casing_width": 4.0, "casing": Color("6b5a1e")},
	"primary": {"width": 16.0, "color": Color("f6d63f"), "casing_width": 4.5, "casing": Color("6b5a1e")},
}

const COL_GROUND := Color("20272a")
const COL_PATH := Color("5d6870")
const COL_BUILDING := Color("dfe4e8")
const COL_BUILDING_PLANNED := Color("e08a72")
const COL_OUTLINE := Color("de8a73")
const COL_LABEL := Color("f4f5f6")
const COL_LABEL_OUTLINE := Color("0d1114")

const PATH_WIDTH := 1.6
const BUILDING_LINE_WIDTH := 2.4
const PLANNED_LINE_WIDTH := 2.2
const OUTLINE_LINE_WIDTH := 2.8

@export_file("*.json") var data_path: String = DEFAULT_DATA_PATH:
	set(value):
		data_path = value
		if is_inside_tree():
			rebuild()


@export_tool_button("Перестроить карту") var _rebuild_button: Callable = rebuild

var _verts := PackedVector3Array()
var _cols := PackedColorArray()


func _ready() -> void:
	rebuild()


func rebuild() -> void:
	if not is_inside_tree():
		return
	var old := get_node_or_null("Generated")
	if old:
		remove_child(old)
		old.queue_free()

	if not FileAccess.file_exists(data_path):
		push_warning("Map data not found: %s" % data_path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(data_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Map data is not a JSON object: %s" % data_path)
		return
	var data: Dictionary = parsed

	var gen := Node3D.new()
	gen.name = "Generated"
	add_child(gen)
	_build_mesh(gen, data)
	_build_labels(gen, data)


# ----------------------------------------------------------------------------
# Mesh
# ----------------------------------------------------------------------------
func _build_mesh(gen: Node3D, data: Dictionary) -> void:
	_verts = PackedVector3Array()
	_cols = PackedColorArray()

	var meta: Dictionary = data.get("meta", {})
	var w: float = float(meta.get("width_m", 0.0))
	var h: float = float(meta.get("height_m", 0.0))

	# Подложка (фон карты)
	_add_quad(
		Vector2(-w * 0.5, -h * 0.5), Vector2(-w * 0.5, h * 0.5),
		Vector2(w * 0.5, h * 0.5), Vector2(w * 0.5, -h * 0.5),
		Y_GROUND, COL_GROUND
	)

	# Зоны: парки, лес, жилые/коммерческие кварталы и т.п.
	for item: Array in data.get("areas", []):
		var kind := String(item[0])
		if not AREA_STYLES.has(kind):
			continue
		var style: Dictionary = AREA_STYLES[kind]
		_add_polygon(_flat_to_vec2(item, 1), float(style["y"]), style["color"])

	# Дороги: сначала все «бордюры», потом полотно (чтобы перекрёстки выглядели ровно)
	for pass_index in 2:
		for item: Array in data.get("roads", []):
			var kind := String(item[0])
			if not ROAD_STYLES.has(kind):
				continue
			var style: Dictionary = ROAD_STYLES[kind]
			var pts := _flat_to_vec2(item, 1)
			if pass_index == 0:
				var casing_width: float = float(style["casing_width"])
				if casing_width > 0.0:
					_add_ribbon(pts, float(style["width"]) + casing_width, Y_CASING, style["casing"])
			else:
				_add_ribbon(pts, float(style["width"]), Y_ROAD, style["color"])

	# Пешеходные дорожки и тропинки
	for item: Array in data.get("paths", []):
		_add_ribbon(_flat_to_vec2(item, 0), PATH_WIDTH, Y_PATH, COL_PATH)

	# Контуры зданий (только контур, без заливки и объёма)
	for item: Array in data.get("buildings", []):
		_add_outline(_flat_to_vec2(item, 0), BUILDING_LINE_WIDTH, Y_BUILDING, COL_BUILDING)
	for item: Array in data.get("planned", []):
		_add_outline(_flat_to_vec2(item, 0), PLANNED_LINE_WIDTH, Y_BUILDING, COL_BUILDING_PLANNED)

	# Контуры, снятые с исходного скриншота (здание кардиоцентра на генплане)
	for item: Array in data.get("outlines", []):
		if item.size() >= 4:
			var seg := PackedVector2Array([
				Vector2(float(item[0]), float(item[1])),
				Vector2(float(item[2]), float(item[3])),
			])
			_add_ribbon(seg, OUTLINE_LINE_WIDTH, Y_OUTLINE, COL_OUTLINE)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_COLOR] = _cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	mat.disable_ambient_light = true

	var mi := MeshInstance3D.new()
	mi.name = "MapMesh"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gen.add_child(mi)


# ----------------------------------------------------------------------------
# Labels
# ----------------------------------------------------------------------------
func _build_labels(gen: Node3D, data: Dictionary) -> void:
	for item: Dictionary in data.get("labels", []):
		var label := Label3D.new()
		label.text = String(item.get("t", ""))
		label.font_size = 64
		# Высота строки в метрах (примерно равна "h" из данных)
		label.pixel_size = float(item.get("h", 20.0)) / 64.0
		label.modulate = COL_LABEL
		label.outline_modulate = COL_LABEL_OUTLINE
		label.outline_size = 18
		label.shaded = false
		label.double_sided = true
		label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.position = Vector3(float(item.get("x", 0.0)), Y_LABEL, float(item.get("z", 0.0)))
		label.rotation_degrees = Vector3(-90, 0, 0)
		gen.add_child(label)


# ----------------------------------------------------------------------------
# Geometry helpers (плоскость XZ; Vector2.x -> X, Vector2.y -> Z)
# ----------------------------------------------------------------------------
func _flat_to_vec2(arr: Array, start: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var i := start
	while i + 1 < arr.size():
		out.append(Vector2(float(arr[i]), float(arr[i + 1])))
		i += 2
	return out


func _add_vertex(x: float, y: float, z: float, col: Color) -> void:
	_verts.append(Vector3(x, y, z))
	_cols.append(col)


func _add_tri(a: Vector2, b: Vector2, c: Vector2, y: float, col: Color) -> void:
	_add_vertex(a.x, y, a.y, col)
	_add_vertex(b.x, y, b.y, col)
	_add_vertex(c.x, y, c.y, col)


func _add_quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, y: float, col: Color) -> void:
	_add_tri(a, b, c, y, col)
	_add_tri(a, c, d, y, col)


func _add_polygon(points: PackedVector2Array, y: float, col: Color) -> void:
	if points.size() < 3:
		return
	var tris := Geometry2D.triangulate_polygon(points)
	if tris.is_empty():
		return
	for i in tris:
		_add_vertex(points[i].x, y, points[i].y, col)


## Лента постоянной ширины вдоль ломаной (концы немного продлены, чтобы
## закрыть стыки сегментов).
func _add_ribbon(points: PackedVector2Array, width: float, y: float, col: Color) -> void:
	if points.size() < 2:
		return
	var half := width * 0.5
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var d := b - a
		if d.length_squared() < 0.0001:
			continue
		d = d.normalized()
		var n := Vector2(-d.y, d.x) * half
		var ext := d * half
		_add_quad(a - n - ext, a + n - ext, b + n + ext, b - n + ext, y, col)


## Замкнутый контур (ломаная замыкается автоматически).
func _add_outline(points: PackedVector2Array, width: float, y: float, col: Color) -> void:
	if points.size() < 3:
		return
	var closed := PackedVector2Array(points)
	closed.append(points[0])
	_add_ribbon(closed, width, y, col)
