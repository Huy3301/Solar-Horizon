shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
// Engine plume: a soft-edged cone whose core whitens and whose shock diamonds appear with boost.
global uniform float sh_time;
uniform float power = 0.0;             // 0..1 throttle, up to 2 with boost
uniform vec3 tint : source_color = vec3(0.35, 0.62, 1.0);
uniform vec3 hot : source_color = vec3(1.0, 0.93, 0.85);
uniform sampler2D tex_noise : filter_linear_mipmap, repeat_enable;
varying float v_l;

void vertex() {
	v_l = UV.y;
	float flick = 1.0 + 0.05 * sin(sh_time * 61.0) + 0.04 * sin(sh_time * 97.0 + 1.0);
	VERTEX.z *= (0.12 + 0.88 * min(power, 2.0)) * flick;
	VERTEX.xy *= 0.72 + 0.28 * min(power, 1.0);
}

void fragment() {
	float rim = abs(dot(NORMAL, VIEW));
	float n = texture(tex_noise, vec2(UV.x * 2.0, v_l * 0.9 - sh_time * 3.1)).r;
	float body = pow(rim, 1.6) * pow(1.0 - v_l, 1.7);
	float dia = 0.5 + 0.5 * cos(v_l * 46.0 - 0.6);
	float d = body * (0.75 + 0.5 * n) + body * pow(dia, 6.0) * max(power - 0.9, 0.0) * 1.2 * (1.0 - v_l);
	vec3 c = mix(tint, hot, pow(clamp(d, 0.0, 1.0), 1.5) * (1.0 - v_l));
	ALBEDO = c * d * (0.25 + 1.5 * min(power, 1.6));
}
