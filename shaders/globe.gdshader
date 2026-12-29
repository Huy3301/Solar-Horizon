shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_back, depth_draw_never, fog_disabled, shadows_disabled;
// Any world seen from far away: painted back to front on the far plane, in true angular size.
#include "res://shaders/lib/atmo.gdshaderinc"
#include "res://shaders/lib/grade.gdshaderinc"

uniform samplerCube tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform samplerCube tex_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform samplerCube tex_clouds : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform samplerCube tex_night : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform float has_normal = 0.0;
uniform float has_clouds = 0.0;
uniform float has_ocean = 0.0;
uniform float gas = 0.0;
uniform mat3 body_basis;               // body -> render directions
uniform vec3 center_dir;               // camera -> centre, unit
uniform float ang = 0.1;               // radius / distance
uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_e = vec3(1.0);        // irradiance * exposure at this world
uniform vec3 oblate = vec3(1.0);
uniform vec3 rim_color = vec3(0.0);    // thin air glow for worlds with an atmosphere
uniform float rim_power = 3.0;
uniform float lunar = 0.0;
uniform float night_gain = 0.0;
uniform vec4 ring = vec4(0.0);         // inner, outer radius (in body radii), opacity
uniform sampler2D ring_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float haze_front = 0.0;        // 1 = seen through another world's air, 2 = has the bound air itself

varying vec3 v_d;
varying vec3 v_n;
varying vec3 v_view;
varying vec3 v_ins;
varying vec3 v_tr;

void vertex() {
	v_d = VERTEX;
	vec3 local = VERTEX * oblate;
	vec3 p = body_basis * local * ang;            // in units of the centre distance
	vec3 dir = center_dir + p;
	v_n = body_basis * normalize(VERTEX / oblate);
	v_view = -normalize(dir);
	v_ins = vec3(0.0);
	v_tr = vec3(1.0);
	if (haze_front > 0.5) {
		vec3 tr = vec3(1.0);
		vec3 ro = CAMERA_POSITION_WORLD - sh_center;
		// The same spherical frame as sky_dome, before projecting the oblate disk.
		vec3 axis = body_basis[1];
		float stretch = 1.0 / oblate.y - 1.0;
		ro += axis * dot(ro, axis) * stretch;
		vec3 rd = normalize(dir + axis * dot(dir, axis) * stretch);
		float b = dot(ro, rd);
		float s = b * b - dot(ro, ro) + sh_atm_top * sh_atm_top;
		if (s > 0.0) {
			vec3 lr, lm, lms;
			float t0 = max(-b - sqrt(s), 0.0);
			float t1 = max(-b + sqrt(s), 0.0);
			if (haze_front > 1.5) {
				float g = b * b - dot(ro, ro) + sh_radius * sh_radius;
				t1 = g > 0.0 ? max(-b - sqrt(g), t0) : 0.5 * (t0 + t1);
			}
			atm_march(ro, rd, t0, t1, 12, haze_front > 1.5 ? 1 : 0, 1.0, lr, lm, lms, tr);
			float c = dot(-v_view, sh_sun_dir);
			v_ins = (lr * phase_r(c) + lm * phase_m(c, sh_atm_g) + lms) * sh_sun_e;
			v_tr = tr;
		}
	}
	vec4 cp = PROJECTION_MATRIX * vec4((VIEW_MATRIX * vec4(dir, 0.0)).xyz * 100.0, 1.0);
	cp.z = 0.0;
	POSITION = cp;
}

