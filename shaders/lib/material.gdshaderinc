// Photo-scanned materials on ground and rock.

uniform float ground_sat = 1.0;                     // colourfulness of the scanned materials

// Where a material is looked up: coordinates in metres, their derivatives, and which way they lie on the plane.
struct Chart {
	vec2 p;
	vec2 dx;
	vec2 dy;
	mat2 lie;
};

struct Ground {
	vec3 albedo;     // multiplier around 1
	vec2 slope;      // tangent-plane slope along uv
	float rough;
	float ao;
	float height;
};

const float OCTAVE = 6.7;

// One look at a photo-scanned material. Comes back with the slope on the plane in n.xy.
vec4 look_at_ground(sampler2D tc, sampler2D tn, Chart m, float s, bool turned, out vec4 n) {
	vec2 q = m.p;
	vec2 dx = m.dx;
	vec2 dy = m.dy;
	if (turned) {
		q = vec2(q.y, -q.x);
		dx = vec2(dx.y, -dx.x);
		dy = vec2(dy.y, -dy.x);
	}
	n = textureGrad(tn, q * s, dx * s, dy * s);
	vec2 xy = n.rg * 2.0 - 1.0;
	xy = vec2(-xy.x, xy.y) / sqrt(max(1.0 - dot(xy, xy), 0.12));       // uphill, in the picture
	n.rg = m.lie * (turned ? vec2(-xy.y, xy.x) : xy);
	return textureGrad(tc, q * s, dx * s, dy * s);
}

// The same photo-scanned material at two neighbouring scales, chosen by distance, so there is
// crisp detail at arm's length and still texture on a hillside ten kilometres away.
// Every other scale lies a quarter turn round, whichever of the two is the finer one at the moment.
Ground fetch_ground(sampler2D tc, sampler2D tn, Chart close, Chart wide, float size, float lev) {
	float i0 = floor(lev);
	float f = smoothstep(0.35, 1.0, lev - i0);
	float s = pow(OCTAVE, -i0) / size;
	bool odd = mod(i0, 2.0) > 0.5;
	if (i0 > 0.5) {
		close = wide;
	}
	vec4 n;
	vec4 c = look_at_ground(tc, tn, close, s, odd, n);
	if (f > 0.01) {
		vec4 n1;
		vec4 c1 = look_at_ground(tc, tn, wide, s / OCTAVE, !odd, n1);
		c = mix(c, c1, f);
		n = mix(n, n1, f);
	}
	Ground g;
	vec3 al = c.rgb / 0.22;
	g.albedo = max(mix(vec3(dot(al, vec3(0.33333))), al, ground_sat), 0.02);
	g.slope = n.rg;
	g.rough = n.b;
	g.ao = n.a;
	g.height = c.a;
	return g;
}
