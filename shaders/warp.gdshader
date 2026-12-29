shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled, shadows_disabled;
global uniform float sh_time;
uniform float level = 0.0;
uniform float warm = 0.0;

float h11(float p) {
	return fract(sin(p * 127.1) * 43758.5453);
}

void fragment() {
	vec3 c = vec3(0.0);
	for (int i = 0; i < 2; i++) {
		float n = i == 0 ? 90.0 : 150.0;
		float x = UV.x * n;
		float id = floor(x) + float(i) * 311.0;
		float f = fract(x) - 0.5;
		float r = h11(id);
		float sp = mix(1.2, 3.0, h11(id + 7.0)) * (0.4 + level);
		float t = fract(UV.y * mix(0.8, 1.6, r) + sh_time * sp + r * 17.0);
		float len = mix(0.02, 0.45, level) * mix(0.4, 1.0, h11(id + 3.0));
		float s = smoothstep(1.0 - len, 1.0, t) * step(t, 0.999);
		float w = mix(0.05, 0.30, UV.y);
		float on = step(1.0 - 0.45 * level, h11(id + 13.0));
		c += mix(vec3(0.55, 0.78, 1.0), vec3(1.0, 0.92, 0.85), r) * s * smoothstep(w, 0.0, abs(f)) * on;
	}
	c = mix(c, c * vec3(1.6, 0.7, 0.3), warm);
	ALBEDO = c * level * smoothstep(0.0, 0.18, UV.y) * smoothstep(1.0, 0.75, UV.y) * 0.9;
}
