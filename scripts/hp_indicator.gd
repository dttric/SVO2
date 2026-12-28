extends Control

## Виджет состояния бойца по референсу, без фона-карточки:
##  - слева вертикальная полоса HP (без цифр и подписи);
##  - справа блочный силуэт из скруглённых прямоугольников: голова, торс,
##    две руки и две ноги, с мягким градиентом (светлее слева/сверху, темнее
##    справа/снизу) и овальной тенью под ногами. Каждая часть независимо
##    окрашена от светлого (0% травмы) к красному (100% травмы).
## Никаких маркеров, подписей и процентов на теле.

const DEBUFFS := preload("res://scripts/debuff_data.gd")
const CARD_SIZE := Vector2(176.0, 148.0)
const BODY_CX := 102.0
const BODY_TOP := 18.0
const BODY_SCALE := 0.88
const HEALTHY_COLOR := Color(0.78, 0.82, 0.88, 1.0)
const INJURED_COLOR := Color(0.86, 0.16, 0.13, 1.0)
## Скруглённые блоки частей тела в локальных координатах силуэта (x от центра).
const PART_RECTS: Array[Dictionary] = [
	{"key": "head", "rect": Rect2(-12.25, 0.0, 24.5, 24.5), "radius": 5.5},
	{"key": "torso", "rect": Rect2(-21.75, 27.0, 43.5, 44.0), "radius": 4.0},
	{"key": "arm_left", "rect": Rect2(-43.45, 27.0, 19.8, 44.0), "radius": 4.0},
	{"key": "arm_right", "rect": Rect2(23.65, 27.0, 19.8, 44.0), "radius": 4.0},
	{"key": "leg_left", "rect": Rect2(-21.35, 73.0, 20.65, 43.5), "radius": 4.0},
	{"key": "leg_right", "rect": Rect2(0.7, 73.0, 20.65, 43.5), "radius": 4.0},
]
const CORNER_SEGMENTS: int = 5

var hp: float = 100.0
var max_hp: float = 100.0
var part_damage: Dictionary = {
	"head": 0.0, "torso": 0.0,
	"arm_left": 0.0, "arm_right": 0.0,
	"leg_left": 0.0, "leg_right": 0.0,
}

var _last_key: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = CARD_SIZE
	size = CARD_SIZE
	queue_redraw()


func set_health(new_hp: float, new_max_hp: float, new_parts: Dictionary) -> void:
	var safe_max := maxf(new_max_hp, 1.0)
	var parts := {}
	var key_parts := ""
	for spec in PART_RECTS:
		var k := str(spec["key"])
		var v := clampf(float(new_parts.get(k, 0.0)), 0.0, DEBUFFS.part_damage_scale())
		parts[k] = v
		key_parts += "%d|" % int(round(v * 10.0))
	var key := "%d|%d|" % [int(round(clampf(new_hp, 0.0, safe_max) * 10.0)), int(round(safe_max * 10.0))] + key_parts
	if key == _last_key:
		return
	_last_key = key
	hp = clampf(new_hp, 0.0, safe_max)
	max_hp = safe_max
	part_damage = parts
	queue_redraw()


func _draw() -> void:
	_draw_hp_bar()
	_draw_body()


func _draw_hp_bar() -> void:
	var bar_x := 12.0
	var bar_w := 8.0
	var bar_top := 24.0
	var bar_bottom := 122.0
	var bar_h := bar_bottom - bar_top

	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.04, 0.05, 0.06, 0.80)
	track.border_color = Color(0.42, 0.40, 0.35, 0.55)
	track.set_border_width_all(1)
	track.set_corner_radius_all(1)
	draw_style_box(track, Rect2(bar_x - 1.0, bar_top - 1.0, bar_w + 2.0, bar_h + 2.0))

	var frac := clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0)
	if frac > 0.0:
		var fill_h := maxf(bar_h * frac, 4.0)
		var fill := StyleBoxFlat.new()
		# Полоса краснеет по мере потери HP (на 45% и ниже — полностью красная).
		var low := clampf((0.45 - frac) / 0.45, 0.0, 1.0)
		fill.bg_color = Color(0.83, 0.86, 0.88, 0.98).lerp(INJURED_COLOR, low)
		fill.set_corner_radius_all(1)
		draw_style_box(fill, Rect2(bar_x, bar_bottom - fill_h, bar_w, fill_h))

	for tick in [0.25, 0.5, 0.75]:
		var ty := bar_bottom - bar_h * float(tick)
		draw_line(Vector2(bar_x - 1.0, ty), Vector2(bar_x + bar_w + 1.0, ty), Color(0.04, 0.05, 0.06, 0.85), 1.0)


