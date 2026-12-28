// Small pictures of the ground around the camera, seen from above, side by side in one texture. Each reaches four times as
// far as the one before. They keep how high the shade of the hills reaches (shaders/lib/relief.gdshaderinc) and what clouds
// leave of the sun. src/world/sun_map.gd has them drawn, by shaders/sun_map.gdshader.

const float SUNMAP_NEAR = 96.0;        // from the middle of the finest one to its rim, in metres
const int SUNMAP_LEVELS = 5;

global uniform sampler2D sh_sunmap : filter_linear_mipmap_anisotropic, repeat_enable;
global uniform vec4 sh_sunmap_at;      // xy: camera, z: pixels a side, w: how high the camera is over the ground. Negative: nothing drawn
global uniform mat4 sh_sunmap_mid;     // the middles one after the other. Last: radius of the world, and the same up to render space

vec3 sunmap_level(vec2 x, int i) {
	float n = sh_sunmap_at.z;
	vec4 two = i < 2 ? sh_sunmap_mid[0] : (i < 4 ? sh_sunmap_mid[1] : sh_sunmap_mid[2]);
	float gap = SUNMAP_NEAR * 2.0 / n * exp2(2.0 * float(i));
	vec2 px = clamp((x - (i % 2 == 0 ? two.xy : two.zw)) / gap + n * 0.5, 0.5, n - 0.5);
	return textureLod(sh_sunmap, vec2(px.x + n * float(i), px.y) / vec2(n * float(SUNMAP_LEVELS), n), 0.0).rgb;
}

// How far a place is from the camera, measured by the finest picture.
float sunmap_far(vec2 x) {
	vec2 b = abs(x - sh_sunmap_at.xy);
	return max(max(b.x, b.y), sh_sunmap_at.w) / SUNMAP_NEAR;
}

// At a place on the tangent plane. x: from this height on there is all of the sun, y: up to this height nothing of it, both
// in metres above the middle of render space, z: what clouds leave of it, w: how far this counts, less towards the last rim.
vec4 sunmap(vec2 x) {
	float r = sunmap_far(x);
	int last = SUNMAP_LEVELS - 1;
	if (sh_sunmap_at.w < 0.0 || r >= 0.9 * exp2(2.0 * float(last))) {
		return vec4(0.0, -1.0, 1.0, 0.0);
	}
	int i = int(clamp(ceil(0.5 * log2(max(r, 0.1) / 0.9)), 0.0, float(last)));
	float rim = smoothstep(0.65, 0.9, r / exp2(2.0 * float(i)));
	vec3 a = sunmap_level(x, i);
	if (i < last && rim > 0.0) {
		a = mix(a, sunmap_level(x, i + 1), rim);
		rim = 0.0;
	}
	return vec4(a, 1.0 - rim);
}

// What hills and clouds leave of the sun at a point in render space.
float sun_left(vec3 p) {
	vec2 r = sh_sunmap_mid[3].xy;
	float up = max(p.y + r.y, 1.0);
	vec4 m = sunmap(p.xz * r.x / up);
	float y = length(vec3(p.x, up, p.z)) - r.y;
	return mix(1.0, clamp((y - m.y) / max(m.x - m.y, 0.01), 0.0, 1.0) * m.z, m.w);
}
