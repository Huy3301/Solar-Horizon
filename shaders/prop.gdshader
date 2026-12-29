shader_type spatial;
render_mode ambient_light_disabled, cull_back;
// Buildings, probes, relics: vertex colour + occlusion, UV2 = roughness / metallic-or-lamp.
#include "res://shaders/lib/lit.gdshaderinc"
#include "res://shaders/lib/sunmap.gdshaderinc"
#include "res://shaders/lib/sunlit.gdshaderinc"
#include "res://shaders/lib/scan.gdshaderinc"
#include "res://shaders/lib/contact.gdshaderinc"

global uniform float sh_time;
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float grime = 0.5;
uniform vec3 dust_color = vec3(0.5, 0.4, 0.3);
uniform float dust = 0.0;              // settles on upward faces
uniform vec3 lamp_tint = vec3(1.0);
uniform float lamp = 1.0;
uniform float pulse = 0.0;             // alien script breathes
uniform float selected = 0.0;
uniform float edge = 0.0;              // its edge catches light from behind: for something small and pale before dark ground

varying vec3 v_ins;
varying vec3 v_tr;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 ins, tr;
	atm_aerial(CAMERA_POSITION_WORLD, wp, 4, ins, tr);
	v_ins = ins;
	v_tr = tr;
	v_lit = sun_left(wp);
}

void fragment() {
	vec3 al = COLOR.rgb;
	float ao = COLOR.a;
	float rough = UV2.x;
	float metal = clamp(UV2.y, 0.0, 1.0);
	float glow = max(UV2.y - 1.001, 0.0);
	if (glow > 0.0) {
		metal = 0.0;
	}
	vec3 nw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 vw = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec4 n1 = texture(tex_noise, UV * 0.13);
	vec4 n2 = texture(tex_noise, UV.yx * 0.71);
	float d = (n1.r * 0.6 + n2.a * 0.4 - 0.5) * grime;
	al *= 1.0 + d * 0.45;
	al = mix(al, dust_color, clamp(dust * (smoothstep(0.2, 0.95, dot(nw, sh_up)) * 0.75 + 0.35 * (1.0 - ao)) * (0.6 + n1.r), 0.0, 0.9));
	rough = calm_rough(NORMAL, clamp(rough + d * 0.35 + dust * 0.2, 0.05, 1.0));
	ALBEDO = al * v_tr * (glow > 0.0 ? 0.15 : 1.0);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.5;
	v_spec = SPECULAR;
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ao *= mix(1.0, contact(wp), smoothstep(0.3, 0.9, dot(nw, sh_up)));
	vec3 e = env_light(al, metal, rough, 0.5, ao, nw, vw);
	e += (sh_amb_sky * 0.5 + sh_sun_e * 0.03) * edge * pow(1.0 - clamp(dot(nw, vw), 0.0, 1.0), 2.5) * (dot(nw, sh_up) * 0.4 + 0.6);
	float br = 1.0 + pulse * 0.45 * sin(sh_time * 1.7 + UV.y * 1.1 + UV.x * 0.7);
	e = mix(e, COLOR.rgb * lamp_tint * glow * lamp * br, step(0.0001, glow));
	e += vec3(0.2, 0.75, 1.0) * selected * (0.25 + pow(1.0 - clamp(dot(nw, vw), 0.0, 1.0), 2.5) * 1.6);
	EMISSION = e * v_tr + v_ins + scan_ring(wp) * 0.7;
}
