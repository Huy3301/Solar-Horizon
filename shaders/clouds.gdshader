shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;
// Cloud deck: a curved shell drawn from below, inside or above. Coverage is NASA's cloud map, the
// billows come from tiling noise, light from a short walk towards the sun.
#include "res://shaders/lib/cube.gdshaderinc"
#include "res://shaders/lib/atmo.gdshaderinc"

global uniform float sh_time;
uniform samplerCube tex_clouds : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform mat3 anchor;
uniform float alt = 1050.0;
uniform float thickness = 220.0;
uniform int layers = 4;
uniform float opacity = 1.0;
uniform float near_fade = 1.0;
uniform float hole = 0.0;                             // radius served by the cumulus sprites
uniform float fair = 0.62;                            // fair-weather cumulus in the gaps of the map
uniform vec2 comb = vec2(1.0);                        // draws the billows out into streaks
uniform vec2 light = vec2(1.0);                       // gain of sun and sky light
uniform vec3 tint = vec3(1.0);
uniform float soft = 1.0;                             // less makes the edges fade out over a wider seam
uniform vec3 far = vec3(4e4, 2e5, 1.0);               // from .x to .y metres the map itself takes over (.z = 1) or it all fades

varying vec3 v_dir;       // body direction of the shell point
varying vec3 v_rd;        // render-space view ray
varying vec3 v_ins;
varying vec3 v_tr;
varying vec3 v_sun;
varying vec3 v_sky;
varying vec2 v_misc;      // distance, cosine of incidence

void vertex() {
	vec3 ro = CAMERA_POSITION_WORLD - sh_center;
	float r = length(ro);
	vec3 up = ro / r;
	float rs = sh_radius + alt;
	bool inside = r < rs;
	vec3 sd = sh_sun_dir - up * dot(sh_sun_dir, up);
	vec3 ax = length(sd) > 1e-3 ? normalize(sd) : normalize(cross(up, vec3(0.0, 0.0, 1.0)));
	vec3 az = cross(up, ax);
	float v = UV.y;
	float theta;
	if (inside) {
		float th = asin(clamp(sh_radius / r, 0.0, 1.0));
		theta = mix(A_PI, th - 0.01, 1.0 - pow(1.0 - v, 2.2));
	} else {
		theta = asin(clamp(rs / r, 0.0, 1.0)) * (1.0 - pow(1.0 - v, 2.0)) * 0.99999;
	}
	float phi = UV.x * 2.0 * A_PI;
	vec3 rd = -up * cos(theta) + (ax * cos(phi) + az * sin(phi)) * sin(theta);
	float b = dot(ro, rd);
	// (r - rs)(r + rs) keeps precision when skimming the layer
	float c = (r - rs) * (r + rs);
	float s = sqrt(max(b * b - c, 0.0));
	float t = inside ? -b + s : -b - s;
	vec3 p = ro + rd * t;
	vec3 n = p / rs;
	vec3 wp = CAMERA_POSITION_WORLD + rd * t;
	v_dir = anchor * n;
	v_rd = rd;
	v_misc = vec2(t, abs(dot(n, rd)));
	float mus = dot(n, sh_sun_dir);
	v_sun = atm_sun_t(rs, mus) * sh_sun_e;
	v_sky = atm_sky_e(rs, mus) * sh_sun_e;
	vec3 ins, tr;
	atm_aerial(CAMERA_POSITION_WORLD, wp, 6, ins, tr);
	v_ins = ins;
	v_tr = tr;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(wp, 1.0));
}

float noise_at(vec2 m, vec2 dx, vec2 dy, float cov) {
	vec2 w = vec2(sh_time * 3.0, sh_time * 1.2);
	m *= comb;
	dx *= comb;
	dy *= comb;
	vec4 a = textureGrad(noise, (m + w) / 5200.0, dx / 5200.0, dy / 5200.0);
	vec4 b = textureGrad(noise, (m + w * 1.6) / 1150.0, dx / 1150.0, dy / 1150.0);
	float base = a.r * 0.72 + a.a * 0.28;
	float d = clamp((base - (1.0 - cov)) / max(cov, 0.25), 0.0, 1.0);
	d = clamp(d * 1.35 - (1.0 - b.r * 0.6 - b.g * 0.4) * 0.42 * (1.0 - d * 0.6), 0.0, 1.0);
	return d * soft;
}

