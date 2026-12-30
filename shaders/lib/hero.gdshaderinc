// Ship and astronaut: baked PBR maps, tinted glass, lamps, optional heat glow.
#include "res://shaders/lib/lit.gdshaderinc"
#include "res://shaders/lib/sunlit.gdshaderinc"

global uniform float sh_time;
uniform sampler2D tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 accent : source_color = vec3(1.0, 1.0, 1.0);   // recolours the orange paint
uniform vec3 lamp_color : source_color = vec3(1.0, 0.42, 0.12);
uniform float lamp = 1.0;
uniform vec4 suit_tiers = vec4(3.0);   // jetpack, oxygen, mining beam, scanner
uniform float heat = 0.0;              // re-entry glow on windward faces
uniform vec3 heat_dir = vec3(0.0, 0.0, -1.0);
uniform float fill = 0.0;              // light from the camera, so the dark side still reads
uniform float flash = 0.0;             // hit / shield flash
uniform float lit = 1.0;               // what hills and clouds leave of the sun here
uniform float edge = 1.0;              // light from behind on the edge: what is nearest stands out from what lies behind it
#ifdef COMES_AND_GOES
uniform float there = 1.0;             // how much of it is there already, or still
#endif

varying vec3 v_wn;
varying float v_clear;                 // what a cloud leaves of the picture

void vertex() {
	// Fittings are separate islands on the animated limbs (astronaut.py).
	// Collapse locked islands to zero area, including for shadows and fades.
	// The ship and permanent fabric have no fitting number.
	int part = int(round(COLOR.b * 16.0));
	if (part == 12 && suit_tiers.y < 1.0) {
		// Shorter cylinders, still seated on the two fixed jet throats.
		VERTEX.y = (VERTEX.y + 0.05) * 0.69 - 0.05;
	} else if (part > 0 && part < 12) {
		int slot = (part - 1) / 3;
		if (suit_tiers[slot] < float(part - 3 * slot)) {
			VERTEX = vec3(0.0);
		}
	}
	v_wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	v_lit = lit;
	v_clear = exp(-distance((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, CAMERA_POSITION_WORLD) * sh_mist.w);
}

void fragment() {
	vec3 al = texture(tex_albedo, UV).rgb;
	vec3 orm = texture(tex_orm, UV).rgb;
	// orange paint is the only strongly saturated colour in the bake
	float paint = smoothstep(0.12, 0.35, al.r - al.b) * (1.0 - COLOR.r);
	al = mix(al, al.r * accent, paint * step(0.001, 3.0 - accent.r - accent.g - accent.b));
	NORMAL_MAP = texture(tex_normal, UV).rgb;
	NORMAL_MAP_DEPTH = 1.0;
	vec3 nw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 vw = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float rough = calm_rough(NORMAL, max(orm.g, 0.05));
	float spec = mix(0.5, 1.0, COLOR.r);
	ALBEDO = al * v_clear;
	ROUGHNESS = rough;
	METALLIC = orm.b;
	SPECULAR = spec;
	v_spec = spec;
	vec3 e = env_light(al, orm.b, rough, spec, orm.r, nw, vw);
	float ndv = clamp(dot(nw, vw), 0.0, 1.0);
	e += (sh_amb_sky * 0.30 + sh_shine * 0.35 + sh_sun_e * lit * 0.028) * edge * pow(1.0 - ndv, 3.5) * (dot(nw, sh_up) * 0.4 + 0.6) * orm.r;
	// Only coated glass catches a crisp reflected horizon, even at low texture LOD.
	if (COLOR.r > 0.5) {
		vec3 bounce = min((sh_amb_sky + sh_shine) / A_PI, vec3(0.8));
		float sky = smoothstep(-0.55, 0.8, dot(nw, sh_up));
		float h = dot(reflect(-vw, nw), sh_up);
		float band = 1.0 - smoothstep(0.0, 0.12 + rough * 0.3, abs(h));
		vec3 coating = mix(vec3(0.36, 0.72, 1.0), al, orm.b);
		e += coating * (band * sh_ground_k + sky * 0.12) * (bounce + 0.035 * sh_sun_e * lit) * orm.r;
	}
	e += lamp_color * COLOR.g * lamp * 2.4;
	if (heat > 0.001) {
		float w = pow(clamp(dot(v_wn, heat_dir), 0.0, 1.0), 1.6);
		e += mix(vec3(1.6, 0.35, 0.05), vec3(2.0, 1.3, 0.8), w * heat) * w * heat * heat * 1.8;
	}
	e += vec3(0.35, 0.8, 1.2) * flash * pow(1.0 - ndv, 2.0) * 2.0;
	e += al * sh_sun_e * fill * (0.35 + 0.65 * ndv);
	EMISSION = mix(sh_mist.rgb, e, v_clear);
#ifdef COMES_AND_GOES
	// Each pixel has its own moment. This comes last, because the lookups above need the neighbours.
	if (fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) >= there) {
		discard;
	}
#endif
}
