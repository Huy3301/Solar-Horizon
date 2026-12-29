shader_type canvas_item;
render_mode unshaded;
// Frosted glass over the picture behind the menus: see src/ui/backdrop.gd.
uniform sampler2D picture : filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	// smooth between the few pixels it has: a cubic spline out of four looks
	vec2 n = vec2(textureSize(picture, 0));
	vec2 p = clamp(UV * n, vec2(1.0), n - 1.0) - 0.5;
	vec2 f = fract(p);
	p = floor(p) + 0.5;
	vec2 g = 1.0 - f;
	vec2 w0 = g * g * g / 6.0, w3 = f * f * f / 6.0;
	vec2 w1 = 2.0 / 3.0 - f * f * (1.0 - f * 0.5), w2 = 1.0 - w0 - w1 - w3;
	vec2 a = (p - 1.0 + w1 / (w0 + w1)) / n, b = (p + 1.0 + w3 / (w2 + w3)) / n;
	vec2 s = w0 + w1;
	vec3 c = mix(mix(textureLod(picture, b, 0.0).rgb, textureLod(picture, vec2(a.x, b.y), 0.0).rgb, s.x),
		mix(textureLod(picture, vec2(b.x, a.y), 0.0).rgb, textureLod(picture, a, 0.0).rgb, s.x), s.y);
	float l = dot(c, vec3(0.30, 0.59, 0.11));
	c = max(mix(vec3(l), c, 1.15), 0.0);
	c = c / (1.0 + 1.1 * l) * 0.60;                                       // bright snow must not outshine white writing
	c = mix(vec3(0.034, 0.046, 0.074), c, 0.82);
	c *= 1.0 - 0.28 * smoothstep(0.35, 1.0, length((UV - 0.5) * vec2(1.25, 1.0)) * 1.35);
	// one level of noise against banding
	c += (fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
	COLOR.rgb = c;                                                        // its alpha holds the fading of the whole menu
}
