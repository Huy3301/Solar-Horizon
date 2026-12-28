class_name GlobeIcon
extends ColorRect
## One lit, slowly turning world.

var id := ""
var _mat: ShaderMaterial
static var _sh: Shader

func _init(body := "", px := 80.0) -> void:
	id = body
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _sh == null:
		_sh = load("res://shaders/planet_icon.gdshader")
	_mat = ShaderMaterial.new()
	_mat.shader = _sh
	material = _mat
	if id == "sun":
		_mat.set_shader_parameter("star", 1.0)
		return
	_mat.set_shader_parameter("tex", Celestial._tex(id, ["albedo_lo.webp", "albedo_lo.jpg", "albedo.jpg"]))
	Celestial.apply_grade(_mat, id)
	if Celestial.RIM.has(id):
		var c: Color = Celestial.RIM[id][0]
		_mat.set_shader_parameter("rim", Vector3(c.r, c.g, c.b))
	_mat.set_shader_parameter("spin", hash(id) % 628 / 100.0)
	_mat.set_shader_parameter("tilt", 1.35 if id == "uranus" else 0.22)
	_mat.set_shader_parameter("gain", {"moon": 1.7, "mercury": 1.9, "charon": 1.6, "callisto": 1.8, "titan": 1.6, "mars": 1.25, "venus": 1.0, "earth": 1.5}.get(id, 1.0))

func set_dim(d: float) -> void:
	_mat.set_shader_parameter("dim", d)

func set_spin(s: float) -> void:
	_mat.set_shader_parameter("spin", s)

func set_light(l: Vector3) -> void:
	_mat.set_shader_parameter("light", l)
