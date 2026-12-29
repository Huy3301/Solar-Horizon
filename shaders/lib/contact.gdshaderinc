// Where a boot or a wheel stands, less of the sky gets to the ground. The shadow map shows nothing of that where the sun
// is faint or veiled, and things would seem to float.
global uniform vec4 sh_feet;       // under the astronaut, in render space; w: how much, 0 for nobody there
global uniform mat4 sh_hull;       // from render space to the ship's own, with the wheels at y = 0; last number: how much

float hull_shade(vec2 q, float r) {
	return exp(-dot(q, q) / (r * r));
}

// What is left of the light of the sky at a place on the ground.
float contact(vec3 wp) {
	vec3 d = wp - sh_feet.xyz;
	float a = sh_feet.w * exp(-dot(d, d) * 5.2);
	vec3 p = (sh_hull * vec4(wp, 1.0)).xyz;
	float high = max(-p.y, 0.0);                                   // of the wheels over this place
	float near = sh_hull[3].w / (1.0 + high * high * 0.05);
	if (near > 0.01 && dot(p.xz, p.xz) < 220.0) {
		float wide = 1.9 + high * 0.45;
		float b = 0.62 * hull_shade(max(abs(p.xz - vec2(0.0, 0.4)) - vec2(1.6, 5.2), 0.0), wide);
		b = max(b, 0.45 * hull_shade(max(abs(p.xz - vec2(0.0, 3.4)) - vec2(5.2, 1.4), 0.0), wide));
		vec2 leg = vec2(abs(p.x), p.z);
		b += 0.35 * exp(-high * 2.0) * (hull_shade(leg - vec2(0.0, -4.2), 0.6) + hull_shade(leg - vec2(2.97, 3.6), 0.6));
		a = 1.0 - (1.0 - a) * (1.0 - clamp(b, 0.0, 0.85) * near);
	}
	return 1.0 - a;
}