func _draw_body() -> void:
	draw_set_transform(Vector2(BODY_CX, BODY_TOP), 0.0, Vector2(BODY_SCALE, BODY_SCALE))

	# Мягкая овальная тень под фигурой.
	_draw_ellipse(Vector2(0.0, 119.5), Vector2(44.0, 5.0), Color(0.0, 0.0, 0.0, 0.18))
	_draw_ellipse(Vector2(0.0, 119.0), Vector2(38.0, 3.7), Color(0.0, 0.0, 0.0, 0.30))

	for spec in PART_RECTS:
		var key := str(spec["key"])
		var rect: Rect2 = spec["rect"]
		var radius: float = float(spec["radius"])
		var frac := clampf(float(part_damage.get(key, 0.0)) / DEBUFFS.part_damage_scale(), 0.0, 1.0)
		var base := HEALTHY_COLOR.lerp(INJURED_COLOR, frac)

		# Тень блока (чуть смещена вниз-вправо).
		var shadow_rect := Rect2(rect.position + Vector2(0.5, 1.4), rect.size)
		draw_polygon(_rounded_rect_points(shadow_rect, radius), PackedColorArray([Color(0.0, 0.0, 0.0, 0.34)]))

		# Сам блок с плавным градиентом: слева/сверху светлее, справа/снизу темнее.
		var points := _rounded_rect_points(rect, radius)
		var colors := PackedColorArray()
		for p in points:
			var nx := clampf((p.x - rect.position.x) / maxf(rect.size.x, 0.01), 0.0, 1.0)
			var ny := clampf((p.y - rect.position.y) / maxf(rect.size.y, 0.01), 0.0, 1.0)
			var col := base.lightened(0.30).lerp(base, smoothstep(0.0, 0.34, nx))
			col = col.lerp(base.darkened(0.24), smoothstep(0.42, 0.92, nx) * 0.9)
			col = col.lerp(base.darkened(0.14), ny * 0.35)
			col.a = 1.0
			colors.append(col)
		draw_polygon(points, colors)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Точки скруглённого прямоугольника по часовой стрелке.
func _rounded_rect_points(rect: Rect2, radius: float) -> PackedVector2Array:
	var r := maxf(minf(radius, minf(rect.size.x, rect.size.y) * 0.5), 0.0)
	var points := PackedVector2Array()
	if r <= 0.01:
		points.append(rect.position)
		points.append(rect.position + Vector2(rect.size.x, 0.0))
		points.append(rect.position + rect.size)
		points.append(rect.position + Vector2(0.0, rect.size.y))
		return points
	var left := rect.position.x
	var top := rect.position.y
	var right := rect.end.x
	var bottom := rect.end.y
	# Верхний левый угол.
	_append_arc(points, Vector2(left + r, top + r), r, PI, PI * 1.5)
	# Верхний правый угол.
	_append_arc(points, Vector2(right - r, top + r), r, PI * 1.5, TAU)
	# Нижний правый угол.
	_append_arc(points, Vector2(right - r, bottom - r), r, 0.0, PI * 0.5)
	# Нижний левый угол.
	_append_arc(points, Vector2(left + r, bottom - r), r, PI * 0.5, PI)
	return points


func _append_arc(points: PackedVector2Array, center: Vector2, radius: float, from_angle: float, to_angle: float) -> void:
	for i in range(CORNER_SEGMENTS + 1):
		var t := float(i) / float(CORNER_SEGMENTS)
		var a := lerpf(from_angle, to_angle, t)
		points.append(center + Vector2(cos(a), sin(a)) * radius)


func _draw_ellipse(center: Vector2, radii: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	var count := 32
	for i in count:
		var a := TAU * float(i) / float(count)
		points.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_polygon(points, PackedColorArray([color]))
