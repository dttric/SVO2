shader_type spatial;

// Concrete aggregate, formwork and local wear in world space.
uniform vec3 base_color : source_color = vec3(0.235, 0.23, 0.215);
uniform vec3 dark_color : source_color = vec3(0.075, 0.075, 0.072);
uniform vec3 stain_color : source_color = vec3(0.125, 0.1, 0.065);
uniform float texel_density = 10.0;
uniform float panel_height = 1.25;
uniform float grime_height = 1.7;

varying vec3 world_position;
varying vec3 world_normal;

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

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Разворачиваем текстуру вдоль стены: u — горизонталь, v — высота.
	vec3 n = abs(world_normal);
	vec2 p = (n.x > n.z) ? vec2(world_position.z, -world_position.y) : vec2(world_position.x, -world_position.y);
	vec2 q = p;
	float lod = 1.0 - smoothstep(0.002, 0.05, length(fwidth(p)));
	float grit = (value_noise(p * 82.0)-0.5) * lod;
	float pits = smoothstep(0.71,0.96,value_noise(p*24.0));

	float grain = value_noise(q * 1.7) * 0.6 + value_noise(q * 5.3 + 7.0) * 0.4;
	vec3 col = mix(dark_color, base_color, smoothstep(0.25, 0.75, grain));

	// Грязные потёки от пола.
	float low = 1.0 - smoothstep(0.0, grime_height, world_position.y);
	float streak = value_noise(vec2(q.x * 4.0, q.y * 0.8));
	col = mix(col, stain_color, low * streak * 0.7);

	// Тёмные разводы и плесень выше.
	float blotch = smoothstep(0.62, 0.85, value_noise(q * 0.7 + vec2(3.0, 11.0)));
	col = mix(col, dark_color * 0.7, blotch * 0.5);

	// Горизонтальные швы опалубки.
	float seam = 1.0 - smoothstep(0.0, 0.03, abs(fract(world_position.y / panel_height) - 0.5) * panel_height);
	col = mix(col, dark_color * 0.6, seam * 0.8);

	col *= 1.0 + grit*0.52 - pits*0.28;
	vec2 bump = vec2(dFdx(grit - pits*0.4), dFdy(grit - pits*0.4));
	NORMAL = normalize(NORMAL + vec3(bump*0.14, 0.0));
	ALBEDO = col;
	ROUGHNESS = 0.83 + grit*0.16;
	METALLIC = 0.0;
}
