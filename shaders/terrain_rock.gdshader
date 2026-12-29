shader_type spatial;
render_mode skip_vertex_transform, ambient_light_disabled, cull_back;
// Every world with solid ground except Earth.
#define HAS_SPECULAR
#include "res://shaders/lib/terrain.gdshaderinc"
#include "res://shaders/lib/grade.gdshaderinc"

uniform samplerCube tex_glow : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform vec3 glow_color = vec3(0.0);
uniform float gloss = 0.0;             // sheen of bare ice
// What wind, frost and heat have sorted apart: one colour lies open, the other gathers on slopes and in hollows. The
// maps of the space probes are too coarse for that, so it is added from close by and fades out on the way up.
uniform vec3 mineral_hi = vec3(1.0);
uniform vec3 mineral_lo = vec3(1.0);
uniform vec4 mineral_k = vec4(0.0, 0.5, 0.15, 0.8);      // how strong, where one gives way to the other, how softly, share of the slope

void fragment() {
	vec3 d = normalize(v_dir);
	vec3 macro = grade_albedo(texture(tex_albedo, d).rgb);
	vec3 al, nw;
	float ro, ao;
	vec4 pat;
	vec2 grain;
	Around near = look_around(d);
	vec3 top = normalize(d * anchor);
	shade_ground(d, macro, 1.0, near, al, nw, ro, ao, pat, grain);
	float band = pat.z * 0.6 + pat.w * 0.4 + (1.0 - clamp(dot(nw, top), 0.0, 1.0)) * mineral_k.w + (1.0 - ao) * 0.25;
	band = smoothstep(mineral_k.y - mineral_k.z, mineral_k.y + mineral_k.z, band);
	al *= mix(vec3(1.0), mix(mineral_hi, mineral_lo, band), mineral_k.x * (1.0 - smoothstep(1500.0, 9000.0, v_misc.z)));
	ro *= rough_scale;
	v_gloss = paint_site(near, grain, gloss, al, nw, ro);
	v_face = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	NORMAL = (VIEW_MATRIX * vec4(sh_sun_dir, 0.0)).xyz;
	ALBEDO = al * v_trans;
	ROUGHNESS = calm_ground(nw, clamp(ro, 0.08, 1.0));
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ao *= contact(wp);
	float up = dot(nw, top) * 0.5 + 0.5;
	EMISSION = al * (v_sky * mix(0.35, 1.0, up) + planet_shine(nw)) * (ao / A_PI) * v_trans + v_inscatter;
	EMISSION += scan_ring(wp);
	SPECULAR = 0.0;
}
