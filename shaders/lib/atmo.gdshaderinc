// Physically based single + multiple scattering (after Hillaire 2020), marched per vertex.
// Look-up tables are baked by tools/pipeline/atmosphere.py.

global uniform vec3 sh_sun_dir;
global uniform vec3 sh_sun_e;          // sun irradiance above the air, times exposure
global uniform vec3 sh_center;         // centre of the current world, in render space
global uniform float sh_radius;
global uniform float sh_atm_top;       // radius of the top of the air, 0 = airless
global uniform vec4 sh_atm_h;          // Rayleigh height, Mie height, ozone centre, ozone width
global uniform vec3 sh_atm_br;
global uniform vec3 sh_atm_bms;
global uniform vec3 sh_atm_bme;
global uniform vec3 sh_atm_bo;
global uniform vec3 sh_atm_g;
global uniform float sh_haze;            // thins the air in front of scenery (1 = physical)
global uniform vec4 sh_mist;             // inside a cloud: its light, and how much of it hides every metre
global uniform vec4 sh_dust;             // what the wind keeps close to the ground: its light, and how much of a far ridge it covers
global uniform sampler2D sh_lut_t : filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D sh_lut_ms : filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D sh_lut_e : filter_linear_mipmap_anisotropic, repeat_enable;

const float A_PI = 3.14159265;

// The tables store values at texel centres that span the full 0..1 range.
vec2 lut_uv(vec2 x, vec2 size) {
	return (clamp(x, 0.0, 1.0) * (size - 1.0) + 0.5) / size;
}

float atm_dist_top(float r, float mu) {
	return max(0.0, -r * mu + sqrt(max(0.0, r * r * (mu * mu - 1.0) + sh_atm_top * sh_atm_top)));
}

vec3 atm_sun_t(float r, float mu) {
	r = clamp(r, sh_radius, sh_atm_top);
	float H = sqrt(sh_atm_top * sh_atm_top - sh_radius * sh_radius);
	float rho = sqrt(max(r * r - sh_radius * sh_radius, 0.0));
	float d = atm_dist_top(r, mu);
	float dmin = sh_atm_top - r;
	float dmax = rho + H;
	vec2 x = vec2((d - dmin) / max(dmax - dmin, 1e-3), rho / H);
	float ratio = sh_radius / r;
	float muh = -sqrt(max(0.0, 1.0 - ratio * ratio));
	return textureLod(sh_lut_t, lut_uv(x, vec2(128.0, 32.0)), 0.0).rgb * smoothstep(-0.012, 0.012, mu - muh);
}

vec3 atm_ms(float r, float mus) {
	float y = sqrt(clamp((r - sh_radius) / (sh_atm_top - sh_radius), 0.0, 1.0));
	return textureLod(sh_lut_ms, lut_uv(vec2(mus * 0.5 + 0.5, y), vec2(32.0)), 0.0).rgb;
}

// Sky light falling on a horizontal surface.
vec3 atm_sky_e(float r, float mus) {
	float y = sqrt(clamp((r - sh_radius) / (sh_atm_top - sh_radius), 0.0, 1.0));
	return textureLod(sh_lut_e, lut_uv(vec2(mus * 0.5 + 0.5, y), vec2(32.0, 16.0)), 0.0).rgb;
}

float phase_r(float c) {
	return 0.0596831 * (1.0 + c * c);
}

vec3 phase_m(float c, vec3 g) {
	vec3 g2 = g * g;
	return 0.1193662 * (1.0 - g2) * (1.0 + c * c) / ((2.0 + g2) * pow(max(1.0 + g2 - 2.0 * g * c, vec3(1e-4)), vec3(1.5)));
}

