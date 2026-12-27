shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled;

// Optical zero in lens space. The glass clips the reticle as the eye moves off-axis.
uniform vec3 zero_point = vec3(0.0, -0.085, -30.0);
varying vec3 sight_ray;

void vertex() {
	sight_ray = (MODELVIEW_MATRIX * vec4(zero_point, 1.0)).xyz;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) discard;
	float angle = length(normalize(sight_ray) + VIEW);
	float soft = max(0.001, fwidth(angle) * 0.55);
	float core = 1.0 - smoothstep(0.004 - soft, 0.004 + soft, angle);
	float glow = exp(-angle * 140.0);
	float edge = smoothstep(0.64, 1.0, r);
	float glint = pow(max(0.0, 0.6 - p.y * 0.4), 5.0);
	vec3 tint = mix(vec3(0.04, 0.22, 0.26), vec3(0.35, 0.61, 0.69), glint);
	ALBEDO = mix(tint, vec3(1.0, 0.018, 0.004), min(1.0, core + 2.7 * glow));
	EMISSION = vec3(2.4, 0.04, 0.002) * (core + glow * 0.55);
	ALPHA = clamp(0.045 + 0.2 * edge + 0.12 * glint + core + 0.55 * glow, 0.0, 1.0);
}
