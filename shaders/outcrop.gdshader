shader_type spatial;
render_mode ambient_light_disabled, cull_back;
// Rock and ice that stand out of the ground (tools/models/outcrops.py), painted with what the ground there is made of: the
// walls like its cliffs, and what lies level or stands in the soil like the land around.
// Vertex colour: R = the second material, A = ambient occlusion.
#include "res://shaders/lib/lit.gdshaderinc"
#include "res://shaders/lib/sunmap.gdshaderinc"
#include "res://shaders/lib/sunlit.gdshaderinc"
#include "res://shaders/lib/scan.gdshaderinc"
#include "res://shaders/lib/land.gdshaderinc"
#include "res://shaders/lib/material.gdshaderinc"
uniform sampler2D ga_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;  // open ground
uniform sampler2D ga_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gc_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;  // cliffs
uniform sampler2D gc_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 g_size = vec3(3.0, 3.0, 4.0);
uniform vec3 tint_a : source_color = vec3(1.0);
uniform vec3 tint_c : source_color = vec3(1.0);
uniform vec4 stone_a = vec4(0.0);      // colour of its own, and how much of it instead of that of the land
uniform vec4 stone_b = vec4(0.0);      // the same for the second material
uniform vec4 stone_k = vec4(1.0, 0.3, 1.0, 0.3);    // roughness, shine, how much soil lies on top, how deep it stands in it
uniform float stone_grain = 1.0;       // how strongly the scanned rock shows in the colour
varying flat vec3 v_x;                 // the way it stands
varying flat vec3 v_y;
varying flat vec3 v_z;
varying vec3 v_at;                     // where on it, in metres
varying vec3 v_out;                    // the normal there
varying vec3 v_land;
varying vec3 v_ins;
varying vec4 v_tr;                     // w: distance

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	v_x = MODEL_MATRIX[0].xyz / s.x;
	v_y = MODEL_MATRIX[1].xyz / s.y;
	v_z = MODEL_MATRIX[2].xyz / s.z;
	v_at = VERTEX * s;
	v_out = NORMAL / s;
	float reach = INSTANCE_CUSTOM.z;
	if (reach > 0.5) {
		VERTEX *= smoothstep(reach, reach * 0.92, distance(o, MAIN_CAM_INV_VIEW_MATRIX[3].xyz));
	}
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 ins, tr;
	atm_aerial(CAMERA_POSITION_WORLD, wp, 4, ins, tr);
	v_ins = ins;
	v_tr = vec4(tr, distance(wp, CAMERA_POSITION_WORLD));
	v_lit = sun_left(wp);
	v_land = land_colour(o);
}

void fragment() {
	vec3 n = normalize(v_out);
	vec3 dx = dFdx(v_at);
	vec3 dy = dFdy(v_at);
	float lev = clamp(log(max(v_tr.w, 1.0) / 15.0) / log(OCTAVE), 0.0, 5.0);
	// ---- the wall, seen from the side it turns to more
	bool sx = abs(n.x) > abs(n.z);
	Chart wall = sx ? Chart(vec2(v_at.z, -v_at.y), vec2(dx.z, -dx.y), vec2(dy.z, -dy.y), mat2(1.0))
			: Chart(vec2(v_at.x, -v_at.y), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y), mat2(1.0));
	Ground c = fetch_ground(gc_c, gc_n, wall, wall, g_size.z, lev);
	vec3 own = mix(mix(v_land * mineral_hi, stone_a.rgb, stone_a.a), mix(v_land * mineral_lo, stone_b.rgb, stone_b.a), COLOR.r);
	vec3 al = own * mix(vec3(1.0), c.albedo * tint_c, stone_grain);
	vec3 bump = sx ? vec3(0.0, -c.slope.y, c.slope.x) : vec3(c.slope.x, -c.slope.y, 0.0);
	float ro = c.rough * stone_k.x;
	float ao = c.ao;
	// ---- soil and dust
	float level = smoothstep(0.62, 0.86, n.y + (0.5 - c.height) * 0.45) * stone_k.z;
	float foot = 1.0 - smoothstep(0.35, 1.0, v_at.y / max(stone_k.w, 0.01) + (c.height - 0.5) * 0.9);
	float soil = max(level, foot);
	if (soil > 0.01) {
		Chart flat_ = Chart(v_at.xz, dx.xz, dy.xz, mat2(1.0));
		Ground t = fetch_ground(ga_c, ga_n, flat_, flat_, g_size.x, lev);
		al = mix(al, v_land * mineral_hi * t.albedo * tint_a, soil);
		bump = mix(bump, vec3(t.slope.x, 0.0, t.slope.y), soil);
		ro = mix(ro, t.rough, soil);
		ao = mix(ao, t.ao, soil);
	}
	n = normalize(n - bump * mix(1.0, 0.5, smoothstep(0.8, 2.0, lev)));
	vec3 nw = normalize(v_x * n.x + v_y * n.y + v_z * n.z);
	vec3 vw = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	ro = clamp(ro, 0.16, 1.0);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	ALBEDO = al * v_tr.rgb;
	ROUGHNESS = ro;
	SPECULAR = stone_k.y * (1.0 - soil * 0.8);
	v_spec = SPECULAR;
	ao *= COLOR.a;
	EMISSION = env_light(al, 0.0, ro, SPECULAR, ao, nw, vw) * v_tr.rgb + v_ins + scan_ring((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) * 0.7;
}
