shader_type spatial;
uniform vec3 pigment : source_color;
uniform float metal;
uniform float rough;
uniform int surface_kind;
varying vec3 local;
varying vec3 face;

void vertex() {
	local = VERTEX;
	face = NORMAL;
}

float noise_at(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.), vec2(1.), fract(p));
	vec4 k = dot(i, vec2(37.1, 91.7)) + vec4(0.,37.1,91.7,128.8);
	vec4 h = fract(sin(k)*4375.3);
	return mix(mix(h.x,h.y,f.x), mix(h.z,h.w,f.x), f.y);
}

void fragment() {
	vec3 axis = abs(face);
	vec2 p = axis.y > max(axis.x,axis.z) ? local.xz : (axis.x > axis.z ? local.zy : local.xy);
	float fade = 1.0 - smoothstep(0.001,0.012,length(fwidth(p)));
	float dust = noise_at(p*34.0);
	float grain = (noise_at(p*370.0)-0.5)*fade;
	float wear = smoothstep(0.83,0.99, noise_at(p*vec2(48.,311.))) * fade;
	vec3 col = pigment * (0.87 + dust*0.25 + grain*0.32);
	if (surface_kind == 1) {
		float band = noise_at(vec2(p.x*3.,p.y*115. + 2.8*dust));
		col *= (0.67+band*0.62);
	} else if (surface_kind == 2) {
		vec2 weave = sin(p * 2500.0);
		col *= 1.0 + weave.x*weave.y*0.21*fade;
	} else {
		col = mix(col,vec3(0.37),wear * metal * 0.26);
	}
	ALBEDO = col;
	ROUGHNESS = clamp(rough + 0.18*(dust-0.5) + grain*0.12 - 0.14*wear,0.25,1.0);
	METALLIC = metal;
}
