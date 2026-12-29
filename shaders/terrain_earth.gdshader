shader_type spatial;
render_mode skip_vertex_transform, ambient_light_disabled, cull_back;
// Earth: land cover from satellite colour, snow, beaches, ocean with depth colour and sun glint, city lights.
#define HAS_OCEAN
#define HAS_SPECULAR
#include "res://shaders/lib/terrain.gdshaderinc"

uniform samplerCube tex_clouds : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform samplerCube tex_night : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform float cloud_alt = 1050.0;
uniform sampler2D tex_shadow : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;   // shadows of the nearby cumulus
uniform vec4 shadow_at = vec4(0.0);                   // centre xz, 1 / size, weight
global uniform float sh_time;

vec2 wave_slope(vec2 p, vec2 dx, vec2 dy, float dist) {
	// a few directional ripples plus the ripple tile, fading before they alias
	vec2 s = vec2(0.0);
	float t = sh_time;
	vec2 a = tile_slope(textureGrad(tileb_m, p / 41.0 + vec2(t * 0.011, t * 0.004), dx / 41.0, dy / 41.0));
	vec2 b = tile_slope(textureGrad(tileb_m, vec2(-p.y, p.x) / 23.0 + vec2(-t * 0.013, t * 0.009), vec2(-dx.y, dx.x) / 23.0, vec2(-dy.y, dy.x) / 23.0));
	vec2 c = tile_slope(textureGrad(tileb_m, p.yx / 190.0 + vec2(t * 0.003, -t * 0.002), dx.yx / 190.0, dy.yx / 190.0));
	s += (a + b) * 0.22 * (1.0 - smoothstep(200.0, 2600.0, dist));
	s += c * 0.20 * (1.0 - smoothstep(2000.0, 16000.0, dist));
	return s;
}

// Metres along the face of the cube that looks this way, so that what is drawn with them stays where it is on the planet.
void sea_chart(vec3 d, Around near, out vec2 p, out vec2 dx, out vec2 dy) {
	vec3 a = abs(d);
	float x = step(max(a.y, a.z), a.x);
	float y = (1.0 - x) * step(a.z, a.y);
	float z = 1.0 - x - y;
	float km = body_radius * 0.7853982;
	p = (near.uv[0] * x + near.uv[1] * y + near.uv[2] * z) * km;
	dx = (near.duv[0].xy * x + near.duv[1].xy * y + near.duv[2].xy * z) * km;
	dy = (near.duv[0].zw * x + near.duv[1].zw * y + near.duv[2].zw * z) * km;
}

// From high up the lights are a satellite picture. Closer it breaks up into street lamps, and those go out
// around the camera, because the ground the player stands on is open country.
vec3 city_lights(vec3 d, vec3 dx, vec3 dy, float dist) {
	const float BLOCK = 27.0;
	float nl = textureGrad(tex_night, d, dx, dy).r;
	float far = smoothstep(6000.0, 24000.0, dist);
	vec3 sum = vec3(1.0, 0.70, 0.38) * nl * nl * 1.6 * far;
	if (far < 1.0) {
		// fixed to the planet: the face of a cube, in metres
		vec3 a = abs(d);
		vec2 p = (a.y > max(a.x, a.z) ? d.xz / a.y : (a.x > a.z ? d.yz / a.x : d.xy / a.z)) * body_radius / BLOCK;
		vec2 c = floor(p);
		vec3 r = fract(c.xyx * vec3(0.1031, 0.1030, 0.0973));
		r += dot(r, r.yzx + 33.33);
		r = fract((r.xxy + r.yzz) * r.zyx);
		vec2 q = (p - c - 0.5 - (r.xy - 0.5) * 0.75) * BLOCK;
		// a lamp smaller than a pixel is drawn a pixel wide and dimmer, so it never flickers
		float wide = clamp(length(abs(dx) + abs(dy)) * body_radius * 0.6, 1.7, 9.0);
		float lamp = exp(-dot(q, q) / (wide * wide)) * 2.9 / (wide * wide) * step(r.z, nl * 1.3);
		sum += mix(vec3(1.0, 0.66, 0.32), vec3(0.95, 0.95, 1.0), step(0.8, r.x)) * mix(4.0, 14.0, r.y * r.y) * lamp * (1.0 - far) * smoothstep(120.0, 700.0, dist);
	}
	return sum;
}

