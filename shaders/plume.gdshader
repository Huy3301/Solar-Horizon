shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled, skip_vertex_transform;
// A volcanic plume: dust and frost thrown far above an airless world, falling back as an umbrella.
// Its shape is baked by tools/pipeline/plume.py. Sunlight, the shadow of the world and the slow boil are added here.
global uniform vec3 sh_sun_dir;
global uniform vec3 sh_sun_e;
global uniform vec3 sh_center;
global uniform float sh_radius;
global uniform float sh_time;
uniform sampler2D tex_plume : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float height = 4000.0;
varying vec2 v_p;      // in plume heights: x from the axis, y up
varying vec3 v_g;      // from the centre of the world, in its radii
varying vec3 v_c;      // from the camera, in plume heights
varying float v_k;

void vertex() {
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	vec3 foot = MODEL_MATRIX[3].xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - foot;
	float rise = dot(to_cam, up);
	vec3 level = to_cam - up * rise;
	float away = max(length(level), 1.0);
	v_p = VERTEX.xy;
	vec3 w = foot + (cross(up, level / away) * v_p.x + up * v_p.y) * height;
	v_g = (w - sh_center) / sh_radius;
	v_c = (w - CAMERA_POSITION_WORLD) / height;
	// it is a flat picture that turns with the camera, so it fades before anyone can see it from above or from inside
	v_k = smoothstep(0.35, 0.95, away / height) * smoothstep(1.7, 0.9, rise / away) * smoothstep(1.3, 0.8, length(to_cam) / sh_radius);
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
}

void fragment() {
	float r = length(v_p);
	vec2 uv = vec2(abs(v_p.x) / 1.75, 1.0 - v_p.y / 1.1);
	vec2 rim = max(0.5 / vec2(textureSize(tex_plume, 0)), fwidth(uv) * 0.5);
	float dust = texture(tex_plume, clamp(uv, rim, 1.0 - rim)).r;
	float boil = texture(tex_noise, vec2(atan(v_p.x, v_p.y + 0.05) * 0.8, r * 0.45 - sh_time * 0.005)).r;
	dust *= dust * mix(0.45, 1.55, boil);
	// sunlight reaches the top long after the ground below is dark
	float along = dot(v_g, sh_sun_dir);
	float lit = max(step(0.0, along), smoothstep(0.985, 1.02, length(v_g - along * sh_sun_dir)));
	// fine dust throws most of the light forward: brightest with the sun behind it
	float c = 1.0 - 0.55 * dot(normalize(v_c), sh_sun_dir);
	float phase = 0.0555 / (c * c);
	vec3 tint = mix(vec3(1.0, 0.74, 0.44), vec3(0.80, 0.89, 1.0), smoothstep(0.02, 0.55, v_p.y));
	vec3 hot = vec3(1.0, 0.22, 0.03) * 0.8 * exp(-r * 22.0);
	ALBEDO = (sh_sun_e * tint * (dust * phase * lit * 0.9) + hot * dust) * v_k;
}
