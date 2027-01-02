class_name World
extends Node3D
## The universe around the player.
##
## Render space is always a small neighbourhood of the player. It is glued to the surface of the
## current reference world (so terrain never moves), its +Y axis points away from that world's
## centre at the anchor, and it is quietly re-centred whenever the player strays too far. Planetary
## distances live in doubles; only small offsets ever reach the 32-bit GPU.

signal rebased(xf: Transform3D)            ## old render space -> new render space
signal reference_changed(id: String)
signal surface_ready(id: String)
signal quality_changed

const TERRAIN_RANGE := 2.0                 ## in radii: beyond this the globe takes over
const LOAD_RANGE := 45.0
const SLIP_START := 0.18                   ## altitude (radii) where the frame stops co-rotating
const SLIP_END := 0.9
const GLARE := 0.35                        ## exposure left when looking straight into a low sun

const DIM := 6.0                           ## a second: how fast light follows when something moves into its way
const PENUMBRA := 0.025                    ## see shaders/lib/relief.gdshaderinc

const VEIL := {"venus": 1700.0}            ## worlds whose clouds never open, and how high above the datum these are
const VEIL_DEEP := 170.0                   ## it is white around the camera from so far above to so far below them
const THICK := 0.030                       ## a cloud hides this share of what is behind every metre of it
const SHINE := {                           ## worlds bright enough to light the night of another one
	"earth": Vector3(0.75, 0.86, 1.0), "jupiter": Vector3(1.0, 0.88, 0.72), "saturn": Vector3(1.0, 0.90, 0.70),
	"uranus": Vector3(0.70, 0.95, 1.0), "neptune": Vector3(0.55, 0.72, 1.0), "pluto": Vector3(1.0, 0.92, 0.82)}
const STARLIGHT := Vector3(0.0085, 0.0105, 0.0145)

## How much sunlight the hills leave for something that moves. Looks for them like relief_shade() does for the ground, but
## it is a long way towards the sun, so every frame goes a part of it, and the light eases towards what came out.
class Spot:
	var light := 1.0
	var _goal := 1.0
	var _fresh := true
	var _from := Vector3.ZERO              # where the search under way has begun,
	var _way := 0.0                        # how far from there it is,
	var _end := 0.0                        # and where it ends. 0: there is none
	var _grow := 0.0
	var _full := 0.0                       # so much higher there is all of the sun,
	var _none := 0.0                       # and up to here nothing of it
	var _move := -1

	func tick(w: World, p: Vector3, dt: float) -> float:
		var at_once := _fresh or dt <= 0.0
		_fresh = false
		if at_once or _end <= 0.0 or _move != w.moves:
			_begin(w, p)
		_search(w, 1000 if at_once else ceili(dt * 300.0))
		light = _goal if at_once else lerpf(light, _goal, 1.0 - exp(-dt * DIM))
		return light

	func _begin(w: World, p: Vector3) -> void:
		var mu := w.sun_dir.dot(w.up_at(p))
		var h := w.altitude(p)
		_from = p
		_move = w.moves
		_way = 12.0
		_end = 0.0
		if w.field == null or mu < -0.12 or h > 3000.0:
			_goal = 1.0
			return
		_end = clampf((w.field.top - h) / maxf(mu, 0.1), _way * 1.5, 9000.0)
		_grow = maxf(pow(_end / _way, 1.0 / 48.0) - 1.0, 0.15)
		_full = -5000.0
		_none = -5001.0

	func _search(w: World, most: int) -> void:
		for i in most:
			if _end <= 0.0:
				return
			var q := _from + w.sun_dir * _way
			var below := w.altitude(q) - w.ground_height(q)
			_full = maxf(_full, 0.5 * PENUMBRA * _way - below)
			_none = maxf(_none, -0.5 * PENUMBRA * _way - below)
			if _way >= _end or _none >= 0.0:
				_goal = clampf(_none / (_none - _full), 0.0, 1.0)
				_end = 0.0
			_way = minf(_way + maxf(_way * _grow, below * 0.6), _end)

	## It is somewhere else now.
	func cut() -> void:
		_fresh = true

	## It is where another one is.
	func join(o: Spot) -> void:
		light = o.light
		_goal = o._goal
		_end = 0.0
		_fresh = false

var sol := SolarSystem.new()
var ref: SolarSystem.Body
var frame := PackedFloat64Array([1, 0, 0, 0, 1, 0, 0, 0, 1])   ## render axes in body coordinates
var origin_alt := 0.0                      ## altitude of the render origin
var moves := 0                             ## how often render space has moved
var field: HeightField
var air: Air
var station_light := 0.0
var terrain_visible := false
var camera_alt := 0.0
var camera_ground := 0.0                   ## height of the ground under the camera, or of the cloud tops
var veil := 0.0                            ## how high closed clouds are here. 0: there are none
var above := false                         ## the camera is over them
var mist := 0.0                            ## 0..1: the camera is inside a cloud
var bank_light := Vector3.ZERO
var front := DustFront.new()
var gust := 0.0                         ## weather at the camera, also heard in the wind
var dust := 0.0                            ## share of dust in what one sees in the distance, near the ground of a dusty world
var sun_dir := Vector3.UP
var sun_visible := 1.0                     ## at the camera, 0..1: hidden by terrain or a planet
var sun_color := Vector3.ONE               ## at the camera, after the air
var sky_light := Vector3.ZERO
var bounced := Vector3.ZERO                ## light that comes back from the ground below the camera
var exposure := 1.0
var exposure_bias := 1.0

var clip: Clipmap
var terrain_mat: ShaderMaterial
var stone_mat: ShaderMaterial          ## what stands out of the ground, painted like it, or null: Scatter and Site use it
var rock_mat: ShaderMaterial           ## loose stones
var _stones_of := ""
var _site: Site
var sky: Celestial
var dome: MeshInstance3D
var clouds: CloudLayer
var cumulus: CloudField
var sunmap: SunMap
var sun_light: DirectionalLight3D
var env: Environment
var quality: Dictionary = {}

