shader_type canvas_item;
render_mode unshaded;
uniform float amount = 0.0;
uniform vec3 tint = vec3(0.7, 0.05, 0.03);
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = dot(p * vec2(0.95, 1.0), p * vec2(0.95, 1.0)) * 0.5;
	COLOR = vec4(tint, smoothstep(0.18, 1.05, r + amount * 0.25) * amount);
}
