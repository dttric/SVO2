@tool
extends Node3D
## Плоская игровая карта участка «Площадь Маркса» (Новосибирск).
##
## Строит из map/map_data.json плоскую карту: дороги, парки и газоны, дорожки и
## тонкие контуры оснований зданий. Всё лежит в плоскости земли (без объёма и
## выдавливания). Разные поверхности используют разные материалы и текстуры:
## трава, асфальт, бетонная плитка, песок.
## Данные: © OpenStreetMap contributors, ODbL 1.0.
## Камера MapCamera смотрит строго сверху (ортографическая проекция),
## север — сверху, 1 единица = 1 метр.

const DEFAULT_DATA_PATH := "res://map/map_data.json"
const TEX_DIR := "res://map/textures/"

# Все слои лежат практически в одной плоскости с землёй. Миллиметровые сдвиги
# нужны только для того, чтобы слои не мерцали друг сквозь друга.
const Y_BASE := 0.0
const Y_PATH := 0.024
const Y_ROAD_EDGE := 0.028
const Y_ROAD := 0.032
const Y_MARKING := 0.036
const Y_OUTLINE := 0.040

const COL_BASE := Color(0.62, 0.64, 0.63)

# Зоны: слой-материал, оттенок (умножается на текстуру), высота.
const AREA_STYLES := {
	"residential": {"layer": "pavement", "tint": Color(0.95, 0.94, 0.90), "y": 0.004},
	"commercial": {"layer": "pavement", "tint": Color(1.04, 1.03, 0.98), "y": 0.006},
	"industrial": {"layer": "pavement", "tint": Color(0.80, 0.81, 0.80), "y": 0.008},
	"garages": {"layer": "pavement", "tint": Color(0.68, 0.69, 0.69), "y": 0.010},
	"cemetery": {"layer": "grass", "tint": Color(0.86, 0.90, 0.86), "y": 0.012},
	"park": {"layer": "grass", "tint": Color(0.97, 0.98, 0.95), "y": 0.014},
	"forest": {"layer": "grass", "tint": Color(0.80, 0.90, 0.82), "y": 0.016},
	"sport": {"layer": "grass", "tint": Color(1.04, 1.05, 0.90), "y": 0.018},
}

# Дороги: ширина полотна, оттенок асфальта, добавка на «бордюр».
const ROAD_WIDTHS := {
	"service": 3.6,
	"pedestrian": 5.0,
	"residential": 9.0,
	"tertiary": 11.0,
	"secondary": 13.0,
	"primary": 16.0,
}
const ROAD_TINTS := {
	"service": Color(0.95, 0.95, 0.97),
	"pedestrian": Color(0.92, 0.88, 0.80),
	"residential": Color(0.88, 0.88, 0.90),
	"tertiary": Color(0.95, 0.95, 0.97),
	"secondary": Color(1.0, 1.0, 1.02),
	"primary": Color(1.05, 1.05, 1.08),
}
const ROAD_EDGE_EXTRA := {
	"service": 1.6,
	"pedestrian": 2.5,
	"residential": 3.0,
	"tertiary": 3.0,
	"secondary": 3.0,
	"primary": 3.0,
}
const COL_ROAD_EDGE := Color(0.075, 0.08, 0.09)

# Дорожная разметка (прерывистая осевая)
const MARKED_ROADS := ["primary", "secondary", "tertiary", "residential"]
const MARK_MIN_LENGTH := 28.0
const MARK_DASH := 4.5
const MARK_GAP := 5.5
const MARK_WIDTH := 0.55
const COL_MARKING := Color(0.93, 0.90, 0.78)

# Пешеходные дорожки
const PATH_WIDTH := 1.6
const COL_PATH := Color(1.0, 1.0, 1.0)

# Тонкие контуры оснований зданий
const BUILDING_LINE_WIDTH := 1.6
const OUTLINE_LINE_WIDTH := 1.5
const COL_BUILDING := Color(0.93, 0.92, 0.88)
const COL_PLANNED := Color(0.88, 0.57, 0.45)
const COL_OUTLINE := Color(0.88, 0.57, 0.45)
const COL_LAWN := Color(1.0, 1.0, 0.95)
const Y_LAWN := 0.015

# Слои-материалы: текстура и размер одного тайла в метрах.
const MATERIALS := {
	"pavement": {"texture": "pavement.png", "tile_m": 12.0},
	"grass": {"texture": "grass.png", "tile_m": 9.0},
	"asphalt": {"texture": "asphalt.png", "tile_m": 6.0},
	"sand": {"texture": "sand.png", "tile_m": 4.0},
	"flat": {"texture": "", "tile_m": 1.0},
}

@export_file("*.json") var data_path: String = DEFAULT_DATA_PATH:
	set(value):
		data_path = value
		if is_inside_tree():
			rebuild()


