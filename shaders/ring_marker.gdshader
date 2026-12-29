shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_never, fog_disabled, shadows_disabled;
global uniform float sh_time;
uniform float level = 1.0;
uniform vec3 tint = vec3(1.0, 0.45, 0.12);
varying float v_d;

void vertex() {
	v_d = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	// Broaden the four aiming marks on the active gate, using the torus itself.
	float axis = abs(fract(UV.x * 4.0 + 0.5) - 0.5);
	float tab = 1.0 - smoothstep(0.0, 0.082, axis);
	float guide = smoothstep(0.4, 1.0, level);
	VERTEX += NORMAL * (clamp(v_d * 0.0014 - 0.15, 0.0, 6.0) + guide * (0.28 + 0.85 * tab));
}

void fragment() {
	float axis = abs(fract(UV.x * 4.0 + 0.5) - 0.5);
	float tab = 1.0 - smoothstep(0.023, 0.034, axis);
	float gap = smoothstep(0.045, 0.051, axis) * (1.0 - smoothstep(0.075, 0.081, axis));
	float run = 0.5 + 0.5 * cos(axis * TAU * 2.0 + sh_time * 4.0);
	float face = abs(dot(NORMAL, VIEW));
	float core = smoothstep(0.91, 0.995, face);
	// A saturated rim against bright cloud and a moving line of light against the night sky.
	vec3 rim = tint * tint * (0.9 + 0.65 * run);
	vec3 light = mix(rim, vec3(1.8, 1.65, 1.3), max(tab, core * (0.22 + 0.45 * run)));
	ALBEDO = mix(light, vec3(0.023, 0.036, 0.05), gap);
	ALPHA = level * (0.78 + 0.22 * face) * (1.0 - smoothstep(5000.0, 9000.0, v_d));
}
