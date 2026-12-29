class_name Air
extends RefCounted
## Atmosphere of one world: scattering parameters and look-up tables, for shaders and CPU alike.

static var _params: Dictionary = {}

var radius: float               ## where it begins: the datum, or closed clouds
var base := 0.0                 ## how high above the datum that is
var top: float                  ## altitude of its upper end
var p: Dictionary
var tex_t: ImageTexture
var tex_ms: ImageTexture
var tex_e: ImageTexture
var _t: PackedFloat32Array
var _e: PackedFloat32Array

static func params() -> Dictionary:
	if _params.is_empty():
		_params = JSON.parse_string(FileAccess.get_file_as_string("res://data/atmospheres.json"))
	return _params

static func has(id: String) -> bool:
	return params().has(id)

## A world whose clouds never open has a second air above them: id_top.
static func load_body(b: SolarSystem.Body, above := false) -> Air:
	var id := b.id + ("_top" if above else "")
	if not has(id):
		return null
	var a := Air.new()
	a.p = params()[id]
	a.base = a.p.get("base", 0.0)
	a.radius = b.radius + a.base
	a.top = a.base + float(a.p["height"])
	var raw := FileAccess.get_file_as_bytes("res://assets/atmo/%s.atm" % id)
	var n1 := 128 * 32 * 8
	var n2 := 32 * 32 * 8
	var i1 := Image.create_from_data(128, 32, false, Image.FORMAT_RGBAH, raw.slice(0, n1))
	var i2 := Image.create_from_data(32, 32, false, Image.FORMAT_RGBAH, raw.slice(n1, n1 + n2))
	var i3 := Image.create_from_data(32, 16, false, Image.FORMAT_RGBAH, raw.slice(n1 + n2))
	a.tex_t = ImageTexture.create_from_image(i1)
	a.tex_ms = ImageTexture.create_from_image(i2)
	a.tex_e = ImageTexture.create_from_image(i3)
	i1.convert(Image.FORMAT_RGBAF)
	i3.convert(Image.FORMAT_RGBAF)
	a._t = i1.get_data().to_float32_array()
	a._e = i3.get_data().to_float32_array()
	return a

func vec(key: String) -> Vector3:
	var a: Array = p[key]
	return Vector3(a[0], a[1], a[2])

func _bilinear(t: PackedFloat32Array, w: int, h: int, x: float, y: float) -> Vector3:
	x = clampf(x, 0.0, 1.0) * (w - 1)
	y = clampf(y, 0.0, 1.0) * (h - 1)
	var x0 := mini(int(x), w - 2)
	var y0 := mini(int(y), h - 2)
	var fx := x - x0
	var fy := y - y0
	var i := (y0 * w + x0) * 4
	var j := i + w * 4
	var a := Vector3(t[i], t[i + 1], t[i + 2]).lerp(Vector3(t[i + 4], t[i + 5], t[i + 6]), fx)
	var b := Vector3(t[j], t[j + 1], t[j + 2]).lerp(Vector3(t[j + 4], t[j + 5], t[j + 6]), fx)
	return a.lerp(b, fy)

## Fraction of sunlight that reaches a point at this altitude, sun at sine-elevation mu.
func sun_transmittance(alt: float, mu: float) -> Vector3:
	alt = clampf(alt, base, top) - base
	var r := radius + alt
	var rt := radius + top - base
	var hh := sqrt(rt * rt - radius * radius)
	var rho := sqrt(maxf(r * r - radius * radius, 0.0))
	var d := maxf(0.0, -r * mu + sqrt(maxf(0.0, r * r * (mu * mu - 1.0) + rt * rt)))
	var dmin := rt - r
	var x := (d - dmin) / maxf(rho + hh - dmin, 0.001)
	var muh := -sqrt(maxf(0.0, 1.0 - (radius / r) * (radius / r)))
	return _bilinear(_t, 128, 32, x, rho / hh) * smoothstep(-0.012, 0.012, mu - muh)

## Sky light on a horizontal surface (per unit sun irradiance).
func sky_irradiance(alt: float, mu: float) -> Vector3:
	if alt > top:
		return Vector3.ZERO
	return _bilinear(_e, 32, 16, mu * 0.5 + 0.5, sqrt(clampf((alt - base) / (top - base), 0.0, 1.0)))

## Relative air density, 1 at the datum.
func density(alt: float) -> float:
	return exp(-maxf(alt, 0.0) / float(p.get("h_air", p["h_rayleigh"]))) if alt < top else 0.0

func apply_globals() -> void:
	RenderingServer.global_shader_parameter_set("sh_radius", radius)
	RenderingServer.global_shader_parameter_set("sh_atm_top", radius + top - base)
	RenderingServer.global_shader_parameter_set("sh_atm_h", Vector4(p["h_rayleigh"], p["h_mie"], p.get("ozone_center", 1.0), p.get("ozone_width", 1.0)))
	RenderingServer.global_shader_parameter_set("sh_atm_br", vec("rayleigh") * 1e-6)
	RenderingServer.global_shader_parameter_set("sh_atm_bms", vec("mie_scatter") * 1e-6)
	RenderingServer.global_shader_parameter_set("sh_atm_bme", (vec("mie_scatter") + vec("mie_absorb")) * 1e-6)
	RenderingServer.global_shader_parameter_set("sh_atm_bo", vec("ozone") * 1e-6 if p.has("ozone") else Vector3.ZERO)
	RenderingServer.global_shader_parameter_set("sh_atm_g", vec("g"))
	RenderingServer.global_shader_parameter_set("sh_lut_t", tex_t)
	RenderingServer.global_shader_parameter_set("sh_lut_ms", tex_ms)
	RenderingServer.global_shader_parameter_set("sh_lut_e", tex_e)
