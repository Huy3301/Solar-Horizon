shader_type canvas_item;
render_mode unshaded, blend_disabled;
// What hills and clouds leave of the sunlight on the ground around the camera, by the same formulas as the ground itself.
// Rocks, plants and buildings look up in it: shaders/lib/sunmap.gdshaderinc.
#include "res://shaders/lib/height.gdshaderinc"
#include "res://shaders/lib/relief.gdshaderinc"
#define DRAWS_SUNMAP
#include "res://shaders/lib/sunmap.gdshaderinc"
uniform mat3 anchor;                   // render axes in the axes of the world
uniform vec4 at = vec4(0.0, 0.0, 250.0, 160.0);      // middle (x, z) and stretch in metres, pixels a side
uniform vec3 sun = vec3(0.0, 1.0, 0.0);              // direction, in the axes of the world
uniform int steps = 6;
uniform sampler2D tex_shadow : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;    // of the cumulus
uniform vec4 shadow_at = vec4(0.0);    // centre xz, 1 / size, weight

void fragment() {
	vec2 q = (UV - 0.5) / 0.494;
	vec2 x = sunmap_out(clamp(q, -1.0, 1.0), at.z);
	// how far the next pixel is
	vec2 w = at.z * (1.0 + at.z / SUNMAP_REACH) / pow(1.0 + at.z / SUNMAP_REACH - min(abs(q), vec2(1.0)), vec2(2.0)) * 2.0 / at.w;
	float s = max(w.x, w.y);
	vec2 pl = at.xy + x;
	vec3 d = normalize(anchor * vec3(pl.x / body_radius, 1.0, pl.y / body_radius));
	vec2 dem;
	float h = terrain_height(d, log2(s), dem);
	if (tile_k.w > 0.5) {
		h = max(h, 0.0);               // the sea
	}
	float lit = relief_light(d, h, s, sun, steps);
	if (shadow_at.w > 0.0) {
		vec2 c = (pl - shadow_at.xy) * shadow_at.z;
		lit *= mix(1.0, textureLod(tex_shadow, c + 0.5, 0.0).r, shadow_at.w * (1.0 - smoothstep(0.34, 0.48, max(abs(c.x), abs(c.y)))));
	}
	COLOR = vec4(lit, lit, lit, 1.0);
}
