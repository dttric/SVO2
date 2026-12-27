shader_type spatial;

// Concrete aggregate, formwork and local wear in world space.
uniform vec3 base_color : source_color = vec3(0.19, 0.19, 0.18);
uniform vec3 dark_color : source_color = vec3(0.085, 0.085, 0.08);
uniform vec3 stain_color : source_color = vec3(0.1, 0.085, 0.06);
uniform float tile_size = 2.0;
uniform float seam_width = 0.012;
uniform float texel_density = 12.0;

varying vec3 world_position;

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
}

void fragment() {
	vec2 p = world_position.xz;

	vec2 q = p;
	float lod = 1.0 - smoothstep(0.002, 0.05, length(fwidth(p)));
	float grit = (value_noise(p * 82.0)-0.5) * lod;
	float pits = smoothstep(0.71,0.96,value_noise(p*24.0));

	float n1 = value_noise(q * 0.8);
	float n2 = value_noise(q * 2.7 + 13.0);
	float n3 = value_noise(q * 7.0 + 3.0);
	float grain = n1 * 0.55 + n2 * 0.3 + n3 * 0.15;
	vec3 col = mix(dark_color, base_color, smoothstep(0.2, 0.85, grain));

	// Маслянистые пятна и грязь.
	float stain = smoothstep(0.6, 0.85, value_noise(q * 0.33 + vec2(5.0, 9.0)));
	col = mix(col, stain_color, stain * 0.55);

	// Швы плит.
	vec2 tile = fract(p / tile_size);
	vec2 edge = min(tile, 1.0 - tile);
	float seam = 1.0 - smoothstep(0.0, seam_width, min(edge.x, edge.y));
	col = mix(col, dark_color * 0.45, seam);

	col *= 1.0 + grit*0.52 - pits*0.28;
	vec2 bump = vec2(dFdx(grit - pits*0.4), dFdy(grit - pits*0.4));
	NORMAL = normalize(NORMAL + vec3(bump*0.14, 0.0));
	ALBEDO = col;
	ROUGHNESS = clamp(0.77 - 0.46*stain + 0.15*grit + 0.2*seam, 0.21, 0.98);
	METALLIC = 0.0;
}
