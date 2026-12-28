shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, blend_add, fog_disabled, shadows_disabled;
// Yale Bright Star Catalogue. VERTEX = direction, UV = quad corner, CUSTOM0.rgb = tint, CUSTOM0.a = brightness.

global uniform mat4 sh_inertial;
global uniform float sh_time;
uniform float gain = 1.0;
uniform float twinkle = 0.0;
uniform float px = 1.0;                // size multiplier for the current resolution
varying vec3 v_c;
varying float v_core;

void vertex() {
	vec3 dv = (VIEW_MATRIX * vec4((sh_inertial * vec4(VERTEX, 0.0)).xyz, 0.0)).xyz;
	vec4 cp = PROJECTION_MATRIX * vec4(dv * 100.0, 1.0);
	float b = CUSTOM0.a * CUSTOM0.a * 6.0;
	float tw = 1.0 + twinkle * sin(sh_time * (5.0 + 7.0 * fract(VERTEX.x * 91.7)) + VERTEX.y * 400.0) * 0.55;
	b *= gain * tw;
	// faint stars shrink in brightness, bright ones in area: never below about one pixel
	float size = clamp(1.35 + 2.4 * sqrt(max(b, 0.0)), 1.35, 9.0) * px;
	cp.xy += UV * size * cp.w * 2.0 / VIEWPORT_SIZE;
	cp.z = 0.0;
	POSITION = b < 0.002 ? vec4(2.0, 2.0, 0.0, 1.0) : cp;
	v_c = CUSTOM0.rgb * min(b, 3.0) * mix(1.0, 1.7, smoothstep(1.5, 6.0, size / px));
	v_core = size;
}

void fragment() {
	float r = length(UV);
	float g = exp(-r * r * mix(4.0, 16.0, smoothstep(1.5, 6.0, v_core))) + 0.07 * exp(-r * 4.0) * smoothstep(3.0, 7.0, v_core);
	ALBEDO = v_c * g * smoothstep(1.0, 0.6, r);
}
