shader_type spatial;
render_mode skip_vertex_transform, ambient_light_disabled, cull_back;
// Every world with solid ground except Earth.
#define HAS_SPECULAR
#include "res://shaders/lib/terrain.gdshaderinc"
#include "res://shaders/lib/grade.gdshaderinc"

uniform samplerCube tex_glow : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform vec3 glow_color = vec3(0.0);
uniform float gloss = 0.0;             // sheen of bare ice

void fragment() {
	vec3 d = normalize(v_dir);
	vec3 macro = grade_albedo(texture(tex_albedo, d).rgb);
	vec3 al, nw;
	float ro, ao;
	vec4 pat;
	shade_ground(d, macro, 1.0, look_around(d), al, nw, ro, ao, pat);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	ALBEDO = al * v_trans;
	ROUGHNESS = clamp(ro * rough_scale, 0.08, 1.0);
	float up = dot(nw, normalize(d * anchor)) * 0.5 + 0.5;
	EMISSION = al * (v_sky * mix(0.35, 1.0, up) + planet_shine(nw)) * (ao / A_PI) * v_trans + v_inscatter;
	EMISSION += scan_ring((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	SPECULAR = 0.0;
	v_gloss = gloss;
}
