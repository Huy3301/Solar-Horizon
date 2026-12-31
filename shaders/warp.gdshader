shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform float travel = 0.0;
uniform float level = 0.0;
uniform float warm = 0.0;
uniform float pulse_pos = 0.0;
uniform float pulse_amp = 0.0;
varying vec3 veil;

// Pairs of broad folds wrap around the whole tube. Match the two ends of the
// circumference, and the start and end of each 16-unit trip through the noise.
void vertex() {
	float a = UV.x * TAU;
	float p = travel * (TAU / 16.0);
	float bend = UV.y * 3.5;
	float fold = sin(4.0 * a + bend + p) + 0.52 * sin(11.0 * a - bend - p * 2.0);
	float ridge = smoothstep(0.12, 1.48, fold);
	veil = mix(vec3(0.026, 0.045, 0.18), vec3(0.014, 0.22, 0.31), 0.5 + 0.5 * sin(a * 3.0 - p));
	veil *= 0.20 + ridge * ridge;
}

vec3 seeds(float lane) {
	vec3 v = fract(vec3(lane) * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.xxy + v.yzz) * v.zyx);
}

void fragment() {
	float z = UV.y;
	float surge = smoothstep(0.28, 0.93, level);
	float radial = smoothstep(0.07, 0.16, z) * (1.0 - smoothstep(0.53, 0.95, z));
	// Broad pressure bands travel through the outer view, giving the finer trails a speed reference.
	float a = UV.x * TAU;
	float bands = pow(0.5 + 0.5 * cos(z * 44.0 + travel * TAU + 1.8 * sin(a * 5.0)), 4.0);
	float rim = smoothstep(0.21, 0.38, z) * (1.0 - smoothstep(0.43, 0.65, z));
	vec3 col = veil * surge * ((1.0 - smoothstep(0.21, 0.69, z)) * 1.45 + bands * rim * 0.85);
	// Long luminous trails over a second, finer layer of passing dust.
	for (int i = 0; i < 2; i++) {
		float x = UV.x * (i == 0 ? 116.0 : 204.0);
		vec3 r = seeds(floor(x) + (i == 0 ? 17.0 : 211.0));
		float rate = floor(8.0 + r.x * 14.0) / 16.0;
		float t = fract(z * (1.5 + 1.6 * r.y) + travel * rate + r.z);
		float span = (0.046 + surge * 0.57) * (i == 0 ? 1.0 : 0.29);
		float tail = smoothstep(0.0, 0.018, t) * (1.0 - smoothstep(0.018, span + 0.02, t));
		float xoff = abs(fract(x) - mix(0.24, 0.76, r.x));
		float pixel = max(fwidth(x), 0.001);
		float width = mix(0.022, 0.096, r.z) * (0.45 + tail * 0.55);
		float line = (1.0 - smoothstep(0.0, width + pixel, xoff)) * width / (width + pixel);
		float halo = 1.0 - smoothstep(0.0, 0.24, xoff);
		float strength = smoothstep(0.58 - 0.45 * level, 1.0, r.y);
		vec3 tint = mix(vec3(0.13, 0.68, 1.0), vec3(0.76, 0.40, 1.0), r.x);
		tint = mix(tint, vec3(1.0, 0.63, 0.31), smoothstep(0.85, 0.95, r.z));
		col += strength * tail * (line * (tint + 0.56) * (1.5 + 0.6 * surge) + halo * tint * 0.48 * surge);
	}
	float across = (z - pulse_pos) / 0.065;
	float wave = exp(-across * across) * pulse_amp;
	vec3 pulse_light = (veil * 1.8 + vec3(0.05, 0.14, 0.28)) * wave;
	ALBEDO = (col * level + pulse_light) * mix(vec3(1.0), vec3(1.6, 0.66, 0.28), warm) * radial;
}
