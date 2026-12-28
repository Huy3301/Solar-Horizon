// Planet surface. Included by terrain_rock.gdshader and terrain_earth.gdshader.
//
// Geometry: nested "clipmap" rings centred on the camera, laid out on the tangent plane of a
// nearby anchor point and projected onto the sphere. Every vertex evaluates the height function
// itself, so the mesh never has to be rebuilt or streamed from the CPU.

#include "res://shaders/lib/height.gdshaderinc"
#include "res://shaders/lib/atmo.gdshaderinc"

uniform mat3 anchor;               // body directions of render-space X, Y, Z
uniform float anchor_alt;          // height of the render origin above the datum
uniform vec2 eye_plane;            // camera position on the tangent plane, metres
uniform float eye_height = 2.0;    // camera height above the ground
uniform float half_quads = 48.0;   // half the ring width in quads
uniform vec4 ground_xf;            // rotation (cos, sin) and offset of the ground texture

uniform samplerCube tex_albedo : source_color, filter_linear_mipmap;
uniform samplerCube tex_normal : filter_linear_mipmap;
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
uniform vec3 ambient_floor = vec3(0.004);           // starlight and planet-shine
uniform int haze_steps = 6;
uniform int shadow_steps = 6;

varying vec3 v_dir;
varying vec3 v_inscatter;
varying vec3 v_trans;
varying vec3 v_sun;
varying vec3 v_sky;
varying vec4 v_misc;     // height, ruggedness, camera distance, flat-site weight
varying vec2 v_plane;

const float SLOPE_MAX = 1.6;

vec3 sphere_pos(vec2 q, float h) {
	float a = dot(q, q);
	float s = sqrt(1.0 + a);
	float l1 = -a / (s + 1.0 + a);           // 1/sqrt(1+a) - 1 without cancellation
	float l = 1.0 + l1;
	return vec3((body_radius + h) * l * q.x, body_radius * l1 + h * l - anchor_alt, (body_radius + h) * l * q.y);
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

	float r = body_radius + hv;
	float mus = dot(dw, sh_sun_dir);
	if (sh_atm_top > 0.0) {
		v_sun = atm_sun_t(r + 2.0, mus) * sh_sun_e;
		v_sky = atm_sky_e(r + 2.0, mus) * sh_sun_e + ambient_floor;
	} else {
		v_sun = smoothstep(-0.01, 0.01, mus) * sh_sun_e;
		v_sky = ambient_floor;
	}
	// long shadows of mountains: walk the elevation model towards the sun
	if (shadow_steps > 0 && mus > -0.12 && mus < 0.75) {
		float lit = 1.0;
		float t = max(s * 2.5, 12.0);
		float grow = pow(9000.0 / t, 1.0 / float(shadow_steps));
		vec3 p0 = d * (body_radius + h) ;
		vec3 sdir = anchor * sh_sun_dir;
		for (int i = 0; i < shadow_steps; i++) {
			vec3 p = p0 + sdir * t;
			float pr = length(p);
			vec2 dm;
			float ph = terrain_height(p / pr, log2(max(s, t * 0.06)), dm);
			lit = min(lit, 0.5 + (pr - body_radius - ph) / (t * 0.045));
			t *= grow;
		}
		v_sun *= clamp(lit, 0.0, 1.0);
	}
	vec3 ins, trn;
	atm_aerial(CAMERA_POSITION_WORLD, wp, haze_steps, ins, trn);
	v_inscatter = ins;
	v_trans = trn;
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = (VIEW_MATRIX * vec4(dw, 0.0)).xyz;
}

vec2 rot_uv(vec2 p) {
	return vec2(ground_xf.x * p.x - ground_xf.y * p.y, ground_xf.y * p.x + ground_xf.x * p.y) + ground_xf.zw;
}

