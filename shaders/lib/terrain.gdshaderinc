// Planet surface. Included by terrain_rock.gdshader and terrain_earth.gdshader.
//
// Geometry: nested "clipmap" rings centred on the camera, laid out on the tangent plane of a
// nearby anchor point and projected onto the sphere. Every vertex evaluates the height function
// itself, so the mesh never has to be rebuilt or streamed from the CPU.

#include "res://shaders/lib/height.gdshaderinc"
#include "res://shaders/lib/relief.gdshaderinc"
#include "res://shaders/lib/sunmap.gdshaderinc"
#include "res://shaders/lib/atmo.gdshaderinc"
#include "res://shaders/lib/scan.gdshaderinc"

uniform mat3 anchor;               // body directions of render-space X, Y, Z
uniform float anchor_alt;          // height of the render origin above the datum
uniform vec2 eye_plane;            // camera position on the tangent plane, metres
uniform float eye_height = 2.0;    // camera height above the ground
uniform float half_quads = 48.0;   // half the ring width in quads
uniform vec4 ground_xf;            // zw = offset that keeps ground textures still when the origin moves

// All textures of the game are read with the same filter and wrap. The driver of the newest Adreno chips now and then
// reads a picture with the settings of another one, and then blocks of the ground flicker. See docs/RESEARCH.md.
uniform samplerCube tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform samplerCube tex_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tile0_m : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tile1_m : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tileb_m : filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D ga_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;  // open ground
uniform sampler2D ga_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gb_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;  // rugged ground
uniform sampler2D gb_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gc_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;  // cliffs
uniform sampler2D gc_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 g_size = vec3(3.0, 3.0, 4.0);     // metres per repeat
uniform vec3 tint_a : source_color = vec3(1.0);
uniform vec3 tint_b : source_color = vec3(1.0);
uniform vec3 tint_c : source_color = vec3(1.0);
uniform vec4 blend_k = vec4(0.62, 0.80, 0.5, 1.0);  // cliff start/end (N.up), rugged bias, albedo variation
uniform float detail_strength = 1.0;
uniform float lunar = 0.0;                          // 0 Lambert .. 1 Lommel-Seeliger (dusty airless bodies)
uniform float rough_scale = 1.0;
uniform float ground_sat = 1.0;                     // colourfulness of the scanned materials
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float bounce = 0.02;                        // light scattered back by the landscape itself
global uniform vec3 sh_shine;                       // light of the brightest world in the sky and of the stars
global uniform vec3 sh_shine_dir;
uniform int haze_steps = 6;
uniform int shadow_steps = 6;
uniform float sun_share = 1.0;                      // less when another world stands before the sun

varying vec3 v_dir;
varying vec3 v_inscatter;
varying vec3 v_trans;
varying vec3 v_sun;
varying vec3 v_sky;
varying vec4 v_misc;     // height, ruggedness, camera distance, flat-site weight
varying vec2 v_plane;
varying vec2 v_over;     // metres above the shade of the hills: x: above its whole edge, y: above where that begins
varying float v_gloss;   // set in fragment(): light() cannot see SPECULAR

const float SLOPE_MAX = 1.6;

vec3 sphere_pos(vec2 q, float h) {
	float a = dot(q, q);
	float s = sqrt(1.0 + a);
	float l1 = -a / (s + 1.0 + a);           // 1/sqrt(1+a) - 1 without cancellation
	float l = 1.0 + l1;
	return vec3((body_radius + h) * l * q.x, body_radius * l1 + h * l - anchor_alt, (body_radius + h) * l * q.y);
}

// How high the shade of the hills reaches, see relief_shade(). It stands in the small pictures around the camera. Only for
// what is closer than their pixels every vertex looks itself, and where the pictures end also for what is farther.
vec2 shade_height(vec3 d, float h, float s, vec2 pl) {
	vec3 sun = anchor * sh_sun_dir;
	float from = max(s * 2.5, 12.0);
	float gap = SUNMAP_NEAR * 2.0 / max(sh_sunmap_at.z, 32.0);                       // between the pixels of the finest one,
	float to = max(gap * 4.0 * clamp(sunmap_far(pl) / 0.65, 1.0, 64.0), from);       // and of the coarsest that counts here
	vec4 m = sunmap(pl);
	m.xy += anchor_alt;
	if (m.w < 1.0) {
		m.xy = mix(relief_shade(d, h, s, sun, to, 9000.0, shadow_steps), m.xy, m.w);
	}
	return max(relief_shade(d, h, s, sun, from, to, shadow_steps / 2 + 1), m.xy);
}

