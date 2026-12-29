class_name CloudField
extends MultiMeshInstance3D
## Fair-weather cumulus around the camera: a few hundred sprites baked from fractal volumes
## (tools/pipeline/cumulus.py). They live on a grid fixed to the drifting air, so the same clouds
## are there when you fly back. Far away and from orbit the flat CloudLayer takes over.

const BASE := 900.0                       ## every cumulus of an air mass starts at one height
const REACH := 11000.0
const BANK := 5200.0                       ## one bank of clouds, at most, for each square of this size
const LONG := 3000.0                       ## half the length of the biggest
const WIND := 6.0                          ## m/s, west to east
const MAX := 640
const HIGH_START := 4500.0                 ## camera altitude where sprites hand over to the layer
const HIGH_END := 10000.0
const MAP := 72                            ## cloud shadow map, texels per side
const MAP_SIZE := 9000.0                  ## metres across

var mat: ShaderMaterial
var weight := 0.0                          ## 1 near the ground .. 0 high above
var shade := 1.0                           ## sunlight reaching the camera through the clouds
var inside := 0.0                          ## 0..1, how deep the camera is in a cloud
var shadow_tex: ImageTexture
var shadow_at := Vector3.ZERO              ## render-space centre of the shadow map
var density := 1.0
var sky := 1216                            ## which of all possible skies: in this one, on the first morning, nothing hangs over the hangar

var _cov: PackedByteArray
var _buf := PackedFloat32Array()
var _clouds: Array[Dictionary] = []        # p (body frame unit vector, air-fixed), w, alt, var, flip, a
var _key := Vector3i(-9, 0, 0)
var _clock := 0.0
var _sun_clock := 0.0
var _img: PackedByteArray

func _init() -> void:
	name = "Cumulus"
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = q
	multimesh.instance_count = MAX * 2
	multimesh.visible_instance_count = 0
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/cumulus.gdshader")
	mat.render_priority = -38
	mat.set_shader_parameter("tex_a", load("res://assets/sky/cumulus_a.png"))
	mat.set_shader_parameter("tex_b", load("res://assets/sky/cumulus_b.png"))
	mat.set_shader_parameter("reach", REACH)
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	_buf.resize(MAX * 2 * 16)
	_cov = FileAccess.get_file_as_bytes("res://assets/planets/earth/clouds_lo.bin")
	_img.resize(MAP * MAP)
	_img.fill(255)
	shadow_tex = ImageTexture.create_from_image(Image.create_from_data(MAP, MAP, false, Image.FORMAT_L8, _img))

static func _hash(f: int, i: int, j: int, k: int) -> float:
	var x := (i * 73856093) ^ (j * 19349663) ^ (f * 83492791) ^ (k * 49979687)
	x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff
	x = ((x ^ (x >> 16)) * 1103515245) & 0x7fffffff
	return float((x >> 8) & 0xffff) / 65535.0

func _drift(time: float) -> Basis:
	return Basis(Vector3.UP, WIND * time / 127420.0)

## Cloudiness 0..1 from a small copy of NASA's cloud map.
func _coverage(d: Vector3) -> float:
	if _cov.is_empty():
		return 0.4
	var a := d.abs()
	var ax := 0 if a.x >= a.y and a.x >= a.z else (1 if a.y >= a.z else 2)
	var s: float
	var t: float
	if ax == 0:
		s = -signf(d.x) * d.z / a.x
		t = -d.y / a.x
	elif ax == 1:
		s = d.x / a.y
		t = signf(d.y) * d.z / a.y
	else:
		s = signf(d.z) * d.x / a.z
		t = -d.y / a.z
	s = atan(s) * 4.0 / PI
	t = atan(t) * 4.0 / PI
	var n := 64
	var i := clampi(int((s * 0.5 + 0.5) * n), 0, n - 1)
	var j := clampi(int((t * 0.5 + 0.5) * n), 0, n - 1)
	return _cov[((ax * 2 + (1 if d[ax] < 0.0 else 0)) * n + j) * n + i] / 255.0

const _N: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
const _U: Array[Vector3] = [Vector3.BACK, Vector3.BACK, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT]
const _V: Array[Vector3] = [Vector3.UP, Vector3.UP, Vector3.BACK, Vector3.BACK, Vector3.UP, Vector3.UP]

