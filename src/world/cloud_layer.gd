class_name CloudLayer
extends MeshInstance3D
## Earth's cloud deck. One mesh whose vertices aim at the shell from wherever the camera is.

const ALT := 1050.0
var mat: ShaderMaterial

func _init() -> void:
	name = "Clouds"
	mesh = World._dome_mesh(96, 40)
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/clouds.gdshader")
	mat.render_priority = -40
	mat.set_shader_parameter("tex_clouds", load("res://assets/planets/earth/clouds.jpg"))
	mat.set_shader_parameter("noise", load("res://assets/noise/cloud.png"))
	mat.set_shader_parameter("alt", ALT)
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-1e7, -1e7, -1e7), Vector3(2e7, 2e7, 2e7))

func set_layers(n: int) -> void:
	mat.set_shader_parameter("layers", n)

func update(world: World, _cam: Vector3) -> void:
	visible = world.ref.id == "earth" and world.terrain_visible
	if not visible:
		return
	mat.set_shader_parameter("anchor", D3.frame_basis(world.frame))
	# passing through the deck: thin it out right at the camera
	var gap := absf(world.camera_alt - ALT)
	mat.set_shader_parameter("near_fade", smoothstep(0.0, 60.0, gap))
	# close by, CloudField draws real cumulus instead
	mat.set_shader_parameter("hole", CloudField.REACH * world.cumulus.weight)