void vertex() {
	float s = MODEL_MATRIX[0][0];
	vec2 off = MODEL_MATRIX[3].xz;
	vec2 g = VERTEX.xz;
	vec2 rel = abs(off + g * s - eye_plane) / (half_quads * s);
	// morph odd vertices onto the next coarser grid towards the ring's rim, and the whole
	// finest ring as the camera climbs, so detail never pops
	float k = clamp((max(rel.x, rel.y) - 0.70) / 0.22, 0.0, 1.0);
	k = max(k, clamp(log2(eye_height / (half_quads * 0.40 * s)), 0.0, 1.0));
	g -= mod(g, 2.0) * k;
	vec2 pl = off + g * s;
	vec2 q = pl / body_radius;
	vec3 dw = normalize(vec3(q.x, 1.0, q.y));
	vec3 d = anchor * dw;
	vec2 dem;
	float h = terrain_height(d, log2(s) + k, dem);
#ifdef HAS_OCEAN
	float hv = max(h, 0.0);
#else
	float hv = h;
#endif
	vec3 wp = sphere_pos(q, hv);
	float fw;
	flat_blend(d, 0.0, fw);

	v_dir = d;
	v_plane = wp.xz;
	float dist = distance(wp, CAMERA_POSITION_WORLD);
	v_misc = vec4(h, dem.y, dist, fw);
#ifdef OWN_LIGHT
	v_gloss = h - dem.x;     // clouds do not gloss: how far this one stands out of the others
#endif

	float r = body_radius + hv;
	float mus = dot(dw, sh_sun_dir);
	if (sh_atm_top > 0.0) {
		v_sun = atm_sun_t(r + 2.0, mus) * sh_sun_e;
		v_sky = atm_sky_e(r + 2.0, mus) * sh_sun_e;
	} else {
		v_sun = smoothstep(-0.01, 0.01, mus) * sh_sun_e;
		v_sky = vec3(0.0);
	}
	v_sun *= sun_share;
	v_over = hv - shade_height(d, hv, s, pl);
	v_sky += sh_sun_e * (bounce * smoothstep(-0.05, 0.25, mus));
	vec3 ins, trn;
	atm_aerial(CAMERA_POSITION_WORLD, wp, haze_steps, ins, trn);
	v_inscatter = ins;
	v_trans = trn;
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = (VIEW_MATRIX * vec4(dw, 0.0)).xyz;
}

// Whatever needs the neighbouring pixels. A chip may return anything for it inside a branch that not all of them take,
// so fragment() gets it before the first one.
struct Around {
	vec2 uv[3];      // place on the detail tiles, for each axis of the cube
	vec4 duv[3];     // how much it changes to the next pixel: right in xy, down in zw
	vec2 dx;         // the same for the tangent plane
	vec2 dy;
	vec2 dh;         // and for the height
	vec3 relief;     // normal of the elevation model
};

Around look_around(vec3 d) {
	Around a;
	for (int i = 0; i < 3; i++) {
		a.uv[i] = cube_warp(cube_st(d, i));
		a.duv[i] = vec4(dFdx(a.uv[i]), dFdy(a.uv[i]));
	}
	a.dx = dFdx(v_plane);
	a.dy = dFdy(v_plane);
	a.dh = vec2(dFdx(v_misc.x), dFdy(v_misc.x));
	a.relief = texture(tex_normal, d).xyz * 2.0 - 1.0;
	return a;
}

// Combines the elevation-model normal with the slopes of the detail tiles (body space).
// Returns the un-normalised normal, plus albedo variation and cavity, and two octaves of patchiness.
vec3 macro_normal(vec3 d, Around near, vec3 gain, float mask, out float var, out float cav, out vec4 patchy, out vec2 buv) {
	vec3 nb = near.relief / max(dot(near.relief, d), 0.15);
	vec3 w = tile_weights(d);
	vec3 grad = vec3(0.0);
	var = 0.0;
	cav = 0.0;
	patchy = vec4(0.0);
	float best = 0.0;
	vec3 vk = vec3(mask, 1.0 - mask, 0.45);
	float km = body_radius * 0.7853982;
	for (int i = 0; i < 3; i++) {
		if (w[i] > 0.004) {
			vec2 uv = near.uv[i];
			vec2 dx = near.duv[i].xy;
			vec2 dy = near.duv[i].zw;
			vec4 a = textureGrad(tile0_m, uv * tile_k.x, dx * tile_k.x, dy * tile_k.x);
			vec4 b = textureGrad(tile1_m, uv * tile_k.y, dx * tile_k.y, dy * tile_k.y);
			vec4 c = textureGrad(tileb_m, uv * tile_k.z, dx * tile_k.z, dy * tile_k.z);
			vec2 sl = ((a.rg * 2.0 - 1.0) * gain.x + (b.rg * 2.0 - 1.0) * gain.y + (c.rg * 2.0 - 1.0) * gain.z) * SLOPE_MAX;
			grad += w[i] * (cube_u(d, i) * sl.x + cube_v(d, i) * sl.y);
			var += w[i] * dot(vec3(a.b, b.b, c.b) - 0.5, vk);
			cav += w[i] * dot((vec3(a.a, b.a, c.a) - 0.8) * vec3(1.0, 1.0, 0.6), gain);
			vec4 n1 = textureGrad(tex_noise, uv * km / 2900.0, dx * km / 2900.0, dy * km / 2900.0);
			vec4 n2 = textureGrad(tex_noise, uv.yx * km / 410.0, dx.yx * km / 410.0, dy.yx * km / 410.0);
			patchy += w[i] * vec4(n1.a, n1.r, n2.a, n2.r);
			if (w[i] > best) {
				best = w[i];
				buv = uv * km;
			}
		}
	}
	grad -= d * dot(grad, d);
	return nb - grad;
}

