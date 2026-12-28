shader_type canvas_item;
render_mode unshaded;

// Экранные эффекты потери здоровья в дезматче:
//  - мгновенная красно-кровавая вспышка по краям и лёгкий тинт кадра при попадании;
//  - нарастающая «кровавая» виньетка, пульс сердца, обесцвечивание и туннельное
//    зрение при низком HP;
//  - потемнение и уход в тёмно-красный при смерти.
// Наложение читает готовый кадр (после линзы bodycam) и рисуется под остальным HUD,
// поэтому прицел, виджет здоровья и панели остаются чёткими.

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;

group_uniforms damage;
uniform float damage_flash : hint_range(0.0, 1.0) = 0.0;
uniform float low_health : hint_range(0.0, 1.0) = 0.0;
uniform float death : hint_range(0.0, 1.0) = 0.0;
uniform float pulse_rate : hint_range(0.2, 3.0) = 0.85;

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

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * value_noise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float aspect = SCREEN_PIXEL_SIZE.y / max(SCREEN_PIXEL_SIZE.x, 0.0001);
	vec2 p = vec2((uv.x - 0.5) * aspect, uv.y - 0.5);
	float r = length(p);

	// Лёгкий «удар» объектива при попадании: кадр на мгновение приближается.
	float punch = 1.0 - 0.020 * damage_flash - 0.030 * death;
	vec2 sample_uv = (uv - 0.5) * punch + 0.5;
	vec3 col = texture(screen_texture, sample_uv).rgb;

	// Органическая маска «крови»: крупные пятна + мелкие брызги, прижатые к краям.
	float blotch = fbm(p * 3.4 + vec2(4.2, 1.7));
	float speck = fbm(p * 11.0 - vec2(2.3, 6.1));
	float field = r + (blotch - 0.5) * 0.34 + (speck - 0.5) * 0.10;
	float bleed = smoothstep(0.30, 0.74, field);
	float hard_bleed = smoothstep(0.44, 0.88, field);

	// Сердцебиение: два толчка подряд, при низком HP пульс чаще.
	float t = TIME * pulse_rate * TAU;
	float beat = pow(max(sin(t), 0.0), 5.0) + 0.55 * pow(max(sin(t - 1.15), 0.0), 7.0);
	beat = clamp(beat, 0.0, 1.0);
	float pain = low_health * (0.70 + 0.30 * beat);

	// Обесцвечивание: серость растёт с потерей HP, при смерти кадр почти ч/б.
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	float drain = clamp(low_health * 0.45 + damage_flash * 0.22 + death * 0.92, 0.0, 1.0);
	col = mix(col, vec3(luma), drain);

	// Красный тинт всего кадра в момент попадания.
	col = mix(col, vec3(0.60, 0.04, 0.03), damage_flash * 0.15);

	// Кровавая виньетка по краям (пульсирует при низком HP, вспыхивает от удара).
	float edge_blood = clamp(
		bleed * (pain * 0.72 + damage_flash * 0.52 + death * 0.80)
		+ hard_bleed * (low_health * 0.16 + death * 0.32),
		0.0, 1.0);
	vec3 blood_col = mix(vec3(0.46, 0.015, 0.012), vec3(0.06, 0.0, 0.0), smoothstep(0.35, 1.0, field));
	col = mix(col, blood_col, edge_blood);

	// Туннельное зрение и потемнение к смерти.
	float tunnel = smoothstep(0.28, 0.95, r) * (low_health * 0.36 + death * 0.55);
	col *= 1.0 - clamp(tunnel + death * 0.34, 0.0, 0.88);
	col = mix(col, vec3(0.05, 0.0, 0.0), death * 0.55);

	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
