shader_type spatial;
render_mode ambient_light_disabled, cull_disabled, specular_disabled, alpha_to_coverage;
// Leaf cards. Light wraps around and shines through, wind comes in slow gusts.
// Their outline is in the picture, not in the mesh. Coverage hands it to the edge smoothing all the same, so blades do
// not crawl, and from afar they do not get thinner.
#include "res://shaders/lib/lit.gdshaderinc"
#include "res://shaders/lib/sunmap.gdshaderinc"
global uniform float sh_time;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float reach = 50.0;
uniform float flutter = 0.1;
varying vec3 v_ins;
varying vec3 v_tr;
varying float v_tone;
varying float v_h;
varying float v_lit;
uniform vec3 tone = vec3(1.0);
uniform vec3 root = vec3(1.0);
uniform vec3 tip = vec3(1.0);
uniform float saturation = 1.0;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float d = distance(o, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);                 // of the player, for the shadow as well
	VERTEX *= smoothstep(reach, reach * mix(0.65, 0.9, INSTANCE_CUSTOM.x), d);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = sin(sh_time * 0.7 + wp.x * 0.05 + wp.z * 0.03) * 0.5 + 0.6;
	float w = COLOR.a * flutter * gust;
	VERTEX.x += w * (sin(sh_time * 2.3 + wp.x * 0.9 + INSTANCE_CUSTOM.y * 9.0) + 0.6);
	VERTEX.z += w * cos(sh_time * 1.9 + wp.z * 0.8 + VERTEX.y);
	vec3 ins, tr;
	atm_aerial(CAMERA_POSITION_WORLD, wp, 4, ins, tr);
	v_ins = ins;
	v_tr = tr;
	v_h = COLOR.a / 0.6;
	v_lit = sun_left(wp);
	v_tone = COLOR.r * mix(0.8, 1.15, INSTANCE_CUSTOM.y);
}

void fragment() {
	vec4 c = texture(tex, UV);
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = IN_SHADOW_PASS ? 0.38 : 0.12;
	ALPHA_ANTIALIASING_EDGE = 0.26;                     // on top of the threshold: together 0.38 again
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(tex, 0));
	vec3 al = mix(vec3(dot(c.rgb, vec3(0.3333))), c.rgb, saturation) * tone * v_tone;
	al = mix(al * root, al, smoothstep(0.0, 0.6, v_h)) * mix(vec3(1.0), tip, smoothstep(0.35, 1.05, v_h));
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec3 nw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	ALBEDO = al * v_tr;
	ROUGHNESS = 0.9;
	EMISSION = env_diffuse(nw) * al / A_PI * mix(0.7, 1.0, v_tone) * v_tr + v_ins;
	BACKLIGHT = al * 0.4;
}

void light() {
	float l = dot(NORMAL, LIGHT);
	float front = clamp((l + 0.35) / 1.35, 0.0, 1.0);
	float through = clamp(-dot(VIEW, LIGHT), 0.0, 1.0);
	float a = LIGHT_IS_DIRECTIONAL ? ATTENUATION * v_lit : ATTENUATION;
	DIFFUSE_LIGHT += (front + pow(through, 4.0) * 0.55) * a * LIGHT_COLOR / A_PI;
}
