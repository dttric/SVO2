extends RefCounted

## Единый тёмный PS1-стиль интерфейса: меню, пауза, настройки.
## Стили создаются кодом, без внешних тем и шрифтов.
## Подключается через preload("res://scripts/ui_style.gd").

const COLOR_BG := Color(0.02, 0.023, 0.027)
const COLOR_PANEL := Color(0.075, 0.08, 0.082, 0.97)
const COLOR_PANEL_BORDER := Color(0.28, 0.26, 0.22, 1.0)
const COLOR_TEXT := Color(0.86, 0.84, 0.78, 1.0)
const COLOR_TEXT_DIM := Color(0.56, 0.55, 0.5, 1.0)
const COLOR_ACCENT := Color(0.8, 0.64, 0.38, 1.0)


static func make_box(bg: Color, border: Color, border_width: int = 1, margin_h: float = 14.0, margin_v: float = 8.0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(0)
	box.content_margin_left = margin_h
	box.content_margin_right = margin_h
	box.content_margin_top = margin_v
	box.content_margin_bottom = margin_v
	return box


static func style_panel(panel: PanelContainer) -> void:
	panel.add_theme_stylebox_override("panel", make_box(COLOR_PANEL, COLOR_PANEL_BORDER, 2, 28.0, 24.0))


static func style_button(button: Button, font_size: int = 22, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	button.alignment = align
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", COLOR_TEXT)
	button.add_theme_color_override("font_hover_color", Color(0.98, 0.86, 0.62))
	button.add_theme_color_override("font_focus_color", Color(0.98, 0.86, 0.62))
	button.add_theme_color_override("font_pressed_color", Color(1.0, 0.92, 0.75))
	button.add_theme_color_override("font_disabled_color", COLOR_TEXT_DIM)
	button.add_theme_stylebox_override("normal", make_box(Color(0.08, 0.085, 0.085, 0.72), Color(0.24, 0.23, 0.2, 0.9), 1, 18.0, 10.0))
	button.add_theme_stylebox_override("hover", make_box(Color(0.2, 0.16, 0.09, 0.92), COLOR_ACCENT, 2, 17.0, 9.0))
	button.add_theme_stylebox_override("focus", make_box(Color(0.2, 0.16, 0.09, 0.92), COLOR_ACCENT, 2, 17.0, 9.0))
	button.add_theme_stylebox_override("pressed", make_box(Color(0.28, 0.21, 0.11, 0.95), COLOR_ACCENT, 2, 17.0, 9.0))
	button.add_theme_stylebox_override("disabled", make_box(Color(0.08, 0.08, 0.08, 0.5), Color(0.2, 0.2, 0.2, 0.6), 1, 18.0, 10.0))


static func style_label(label: Label, font_size: int, color: Color = COLOR_TEXT) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)


static func style_title(label: Label, font_size: int, color: Color = COLOR_TEXT) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override("outline_size", maxi(2, font_size / 10))


static func style_slider(slider: HSlider) -> void:
	slider.custom_minimum_size = Vector2(250, 22)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_ALL
	slider.add_theme_stylebox_override("slider", make_box(Color(0.11, 0.11, 0.11, 1.0), Color(0.25, 0.24, 0.21, 1.0), 1, 0.0, 5.0))
	slider.add_theme_stylebox_override("grabber_area", make_box(Color(0.45, 0.36, 0.21, 1.0), Color(0.45, 0.36, 0.21, 1.0), 0, 0.0, 5.0))
	slider.add_theme_stylebox_override("grabber_area_highlight", make_box(COLOR_ACCENT, COLOR_ACCENT, 0, 0.0, 5.0))


static func style_checkbox(check: CheckBox, font_size: int = 15) -> void:
	check.focus_mode = Control.FOCUS_ALL
	check.add_theme_icon_override("checked", _make_check_icon(true))
	check.add_theme_icon_override("unchecked", _make_check_icon(false))
	check.add_theme_font_size_override("font_size", font_size)
	check.add_theme_color_override("font_color", COLOR_TEXT)
	check.add_theme_color_override("font_hover_color", Color(0.98, 0.86, 0.62))
	check.add_theme_color_override("font_focus_color", Color(0.98, 0.86, 0.62))
	check.add_theme_color_override("font_pressed_color", COLOR_TEXT)


## Рисует квадратный чекбокс в стиле PS1 (без внешних текстур).
static func _make_check_icon(checked: bool) -> ImageTexture:
	var icon_size := 14
	var image := Image.create(icon_size, icon_size, false, Image.FORMAT_RGBA8)
	var border := COLOR_ACCENT if checked else Color(0.45, 0.44, 0.4, 1.0)
	var fill := Color(0.05, 0.05, 0.05, 1.0)
	for y in icon_size:
		for x in icon_size:
			var edge := x == 0 or y == 0 or x == icon_size - 1 or y == icon_size - 1
			var color := border if edge else fill
			if checked and x >= 3 and x <= icon_size - 4 and y >= 3 and y <= icon_size - 4:
				color = COLOR_ACCENT
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)
