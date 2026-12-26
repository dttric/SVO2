extends Control

## Компактный виджет здоровья в стиле референса, без фона-карточки:
## вертикальная полоса HP со светлым заполнением, число сверху и подпись «HP»
## снизу, чистый силуэт тела с маркерами частей тела (без текста и процентов
## на теле). Виджет закреплён в левом нижнем углу, дебаффы-пилюли — на якоре
## слева снизу под ним.

const DEBUFFS := preload("res://scripts/debuff_data.gd")
const CARD_SIZE := Vector2(176.0, 148.0)
const BODY_CX := 106.0
const BODY_TOP := 14.0
const BODY_SCALE := 0.56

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
	return clampf(float(parts.get(key, 0.0)), 0.0, DEBUFFS.part_damage_scale())


func _draw() -> void:
	_draw_hp_bar()
	_draw_body()


func _draw_hp_bar() -> void:
	var bar_x := 12.0
	var bar_w := 8.0
	var bar_top := 28.0
	var bar_bottom := 118.0
	var bar_h := bar_bottom - bar_top

	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.05, 0.08, 0.12, 0.78)
	track.border_color = Color(0.62, 0.74, 0.88, 0.35)
	track.set_border_width_all(1)
	track.set_corner_radius_all(4)
	draw_style_box(track, Rect2(bar_x - 1.0, bar_top - 1.0, bar_w + 2.0, bar_h + 2.0))

	var frac := clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0)
	if frac > 0.0:
		var fill_h := maxf(bar_h * frac, 5.0)
		var fill := StyleBoxFlat.new()
		# Как в референсе: светлое голубовато-белое заполнение, без смены цвета.
		fill.bg_color = Color(0.83, 0.90, 0.98, 0.98)
		fill.set_corner_radius_all(4)
		draw_style_box(fill, Rect2(bar_x, bar_bottom - fill_h, bar_w, fill_h))

	for tick in [0.25, 0.5, 0.75]:
		var ty := bar_bottom - bar_h * float(tick)
		draw_line(Vector2(bar_x - 1.0, ty), Vector2(bar_x + bar_w + 1.0, ty), Color(0.05, 0.08, 0.12, 0.85), 1.0)

	var font := ThemeDB.fallback_font
	var num_text := str(int(ceil(hp)))
	var num_size := font.get_string_size(num_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
	var num_pos := Vector2(bar_x + bar_w * 0.5 - num_size.x * 0.5, 18.0)
	draw_string_outline(font, num_pos, num_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 3, Color(0.0, 0.0, 0.0, 0.75))
	draw_string(font, num_pos, num_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.92, 0.95, 0.99, 1.0))

	var hp_size := font.get_string_size("HP", HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
	var hp_pos := Vector2(bar_x + bar_w * 0.5 - hp_size.x * 0.5, 134.0)
	draw_string_outline(font, hp_pos, "HP", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 2, Color(0.0, 0.0, 0.0, 0.7))
	draw_string(font, hp_pos, "HP", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.62, 0.72, 0.84, 0.95))


