shader_type canvas_item;
render_mode unshaded, blend_disabled;
// One of the pictures of the shade around the camera: shaders/lib/sunmap.gdshaderinc. By the same formulas as the ground.
// Red: from this height on there is all of the sun, green: up to this height the hills leave nothing of it, both in metres
// above the middle of render space. Blue: what clouds leave of it.
#include "res://shaders/lib/height.gdshaderinc"
#include "res://shaders/lib/relief.gdshaderinc"
uniform mat3 anchor;                   // render axes in the axes of the world
uniform float anchor_alt;              // height of the middle of render space above the datum
uniform vec4 at = vec4(0.0, 0.0, 96.0, 64.0);            // middle (x, z) and reach in metres, pixels a side
uniform vec3 sun = vec3(0.0, 1.0, 0.0);                  // direction, in the axes of the world
uniform int steps = 48;                // at most. A number the compiler knew would tempt it to write them all out.
uniform sampler2D tex_shadow : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;    // of the cumulus
uniform vec4 shadow_at = vec4(0.0);    // centre xz, 1 / size, weight

void fragment() {
	vec2 pl = at.xy + (UV * 2.0 - 1.0) * at.z;
	float s = at.z * 2.0 / at.w;
	vec3 d = normalize(anchor * vec3(pl.x / body_radius, 1.0, pl.y / body_radius));
	vec2 dem;
	float h = terrain_height(d, log2(s), dem);
	if (tile_k.w > 0.5) {
		h = max(h, 0.0);               // the sea
	}
	vec2 top = relief_shade(d, h, s * 0.5, sun, max(s, 12.0), 9000.0, steps);        // a little finer: narrow crests count
	float clouds = 1.0;
	if (shadow_at.w > 0.0) {
		vec2 c = (pl - shadow_at.xy) * shadow_at.z;
		clouds = mix(1.0, textureLod(tex_shadow, c + 0.5, 0.0).r, shadow_at.w * (1.0 - smoothstep(0.34, 0.48, max(abs(c.x), abs(c.y)))));
	}
	COLOR = vec4(top - anchor_alt, clouds, 1.0);
}
