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
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
const float TUBE = 2.3;                // tube radius in nozzle radii (Ship.tube)
const int STEPS = 12;
varying vec3 v_p;
varying flat vec3 v_ro;
varying flat vec2 v_near;              // near plane distance, and 1 if it can cut the tube

void vertex() {
	v_p = VERTEX;
	v_ro = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	float near = PROJECTION_MATRIX[3][2] / (1.0 + PROJECTION_MATRIX[2][2]);
	float gap = length(v_ro - vec3(0.0, 0.0, clamp(v_ro.z, 0.0, len * 2.0))) - r0 * TUBE * 1.05;
	v_near = vec2(near, step(gap, near * 2.0));
}

void fragment() {
	float reach = len * (0.10 + 0.90 * min(power, 2.0)) * (1.0 + 0.05 * sin(sh_time * 61.0) + 0.04 * sin(sh_time * 97.0 + 1.0));
	float rt = r0 * TUBE;
	if (power < 0.01) {
		discard;
	}
	vec3 rd = normalize(v_p - v_ro);
	float iz = 1.0 / (abs(rd.z) < 1e-5 ? 1e-5 : rd.z);
	float z0 = -v_ro.z * iz;
	// The front of the tube draws the flame. Where the near plane has cut the front away, or the
	// camera is inside, the back of the tube does it instead.
	if (!FRONT_FACING) {
		if (v_near.y < 0.5) {
			discard;
		}
		float enter = min(z0, (len * 2.0 - v_ro.z) * iz);
		for (int i = 0; i < 12; i++) {
			float w = (float(i) + 0.5) * TAU / 12.0;
			vec2 n = vec2(cos(w), sin(w));
			float into = dot(rd.xy, n);
			if (into < 0.0) {
				enter = max(enter, (r0 * TUBE - dot(v_ro.xy, n)) / into);
			}
		}
		if (enter * VIEW.z > v_near.x) {
			discard;
		}
	}
	// the stretch of the ray inside the tube
	float a = max(dot(rd.xy, rd.xy), 1e-6);
	float b = dot(v_ro.xy, rd.xy);
	float h = b * b - a * (dot(v_ro.xy, v_ro.xy) - rt * rt);
	if (h <= 0.0) {
		discard;
	}
	h = sqrt(h);
	float z1 = (reach - v_ro.z) * iz;
	float t0 = max(max((-b - h) / a, min(z0, z1)), 0.0);
	float t1 = min((-b + h) / a, max(z0, z1));
	if (t1 <= t0) {
		discard;
	}
	float dt = (t1 - t0) / float(STEPS);
	float t = t0 + dt * (0.25 + 0.5 * fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))));
	// the pixels next to this one may have been discarded, so the level of detail comes from the distance
	float lod = max(log2(t * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y) * 0.21 / r0 * float(textureSize(tex_noise, 0).x)), 2.0);
	vec3 sum = vec3(0.0);
	float shock = smoothstep(0.45, 1.3, power);
	for (int i = 0; i < STEPS; i++) {
		vec3 p = v_ro + rd * t;
		float l = clamp(p.z / reach, 0.0, 1.0);
		float n = textureLod(tex_noise, vec2((p.x - p.y) * 0.21 / r0, p.z * 0.09 / r0 - sh_time * 2.7), lod).r;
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
