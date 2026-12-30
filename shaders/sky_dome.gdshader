shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, blend_premul_alpha, fog_disabled, shadows_disabled;
// The air itself. A camera-centred dome whose rows crowd towards the horizon; each vertex
// marches the scattering integral, each pixel only applies the phase functions.
// The same mesh draws the blue sky from the ground and the glowing limb from orbit.
#include "res://shaders/lib/atmo.gdshaderinc"

uniform vec4 polar = vec4(0.0, 0.0, 0.0, 1.0);  // spin axis and polar radius in equatorial radii
uniform float overlap = 0.12;          // how far the limb reaches in over the disc
uniform float drop = 0.0;              // how far the ground in view lies below the datum

varying vec3 v_r;
varying vec3 v_m;
varying vec3 v_ms;
varying vec3 v_rd;
varying float v_t;

void vertex() {
	// UV.x = azimuth 0..1, UV.y = elevation row 0..1
	vec3 ro = CAMERA_POSITION_WORLD - sh_center;
	// March in the spherical coordinates of the air tables. Flatten the rays
	// again for projection so the limb stays on the cloud tops at both poles.
	ro += polar.xyz * dot(ro, polar.xyz) * (1.0 / polar.w - 1.0);
	float gr = sh_radius - drop;
	float r = max(length(ro), gr + 0.5);
	vec3 up = ro / r;
	vec3 sd = sh_sun_dir - up * dot(sh_sun_dir, up);
	vec3 ax = length(sd) > 1e-3 ? normalize(sd) : normalize(cross(up, vec3(0.0, 0.0, 1.0)));
	vec3 az = cross(up, ax);
	float th = asin(clamp(gr / r, 0.0, 1.0));                  // horizon, measured from the nadir
	bool inside = r < sh_atm_top;
	float t1 = inside ? A_PI : asin(clamp(sh_atm_top / r, 0.0, 1.0));
	float v = UV.y;
	float th0 = th - (inside ? 0.02 : (t1 - th) * overlap);
	float theta = th0 + (t1 - th0) * (inside ? v * v : pow(v, 1.35));
	float phi = (UV.x * 2.0 - 1.0) * A_PI;
	phi = phi * (0.55 + 0.45 * abs(phi) / A_PI);               // denser around the sun
	vec3 rd = -up * cos(theta) + (ax * cos(phi) + az * sin(phi)) * sin(theta);
	float b = dot(ro, rd);
	float c0 = r * r - sh_atm_top * sh_atm_top;
	float disc = b * b - c0;
	vec3 tr = vec3(1.0);
	vec3 lr = vec3(0.0);
	vec3 lm = vec3(0.0);
	vec3 lms = vec3(0.0);
	if (disc > 0.0 && sh_atm_top > 0.0) {
		float s = sqrt(disc);
		float ta = max(-b - s, 0.0);
		float tb = -b + s;
		float dg = b * b - r * r + gr * gr;
		if (dg > 0.0 && b < 0.0) {
			tb = -b - sqrt(dg);
		}
		atm_march(ro, rd, ta, max(tb, ta), 20, inside ? 0 : 2, 1.0, lr, lm, lms, tr);
	}
	v_r = lr;
	v_m = lm;
	v_ms = lms;
	rd += polar.xyz * dot(rd, polar.xyz) * (polar.w - 1.0);
	v_rd = rd;
	v_t = dot(tr, vec3(0.33333));
	vec4 cp = PROJECTION_MATRIX * vec4((VIEW_MATRIX * vec4(rd, 0.0)).xyz * 100.0, 1.0);
	cp.z = 0.0;                                                // on the far plane
	POSITION = cp;
}

void fragment() {
	float c = dot(normalize(v_rd), sh_sun_dir);
	float k = exp(-3000.0 * sh_mist.w);                        // nothing of the sky is left inside a cloud
	// Boost the forward aerosol lobe only at grazing light. The transmittance
	// tables still determine the colour, including the blue near a Martian sunset.
	vec3 up = normalize(CAMERA_POSITION_WORLD - sh_center);
	float low_sun = 1.0 - smoothstep(0.03, 0.29, abs(dot(up, sh_sun_dir)));
	float rim = 1.0 - smoothstep(0.0, 0.24, abs(dot(up, normalize(v_rd))));
	float glow = low_sun * rim * smoothstep(0.12, 1.0, c);
	ALBEDO = (v_r * phase_r(c) + v_m * phase_m(c, sh_atm_g) * (1.0 + 0.38 * glow) + v_ms) * sh_sun_e * k + sh_mist.rgb * (1.0 - k);
	ALPHA = clamp(1.0 - v_t * k, 0.0, 1.0);
}
