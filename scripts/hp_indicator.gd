extends Control

## Виджет здоровья в стиле референса: тёмная карточка, вертикальная полоса HP
## с числом сверху и подписью «HP» снизу, силуэт тела с чистыми маркерами
## частей тела (без текста и процентов на теле). Цвет маркера показывает
## состояние части тела: здоровые — тёмные, повреждённые — от жёлтого к красному.

const CARD_SIZE := Vector2(270.0, 252.0)
const PART_SCALE := 100.0
const BODY_CX := 154.0
const BODY_TOP := 22.0

var hp: float = 100.0
var max_hp: float = 100.0
var part_damage: Dictionary = {"head": 0.0, "torso": 0.0, "arms": 0.0, "legs": 0.0}

var _last_key: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = CARD_SIZE
	size = CARD_SIZE
	queue_redraw()


func set_health(new_hp: float, new_max_hp: float, new_parts: Dictionary) -> void:
	var safe_max := maxf(new_max_hp, 1.0)
	var head := _part_value(new_parts, "head")
	var torso := _part_value(new_parts, "torso")
	var arms := _part_value(new_parts, "arms")
	var legs := _part_value(new_parts, "legs")
	var key := "%d|%d|%d|%d|%d|%d" % [
		int(round(clampf(new_hp, 0.0, safe_max) * 10.0)),
		int(round(safe_max * 10.0)),
		int(round(head * 10.0)), int(round(torso * 10.0)),
		int(round(arms * 10.0)), int(round(legs * 10.0)),
	]
	if key == _last_key:
		return
	_last_key = key
	hp = clampf(new_hp, 0.0, safe_max)
	max_hp = safe_max
	part_damage = {"head": head, "torso": torso, "arms": arms, "legs": legs}
	queue_redraw()


func _part_value(parts: Dictionary, key: String) -> float:
	return clampf(float(parts.get(key, 0.0)), 0.0, PART_SCALE)


func _draw() -> void:
	_draw_card()
	_draw_hp_bar()
	_draw_body()


func _draw_card() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.055, 0.07, 0.09, 0.93)
	box.border_color = Color(0.16, 0.19, 0.23, 1.0)
	box.set_border_width_all(1)
	box.set_corner_radius_all(14)
	draw_style_box(box, Rect2(Vector2.ZERO, CARD_SIZE))


