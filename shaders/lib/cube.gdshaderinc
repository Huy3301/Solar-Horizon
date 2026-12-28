// Cube-sphere mapping shared by terrain, globes and the asset pipeline.
// Mirrors tools/pipeline/cubemap.py and src/world/height_field.gd.

const float WARP_A = 1.2732;
const float WARP_B = -0.3647;
const float WARP_C = 0.0915;

vec2 cube_warp(vec2 t) {
	vec2 t2 = t * t;
	return t * (WARP_A + t2 * (WARP_B + t2 * WARP_C));
}

// Face coordinates (-1..1, unwarped) of direction d on the face of the given axis.
vec2 cube_st(vec3 d, int axis) {
	if (axis == 0) {
		return vec2(-sign(d.x) * d.z, -d.y) / abs(d.x);
	} else if (axis == 1) {
		return vec2(d.x, sign(d.y) * d.z) / abs(d.y);
	}
	return vec2(sign(d.z) * d.x, -d.y) / abs(d.z);
}

int cube_layer(vec3 d, int axis) {
	return axis * 2 + (d[axis] < 0.0 ? 1 : 0);
}

// Body-space directions in which the face's u and v grow.
vec3 cube_u(vec3 d, int axis) {
	return axis == 0 ? vec3(0.0, 0.0, -sign(d.x)) : (axis == 1 ? vec3(1.0, 0.0, 0.0) : vec3(sign(d.z), 0.0, 0.0));
}

vec3 cube_v(vec3 d, int axis) {
	return axis == 1 ? vec3(0.0, 0.0, sign(d.y)) : vec3(0.0, -1.0, 0.0);
}