var _fields: Dictionary = {}               # id -> HeightField, kept for the session
var _loading := ""
var _loader: Thread
var _ground_off := Vector2.ZERO
var _airs: Dictionary = {}
var _eye := Spot.new()                     # what the hills leave of the sun at the camera
var _open := 1.0                           # what night and other worlds leave of it there
var _strength := 1.0                       # of the sun, at this distance from it
var _tint := Vector3.ONE                   # its colour, after the air
var _cut := true

func _ready() -> void:
	sky = Celestial.new()
	sky.name = "Sky"
	add_child(sky)
	sky.setup(sol)
	dome = MeshInstance3D.new()
	dome.name = "Air"
	dome.mesh = _dome_mesh(72, 44)
	var dm := ShaderMaterial.new()
	dm.shader = load("res://shaders/sky_dome.gdshader")
	dm.render_priority = -50
	dome.material_override = dm
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dome.custom_aabb = AABB(Vector3(-1e7, -1e7, -1e7), Vector3(2e7, 2e7, 2e7))
	add_child(dome)
	clouds = CloudLayer.new()
	add_child(clouds)
	cumulus = CloudField.new()
	add_child(cumulus)
	sunmap = SunMap.new()
	add_child(sunmap)
	rebased.connect(func(_xf: Transform3D) -> void:
		moves += 1
		cumulus.rebase()
		sunmap.rebase())
	sun_light = DirectionalLight3D.new()
	sun_light.name = "SunLight"
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun_light.directional_shadow_max_distance = 170.0
	sun_light.directional_shadow_split_1 = 0.11            # and as CameraRig wants it later
	sun_light.shadow_bias = 0.06
	sun_light.shadow_normal_bias = 3.4
	sun_light.shadow_blur = 0.45
	if Quality.plain_shadows:
		sun_light.light_cull_mask &= ~(1 << 31)    # no layer, but a sign for the shader: tools/patch_engine.py
	add_child(sun_light)
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_agx_white = 6.0
	env.tonemap_agx_contrast = 1.24
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.08
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.0
	env.glow_hdr_scale = 1.6
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	we.environment = env
	add_child(we)

func _exit_tree() -> void:
	if _loader:
		_loader.wait_to_finish()
		_loader = null

# ---------------------------------------------------------------- coordinates

## Render position -> body-fixed position from the centre of the reference world.
func to_body(p: Vector3) -> PackedFloat64Array:
	return D3.xform(frame, PackedFloat64Array([p.x, p.y + ref.radius + origin_alt, p.z]))

func from_body(bp: PackedFloat64Array) -> Vector3:
	var v := D3.xform_inv(frame, bp)
	return Vector3(v[0], v[1] - ref.radius - origin_alt, v[2])

func dir_at(p: Vector3) -> PackedFloat64Array:
	return D3.normalized(to_body(p))

func up_at(p: Vector3) -> Vector3:
	var y := float(p.y) + ref.radius + origin_alt
	return Vector3(p.x, y, p.z).normalized()

func altitude(p: Vector3) -> float:
	var y := float(p.y) + ref.radius + origin_alt
	return sqrt(float(p.x) * p.x + y * y + float(p.z) * p.z) - ref.radius

func center() -> Vector3:
	return Vector3(0, -(ref.radius + origin_alt), 0)

## Height of solid ground (or the sea floor) above the datum below p.
func ground_height(p: Vector3) -> float:
	if field == null:
		return 0.0
	var d := dir_at(p)
	return field.height(d[0], d[1], d[2])

## Is there anything under p that carries? Over the giants only a deck does, and only from above: from p, or from where
## the one is who looks at it.
func firm(p: Vector3, eye := Vector3.INF) -> bool:
	if field == null:
		return false
	if not field.gas:
		return true
	var d := dir_at(p)
	return field.firm(d[0], d[1], d[2]) and altitude(p if eye == Vector3.INF else eye) > field.height(d[0], d[1], d[2]) - 3.0

## Like ground_height, but the sea surface counts.
func surface_height(p: Vector3) -> float:
	var h := ground_height(p)
	return maxf(h, 0.0) if field and field.sea else h

## How high the thing at p stands that neither the ship nor the view can pass. The clouds of the giants are none.
func barrier(p: Vector3, eye := Vector3.INF) -> float:
	return surface_height(p) if field and firm(p, eye) else -1.0e6

func surface_point(p: Vector3, above := 0.0) -> Vector3:
	var d := dir_at(p)
	var h := field.height(d[0], d[1], d[2]) if field else 0.0
	if field and field.sea:
		h = maxf(h, 0.0)
	return from_body(D3.mul(d, ref.radius + h + above))

func surface_normal(p: Vector3, e := 1.5) -> Vector3:
	var up := up_at(p)
	var t := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var b := up.cross(t)
	var h0 := surface_height(p + t * e) - surface_height(p - t * e)
	var h1 := surface_height(p + b * e) - surface_height(p - b * e)
	return (up * (2.0 * e) - t * h0 - b * h1).normalized()

func place(lon: float, lat: float, above := 0.0) -> Vector3:
	var d := SolarSystem.dir_from_lonlat(ref, lon, lat)
	var h := field.height(d[0], d[1], d[2]) if field else 0.0
	if field and field.sea:
		h = maxf(h, 0.0)
	return from_body(D3.mul(d, ref.radius + h + above))

func lonlat(p: Vector3) -> Vector2:
	return SolarSystem.lonlat_from_dir(ref, dir_at(p))

func north_at(p: Vector3) -> Vector3:
	var pole := Vector3(frame[1], frame[4], frame[7])
	var up := up_at(p)
	var n := pole - up * pole.dot(up)
	return n.normalized() if n.length() > 1e-4 else Vector3.FORWARD

## Doubles: vector from a render position to a body's centre, in render axes.
func body_offset(b: SolarSystem.Body, p: Vector3) -> PackedFloat64Array:
	var here := to_body(p)
	if b == ref:
		var c := D3.xform_inv(frame, here)
		return PackedFloat64Array([-c[0], -c[1], -c[2]])
	var rel := D3.xform_inv(ref.frame, D3.sub(b.pos, ref.pos))
	return D3.xform_inv(frame, D3.sub(rel, here))