func _draw_hp_bar() -> void:
	var bar_x := 22.0
	var bar_w := 10.0
	var bar_top := 46.0
	var bar_bottom := 220.0
	var bar_h := bar_bottom - bar_top
	var track_style := _make_box(Color(0.08, 0.115, 0.155, 1.0), Color(0.14, 0.19, 0.25, 1.0), 5)
	draw_style_box(track_style, Rect2(bar_x, bar_top, bar_w, bar_h))

	var frac := clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0)
	if frac > 0.0:
		var fill_h := maxf(bar_h * frac, 6.0)
		var fill_color := _hp_color(frac)
		var fill_style := _make_box(fill_color, fill_color, 5)
		draw_style_box(fill_style, Rect2(bar_x, bar_bottom - fill_h, bar_w, fill_h))

	for tick in [0.25, 0.5, 0.75]:
		var ty := bar_bottom - bar_h * float(tick)
		draw_line(Vector2(bar_x - 1.0, ty), Vector2(bar_x + bar_w + 1.0, ty), Color(0.055, 0.07, 0.09, 0.9), 1.0)

	var font := ThemeDB.fallback_font
	var num_text := str(int(ceil(hp)))
	var num_size := font.get_string_size(num_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	var num_color := _hp_color(frac) if frac <= 0.6 else Color(0.88, 0.92, 0.96, 1.0)
	draw_string(font, Vector2(bar_x + bar_w * 0.5 - num_size.x * 0.5, 30.0), num_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, num_color)

	var hp_size := font.get_string_size("HP", HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
	draw_string(font, Vector2(bar_x + bar_w * 0.5 - hp_size.x * 0.5, 239.0), "HP", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.55, 0.63, 0.72, 0.95))


func _hp_color(frac: float) -> Color:
	if frac <= 0.3:
		return Color(1.0, 0.42, 0.36, 1.0)
	if frac <= 0.6:
		return Color(1.0, 0.72, 0.40, 1.0)
	return Color(0.84, 0.90, 0.97, 1.0)


func _make_box(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(0)
	box.set_corner_radius_all(radius)
	return box


func _draw_body() -> void:
	var cx := BODY_CX
	var top := BODY_TOP
	var body_color := Color(0.84, 0.87, 0.90, 1.0)

	# Ноги (зеркальная пара) и ступни.
	var left_leg := PackedVector2Array([
		Vector2(cx - 27.0, top + 128.0), Vector2(cx - 2.0, top + 136.0),
		Vector2(cx - 3.0, top + 162.0), Vector2(cx - 6.0, top + 187.0),
		Vector2(cx - 7.0, top + 203.0), Vector2(cx - 9.0, top + 212.0),
		Vector2(cx - 28.0, top + 212.0), Vector2(cx - 25.0, top + 203.0),
		Vector2(cx - 23.0, top + 186.0), Vector2(cx - 24.0, top + 162.0),
		Vector2(cx - 25.0, top + 144.0),
	])
	draw_colored_polygon(left_leg, body_color)
	var right_leg := _mirror_points(left_leg, cx)
	draw_colored_polygon(right_leg, body_color)
	draw_circle(Vector2(cx - 18.5, top + 206.0), 6.5, body_color)
	draw_circle(Vector2(cx + 18.5, top + 206.0), 6.5, body_color)

	# Торс, плечи и бёдра (скругления кругами).
	var torso := PackedVector2Array([
		Vector2(cx - 31.0, top + 48.0), Vector2(cx + 31.0, top + 48.0),
		Vector2(cx + 34.0, top + 60.0), Vector2(cx + 27.0, top + 86.0),
		Vector2(cx + 21.0, top + 114.0), Vector2(cx + 27.0, top + 132.0),
		Vector2(cx + 6.0, top + 140.0), Vector2(cx, top + 144.0),
		Vector2(cx - 6.0, top + 140.0), Vector2(cx - 27.0, top + 132.0),
		Vector2(cx - 21.0, top + 114.0), Vector2(cx - 27.0, top + 86.0),
		Vector2(cx - 34.0, top + 60.0),
	])
	draw_colored_polygon(torso, body_color)
	draw_circle(Vector2(cx - 30.0, top + 56.0), 9.0, body_color)
	draw_circle(Vector2(cx + 30.0, top + 56.0), 9.0, body_color)
	draw_circle(Vector2(cx - 20.0, top + 128.0), 10.0, body_color)
	draw_circle(Vector2(cx + 20.0, top + 128.0), 10.0, body_color)

	# Шея и голова.
	draw_rect(Rect2(cx - 5.5, top + 36.0, 11.0, 18.0), body_color)
	draw_circle(Vector2(cx, top + 26.0), 16.0, body_color)
	draw_circle(Vector2(cx, top + 32.0), 12.0, body_color)

	# Руки и кисти.
	var left_arm := PackedVector2Array([
		Vector2(cx - 35.0, top + 48.0), Vector2(cx - 26.0, top + 58.0),
		Vector2(cx - 31.0, top + 90.0), Vector2(cx - 37.0, top + 110.0),
		Vector2(cx - 39.0, top + 134.0), Vector2(cx - 39.0, top + 150.0),
		Vector2(cx - 30.0, top + 150.0), Vector2(cx - 29.0, top + 132.0),
		Vector2(cx - 27.0, top + 110.0), Vector2(cx - 23.0, top + 88.0),
		Vector2(cx - 20.0, top + 70.0), Vector2(cx - 28.0, top + 52.0),
	])
	draw_colored_polygon(left_arm, body_color)
	draw_colored_polygon(_mirror_points(left_arm, cx), body_color)
	draw_circle(Vector2(cx - 34.5, top + 157.0), 7.0, body_color)
	draw_circle(Vector2(cx + 34.5, top + 157.0), 7.0, body_color)

	# Чистые маркеры частей тела (без подписей и процентов на теле).
	_draw_marker(Vector2(cx, top + 34.0), float(part_damage.get("head", 0.0)))
	_draw_marker(Vector2(cx, top + 96.0), float(part_damage.get("torso", 0.0)))
	_draw_marker(Vector2(cx - 33.0, top + 124.0), float(part_damage.get("arms", 0.0)))
	_draw_marker(Vector2(cx + 33.0, top + 124.0), float(part_damage.get("arms", 0.0)))
	_draw_marker(Vector2(cx - 15.0, top + 170.0), float(part_damage.get("legs", 0.0)))
	_draw_marker(Vector2(cx + 15.0, top + 170.0), float(part_damage.get("legs", 0.0)))


func _mirror_points(points: PackedVector2Array, cx: float) -> PackedVector2Array:
	var mirrored := PackedVector2Array()
	for p in points:
		mirrored.append(Vector2(cx * 2.0 - p.x, p.y))
	return mirrored


func _draw_marker(pos: Vector2, damage: float) -> void:
	draw_circle(pos + Vector2(0.0, 1.0), 5.6, Color(0.0, 0.0, 0.0, 0.35))
	draw_circle(pos, 4.9, Color(0.94, 0.97, 1.0, 0.98))
	var frac := clampf(damage / PART_SCALE, 0.0, 1.0)
	var inner := Color(0.11, 0.14, 0.18, 1.0)
	if frac > 0.0:
		var warm := Color(1.0, 0.80, 0.36, 1.0).lerp(Color(1.0, 0.32, 0.26, 1.0), clampf(frac * 1.1, 0.0, 1.0))
		inner = Color(0.11, 0.14, 0.18, 1.0).lerp(warm, clampf(0.4 + frac * 0.6, 0.0, 1.0))
	draw_circle(pos, 2.9, inner)
