shader_type spatial;
render_mode skip_vertex_transform, ambient_light_disabled, cull_back;
// The cloud tops of Jupiter, Saturn, Uranus and Neptune. Their shape comes from heights like any ground; light goes
// into them and comes out again somewhere else, so they are soft where rock would be hard, and never dark by day.
#define OWN_LIGHT
#include "res://shaders/lib/terrain.gdshaderinc"

global uniform float sh_time;
uniform vec3 tint_hi = vec3(0.92, 0.88, 0.80);   // the heads: fresh ice, much the same whatever colour the belt has
uniform vec3 tint_lo = vec3(0.7, 0.5, 0.35);     // the hollows, where one looks down into warmer air: times the colour of the map
uniform float fresh = 0.6;                        // how much of that ice there is
uniform float combed = 0.3;                       // how strongly the wind draws it out into streaks
uniform float tall = 900.0;                       // so far a storm stands out of the others, in metres
uniform float limb = 1.0;                         // the edge of the disc darkens, as on the globe that takes over farther out
uniform vec4 ring = vec4(0.0);                    // inner, outer radius (in body radii), 1 if there is one
uniform sampler2D ring_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec4 v_soft;     // set in fragment() for light(): how high the cloud is here, how open, the shade of the rings, how far

// The slopes of the cloud tiles, how high they are here (-0.5 .. 0.5) and how open. A tile that repeats all the way to the
// horizon would show as a grid, so each of them fades out in time, and shapes much larger than all of them take over.
vec3 cloud_normal(vec3 d, Around near, vec3 gain, out float var, out float cav, out vec4 big) {
	vec3 size = body_radius * 0.7853982 / tile_k.xyz;
	vec3 seen = 1.0 - smoothstep(size * 1.6, size * 5.0, vec3(v_misc.z));
	vec3 w = tile_weights(d);
	vec3 grad = vec3(0.0);
	vec3 vk = vec3(v_misc.y, 1.0 - v_misc.y, 0.45) * seen;
	gain *= seen;
	var = 0.0;
	cav = 0.0;
	big = vec4(0.0);
	float km = body_radius * 0.7853982;
	vec2 blow = vec2(sh_time * 9.0, 0.0);
	for (int i = 0; i < 3; i++) {
		if (w[i] > 0.004) {
			vec2 uv = near.uv[i];
			vec2 dx = near.duv[i].xy;
			vec2 dy = near.duv[i].zw;
			vec4 a = textureGrad(tile0_m, uv * tile_k.x, dx * tile_k.x, dy * tile_k.x);
			vec4 b = textureGrad(tile1_m, uv * tile_k.y, dx * tile_k.y, dy * tile_k.y);
			vec4 c = textureGrad(tileb_m, uv * tile_k.z, dx * tile_k.z, dy * tile_k.z);
			vec2 sl = ((a.rg * 2.0 - 1.0) * gain.x + (b.rg * 2.0 - 1.0) * gain.y * 0.85 + (c.rg * 2.0 - 1.0) * gain.z * 0.55) * SLOPE_MAX;
			grad += w[i] * (cube_u(d, i) * sl.x + cube_v(d, i) * sl.y);
			var += w[i] * dot(vec3(a.b, b.b, c.b) - 0.5, vk);
			cav += w[i] * dot((vec3(a.a, b.a, c.a) - 0.8) * vec3(1.0, 1.0, 0.6), gain);
			vec2 p = uv * km + blow;
			vec2 k1 = vec2(1.0 / 118000.0, 1.0 / 43000.0);
			vec4 n1 = textureGrad(tex_noise, p * k1, dx * km * k1, dy * km * k1);
			vec2 k2 = vec2(1.0 / 29000.0, 1.0 / 11300.0);
			vec4 n2 = textureGrad(tex_noise, p.xy * k2 + n1.rg * 0.10, dx * km * k2, dy * km * k2);
			big += w[i] * vec4(n1.a, n2.r, n2.b, n2.a);
		}
	}
	grad -= d * dot(grad, d);
	return near.relief / max(dot(near.relief, d), 0.15) - grad;
}

void fragment() {
	vec3 d = normalize(v_dir);
	Around near = look_around(d);
	float dist = v_misc.z;
	float var, cav;
	vec4 big;
	vec3 nb = cloud_normal(d, near, tile_gain(v_misc.xy) * (1.0 - v_misc.w), var, cav, big);
	vec3 up = d * anchor;
	vec3 n = normalize(nb) * anchor;
	vec3 base = texture(tex_albedo, d).rgb;
	float far = smoothstep(60000.0, 400000.0, dist);          // from out there only the map counts
	float near_k = 1.0 - far;
	float close = 1.0 - smoothstep(16000.0, 90000.0, dist);
	float bank = mix(big.y, big.z, combed) * 0.6 + big.x * 0.4 - 0.5;       // wide fields of clouds, and of none
	float rise = clamp(v_gloss / tall, -0.6, 1.0);
	float v_h = var + rise * 0.75 + bank * mix(1.1, 0.5, close);
	// the hollows are full of haze: their floor is smooth and shows no folds
	float fill = smoothstep(0.02, -0.34, v_h) * mix(0.6, 1.0, close);
	n = normalize(mix(n, up, fill * 0.80));
	float head = smoothstep(-0.14, 0.46, v_h) * mix(0.75, 1.0, close);
	vec3 body = base * mix(vec3(1.0), 0.90 + 0.40 * vec3(big.w - 0.4), near_k);
	body = mix(body, vec3(dot(body, vec3(0.3, 0.55, 0.15))) * 1.06, 0.14 * near_k);
	vec3 al = mix(body, body * tint_lo, fill * near_k);
	al = mix(al, tint_hi, head * fresh * clamp(0.75 + bank * 1.4, 0.2, 1.0) * near_k);
	float ao = mix(1.0, clamp(1.0 + cav * 0.8, 0.45, 1.1), (1.0 - fill) * near_k);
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
	// what has bounced about inside fills every fold with light, and at its rims a cloud is thin and glows
	float mus = max(dot(up, sh_sun_dir), 0.0);
	float open = dot(n, up) * 0.5 + 0.5;
	float rim = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 3.0);
	vec3 inner = v_sun * rings * (0.20 + 0.10 * head + 0.22 * rim) * sqrt(mus) * ao * near_k;
	EMISSION = al * (v_sky * mix(0.6, 1.0, open) * ao + inner + planet_shine(n) * ao) / A_PI * v_trans + v_inscatter;
	EMISSION += scan_ring((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float ndl = dot(NORMAL, LIGHT);
		float hard = clamp(ndl, 0.0, 1.0);
		float wrap = clamp(ndl * 0.6 + 0.4, 0.0, 1.0);
		float dif = mix(wrap * sqrt(wrap), hard, v_soft.w);
		// a cloud in the shade of another is never dark, and the light that gets through is warm
		float sh = mix(hill_light(), 1.0, v_soft.w);
		vec3 through = mix(vec3(0.34, 0.29, 0.25), vec3(1.0), sh);
		// thin heads glow with the sun behind them
		float behind = pow(clamp(dot(VIEW, -LIGHT), 0.0, 1.0), 5.0) * v_soft.x * sh * (1.0 - v_soft.w);
		DIFFUSE_LIGHT += v_sun * through * ((dif * mix(0.85, 1.0, v_soft.y) * mix(0.82, 1.0, v_soft.w) + behind * 0.45) * v_soft.z * ATTENUATION / A_PI);
	} else {
		DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / A_PI;
	}
}