func body_distance(id: String, p: Vector3) -> float:
	var b := sol.get_body(id)
	return D3.length(body_offset(b, p)) - b.radius

## Distance to the closest surface other than the current world's.
func nearest_other(p: Vector3) -> float:
	var best := INF
	for id in sol.order:
		var b := sol.get_body(id)
		if b != ref:
			best = minf(best, D3.length(body_offset(b, p)) - b.radius * (4.0 if id == "sun" else 1.0))
	return maxf(best, 1.0)

## Direction fixed to a body -> render space.
func body_dir_to_render(b: SolarSystem.Body, d: PackedFloat64Array) -> Vector3:
	if b == ref:
		return D3.to3(D3.xform_inv(frame, d))
	return inertial_to_render(D3.xform(b.frame, d))

func inertial_to_render(d: PackedFloat64Array) -> Vector3:
	return D3.to3(D3.xform_inv(frame, D3.xform_inv(ref.frame, d)))

func body_basis(b: SolarSystem.Body) -> Basis:
	var f := b.frame
	return Basis(
		inertial_to_render(PackedFloat64Array([f[0], f[1], f[2]])),
		inertial_to_render(PackedFloat64Array([f[3], f[4], f[5]])),
		inertial_to_render(PackedFloat64Array([f[6], f[7], f[8]])))

func sun_dir_at(b: SolarSystem.Body) -> Vector3:
	return inertial_to_render(D3.normalized(D3.mul(b.pos, -1.0)))

## Sunlight fades far more gently than 1/d^2 here: eyes and cameras adapt.
func sun_strength(b: SolarSystem.Body) -> float:
	var au := D3.length(b.pos) / (SolarSystem.AU_KM * SolarSystem.KM)
	return PI * 1.15 * pow(maxf(au, 0.3), -0.16)

# ---------------------------------------------------------------- frames

## The next picture shows another place: light and exposure do not pass over into it, they are there at once.
func cut() -> void:
	_cut = true
	_eye.cut()

## Puts the player on a world. p becomes the new render origin.
func enter(id: String, lon: float, lat: float, alt: float) -> void:
	cut()
	ref = sol.get_body(id)
	frame = D3.tangent_frame(SolarSystem.dir_from_lonlat(ref, lon, lat))
	origin_alt = alt
	camera_alt = alt          # until the next picture; the old one belongs to another place
	_ground_off = Vector2.ZERO
	_use_body()

## Moves the render origin to p, keeping everything else where it is.
func rebase(p: Vector3) -> Transform3D:
	var bp := to_body(p)
	var r := D3.length(bp)
	var up := D3.mul(bp, 1.0 / r)
	var nf := _transport(frame, up)
	var q := _relative(nf, frame)
	if r - ref.radius > 1500.0:
		_ground_off = Vector2.ZERO
	else:
		_ground_off += Vector2(p.x, p.z)
	frame = nf
	origin_alt = r - ref.radius
	var xf := Transform3D(q, q * -p)
	if clip:
		clip.invalidate()
	rebased.emit(xf)
	return xf

## Smallest rotation of the axes that makes Y = up.
static func _transport(f: PackedFloat64Array, up: PackedFloat64Array) -> PackedFloat64Array:
	var e := PackedFloat64Array([f[0], f[1], f[2]])
	var k := D3.dot(e, up)
	e = D3.sub(e, D3.mul(up, k))
	if D3.length(e) < 0.05:
		e = PackedFloat64Array([f[6], f[7], f[8]])
		e = D3.sub(e, D3.mul(up, D3.dot(e, up)))
		var s := D3.normalized(e)
		return D3.frame(D3.cross(up, s), up, s)
	e = D3.normalized(e)
	return D3.frame(e, up, D3.cross(e, up))

## Rotation taking coordinates in frame b to coordinates in frame a (both given in one parent).
static func _relative(a: PackedFloat64Array, b: PackedFloat64Array) -> Basis:
	var x := D3.xform_inv(a, PackedFloat64Array([b[0], b[1], b[2]]))
	var y := D3.xform_inv(a, PackedFloat64Array([b[3], b[4], b[5]]))
	var z := D3.xform_inv(a, PackedFloat64Array([b[6], b[7], b[8]]))
	return Basis(D3.to3(x), D3.to3(y), D3.to3(z)).orthonormalized()

## Teleports the origin by a displacement too large for 32 bits (cruise flight).
func shift_origin(p: Vector3, dir: Vector3, dist: float) -> Transform3D:
	var bp := to_body(p)
	var dv := D3.xform(frame, D3.mul(D3.from3(dir), dist))
	bp = D3.add(bp, dv)
	var r := D3.length(bp)
	var nf := _transport(frame, D3.mul(bp, 1.0 / r))
	var q := _relative(nf, frame)
	frame = nf
	origin_alt = r - ref.radius
	_ground_off = Vector2.ZERO
	if clip:
		clip.invalidate()
	var xf := Transform3D(q, q * -p)
	rebased.emit(xf)
	return xf

## The world whose surface is nearest becomes the reference.
func update_reference(p: Vector3) -> void:
	var best := ref
	var best_d := maxf(altitude(p), 1.0) * 0.88
	for id in sol.order:
		var b := sol.get_body(id)
		if b == ref or id == "sun":
			continue
		var d := D3.length(body_offset(b, p)) - b.radius
		if d < best_d:
			best_d = d
			best = b
	if best != ref:
		_switch(best, p)

func _switch(b: SolarSystem.Body, p: Vector3) -> void:
	var inertial := D3.add(ref.pos, D3.xform(ref.frame, to_body(p)))
	# current render axes in inertial space
	var ax := PackedFloat64Array()
	for i in 3:
		ax.append_array(D3.xform(ref.frame, PackedFloat64Array([frame[i * 3], frame[i * 3 + 1], frame[i * 3 + 2]])))
	var old_axes := ax
	ref = b
	var bp := D3.xform_inv(b.frame, D3.sub(inertial, b.pos))
	var r := D3.length(bp)
	# the same axes in the new body's coordinates, then tilt Y onto the new vertical
	var f := PackedFloat64Array()
	for i in 3:
		f.append_array(D3.xform_inv(b.frame, PackedFloat64Array([old_axes[i * 3], old_axes[i * 3 + 1], old_axes[i * 3 + 2]])))
	var nf := _transport(f, D3.mul(bp, 1.0 / r))
	var q := _relative(nf, f)
	frame = nf
	origin_alt = r - b.radius
	_ground_off = Vector2.ZERO
	_use_body()
	rebased.emit(Transform3D(q, q * -p))
	reference_changed.emit(b.id)

