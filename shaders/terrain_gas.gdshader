shader_type spatial;
render_mode skip_vertex_transform, ambient_light_disabled, cull_back;
// The cloud tops of Jupiter, Saturn, Uranus and Neptune. Their shape comes from heights like any ground; light goes
// into them and comes out again somewhere else, so they are soft where rock would be hard.
#define OWN_LIGHT
#include "res://shaders/lib/terrain.gdshaderinc"

global uniform float sh_time;
uniform vec3 tint_hi = vec3(1.05);           // the heads
uniform vec3 tint_lo = vec3(0.7, 0.5, 0.35);  // the hollows, where one looks down into warmer air
uniform float limb = 1.0;                     // the edge of the disc darkens, as on the globe that takes over farther out
uniform vec4 ring = vec4(0.0);                // inner, outer radius (in body radii), 1 if there is one
uniform sampler2D ring_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec4 v_soft;     // set in fragment() for light(): how thick and high the cloud is here, the shade of the rings, how far

void fragment() {
	vec3 d = normalize(v_dir);
	Around near = look_around(d);
	float dist = v_misc.z;
	vec3 gain = tile_gain(v_misc.xy) * (1.0 - v_misc.w);
	float var, cav;
	vec4 pat;
	vec2 buv;
	vec3 nb = macro_normal(d, near, gain, v_misc.y, var, cav, pat, buv);
	vec3 up = d * anchor;
	vec3 n = normalize(nb) * anchor;
	vec3 base = texture(tex_albedo, d).rgb;
	float far = smoothstep(60000.0, 400000.0, dist);          // from out there only the map counts
	float head = smoothstep(-0.42, 0.42, var);
	// the wind combs the clouds from west to east
	vec2 k = vec2(1.0 / 21000.0, 1.0 / 3300.0);
	vec2 gx = near.dx * k;
	vec2 gy = near.dy * k;
	float comb = textureGrad(tex_noise, (buv + vec2(sh_time * 9.0, 0.0)) * k, gx, gy).a;
	float fine = textureGrad(tex_noise, (buv + vec2(sh_time * 14.0, 0.0)) * k * 5.3, gx * 5.3, gy * 5.3).r;
	vec3 tone = mix(tint_lo, tint_hi, head) * (1.0 + (comb - 0.5) * 0.42 + (fine - 0.5) * 0.16);
	vec3 al = base * mix(tone, vec3(1.0), far * 0.9);
	float ao = clamp(1.0 + cav * 1.15, 0.30, 1.12);
	float rings = 1.0;
	if (ring.z > 0.5) {
		vec3 sb = anchor * sh_sun_dir;
		float t = -d.y / (abs(sb.y) > 1e-4 ? sb.y : 1e-4);
		float u = (length(d + sb * t) - ring.x) / (ring.y - ring.x);
		rings = 1.0 - 0.75 * textureLod(ring_tex, vec2(u, 0.5), 0.0).a * step(0.0, t) * step(0.0, u) * step(u, 1.0);
	}
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float edge = mix(1.0, 0.42 + 0.58 * pow(max(dot(up, v), 0.0), 0.45), far * limb);
	al = min(al, vec3(0.96)) * edge;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = al * v_trans;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	METALLIC = 0.0;
	v_soft = vec4(head, ao, rings, far);
	// what has bounced about inside fills every fold with some light
	float mus = max(dot(up, sh_sun_dir), 0.0);
	vec3 inner = v_sun * rings * (0.055 + 0.085 * head) * sqrt(mus) * (1.0 - far);
	float open = dot(n, up) * 0.5 + 0.5;
	EMISSION = al * (v_sky * mix(0.45, 1.0, open) * ao + inner + planet_shine(n) * ao) / A_PI * v_trans + v_inscatter;
	EMISSION += scan_ring((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float ndl = dot(NORMAL, LIGHT);
		float hard = clamp(ndl, 0.0, 1.0);
		float wrap = clamp(ndl * 0.66 + 0.34, 0.0, 1.0);
		float dif = mix(wrap * wrap, hard, v_soft.w);
		// a cloud in the shade of another is never dark, and the light that gets through is warm
		float sh = mix(hill_light(), 1.0, v_soft.w);
		vec3 through = mix(vec3(0.30, 0.25, 0.21), vec3(1.0), sh);
		// thin heads glow with the sun behind them
		float behind = pow(clamp(dot(VIEW, -LIGHT), 0.0, 1.0), 5.0) * v_soft.x * sh * (1.0 - v_soft.w);
		DIFFUSE_LIGHT += v_sun * through * ((dif * mix(0.72, 1.0, v_soft.y) + behind * 0.55) * v_soft.z * ATTENUATION / A_PI);
	} else {
		DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / A_PI;
	}
}
