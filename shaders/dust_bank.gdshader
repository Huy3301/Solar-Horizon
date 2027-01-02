shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// One sloping sheet. A soft density profile, rather than the mesh edge, shapes the crest.
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float across;
uniform float roll;
uniform float opacity;
uniform vec3 light;
varying vec2 flow;
varying float height;

void vertex() {
	float t = UV.y;
	float x = (UV.x - 0.5) * 6600.0;
	flow = vec2(x / 1600.0 + across, t * 0.53 - roll);
	height = t;
	float z = 24.0 - 145.0 * t * t - 1570.0 * pow(t, 6.0);
	VERTEX = vec3(x, t * 790.0 - 265.0, z);
}

void fragment() {
	// Large rolling heads push finer filaments up into the sun.
	vec2 eddy = texture(tex_noise, flow).ra - 0.5;
	float body = texture(tex_noise, flow * 2.0 + 0.18 * eddy).g - 0.5;
	float grit = texture(tex_noise, flow * 6.0 + 0.31 * eddy).r - 0.5;
	float folds = eddy.r * 0.52 + body * 0.34 + grit * 0.14;
	float edge = height - 0.48 * folds;
	float rim = smoothstep(0.41, 0.83, edge);
	vec3 tint = mix(vec3(0.62, 0.44, 0.35), vec3(1.55, 1.47, 1.38), rim);
	ALBEDO = light * tint * (1.0 + 0.42 * folds + 0.11 * grit);
	float alpha = (1.0 - smoothstep(0.56, 0.87, edge)) * (1.0 - smoothstep(0.86, 1.0, height));
	// The local haze takes over before the sheet reaches the near plane.
	ALPHA = smoothstep(15.0, 190.0, length(VERTEX)) * opacity * alpha * (1.0 - smoothstep(0.26, 0.5, abs(UV.x - 0.5)));
}
