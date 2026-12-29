shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
// A window into somebody else's sky.
global uniform float sh_time;
uniform float open = 0.0;
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform samplerCube tex_sky : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

float star(vec3 d, float scale) {
	vec3 p = d * scale;
	vec3 c = floor(p);
	vec3 h = fract(sin(vec3(dot(c, vec3(12.99, 78.23, 37.7)), dot(c, vec3(39.3, 11.1, 83.1)), dot(c, vec3(73.1, 52.2, 9.1)))) * 43758.5453);
	float r = distance(fract(p), h * 0.8 + 0.1);
	return pow(h.x, 9.0) * smoothstep(0.10, 0.0, r);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float n = texture(tex_noise, vec2(a / TAU * 3.0 + sh_time * 0.02, r * 0.7 - sh_time * 0.12)).r;
	float n2 = texture(tex_noise, p * 0.6 + vec2(sh_time * 0.017, -sh_time * 0.013)).a;
	float lim = open * 1.12 + (n - 0.5) * 0.25 * (1.0 - open);
	float inside = smoothstep(lim, lim - 0.06, r) * smoothstep(1.0, 0.985, r);
	vec3 vd = normalize((INV_VIEW_MATRIX * vec4(-VIEW, 0.0)).xyz);
	vec3 q = normalize(vd + vec3(p * 0.12 * (n2 - 0.5), 0.0));
	q = vec3(q.z, -q.x, q.y);
	vec3 neb = texture(tex_sky, q).rgb;
	vec3 sky = neb.brg * vec3(1.8, 1.2, 2.6) * 1.6 + vec3(0.05, 0.02, 0.09) + vec3(0.10, 0.30, 0.42) * pow(n2, 2.0);
	sky += vec3(0.95, 0.97, 1.0) * (star(q, 60.0) * 2.4 + star(q.zxy, 110.0) * 1.4);
	float rim = smoothstep(0.66, 1.0, r) * (0.5 + 1.2 * n);
	float front = exp(-abs(r - lim) * 18.0) * (1.0 - smoothstep(0.96, 1.0, open));
	vec3 c = sky + vec3(0.15, 0.75, 1.1) * (rim * 1.3 + front * 2.5) + vec3(0.6, 0.9, 1.0) * exp(-r * r * 9.0) * 0.25;
	ALBEDO = c;
	ALPHA = clamp(inside + front * step(r, 1.0), 0.0, 1.0);
}
