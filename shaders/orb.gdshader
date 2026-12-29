shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, fog_disabled, shadows_disabled;
global uniform float sh_time;
uniform vec3 tint = vec3(0.12, 0.7, 1.0);
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
void fragment() {
	float f = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float n = texture(tex_noise, UV * vec2(2.0, 1.0) + vec2(sh_time * 0.11, -sh_time * 0.17)).r;
	float n2 = texture(tex_noise, UV * vec2(3.0, 2.0) - vec2(sh_time * 0.15, sh_time * 0.07)).g;
	float rim = pow(1.0 - f, 2.2);
	float core = pow(f, 6.0);
	float veins = smoothstep(0.10, 0.0, abs(n - n2)) * (0.3 + rim);
	ALBEDO = tint * (rim * 1.6 + veins * 1.3) + vec3(0.8, 1.0, 1.0) * core * (1.1 + 0.3 * sin(sh_time * 5.0)) * smoothstep(0.0, 0.12, f);
}
