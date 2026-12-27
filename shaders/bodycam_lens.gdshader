shader_type canvas_item;
render_mode unshaded;

// Постобработка линзы «нательной камеры»:
//  - бочкообразная дисторция широкоугольного объектива;
//  - лёгкая хроматическая аберрация к краям;
//  - виньетка и приглушение насыщенности;
//  - плёночное зерно;
// Автоэкспозиция настраивается на камере (CameraAttributesPractical).

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;

group_uniforms bodycam;
uniform float distortion : hint_range(0.0, 1.0) = 0.16;
uniform float lens_zoom : hint_range(0.5, 1.5) = 0.9;
uniform float chromatic_aberration : hint_range(0.0, 0.05) = 0.00055;

group_uniforms film;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.7;
uniform float vignette_start : hint_range(0.0, 1.5) = 0.3;
uniform float vignette_end : hint_range(0.0, 1.5) = 0.95;
uniform float grain_amount : hint_range(0.0, 0.5) = 0.012;
uniform float grain_speed : hint_range(1.0, 60.0) = 18.0;
uniform float saturation : hint_range(0.0, 1.5) = 0.9;

vec3 sample_scene(vec2 screen_uv) {
	return texture(screen_texture, clamp(screen_uv, vec2(0.001), vec2(0.999))).rgb;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;

	vec2 p = vec2((uv.x - 0.5) * aspect, uv.y - 0.5);
	float r2 = dot(p, p);

	// Barrel distortion: края сжимаются, центр выпячивается.
	vec2 warped = p * (1.0 + distortion * r2) * lens_zoom;

	// Радиальная хроматическая аберрация: R наружу, B внутрь.
	vec2 dir = p / max(length(p), 0.0001);
	float ca = chromatic_aberration * (0.25 + r2 * 2.0);
	vec2 uv_g = vec2(warped.x / aspect + 0.5, warped.y + 0.5);
	vec2 uv_r = vec2((warped.x + dir.x * ca) / aspect + 0.5, warped.y + dir.y * ca + 0.5);
	vec2 uv_b = vec2((warped.x - dir.x * ca) / aspect + 0.5, warped.y - dir.y * ca + 0.5);
	vec3 col;
	col.r = sample_scene(uv_r).r;
	col.g = sample_scene(uv_g).g;
	col.b = sample_scene(uv_b).b;

	// Виньетка.
	float vig = 1.0 - vignette_strength * smoothstep(vignette_start, vignette_end, length(p));
	col *= vig;

	// Приглушение насыщенности (тёмный реализм).
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(vec3(luma), col, saturation);

	// Зерно плёнки на экранный пиксель.
	float t = floor(TIME * grain_speed);
	vec2 cell = floor(FRAGCOORD.xy) + vec2(t * 17.0, t * 31.0);
	float n = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
	col += (n - 0.5) * grain_amount * (1.15 - 0.55 * luma);

	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
