shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
global uniform float sh_time;
uniform float level = 1.0;
uniform vec3 tint = vec3(1.0, 0.45, 0.12);
varying float v_d;
void vertex() {
	v_d = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	// keep the ring visible from afar
	VERTEX += NORMAL * clamp(v_d * 0.0011 - 0.2, 0.0, 6.0);
}
void fragment() {
	float r = abs(dot(NORMAL, VIEW));
	float run = 0.65 + 0.35 * sin(UV.x * TAU * 6.0 - sh_time * 5.0);
	ALBEDO = mix(tint, vec3(1.0), pow(r, 8.0) * 0.25) * (0.35 + 0.75 * r) * level * run * smoothstep(9000.0, 5000.0, v_d);
}