// Marches from ro (relative to the planet centre) along rd between t0 and t1.
// Rayleigh and Mie parts come back without their phase functions; lm also holds multiple scattering in lms.
void atm_march(vec3 ro, vec3 rd, float t0, float t1, int steps, int spread, float dens,
		out vec3 lr, out vec3 lm, out vec3 lms, out vec3 tr) {
	lr = vec3(0.0);
	lm = vec3(0.0);
	lms = vec3(0.0);
	tr = vec3(1.0);
	float len = t1 - t0;
	if (len <= 0.0) {
		return;
	}
	float prev = 0.0;
	for (int i = 0; i < steps; i++) {
		float a = float(i + 1) / float(steps);
		if (spread == 0) {          // camera inside the air: fine near the eye
			a = a * a;
		} else if (spread == 1) {   // looking down from space: fine near the ground
			a = 1.0 - (1.0 - a) * (1.0 - a);
		} else {                    // grazing the limb: fine in the middle
			float b = a * 2.0 - 1.0;
			a = 0.5 + 0.5 * b * (0.45 + 0.55 * b * b);
		}
		float t = t0 + len * 0.5 * (a + prev);
		float dt = len * (a - prev);
		prev = a;
		vec3 p = ro + rd * t;
		float r = length(p);
		float h = max(r - sh_radius, 0.0);
		float mus = dot(p, sh_sun_dir) / r;
		vec3 sr = sh_atm_br * exp(-h / sh_atm_h.x) * dens;
		float dm = exp(-h / sh_atm_h.y) * dens;
		vec3 sm = sh_atm_bms * dm;
		vec3 e = sr + sh_atm_bme * dm + sh_atm_bo * clamp(1.0 - abs(h - sh_atm_h.z) / sh_atm_h.w, 0.0, 1.0) + 1e-10;
		vec3 st = exp(-e * dt);
		vec3 k = tr * (1.0 - st) / e;
		vec3 ts = atm_sun_t(r, mus);
		lr += k * ts * sr;
		lm += k * ts * sm;
		lms += k * (sr + sm) * atm_ms(r, mus);
		tr *= st;
	}
}

void atm_haze(vec3 cam, vec3 pos, int steps, out vec3 inscatter, out vec3 trans) {
	inscatter = vec3(0.0);
	trans = vec3(1.0);
	if (sh_atm_top <= 0.0) {
		return;
	}
	vec3 ro = cam - sh_center;
	vec3 v = pos - cam;
	float dist = length(v);
	vec3 rd = v / max(dist, 1e-4);
	float r0 = length(ro);
	float t0 = 0.0;
	int spread = 0;
	if (r0 > sh_atm_top) {
		float b = dot(ro, rd);
		float disc = b * b - r0 * r0 + sh_atm_top * sh_atm_top;
		if (disc <= 0.0 || b >= 0.0) {
			return;
		}
		t0 = -b - sqrt(disc);
		spread = 1;
	}
	vec3 lr, lm, lms;
	// At 1:50 scale every metre holds fifty metres of haze: thin it out close to the eye.
	float near = mix(0.10, 1.0, smoothstep(100.0, 7000.0, dist));
	atm_march(ro, rd, t0, dist, steps, spread, sh_haze * near, lr, lm, lms, trans);
	float c = dot(rd, sh_sun_dir);
	inscatter = (lr * phase_r(c) + lm * phase_m(c, sh_atm_g * 0.88) * mix(0.6, 1.0, near) + lms) * sh_sun_e;
}

// Haze and clouds between the camera and a surface point: call from vertex(), add in fragment().
void atm_aerial(vec3 cam, vec3 pos, int steps, out vec3 inscatter, out vec3 trans) {
	atm_haze(cam, pos, steps, inscatter, trans);
	if (sh_dust.w > 0.0) {                   // sets the ridges apart, one behind the other
		float k = sh_dust.w * (1.0 - exp(-max(distance(cam, pos) - 25.0, 0.0) / 320.0));
		inscatter = mix(inscatter, sh_dust.rgb, k);
		trans *= 1.0 - k;
	}
	if (sh_mist.w > 0.0) {
		float k = exp(-distance(cam, pos) * sh_mist.w);
		inscatter = inscatter * k + sh_mist.rgb * (1.0 - k);
		trans *= k;
	}
}
