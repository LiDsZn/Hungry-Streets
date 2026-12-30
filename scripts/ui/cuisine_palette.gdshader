shader_type canvas_item;
uniform vec3 cuisine_rgb = vec3(1.0, 0.52, 0.15);
varying vec4 draw_tint;
void vertex() {
	draw_tint = COLOR;
}
void fragment() {
	vec4 source = texture(TEXTURE, UV);
	float blue_mask = smoothstep(0.035, 0.10, source.b - source.r)
		* smoothstep(0.016, 0.06, source.b - source.g);
	vec3 styled = cuisine_rgb * clamp(source.b * 1.75, 0.0, 1.0);
	COLOR = vec4(mix(source.rgb, styled, blue_mask), source.a) * draw_tint;
}