@export_tool_button("Перестроить карту") var _rebuild_button: Callable = rebuild


class MapLayer:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()

var _layers: Dictionary = {}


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

	_layers.clear()
	_build_geometry(data)

	var gen := Node3D.new()
	gen.name = "Generated"
	add_child(gen)
	for layer_name: String in _layers:
		_commit_layer(gen, layer_name)


# ----------------------------------------------------------------------------
# Geometry
# ----------------------------------------------------------------------------
func _build_geometry(data: Dictionary) -> void:
	var meta: Dictionary = data.get("meta", {})
	var w: float = float(meta.get("width_m", 0.0))
	var h: float = float(meta.get("height_m", 0.0))

	# Подложка (земля под всей картой)
	_quad(
		"pavement",
		Vector2(-w * 0.5, -h * 0.5), Vector2(-w * 0.5, h * 0.5),
		Vector2(w * 0.5, h * 0.5), Vector2(w * 0.5, -h * 0.5),
		Y_BASE, COL_BASE
	)

	# Зоны: парки, лес, газоны, жилые и коммерческие кварталы
	for item: Array in data.get("areas", []):
		var kind := String(item[0])
		if not AREA_STYLES.has(kind):
			continue
		var style: Dictionary = AREA_STYLES[kind]
		_polygon(String(style["layer"]), _flat_to_vec2(item, 1), float(style["y"]), style["tint"])

	# Газоны в центре круговых перекрёстков (ровные круги)
	for item: Array in data.get("lawns", []):
		if item.size() >= 3:
			_disk("grass", Vector2(float(item[0]), float(item[1])), float(item[2]), Y_LAWN, COL_LAWN)

	# Дороги: тёмная кромка (бордюр), асфальт, разметка
	for item: Array in data.get("roads", []):
		var kind := String(item[0])
		if not ROAD_WIDTHS.has(kind):
			continue
		var pts := _flat_to_vec2(item, 1)
		var road_width: float = float(ROAD_WIDTHS[kind])
		_ribbon("flat", pts, road_width + float(ROAD_EDGE_EXTRA.get(kind, 0.0)), Y_ROAD_EDGE, COL_ROAD_EDGE)
		_ribbon("asphalt", pts, road_width, Y_ROAD, ROAD_TINTS.get(kind, Color.WHITE))
		if kind in MARKED_ROADS and _polyline_length(pts) >= MARK_MIN_LENGTH:
			_dashed_centerline(pts, Y_MARKING, COL_MARKING)

	# Пешеходные дорожки и тропинки
	for item: Array in data.get("paths", []):
		_ribbon("sand", _flat_to_vec2(item, 0), PATH_WIDTH, Y_PATH, COL_PATH)

	# Тонкие контуры оснований зданий — лежат на земле, без объёма
	for item: Array in data.get("buildings", []):
		_outline("flat", _flat_to_vec2(item, 0), BUILDING_LINE_WIDTH, Y_OUTLINE, COL_BUILDING)
	for item: Array in data.get("planned", []):
		_outline("flat", _flat_to_vec2(item, 0), BUILDING_LINE_WIDTH, Y_OUTLINE, COL_PLANNED)
	for item: Array in data.get("outlines", []):
		if item.size() >= 4:
			var seg := PackedVector2Array([
				Vector2(float(item[0]), float(item[1])),
				Vector2(float(item[2]), float(item[3])),
			])
			_ribbon("flat", seg, OUTLINE_LINE_WIDTH, Y_OUTLINE, COL_OUTLINE)


# ----------------------------------------------------------------------------
# Mesh / material
# ----------------------------------------------------------------------------
func _commit_layer(gen: Node3D, layer_name: String) -> void:
	var layer: MapLayer = _layers[layer_name]
	if layer.verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = layer.verts
	arrays[Mesh.ARRAY_TEX_UV] = layer.uvs
	arrays[Mesh.ARRAY_COLOR] = layer.cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mi := MeshInstance3D.new()
	mi.name = "Layer_" + layer_name
	mi.mesh = mesh
	mi.material_override = _make_material(layer_name)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gen.add_child(mi)


