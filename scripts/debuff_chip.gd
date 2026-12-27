extends Control

## Минималистичная плашка-дебафф в общем тёмном стиле игры:
## тёмная подложка, тонкая цветная рамка и цветная иконка + короткий текст.
##   HIT    — «Удар −10% (0.4с)»;
##   RELOAD — «Перезарядка +45%» (увеличение времени перезарядки);
##   SPEED  — «Скорость −22%»;
##   HEAD   — «Травма головы 35%».
## Рисуется кодом, без внешних текстур.

enum Kind { HIT = 0, RELOAD = 1, SPEED = 2, HEAD = 3 }

const FONT_SIZE: int = 11
const CHIP_HEIGHT: float = 22.0
const PAD_LEFT: float = 7.0
const PAD_RIGHT: float = 9.0
const ICON_WIDTH: float = 14.0
const GAP: float = 5.0
const COLOR_BG := Color(0.055, 0.06, 0.065, 0.84)
const COLOR_TEXT := Color(0.86, 0.84, 0.78, 0.98)

var kind: int = Kind.HIT
var label_text: String = ""


func setup(new_kind: int, text: String) -> void:
	kind = new_kind
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	label_text = ""
	set_label(text)


func set_label(text: String) -> void:
	if label_text == text and custom_minimum_size.x > 0.0:
		return
	label_text = text
	_update_size()
	queue_redraw()


func _update_size() -> void:
	var font := ThemeDB.fallback_font
	var text_w := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	var min_size := Vector2(PAD_LEFT + ICON_WIDTH + GAP + text_w + PAD_RIGHT, CHIP_HEIGHT)
	custom_minimum_size = min_size
	size = min_size
	queue_redraw()


func _draw() -> void:
	var accent := _accent(kind)
	var rect := Rect2(Vector2.ZERO, size)
	var box := StyleBoxFlat.new()
	box.bg_color = COLOR_BG
	box.border_color = Color(accent.r, accent.g, accent.b, 0.55)
	box.set_border_width_all(1)
	box.set_corner_radius_all(2)
	draw_style_box(box, rect)
	# Тонкая цветная полоска-акцент слева.
	draw_rect(Rect2(0.0, 0.0, 2.0, size.y), accent, true)

	var icon_center := Vector2(PAD_LEFT + 1.0 + ICON_WIDTH * 0.5, size.y * 0.5)
	_draw_icon(icon_center, accent)

	var font := ThemeDB.fallback_font
	var ascent := font.get_ascent(FONT_SIZE)
	var descent := font.get_descent(FONT_SIZE)
	var baseline := (size.y - (ascent + descent)) * 0.5 + ascent
	var text_color := COLOR_TEXT.lerp(accent, 0.35)
	draw_string(font, Vector2(PAD_LEFT + 1.0 + ICON_WIDTH + GAP, baseline), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, text_color)


func _accent(k: int) -> Color:
	match k:
		Kind.HIT:
			return Color(0.86, 0.42, 0.38, 1.0)
		Kind.RELOAD:
			return Color(0.82, 0.66, 0.34, 1.0)
		Kind.HEAD:
			return Color(0.86, 0.34, 0.46, 1.0)
		_:
			return Color(0.80, 0.46, 0.30, 1.0)


func _draw_icon(c: Vector2, color: Color) -> void:
	match kind:
		Kind.HIT:
			var bolt := PackedVector2Array([
				c + Vector2(2.2, -6.8), c + Vector2(-4.1, 0.9), c + Vector2(-0.6, 0.9),
				c + Vector2(-2.0, 6.8), c + Vector2(4.1, -0.9), c + Vector2(0.6, -0.9),
			])
			draw_colored_polygon(bolt, color)
		Kind.RELOAD:
			draw_arc(c, 5.2, -2.35, 2.25, 14, color, 1.6, true)
			var tip := c + Vector2(cos(2.25), sin(2.25)) * 5.2
			draw_colored_polygon(PackedVector2Array([
				tip + Vector2(2.0, 3.2), tip + Vector2(-2.6, 2.4), tip + Vector2(0.25, -2.0),
			]), color)
		Kind.HEAD:
			draw_rect(Rect2(c + Vector2(-4.5, -5.5), Vector2(9.0, 11.0)), Color(color.r, color.g, color.b, 0.25), true)
			draw_rect(Rect2(c + Vector2(-4.5, -5.5), Vector2(9.0, 11.0)), color, false, 1.4)
			draw_line(c + Vector2(-2.2, -1.5), c + Vector2(-0.8, -1.5), color, 1.4)
			draw_line(c + Vector2(0.8, -1.5), c + Vector2(2.2, -1.5), color, 1.4)
		_:
			draw_circle(c + Vector2(2.2, -5.6), 1.7, color)
			draw_line(c + Vector2(0.8, -3.4), c + Vector2(-0.8, 1.1), color, 1.6, true)
			draw_line(c + Vector2(0.8, -3.0), c + Vector2(3.7, -1.6), color, 1.45, true)
			draw_line(c + Vector2(0.8, -3.0), c + Vector2(-3.1, -2.1), color, 1.45, true)
			draw_line(c + Vector2(-0.8, 1.1), c + Vector2(-3.6, 5.9), color, 1.6, true)
			draw_line(c + Vector2(-0.8, 1.1), c + Vector2(2.7, 2.9), color, 1.6, true)
			draw_line(c + Vector2(2.7, 2.9), c + Vector2(3.5, 6.0), color, 1.6, true)
