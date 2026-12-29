shader_type spatial;
render_mode unshaded, skip_vertex_transform, depth_draw_never, blend_mix, cull_disabled, fog_disabled, shadows_disabled;
// Shreds in a cloud that the ship flies through, lighter above and darker below. Each has its place in the air. Whatever
// falls behind comes back in front, where the cloud still hides it.
global uniform vec4 sh_mist;
global uniform vec3 sh_up;
uniform vec3 gone = vec3(0.0);         // how far the camera has come through the air, in boxes
uniform float box = 120.0;             // metres
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
varying float v_there;
varying float v_seed;
varying vec2 v_up;                     // in the frame of the picture

void vertex() {
	vec3 at = (fract(INSTANCE_CUSTOM.xyz - gone) - 0.5) * box;
	vec3 v = (VIEW_MATRIX * vec4(at, 0.0)).xyz;
	v_seed = INSTANCE_CUSTOM.w;
	float a = v_seed * 6.2831853;
	mat2 turn = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
	v.xy += turn * (VERTEX.xy * vec2(1.0, 0.62)) * mix(16.0, 34.0, fract(v_seed * 7.3));
	v_there = smoothstep(0.5, 0.30, length(at) / box) * smoothstep(3.0, 16.0, -v.z);
	v_up = (VIEW_MATRIX * vec4(sh_up, 0.0)).xy * turn;
	VERTEX = v;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float n = texture(tex_noise, UV * vec2(0.5, 0.31) + vec2(v_seed, v_seed * 5.0)).r;
	float d = smoothstep(1.0, 0.0, length(p) + (n - 0.5) * 1.1);
	float high = dot(vec2(p.x, -p.y), v_up) + (n - 0.5) * 1.4;
	ALBEDO = sh_mist.rgb * mix(0.46, 1.6, smoothstep(-0.8, 0.8, high));
	ALPHA = d * v_there * smoothstep(0.0, 0.012, sh_mist.w) * 0.85;
}
