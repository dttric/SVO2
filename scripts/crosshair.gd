extends Control

## Прицел в центре экрана. Рисуется кодом, поэтому не требует текстур.

@export var color: Color = Color(1.0, 1.0, 1.0, 0.9)
@export var gap: float = 4.0
@export var arm_length: float = 7.0
@export var thickness: float = 2.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	# Четыре луча вокруг центра.
	draw_line(center + Vector2(gap, 0.0), center + Vector2(gap + arm_length, 0.0), color, thickness)
	draw_line(center - Vector2(gap, 0.0), center - Vector2(gap + arm_length, 0.0), color, thickness)
	draw_line(center + Vector2(0.0, gap), center + Vector2(0.0, gap + arm_length), color, thickness)
	draw_line(center - Vector2(0.0, gap), center - Vector2(0.0, gap + arm_length), color, thickness)
	# Точка в центре.
	draw_circle(center, thickness * 0.8, color)
