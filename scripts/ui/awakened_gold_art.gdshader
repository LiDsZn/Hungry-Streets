shader_type canvas_item;
// A4 art-only luminance map: transparent pixels remain transparent.
// Underlying full-color dish and status assets stay unchanged on the board.
varying vec4 draw_tint;
void vertex() {
    draw_tint = COLOR;
}
void fragment() {
    vec4 source = texture(TEXTURE, UV);
    float lum = dot(source.rgb, vec3(0.2126, 0.7152, 0.0722));
    float t = clamp(lum, 0.0, 1.0) * 4.0;
    vec3 gold;
    if (t < 1.0) {
        gold = mix(vec3(0.14, 0.09, 0.025), vec3(0.42, 0.29, 0.07), t);
    } else if (t < 2.0) {
        gold = mix(vec3(0.42, 0.29, 0.07), vec3(0.73, 0.53, 0.17), t - 1.0);
    } else if (t < 3.0) {
        gold = mix(vec3(0.73, 0.53, 0.17), vec3(0.94, 0.78, 0.32), t - 2.0);
    } else {
        gold = mix(vec3(0.94, 0.78, 0.32), vec3(1.0, 0.94, 0.61), t - 3.0);
    }
    COLOR = vec4(gold, source.a) * draw_tint;
}