void fragment() {
	vec3 d = normalize(v_d);
	vec3 ng = normalize(v_n);
	vec3 v = normalize(v_view);
	// The colour and normal cubes have different resolutions. At a face
	// boundary, keep both samples on the same face and preserve the original
	// gradients so the tiny correction cannot select a coarser mip.
	vec3 dx = dFdx(d);
	vec3 dy = dFdy(d);
	vec3 uv = d;
	if (gas > 0.5) {
		vec3 ad = abs(d);
		float major = max(ad.x, max(ad.y, ad.z));
		float second = max(min(ad.x, ad.y), min(max(ad.x, ad.y), ad.z));
		float width = clamp(max(length(dx), length(dy)), 0.004, 0.015);
		vec3 axis = ad.x == major ? vec3(1, 0, 0) : (ad.y == major ? vec3(0, 1, 0) : vec3(0, 0, 1));
		uv += sign(d) * axis * max(0.0, width - (major - second));
	}
	vec4 a = textureGrad(tex_albedo, uv, dx, dy);
	vec3 n = ng;
	if (has_normal > 0.5) {
		n = normalize(body_basis * (textureGrad(tex_normal, uv, dx, dy).xyz * 2.0 - 1.0));
	}
	float ndl = dot(n, to_sun);
	float g = dot(ng, to_sun);
	float ndv = max(dot(ng, v), 0.0);
	float sh = clamp(ndl, 0.0, 1.0);
	sh = mix(sh, 2.0 * sh / max(sh + ndv, 0.05) * 0.62 * smoothstep(0.0, 0.08, sh), lunar);
	if (haze_front < 1.5 && (rim_color.r + rim_color.b > 0.0 || gas > 0.5)) {
		sh = max(sh, 0.0) * smoothstep(-0.02, 0.12, g) + 0.03 * smoothstep(-0.2, 0.15, g);
	}
	vec3 col = grade_albedo(a.rgb);
	if (gas > 0.5) {
		// Give the mapped cloud belts contrast without adding procedural stripes.
		float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
		col = max(mix(vec3(luma), col, 1.24) * (0.79 + 0.54 * luma), vec3(0.0));
	}
	float spec = 0.0;
	if (has_ocean > 0.5) {
		// the detailed map holds land colours right across the sea and the shoreline in its alpha;
		// in the small one the sea is painted
		float water = max(1.0 - a.a, smoothstep(0.012, 0.030, a.b - a.r) * step(a.r, 0.05));
		col = mix(col, vec3(0.004, 0.021, 0.046), water);
		sh = mix(sh, clamp(g, 0.0, 1.0), water);
		vec3 h = normalize(to_sun + v);
		spec = water * pow(max(dot(ng, h), 0.0), 90.0) * 1.6 * smoothstep(0.0, 0.1, g);
	}
	vec3 lit = col * sh / A_PI + vec3(1.0, 0.86, 0.66) * spec * 0.25;
	if (has_clouds > 0.5) {
		float c = texture(tex_clouds, d).r;
		vec3 sb = to_sun * body_basis;
		float cs = texture(tex_clouds, normalize(d - (sb - d * dot(sb, d)) * -0.006)).r;
		lit *= 1.0 - 0.55 * cs;
		c = smoothstep(0.05, 0.85, c);
		lit = mix(lit, vec3(0.80, 0.82, 0.85) * (clamp(g, 0.0, 1.0) * 0.95 + 0.02 * smoothstep(-0.15, 0.1, g)) / A_PI, c * 0.94);
	}
	if (ring.z > 0.0) {
		// shadow of the rings on the cloud tops (body y = pole)
		vec3 sb = to_sun * body_basis;
		vec3 p = d * oblate;
		float t = -p.y / (abs(sb.y) > 1e-4 ? sb.y : 1e-4);
		float u = (length(p + sb * t) - ring.x) / (ring.y - ring.x);
		lit *= 1.0 - 0.75 * texture(ring_tex, vec2(u, 0.5)).a * step(0.0, t) * step(0.0, u) * step(u, 1.0);
	}
	float rim = pow(clamp(1.0 - ndv, 0.0, 1.0), rim_power);
	if (gas > 0.5) {
		lit *= 0.42 + 0.58 * pow(ndv, 0.45);
		// At grazing incidence the warm cloud tops give way to a thinner, cool limb.
		float dusk = (1.0 - smoothstep(0.0, 0.36, abs(g))) * smoothstep(-0.18, 0.04, g);
		lit += col * vec3(0.045, 0.022, 0.014) * dusk;
	}
	if (haze_front < 1.5) {
		lit += rim_color * rim * smoothstep(-0.25, 0.35, g) * mix(0.5, 0.24, gas);
	}
	lit *= sun_e;
	if (night_gain > 0.0) {
		float nl = texture(tex_night, d).r;
		lit += vec3(1.0, 0.72, 0.40) * nl * nl * night_gain * smoothstep(0.06, -0.12, g);
	}
	ALBEDO = lit * v_tr + v_ins;
}
