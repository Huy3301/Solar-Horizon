shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
global uniform float sh_time;
uniform vec3 tint = vec3(1.0, 0.7, 0.3);
uniform float len = 4.0;
void fragment() {
	float rim = abs(dot(NORMAL, VIEW));
	float pulse = 0.75 + 0.25 * sin(UV.y * len * 9.0 - sh_time * 70.0);
	ALBEDO = mix(tint, vec3(1.0), pow(rim, 5.0)) * pow(rim, 1.4) * pulse * 2.2;
}