## High up, the frame stops turning with the ground: the planet rolls by underneath instead of
## dragging the ship along. Rotating the anchor about the pole moves nothing in render space.
func _slip(dt: float) -> void:
	if ref == null or ref.spin_rate == 0.0:
		return
	var k := smoothstep(SLIP_START, SLIP_END, camera_alt / ref.radius)
	if k <= 0.0:
		return
	var a := -ref.spin_rate * k * dt
	var c := cos(a)
	var sn := sin(a)
	for i in 3:
		var x := frame[i * 3]
		var z := frame[i * 3 + 2]
		frame[i * 3] = c * x + sn * z
		frame[i * 3 + 2] = -sn * x + c * z

# ---------------------------------------------------------------- loading

func _use_body() -> void:
	veil = VEIL.get(ref.id, 0.0)
	above = veil > 0.0 and camera_alt > veil
	_use_air()
	field = _fields.get(ref.id)
	if field:
		_bind_field()
	elif clip:
		clip.hide_all()
		terrain_visible = false
	for id: String in sky.globes:
		if id != ref.id:
			sky.set_detail(id, false)

## Above closed clouds there is another air than below. They are as thick as milk, so nobody sees the change.
func _use_air() -> void:
	air = _air_of(above)
	if air:
		air.apply_globals()
	else:
		RenderingServer.global_shader_parameter_set("sh_atm_top", 0.0)
		RenderingServer.global_shader_parameter_set("sh_radius", ref.radius)

func _air_of(top: bool) -> Air:
	var key := ref.id + ("_top" if top else "")
	if Air.has(key) and not _airs.has(key):
		_airs[key] = Air.load_body(ref, top)
	return _airs.get(key)

## True once the ground of the reference world can be touched, or if it has none.
func ground_ready() -> bool:
	return field != null or not HeightField.exists(ref.id)

func ensure_loaded_blocking() -> void:
	if not ground_ready():
		if _loading != "" and _loading != ref.id:
			_loaded()
		_load_async(ref)
		_loaded()
	sky.set_detail(ref.id, true)

## Reads a world in the background. A thread of its own, not a job for the worker pool: load() inside
## a pool job leaves the engine (4.7.2) with loads that run a second time, on memory already freed.
func _load_async(b: SolarSystem.Body) -> void:
	if _loading != "" or _fields.has(b.id):
		return
	_loading = b.id
	var pictures := paints(b.id)
	_loader = Thread.new()
	_loader.start(func() -> HeightField:
		var f := HeightField.load_body(b)
		for p in pictures:
			f.paints.append(load(p))
		_loaded.call_deferred(b.id)
		return f, Thread.PRIORITY_LOW)

## The pictures the ground of a world is painted with: some 25 MB. _bind_field() finds them in memory.
static func paints(id: String) -> PackedStringArray:
	var all: Array = ["ground.jpg", "albedo.webp", "albedo.jpg", "normal.jpg", "clouds.jpg", "night.jpg", "ring.png"].map(func(f: String) -> String: return "planets/%s/%s" % [id, f])
	var s: Dictionary = Db.table("terrain")[id]
	for t: String in s["tiles"]:
		all.append("tiles/%s.png" % t)
	for g: String in s.get("ground", []):
		all.append_array(["ground/%s_c.webp" % g, "ground/%s_n.webp" % g])
	all.append("sites/%s.png" % id)
	var out := PackedStringArray()
	for f: String in all:
		if ResourceLoader.exists("res://assets/" + f):
			out.append("res://assets/" + f)
	return out

## Takes over what the loader has read, waiting for it if need be.
func _loaded(which := "") -> void:
	if _loader == null or (which != "" and which != _loading):
		return
	var f: HeightField = _loader.wait_to_finish()
	var id := _loading
	_loader = null
	_loading = ""
	# keep at most two worlds in memory
	for k: String in _fields.keys():
		if k != ref.id and _fields.size() > 1:
			_fields.erase(k)
	_fields[id] = f
	if ref.id == id:
		field = f
		_bind_field()
		if which != "":                  # whoever waited for it knows already
			surface_ready.emit(id)

func _bind_field() -> void:
	var s := field.style
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain_%s.gdshader" % ("gas" if field.gas else "earth" if ref.id == "earth" else "rock"))
	field.apply_to(mat)
	var alb := Celestial._tex(ref.id, ["ground.jpg", "albedo.webp", "albedo.jpg"])       # where clouds hide it, the globe has another
	mat.set_shader_parameter("tex_albedo", alb)
	mat.set_shader_parameter("tex_normal", Celestial._tex(ref.id, ["normal.jpg"]))
	for i in 3:
		mat.set_shader_parameter(["tile0_m", "tile1_m", "tileb_m"][i], load("res://assets/tiles/%s.png" % s["tiles"][i]))
	if field.gas:
		_paint_clouds(mat, s)
	else:
		_paint_ground(mat, s)
	mat.set_shader_parameter("bounce", s.get("bounce", 0.02))
	mat.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	mat.set_shader_parameter("haze_steps", int(quality.get("haze_steps", 6)))
	mat.set_shader_parameter("shadow_steps", int(quality.get("terrain_shadow_steps", 6)))
	terrain_mat = mat
	_lay_paint()
	_paint_stones(alb, s)
	if clip == null:
		clip = Clipmap.new()
		clip.name = "Terrain"
		add_child(clip)
		clip.setup(int(quality.get("terrain_quads", 96)))
	clip.set_body(mat, ref.radius, field.bounds())
	sunmap.setup(field, int(quality.get("shade_pixels", 64)))
	sky.set_detail(ref.id, true)

