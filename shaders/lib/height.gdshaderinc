// The one height function of the game: real elevation data + simulated detail tiles.
// src/world/height_field.gd evaluates exactly the same thing on the CPU.

#include "res://shaders/lib/cube.gdshaderinc"

uniform sampler2D dem_tex : filter_linear_mipmap_anisotropic, repeat_enable;  // 3x2 faces, RG = 16-bit height, B = mask
uniform vec4 dem_info;         // face size incl. gutter, gutter, lowest height, step
uniform float body_radius = 1000.0;
uniform sampler2D tile0_h : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tile1_h : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tileb_h : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tile_k;           // uv scale of tile 0, 1, b ; w = 1 for worlds with a sea level
uniform vec4 tile_amp;         // amplitude of 0, 1, b on plains, b in rugged terrain
uniform vec3 tile_texel;       // metres per texel
uniform vec4 flat_pos[6];      // body direction * radius of a levelled site, w = inner radius
uniform vec4 flat_h[6];        // x = height, y = outer radius, z = 1 if used

vec2 dem_face(vec3 d, int axis) {
	int layer = cube_layer(d, axis);
	float n = dem_info.x - 2.0 * dem_info.y;
	vec2 p = (cube_warp(cube_st(d, axis)) * 0.5 + 0.5) * n + dem_info.y;
	vec2 c = floor(p);
	vec2 f = p - c - 0.5;
	vec2 w0 = 0.5 * (0.5 - f) * (0.5 - f);
	vec2 w1 = 0.75 - f * f;
	vec2 w2 = 0.5 * (0.5 + f) * (0.5 + f);
	ivec2 o = ivec2(c) + ivec2(layer % 3, layer / 3) * int(dem_info.x);
	vec2 s = vec2(0.0);
	vec3 t;
	t = texelFetch(dem_tex, o + ivec2(-1, -1), 0).rgb; s += vec2(dot(t.rg, vec2(255.0, 65280.0)), t.b) * w0.x * w0.y;
	t = texelFetch(dem_tex, o + ivec2(0, -1), 0).rgb; s += vec2(dot(t.rg, vec2(255.0, 65280.0)), t.b) * w1.x * w0.y;
	t = texelFetch(dem_tex, o + ivec2(1, -1), 0).rgb; s += vec2(dot(t.rg, vec2(255.0, 65280.0)), t.b) * w2.x * w0.y;
	t = texelFetch(dem_tex, o + ivec2(-1, 0), 0).rgb; s += vec2(dot(t.rg, vec2(255.0, 65280.0)), t.b) * w0.x * w1.y;
	t = texelFetch(dem_tex, o, 0).rgb; s += vec2(dot(t.rg, vec2(255.0, 65280.0)), t.b) * w1.x * w1.y;
	t = texelFetch(dem_tex, o + ivec2(1, 0), 0).rgb; s += vec2(dot(t.rg, vec2(255.0, 65280.0)), t.b) * w2.x * w1.y;
	t = texelFetch(dem_tex, o + ivec2(-1, 1), 0).rgb; s += vec2(dot(t.rg, vec2(255.0, 65280.0)), t.b) * w0.x * w2.y;
	t = texelFetch(dem_tex, o + ivec2(0, 1), 0).rgb; s += vec2(dot(t.rg, vec2(255.0, 65280.0)), t.b) * w1.x * w2.y;
	t = texelFetch(dem_tex, o + ivec2(1, 1), 0).rgb; s += vec2(dot(t.rg, vec2(255.0, 65280.0)), t.b) * w2.x * w2.y;
	return vec2(s.x * dem_info.w + dem_info.z, s.y);
}

// x = height of the elevation model, y = ruggedness 0..1
vec2 dem_sample(vec3 d) {
	vec3 a = abs(d);
	int ax = a.x >= a.y ? (a.x >= a.z ? 0 : 2) : (a.y >= a.z ? 1 : 2);
	vec2 s = dem_face(d, ax);
	vec3 b = a / a[ax];
	b[ax] = 0.0;
	int ax2 = b.x >= b.y ? (b.x >= b.z ? 0 : 2) : (b.y >= b.z ? 1 : 2);
	if (b[ax2] > 0.985) {
		s = mix(s, dem_face(d, ax2), 0.5 * smoothstep(0.985, 1.0, b[ax2]));
	}
	return s;
}

vec3 tile_weights(vec3 d) {
	vec3 a = abs(d);
	vec3 w = smoothstep(0.90, 1.0, a / max(a.x, max(a.y, a.z)));
	return w / (w.x + w.y + w.z);
}

vec3 tile_gain(vec2 dem) {
	float land = tile_k.w > 0.5 ? clamp((dem.x - 0.5) / 14.0, 0.0, 1.0) : 1.0;
	return land * vec3(tile_amp.x * dem.y, tile_amp.y * (1.0 - dem.y), mix(tile_amp.z, tile_amp.w, dem.y));
}

float flat_blend(vec3 d, float h, out float w) {
	w = 0.0;
	for (int i = 0; i < 6; i++) {
		if (flat_h[i].z > 0.5) {
			float dist = length(d * body_radius - flat_pos[i].xyz);
			float k = 1.0 - smoothstep(flat_pos[i].w, flat_h[i].y, dist);
			h = mix(h, flat_h[i].x, k);
			w = max(w, k);
		}
	}
	return h;
}

// lod = log2(vertex spacing in metres), so coarse meshes read pre-filtered tiles.
float terrain_height(vec3 d, float lod, out vec2 dem) {
	dem = dem_sample(d);
	vec3 g = tile_gain(dem);
	vec3 w = tile_weights(d);
	vec3 l = max(vec3(lod) - log2(tile_texel), 0.0);
	float h = dem.x;
	for (int i = 0; i < 3; i++) {
		if (w[i] > 0.001) {
			vec2 uv = cube_warp(cube_st(d, i));
			float t = textureLod(tile0_h, uv * tile_k.x, l.x).r * g.x + textureLod(tile1_h, uv * tile_k.y, l.y).r * g.y;
			if (l.z < 7.0) {
				t += textureLod(tileb_h, uv * tile_k.z, l.z).r * g.z;
			}
			h += w[i] * t;
		}
	}
	float fw;
	return flat_blend(d, h, fw);
}