void fragment() {
	vec3 d = normalize(v_dir);
	vec3 ddx = dFdx(d);
	vec3 ddy = dFdy(d);
	Around near = look_around(d);
	vec4 mt = texture(tex_albedo, d);
	vec3 macro = mt.rgb;
	float dist = v_misc.z;
	// red soil under blue air comes out mauve, so it leans to ochre here, until from orbit it is the globe's again
	macro *= mix(vec3(1.0), vec3(0.94, 1.09, 0.76), smoothstep(1.12, 1.65, macro.r / max(macro.g, 0.001)) * (1.0 - smoothstep(30000.0, 90000.0, dist)));
	// The relief knows no coves and no spits. Noise lays them in, a hand's breadth high, but not where one stands: there the
	// water has to begin where feet get wet. The line is as sharp as a pixel, and from far away it is the satellite's.
	vec2 sea, sea_dx, sea_dy;
	sea_chart(d, near, sea, sea_dx, sea_dy);
	vec4 wide = vec4(0.48, 0.54, 0.50, 0.47);                              // the mean of the picture
	vec4 small = wide;
	if (dist < 9000.0) {
		wide = textureGrad(tex_noise, sea / 310.0, sea_dx / 310.0, sea_dy / 310.0);
		small = textureGrad(tex_noise, sea.yx / 53.0, sea_dx.yx / 53.0, sea_dy.yx / 53.0);
	}
	float h = v_misc.x + ((wide.a - 0.47) * 0.62 + (small.r - 0.48) * 0.22) * smoothstep(40.0, 200.0, dist)
			* (1.0 - smoothstep(0.5, 1.8, abs(v_misc.x)));
	float edge = max(abs(dFdx(h)) + abs(dFdy(h)), 0.012);
	float land = mix(smoothstep(-edge, edge, h), smoothstep(0.35, 0.65, mt.a), smoothstep(2500.0, 9000.0, dist));
	vec3 up = d * anchor;
	// cloud shadows
	vec3 sdir = anchor * sh_sun_dir;
	float mus = dot(d, sdir);
	float cl = texture(tex_clouds, normalize(d * body_radius + sdir * (cloud_alt / max(mus, 0.12)))).r;
	float shade = 1.0 - 0.72 * smoothstep(0.12, 0.75, cl);
	vec2 suv = (v_plane - shadow_at.xy) * shadow_at.z;
	float near_k = shadow_at.w * (1.0 - smoothstep(0.34, 0.48, max(abs(suv.x), abs(suv.y))));
	if (near_k > 0.0) {
		shade = mix(shade, textureLod(tex_shadow, suv + 0.5, 0.0).r, near_k);
	}

	vec3 al = vec3(0.0), nw = up;
	float ro = 1.0, ao = 1.0;
	if (land > 0.002) {
		float lum = dot(macro, vec3(0.3, 0.6, 0.1));
		float green = clamp((macro.g - max(macro.r, macro.b)) / max(lum, 0.01) * 3.0, 0.0, 1.0);
		vec4 pat;
		vec2 fine;
		// open woodland: dark crowns gather where the satellite saw green
		shade_ground(d, macro, 1.0, near, al, nw, ro, ao, pat, fine);
		float trees = smoothstep(0.50, 0.72, pat.w * 0.6 + pat.y * 0.4 + green * 0.30 - 0.06) * smoothstep(0.05, 0.4, green)
			* smoothstep(60.0, 260.0, dist) * (1.0 - v_misc.w);
		al *= mix(vec3(1.0), vec3(0.42, 0.52, 0.40), trees * 0.8);
		// and from the air, where the satellite picture is a blur, the bush is a sprinkle of dark clumps
		float air = smoothstep(150.0, 600.0, dist) * (1.0 - smoothstep(2500.0, 7000.0, dist));
		float bush = smoothstep(0.50, 0.60, wide.g * 0.42 + small.a * 0.26 * (1.0 - smoothstep(500.0, 1500.0, dist)) + wide.a * 0.26 * smoothstep(500.0, 1500.0, dist)
				+ pat.y * 0.42 - 0.06 + green * 0.08) * smoothstep(0.02, 0.3, green) * (1.0 - v_misc.w);
		al *= mix(1.0 + (wide.r - 0.48) * 0.5 * air, mix(1.0, 0.50, air), bush);
		float flatness = dot(nw, up);
		// up close the satellite's flat olive becomes sun-bleached grass with greener hollows
		float veg = smoothstep(0.05, 0.45, (macro.g - macro.b) / max(lum, 0.01)) * (1.0 - smoothstep(0.13, 0.26, lum)) * (1.0 - smoothstep(700.0, 4200.0, dist));
		if (veg > 0.004) {
			float straw = smoothstep(0.30, 0.66, pat.y * 0.45 + pat.z * 0.25 + pat.w * 0.30);
			vec3 turf = mix(vec3(0.088, 0.122, 0.040), vec3(0.270, 0.205, 0.098), straw);
			float grain = clamp(dot(al, vec3(0.3, 0.6, 0.1)) / max(lum, 0.004), 0.25, 2.2);
			al = mix(al, turf * grain, veg * 0.85 * smoothstep(0.55, 0.8, flatness));
		}
		// a pale beach, wet where the waves run up, and dunes that grass has got hold of
		float beach = (1.0 - smoothstep(1.1, 2.3, h + (wide.r - 0.48) * 3.2 + (small.a - 0.47) * 1.4)) * smoothstep(0.80, 0.95, flatness)
				* (1.0 - smoothstep(0.35, 0.6, lum)) * (1.0 - smoothstep(4000.0, 9000.0, dist));
		al = mix(al, vec3(0.44, 0.365, 0.25) * mix(0.90, 1.08, small.g) * mix(0.46, 1.0, smoothstep(0.08, 0.34, h)), beach);
		// snow caps where the satellite saw none but the height says so
		float snow = smoothstep(200.0, 300.0, h + (flatness - 0.8) * 90.0 - (1.0 - abs(d.y)) * 60.0 + abs(d.y) * 160.0) * smoothstep(0.55, 0.8, flatness);
		al = mix(al, vec3(0.80, 0.83, 0.88), snow);
		ro = mix(ro, 0.55, snow);
		paint_site(near, fine, 0.0, al, nw, ro);
	}
	float spec = 0.0;
	if (land < 0.998) {
		float depth = max(-h, 0.0);
		float far = smoothstep(3000.0, 12000.0, dist);
		vec2 ws = wave_slope(v_plane, near.dx, near.dy, dist);
		vec3 wn = normalize(up - vec3(ws.x, 0.0, ws.y));
		vec3 V = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
		float fr = 0.02 + 0.98 * pow(1.0 - clamp(dot(wn, V), 0.0, 1.0), 5.0);
		// Body colour: pale turquoise over sand, then blue. Everything is 50 times smaller here, the depth as well, so the
		// water takes light away that much faster. Seagrass grows in dark meadows where the surf does not reach.
		vec3 absorb = exp(-depth * vec3(3.0, 0.92, 0.60));
		vec3 deep = vec3(0.003, 0.019, 0.046);
		vec4 vast = textureGrad(tex_noise, sea.yx / 1900.0, sea_dx.yx / 1900.0, sea_dy.yx / 1900.0);
		float meadow = smoothstep(0.43, 0.63, vast.r * 0.55 + wide.r * 0.32 + small.b * 0.13) * smoothstep(0.45, 0.95, depth);
		vec3 bed = vec3(0.32, 0.37, 0.27) * mix(vec3(1.0), vec3(0.24, 0.40, 0.38), meadow * 0.85);
		vec3 wc = deep + bed * absorb * 0.8 * (1.0 - far);
		wc *= 1.0 + (vast.a - 0.47) * 0.5 * (1.0 - far);
		// Surf: the swell breaks in lines that run up the beach, torn here and there, and leaves a seam of foam.
		float torn = small.a * 0.6 + wide.b * 0.4;
		float swell = sin(depth * 15.0 + sh_time * 0.6 + (wide.g - 0.54) * 7.0);
		float surf = smoothstep(0.70, 0.98, swell) * smoothstep(0.42, 0.62, torn) * (1.0 - smoothstep(0.22, 0.70, depth)) * (1.0 - smoothstep(0.04, 0.16, edge));
		float seam = (1.0 - smoothstep(0.0, max(0.075 + 0.045 * sin(sh_time * 0.8 + wide.b * 14.0), edge * 1.5), depth)) * mix(0.45, 1.0, small.g);
		float foam = max(surf * 0.75, seam) * (1.0 - smoothstep(1500.0, 5000.0, dist)) * (1.0 - far);
		wc = mix(wc, vec3(0.70), foam * 0.85);
		float ry = clamp(dot(reflect(-V, wn), up), 0.0, 1.0);
		vec3 refl = v_sky / A_PI * mix(vec3(1.25, 1.22, 1.15), vec3(0.42, 0.55, 0.85), pow(ry, 0.45));
		al = mix(wc * (1.0 - fr), al, land);
		EMISSION = refl * fr * (1.0 - land) * v_trans;
		nw = normalize(mix(wn, nw, land));
		ro = mix(mix(0.13, 0.30, smoothstep(300.0, 9000.0, dist)), ro, land);
		ao = mix(1.0, ao, land);
		spec = mix(0.55, spec, land);
	}
	v_face = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	NORMAL = (VIEW_MATRIX * vec4(sh_sun_dir, 0.0)).xyz;
	ALBEDO = al * v_trans * shade;
	ROUGHNESS = calm_ground(nw, clamp(ro, 0.08, 1.0));
	SPECULAR = 0.0;
	v_gloss = spec * shade;
	float upk = dot(nw, up) * 0.5 + 0.5;
	EMISSION += al * (v_sky * mix(0.35, 1.0, upk) * mix(0.8, 1.0, shade) + planet_shine(nw)) * (ao / A_PI) * v_trans + v_inscatter;
	float night = smoothstep(0.05, -0.10, mus);
	if (night > 0.0) {
		EMISSION += city_lights(d, ddx, ddy, dist) * night * land * v_trans;
	}
	EMISSION += scan_ring((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}
