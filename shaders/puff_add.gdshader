shader_type spatial;
render_mode unshaded, depth_draw_never, blend_add, cull_disabled, fog_disabled, shadows_disabled;
uniform vec3 color : source_color = vec3(1.0, 0.6, 0.2);
uniform float gain = 2.0;
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3])
		* mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
}
void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float g = exp(-r * r * 5.0) * smoothstep(1.0, 0.7, r);
	ALBEDO = mix(color, vec3(1.0), g * 0.5) * g * COLOR.a * gain;
}
