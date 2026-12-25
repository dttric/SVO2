shader_type spatial;

// Тёмное покрытие пола с неоновой сеткой, привязанной к мировым координатам.

uniform vec3 base_color : source_color = vec3(0.055, 0.065, 0.09);
uniform vec3 minor_line_color : source_color = vec3(0.1, 0.3, 0.42);
uniform vec3 major_line_color : source_color = vec3(0.15, 0.75, 1.0);
uniform float cell_size = 2.0;
uniform float major_every = 4.0;
uniform float minor_width = 0.02;
uniform float major_width = 0.006;
uniform float emission_strength = 0.8;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_factor(vec2 coord, float width) {
	vec2 grid = abs(fract(coord - 0.5) - 0.5);
	vec2 aa = fwidth(coord);
	float dist = min(grid.x, grid.y);
	float w = max(width, max(aa.x, aa.y));
	return 1.0 - smoothstep(0.0, w, dist);
}

void fragment() {
	vec2 p = world_position.xz / cell_size;
	float minor = grid_factor(p, minor_width);
	float major = grid_factor(p / major_every, major_width);

	float line = clamp(max(minor * 0.45, major), 0.0, 1.0);
	vec3 line_color = mix(minor_line_color, major_line_color, major);

	ALBEDO = mix(base_color, line_color, line);
	EMISSION = line_color * line * emission_strength;
	ROUGHNESS = 0.78 - 0.25 * line;
	METALLIC = 0.1;
}
