// The scanner's pulse, painted onto whatever it washes over.
global uniform vec4 sh_scan;            // centre in render space, radius (negative = off)

vec3 scan_ring(vec3 wp) {
	if (sh_scan.w < 0.0) {
		return vec3(0.0);
	}
	float d = distance(wp, sh_scan.xyz);
	float behind = sh_scan.w - d;
	float edge = exp(-abs(behind) / (0.35 + sh_scan.w * 0.012));
	float trail = behind > 0.0 ? exp(-behind / (3.0 + sh_scan.w * 0.10)) : 0.0;
	vec2 g = abs(fract((wp.xz - sh_scan.xz) / 2.0) - 0.5);
	float grid = smoothstep(0.46, 0.5, max(g.x, g.y)) * smoothstep(90.0, 20.0, d);
	float fade = 1.0 - smoothstep(0.55, 1.0, sh_scan.w / 400.0);
	return vec3(0.12, 0.75, 1.0) * (edge * 1.3 + trail * (0.10 + 0.5 * grid)) * fade;
}
