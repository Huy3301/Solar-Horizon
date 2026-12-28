shader_type spatial;
render_mode ambient_light_disabled, cull_back;
// Loki's crust: dark plates drifting on glowing rock.
#include "res://shaders/lib/lit.gdshaderinc"
#include "res://shaders/lib/sunmap.gdshaderinc"
#include "res://shaders/lib/sunlit.gdshaderinc"
global uniform float sh_time;
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float radius = 26.0;
varying vec2 v_p;
void vertex() {
	v_p = VERTEX.xz;
	VERTEX.y += sin(v_p.x * 0.4 + sh_time * 0.5) * 0.05 + sin(v_p.y * 0.33 - sh_time * 0.4) * 0.05;
	v_lit = sun_left((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}
void fragment() {
	vec2 q = v_p / 27.0;
	vec2 w = texture(tex_noise, q * 0.35 + sh_time * 0.0013).ra - 0.5;
	float cells = texture(tex_noise, q + w * 0.35 + vec2(sh_time * 0.0021, 0.0)).g;
	float fine = texture(tex_noise, q * 3.1 + w * 0.6).r;
	float edge = length(v_p) / radius + (fine - 0.5) * 0.16;
	float crack = smoothstep(0.42, 0.16, cells + (fine - 0.5) * 0.35);
	crack = max(crack, smoothstep(0.80, 0.97, edge) * 0.9);
	float heat = crack * (0.75 + 0.25 * sin(sh_time * 0.9 + w.x * 20.0)) + 0.05;
	vec3 crust = vec3(0.035, 0.028, 0.026) * (0.6 + fine);
	ALBEDO = crust * (1.0 - heat);
	ROUGHNESS = 0.55 + 0.35 * fine;
	v_spec = SPECULAR;
	vec3 hot = mix(vec3(0.9, 0.06, 0.005), vec3(2.6, 0.95, 0.18), smoothstep(0.25, 0.9, heat));
	vec3 vw = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	EMISSION = hot * heat * 1.5 + env_light(crust, 0.0, 0.7, 0.5, 1.0, sh_up, vw);
	if (edge > 1.0) {
		discard;
	}
}
