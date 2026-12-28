// The shade of hills and mountains. Needs height.gdshaderinc.

// What they leave of the sunlight at a point of the ground: 1 in the sun, 0 in the shade. Walks from there towards the
// sun in widening steps and looks whether the land rises above the ray.
// d: direction of the point, h: height of the surface there, s: distance to the next point that is asked for,
// sun: direction of the sun in the axes of the world. World.hill_light() does the same for whatever moves.
float relief_light(vec3 d, float h, float s, vec3 sun, int steps) {
	float mus = dot(d, sun);
	if (steps <= 0 || mus < -0.12 || mus > 0.90) {
		return 1.0;
	}
	float lit = 1.0;
	float t = max(s * 2.5, 12.0);
	float grow = pow(9000.0 / t, 1.0 / float(steps));
	vec3 p0 = d * (body_radius + h);
	for (int i = 0; i < steps; i++) {
		vec3 p = p0 + sun * t;
		float pr = length(p);
		vec2 dem;
		float ph = terrain_height(p / pr, log2(max(s, t * 0.06)), dem);
		lit = min(lit, 0.5 + (pr - body_radius - ph) / (t * 0.045));
		t *= grow;
	}
	return mix(clamp(lit, 0.0, 1.0), 1.0, smoothstep(0.80, 0.90, mus));      // only walls still give shade up there
}
