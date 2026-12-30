extends SceneTree
## Run with a rendering device: godot --path . --script res://tests/ground.gd
## Sample the real shader at corners, edges and interiors across the origin.
## Compare its gradients for mip selection and lighting with finite differences.

const PROBE := """
shader_type canvas_item;
render_mode unshaded;
#include "res://shaders/lib/material.gdshaderinc"

vec2 shift(vec2 p) {
	mat2 ignored;
	return wang_uv(p, ignored) - p;
}

void fragment() {
	vec2 p = inverse(WANG_GRID) * ((floor(FRAGCOORD.xy) - 128.0) / 8.0);
	mat2 j;
	vec2 delta = wang_uv(p, j) - p;
	const float e = 0.002;
	vec2 x = vec2(e, 0.0);
	vec2 y = x.yx;
	vec2 dx = (shift(p + x) - shift(p - x)) / (2.0 * e);
	vec2 dy = (shift(p + y) - shift(p - y)) / (2.0 * e);
	mat2 diff = j - mat2(1.0);
	bool smooth_uv = max(length(diff[0] - dx), length(diff[1] - dy)) < 0.01;
	bool upright = determinant(j) > 0.1;
	bool varied = min(distance(delta, shift(p + vec2(1, 0))), distance(delta, shift(p + vec2(0, 1)))) > 0.02;
	COLOR = vec4(float(smooth_uv), float(upright), float(varied), 1.0);
}
"""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Ground checks need a display and the Mobile renderer.")
		quit(1)
		return
	var view := SubViewport.new()
	view.size = Vector2i(256, 256)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var rect := ColorRect.new()
	rect.size = view.size
	rect.color = Color.BLACK   # an uncompiled shader cannot look like a pass
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = PROBE
	rect.material = mat
	view.add_child(rect)
	await RenderingServer.frame_post_draw
	var data := view.get_texture().get_image()
	var bad := 0
	var varied := 0
	for y in view.size.y:
		for x in view.size.x:
			var pixel := data.get_pixel(x, y)
			bad += int(pixel.r < 0.5 or pixel.g < 0.5)
			varied += int(pixel.b > 0.5)
	var total := view.size.x * view.size.y
	print("Ground samples: %d, bad slopes or folds: %d, both axes varied: %d" % [total, bad, varied])
	quit(0 if bad == 0 and varied > total * 0.9 else 1)
