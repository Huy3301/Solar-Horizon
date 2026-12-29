shader_type spatial;
render_mode ambient_light_disabled, cull_back;
#include "res://shaders/lib/lit.gdshaderinc"
#include "res://shaders/lib/sunmap.gdshaderinc"
#define MATT
#include "res://shaders/lib/sunlit.gdshaderinc"
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float reach = 50.0;
varying vec3 v_ins;
varying vec3 v_tr;
varying vec3 v_p;
void vertex() {
	float d = distance(MODEL_MATRIX[3].xyz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	v_p = VERTEX;
	VERTEX *= smoothstep(reach, reach * mix(0.65, 0.9, INSTANCE_CUSTOM.x), d);
	vec3 ins, tr;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	atm_aerial(CAMERA_POSITION_WORLD, wp, 4, ins, tr);
	v_ins = ins;
	v_tr = tr;
	v_lit = sun_left(wp);
}
void fragment() {
	float a = atan(v_p.x, v_p.z);
	float n = texture(tex_noise, vec2(a * 0.32, v_p.y * 0.09)).r;
	float m = texture(tex_noise, vec2(a * 0.16, v_p.y * 0.05 + 0.4)).a;
	vec3 al = COLOR.rgb * mix(vec3(0.55, 0.45, 0.36), vec3(1.15), smoothstep(0.35, 0.6, m + (n - 0.5) * 0.5)) * (0.75 + 0.5 * n);
	vec3 nw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	ALBEDO = al * v_tr;
	ROUGHNESS = 0.9;
	EMISSION = env_diffuse(nw) * al / A_PI * v_tr + v_ins;
}
