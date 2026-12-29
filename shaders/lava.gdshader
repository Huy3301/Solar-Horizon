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
// A line of light along n = 0. From afar it gets no thinner than a pixel, but fainter, or it would sparkle.
float seam(float n, float wide) {
	float w = max(wide, fwidth(n) * 0.8);
	return exp(-n * n / (w * w)) * wide / w;
}
void fragment() {
	vec2 q = v_p / 27.0;
	vec2 w = texture(tex_noise, q * 0.35 + sh_time * 0.0013).ra - 0.5;
	float fine = texture(tex_noise, q * 3.1 + w * 0.6).r;
	float edge = length(v_p) / radius + (fine - 0.5) * 0.10 + w.x * 0.10;
	// Two sorts of plates, large ones and what they break into, with cracks between them.
	float large = texture(tex_noise, q * 0.62 + w * 0.30 + vec2(sh_time * 0.0021, 0.0)).g - 0.54;
	float small = texture(tex_noise, q * 1.55 + w * 0.55 - vec2(0.0, sh_time * 0.0017)).a - 0.47;
	float open = 0.5 + 0.5 * sin(sh_time * 0.35 + w.y * 26.0);               // now here, now there they come apart
	float crack = max(seam(large, 0.024 + 0.014 * open), seam(small, 0.018 + 0.010 * open) * (0.35 + 0.65 * smoothstep(0.35, 0.65, fine)));
	float shore = smoothstep(0.93, 0.985, edge) * smoothstep(0.30, 0.62, fine + 0.25 * open);      // the crust breaks where it touches the rim
	float near = 0.22 * exp(-abs(large) * 11.0) + 0.10 * exp(-abs(small) * 9.0) + 0.20 * smoothstep(0.72, 0.98, edge);
	float heat = clamp(max(crack, shore * 0.62) + near, 0.0, 1.0);
	vec3 crust = vec3(0.034, 0.027, 0.025) * (0.55 + fine);
	ALBEDO = crust * (1.0 - heat);
	ROUGHNESS = 0.50 + 0.40 * fine;
	v_spec = SPECULAR;
	// red heat, then orange; yellow only where a crack gapes
	vec3 hot = vec3(1.55, 0.075, 0.004) * heat * heat + vec3(2.1, 0.80, 0.055) * smoothstep(0.38, 0.95, heat) + vec3(0.9, 0.75, 0.30) * smoothstep(0.86, 1.0, heat);
	vec3 vw = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	EMISSION = hot * 1.35 + env_light(crust, 0.0, 0.7, 0.5, 1.0, sh_up, vw);
	if (edge > 1.0) {
		discard;
	}
}