func _paint_clouds(mat: ShaderMaterial, s: Dictionary) -> void:
	for k: String in ["tint_hi", "tint_lo"]:
		mat.set_shader_parameter(k, Vector3(s[k][0], s[k][1], s[k][2]))
	for k: String in ["fresh", "combed", "tall"]:
		mat.set_shader_parameter(k, s[k])
	if ref.ring.y > 0.0:
		mat.set_shader_parameter("ring", Vector4(ref.ring.x / ref.radius, ref.ring.y / ref.radius, 1.0, 0.0))
		mat.set_shader_parameter("ring_tex", load("res://assets/planets/%s/ring.png" % ref.id))

func _paint_ground(mat: ShaderMaterial, s: Dictionary) -> void:
	for i in 3:
		var g: String = s["ground"][i]
		var k: String = ["ga", "gb", "gc"][i]
		mat.set_shader_parameter(k + "_c", load("res://assets/ground/%s_c.webp" % g))
		mat.set_shader_parameter(k + "_n", load("res://assets/ground/%s_n.webp" % g))
		var t: Array = s[["tint_a", "tint_b", "tint_c"][i]]
		mat.set_shader_parameter(["tint_a", "tint_b", "tint_c"][i], Color(t[0], t[1], t[2]))
	var gs: Array = s["size"]
	mat.set_shader_parameter("g_size", Vector3(gs[0], gs[1], gs[2]))
	var bl: Array = s["blend"]
	mat.set_shader_parameter("blend_k", Vector4(bl[0], bl[1], bl[2], bl[3]))
	mat.set_shader_parameter("detail_strength", s["detail"])
	mat.set_shader_parameter("lunar", s["lunar"])
	mat.set_shader_parameter("ground_sat", s.get("sat", 0.8))
	mat.set_shader_parameter("rough_scale", s.get("rough", 1.0))
	mat.set_shader_parameter("gloss", s.get("gloss", 0.0))
	var mi: Dictionary = s.get("mineral", {})
	if not mi.is_empty():
		mat.set_shader_parameter("mineral_hi", Vector3(mi["hi"][0], mi["hi"][1], mi["hi"][2]))
		mat.set_shader_parameter("mineral_lo", Vector3(mi["lo"][0], mi["lo"][1], mi["lo"][2]))
		mat.set_shader_parameter("mineral_k", Vector4(mi["k"][0], mi["k"][1], mi["k"][2], mi["k"][3]))
	Celestial.apply_grade(mat, ref.id)
	if ref.id == "earth":
		mat.set_shader_parameter("tex_clouds", load("res://assets/planets/earth/clouds.jpg"))
		mat.set_shader_parameter("tex_night", load("res://assets/planets/earth/night.jpg"))

## Rocks have their colour from the land they lie on.
func _paint_stones(land: Texture, s: Dictionary) -> void:
	if _stones_of == ref.id:                        # another graphics level: whoever has them can keep them
		return
	_stones_of = ref.id
	stone_mat = null
	rock_mat = null
	var all := Db.table("scatter")
	if field.gas or not all.has(ref.id):
		return
	var d: Dictionary = all[ref.id]
	var v3 := func(a: Array) -> Vector3: return Vector3(a[0], a[1], a[2])
	rock_mat = ShaderMaterial.new()
	rock_mat.shader = load("res://shaders/rock.gdshader")
	rock_mat.set_shader_parameter("tex_c", load("res://assets/scatter/rocks_c.png"))
	rock_mat.set_shader_parameter("tex_n", load("res://assets/scatter/rocks_n.png"))
	rock_mat.set_shader_parameter("tint", v3.call(d["tint"]) / 0.22)
	rock_mat.set_shader_parameter("dust", d["dust"])
	rock_mat.set_shader_parameter("dust_color", dust_color() * 0.62)
	rock_mat.set_shader_parameter("rough_scale", d.get("rough", 1.0))
	rock_mat.set_shader_parameter("local", d.get("local", 0.0))
	var both: Array[ShaderMaterial] = [rock_mat]
	if d.has("stone"):
		var k: Dictionary = d["stone"]
		stone_mat = ShaderMaterial.new()
		stone_mat.shader = load("res://shaders/outcrop.gdshader")
		_paint_ground(stone_mat, s)
		for q: String in ["a", "b", "k"]:
			stone_mat.set_shader_parameter("stone_" + q, Vector4(k[q][0], k[q][1], k[q][2], k[q][3]))
		stone_mat.set_shader_parameter("stone_grain", k.get("grain", 1.0))
		both.append(stone_mat)
	for m in both:
		m.set_shader_parameter("tex_albedo", land)
		m.set_shader_parameter("anchor", D3.frame_basis(frame))
		Celestial.apply_grade(m, ref.id)
		var mi: Dictionary = s.get("mineral", {})
		if not mi.is_empty():
			m.set_shader_parameter("mineral_hi", v3.call(mi["hi"]))
			m.set_shader_parameter("mineral_lo", v3.call(mi["lo"]))

## What lies on the ground around a landing site: a picture (tools/pipeline/sitemaps.py) that stays where the site is.
func paint_site(s: Site) -> void:
	_site = s
	_lay_paint()

func _lay_paint() -> void:
	if terrain_mat == null or field == null or field.gas:
		return
	var here := is_instance_valid(_site) and _site.body_id == ref.id and _site.data.has("paint")
	terrain_mat.set_shader_parameter("site_k", Vector4.ZERO)
	if not here:
		return
	var p: Dictionary = _site.data["paint"]
	for k: String in ["a", "b"]:
		terrain_mat.set_shader_parameter("site_" + k, Vector4(p[k][0], p[k][1], p[k][2], p[k][3]))
	terrain_mat.set_shader_parameter("site_sheen", Vector2(p["a"][4], p["b"][4]))
	terrain_mat.set_shader_parameter("site_map", load("res://assets/sites/%s.png" % ref.id))
	terrain_mat.set_shader_parameter("site_xf", _site.transform.affine_inverse())
	terrain_mat.set_shader_parameter("site_k", Vector4(1.0 / float(p["size"]), D3.length(_site.bp), p["at"][0], p["at"][1]))

func rebuild_terrain() -> void:
	if clip:
		clip.queue_free()
		clip = null
	if field:
		_bind_field()

