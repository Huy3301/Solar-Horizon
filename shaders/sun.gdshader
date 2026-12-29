shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, blend_add, fog_disabled, shadows_disabled;
// Sun disc with limb darkening, corona and glare. One camera-facing quad on the far plane.

global uniform vec3 sh_sun_dir;
uniform float ang_radius = 0.0047;     // radians
uniform vec3 color = vec3(1.0);        // already attenuated by the air
uniform float glare = 1.0;             // 0 when hidden behind something
uniform float quad = 0.35;             // half size of the quad, radians
varying vec2 v_uv;

void vertex() {
	vec3 dv = (VIEW_MATRIX * vec4(sh_sun_dir, 0.0)).xyz;
	vec3 r = normalize(cross(dv, vec3(0.0, 1.0, 0.0)));
	vec3 u = cross(r, dv);
	v_uv = UV * quad;
	vec4 cp = PROJECTION_MATRIX * vec4((dv + (r * UV.x + u * UV.y) * quad) * 100.0, 1.0);
	cp.z = 0.0;
	POSITION = cp;
}

void fragment() {
	float d = length(v_uv);
	float a = d / ang_radius;
	float mu = sqrt(max(1.0 - a * a, 0.0));
	float aa = fwidth(a);
	vec3 disc = color * 6.0 * (0.45 + 0.55 * mu) * (1.0 - smoothstep(1.0 - aa, 1.0 + aa, a));
	float ang = atan(v_uv.y, v_uv.x);
	float rays = 0.72 + 0.28 * sin(ang * 9.0 + 1.3) * sin(ang * 5.0 - 0.6);
	float x = d / quad;
	float edge = smoothstep(1.0, 0.35, x);
	float halo = 0.00042 / (d * d + 0.00016) * rays + 0.16 * exp(-d * 17.0) + 0.05 * exp(-d * 6.0);
	ALBEDO = disc + color * halo * edge * glare;
}
