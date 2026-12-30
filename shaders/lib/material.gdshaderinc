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

// Tilt the lattice away from the scan's axes.
const mat2 WANG_GRID = mat2(vec2(0.58, 0.29), vec2(-0.29, 0.58));

// Corner Wang tiles. Each lattice point has one of 16 colours, each a
// different shift into the scan. The two colours on an edge belong to both
// tiles, so the surface and its slope meet even at negative coordinates.
// Return the local Jacobian as well, for the mip footprint and bump direction.
vec2 wang_uv(vec2 uv, out mat2 warp) {
	vec2 grid = WANG_GRID * uv;
	uvec2 cell = uvec2(ivec2(floor(grid)));
	// Four corners together, in row order. Unsigned wrap keeps a shared
	// corner's seed identical on either side of zero.
	const uint east = 1597334677u;
	const uint south = 3812015801u;
	uvec4 code = uvec4(cell.x * east + cell.y * south) + uvec4(0u, east, south, east + south);
	code = (code ^ (code >> uvec4(16u))) * 2246822519u;
	code ^= code >> uvec4(13u);
	// Even at the largest shift the derivative of the offset has norm
	// below one (2 * 0.39 * 1.5 * length(WANG_GRID[0])). No folds.
	vec4 x = (vec4(code & uvec4(3u)) - 1.5) * 0.13;
	vec4 y = (vec4((code >> uvec4(2u)) & uvec4(3u)) - 1.5) * 0.13;
	vec4 top = vec4(x.x, y.x, x.y, y.y);
	vec4 bottom = vec4(x.z, y.z, x.w, y.w);
	vec2 f = fract(grid);
	vec2 t = f * f * (3.0 - 2.0 * f);
	vec2 dt = 6.0 * f * (1.0 - f);
	vec4 rows = mix(top, bottom, t.y);
	vec4 diff = bottom - top;
	warp = mat2(1.0) + mat2((rows.zw - rows.xy) * dt.x, mix(diff.xy, diff.zw, t.x) * dt.y) * WANG_GRID;
	return uv + mix(rows.xy, rows.zw, t.x);
}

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
	mat2 warp;
	vec2 uv = wang_uv(q * s, warp);
	dx = warp * (dx * s);
	dy = warp * (dy * s);
	n = textureGrad(tn, uv, dx, dy);
	vec2 xy = n.rg * 2.0 - 1.0;
	xy = vec2(-xy.x, xy.y) / sqrt(max(1.0 - dot(xy, xy), 0.12));       // uphill, in the picture
	xy = xy * warp;
	n.rg = m.lie * (turned ? vec2(-xy.y, xy.x) : xy);
	return textureGrad(tc, uv, dx, dy);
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
