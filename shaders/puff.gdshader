shader_type spatial;
render_mode unshaded, depth_draw_never, blend_mix, cull_disabled, fog_disabled, shadows_disabled;
// Billboard dust: noise-eroded, lit by sky and sun like everything else.
#include "res://shaders/lib/lit.gdshaderinc"
#include "res://shaders/lib/sunmap.gdshaderinc"
uniform vec3 color = vec3(0.33, 0.22, 0.13);
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
varying float v_seed;
varying vec3 v_light;

void vertex() {
	mat4 mw = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float a = INSTANCE_CUSTOM.x;
	mw = mw * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * mw * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	v_seed = fract(float(INSTANCE_ID) * 0.618);
	vec3 wp = MODEL_MATRIX[3].xyz - sh_center;
	float r = length(wp);
	float mus = dot(wp / r, sh_sun_dir);
	vec3 sun = sh_atm_top > 0.0 ? atm_sun_t(r, mus) * sh_sun_e : sh_sun_e * smoothstep(-0.01, 0.01, mus);
	v_light = (sun * sun_left(MODEL_MATRIX[3].xyz) * 0.42 + sh_amb_sky * 0.8 + sh_amb_ground * sh_ground_k * 0.5) / A_PI;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float n = texture(tex_noise, UV * 0.55 + vec2(v_seed, v_seed * 7.0)).r;
	float d = smoothstep(1.0, 0.15, r + (n - 0.5) * 0.75);
	ALBEDO = color * v_light * (0.75 + 0.5 * n);
	ALPHA = d * COLOR.a * 0.38;
}