struct Ground {
	vec3 albedo;     // multiplier around 1
	vec2 slope;      // tangent-plane slope along uv
	float rough;
	float ao;
	float height;
};

const float OCTAVE = 6.7;

// The same photo-scanned material at two neighbouring scales, chosen by distance, so there is
// crisp detail at arm's length and still texture on a hillside ten kilometres away.
Ground fetch_ground(sampler2D tc, sampler2D tn, vec2 pl, vec2 pb, vec2 gx, vec2 gy, float size, float lev) {
	float i0 = floor(lev);
	float f = lev - i0;
	f = smoothstep(0.35, 1.0, f);
	float s0 = pow(OCTAVE, -i0) / size;
	float s1 = s0 / OCTAVE;
	// every other scale lies a quarter turn round, whichever of the two is the finer one at the moment
	bool odd = mod(i0, 2.0) > 0.5;
	vec2 p0 = i0 < 0.5 ? pl : pb;
	vec2 x1 = vec2(gx.y, -gx.x);
	vec2 y1 = vec2(gy.y, -gy.x);
	vec2 q0 = odd ? vec2(p0.y, -p0.x) : p0;
	vec4 c = textureGrad(tc, q0 * s0, (odd ? x1 : gx) * s0, (odd ? y1 : gy) * s0);
	vec4 n = textureGrad(tn, q0 * s0, (odd ? x1 : gx) * s0, (odd ? y1 : gy) * s0);
	if (odd) {
		n.rg = vec2(1.0 - n.g, n.r);
	}
	if (f > 0.01) {
		vec2 q1 = odd ? pb : vec2(pb.y, -pb.x);
		vec4 c1 = textureGrad(tc, q1 * s1, (odd ? gx : x1) * s1, (odd ? gy : y1) * s1);
		vec4 n1 = textureGrad(tn, q1 * s1, (odd ? gx : x1) * s1, (odd ? gy : y1) * s1);
		if (!odd) {
			n1.rg = vec2(1.0 - n1.g, n1.r);
		}
		c = mix(c, c1, f);
		n = mix(n, n1, f);
	}
	Ground g;
	vec3 al = c.rgb / 0.22;
	g.albedo = max(mix(vec3(dot(al, vec3(0.33333))), al, ground_sat), 0.02);
	vec2 xy = (n.rg * 2.0 - 1.0);
	g.slope = -vec2(xy.x, -xy.y) / sqrt(max(1.0 - dot(xy, xy), 0.12));
	g.rough = n.b;
	g.ao = n.a;
	g.height = c.a;
	return g;
}

