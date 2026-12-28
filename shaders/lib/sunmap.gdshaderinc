// A small picture of the ground around the camera, seen from above: what hills and clouds leave of the sunlight.
// Fine in the middle, coarse towards the rim. src/world/sun_map.gd has it drawn, by a shader that defines DRAWS_SUNMAP:
// it must not have the picture among its textures.

const float SUNMAP_REACH = 1400.0;     // from the middle to the rim, in metres

// From metres beside the middle to -1..1, and back.
vec2 sunmap_in(vec2 x, float stretch) {
	return clamp(x * (1.0 + stretch / SUNMAP_REACH) / (stretch + abs(x)), -1.0, 1.0);
}

vec2 sunmap_out(vec2 q, float stretch) {
	return q * stretch / (1.0 + stretch / SUNMAP_REACH - abs(q));
}

#ifndef DRAWS_SUNMAP
global uniform sampler2D sh_sunmap : filter_linear_mipmap_anisotropic, repeat_enable;
global uniform vec4 sh_sunmap_at;      // middle (x, z) and stretch in metres, how far it counts: 0..1

// What is left of the sun at a place near the ground, in render space.
float sun_left(vec3 p) {
	if (sh_sunmap_at.w <= 0.0) {
		return 1.0;
	}
	vec2 q = sunmap_in(p.xz - sh_sunmap_at.xy, sh_sunmap_at.z);
	return mix(1.0, textureLod(sh_sunmap, q * 0.494 + 0.5, 0.0).r, sh_sunmap_at.w);
}
#endif
