shader_type canvas_item;
render_mode unshaded;

// Фон главного меню в духе PS1: тёмный градиент, медленный туман,
// пикселизация до виртуального низкого разрешения и дизеринг Байера.

uniform vec3 color_top : source_color = vec3(0.015, 0.02, 0.025);
uniform vec3 color_bottom : source_color = vec3(0.05, 0.05, 0.046);
uniform vec3 fog_color : source_color = vec3(0.12, 0.115, 0.1);
uniform float aspect = 1.7777778;
uniform float virtual_height : hint_range(120.0, 720.0) = 240.0;
uniform float grain_amount : hint_range(0.0, 0.3) = 0.06;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x / 2.0 + a.y * a.y * 0.75);
}

float bayer4(vec2 a) {
	return bayer2(a * 0.5) * 0.25 + bayer2(a);
}

void fragment() {
	vec2 virtual_pixels = vec2(floor(virtual_height * aspect + 0.5), virtual_height);
	vec2 vpix = floor(UV * virtual_pixels);
	vec2 puv = (vpix + 0.5) / virtual_pixels;

	vec3 col = mix(color_top, color_bottom, smoothstep(0.0, 1.0, puv.y));

	// Медленно ползущий туман.
	float n1 = value_noise(puv * vec2(2.6, 1.6) + vec2(TIME * 0.015, 0.0));
	float n2 = value_noise(puv * vec2(6.0, 3.5) - vec2(TIME * 0.03, TIME * 0.012));
	float haze = smoothstep(0.42, 0.95, n1 * 0.65 + n2 * 0.35);
	col = mix(col, fog_color, haze * 0.45);

	// Далёкая полоса тусклого света.
	float strip = smoothstep(0.025, 0.0, abs(puv.y - 0.6)) * smoothstep(0.65, 0.2, puv.x);
	col += vec3(0.055, 0.05, 0.04) * strip;

	// Виньетка.
	vec2 d = puv - vec2(0.5);
	col *= 1.0 - dot(d, d) * 1.1;

	// Дизеринг и квантование PS1.
	float dither = bayer4(vpix);
	col = floor(max(col, vec3(0.0)) * 24.0 + dither) / 24.0;

	// Зерно.
	col += (hash21(vpix + floor(TIME * 10.0)) - 0.5) * grain_amount;

	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