func refresh_flats() -> void:
	if field and terrain_mat:
		field.apply_flats(terrain_mat)
		sunmap.apply_flats(field)

# ---------------------------------------------------------------- per frame

func advance(dt: float) -> void:
	sol.advance(dt)
	_slip(dt)

## Call once per frame after the camera has moved.
func update_view(cam: Vector3, dt: float, look := Vector3.ZERO) -> void:
	camera_alt = altitude(cam)
	if veil > 0.0 and above != (camera_alt > veil):
		above = not above
		_use_air()
	sun_dir = sun_dir_at(ref)
	var up := up_at(cam)
	var mu := sun_dir.dot(up)
	camera_ground = _under(cam) if field and camera_alt < 20000.0 else 0.0
	var over := maxf(camera_alt - camera_ground, 0.3)
	if HeightField.exists(ref.id) and field == null and camera_alt < ref.radius * LOAD_RANGE:
		_load_async(ref)
	terrain_visible = field != null and camera_alt < ref.radius * TERRAIN_RANGE and not above
	var near: Dictionary = field.style if field and not above else {}      # what is said of the ground counts only where one sees it
	front.update(self, cam, over)
	# ---- light at the camera
	if _cut:
		_cut = false
		dt = 0.0
	var soon := 1.0 - exp(-dt * DIM) if dt > 0.0 else 1.0
	_strength = lerpf(_strength, sun_strength(ref), soon)
	var e0 := _strength
	var dip := acos(minf(ref.radius / (ref.radius + maxf(camera_alt, 0.0)), 1.0))      # of the horizon
	var night := smoothstep(-0.006, 0.006, mu + sin(dip))
	var eclipse := _eclipse()
	_open = lerpf(_open, night * eclipse, soon)
	sun_visible = _open * lerpf(_eye.tick(self, cam, dt), 1.0, _sunk())
	if air:
		sun_color = air.sun_transmittance(camera_alt, mu)
		sky_light = air.sky_irradiance(camera_alt, mu)
	else:
		sun_color = Vector3.ONE
		sky_light = Vector3.ZERO
	# eye adaptation: brighten towards night, never fully
	var level := maxf(sun_color.x * 0.3 + sun_color.y * 0.6 + sun_color.z * 0.1, 0.0) * smoothstep(-0.05, 0.35, mu) * lerpf(0.5, 1.0, sun_visible)
	level += (sky_light.x + sky_light.y + sky_light.z) * 1.3
	if air == null or camera_alt > air.top:
		# out here everything the sun reaches is bright. Only down on the night side there is nothing of it to be seen
		level = maxf(level, lerpf(0.85, 0.05, (1.0 - night) * smoothstep(0.05, 0.005, camera_alt / ref.radius)))
	var key := lerpf(float(near.get("key", 1.3)), 1.3, smoothstep(0.02, 0.6, camera_alt / ref.radius))
	var target := clampf(key / pow(maxf(level, 0.004) + 0.02, 0.42), 0.6, 9.0)
	# looking into a low sun the eye closes a little, and the colours around it come out; where dust makes the sky around
	# the sun glow, it does so however high the sun stands
	if air and camera_alt < air.top:
		var glow := maxf(smoothstep(0.40, 0.10, mu), float(near.get("aureole", 0.0)))
		target *= lerpf(1.0, GLARE, pow(maxf(look.dot(sun_dir), 0.0), 6.0) * smoothstep(-0.12, -0.02, mu) * glow)
	exposure = lerpf(exposure, target, 1.0 - exp(-dt * 1.6)) if dt > 0.0 else target
	var ex := exposure * exposure_bias
	RenderingServer.global_shader_parameter_set("sh_sun_dir", sun_dir)
	RenderingServer.global_shader_parameter_set("sh_sun_e", Vector3.ONE * e0 * ex)
	RenderingServer.global_shader_parameter_set("sh_center", center())
	RenderingServer.global_shader_parameter_set("sh_up", up)
	RenderingServer.global_shader_parameter_set("sh_time", fmod(sol.time, 3600.0))
	var b := Basis(inertial_to_render(D3.v(1, 0, 0)), inertial_to_render(D3.v(0, 1, 0)), inertial_to_render(D3.v(0, 0, 1)))
	RenderingServer.global_shader_parameter_set("sh_inertial", Projection(Transform3D(b, Vector3.ZERO)))
	var amb := sky_light * e0 * ex
	var gc := ground_color()
	var gnd := (sun_color * maxf(mu, 0.0) * sun_visible + sky_light + _planet_shine(up, e0 * ex)) * gc * e0 * ex
	var murk := _fill_mist(mu, e0 * ex) * PI               # in a cloud the light comes from everywhere
	# Deck floodlights share the existing irradiance calculation, including in eclipse.
	var fill := Vector3(0.60, 0.76, 1.0) * station_light
	RenderingServer.global_shader_parameter_set("sh_amb_sky", amb.lerp(murk, mist) + Vector3.ONE * 0.012 * ex + fill)
	bounced = gnd.lerp(murk * 0.7, mist)
	RenderingServer.global_shader_parameter_set("sh_amb_ground", bounced + fill * 0.5)
	dust = float(near.get("dust", 0.0)) * (1.0 - smoothstep(120.0, 900.0, over))
	gust = 0.0
	if over < 900.0 and field and ref.id in ["mars", "titan"]:
		# Body-space coordinates keep the drifting fronts continuous across a rebase.
		var bp := to_body(cam)
		var phase := sol.time * 0.19 + (bp[0] + bp[2] * 0.45) * 0.008
		gust = (0.54 + 0.31 * sin(phase) + 0.15 * sin(phase * 2.3)) * (1.0 - smoothstep(80.0, 900.0, over))
		dust = clampf(dust * (0.82 + gust * 0.32) + gust * 0.075, 0.0, 0.65)
	if front.intensity > 0.0:
		gust = lerpf(gust, 1.65, front.intensity)
		dust = lerpf(dust, 0.93, front.intensity)
	if front.active:
		bank_light = (sun_color * maxf(mu, 0.0) * sun_visible * 0.6 + sky_light + STARLIGHT) * dust_color() * (1.9 * e0 * ex / PI)
	var hung := (sun_color * maxf(mu, 0.0) * sun_visible * 0.5 + sky_light) * dust_color() * 1.7 * (e0 * ex / PI) if dust > 0.0 else Vector3.ZERO
	RenderingServer.global_shader_parameter_set("sh_dust", Vector4(hung.x, hung.y, hung.z, dust))
	RenderingServer.global_shader_parameter_set("sh_ground_k", 1.0 - smoothstep(0.02, 1.2, camera_alt / ref.radius))
	_tint = _tint.lerp(sun_color, soon)
	var m := maxf(_tint.x, maxf(_tint.y, maxf(_tint.z, 1e-4)))
	sun_light.light_color = Color(_tint.x / m, _tint.y / m, _tint.z / m).linear_to_srgb()
	# the exposure is set for the ground; on dark worlds a white hull must not burn out with it
	# hills and clouds are not in it: every thing finds out for itself whether it stands in their shade
	sun_light.light_energy = minf(m * e0 * ex / PI, 2.05) * _open * (1.0 - 0.55 * front.intensity)
	# The ground takes its sunlight through this lamp, too. So it burns as long as any ground in view has some, not only
	# while the camera has, which may be in the shade itself or behind the edge of the night.
	sun_light.visible = sun_light.light_energy > 0.002 or asin(clampf(mu, -1.0, 1.0)) > -dip - 0.06
	sun_light.shadow_blur = 0.6 if air else 0.35            # wider edges come out as a pattern of dots
	# Each half of the shadow map has twice as many points across as down, and a low sun draws them out along the ground.
	# So the lamp lies on its side, with the many points along that way, or long shadows have edges like a saw
	var side := sun_dir.cross(Vector3.UP) if absf(sun_dir.y) < 0.99 else Vector3.RIGHT
	sun_light.basis = Basis.looking_at(-sun_dir, side)
	# ---- terrain
	if clip:
		if terrain_visible:
			var k := ref.radius / (cam.y + ref.radius + origin_alt)
			var eye := Vector2(cam.x, cam.z) * k
			var turned := D3.frame_basis(frame)
			terrain_mat.set_shader_parameter("anchor", turned)
			if rock_mat:
				rock_mat.set_shader_parameter("anchor", turned)
			if stone_mat:
				stone_mat.set_shader_parameter("anchor", turned)
			terrain_mat.set_shader_parameter("anchor_alt", origin_alt)
			terrain_mat.set_shader_parameter("eye_plane", eye)
			terrain_mat.set_shader_parameter("eye_height", over)
			terrain_mat.set_shader_parameter("ground_xf", Vector4(1, 0, _ground_off.x, _ground_off.y))
			terrain_mat.set_shader_parameter("sun_share", eclipse)
			if ref.id == "earth":
				terrain_mat.set_shader_parameter("tex_shadow", cumulus.shadow_tex)
				terrain_mat.set_shader_parameter("shadow_at", Vector4(cumulus.shadow_at.x, cumulus.shadow_at.z, 1.0 / CloudField.MAP_SIZE, cumulus.weight))
			clip.update(eye, over, camera_alt, origin_alt)
		else:
			clip.hide_all()
	cumulus.update(self, cam, dt)
	clouds.update(self, cam)
	sunmap.update(self, cam, dt)
	# ---- sky
	dome.visible = air != null and camera_alt < ref.radius * 30.0
	var dm := dome.material_override as ShaderMaterial
	dm.set_shader_parameter("overlap", 0.12 if terrain_visible else 0.004)
	if dome.visible:
		dm.set_shader_parameter("drop", _basin(cam, dt))
	RenderingServer.global_shader_parameter_set("sh_haze", float(near.get("haze", 0.5 if field else 1.0)))
	var sky_lum := (sky_light.x + sky_light.y + sky_light.z) * ex
	var dark := clampf(1.0 - sky_lum * 7.0, 0.0, 1.0)
	sky.stars.visible = dark > 0.01
	sky.milky.visible = dark > 0.01
	sky.stars_mat.set_shader_parameter("gain", dark * dark * 0.95)
	sky.stars_mat.set_shader_parameter("twinkle", clampf(air.density(camera_alt), 0.0, 1.0) if air else 0.0)
	sky.milky_mat.set_shader_parameter("gain", dark * dark * 0.20)
	var au := D3.length(ref.pos) / (SolarSystem.AU_KM * SolarSystem.KM)
	var sun_ang := sol.get_body("sun").radius / D3.length(ref.pos)
	sky.sun_mat.set_shader_parameter("ang_radius", maxf(sun_ang, 0.0016) * 1.5)
	var clear := exp(-mist * mist * THICK * 3000.0) if veil == 0.0 or above else 0.0       # the sun is a picture behind all clouds
	sky.sun_mat.set_shader_parameter("color", (sun_color if air else Vector3.ONE) * minf(1.0, 1.25 / sqrt(maxf(au, 0.3))) * clear)
	sky.sun_mat.set_shader_parameter("glare", sun_visible * clear)
	sky.visible = clear > 0.02                   # in the thick of a cloud there is no sky, not even below the horizon
	# an eye used to the night would see nothing but white where a planet stands in the sun
	sky.update(self, cam, minf(ex, key / pow(0.87, 0.42) * exposure_bias))

