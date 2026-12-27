shader_type canvas_item;

void fragment() {
	vec4 cast = texture(TEXTURE, UV);
	cast.a *= smoothstep(0.0, 0.13, UV.x) * (1.0 - smoothstep(0.60, 1.0, UV.y));
	COLOR = cast;
}
