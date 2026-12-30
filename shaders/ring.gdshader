shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;
// Planetary rings: lit by the sun from either side, shadowed and occluded by the planet analytically.

uniform mat3 body_basis;
uniform vec3 center_dir;
uniform float ang = 0.1;
uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_e = vec3(1.0);
uniform vec3 oblate = vec3(1.0);
uniform vec4 ring = vec4(0.0);
uniform sampler2D ring_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_p;      // position in body space, body radii
varying vec3 v_eye;    // camera in body space, body radii

void vertex() {
	v_p = VERTEX;
	vec3 p = body_basis * VERTEX * ang;
	vec3 dir = center_dir + p;
	v_eye = (-center_dir / ang) * body_basis;
	// Seen edge-on, as from Enceladus, it has no thickness at all, and would be a row of dashes. Its outer edge is raised and
	// its inner edge lowered until it is a line of one and a half pixels.
	float px = 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float open = (ring.y - ring.x) * ang * abs(v_eye.y) / max(length(v_eye), 1e-6);
	float across = 2.0 * (length(VERTEX.xz) - ring.x) / (ring.y - ring.x) - 1.0;
	dir += body_basis[1] * across * max(px * 0.75 - open * 0.5, 0.0) * step(1.05, length(v_eye));
	UV = UV;
	vec4 cp = PROJECTION_MATRIX * vec4((VIEW_MATRIX * vec4(dir, 0.0)).xyz * 100.0, 1.0);
	cp.z = 0.0;
	POSITION = cp;
}

float hit_planet(vec3 o, vec3 d, float tmax) {
	o /= oblate;
	d /= oblate;
	float a = dot(d, d);
	float b = dot(o, d);
	float c = dot(o, o) - 1.0;
	float q = b * b - a * c;
	if (q < 0.0) {
		return 0.0;
	}
	float t = (-b - sqrt(q)) / a;
	return (t > 1e-4 && t < tmax) ? 1.0 : 0.0;
}

void fragment() {
	float rr = length(v_p);
	float u = (rr - ring.x) / (ring.y - ring.x);
	vec4 t = texture(ring_tex, vec2(u, 0.5));
	vec3 view = v_p - v_eye;
	float occl = hit_planet(v_eye, view, 0.9995);
	vec3 s = to_sun * body_basis;
	float shadow = hit_planet(v_p, s, 1e9);
	vec3 vn = normalize(view);
	float mu0 = abs(s.y);
	float same = smoothstep(-0.004, 0.004, -vn.y * sign(s.y));      // from the edge one sees something of both faces
	// lit face: back-scatter; dark face: light filters through where the ring is thin
	float back = 0.55 + 0.45 * pow(max(dot(s, -vn), 0.0), 3.0);
	float fwd = 0.25 + 1.6 * pow(max(dot(s, vn), 0.0), 8.0);
	// A slanted line of sight crosses more particles. Bound the path at grazing
	// angles so the gaps remain visible and the ring never becomes a solid sheet.
	float opacity = t.a / mix(max(abs(vn.y), 0.25), 1.0, t.a);
	float transmitted = (1.0 - t.a) * 1.5 * fwd + 0.085;
	float l = mix(transmitted, back, same) * (0.35 + 0.65 * smoothstep(0.0, 0.3, mu0));
	float planetshine = (0.5 + 0.5 * dot(v_p / rr, s)) / (rr * rr);
	vec3 light = vec3(l * (1.0 - shadow * 0.97)) + vec3(0.22, 0.16, 0.11) * planetshine;
	ALBEDO = t.rgb * sun_e * light * 0.46;
	ALPHA = opacity * (1.0 - occl) * smoothstep(0.0, 0.01, u) * (1.0 - smoothstep(0.99, 1.0, u));
}
