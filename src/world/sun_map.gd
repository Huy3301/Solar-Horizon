class_name SunMap
extends SubViewport
## Where the sun reaches the ground around the camera, and where a hill or a cloud takes it away: small pictures of it from
## above, side by side in one texture. Each shows four times as much as the one before, in pixels four times as large. The
## pixels keep their places on the ground while the camera moves, so no edge of the shade crawls along with it.
## The graphics chip draws a picture anew when the camera has come a pixel further, and otherwise one after the other,
## because the sun and the clouds move. The ground and everything on it look up in them (shaders/lib/sunmap.gdshaderinc).

const LEVELS := 5
const NEAR := 96.0                         ## from the middle of the finest one to its rim, in metres. The shader knows both, too.
const USED := 0.9                          ## of that. Whoever is farther away takes the next picture.
const PAUSE := 0.05                        ## seconds until the next one is drawn if nothing asks for it

var first := LEVELS                        ## the finest one in use: from high up nobody sees the others. LEVELS: none
var asked := 0                             ## how many pictures were to be drawn so far, for the tests
var middles := PackedVector2Array()        ## of each picture, on the tangent plane
var _mats: Array[ShaderMaterial] = []
var _rects: Array[ColorRect] = []
var _open := PackedByteArray()             # 1: asked for and not drawn yet
var _wait := 0.0
var _turn := 0

func _init() -> void:
	name = "SunMap"
	disable_3d = true
	gui_disable_input = true
	use_hdr_2d = true                      # the pictures hold metres, not colours
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	for i in LEVELS:
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/sun_map.gdshader")
		var r := ColorRect.new()
		r.material = m
		add_child(r)
		_rects.append(r)
		_mats.append(m)
	middles.resize(LEVELS)
	_open.resize(LEVELS)
	rebase()

func _ready() -> void:
	RenderingServer.global_shader_parameter_set("sh_sunmap", get_texture())
	RenderingServer.frame_post_draw.connect(_done)

func _done() -> void:
	_open.fill(0)

## The ground of another world, or another graphics level.
func setup(f: HeightField, side: int) -> void:
	size = Vector2i(side * LEVELS, side)
	for i in LEVELS:
		_rects[i].position = Vector2(i * side, 0)
		_rects[i].size = Vector2(side, side)
		f.apply_to(_mats[i])
	rebase()

func apply_flats(f: HeightField) -> void:
	for m in _mats:
		f.apply_flats(m)
	rebase()

## Every picture has to be drawn anew.
func rebase() -> void:
	middles.fill(Vector2.INF)

## How far a picture reaches from its middle, in metres.
static func reach(i: int) -> float:
	return NEAR * pow(4.0, i)

## Call after the camera, the sun and the clouds have moved.
func update(w: World, cam: Vector3, dt: float) -> void:
	var over := maxf(w.camera_alt - w.camera_ground, 0.0)
	first = 0
	while first < LEVELS and (over >= reach(first) * USED or not w.terrain_visible):
		middles[first] = Vector2.INF
		first += 1
	var far := w.ref.radius + w.origin_alt
	var at := Vector2(cam.x, cam.z) * w.ref.radius / (cam.y + far)
	if first < LEVELS:
		_wait -= dt
		if _wait <= 0.0:
			_wait = PAUSE
			_turn = first if _turn >= LEVELS - 1 else maxi(_turn + 1, first)
			_ask(_turn)
		for i in LEVELS:
			if i >= first:
				var gap := 2.0 * reach(i) / size.y
				var mid := (at / gap).round() * gap
				if dt <= 0.0 or mid != middles[i]:
					middles[i] = mid
					_ask(i)
			_rects[i].visible = _open[i] == 1
			if _open[i] == 1:
				_picture(w, i)
				render_target_update_mode = SubViewport.UPDATE_ONCE
		var m := middles
		RenderingServer.global_shader_parameter_set("sh_sunmap_mid", Projection(Vector4(m[0].x, m[0].y, m[1].x, m[1].y),
				Vector4(m[2].x, m[2].y, m[3].x, m[3].y), Vector4(m[4].x, m[4].y, 0, 0), Vector4(w.ref.radius, far, 0, 0)))
	RenderingServer.global_shader_parameter_set("sh_sunmap_at", Vector4(at.x, at.y, size.y, over if first < LEVELS else -1.0))

func _ask(i: int) -> void:
	_open[i] = 1
	asked += 1

func _picture(w: World, i: int) -> void:
	var m := _mats[i]
	var b := D3.frame_basis(w.frame)
	m.set_shader_parameter("anchor", b)
	m.set_shader_parameter("anchor_alt", w.origin_alt)
	m.set_shader_parameter("at", Vector4(middles[i].x, middles[i].y, reach(i), size.y))
	m.set_shader_parameter("sun", b * w.sun_dir)
	m.set_shader_parameter("tex_shadow", w.cumulus.shadow_tex)
	m.set_shader_parameter("shadow_at", Vector4(w.cumulus.shadow_at.x, w.cumulus.shadow_at.z, 1.0 / CloudField.MAP_SIZE, w.cumulus.weight))
