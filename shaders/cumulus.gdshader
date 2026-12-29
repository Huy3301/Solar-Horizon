shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;
// One fair-weather cloud. The sheets hold four clouds seen from five heights and lit from six sides;
// here they turn to the camera and mix those lights by where the sun stands (six-way lighting).
#include "res://shaders/lib/atmo.gdshaderinc"

uniform sampler2D tex_a : filter_linear_mipmap_anisotropic, repeat_enable;      // light from right, above, viewer; opacity
uniform sampler2D tex_b : filter_linear_mipmap_anisotropic, repeat_enable;      // light from left, below, behind
uniform float reach = 11000.0;
uniform float fade = 1.0;
const vec2 HALF = vec2(0.5, 0.3125);                 // sprite is 1 x 0.625

varying vec4 v_uv;         // two views of the same cloud
varying vec3 v_wp;         // light weights, positive axes
varying vec3 v_wn;         // and negative
varying vec4 v_ins;        // haze in front, opacity
varying vec3 v_sun;
varying vec3 v_sky;
varying vec4 v_mix;        // view blend, forward scattering, haze transmittance (mean), sun height

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float w = length(MODEL_MATRIX[0].xyz);
	vec3 up = normalize(o - sh_center);
	vec3 ray = o - CAMERA_POSITION_WORLD;
	float dist = length(ray);
	vec3 to = -ray / dist;
	float el = asin(clamp(dot(to, up), -1.0, 1.0));  // camera above (+) or below (-) the cloud
	float flat_k = smoothstep(0.98, 1.16, abs(el));
	float flip = INSTANCE_CUSTOM.y > 0.5 ? -1.0 : 1.0;
	vec3 r;
	vec3 u;
	float row0;
	float row1;
	float mixv = 0.0;
	float vis;
	if (INSTANCE_CUSTOM.w > 0.5) {                   // lying flat, for clouds straight above or below
		vec3 x = normalize(cross(up, mix(vec3(0.31, 0.2, 0.93), vec3(-0.8, 0.1, 0.6), INSTANCE_CUSTOM.y)));
		vec3 z = cross(x, up);
		float s = el < 0.0 ? 1.0 : -1.0;
		r = x;
		u = z * s;
		to = -up * s;
		row0 = el < 0.0 ? 0.0 : 4.0;
		row1 = row0;
		vis = flat_k;
	} else {
		r = normalize(cross(up, to)) * flip;
		u = cross(to, r * flip);
		float k = clamp(el / 0.733 + 1.0, 0.0, 2.0);
		row0 = min(floor(k), 1.0);
		mixv = smoothstep(0.25, 0.75, k - row0);
		row0 += 1.0;
		row1 = row0 + 1.0;
		vis = 1.0 - flat_k;
	}
	vis *= smoothstep(0.35, 0.95, dist / w) * (1.0 - smoothstep(reach * 0.72, reach * 0.98, dist)) * INSTANCE_CUSTOM.z * fade;
	vec2 c = UV - 0.5;
	vec3 wp = o + (r * c.x + u * -c.y * 0.625) * w;
	if (vis < 0.004) {
		wp = o;                                      // collapses to nothing
	}
	vec2 uv = clamp(UV, 0.004, 0.996);
	float col = floor(INSTANCE_CUSTOM.x * 4.0);
	v_uv = vec4((uv.x + col) * 0.25, (uv.y + row0) * 0.2, (uv.x + col) * 0.25, (uv.y + row1) * 0.2);
	vec3 l = vec3(dot(sh_sun_dir, r), dot(sh_sun_dir, u), dot(sh_sun_dir, to));
	vec3 lp = max(l, 0.0);
	vec3 ln = max(-l, 0.0);
	v_wp = lp * lp;
	v_wn = ln * ln;
	float rs = length(o - sh_center);
	float mus = dot(up, sh_sun_dir);
	v_sun = atm_sun_t(rs, mus) * sh_sun_e;
	v_sky = atm_sky_e(rs, mus) * sh_sun_e;
	vec3 ins, tr;
	atm_aerial(CAMERA_POSITION_WORLD, wp, 5, ins, tr);
	v_ins = vec4(ins, vis);
	v_sun *= tr;
	v_sky *= tr;
	float f = max(dot(-to, sh_sun_dir), 0.0);
	v_mix = vec4(mixv, pow(f, 9.0), 0.0, max(mus, 0.0));
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(wp, 1.0));
}

void fragment() {
	vec4 a = texture(tex_a, v_uv.xy);
	vec3 b = texture(tex_b, v_uv.xy).rgb;
	if (v_mix.x > 0.01) {
		a = mix(a, texture(tex_a, v_uv.zw), v_mix.x);
		b = mix(b, texture(tex_b, v_uv.zw).rgb, v_mix.x);
	}
	float al = a.a * v_ins.a;
	if (al < 0.004) {
		discard;
	}
	vec3 lp = a.rgb * a.rgb;                         // stored as square roots
	vec3 ln = b * b;
	// Against the sun the thin rim shines, but these clouds stand in one another's way: a full share of it for each of
	// them would draw an outline round every one, like a pencil.
	float lit = dot(lp, v_wp) + dot(ln.xy, v_wn.xy) + ln.z * v_wn.z * 0.42;
	float lining = ln.z * v_mix.y * (1.2 - a.a);
	// light that has bounced many times fills the inside evenly
	float deep = 0.30 + 0.40 * lp.y + 0.30 * lp.z;
	vec3 c = v_sun * (lit * 0.30 + deep * 0.17 * (0.35 + 0.65 * v_mix.w) + lining * 0.16);
	c += v_sky * (lp.y * 0.34 + ln.y * 0.12 + 0.10);
	c += v_sun * vec3(0.95, 0.9, 0.72) * (ln.y * v_mix.w * 0.045);      // light thrown back by the land
	c *= mix(vec3(0.80, 0.87, 1.05), vec3(1.10, 1.03, 0.96), smoothstep(0.08, 0.55, lit));      // the shade is blue, the light warm
	ALBEDO = c + v_ins.rgb;
	ALPHA = al;
}
