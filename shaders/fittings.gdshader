shader_type spatial;
render_mode ambient_light_disabled, cull_back;
#include "res://shaders/lib/lit.gdshaderinc"
#include "res://shaders/lib/sunlit.gdshaderinc"

uniform vec3 installed = vec3(0.0); // Drive, engines, shield
uniform vec3 accent : source_color = vec3(1.0);
uniform float lit = 1.0;
uniform float power = 0.0;
uniform float flash = 0.0;
varying float clear_air;

void vertex() {
	// Each triangle belongs to one Workshop tier. See tools/models/fittings.py.
	float part = round(UV.x);
	float unlocked = part <= 4.0 ? installed.x : (part <= 7.0 ? 4.0 + installed.y : 7.0 + installed.z);
	if (part > unlocked) {
		VERTEX = vec3(0.0);
	}
	v_lit = lit;
	clear_air = exp(-distance((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, CAMERA_POSITION_WORLD) * sh_mist.w);
}

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 al = COLOR.rgb;
	if (UV.y > 0.5 && accent.r + accent.g + accent.b < 2.999) {
		al = accent * al.r;
	}
	float rough = calm_rough(NORMAL, clamp(UV2.x, 0.15, 1.0));
	float metal = UV2.y > 1.0 ? 0.0 : UV2.y;
	vec3 e = env_light(al, metal, rough, 0.5, COLOR.a, n, v);
	e += al * max(0.0, UV2.y - 1.0) * (0.55 + 0.8 * power);
	e += vec3(0.35, 0.8, 1.2) * flash * 2.0 * pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 2.0);
	ALBEDO = al * clear_air;
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = 0.5;
	v_spec = SPECULAR;
	EMISSION = mix(sh_mist.rgb, e, clear_air);
}
