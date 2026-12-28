shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

global uniform mat4 sh_inertial;       // inertial -> render directions
uniform samplerCube tex : source_color, filter_linear_mipmap;
uniform float gain = 1.0;
uniform float black = 0.012;
varying vec3 v_d;

void vertex() {
	v_d = VERTEX;
	vec4 cp = PROJECTION_MATRIX * vec4((VIEW_MATRIX * vec4((sh_inertial * vec4(VERTEX, 0.0)).xyz, 0.0)).xyz * 100.0, 1.0);
	cp.z = 0.0;
	POSITION = cp;
}

void fragment() {
	vec3 c = max(texture(tex, v_d).rgb - black, 0.0);
	float l = dot(c, vec3(0.3, 0.6, 0.1));
	// deepen the dust lanes and drain the brown out of them
	c = mix(vec3(l) * vec3(0.92, 0.97, 1.12), c, 0.55) * (0.35 + l * 5.5);
	ALBEDO = min(c, vec3(0.6)) * gain;
}