## Collects the clouds within reach of the (air-fixed) direction d. They stand in banks: a tall one in the middle, lower
## ones around it and shreds at the rim, all on one base, and between the banks the sky is open but for a few strays.
func _gather(d: Vector3, radius: float, drift: Basis) -> void:
	_clouds.clear()
	var n := int(radius * PI * 0.5 / BANK)
	var lim := cos(REACH / radius)
	var far := cos((REACH + LONG) / radius)
	var span := ceili((REACH + LONG) / BANK) + 1
	for f in 6:
		var c := d.dot(_N[f])
		if c < 0.45:
			continue
		var ci := floori((atan(d.dot(_U[f]) / c) * 2.0 / PI + 0.5) * n)
		var cj := floori((atan(d.dot(_V[f]) / c) * 2.0 / PI + 0.5) * n)
		for j in range(maxi(cj - span, 0), mini(cj + span + 1, n)):
			for i in range(maxi(ci - span, 0), mini(ci + span + 1, n)):
				var s := (float(i) + 0.1 + 0.8 * _hash(f, i, j, sky + 1)) / n - 0.5
				var t := (float(j) + 0.1 + 0.8 * _hash(f, i, j, sky + 2)) / n - 0.5
				var p := (_N[f] + _U[f] * tan(s * PI * 0.5) + _V[f] * tan(t * PI * 0.5)).normalized()
				if p.dot(d) < far:
					continue
				var cov := clampf(_coverage(drift * p) * 1.15, 0.0, 1.0)
				var luck := _hash(f, i, j, sky + 3) - (0.27 + 0.62 * cov)
				_bank(p, radius, d, lim, luck, f, i, j)
	if _clouds.size() > MAX:
		_clouds.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["p"] as Vector3).dot(d) > (b["p"] as Vector3).dot(d))
		_clouds.resize(MAX)

## luck: below 0 there is a bank here, the lower the bigger. Else only one small cloud, or none.
func _bank(mid: Vector3, radius: float, d: Vector3, lim: float, luck: float, f: int, i: int, j: int) -> void:
	var east := Vector3.UP.cross(mid)
	east = east.normalized() if east.length_squared() > 1e-6 else Vector3.RIGHT
	var north := mid.cross(east)
	var big := clampf(-luck * 2.2, 0.0, 1.0)
	var count := roundi(lerpf(6.0, 17.0, big) * density) if luck < 0.0 else int(luck < 0.16)
	var along := lerpf(1100.0, LONG * 0.92, big)
	var wide := along * lerpf(0.28, 0.5, _hash(f, i, j, sky + 4))
	var turn := (_hash(f, i, j, sky + 5) - 0.5) * 1.5                    # the wind draws them out from west to east
	for k in count:
		var a := _hash(i + 53 * k, j, f, sky + 6) * TAU
		var r := pow(_hash(i, j + 71 * k, f, sky + 7), 0.8) if k > 0 else 0.0
		var x := cos(a) * r * along
		var y := sin(a) * r * wide
		var p := (mid * radius + east * (x * cos(turn) - y * sin(turn)) + north * (x * sin(turn) + y * cos(turn))).normalized()
		if p.dot(d) < lim:
			continue
		var h := _hash(i + 17 * k, j + 29 * k, f, sky + 8)
		var w := lerpf(420.0, 900.0, h)
		if luck < 0.0:
			w = lerpf(400.0, lerpf(1100.0, 1900.0, big), pow(1.0 - r, 0.7) * lerpf(0.55, 1.0, h)) if k > 0 else lerpf(1400.0, 2700.0, big)
		_clouds.append({"p": p, "w": w, "var": _hash(i + k, j, f, sky + 9) * 0.999, "flip": _hash(i, j + k, f, sky + 10), "a": lerpf(1.0, 0.5, r * r) if luck < 0.0 else 0.7})

func update(world: World, cam: Vector3, dt: float) -> void:
	weight = 1.0 - smoothstep(HIGH_START, HIGH_END, world.camera_alt)
	visible = world.ref.id == "earth" and world.terrain_visible and weight > 0.0
	if not visible:
		weight = 0.0
		inside = 0.0
		shade = 1.0
		return
	var anchor := D3.frame_basis(world.frame)         # render -> body
	var drift := _drift(world.sol.time)               # air -> body
	var up := (cam - world.center()).normalized()
	var d := drift.inverse() * (anchor * up)          # the camera, carried along by the wind
	global_transform = Transform3D(anchor.inverse() * drift, world.center())
	mat.set_shader_parameter("fade", weight)
	var key := Vector3i((d * 127420.0 / 500.0).round())
	_clock -= dt
	if key != _key:
		_key = key
		_gather(d, world.ref.radius, drift)
		_clock = 0.0
	if _clock <= 0.0:
		_clock = 0.5
		_write(world, cam)
	_near(world, cam, dt)

