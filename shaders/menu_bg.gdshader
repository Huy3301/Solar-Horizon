shader_type canvas_item;
render_mode unshaded;
// Frosted glass over the picture behind the menus: see src/ui/backdrop.gd.
uniform sampler2D picture : filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	vec2 edge = 0.5 / vec2(textureSize(picture, 0));
	vec3 c = textureLod(picture, clamp(UV, edge, 1.0 - edge), 0.0).rgb;
	float l = dot(c, vec3(0.30, 0.59, 0.11));
	c = max(mix(vec3(l), c, 1.15), 0.0);
	c = c / (1.0 + 1.1 * l) * 0.60;                                       // bright snow must not outshine white writing
	c = mix(vec3(0.034, 0.046, 0.074), c, 0.82);
	c *= 1.0 - 0.28 * smoothstep(0.35, 1.0, length((UV - 0.5) * vec2(1.25, 1.0)) * 1.35);
	// one level of noise against banding
	c += (fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
	COLOR = vec4(c, 1.0);
}
