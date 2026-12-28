shader_type canvas_item;
render_mode unshaded;
// Falling through the gate into somebody else's sky.
uniform samplerCube sky : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float t = 0.0;
uniform float aspect = 2.2;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * vec2(aspect, 1.0);
	float r = length(p);
	float a = atan(p.y, p.x);
	// the new sky
	float s = t * 0.02;
	vec3 d = normalize(vec3(p.x, -p.y, 1.5));
	d = vec3(cos(s) * d.x + sin(s) * d.z, d.y, -sin(s) * d.x + cos(s) * d.z);
	vec3 c = pow(texture(sky, d.yzx).rgb, vec3(1.35)) * vec3(0.9, 1.05, 1.5) * 1.5;
	for (int i = 0; i < 2; i++) {
		vec2 q = p * (9.0 + 8.0 * float(i)) + vec2(s * 6.0 * float(i + 1), 0.0);
		vec2 id = floor(q);
		float h = hash(id + float(i) * 17.0);
		vec2 o = fract(q) - 0.5 - (vec2(hash(id + 3.1), hash(id + 7.7)) - 0.5) * 0.7;
		c += mix(vec3(1.0, 0.8, 0.6), vec3(0.6, 0.8, 1.0), hash(id + 9.0)) * step(0.72, h) * exp(-dot(o, o) * 900.0) * (0.5 + 0.5 * sin(t * 2.0 + h * 40.0)) * 1.4;
	}
	// two suns and the curve of a blue world
	vec2 s1 = p - vec2(-0.62, -0.38);
	vec2 s2 = p - vec2(-0.36, -0.52);
	c += vec3(1.0, 0.86, 0.62) * (0.010 / (dot(s1, s1) + 0.0012)) + vec3(0.62, 0.78, 1.0) * (0.0035 / (dot(s2, s2) + 0.0006));
	vec2 w = p - vec2(0.35, 2.55);
	float wr = length(w) - 2.05;
	float lit = clamp(dot(normalize(w), normalize(vec2(-0.75, -0.6))) * 1.3 + 0.1, 0.0, 1.0);
	float aa = fwidth(wr);
	vec3 ground = mix(vec3(0.02, 0.10, 0.20), vec3(0.10, 0.34, 0.30), smoothstep(0.4, 0.6, texture(sky, normalize(vec3(w, 1.0 + s * 3.0))).g * 2.2 + 0.3)) * lit;
	ground += vec3(0.25, 0.6, 1.0) * exp(wr * 9.0) * lit * 0.8;
	c = mix(c, ground, 1.0 - smoothstep(-aa, aa, wr));
	c += vec3(0.25, 0.60, 1.0) * exp(-max(wr, 0.0) * 13.0) * step(0.0, wr) * lit * 0.9;
	// the tunnel on the way in
	float k = 1.0 - smoothstep(0.6, 3.6, t);
	float z = 0.35 / max(r, 0.02) + t * 2.2;
	float ray = pow(0.5 + 0.5 * sin(a * 24.0 + sin(z * 1.7) * 2.0), 6.0) * (0.5 + 0.5 * sin(z * 9.0));
	c = mix(c, vec3(0.35, 0.7, 1.0) * ray * 1.4 + vec3(1.0) * smoothstep(0.55, 0.0, r), k);
	COLOR = vec4(pow(clamp(c / (1.0 + c * 0.25), 0.0, 1.0), vec3(0.88)), 1.0);
}
