shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled, skip_vertex_transform;
// Where the ship is about to stand. A ring around the place, marks for its three feet and its nose, and a second ring
// that opens as it comes down: when the two meet, it stands. The post is a thread of light from the middle up to the ship.
global uniform float sh_time;
uniform bool post = false;
uniform float level = 1.0;             // fades in and out
uniform float good = 1.0;              // 0: this place will not do
uniform float high = 40.0;             // metres from the feet to the ground
varying vec2 v_m;                      // metres to the right, metres ahead; on the post: across, and up from 0 to 1
varying float v_far;

void vertex() {
	vec3 v;
	if (post) {
		vec3 foot = MODEL_MATRIX[3].xyz;
		vec3 up = MODEL_MATRIX[1].xyz;
		vec3 w = foot + up * VERTEX.y * max(high - 0.5, 0.0);
		vec3 side = normalize(cross(up, CAMERA_POSITION_WORLD - w));
		w += side * VERTEX.x * max(distance(w, CAMERA_POSITION_WORLD) * 0.0032, 0.06);
		v = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
		v_m = VERTEX.xy * vec2(2.0, 1.0);
	} else {
		v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		v_m = vec2(VERTEX.x, -VERTEX.z);
		float l = length(v);
		v *= 1.0 - min(0.9 / l, 0.04);          // over small bumps
	}
	v_far = length(v);
	VERTEX = v;
}

float line(float d, float half_width) {
	float px = fwidth(d);
	return smoothstep(half_width + px, half_width - px * 0.2, abs(d)) * min(1.0, half_width * 2.2 / px + 0.35);
}

void fragment() {
	vec3 tint = mix(vec3(1.0, 0.22, 0.06), vec3(0.28, 0.82, 1.0), good);
	float a;
	if (post) {
		a = exp(-v_m.x * v_m.x * 5.0) * (0.25 + 0.75 * (1.0 - v_m.y)) * 0.55;
		a *= smoothstep(0.0, 6.0, high);
	} else {
		float r = length(v_m);
		float turn = atan(v_m.x, v_m.y);
		float gaps = mix(smoothstep(-0.2, 0.0, sin(turn * 12.0 + sh_time * 1.5)), 1.0, good);
		a = line(r - 9.0, 0.11) * gaps;
		a += (0.20 + 0.06 * sin(sh_time * 3.0)) * exp(-pow((9.0 - r) / 1.5, 2.0)) * step(r, 9.0) + 0.045 * step(r, 9.0);
		float opens = 9.0 * clamp(1.0 - high / 45.0, 0.0, 1.0);
		a += line(r - opens, 0.06) * smoothstep(0.3, 1.5, opens) * 0.8 * good;
		// the feet
		vec2 left = vec2(abs(v_m.x), v_m.y);
		a += line(length(v_m - vec2(0.0, 4.2)) - 0.65, 0.07) * 0.7;
		a += line(length(left - vec2(2.97, -3.6)) - 0.65, 0.07) * 0.7;
		// the nose
		vec2 n = vec2(abs(v_m.x), v_m.y - 10.4);
		a += line(n.y + n.x * 0.9 - 0.9, 0.16) * step(n.x, 0.95);
	}
	ALBEDO = tint * a * level * 1.25 * smoothstep(1500.0, 700.0, v_far);
}
