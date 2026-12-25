shader_type spatial;
render_mode cull_disabled;

// Мишень: концентрические кольца рисуются в шейдере, без текстур.
// Параметр flash подсвечивает мишень в момент попадания.

uniform vec4 color_paper : source_color = vec4(0.68, 0.64, 0.55, 1.0);
uniform vec4 color_accent : source_color = vec4(0.55, 0.12, 0.08, 1.0);
uniform vec4 color_center : source_color = vec4(0.72, 0.58, 0.22, 1.0);
uniform float emission_energy : hint_range(0.0, 4.0) = 0.04;
uniform float flash : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}

	float bands = 5.0;
	float band = floor(r * bands);
	float f = fract(r * bands);

	// Чередуем светлые и красные кольца.
	float odd = step(0.5, mod(band, 2.0));
	vec3 col = mix(color_paper.rgb, color_accent.rgb, odd);

	// Тонкие тёмные разделители между кольцами.
	float separator = 1.0 - smoothstep(0.0, 0.07, min(f, 1.0 - f));
	col = mix(col, vec3(0.04, 0.04, 0.05), separator * 0.85);

	// Золотой «десяток» в центре.
	float center_mask = 1.0 - smoothstep(0.15, 0.18, r);
	col = mix(col, color_center.rgb, center_mask);

	col = mix(col, vec3(1.0), flash);

	ALBEDO = col;
	ROUGHNESS = 0.65;
	EMISSION = col * (emission_energy + flash * 2.5);
}
