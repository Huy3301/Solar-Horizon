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
// What lies on the ground around the landing site: trodden ways, basalt, bare ice. See tools/pipeline/sitemaps.py.
uniform sampler2D site_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform mat4 site_xf;                               // render space -> metres east, up and south of the site
uniform vec4 site_k = vec4(0.0);                    // 1 / size, 0 without a site ; from the centre of the world to it ; middle of the picture
uniform vec4 site_a;                                // its two materials: colour, roughness
uniform vec4 site_b;
uniform vec2 site_sheen;                            // and how much they shine

varying vec3 v_dir;
varying vec3 v_inscatter;
varying vec3 v_trans;
varying vec3 v_sun;
varying vec3 v_sky;
varying vec4 v_misc;     // height, ruggedness, camera distance, flat-site weight
varying vec2 v_plane;
varying vec4 v_over;     // metres above the shade of the hills: x: above its whole edge, y: above where that begins
                         // zw = place on the picture of the landing site, -0.5 to 0.5
varying float v_gloss;   // set in fragment(): light() cannot see SPECULAR

const float SLOPE_MAX = 1.6;

// The relief tiles hold the root of the slope: fine steps where the ground is flat, where a low sun shows every one.
vec2 tile_slope(vec4 t) {
	vec2 v = t.rg * 2.0 - 1.0;
	return v * abs(v);
}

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
	v_over.xy = hv - shade_height(d, hv, s, pl);
	v_over.zw = vec2(9.0);
	if (site_k.x > 0.0) {
		vec3 sp = (site_xf * vec4(wp, 1.0)).xyz;
		v_over.zw = (sp.xz * (site_k.y / max(site_k.y + sp.y, site_k.y * 0.2)) - site_k.zw) * site_k.x;
	}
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
	vec4 dsite;      // and for the picture of the landing site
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
	a.dsite = vec4(dFdx(v_over.zw), dFdy(v_over.zw));
	a.relief = texture(tex_normal, d).xyz * 2.0 - 1.0;
	return a;
}

// Where a material is looked up: coordinates in metres, their derivatives, and which way they lie on the plane.
struct Chart {
	vec2 p;
	vec2 dx;
	vec2 dy;
	mat2 lie;
};