// Combines the elevation-model normal with the slopes of the detail tiles (body space).
// Returns the un-normalised normal, plus albedo variation and cavity from the tiles.
vec3 macro_normal(vec3 d, vec3 gain, out float var, out float cav) {
	vec3 nb = texture(tex_normal, d).xyz * 2.0 - 1.0;
	nb /= max(dot(nb, d), 0.15);
	vec3 w = tile_weights(d);
	vec3 grad = vec3(0.0);
	var = 0.0;
	cav = 0.0;
	for (int i = 0; i < 3; i++) {
		vec2 uv = cube_warp(cube_st(d, i));
		vec2 dx = dFdx(uv);
		vec2 dy = dFdy(uv);
		if (w[i] > 0.004) {
			vec4 a = textureGrad(tile0_m, uv * tile_k.x, dx * tile_k.x, dy * tile_k.x);
			vec4 b = textureGrad(tile1_m, uv * tile_k.y, dx * tile_k.y, dy * tile_k.y);
			vec4 c = textureGrad(tileb_m, uv * tile_k.z, dx * tile_k.z, dy * tile_k.z);
			vec2 sl = ((a.rg * 2.0 - 1.0) * gain.x + (b.rg * 2.0 - 1.0) * gain.y + (c.rg * 2.0 - 1.0) * gain.z) * SLOPE_MAX;
			grad += w[i] * (cube_u(d, i) * sl.x + cube_v(d, i) * sl.y);
			var += w[i] * ((a.b - 0.5) * gain.x + (b.b - 0.5) * gain.y + (c.b - 0.5) * gain.z * 0.7);
			cav += w[i] * ((a.a - 0.8) * gain.x + (b.a - 0.8) * gain.y + (c.a - 0.8) * gain.z * 0.6);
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

Ground fetch_ground(sampler2D tc, sampler2D tn, vec2 uv, float dist) {
	// two scales hide the tiling: the fine one near the eye, a 6.7x larger one further out
	float far = smoothstep(14.0, 90.0, dist);
	vec2 uv2 = vec2(uv.y, -uv.x) / 6.7;
	vec4 c = mix(texture(tc, uv), texture(tc, uv2), far * 0.75 + 0.2);
	vec4 n = mix(texture(tn, uv), texture(tn, uv2), far * 0.75);
	Ground g;
	g.albedo = c.rgb / 0.22;
	vec2 xy = (n.rg * 2.0 - 1.0);
	g.slope = -vec2(xy.x, -xy.y) / sqrt(max(1.0 - dot(xy, xy), 0.12));
	g.rough = n.b;
	g.ao = n.a;
	g.height = c.a;
	return g;
}

// Shades solid ground. All lighting inputs come from the vertex stage.
void shade_ground(vec3 d, vec3 macro, vec3 extra_tint, float land_detail,
		out vec3 albedo, out vec3 nw, out float rough, out float ao) {
	float dist = v_misc.z;
	vec3 gain = tile_gain(v_misc.xy) * (1.0 - v_misc.w);
	float var, cav;
	vec3 nb = macro_normal(d, gain, var, cav);
	vec3 n = normalize(nb) * anchor;       // body -> render space (transpose)
	vec3 up = d * anchor;
	float flatness = dot(n, up);
	ao = clamp(1.0 + cav * 1.1, 0.25, 1.15);
	albedo = macro * clamp(1.0 + var * 1.5 * blend_k.w, 0.35, 2.2);
	rough = 0.92;
	float fade = 1.0 - smoothstep(260.0, 900.0, dist);
	if (fade > 0.001) {
		float cliff = 1.0 - smoothstep(blend_k.x, blend_k.y, flatness);
		vec2 uv = rot_uv(v_plane);
		Ground a = fetch_ground(ga_c, ga_n, uv / g_size.x, dist);
		Ground b = fetch_ground(gb_c, gb_n, uv / g_size.y, dist);
		a.albedo *= tint_a / 0.99;
		b.albedo *= tint_b / 0.99;
		float wb = clamp(v_misc.y * 0.8 + (0.92 - flatness) * 2.4 + var * 0.9 + blend_k.z - 0.5, 0.0, 1.0);
		wb = clamp((wb * 2.0 - 1.0 + (b.height - a.height) * 0.8) * 1.6 + 0.5, 0.0, 1.0) * (1.0 - v_misc.w * 0.8);
		vec3 al = mix(a.albedo, b.albedo, wb);
		vec2 sl = mix(a.slope, b.slope, wb);
		float ro = mix(a.rough, b.rough, wb);
		float oc = mix(a.ao, b.ao, wb);
		vec3 bump = vec3(sl.x, 0.0, sl.y);
		// undo the texture rotation for the normal
		bump.xz = vec2(ground_xf.x * bump.x + ground_xf.y * bump.z, -ground_xf.y * bump.x + ground_xf.x * bump.z);
		if (cliff > 0.01) {
			bool sx = abs(n.x) > abs(n.z);
			vec2 cuv = sx ? vec2(v_plane.y, -v_misc.x) : vec2(v_plane.x, -v_misc.x);
			Ground c = fetch_ground(gc_c, gc_n, cuv / g_size.z, dist);
			c.albedo *= tint_c / 0.99;
			float wc = clamp((cliff * 2.0 - 1.0 + (c.height - 0.5) * 0.6) * 1.8 + 0.5, 0.0, 1.0);
			al = mix(al, c.albedo, wc);
			vec3 cb = sx ? vec3(0.0, -c.slope.y, c.slope.x) : vec3(c.slope.x, -c.slope.y, 0.0);
			bump = mix(bump, cb, wc);
			ro = mix(ro, c.rough, wc);
			oc = mix(oc, c.ao, wc);
		}
		float k = fade * land_detail;
		albedo *= mix(vec3(1.0), al, k) * mix(vec3(1.0), extra_tint, k);
		n = normalize(n - bump * detail_strength * k * (1.0 - 0.65 * smoothstep(30.0, 300.0, dist)));
		rough = mix(rough, ro, k);
		ao *= mix(1.0, oc, k * 0.85);
	}
	nw = n;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
		float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float ls = 2.0 * ndl / max(ndl + ndv, 0.05);
		float opp = 1.0 + 0.45 * exp(-(1.0 - clamp(dot(LIGHT, VIEW), 0.0, 1.0)) * 14.0);
		float dif = mix(ndl, ls * 0.62 * opp * smoothstep(0.0, 0.08, ndl), lunar);
		DIFFUSE_LIGHT += v_sun * dif * ATTENUATION / A_PI;
#ifdef HAS_SPECULAR
		vec3 hv = normalize(LIGHT + VIEW);
		float ndh = clamp(dot(NORMAL, hv), 0.0, 1.0);
		float a2 = ROUGHNESS * ROUGHNESS;
		a2 *= a2;
		float dn = ndh * ndh * (a2 - 1.0) + 1.0;
		float vdh = clamp(dot(VIEW, hv), 0.0, 1.0);
		float fr = SPECULAR_AMOUNT * 0.08 + (1.0 - SPECULAR_AMOUNT * 0.08) * pow(1.0 - vdh, 5.0);
		float vis = 0.5 / max(mix(2.0 * ndl * ndv, ndl + ndv, sqrt(a2)), 0.02);
		SPECULAR_LIGHT += v_trans * v_sun * min(a2 / (A_PI * dn * dn), 60.0) * vis * fr * ndl * ATTENUATION;
#endif
	} else {
		DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / A_PI;
	}
}