func _make_material(layer_name: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	mat.disable_ambient_light = true

	var info: Dictionary = MATERIALS.get(layer_name, {})
	var tex_file := String(info.get("texture", ""))
	if tex_file != "":
		var path := TEX_DIR + tex_file
		if ResourceLoader.exists(path):
			mat.albedo_texture = load(path)
		else:
			push_warning("Map texture not found: %s" % path)
		var tile_m: float = float(info.get("tile_m", 4.0))
		mat.uv1_scale = Vector3(1.0 / tile_m, 1.0 / tile_m, 1.0)
		mat.texture_repeat = true
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat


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


func _polyline_length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(points.size() - 1):
		total += points[i].distance_to(points[i + 1])
	return total


func _layer(layer_name: String) -> MapLayer:
	if not _layers.has(layer_name):
		_layers[layer_name] = MapLayer.new()
	return _layers[layer_name]


func _vertex(layer: MapLayer, p: Vector2, y: float, col: Color) -> void:
	layer.verts.append(Vector3(p.x, y, p.y))
	layer.uvs.append(p)  # UV в метрах, масштаб тайла задаёт материал
	layer.cols.append(col)


func _tri(layer_name: String, a: Vector2, b: Vector2, c: Vector2, y: float, col: Color) -> void:
	var layer := _layer(layer_name)
	_vertex(layer, a, y, col)
	_vertex(layer, b, y, col)
	_vertex(layer, c, y, col)


func _quad(layer_name: String, a: Vector2, b: Vector2, c: Vector2, d: Vector2, y: float, col: Color) -> void:
	_tri(layer_name, a, b, c, y, col)
	_tri(layer_name, a, c, d, y, col)


func _polygon(layer_name: String, points: PackedVector2Array, y: float, col: Color) -> void:
	if points.size() < 3:
		return
	var tris := Geometry2D.triangulate_polygon(points)
	if tris.is_empty():
		return
	var layer := _layer(layer_name)
	for i in tris:
		_vertex(layer, points[i], y, col)


## Лента постоянной ширины вдоль ломаной. Углы соединяются через miter (без
## «квадратных» выступов на концах), поэтому широкие дороги выглядят ровно.
func _ribbon(layer_name: String, points: PackedVector2Array, width: float, y: float, col: Color) -> void:
	if points.size() < 2:
		return
	var count := points.size()
	var half := width * 0.5
	var normals := PackedVector2Array()
	normals.resize(count - 1)
	for i in range(count - 1):
		var d := points[i + 1] - points[i]
		if d.length_squared() < 0.000001:
			normals[i] = Vector2.ZERO
		else:
			d = d.normalized()
			normals[i] = Vector2(-d.y, d.x)
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	left.resize(count)
	right.resize(count)
	for i in range(count):
		var n: Vector2
		if i == 0:
			n = normals[0]
		elif i == count - 1:
			n = normals[count - 2]
		else:
			var a := normals[i - 1]
			var b := normals[i]
			if a == Vector2.ZERO:
				n = b
			elif b == Vector2.ZERO:
				n = a
			else:
				var m := a + b
				if m.length_squared() < 0.00000001:
					n = b
				else:
					m = m.normalized()
					var cos_half := maxf(m.dot(b), 0.4)
					n = m / cos_half  # miter: компенсируем сужение на повороте
		left[i] = points[i] + n * half
		right[i] = points[i] - n * half
	for i in range(count - 1):
		_quad(layer_name, left[i], right[i], right[i + 1], left[i + 1], y, col)


## Замкнутый тонкий контур (ломаная замыкается автоматически). Концы сегментов
## чуть продлены, чтобы углы на стыках не разрывались.
func _outline(layer_name: String, points: PackedVector2Array, width: float, y: float, col: Color) -> void:
	if points.size() < 3:
		return
	var closed := PackedVector2Array(points)
	closed.append(points[0])
	_ribbon_ext(layer_name, closed, width, y, col)


func _ribbon_ext(layer_name: String, points: PackedVector2Array, width: float, y: float, col: Color) -> void:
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
		_quad(layer_name, a - n - ext, a + n - ext, b + n + ext, b - n + ext, y, col)


## Круг (веером треугольников) — например, газон в центре перекрёстка.
func _disk(layer_name: String, center: Vector2, radius: float, y: float, col: Color) -> void:
	var layer := _layer(layer_name)
	var segs := 48
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var p0 := center + Vector2(cos(a0), sin(a0)) * radius
		var p1 := center + Vector2(cos(a1), sin(a1)) * radius
		_vertex(layer, center, y, col)
		_vertex(layer, p0, y, col)
		_vertex(layer, p1, y, col)


## Прерывистая осевая линия вдоль ломаной.
func _dashed_centerline(points: PackedVector2Array, y: float, col: Color) -> void:
	var period := MARK_DASH + MARK_GAP
	var half := MARK_WIDTH * 0.5
	var acc := 0.0
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var seg_len := a.distance_to(b)
		if seg_len < 0.01:
			continue
		var dir := (b - a) / seg_len
		var n := Vector2(-dir.y, dir.x) * half
		var t := 0.0
		while t < seg_len - 0.001:
			var phase := fmod(acc + t, period)
			if phase < MARK_DASH:
				var run := minf(MARK_DASH - phase, seg_len - t)
				var p0 := a + dir * t
				var p1 := a + dir * (t + run)
				_quad("flat", p0 - n, p0 + n, p1 + n, p1 - n, y, col)
				t += run
			else:
				t += minf(period - phase, seg_len - t)
		acc += seg_len
