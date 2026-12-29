// Surroundings seen by solid objects: a sky above, lit ground below, black space elsewhere.
// Far cheaper than reflection probes and always in step with the atmosphere model.
#include "res://shaders/lib/atmo.gdshaderinc"

global uniform vec3 sh_amb_sky;        // sky irradiance * exposure
global uniform vec3 sh_amb_ground;     // light leaving the ground * exposure
global uniform float sh_ground_k;      // 1 on the surface, fading to 0 in deep space
global uniform vec3 sh_up;
global uniform vec3 sh_shine;          // light of the brightest world in the sky and of the stars * exposure
global uniform vec3 sh_shine_dir;

// A pipe or a bevel narrower than a few pixels shows its highlight on one pixel and not on the next, and that sparkles
// with every step. So a highlight is as wide as the surface turns within a pixel (Kaplanyan and others 2016, Tokuyoshi
// and Kaplanyan 2019). The normal itself stays what it is: dust and daylight would swim with the eye otherwise.
// Call it only outside of branches, it reads the neighbouring pixels.
float calm_rough(vec3 n, float rough) {
	vec3 dx = dFdx(n);
	vec3 dy = dFdy(n);
	float a = rough * rough;
	return sqrt(sqrt(min(a * a + 0.5 * (dot(dx, dx) + dot(dy, dy)), 1.0)));
}

vec3 env_diffuse(vec3 n) {
	float k = dot(n, sh_up) * 0.5 + 0.5;
	return mix(sh_amb_ground * sh_ground_k, sh_amb_sky, k) + sh_shine * clamp(dot(n, sh_shine_dir) * 0.7 + 0.3, 0.0, 1.0);
}

vec3 env_specular(vec3 r, float rough) {
	float e = dot(r, sh_up);
	float w = rough * 0.7 + 0.03;
	vec3 sky = sh_amb_sky / A_PI * mix(1.5, 0.55, sqrt(clamp(e, 0.0, 1.0)));
	vec3 ground = sh_amb_ground / A_PI * sh_ground_k * mix(1.0, 0.75, clamp(-e, 0.0, 1.0));
	return mix(ground, sky, smoothstep(-w, w, e));
}

// Adds indirect light for a surface; n and v in world space.
vec3 env_light(vec3 albedo, float metallic, float rough, float spec, float ao, vec3 n, vec3 v) {
	vec3 f0 = mix(vec3(0.08 * spec), albedo, metallic);
	float ndv = clamp(dot(n, v), 0.0, 1.0);
	vec3 f = f0 + (max(vec3(1.0 - rough), f0) - f0) * pow(1.0 - ndv, 5.0);
	vec3 dif = env_diffuse(n) * albedo * (1.0 - metallic) / A_PI;
	float occ = clamp(pow(ndv + ao, 2.0) - 1.0 + ao, 0.0, 1.0);
	return dif * ao + env_specular(reflect(-v, n), rough) * f * occ * mix(1.0, 0.55, rough);
}
