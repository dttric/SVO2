extends Control

const PANEL_SIZE := Vector2(225, 76)
const AMMO_FONT_SIZE := 35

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


func _text(value: String, y: float, px: int, tint: Color, width: float = 210.0) -> void:
	var pos := Vector2(3, y)
	var font := ThemeDB.fallback_font
	draw_string_outline(font, pos, value, HORIZONTAL_ALIGNMENT_RIGHT, width, px, 5, Color(0, 0, 0, 0.72))
	draw_string(font, pos, value, HORIZONTAL_ALIGNMENT_RIGHT, width, px, tint)


func _draw() -> void:
	var tint := Color("f0f5f6")
	if current_ammo == 0:
		tint = Color("ff564b")
	elif current_ammo <= 5 or reloading:
		tint = Color("f4bd75")
	var caption := get_caption() if reloading else weapon_name
	_text(caption.to_upper(), 18, 15, tint)
	draw_line(Vector2(81, 28), Vector2(213, 28), Color(1, 1, 1, 0.55), 1.5)
	draw_line(Vector2(216, 27), Vector2(216, 68), tint, 3.0)
	_text("%02d" % current_ammo, 65, AMMO_FONT_SIZE, tint, 137)
	_text(get_reserve_line(), 63, 20, Color("c8d3db"), 204)
