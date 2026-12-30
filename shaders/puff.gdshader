shader_type spatial;
render_mode unshaded, depth_draw_never, blend_mix, cull_disabled, fog_disabled, shadows_disabled;
// Billboard dust: noise-eroded, lit by sky and sun like everything else, with a bright and a dark side like a real cloud.
#include "res://shaders/lib/lit.gdshaderinc"
#include "res://shaders/lib/sunmap.gdshaderinc"
uniform vec3 color = vec3(0.33, 0.22, 0.13);
uniform vec2 near_fade = vec2(1.5, 8.0);
uniform float dense = 0.38;
uniform float rise = 0.0;              // lifts the picture by this part of its size, so that it stands on the ground
uniform vec4 ground = vec4(0.0);       // a plane in which it fades out, instead of being cut off by the ground
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
varying float v_seed;
varying vec3 v_sun;
varying vec3 v_amb;
varying vec3 v_to_sun;                 // in the frame of the picture
varying float v_near;
varying float v_high;

void vertex() {
	mat4 mw = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float a = INSTANCE_CUSTOM.x;
	float size = length(MODEL_MATRIX[1].xyz);
	vec3 wp = MODEL_MATRIX[3].xyz - sh_center;
	float r = length(wp);
	mw[3].xyz += wp / r * rise * size;
	mw = mw * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * mw * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, size, 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	v_near = smoothstep(near_fade.x, near_fade.y, -MODELVIEW_MATRIX[3].z);
	v_high = 10.0;
	if (ground != vec4(0.0)) {
		v_high = dot(ground, INV_VIEW_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	}
	v_seed = fract(float(INSTANCE_ID) * 0.618);
	float mus = dot(wp / r, sh_sun_dir);
	vec3 sun = sh_atm_top > 0.0 ? atm_sun_t(r, mus) * sh_sun_e : sh_sun_e * smoothstep(-0.01, 0.01, mus);
	v_sun = sun * sun_left(MODEL_MATRIX[3].xyz) / A_PI;
	v_amb = (sh_amb_sky * 0.8 + sh_amb_ground * sh_ground_k * 0.5) / A_PI;
	vec3 s = (VIEW_MATRIX * vec4(sh_sun_dir, 0.0)).xyz;
	v_to_sun = vec3(cos(a) * s.x - sin(a) * s.y, sin(a) * s.x + cos(a) * s.y, s.z);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float n = texture(tex_noise, UV * 0.55 + vec2(v_seed, v_seed * 7.0)).r;
	float d = smoothstep(1.0, 0.15, r + (n - 0.5) * 0.85);
	vec3 bulge = normalize(vec3(p.x + (n - 0.5) * 0.9, -p.y + (n - 0.5) * 0.9, 0.55));
	float lit = 0.5 + 0.5 * dot(bulge, v_to_sun);
	ALBEDO = color * (v_amb * (0.8 + 0.4 * n) + v_sun * (0.12 + 0.55 * lit * lit));
	ALPHA = clamp(d * COLOR.a * dense * v_near * smoothstep(0.1, 2.2, v_high), 0.0, 1.0);
}