func _draw_body() -> void:
	var body_color := Color(0.86, 0.89, 0.92, 1.0)
	var shadow := Color(0.0, 0.0, 0.0, 0.38)
	draw_set_transform(Vector2(BODY_CX + 1.5, BODY_TOP + 2.0), 0.0, Vector2(BODY_SCALE, BODY_SCALE))
	_draw_body_shapes(shadow)
	draw_set_transform(Vector2(BODY_CX, BODY_TOP), 0.0, Vector2(BODY_SCALE, BODY_SCALE))
	_draw_body_shapes(body_color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Чистые маркеры частей тела (без подписей и процентов на теле).
	var s := BODY_SCALE
	_draw_marker(Vector2(BODY_CX, BODY_TOP + 34.0 * s), float(part_damage.get("head", 0.0)))
	_draw_marker(Vector2(BODY_CX, BODY_TOP + 96.0 * s), float(part_damage.get("torso", 0.0)))
	_draw_marker(Vector2(BODY_CX - 33.0 * s, BODY_TOP + 124.0 * s), float(part_damage.get("arms", 0.0)))
	_draw_marker(Vector2(BODY_CX + 33.0 * s, BODY_TOP + 124.0 * s), float(part_damage.get("arms", 0.0)))
	_draw_marker(Vector2(BODY_CX - 15.0 * s, BODY_TOP + 170.0 * s), float(part_damage.get("legs", 0.0)))
	_draw_marker(Vector2(BODY_CX + 15.0 * s, BODY_TOP + 170.0 * s), float(part_damage.get("legs", 0.0)))


## Силуэт в локальных координатах (центр x=0, верх тела y=0), масштабируется
## через draw_set_transform.
func _draw_body_shapes(color: Color) -> void:
	# Ноги (зеркальная пара) и ступни.
	var left_leg := PackedVector2Array([
		Vector2(-27.0, 128.0), Vector2(-2.0, 136.0),
		Vector2(-3.0, 162.0), Vector2(-6.0, 187.0),
		Vector2(-7.0, 203.0), Vector2(-9.0, 212.0),
		Vector2(-28.0, 212.0), Vector2(-25.0, 203.0),
		Vector2(-23.0, 186.0), Vector2(-24.0, 162.0),
		Vector2(-25.0, 144.0),
	])
	draw_colored_polygon(left_leg, color)
	draw_colored_polygon(_mirror_points(left_leg), color)
	draw_circle(Vector2(-18.5, 206.0), 6.5, color)
	draw_circle(Vector2(18.5, 206.0), 6.5, color)

	# Торс, плечи и бёдра.
	var torso := PackedVector2Array([
		Vector2(-31.0, 48.0), Vector2(31.0, 48.0),
		Vector2(34.0, 60.0), Vector2(27.0, 86.0),
		Vector2(21.0, 114.0), Vector2(27.0, 132.0),
		Vector2(6.0, 140.0), Vector2(0.0, 144.0),
		Vector2(-6.0, 140.0), Vector2(-27.0, 132.0),
		Vector2(-21.0, 114.0), Vector2(-27.0, 86.0),
		Vector2(-34.0, 60.0),
	])
	draw_colored_polygon(torso, color)
	draw_circle(Vector2(-30.0, 56.0), 9.0, color)
	draw_circle(Vector2(30.0, 56.0), 9.0, color)
	draw_circle(Vector2(-20.0, 128.0), 10.0, color)
	draw_circle(Vector2(20.0, 128.0), 10.0, color)

	# Шея и голова.
	draw_rect(Rect2(-5.5, 36.0, 11.0, 18.0), color)
	draw_circle(Vector2(0.0, 26.0), 16.0, color)
	draw_circle(Vector2(0.0, 32.0), 12.0, color)

	# Руки и кисти.
	var left_arm := PackedVector2Array([
		Vector2(-35.0, 48.0), Vector2(-26.0, 58.0),
		Vector2(-31.0, 90.0), Vector2(-37.0, 110.0),
		Vector2(-39.0, 134.0), Vector2(-39.0, 150.0),
		Vector2(-30.0, 150.0), Vector2(-29.0, 132.0),
		Vector2(-27.0, 110.0), Vector2(-23.0, 88.0),
		Vector2(-20.0, 70.0), Vector2(-28.0, 52.0),
	])
	draw_colored_polygon(left_arm, color)
	draw_colored_polygon(_mirror_points(left_arm), color)
	draw_circle(Vector2(-34.5, 157.0), 7.0, color)
	draw_circle(Vector2(34.5, 157.0), 7.0, color)


func _mirror_points(points: PackedVector2Array) -> PackedVector2Array:
	var mirrored := PackedVector2Array()
	for p in points:
		mirrored.append(Vector2(-p.x, p.y))
	return mirrored


func _draw_marker(pos: Vector2, damage: float) -> void:
	draw_circle(pos + Vector2(0.0, 0.8), 4.4, Color(0.0, 0.0, 0.0, 0.45))
	draw_circle(pos, 3.7, Color(0.94, 0.97, 1.0, 0.98))
	var frac := clampf(damage / DEBUFFS.part_damage_scale(), 0.0, 1.0)
	var inner := Color(0.11, 0.14, 0.18, 1.0)
	if frac > 0.0:
		var warm := Color(1.0, 0.80, 0.36, 1.0).lerp(Color(1.0, 0.32, 0.26, 1.0), clampf(frac * 1.1, 0.0, 1.0))
		inner = Color(0.11, 0.14, 0.18, 1.0).lerp(warm, clampf(0.4 + frac * 0.6, 0.0, 1.0))
	draw_circle(pos, 2.1, inner)