float density(vec3 d, vec2 dx, vec2 dy, int axis, float cov) {
	vec2 m = cube_warp(cube_st(d, axis)) * (sh_radius * 0.7853982);
	return noise_at(m, dx, dy, cov);
}

void fragment() {
	// what needs the neighbouring pixels comes first: once one of them is discarded it may be anything
	vec3 d = normalize(v_dir);
	float map = texture(tex_clouds, d).r;
	vec3 cd = d * (sh_radius / 26000.0);
	vec4 big = texture(noise, cd.xz + cd.y * 0.37);
	vec3 a = abs(d);
	int ax = a.x >= a.y ? (a.x >= a.z ? 0 : 2) : (a.y >= a.z ? 1 : 2);
	vec2 m0 = cube_warp(cube_st(d, ax)) * (sh_radius * 0.7853982);
	vec2 dx = dFdx(m0);
	vec2 dy = dFdy(m0);
	float ring = smoothstep(hole * 0.74, hole * 0.97, v_misc.x);
	if (ring < 0.004) {
		discard;
	}
	// from orbit the billows are smaller than a pixel: there the map is the picture, and it is lit
	// like the globe that takes over further out
	float orbit = smoothstep(far.x, far.y, v_misc.x);
	// the map is coarse: scatter fair-weather cumulus through its gaps
	float cov = clamp(max(map * 1.1, (big.a * 0.75 + big.r * 0.25) * fair - 0.06), 0.0, 1.0);
	if (cov < 0.02) {
		discard;
	}
	// derivatives jump at cube edges
	float dl = max(dot(dx, dx), dot(dy, dy));
	float px = v_misc.x * 0.004 / max(v_misc.y, 0.05);
	if (dl > px * px * 40.0) {
		dx = vec2(px, 0.0);
		dy = vec2(0.0, px);
	}
	vec3 rd = anchor * normalize(v_rd);
	vec3 sdir = anchor * sh_sun_dir;
	vec3 tang = rd - d * dot(rd, d);
	float slant = 1.0 / max(v_misc.y, 0.30);
	float tau = 0.0;
	float lit = 0.0;
	float wsum = 0.0;
	float step_k = thickness / float(layers) * slant / sh_radius;
	float trans = 1.0;
	// a wide jitter would comb the edges: just enough to hide the slices
	float jit = 0.35 + 0.3 * fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	for (int i = 0; i < layers && orbit < 0.99; i++) {
		// each layer sits a little deeper along the view ray; thin at bottom and top
		float f = (float(i) + jit) / float(layers);
		vec3 q = normalize(d + tang * (step_k * (float(i) + jit)));
		float prof = 1.0 - 0.45 * abs(f * 2.0 - 1.0);
		float dn = density(q, dx, dy, ax, cov * prof);
		if (dn > 0.003) {
			float ds = density(normalize(q + (sdir - q * dot(sdir, q)) * (170.0 / sh_radius)), dx, dy, ax, cov);
			float shade = exp(-(ds * 1.7 + dn * 0.7));
			float al = 1.0 - exp(-dn * dn * 6.0 * min(slant, 3.0) / float(layers));
			lit += trans * al * shade;
			wsum += trans * al;
			trans *= 1.0 - al;
		}
	}
	float alpha = mix(wsum, smoothstep(0.05, 0.85, map) * 0.94 * far.z, orbit);
	if (alpha < 0.003) {
		discard;
	}
	lit /= max(wsum, 1e-3);
	float c = dot(normalize(v_rd), sh_sun_dir);
	float ph = 0.62 + 0.38 * pow(max(c, 0.0), 6.0) * 2.4;       // silver lining towards the sun
	float powder = mix(1.0, 0.72, alpha);
	vec3 col = v_sun * (0.20 + 0.80 * lit) * ph * powder * 0.30 * light.x + v_sky * 0.34 * light.y;
	col = mix(col, (v_sun * max(dot(d, sdir), 0.0) * 0.95 / A_PI + v_sky * 0.12) * vec3(0.80, 0.82, 0.85), orbit);
	col *= tint;
	float fade = clamp(v_misc.x / 700.0, 0.0, 1.0) * near_fade * ring;
	ALBEDO = col * v_tr + v_ins;
	ALPHA = alpha * opacity * fade;
}
