extends Control

## Счётчик патронов в тёмной панели (стиль как в референсе):
##   ┌─────────────────────────────┐
##   │ M4A1                        │
##   │ 30    запас                 │
##   │       / 150                 │
##   └─────────────────────────────┘
## Слева крупно текущий магазин, справа сверху маленькая подпись «запас»
## (или «перезарядка»), под ней «/ N» (или «/ ∞» для бесконечного запаса).

const PANEL_SIZE := Vector2(248.0, 94.0)
const WEAPON_FONT_SIZE := 17
const AMMO_FONT_SIZE := 40
const CAPTION_FONT_SIZE := 11
const RESERVE_FONT_SIZE := 22

var weapon_name: String = ""
var current_ammo: int = 0
var reserve_text: String = "0"
var reloading: bool = false

var _last_key: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = PANEL_SIZE
	size = PANEL_SIZE
	queue_redraw()


func set_state(p_weapon_name: String, p_current: int, p_reserve_text: String, p_reloading: bool) -> void:
	var key := "%s|%d|%s|%s" % [p_weapon_name, p_current, p_reserve_text, "1" if p_reloading else "0"]
	if key == _last_key:
		return
	_last_key = key
	weapon_name = p_weapon_name
	current_ammo = p_current
	reserve_text = p_reserve_text
	reloading = p_reloading
	queue_redraw()


func get_weapon_name() -> String:
	return weapon_name


func get_current_ammo() -> int:
	return current_ammo


func get_reserve_text() -> String:
	return reserve_text


func get_reserve_line() -> String:
	return "/ " + reserve_text


func get_caption() -> String:
	return "перезарядка" if reloading else "запас"


func _draw() -> void:
	var card := StyleBoxFlat.new()
	card.bg_color = Color(0.015, 0.02, 0.025, 0.93)
	card.border_color = Color(0.30, 0.32, 0.33, 0.6)
	card.set_border_width_all(1)
	card.set_corner_radius_all(2)
	draw_style_box(card, Rect2(Vector2.ZERO, PANEL_SIZE))

	var font := ThemeDB.fallback_font

	# Название оружия.
	draw_string(font, Vector2(16.0, 25.0), weapon_name, HORIZONTAL_ALIGNMENT_LEFT, PANEL_SIZE.x - 32.0, WEAPON_FONT_SIZE, Color(0.86, 0.89, 0.88, 1.0))

	# Текущий магазин — крупно слева.
	var ammo_str := str(current_ammo)
	var ammo_width := font.get_string_size(ammo_str, HORIZONTAL_ALIGNMENT_LEFT, -1, AMMO_FONT_SIZE).x
	var ammo_color := Color(0.93, 0.95, 0.92, 1.0)
	if reloading:
		ammo_color = Color(0.88, 0.69, 0.40, 1.0)
	elif current_ammo <= 0:
		ammo_color = Color(1.0, 0.36, 0.28, 1.0)
	elif current_ammo <= 5:
		ammo_color = Color(0.98, 0.76, 0.42, 1.0)
	draw_string(font, Vector2(16.0, 79.0), ammo_str, HORIZONTAL_ALIGNMENT_LEFT, -1, AMMO_FONT_SIZE, ammo_color)

	# Запас справа: маленькая подпись сверху и «/ N» под ней.
	var reserve_x := maxf(100.0, 16.0 + ammo_width + 26.0)
	var caption_color := Color(0.88, 0.69, 0.40, 0.95) if reloading else Color(0.58, 0.63, 0.64, 0.95)
	draw_string(font, Vector2(reserve_x, 41.0), get_caption(), HORIZONTAL_ALIGNMENT_LEFT, -1, CAPTION_FONT_SIZE, caption_color)
	draw_string(font, Vector2(reserve_x, 79.0), get_reserve_line(), HORIZONTAL_ALIGNMENT_LEFT, -1, RESERVE_FONT_SIZE, Color(0.86, 0.89, 0.87, 1.0))