## The height of the ground at the camera, or of the cloud tops: there a floor that floats over them does not count.
func _under(p: Vector3) -> float:
	if not field.gas:
		return surface_height(p)
	var d := dir_at(p)
	return field.height(d[0], d[1], d[2], false)

## The night is never quite dark: the brightest world in the sky lights it, and the stars. Not by its real strength, eyes
## get used to little light, but by its size, its phase and its height over the horizon. The answer is how much of it
## level ground gets, see planet_shine() in terrain.gdshaderinc.
func _planet_shine(up: Vector3, sun: float) -> Vector3:
	var light := STARLIGHT
	var from := up
	var best := 0.0
	for id: String in SHINE:
		var g: Celestial.Globe = sky.globes[id]
		if g.body == ref or g.ang < 0.006:
			continue
		var h := g.dir.dot(up)
		var s := 0.085 * minf(g.ang * 4.0, 1.5) * (0.5 - 0.5 * g.dir.dot(sun_dir)) * smoothstep(-0.02, 0.10, h + g.ang)
		if s > best:
			best = s
			light = STARLIGHT + (SHINE[id] as Vector3) * s
			from = up.lerp((g.dir + up * maxf(0.35 - h, 0.0)).normalized(), s / (s + STARLIGHT.y)).normalized()
	RenderingServer.global_shader_parameter_set("sh_shine", light * sun)
	RenderingServer.global_shader_parameter_set("sh_shine_dir", from)
	return light * (from.dot(up) * 0.75 + 0.25)

