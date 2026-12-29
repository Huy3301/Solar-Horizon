// Light on solid things by the engine's own formulas (Lambert and GGX), with one difference: a hill or a cloud can stand
// between them and the sun. Lamps shine as ever.
// vertex() has to set v_lit, and fragment() v_spec to the same as SPECULAR, which light() cannot see.
// MATT: without highlights.
varying float v_lit;                   // 0 in the shade .. 1 in the sun
#ifndef MATT
varying float v_spec;
#endif

void light() {
	float a = LIGHT_IS_DIRECTIONAL ? ATTENUATION * v_lit : ATTENUATION;
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * (ndl * a / A_PI);
#ifndef MATT
	float ndv = max(dot(NORMAL, VIEW), 1e-4);
	vec3 hv = normalize(VIEW + LIGHT);
	float ndh = clamp(dot(NORMAL, hv), 0.0, 1.0);
	float al = ROUGHNESS * ROUGHNESS;
	float k = al / (1.0 - ndh * ndh + ndh * ndh * al * al);
	float vis = 0.5 / mix(2.0 * ndl * ndv, ndl + ndv, al);
	vec3 f0 = mix(vec3(0.16 * v_spec * v_spec), ALBEDO, METALLIC);
	float f90 = clamp(dot(f0, vec3(16.5)), METALLIC, 1.0);
	vec3 fr = f0 + (f90 - f0) * pow(1.0 - clamp(dot(LIGHT, hv), 0.0, 1.0), 5.0);
	SPECULAR_LIGHT += LIGHT_COLOR * fr * (ndl * k * k / A_PI * vis * a * SPECULAR_AMOUNT);
#endif
}
