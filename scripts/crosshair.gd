extends Control

## Прицел, привязанный к физическому стволу.
## Player проецирует точку на 30 м вперёд по Muzzle Forward; прицел рисуется
## именно там, а не в центре экрана, поэтому видно свободный ход внутри deadzone.
## В ADS обычный прицел гаснет (остаётся коллиматор или ЛЦУ), по попаданию
## на короткое время появляется красный хит-маркер.

# Crosshair лежит в HUD, поэтому до игрока путь: Crosshair -> HUD -> Main -> Player.
@export var player_path: NodePath = ^"../../Player"
@export var color: Color = Color(1.0, 1.0, 1.0, 0.9)
@export var gap: float = 4.0
@export var arm_length: float = 7.0
@export var thickness: float = 2.0
@export var hit_color: Color = Color(1.0, 0.35, 0.25, 1.0)
@export var hit_arm_length: float = 9.0
@export var hit_duration: float = 0.16

var _player: Node
var _aim_pos: Vector2 = Vector2.ZERO
var _ads_blend: float = 0.0
var _hit_time_left: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player = get_node_or_null(player_path)
	_aim_pos = size * 0.5
	queue_redraw()


func _process(delta: float) -> void:
	var changed := false

	if _hit_time_left > 0.0:
		_hit_time_left = maxf(_hit_time_left - delta, 0.0)
		changed = true

	var target_pos := size * 0.5
	var target_ads := 0.0
	if _player != null and _player.has_method("get_aim_screen_position"):
		target_pos = _player.get_aim_screen_position()
		# unproject_position возвращает координаты во viewport; переводим их
		# в координаты Control (на случай растяжения canvas_items).
		var viewport := get_viewport()
		if viewport != null:
			var viewport_size := viewport.get_visible_rect().size
			if viewport_size.x > 0.0 and viewport_size.y > 0.0:
				target_pos *= size / viewport_size
		target_ads = _player.get_ads_blend()

	if target_pos != _aim_pos or not is_equal_approx(target_ads, _ads_blend):
		_aim_pos = target_pos
		_ads_blend = target_ads
		changed = true

	if changed:
		queue_redraw()


## Вызывается HUD при попадании по мишени.
func show_hit_marker() -> void:
	_hit_time_left = hit_duration
	queue_redraw()
	# Звук хитмаркера — при попадании по мишени (тир) или по игроку (дезматч).
	var sfx := get_node_or_null("/root/SoundFX")
	if sfx != null and sfx.has_method("play_hitmarker"):
		sfx.play_hitmarker()


func _draw() -> void:
	var center := _aim_pos
	# В ADS обычный прицел полностью уступает место коллиматору или ЛЦУ.
	var reticle_alpha := color.a * (1.0 - clampf(_ads_blend * 1.25, 0.0, 1.0))

	# Основной прицел: четыре луча и точка в точке попадания ствола.
	if reticle_alpha > 0.02:
		var c := Color(color.r, color.g, color.b, reticle_alpha)
		var outline := Color(0.0, 0.0, 0.0, 0.45 * reticle_alpha)
		var width := thickness + 2.0

		draw_line(center + Vector2(gap, 0.0), center + Vector2(gap + arm_length, 0.0), outline, width)
		draw_line(center - Vector2(gap, 0.0), center - Vector2(gap + arm_length, 0.0), outline, width)
		draw_line(center + Vector2(0.0, gap), center + Vector2(0.0, gap + arm_length), outline, width)
		draw_line(center - Vector2(0.0, gap), center - Vector2(0.0, gap + arm_length), outline, width)

		draw_line(center + Vector2(gap, 0.0), center + Vector2(gap + arm_length, 0.0), c, thickness)
		draw_line(center - Vector2(gap, 0.0), center - Vector2(gap + arm_length, 0.0), c, thickness)
		draw_line(center + Vector2(0.0, gap), center + Vector2(0.0, gap + arm_length), c, thickness)
		draw_line(center - Vector2(0.0, gap), center - Vector2(0.0, gap + arm_length), c, thickness)
		draw_circle(center, thickness * 0.8, c)

	# Хит-маркер: четыре диагональные засечки, гаснущие за hit_duration.
	if _hit_time_left > 0.0:
		var alpha := _hit_time_left / hit_duration
		var hc := Color(hit_color.r, hit_color.g, hit_color.b, hit_color.a * alpha)
		for dir: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var d := dir.normalized()
			draw_line(center + d * (gap + 2.0), center + d * (gap + 2.0 + hit_arm_length), hc, thickness)
