shader_type canvas_item;
render_mode unshaded, blend_disabled;
// One soft look at the whole screen, taken when a menu opens: 72 places on a spiral around every pixel.
uniform sampler2D screen : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float aspect = 2.2;
uniform float reach = 0.13;                // of the height

void fragment() {
	vec3 sum = vec3(0.0);
	float all = 0.0;
	float turn = fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) * 6.2831853;
	for (int i = 0; i < 72; i++) {
		float r = sqrt((float(i) + 0.5) / 72.0);
		float a = float(i) * 2.3999632 + turn;
		float w = exp(-r * r * 2.2);
		vec3 c = textureLod(screen, clamp(UV + vec2(cos(a) / aspect, sin(a)) * r * reach, 0.002, 0.998), 0.0).rgb;
		sum += c * c * w;                  // light adds up in squares, or bright spots would vanish
		all += w;
	}
	COLOR = vec4(sqrt(sum / all), 1.0);
}
