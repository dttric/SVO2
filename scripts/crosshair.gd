extends Control

## Прицел в центре экрана. Рисуется кодом, поэтому не требует текстур.
## При попадании на короткое время показывает красный «хит-маркер».

@export var color: Color = Color(1.0, 1.0, 1.0, 0.9)
@export var gap: float = 4.0
@export var arm_length: float = 7.0
@export var thickness: float = 2.0
@export var hit_color: Color = Color(1.0, 0.35, 0.25, 1.0)
@export var hit_arm_length: float = 9.0
@export var hit_duration: float = 0.16

var _hit_time_left: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func _process(delta: float) -> void:
	if _hit_time_left > 0.0:
		_hit_time_left = maxf(_hit_time_left - delta, 0.0)
		queue_redraw()


## Вызывается HUD при попадании по мишени.
func show_hit_marker() -> void:
	_hit_time_left = hit_duration
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var outline := Color(0.0, 0.0, 0.0, 0.45 * color.a)
	var width := thickness + 2.0

	# Четыре луча вокруг центра (с тёмной обводкой для читаемости на светлом фоне).
	draw_line(center + Vector2(gap, 0.0), center + Vector2(gap + arm_length, 0.0), outline, width)
	draw_line(center - Vector2(gap, 0.0), center - Vector2(gap + arm_length, 0.0), outline, width)
	draw_line(center + Vector2(0.0, gap), center + Vector2(0.0, gap + arm_length), outline, width)
	draw_line(center - Vector2(0.0, gap), center - Vector2(0.0, gap + arm_length), outline, width)

	draw_line(center + Vector2(gap, 0.0), center + Vector2(gap + arm_length, 0.0), color, thickness)
	draw_line(center - Vector2(gap, 0.0), center - Vector2(gap + arm_length, 0.0), color, thickness)
	draw_line(center + Vector2(0.0, gap), center + Vector2(0.0, gap + arm_length), color, thickness)
	draw_line(center - Vector2(0.0, gap), center - Vector2(0.0, gap + arm_length), color, thickness)

	# Точка в центре.
	draw_circle(center, thickness * 0.8, color)

	# Хит-маркер: четыре диагональные засечки, гаснущие за hit_duration.
	if _hit_time_left > 0.0:
		var alpha := _hit_time_left / hit_duration
		var c := Color(hit_color.r, hit_color.g, hit_color.b, hit_color.a * alpha)
		for dir: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var d := dir.normalized()
			draw_line(center + d * (gap + 2.0), center + d * (gap + 2.0 + hit_arm_length), c, thickness)
