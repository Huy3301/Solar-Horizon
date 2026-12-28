shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled;
// The hot plate at the bottom of an engine: rings of burners at idle, one white glare at full power.
global uniform float sh_time;
global uniform vec4 sh_mist;
uniform float power = 0.0;
uniform vec3 tint : source_color = vec3(0.35, 0.62, 1.0);
void fragment() {
	// UV.x is the angle; the importer flips V, so the middle of the plate is at 1
	float r = clamp((1.0 - UV.y) / 0.66, 0.0, 1.0);
	float p = clamp(power, 0.0, 1.4);
	float rings = 0.5 + 0.5 * cos(r * 28.3 + 3.1416);
	float gaps = 0.5 + 0.5 * cos(UV.x * 20.0);
	float burners = rings * rings * mix(1.0, gaps, 0.75 * smoothstep(0.1, 0.4, r));
	float plate = mix(0.25 + 1.5 * burners, 1.0, smoothstep(0.35, 1.1, p));
	vec3 c = mix(vec3(1.0, 0.95, 0.88), tint, smoothstep(0.05, 0.80, r));
	float glare = 0.30 + 2.1 * exp(-r * r * 3.2);
	ALBEDO = vec3(0.012) + c * (0.05 + 0.95 * p) * plate * glare * (1.0 + 0.04 * sin(sh_time * 80.0));
	ALBEDO = mix(sh_mist.rgb, ALBEDO, exp(-length(VERTEX) * sh_mist.w));
}
