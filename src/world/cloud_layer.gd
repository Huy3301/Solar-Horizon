class_name CloudLayer
extends MeshInstance3D
## Earth's cloud deck and Titan's methane cirrus. One mesh whose vertices aim at the shell from
## wherever the camera is.

const ALT := 1050.0
## height, thickness, fair-weather cumulus, streaks, light (sun, sky), opacity, view from far away
const DECKS := {
	"earth": {"alt": ALT, "thickness": 220.0, "fair": 0.62, "comb": Vector2(1, 1), "light": Vector2(1, 1), "tint": Vector3.ONE, "soft": 1.0, "opacity": 1.0, "far": Vector3(8e3, 9e4, 1.0)},
	"titan": {"alt": 1900.0, "thickness": 160.0, "fair": 0.0, "comb": Vector2(0.55, 2.4), "light": Vector2(1.7, 1.5), "tint": Vector3(1.0, 0.84, 0.62), "soft": 0.55, "opacity": 0.55, "far": Vector3(3e4, 9e4, 0.0)},
	"venus": {"alt": 1700.0, "thickness": 140.0, "fair": 0.0, "comb": Vector2(0.5, 1.6), "light": Vector2(1.9, 1.6), "tint": Vector3(1.0, 0.90, 0.72), "soft": 0.8, "opacity": 0.8, "far": Vector3(2e4, 9e4, 0.0)},
}

var mat: ShaderMaterial
var _body := ""
var _layers := 0

func _init() -> void:
	name = "Clouds"
	mesh = World._dome_mesh(96, 40)
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/clouds.gdshader")
	mat.render_priority = -40
	mat.set_shader_parameter("noise", load("res://assets/noise/cloud.png"))
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-1e7, -1e7, -1e7), Vector3(2e7, 2e7, 2e7))

func update(world: World, _cam: Vector3) -> void:
	visible = DECKS.has(world.ref.id) and (world.terrain_visible or world.above and world.camera_alt < 60000.0)
	if not visible:
		return
	var deck: Dictionary = DECKS[world.ref.id]
	if _body != world.ref.id:
		_body = world.ref.id
		mat.set_shader_parameter("tex_clouds", load("res://assets/planets/%s/clouds.jpg" % _body))
		for k: String in deck:
			mat.set_shader_parameter(k, deck[k])
	if _layers != int(world.quality.get("cloud_layers", 3)):
		_layers = int(world.quality.get("cloud_layers", 3))
		mat.set_shader_parameter("layers", _layers)
	mat.set_shader_parameter("anchor", D3.frame_basis(world.frame))
	mat.set_shader_parameter("alt", float(deck["alt"]) - (world.air.base if world.air else 0.0))
	# passing through the deck: thin it out right at the camera
	var gap := absf(world.camera_alt - float(deck["alt"]))
	mat.set_shader_parameter("near_fade", smoothstep(0.0, 60.0, gap))
	# close by, CloudField draws real cumulus instead
	mat.set_shader_parameter("hole", CloudField.REACH * world.cumulus.weight if _body == "earth" else 0.0)
