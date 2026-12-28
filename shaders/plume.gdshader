shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled, skip_vertex_transform;
// What small worlds throw into the sky. Io: dust and frost, far above an airless world, falling back as an umbrella; its
// shape is baked by tools/pipeline/plume.py. Enceladus: straight jets of ice. Triton: a dark column that rises until the
// wind takes it along. Sunlight, the shadow of the world and the movement are added here.
global uniform vec3 sh_sun_dir;
global uniform vec3 sh_sun_e;
global uniform vec3 sh_center;
global uniform float sh_radius;
global uniform float sh_time;
uniform sampler2D tex_plume : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float height = 4000.0;
uniform int kind = 0;                // umbrella, jet, column with a trail
uniform vec3 wind = vec3(1.0, 0.0, 0.0);  // where to, in the space of the node: only for the last one
uniform float seed = 0.0;
varying vec2 v_p;      // in plume heights: x from the axis, y up
varying vec3 v_g;      // from the centre of the world, in its radii
varying vec3 v_c;      // from the camera, in plume heights
varying float v_k;
varying float v_along; // how much of the wind one sees from the side

void vertex() {
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	vec3 foot = MODEL_MATRIX[3].xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - foot;
	float rise = dot(to_cam, up);
	vec3 level = to_cam - up * rise;
	float away = max(length(level), 1.0);
	v_p = VERTEX.xy;
	vec3 across = cross(up, level / away);
	vec3 w = foot + (across * v_p.x + up * v_p.y) * height;
	v_along = dot(mat3(MODEL_MATRIX) * wind, across);
	v_g = (w - sh_center) / sh_radius;
	v_c = (w - CAMERA_POSITION_WORLD) / height;
	// it is a flat picture that turns with the camera, so it fades before anyone can see it from above or from inside
	vec2 close = kind == 0 ? vec2(0.35, 0.95) : vec2(0.04, 0.16);
	v_k = smoothstep(close.x, close.y, away / height) * smoothstep(1.7, 0.9, rise / away) * smoothstep(1.3, 0.8, length(to_cam) / sh_radius);
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
}

// The baked shape of a volcano's umbrella, boiling.
float umbrella(vec2 p) {
	vec2 uv = vec2(abs(p.x) / 1.75, 1.0 - p.y / 1.1);
	vec2 rim = max(0.5 / vec2(textureSize(tex_plume, 0)), fwidth(uv) * 0.5);
	float dust = texture(tex_plume, clamp(uv, rim, 1.0 - rim)).r;
	float boil = texture(tex_noise, vec2(atan(p.x, p.y + 0.05) * 0.8, length(p) * 0.45 - sh_time * 0.005)).r;
	return dust * dust * mix(0.45, 1.55, boil);
}

// Vapour and ice out of a crack, thinner and wider the higher it is.
float jet(vec2 p) {
	float y = max(p.y, 0.0);
	float w = 0.010 + 0.085 * y;
	float x = p.x / w;
	float streak = texture(tex_noise, vec2(x * 0.11 + seed, y * 0.55 - sh_time * 0.030)).r;
	float fine = texture(tex_noise, vec2(x * 0.31 - seed, y * 1.9 - sh_time * 0.11)).b;
	float d = exp(-x * x) * mix(0.55, 1.45, streak) * mix(0.8, 1.2, fine);
	return d * 0.030 / (0.012 + 0.05 * y) * exp(-y * 1.5) * smoothstep(1.08, 0.70, y);
}

// Straight up through still air, then along with the wind, for miles.
float trail(vec2 p) {
	float w = 0.030 + 0.022 * max(p.y, 0.0);
	float sway = (texture(tex_noise, vec2(p.y * 0.35 - sh_time * 0.012, seed)).a - 0.5) * 0.10 * p.y;
	float col = exp(-pow((p.x - sway) / w, 2.0)) * smoothstep(1.06, 0.92, p.y) * smoothstep(-0.01, 0.02, p.y) * 1.3;
	float reach = 11.0 * v_along;
	float s = abs(reach) > 0.4 ? p.x / reach : 0.0;                 // 0 above the column, 1 where nothing is left of it
	float lane = 1.0 + 0.16 * sqrt(max(s, 0.0)) + (texture(tex_noise, vec2(s * 1.7 - sh_time * 0.0016, seed + 0.37)).a - 0.5) * 0.22 * smoothstep(0.0, 0.2, s);
	float thick = 0.045 + 0.15 * sqrt(max(s, 0.0));
	float body = texture(tex_noise, vec2(p.x * 0.09 - sign(v_along) * sh_time * 0.0045, p.y * 0.5 + seed)).r;
	float t = exp(-pow((p.y - lane) / thick, 2.0)) * smoothstep(-0.004, 0.012, s) * pow(clamp(1.0 - s, 0.0, 1.0), 1.4);
	return col + t * mix(0.3, 1.5, body) * 0.85 / max(abs(v_along), 0.3);
}

void fragment() {
	float r = length(v_p);
	float dust = kind == 0 ? umbrella(v_p) : kind == 1 ? jet(v_p) : trail(v_p);
	// sunlight reaches the top long after the ground below is dark
	float along = dot(v_g, sh_sun_dir);
	float lit = max(step(0.0, along), smoothstep(0.985, 1.02, length(v_g - along * sh_sun_dir)));
	// fine dust throws most of the light forward: brightest with the sun behind it
	float c = 1.0 - 0.55 * dot(normalize(v_c), sh_sun_dir);
	float phase = 0.0555 / (c * c);
	vec3 tint = mix(vec3(1.0, 0.74, 0.44), vec3(0.55, 0.80, 1.0), smoothstep(0.02, 0.55, v_p.y));
	vec3 hot = vec3(1.0, 0.22, 0.03) * 0.8 * exp(-r * 22.0);
	if (kind > 0) {
		tint = kind == 1 ? vec3(0.82, 0.92, 1.0) * 1.5 : vec3(0.62, 0.50, 0.44);
		hot = vec3(0.0);
	}
	ALBEDO = (sh_sun_e * tint * (dust * phase * lit * 0.9) + hot * dust) * v_k;
}