## Sorts far to near and uploads.
func _write(world: World, cam: Vector3) -> void:
	var eye := global_transform.affine_inverse() * cam
	var order: Array[Vector2] = []
	order.resize(_clouds.size())
	for i in _clouds.size():
		var c := _clouds[i]
		var o: Vector3 = (c["p"] as Vector3) * (world.ref.radius + BASE + 0.095 * float(c["w"]))
		c["o"] = o
		order[i] = Vector2(o.distance_squared_to(eye), i)
	order.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x > b.x)
	var k := 0
	for v in order:
		var c := _clouds[int(v.y)]
		var o: Vector3 = c["o"]
		var w: float = c["w"]
		var above := absf(eye.length() - o.length()) / maxf(sqrt(v.x), 1.0)
		for flat_ in 2:
			if (flat_ == 1 and above < 0.80) or (flat_ == 0 and above > 0.94):
				continue
			_buf[k] = w
			_buf[k + 1] = 0.0
			_buf[k + 2] = 0.0
			_buf[k + 3] = o.x
			_buf[k + 4] = 0.0
			_buf[k + 5] = w
			_buf[k + 6] = 0.0
			_buf[k + 7] = o.y
			_buf[k + 8] = 0.0
			_buf[k + 9] = 0.0
			_buf[k + 10] = w
			_buf[k + 11] = o.z
			_buf[k + 12] = c["var"]
			_buf[k + 13] = c["flip"]
			_buf[k + 14] = c["a"]
			_buf[k + 15] = float(flat_)
			k += 16
	multimesh.buffer = _buf
	multimesh.visible_instance_count = k / 16

## What the camera itself feels: shade from above, whiteness inside.
func _near(world: World, cam: Vector3, dt: float) -> void:
	var g := global_transform
	var up := world.up_at(cam)
	var sun := world.sun_dir
	var mu := maxf(sun.dot(up), 0.08)
	var dark := 0.0
	var deep := 0.0
	for c in _clouds:
		if not c.has("o"):
			continue
		var o: Vector3 = g * (c["o"] as Vector3)
		var w: float = c["w"]
		var r := o - cam
		var h := r.dot(up)
		var flat_r := r - up * h
		if flat_r.length_squared() < w * w * 0.25:
			var e := Vector2(flat_r.length() / (w * 0.40), (h - w * 0.02) / (w * 0.15)).length()
			deep = maxf(deep, (1.0 - e) * float(c["a"]) * 2.2)
		if h > 0.0:
			var hit := r - sun * (h / mu)
			var q := (hit - up * hit.dot(up)).length() / (w * 0.40)
			if q < 1.0:
				dark = maxf(dark, smoothstep(1.0, 0.55, q) * float(c["a"]))
	inside = lerpf(inside, clampf(deep, 0.0, 1.0) * weight, 1.0 - exp(-dt * 5.0)) if dt > 0.0 else clampf(deep, 0.0, 1.0)
	var target := 1.0 - 0.74 * dark * weight
	shade = lerpf(shade, target, 1.0 - exp(-dt * 3.0)) if dt > 0.0 else target
	_sun_clock -= dt
	if _sun_clock <= 0.0:
		_sun_clock = 2.0
		_shadow_map(world, cam)

func rebase() -> void:
	_sun_clock = 0.0

## A coarse map of cloud shadows on the ground around the camera, sampled by the terrain.
func _shadow_map(world: World, cam: Vector3) -> void:
	var g := global_transform
	var sun := world.sun_dir
	var cx := cam.x
	var cz := cam.z
	var cell := MAP_SIZE / MAP
	shadow_at = Vector3(cx, 0.0, cz)
	_img.fill(255)
	if sun.y > 0.06:
		var ground := maxf(world.camera_ground, 0.0)
		for c in _clouds:
			if not c.has("o"):
				continue
			var o: Vector3 = g * (c["o"] as Vector3)
			var w: float = c["w"]
			var drop := (BASE + w * 0.12 - ground) / sun.y
			var x := (o.x - sun.x * drop - cx) / cell + MAP * 0.5
			var z := (o.z - sun.z * drop - cz) / cell + MAP * 0.5
			var r := w * 0.44 / cell
			if x < -r or z < -r or x > MAP + r or z > MAP + r:
				continue
			var a: float = float(c["a"]) * 190.0
			for j in range(maxi(int(z - r), 0), mini(int(z + r) + 2, MAP)):
				for i in range(maxi(int(x - r), 0), mini(int(x + r) + 2, MAP)):
					var dx := (i + 0.5 - x) / r
					var dz := (j + 0.5 - z) / r * 1.25
					var q := dx * dx + dz * dz
					if q < 1.0:
						var k := j * MAP + i
						_img[k] = mini(_img[k], 255 - int(a * smoothstep(1.0, 0.30, q)))
	shadow_tex.update(Image.create_from_data(MAP, MAP, false, Image.FORMAT_L8, _img))
