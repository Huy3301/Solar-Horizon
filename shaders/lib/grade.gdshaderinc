// Space mosaics are often single-filter or dimmed by processing. This maps their brightness onto
// the two real end-member colours of a surface (clean ice and rusty salts, dust and basalt...).
uniform vec3 grade_lo = vec3(0.0);
uniform vec3 grade_hi = vec3(1.0);
uniform vec3 grade_k = vec3(0.0, 0.0, 1.0);   // strength, luminance of lo, luminance of hi

vec3 grade_albedo(vec3 c) {
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	float t = clamp((l - grade_k.y) / max(grade_k.z - grade_k.y, 0.001), 0.0, 1.15);
	return mix(c, mix(grade_lo, grade_hi, t), grade_k.x);
}
