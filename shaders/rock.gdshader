shader_type spatial;
render_mode ambient_light_disabled, cull_back;
// Scanned rocks, recoloured to belong to the world they lie on.
#include "res://shaders/lib/lit.gdshaderinc"
#include "res://shaders/lib/sunmap.gdshaderinc"
#include "res://shaders/lib/sunlit.gdshaderinc"
#include "res://shaders/lib/scan.gdshaderinc"
uniform sampler2D tex_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint = vec3(1.0);
uniform vec3 dust_color = vec3(0.3);
uniform float dust = 0.3;
uniform float rough_scale = 1.0;
varying vec3 v_ins;
varying vec3 v_tr;
varying float v_tone;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float d = distance(o, CAMERA_POSITION_WORLD);
	float reach = max(INSTANCE_CUSTOM.z, 1.0);
	VERTEX *= smoothstep(reach, reach * mix(0.72, 0.9, INSTANCE_CUSTOM.x), d);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 ins, tr;
	atm_aerial(CAMERA_POSITION_WORLD, wp, 4, ins, tr);
	v_ins = ins;
	v_tr = tr;
	v_tone = mix(0.72, 1.2, INSTANCE_CUSTOM.y);
	v_lit = sun_left(wp);
}

void fragment() {
	vec4 c = texture(tex_c, UV);
	vec3 n = texture(tex_n, UV).rgb;
	vec3 al = mix(vec3(dot(c.rgb, vec3(0.3333))), c.rgb, 0.35) * tint * v_tone;
	NORMAL_MAP = vec3(n.rg, 0.0);
	NORMAL_MAP_DEPTH = 1.2;
	vec3 nw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 vw = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float top = smoothstep(0.35, 0.9, dot(nw, sh_up) + (c.a - 0.8) * 0.3);
	al = mix(al, dust_color, top * dust * 0.85);
	float rough = clamp(n.b * rough_scale, 0.2, 1.0);
	ALBEDO = al * v_tr;
	ROUGHNESS = rough;
	SPECULAR = mix(0.5, 0.15, rough);
	v_spec = SPECULAR;
	EMISSION = env_light(al, 0.0, rough, 0.3, c.a, nw, vw) * v_tr + v_ins + scan_ring((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) * 0.7;
}
