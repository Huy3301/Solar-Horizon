class_name SunMap
extends SubViewport
## Where the sun reaches the ground around the camera, and where a hill or a cloud takes it away: a small picture of it
## from above, fine in the middle and coarse towards the rim. The graphics chip draws it whenever the camera or the sun
## has moved, and rocks, plants and buildings look up in it where they stand (shaders/lib/sunmap.gdshaderinc).
## The ground itself does not need it, it works the same out for every corner of its mesh.

const STRETCH := 250.0                     ## metres; half the picture shows what is closer than about that
const LOW := 1500.0                        ## up to this height it counts in full, and not at all from
const HIGH := 2500.0                       ## here on: there is nothing to be seen that would read it

var mat: ShaderMaterial
var weight := 0.0
var drawn := 0                             ## how often it was, for the tests
var _at := Vector2.INF
var _sun := Vector3.ZERO
var _wait := 0.0

func _init() -> void:
	name = "SunMap"
	disable_3d = true
	gui_disable_input = true
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/sun_map.gdshader")
	var r := ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.material = mat
	add_child(r)

func _ready() -> void:
	RenderingServer.global_shader_parameter_set("sh_sunmap", get_texture())

## The ground of another world, or another graphics level.
func setup(f: HeightField, steps: int) -> void:
	size = Vector2i.ONE * (64 + 8 * steps)
	f.apply_to(mat)
	mat.set_shader_parameter("steps", steps)
	_at = Vector2.INF

func rebase() -> void:
	_at = Vector2.INF

## Call after the camera, the sun and the clouds have moved.
func update(w: World, cam: Vector3, dt: float) -> void:
	var over := w.camera_alt - w.camera_ground
	weight = 1.0 - smoothstep(LOW, HIGH, over) if w.terrain_visible else 0.0
	_wait -= dt
	if weight > 0.0:
		var at := Vector2(cam.x, cam.z) * w.ref.radius / (cam.y + w.ref.radius + w.origin_alt)
		if _wait <= 0.0 or dt <= 0.0 or at.distance_to(_at) > maxf(over * 0.05, 0.5):       # from higher up it need not be so exact
			_wait = 0.2
			_at = at
			drawn += 1
			var b := D3.frame_basis(w.frame)
			mat.set_shader_parameter("anchor", b)
			mat.set_shader_parameter("at", Vector4(at.x, at.y, STRETCH, size.x))
			mat.set_shader_parameter("sun", b * w.sun_dir)
			mat.set_shader_parameter("tex_shadow", w.cumulus.shadow_tex)
			mat.set_shader_parameter("shadow_at", Vector4(w.cumulus.shadow_at.x, w.cumulus.shadow_at.z, 1.0 / CloudField.MAP_SIZE, w.cumulus.weight))
			render_target_update_mode = SubViewport.UPDATE_ONCE
	RenderingServer.global_shader_parameter_set("sh_sunmap_at", Vector4(_at.x, _at.y, STRETCH, weight) if weight > 0.0 else Vector4(0, 0, STRETCH, 0))