// Combines the elevation-model normal with the slopes of the detail tiles (body space).
// Returns the un-normalised normal, plus albedo variation and cavity, and two octaves of patchiness.
vec3 macro_normal(vec3 d, Around near, vec3 gain, float mask, out float var, out float cav, out vec4 patchy, out Chart wide) {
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
			vec2 sl = (tile_slope(a) * gain.x + tile_slope(b) * gain.y + tile_slope(c) * gain.z) * SLOPE_MAX;
			grad += w[i] * (cube_u(d, i) * sl.x + cube_v(d, i) * sl.y);
			var += w[i] * dot(vec3(a.b, b.b, c.b) - 0.5, vk);
			cav += w[i] * dot((vec3(a.a, b.a, c.a) - 0.8) * vec3(1.0, 1.0, 0.6), gain);
			vec4 n1 = textureGrad(tex_noise, uv * km / 2900.0, dx * km / 2900.0, dy * km / 2900.0);
			vec4 n2 = textureGrad(tex_noise, uv.yx * km / 410.0, dx.yx * km / 410.0, dy.yx * km / 410.0);
			patchy += w[i] * vec4(n1.a, n1.r, n2.a, n2.r);
			if (w[i] > best) {
				best = w[i];
				wide = Chart(uv * km, dx * km, dy * km, mat2((cube_u(d, i) * anchor).xz, (cube_v(d, i) * anchor).xz));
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

// One look at a photo-scanned material. Comes back with the slope on the plane in n.xy.
vec4 look_at_ground(sampler2D tc, sampler2D tn, Chart m, float s, bool turned, out vec4 n) {
	vec2 q = m.p;
	vec2 dx = m.dx;
	vec2 dy = m.dy;
	if (turned) {
		q = vec2(q.y, -q.x);
		dx = vec2(dx.y, -dx.x);
		dy = vec2(dy.y, -dy.x);
	}
	n = textureGrad(tn, q * s, dx * s, dy * s);
	vec2 xy = n.rg * 2.0 - 1.0;
	xy = vec2(-xy.x, xy.y) / sqrt(max(1.0 - dot(xy, xy), 0.12));       // uphill, in the picture
	n.rg = m.lie * (turned ? vec2(-xy.y, xy.x) : xy);
	return textureGrad(tc, q * s, dx * s, dy * s);
}

// The same photo-scanned material at two neighbouring scales, chosen by distance, so there is
// crisp detail at arm's length and still texture on a hillside ten kilometres away.
// Every other scale lies a quarter turn round, whichever of the two is the finer one at the moment.
Ground fetch_ground(sampler2D tc, sampler2D tn, Chart close, Chart wide, float size, float lev) {
	float i0 = floor(lev);
	float f = smoothstep(0.35, 1.0, lev - i0);
	float s = pow(OCTAVE, -i0) / size;
	bool odd = mod(i0, 2.0) > 0.5;
	if (i0 > 0.5) {
		close = wide;
	}
	vec4 n;
	vec4 c = look_at_ground(tc, tn, close, s, odd, n);
	if (f > 0.01) {
		vec4 n1;
		vec4 c1 = look_at_ground(tc, tn, wide, s / OCTAVE, !odd, n1);
		c = mix(c, c1, f);
		n = mix(n, n1, f);
	}
	Ground g;
	vec3 al = c.rgb / 0.22;
	g.albedo = max(mix(vec3(dot(al, vec3(0.33333))), al, ground_sat), 0.02);
	g.slope = n.rg;
	g.rough = n.b;
	g.ao = n.a;
	g.height = c.a;
	return g;
}

// Shades solid ground. All lighting inputs come from the vertex stage.
// grain: how high the material is at this pixel, 0 to 1, and how bright compared to its mean.
void shade_ground(vec3 d, vec3 macro, float land_detail, Around near,
		out vec3 albedo, out vec3 nw, out float rough, out float ao, out vec4 patchy, out vec2 grain) {
	float dist = v_misc.z;
	float keep = 1.0 - v_misc.w;
	vec3 gain = tile_gain(v_misc.xy) * keep;
	float var, cav;
	Chart wide;
	vec3 nb = macro_normal(d, near, gain, v_misc.y, var, cav, patchy, wide);
	vec3 n = normalize(nb) * anchor;       // body -> render space (transpose)
	vec3 up = d * anchor;
	float flatness = dot(n, up);
	ao = clamp(1.0 + cav * 1.1, 0.25, 1.15);
	float pv = (patchy.x - 0.5) * 0.5 + (patchy.z - 0.5) * 0.35 * (1.0 - smoothstep(4000.0, 14000.0, dist));
	albedo = macro * clamp(1.0 + (var * 1.5 + pv * 0.7) * blend_k.w * keep, 0.35, 2.2);

	float lev = clamp(log(max(dist, 1.0) / 15.0) / log(OCTAVE), 0.0, 5.0);
	float k = land_detail * mix(1.0, 0.45, smoothstep(0.3, 3.0, lev)) * (1.0 - smoothstep(3.2, 4.6, lev));
	rough = 0.92;
	grain = vec2(0.5, 1.0);
	if (k > 0.004) {
		float cliff = 1.0 - smoothstep(blend_k.x, blend_k.y, flatness);
		vec2 pl = v_plane + ground_xf.zw;
		Chart close = Chart(pl, near.dx, near.dy, mat2(1.0));
		float wb = clamp(v_misc.y * 0.7 + (0.92 - flatness) * 2.4 + var * 0.9 + pv * 1.2 + blend_k.z - 0.5, 0.0, 1.0);
		wb *= 1.0 - v_misc.w * 0.8;
		Ground a = fetch_ground(ga_c, ga_n, close, wide, g_size.x, lev);
		a.albedo *= tint_a;
		if (wb > 0.12) {
			Ground b = fetch_ground(gb_c, gb_n, close, wide, g_size.y, lev);
			b.albedo *= tint_b;
			wb = clamp((wb * 2.0 - 1.0 + (b.height - a.height) * 0.8) * 1.6 + 0.5, 0.0, 1.0);
			a.albedo = mix(a.albedo, b.albedo, wb);
			a.slope = mix(a.slope, b.slope, wb);
			a.rough = mix(a.rough, b.rough, wb);
			a.ao = mix(a.ao, b.ao, wb);
			a.height = mix(a.height, b.height, wb);
		}
		vec3 bump = vec3(a.slope.x, 0.0, a.slope.y);
		if (cliff > 0.01) {
			bool sx = abs(n.x) > abs(n.z);
			vec2 cuv = sx ? vec2(pl.y, -v_misc.x) : vec2(pl.x, -v_misc.x);
			Chart wall = Chart(cuv, vec2(sx ? near.dx.y : near.dx.x, -near.dh.x), vec2(sx ? near.dy.y : near.dy.x, -near.dh.y), mat2(1.0));
			Ground c = fetch_ground(gc_c, gc_n, wall, wall, g_size.z, lev);
			c.albedo *= tint_c;
			float wc = clamp((cliff * 2.0 - 1.0 + (c.height - 0.5) * 0.6) * 1.8 + 0.5, 0.0, 1.0);
			a.albedo = mix(a.albedo, c.albedo, wc);
			vec3 cb = sx ? vec3(0.0, -c.slope.y, c.slope.x) : vec3(c.slope.x, -c.slope.y, 0.0);
			bump = mix(bump, cb, wc);
			a.rough = mix(a.rough, c.rough, wc);
			a.ao = mix(a.ao, c.ao, wc);
		}
		albedo *= mix(vec3(1.0), a.albedo, k);
		grain = mix(grain, vec2(a.height, dot(a.albedo, vec3(0.33333))), k);
		n = normalize(n - bump * detail_strength * k * mix(1.0, 0.5, smoothstep(0.8, 2.0, lev)));
		rough = mix(rough, a.rough, k);
		ao *= mix(1.0, a.ao, k * 0.85);
	}
	nw = n;
}

// Lays the picture of the landing site over the ground. The border of a material follows the grain below it: soil
// fills the hollows first. Returns how much the place shines.
float paint_site(Around near, vec2 grain, float sheen, inout vec3 al, inout vec3 nw, inout float ro) {
	vec2 uv = v_over.zw;
	if (max(abs(uv.x), abs(uv.y)) < 0.499) {
		vec4 t = textureGrad(site_map, uv + 0.5, near.dsite.xy, near.dsite.zw);
		float far = smoothstep(1500.0, 6000.0, v_misc.z);
		vec2 sl = tile_slope(t) * (SLOPE_MAX * (1.0 - far));
		mat3 m = mat3(site_xf);
		nw = normalize(nw - (vec3(sl.x, 0.0, sl.y) * m));
		vec2 k = clamp((t.ba * 2.0 - 1.0 + (0.5 - grain.x) * vec2(1.1, 0.8)) * vec2(1.7, 1.2) + 0.5, 0.0, 1.0);
		k = mix(t.ba, k, vec2(0.85, 0.5)) * (1.0 - far);
		float tone = mix(1.0, grain.y, 0.75);
		al = mix(al, site_b.rgb * tone, k.y);
		al = mix(al, site_a.rgb * tone, k.x);
		ro = mix(mix(ro, site_b.w * mix(1.0, ro, 0.5), k.y), site_a.w * mix(1.0, ro, 0.5), k.x);
		sheen = mix(mix(sheen, site_sheen.y, k.y), site_sheen.x, k.x);
	}
	return sheen;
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
