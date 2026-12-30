shader_type canvas_item;

// Display-only, selective hue/saturation/value palettes for existing RGBA guest frames.
// Inputs are sampled from the actual texture. Preserve alpha, outlines and facial marks;
// use body and dress masks independently rather than tinting an entire sprite.
uniform bool palette_enabled = false;
uniform vec4 body_hs = vec4(0.08, 0.06, 0.10, 0.50);
uniform vec2 body_v = vec2(0.55, 1.0);
uniform vec3 body_shift = vec3(0.0, 1.0, 1.0);
uniform vec4 dress_hs = vec4(0.65, 0.13, 0.20, 1.0);
uniform vec2 dress_v = vec2(0.24, 1.0);
uniform vec3 dress_shift = vec3(0.0, 1.0, 1.0);
varying vec4 sprite_tint;

void vertex() {
	// Canvas vertex COLOR includes the node's modulate/self_modulate (e.g. retirement fade).
	sprite_tint = COLOR;
}

vec3 as_hsv(vec3 c) {
	vec4 k = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, k.wz), vec4(c.gb, k.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw,c.r), vec4(c.r,p.yzx), step(p.x,c.r));
	float d = q.x - min(q.w,q.y);
	float eps = 0.000001;
	return vec3(abs(q.z + (q.w - q.y) / (6.0*d+eps)), d / (q.x+eps), q.x);
}

vec3 as_rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(0.0, 2.0/3.0, 1.0/3.0))*6.0-3.0);
	return c.z*mix(vec3(1.0), clamp(p-1.0,0.0,1.0), c.y);
}

float inside_range(float value, float low, float high, float margin) {
	// Soft palette boundaries preserve antialiased artwork and its detailed shading.
	float l = smoothstep(low-margin, low+margin, value);
	float h = 1.0 - smoothstep(high-margin, high+margin, value);
	if (high >= 0.999) { h=1.0; }
	return l*h;
}

float chroma_mask(vec3 hsv, vec4 hs, vec2 value_band) {
	float dist=abs(hsv.x-hs.x);
	dist=min(dist,1.0-dist);
	float hue=1.0-smoothstep(hs.y*0.72, hs.y+0.018, dist);
	float sat=inside_range(hsv.y,hs.z,hs.w,0.045);
	float val=inside_range(hsv.z,value_band.x,value_band.y,0.045);
	// Stable dark eyes, nose, mouth and line art stay in the original artwork palette.
	float dark_guard=smoothstep(0.18,0.27,hsv.z);
	return hue*sat*val*dark_guard;
}

vec3 replace_palette(vec3 hsv, vec3 shift) {
	return as_rgb(vec3(fract(hsv.x+shift.x),clamp(hsv.y*shift.y,0.0,1.0),clamp(hsv.z*shift.z,0.0,1.0)));
}

void fragment() {
	vec4 source=texture(TEXTURE,UV);
	vec3 rgb=source.rgb;
	if (palette_enabled && source.a > 0.0) {
		vec3 hsv=as_hsv(rgb);
		float body=chroma_mask(hsv,body_hs,body_v);
		float dress=chroma_mask(hsv,dress_hs,dress_v)*(1.0-body);
		rgb=mix(rgb,replace_palette(hsv,body_shift),body);
		rgb=mix(rgb,replace_palette(hsv,dress_shift),dress);
	}
	COLOR=vec4(rgb,source.a)*sprite_tint;
}
