extends Control

# Elapsed gameplay time. This overlay does not record video.
var elapsed := 0.0
var mode := "ТИР"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_PAUSABLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	var tick := floori(elapsed * 2.0)
	elapsed += delta
	if tick != floori(elapsed * 2.0):
		queue_redraw()


func _draw() -> void:
	var ink := Color("e1e9ed")
	var line := Color(0.86, 0.94, 1.0, 0.48)
	for sx in [-1, 1]:
		for sy in [-1, 1]:
			var corner := Vector2(17 if sx == 1 else size.x - 17, 16 if sy == 1 else size.y - 16)
			draw_line(corner, corner + Vector2(19 * sx, 0), line, 1.5)
			draw_line(corner, corner + Vector2(0, 19 * sy), line, 1.5)
	var time := int(elapsed)
	var stamp := "REC   %02d:%02d:%02d    /    %s" % [time / 3600, time / 60 % 60, time % 60, mode]
	var font := ThemeDB.fallback_font
	draw_circle(Vector2(36, 36), 5, Color("ff493e") if fmod(elapsed, 1.0) < 0.5 else Color("ad2f27"), true, -1, true)
	draw_string_outline(font, Vector2(49, 42), stamp, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color(0, 0, 0, 0.65))
	draw_string(font, Vector2(49, 42), stamp, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ink)
