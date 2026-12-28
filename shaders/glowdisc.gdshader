shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled;
// Hot interior of an engine nozzle.
global uniform float sh_time;
uniform float power = 0.0;
uniform vec3 tint : source_color = vec3(0.35, 0.62, 1.0);
void fragment() {
	float r = clamp(UV.y / 0.66, 0.0, 1.0);
	float k = 0.05 + 0.95 * clamp(power, 0.0, 1.4);
	vec3 c = mix(vec3(1.0, 0.96, 0.9), tint, smoothstep(0.1, 0.9, r));
	ALBEDO = vec3(0.012) + c * k * (1.9 - 1.1 * r) * (1.0 + 0.04 * sin(sh_time * 80.0));
}