// Shades solid ground. All lighting inputs come from the vertex stage.
void shade_ground(vec3 d, vec3 macro, float land_detail, Around near,
		out vec3 albedo, out vec3 nw, out float rough, out float ao, out vec4 patchy) {
	float dist = v_misc.z;
	float keep = 1.0 - v_misc.w;
	vec3 gain = tile_gain(v_misc.xy) * keep;
	float var, cav;
	vec2 buv;
	vec3 nb = macro_normal(d, near, gain, v_misc.y, var, cav, patchy, buv);
	vec3 n = normalize(nb) * anchor;       // body -> render space (transpose)
	vec3 up = d * anchor;
	float flatness = dot(n, up);
	ao = clamp(1.0 + cav * 1.1, 0.25, 1.15);
	float pv = (patchy.x - 0.5) * 0.5 + (patchy.z - 0.5) * 0.35 * (1.0 - smoothstep(4000.0, 14000.0, dist));
	albedo = macro * clamp(1.0 + (var * 1.5 + pv * 0.7) * blend_k.w * keep, 0.35, 2.2);

	float lev = clamp(log(max(dist, 1.0) / 15.0) / log(OCTAVE), 0.0, 5.0);
	float k = land_detail * mix(1.0, 0.45, smoothstep(0.3, 3.0, lev)) * (1.0 - smoothstep(3.2, 4.6, lev));
	rough = 0.92;
	if (k > 0.004) {
		float cliff = 1.0 - smoothstep(blend_k.x, blend_k.y, flatness);
		vec2 pl = v_plane + ground_xf.zw;
		vec2 gx = near.dx;
		vec2 gy = near.dy;
		float wb = clamp(v_misc.y * 0.7 + (0.92 - flatness) * 2.4 + var * 0.9 + pv * 1.2 + blend_k.z - 0.5, 0.0, 1.0);
		wb *= 1.0 - v_misc.w * 0.8;
		Ground a = fetch_ground(ga_c, ga_n, pl, buv, gx, gy, g_size.x, lev);
		a.albedo *= tint_a;
		if (wb > 0.12) {
			Ground b = fetch_ground(gb_c, gb_n, pl, buv, gx, gy, g_size.y, lev);
			b.albedo *= tint_b;
			wb = clamp((wb * 2.0 - 1.0 + (b.height - a.height) * 0.8) * 1.6 + 0.5, 0.0, 1.0);
			a.albedo = mix(a.albedo, b.albedo, wb);
			a.slope = mix(a.slope, b.slope, wb);
			a.rough = mix(a.rough, b.rough, wb);
			a.ao = mix(a.ao, b.ao, wb);
		}
		vec3 bump = vec3(a.slope.x, 0.0, a.slope.y);
		if (cliff > 0.01) {
			bool sx = abs(n.x) > abs(n.z);
			vec2 cuv = sx ? vec2(pl.y, -v_misc.x) : vec2(pl.x, -v_misc.x);
			vec2 cgx = vec2(sx ? gx.y : gx.x, -near.dh.x);
			vec2 cgy = vec2(sx ? gy.y : gy.x, -near.dh.y);
			Ground c = fetch_ground(gc_c, gc_n, cuv, cuv, cgx, cgy, g_size.z, lev);
			c.albedo *= tint_c;
			float wc = clamp((cliff * 2.0 - 1.0 + (c.height - 0.5) * 0.6) * 1.8 + 0.5, 0.0, 1.0);
			a.albedo = mix(a.albedo, c.albedo, wc);
			vec3 cb = sx ? vec3(0.0, -c.slope.y, c.slope.x) : vec3(c.slope.x, -c.slope.y, 0.0);
			bump = mix(bump, cb, wc);
			a.rough = mix(a.rough, c.rough, wc);
			a.ao = mix(a.ao, c.ao, wc);
		}
		albedo *= mix(vec3(1.0), a.albedo, k);
		n = normalize(n - bump * detail_strength * k * mix(1.0, 0.5, smoothstep(0.8, 2.0, lev)));
		rough = mix(rough, a.rough, k);
		ao *= mix(1.0, a.ao, k * 0.85);
	}
	nw = n;
}

// Light that comes from no sun of its own: another world in the sky, and the stars. n in the space of the picture.
vec3 planet_shine(vec3 n) {
	return sh_shine * clamp(dot(n, sh_shine_dir) * 0.75 + 0.25, 0.0, 1.0);
}

// What the hills leave of the sun at this pixel.
float hill_light() {
	return clamp(v_over.y / max(v_over.y - v_over.x, 0.01), 0.0, 1.0);
}

#ifndef OWN_LIGHT
void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		vec3 sun = v_sun * hill_light();
		float ndl = clamp((dot(NORMAL, LIGHT) + 0.04) / 1.04, 0.0, 1.0);
		float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float ls = 2.0 * ndl / max(ndl + ndv, 0.05);
		float opp = 1.0 + 0.45 * exp(-(1.0 - clamp(dot(LIGHT, VIEW), 0.0, 1.0)) * 14.0);
		float dif = mix(ndl, ls * 0.62 * opp * smoothstep(0.0, 0.08, ndl), lunar);
		DIFFUSE_LIGHT += sun * dif * ATTENUATION / A_PI;
#ifdef HAS_SPECULAR
		if (v_gloss > 0.004) {
		vec3 hv = normalize(LIGHT + VIEW);
		float ndh = clamp(dot(NORMAL, hv), 0.0, 1.0);
		float a2 = ROUGHNESS * ROUGHNESS;
		a2 *= a2;
		float dn = ndh * ndh * (a2 - 1.0) + 1.0;
		float vdh = clamp(dot(VIEW, hv), 0.0, 1.0);
		float fr = v_gloss * 2.0 * (0.04 + 0.96 * pow(1.0 - vdh, 5.0));
		float vis = 0.5 / max(mix(2.0 * ndl * ndv, ndl + ndv, sqrt(a2)), 0.02);
		SPECULAR_LIGHT += v_trans * sun * min(a2 / (A_PI * dn * dn), 60.0) * vis * fr * ndl * ATTENUATION;
		}
#endif
	} else {
		DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / A_PI;
	}
}
#endif
