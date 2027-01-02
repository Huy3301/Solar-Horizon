shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, skip_vertex_transform, cull_disabled;
// Boot prints: a sunken sole with ridges inside a little wall of pushed-up dust. The ground below is already lit,
// so only the shadows of that relief are drawn on top of it.
#include "res://shaders/lib/sunmap.gdshaderinc"
global uniform vec3 sh_sun_dir;
uniform float contrast = 1.0;      // hard shadows without air, soft ones in haze
varying vec3 v_sun;                // in the axes of the print: x right, y up, z back
varying vec2 v_p;                  // metres
varying float v_k;
varying float v_lit;

void vertex() {
	mat3 m = mat3(MODEL_MATRIX);
	v_sun = sh_sun_dir * m;
	v_p = VERTEX.xz;
	v_lit = sun_left(MODEL_MATRIX[3].xyz);
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = length(v);
	v_k = INSTANCE_CUSTOM.r * contrast * (1.0 - smoothstep(24.0, 45.0, d));
	VERTEX = v * (1.0 - 0.08 / max(d, 0.4));      // a hand's width towards the eye: the ground mesh is coarser than the ground
}

// Distance to the edge of the sole in metres, negative inside.
float sole(vec2 p) {
	float toe = (length((p - vec2(0.0, -0.055)) / vec2(0.076, 0.122)) - 1.0) * 0.076;
	float heel = (length((p - vec2(0.0, 0.112)) / vec2(0.061, 0.070)) - 1.0) * 0.061;
	return min(toe, heel);
}

float relief(vec2 p) {
	float d = sole(p);
	float sunk = smoothstep(0.007, -0.009, d);
	float wall = smoothstep(0.060, 0.006, d) * (1.0 - sunk);
	float ridge = 0.5 + 0.5 * cos(p.y * 210.0);
	return wall * 0.009 - sunk * (0.026 - 0.009 * ridge);
}

void fragment() {
	vec2 w = max(fwidth(v_p), vec2(0.004));
	vec2 slope = vec2(relief(v_p + vec2(w.x, 0.0)) - relief(v_p - vec2(w.x, 0.0)),
		relief(v_p + vec2(0.0, w.y)) - relief(v_p - vec2(0.0, w.y))) / (2.0 * w);
	float dark = clamp(1.35 * dot(slope, v_sun.xz) / max(v_sun.y, 0.22), 0.0, 0.90) * smoothstep(-0.05, 0.05, v_sun.y) * v_lit;
	dark = max(dark, 0.36 * smoothstep(0.004, -0.012, sole(v_p)));
	ALBEDO = vec3(0.0);
	ALPHA = dark * v_k;
}
