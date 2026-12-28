// The shade of hills and mountains. Needs height.gdshaderinc.

uniform float relief_top = 9000.0;     // no land of this world is higher, in metres

const float PENUMBRA = 0.025;          // the edge of the shade blurs: so many metres for each metre from what throws it

// How high the shade reaches over a point of the ground, in metres above the datum. x: from this height on there is all of
// the sun, y: up to this height there is nothing of it. That is more than bright or dark: it changes evenly from place to
// place, so it can be kept in coarse pixels and still give a clear edge, and it is good for whatever stands on the ground.
// Goes from the point towards the sun and looks how far below the ray the land stays. The farther, the longer the next
// step, for it takes some way to rise up to the ray again.
// d: direction of the point, h: height of the surface there, s: distance to the next point that is asked for,
// sun: direction of the sun in the axes of the world, from, to: the part of the ray to look at, in metres.
// World.Spot does the same for whatever moves.
vec2 relief_shade(vec3 d, float h, float s, vec3 sun, float from, float to, int steps) {
	vec2 top = vec2(h - 5000.0, h - 5001.0);
	float mus = dot(d, sun);
	if (steps <= 0 || from >= to || mus < -0.12) {
		return top;
	}
	to = min(to, max((relief_top - h) / max(mus, 0.1), from * 1.5));       // behind that nothing is high enough
	float grow = max(pow(to / from, 1.0 / float(steps)) - 1.0, 0.15);
	float t = from;
	vec3 p0 = d * (body_radius + h);
	for (int i = 0; i <= steps; i++) {
		vec3 p = p0 + sun * t;
		float pr = length(p);
		vec2 dem;
		float below = pr - body_radius - terrain_height(p / pr, log2(max(s, t * 0.06)), dem);
		top = max(top, h - below + vec2(0.5, -0.5) * PENUMBRA * t);
		if (t >= to) {
			break;
		}
		t = min(t + max(t * grow, below * 0.6), to);
	}
	return top;
}
