extends Control

## Оптический прицел снайперки: круглая маска, стекло с виньеткой и дуплекс-
## перекрестие с мил-точками. Маска всегда в центре экрана, а перекрестие
## следует за реальной проекцией ствола (с учётом sway/отдачи/дыхания),
## поэтому попадание совпадает с центром перекрестия. Показывается только
## для оружия с is_scope_weapon() по мере входа в ADS.

@export var player_path: NodePath = ^"../../Player"
## Плотность чёрной маски вне линзы.
@export_range(0.0, 1.0) var mask_alpha: float = 0.97
@export var reticle_color: Color = Color(0.02, 0.02, 0.02, 0.95)
## Радиус линзы как доля меньшей стороны экрана.
@export_range(0.2, 0.5) var scope_radius_ratio: float = 0.455
@export var line_thickness: float = 1.6
@export var post_thickness: float = 4.0
## Доля ads_blend, с которой оптика начинает проявляться / полностью готова.
@export_range(0.0, 1.0) var fade_start: float = 0.45
@export_range(0.0, 1.0) var fade_end: float = 0.9

var _player: Node
var _blend: float = 0.0
var _zoom: float = 1.5
var _aim_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player = get_node_or_null(player_path)
	_aim_pos = size * 0.5
	resized.connect(queue_redraw)
	queue_redraw()


func _process(_delta: float) -> void:
	var target := 0.0
	var zoom := 1.0
	var target_pos := size * 0.5
	if _player != null and _player.has_method("is_scope_weapon") and _player.is_scope_weapon():
		var ads := float(_player.get_ads_blend())
		target = clampf((ads - fade_start) / maxf(fade_end - fade_start, 0.001), 0.0, 1.0)
		if _player.has_method("get_scope_zoom"):
			zoom = float(_player.get_scope_zoom())
		if _player.has_method("get_aim_screen_position"):
			target_pos = _player.get_aim_screen_position()
			# unproject_position возвращает координаты viewport; переводим в Control.
			var viewport := get_viewport()
			if viewport != null:
				var viewport_size := viewport.get_visible_rect().size
				if viewport_size.x > 0.0 and viewport_size.y > 0.0:
					target_pos *= size / viewport_size

	var changed := false
	if not is_equal_approx(target, _blend):
		_blend = target
		changed = true
	if not is_equal_approx(zoom, _zoom):
		_zoom = zoom
		changed = true
	if target_pos != _aim_pos:
		_aim_pos = target_pos
		changed = true
	if changed:
		queue_redraw()


## Точка на окружности линзы, где луч из from в направлении direction её пересекает.
func _clip_to_circle(from: Vector2, direction: Vector2, center: Vector2, radius: float) -> Vector2:
	var offset := from - center
	var b := offset.dot(direction)
	var c := offset.dot(offset) - radius * radius
	var disc := b * b - c
	if disc < 0.0:
		return from
	var t := -b + sqrt(disc)
	if t < 0.0:
		return from
	return from + direction * t


func _draw() -> void:
	if _blend <= 0.01:
		return
	var center := size * 0.5
	var radius := minf(size.x, size.y) * scope_radius_ratio
	if radius <= 8.0:
		return
	var a := _blend
	var lens_radius := radius - 4.0

	# Стекло и мягкая виньетка у края линзы.
	draw_circle(center, radius, Color(0.42, 0.60, 0.65, 0.03 * a), true, -1.0, true)
	for i in 5:
		var t := float(i) / 5.0
		draw_arc(center, radius - 2.0 - 26.0 * t, 0.0, TAU, 96, Color(0.0, 0.0, 0.0, (0.16 - 0.025 * i) * a), 8.0, true)

	# Чёрная маска вне круга: кольцо от радиуса линзы до углов экрана.
	var outer := Vector2(maxf(center.x, size.x - center.x), maxf(center.y, size.y - center.y)).length() + 8.0
	var ring := PackedVector2Array()
	var segments := 96
	for i in segments:
		var ang := TAU * float(i) / float(segments)
		ring.append(center + Vector2(cos(ang), sin(ang)) * radius)
	for i in range(segments - 1, -1, -1):
		var ang := TAU * float(i) / float(segments)
		ring.append(center + Vector2(cos(ang), sin(ang)) * outer)
	draw_colored_polygon(ring, Color(0.0, 0.0, 0.0, mask_alpha * a))

	# Обод линзы.
	draw_arc(center, radius, 0.0, TAU, 96, Color(0.0, 0.0, 0.0, a), 4.0, true)
	draw_arc(center, radius - 3.0, 0.0, TAU, 96, Color(0.10, 0.12, 0.12, 0.85 * a), 1.5, true)

	# Перекрестие едет за реальной точкой попадания ствола.
	var reticle := _aim_pos
	var rel := reticle - center
	if rel.length() > lens_radius * 0.85:
		reticle = center + rel.normalized() * lens_radius * 0.85
	var ui := clampf(size.y / 900.0, 0.7, 1.6)
	var col := Color(reticle_color, reticle_color.a * a)
	var thin := line_thickness * ui
	var thick := post_thickness * ui
	var gap := 3.0 * ui

	for dir: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var edge := _clip_to_circle(reticle, dir, center, lens_radius - 2.0)
		var arm := reticle.distance_to(edge)
		if arm <= gap + 2.0:
			continue
		draw_line(reticle + dir * gap, edge, col, thin, true)
		var post_start := gap + (arm - gap) * 0.58
		if arm > post_start + 6.0 * ui:
			draw_line(reticle + dir * post_start, edge, col, thick, true)

	# Мил-точки на нижней и правой осях.
	var dot_radius := 1.5 * ui
	var down_edge := _clip_to_circle(reticle, Vector2.DOWN, center, lens_radius - 2.0)
	var right_edge := _clip_to_circle(reticle, Vector2.RIGHT, center, lens_radius - 2.0)
	var down_len := reticle.distance_to(down_edge)
	var right_len := reticle.distance_to(right_edge)
	for frac: float in [0.22, 0.38, 0.54, 0.70]:
		if down_len > gap + down_len * frac + 4.0 * ui:
			draw_circle(reticle + Vector2(0.0, down_len * frac), dot_radius, col, true, -1.0, true)
		if right_len > gap + right_len * frac + 4.0 * ui:
			draw_circle(reticle + Vector2(right_len * frac, 0.0), dot_radius, col, true, -1.0, true)
	draw_circle(reticle, 1.3 * ui, col, true, -1.0, true)

	# Текущая кратность.
	var font := ThemeDB.fallback_font
	if font != null:
		draw_string(font, center + Vector2(-radius * 0.82, radius * 0.86), "×%.1f" % _zoom, HORIZONTAL_ALIGNMENT_LEFT, -1.0, int(15.0 * ui), Color(0.78, 0.86, 0.88, 0.72 * a))
