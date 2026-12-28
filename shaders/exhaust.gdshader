shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
// Engine plume, marched as a small volume: a white-hot core, shock diamonds and a ragged blue sheath.
// The mesh is only a tube around the flame; its axis is +z, starting at the nozzle.
global uniform float sh_time;
uniform float power = 0.0;             // 0..1 throttle, up to 2 with boost
uniform float r0 = 0.5;                // nozzle radius
uniform float len = 6.0;               // length at full throttle
uniform float dense = 1.0;             // thin little jets need more to show in daylight
uniform vec3 tint : source_color = vec3(0.16, 0.42, 1.0);
uniform vec3 hot : source_color = vec3(1.0, 0.90, 0.78);
uniform sampler2D tex_noise : filter_linear_mipmap, repeat_enable;
const float TUBE = 2.3;                // tube radius in nozzle radii (Ship.tube)
const int STEPS = 12;
varying vec3 v_p;
varying flat vec3 v_ro;

void vertex() {
	v_p = VERTEX;
	v_ro = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

void fragment() {
	float reach = len * (0.10 + 0.90 * min(power, 2.0)) * (1.0 + 0.05 * sin(sh_time * 61.0) + 0.04 * sin(sh_time * 97.0 + 1.0));
	float rt = r0 * TUBE;
	bool inside = dot(v_ro.xy, v_ro.xy) < rt * rt && v_ro.z > -r0 && v_ro.z < len * 2.0;
	if (power < 0.01 || (!FRONT_FACING && !inside)) {
		discard;
	}
	vec3 rd = normalize(v_p - v_ro);
	// the stretch of the ray inside the tube
	float a = max(dot(rd.xy, rd.xy), 1e-6);
	float b = dot(v_ro.xy, rd.xy);
	float h = b * b - a * (dot(v_ro.xy, v_ro.xy) - rt * rt);
	if (h <= 0.0) {
		discard;
	}
	h = sqrt(h);
	float iz = 1.0 / (abs(rd.z) < 1e-5 ? 1e-5 : rd.z);
	float z0 = -v_ro.z * iz;
	float z1 = (reach - v_ro.z) * iz;
	float t0 = max(max((-b - h) / a, min(z0, z1)), 0.0);
	float t1 = min((-b + h) / a, max(z0, z1));
	if (t1 <= t0) {
		discard;
	}
	float dt = (t1 - t0) / float(STEPS);
	float t = t0 + dt * (0.25 + 0.5 * fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))));
	vec3 sum = vec3(0.0);
	float shock = smoothstep(0.45, 1.3, power);
	for (int i = 0; i < STEPS; i++) {
		vec3 p = v_ro + rd * t;
		float l = clamp(p.z / reach, 0.0, 1.0);
		float n = texture(tex_noise, vec2((p.x - p.y) * 0.21 / r0, p.z * 0.09 / r0 - sh_time * 2.7)).r;
		float r = r0 * mix(0.80, 1.35, sqrt(l)) * (0.82 + 0.36 * n * (0.3 + l));
		float q = dot(p.xy, p.xy) / (r * r);
		float end = 1.0 - l;
		float sheath = exp(-q * 2.4) * end * end * (0.30 + 1.1 * n * n);
		float core = exp(-q * 7.5) * end * end * end;
		float dia = 0.5 + 0.5 * cos(p.z / r0 * 2.3 - 0.4);
		float disc = dia * dia * dia * exp(-q * (9.0 + 9.0 * (1.0 - dia))) * exp(-l * 3.2) * shock;
		sum += tint * sheath + mix(tint, hot, 0.55 * end) * core * 0.9 + hot * disc * 1.8;
		t += dt;
	}
	sum *= dt / r0 * (0.16 + 0.34 * min(power, 1.6)) * dense;
	ALBEDO = (1.0 - exp(-sum)) * 1.7;
}