## 0..1: the camera is below the cloud tops of a giant. They are drawn like ground, but give no shade like it.
func _sunk() -> float:
	return smoothstep(-30.0, 5.0, camera_ground - camera_alt) if field and field.gas and camera_alt < 9000.0 else 0.0

## Around a camera inside a cloud it is white, or whatever colour its light has there. The answer is how bright.
func _fill_mist(mu: float, sun: float) -> Vector3:
	mist = 0.0
	var light := Vector3.ZERO
	var high := maxf(mu, 0.0)
	if front.intensity > 0.0:
		mist = 0.34 * front.intensity
		light = (sun_color * high * sun_visible * 0.55 + sky_light + STARLIGHT) * dust_color() * 1.9
	elif veil > 0.0:
		var gap := camera_alt - veil
		mist = 1.0 - smoothstep(VEIL_DEEP * 0.2, VEIL_DEEP, absf(gap))
		if mist > 0.0:
			var a := _air_of(true)
			light = (a.sun_transmittance(veil, mu) * maxf(mu, 0.0) * 0.6 + a.sky_irradiance(veil, mu)) * Vector3(1.0, 0.87, 0.64)
			light *= lerpf(0.30, 1.0, smoothstep(-VEIL_DEEP, 30.0, gap))
	elif field and field.gas and camera_alt < 9000.0:
		var deep := camera_ground - camera_alt
		mist = smoothstep(-14.0, 42.0, deep)
		if mist > 0.0:
			# as bright as the tops looked from above, or it would go out like a lamp when the ship dips into them
			var lit := (0.82 * pow(0.6 * high + 0.4, 1.5) + 0.2 * sqrt(high)) * smoothstep(-0.05, 0.15, mu)
			var heads: Array = field.style["tint_hi"]
			var cloud := ground_color().lerp(Vector3(heads[0], heads[1], heads[2]), float(field.style["fresh"]) * 0.8)
			light = (sun_color * lit * sun_visible + sky_light + STARLIGHT) * cloud * exp(-maxf(deep, 0.0) / 800.0)
	elif cumulus.visible and cumulus.inside > 0.01:
		mist = cumulus.inside
		light = sun_color * (0.20 + 0.42 * high) * smoothstep(0.0, 0.1, mu) + sky_light * 0.85
	light *= sun / PI
	RenderingServer.global_shader_parameter_set("sh_mist", Vector4(light.x, light.y, light.z, mist * mist * THICK))
	# the dome of the sky ends at the horizon, and below these clouds there is no ground
	var behind := light * (1.0 - exp(-3000.0 * mist * mist * THICK))
	env.background_color = Color(behind.x, behind.y, behind.z).linear_to_srgb()
	return light

const LOOKS := 24                          ## points around the camera where the ground is measured
var _looks := PackedFloat32Array()
var _look := 0
var _drop := 0.0

## Depth below the datum of the lowest ground in view. The sky has to reach down to it, or a black
## gap opens between the two over basins such as Isidis on Mars.
func _basin(cam: Vector3, dt: float) -> float:
	if field == null or field.sea or camera_alt > air.top:
		_drop = 0.0
		_looks.clear()
		return 0.0
	var fresh := _looks.size() != LOOKS or dt <= 0.0
	_looks.resize(LOOKS)
	var up := up_at(cam)
	var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.8 else Vector3.UP).normalized()
	var far := sqrt(2.0 * ref.radius * (maxf(camera_alt, 0.0) - minf(camera_ground, 0.0) + 40.0))
	for i in (LOOKS if fresh else 1):
		var p := cam + side.rotated(up, TAU * (_look % 8) / 8.0) * far * (0.35 + 0.45 * (_look / 8))
		_looks[_look] = surface_height(p)
		_look = (_look + 1) % LOOKS
	var low := minf(camera_ground, 0.0)
	for h in _looks:
		low = minf(low, h)
	_drop = -low if fresh else lerpf(_drop, -low, 1.0 - exp(-dt * 1.5))
	return _drop

## Average colour of the landscape, for light bounced onto ships and suits.
func ground_color() -> Vector3:
	if above:
		return Vector3(0.80, 0.70, 0.53)
	if field == null:
		return Vector3(0.2, 0.2, 0.2)
	var a: Array = field.style.get("bounce_color", [0.2, 0.2, 0.2])
	return Vector3(a[0], a[1], a[2])

func dust_color() -> Vector3:
	var c := ground_color()
	return c * 0.8 + Vector3.ONE * 0.01

## What hills and mountains leave of the sunlight at a place: 0..1.
func hill_light(p: Vector3) -> float:
	return Spot.new().tick(self, p, 0.0)

## Less than 1 when another world stands before the sun.
func _eclipse() -> float:
	var left := 1.0
	for id: String in sky.globes:
		var g: Celestial.Globe = sky.globes[id]
		if g.body != ref and g.ang > 0.004:
			var edge := asin(minf(g.ang, 1.0))
			left *= smoothstep(edge - 0.004, edge + 0.004, g.dir.angle_to(sun_dir))
	return left

static func _dome_mesh(cols: int, rows: int) -> ArrayMesh:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in rows + 1:
		for i in cols + 1:
			v.append(Vector3(i, j, 0))
			uv.append(Vector2(float(i) / cols, float(j) / rows))
	for j in rows:
		for i in cols:
			var a := j * (cols + 1) + i
			idx.append_array([a, a + 1, a + cols + 2, a, a + cols + 2, a + cols + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m
