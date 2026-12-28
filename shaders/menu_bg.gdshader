shader_type canvas_item;
render_mode unshaded;
// Deep blue with a faint horizon, so menus feel like part of the ship.
void fragment() {
	vec2 p = UV;
	vec3 c = mix(vec3(0.030, 0.050, 0.086), vec3(0.010, 0.016, 0.030), smoothstep(0.0, 0.8, p.y));
	float arc = length((p - vec2(0.5, 3.05)) * vec2(1.35, 1.0));
	float d = arc - 2.12;
	c += vec3(0.10, 0.22, 0.42) * exp(-abs(d) * 26.0) * 0.55 * smoothstep(0.75, 0.0, abs(p.x - 0.5));
	c *= 1.0 - 0.6 * smoothstep(0.0, -0.4, d);
	// one level of noise against banding
	c += (fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
	COLOR = vec4(c, 0.975);
}
