extends Control

## Пилюля-дебафф в стиле референса: иконка + текст на скруглённой плашке.
##   HIT    — «Удар −10% (0.4с)» (розовая);
##   RELOAD — «Перезарядка −16%» (тёмно-жёлтая с жёлтой рамкой);
##   SPEED  — «Скорость −12% (итого −22%)» (тёмно-красная с красной рамкой).
## Рисуется кодом, без внешних текстур.

enum Kind { HIT = 0, RELOAD = 1, SPEED = 2 }

const FONT_SIZE: int = 14
const CHIP_HEIGHT: float = 32.0
const PAD_LEFT: float = 10.0
const PAD_RIGHT: float = 14.0
const ICON_WIDTH: float = 22.0
const GAP: float = 6.0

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
	var colors := _colors(kind)
	var rect := Rect2(Vector2.ZERO, size)
	var box := StyleBoxFlat.new()
	box.bg_color = colors["bg"]
	box.border_color = colors["border"]
	box.set_border_width_all(0 if kind == Kind.HIT else 1)
	box.set_corner_radius_all(int(size.y * 0.5))
	draw_style_box(box, rect)

	var icon_center := Vector2(PAD_LEFT + ICON_WIDTH * 0.5, size.y * 0.5)
	_draw_icon(icon_center, colors["fg"])

	var font := ThemeDB.fallback_font
	var ascent := font.get_ascent(FONT_SIZE)
	var descent := font.get_descent(FONT_SIZE)
	var baseline := (size.y - (ascent + descent)) * 0.5 + ascent
	draw_string(font, Vector2(PAD_LEFT + ICON_WIDTH + GAP, baseline), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, colors["fg"])


func _colors(k: int) -> Dictionary:
	match k:
		Kind.HIT:
			return {
				"bg": Color(0.95, 0.65, 0.68, 0.96),
				"border": Color(1.0, 0.78, 0.80, 0.9),
				"fg": Color(0.16, 0.07, 0.08, 1.0),
			}
		Kind.RELOAD:
			return {
				"bg": Color(0.20, 0.17, 0.10, 0.94),
				"border": Color(0.73, 0.58, 0.22, 1.0),
				"fg": Color(0.96, 0.80, 0.38, 1.0),
			}
		_:
			return {
				"bg": Color(0.21, 0.10, 0.12, 0.94),
				"border": Color(0.74, 0.28, 0.30, 1.0),
				"fg": Color(1.0, 0.56, 0.58, 1.0),
			}


func _draw_icon(c: Vector2, color: Color) -> void:
	match kind:
		Kind.HIT:
			var bolt := PackedVector2Array([
				c + Vector2(3.0, -9.0), c + Vector2(-5.5, 1.2), c + Vector2(-0.8, 1.2),
				c + Vector2(-2.8, 9.0), c + Vector2(5.5, -1.2), c + Vector2(0.8, -1.2),
			])
			draw_colored_polygon(bolt, color)
		Kind.RELOAD:
			draw_arc(c, 7.2, -2.35, 2.25, 16, color, 2.1, true)
			var tip := c + Vector2(cos(2.25), sin(2.25)) * 7.2
			draw_colored_polygon(PackedVector2Array([
				tip + Vector2(2.8, 4.4), tip + Vector2(-3.6, 3.4), tip + Vector2(0.4, -2.8),
			]), color)
		_:
			draw_circle(c + Vector2(3.0, -7.5), 2.3, color)
			draw_line(c + Vector2(1.2, -4.5), c + Vector2(-1.0, 1.5), color, 2.2, true)
			draw_line(c + Vector2(1.2, -4.0), c + Vector2(5.0, -2.2), color, 2.0, true)
			draw_line(c + Vector2(1.2, -4.0), c + Vector2(-4.2, -2.8), color, 2.0, true)
			draw_line(c + Vector2(-1.0, 1.5), c + Vector2(-4.8, 7.8), color, 2.2, true)
			draw_line(c + Vector2(-1.0, 1.5), c + Vector2(3.6, 3.8), color, 2.2, true)
			draw_line(c + Vector2(3.6, 3.8), c + Vector2(4.6, 8.0), color, 2.2, true)
