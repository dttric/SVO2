extends Control

## Виджет состояния бойца по референсу, без фона-карточки:
##  - слева вертикальная полоса HP (без цифр и подписи);
##  - справа блочный силуэт из прямоугольников: голова, торс, две руки и две
##    ноги. Каждая часть независимо окрашена от белого (0% травмы) к красному
##    (100% травмы). Никаких маркеров, подписей и процентов на теле.
## Виджет закреплён в левом нижнем углу, дебафф-пилюли — под ним.

const DEBUFFS := preload("res://scripts/debuff_data.gd")
const CARD_SIZE := Vector2(176.0, 148.0)
const BODY_CX := 102.0
const BODY_TOP := 18.0
const BODY_SCALE := 0.9
const HEALTHY_COLOR := Color(0.93, 0.95, 0.97, 1.0)
const INJURED_COLOR := Color(0.86, 0.16, 0.13, 1.0)
## Прямоугольники частей тела в локальных координатах силуэта (x от центра).
const PART_RECTS: Array[Dictionary] = [
	{"key": "head", "rect": Rect2(-13.0, 0.0, 26.0, 20.0)},
	{"key": "torso", "rect": Rect2(-26.0, 24.0, 52.0, 42.0)},
	{"key": "arm_left", "rect": Rect2(-42.0, 26.0, 12.0, 46.0)},
	{"key": "arm_right", "rect": Rect2(30.0, 26.0, 12.0, 46.0)},
	{"key": "leg_left", "rect": Rect2(-24.0, 70.0, 21.0, 54.0)},
	{"key": "leg_right", "rect": Rect2(3.0, 70.0, 21.0, 54.0)},
]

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
		fill.bg_color = Color(0.83, 0.86, 0.88, 0.98)
		fill.set_corner_radius_all(1)
		draw_style_box(fill, Rect2(bar_x, bar_bottom - fill_h, bar_w, fill_h))

	for tick in [0.25, 0.5, 0.75]:
		var ty := bar_bottom - bar_h * float(tick)
		draw_line(Vector2(bar_x - 1.0, ty), Vector2(bar_x + bar_w + 1.0, ty), Color(0.04, 0.05, 0.06, 0.85), 1.0)


func _draw_body() -> void:
	draw_set_transform(Vector2(BODY_CX, BODY_TOP), 0.0, Vector2(BODY_SCALE, BODY_SCALE))
	for spec in PART_RECTS:
		var key := str(spec["key"])
		var rect: Rect2 = spec["rect"]
		var frac := clampf(float(part_damage.get(key, 0.0)) / DEBUFFS.part_damage_scale(), 0.0, 1.0)
		var color := HEALTHY_COLOR.lerp(INJURED_COLOR, frac)
		# Тёмная подложка-кант, затем цвет части тела.
		draw_rect(rect.grow(1.0), Color(0.0, 0.0, 0.0, 0.55), true)
		draw_rect(rect.grow(0.5), Color(0.02, 0.025, 0.03, 0.9), true)
		draw_rect(rect, color, true)
		# Лёгкий верхний блик для объёма (в стиле PS1-интерфейса).
		draw_rect(Rect2(rect.position + Vector2(0.0, 0.0), Vector2(rect.size.x, 1.0)), Color(1.0, 1.0, 1.0, 0.18), true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
