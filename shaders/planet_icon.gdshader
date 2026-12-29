shader_type canvas_item;
render_mode unshaded;
// A small lit globe for the map and the codex.
#include "res://shaders/lib/grade.gdshaderinc"
uniform samplerCube tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 light = vec3(-0.78, 0.30, 0.55);
uniform float spin = 0.0;
uniform float tilt = 0.35;
uniform float dim = 0.0;
uniform vec3 rim = vec3(0.0);
uniform float star = 0.0;
uniform float gain = 1.0;
const float M = 1.35;                  // room around the globe for its glow

void fragment() {
	float shown = COLOR.a;
	vec2 p = (UV * 2.0 - 1.0) * M;
	float r = length(p);
	float aa = fwidth(r) * 1.2;
	float a = 1.0 - smoothstep(1.0 - aa, 1.0 + aa * 0.2, r);
	vec3 n = vec3(p.x, -p.y, sqrt(max(1.0 - r * r, 0.0)));
	if (star > 0.5) {
		float g = exp(-max(r - 1.0, 0.0) * 9.0);
		vec3 c = mix(vec3(1.0, 0.62, 0.20), vec3(1.0, 0.97, 0.86), pow(n.z, 0.6));
		COLOR = vec4(mix(vec3(1.0, 0.55, 0.16), c, a), max(a, g * 0.55) * (1.0 - smoothstep(1.2, M, r)));
	} else {
		float ct = cos(tilt), st = sin(tilt);
		vec3 q = vec3(ct * n.x - st * n.y, st * n.x + ct * n.y, n.z);
		float cs = cos(spin), ss = sin(spin);
		vec3 d = vec3(cs * q.x + ss * q.z, q.y, -ss * q.x + cs * q.z);
		vec3 c = pow(texture(tex, d).rgb, vec3(2.2));
		c = grade_albedo(c) * gain;
		vec3 l = normalize(light);
		float k = clamp(dot(n, l) * 1.08 + 0.03, 0.0, 1.0);
		vec3 o = c * k * 1.75 + c * 0.012;
		o += rim * pow(1.0 - n.z, 2.6) * smoothstep(-0.3, 0.5, dot(n, l)) * 0.7;
		o = o / (1.0 + dot(o, vec3(0.3333)) * 0.35);
		o = mix(o, vec3(dot(o, vec3(0.3, 0.6, 0.1))) * 0.45, dim);
		o = pow(max(o, 0.0), vec3(1.0 / 2.2));
		float halo = exp(-max(r - 1.0, 0.0) * 14.0) * smoothstep(-0.5, 0.8, dot(normalize(p) * vec2(1.0, -1.0), normalize(l.xy)));
		float ha = halo * dot(rim, vec3(0.3333)) * 0.55 * (1.0 - dim);
		COLOR = vec4(mix(pow(max(rim, 0.001), vec3(0.45)), o, a), max(a, ha * (1.0 - smoothstep(1.15, M, r))));
	}
	COLOR.a *= shown;
}
