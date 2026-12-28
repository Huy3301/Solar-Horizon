class_name HeightField
extends RefCounted
## CPU twin of shaders/lib/height.gdshaderinc: the ground you stand on is the ground you see.
##
## All queries take a unit direction in the body-fixed frame (as doubles) and return metres
## above the datum. Every call is pure, so worker threads can use one instance freely.

const WARP_A := 1.2732
const WARP_B := -0.3647
const WARP_C := 0.0915
const MAX_FLATS := 6

var id: String
var radius: float
var style: Dictionary
var lo: float
var hi: float
var step: float
var size: int
var gutter: int
var sheet_w: int
var data: PackedByteArray              # RGB8 sheet
var tiles: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
var tile_n := PackedInt32Array([1, 1, 1])
var tile_size := PackedFloat64Array([1, 1, 1])
var tile_min := PackedFloat64Array([0, 0, 0])
var tile_max := PackedFloat64Array([0, 0, 0])
var amp := PackedFloat64Array([1, 1, 1, 1])
var sea := false
var gas := false                       ## there is no ground: these are the cloud tops
var top := 0.0                         ## no land is higher, in metres
## Levelled building/landing sites: [x, y, z (direction * radius), inner, outer, height]
var flats: Array[PackedFloat64Array] = []
## Floors that float over the clouds: [x, y, z (direction * radius), radius, height]. The graphics chip knows nothing of them.
var decks: Array[PackedFloat64Array] = []

var dem_texture: ImageTexture
var tile_textures: Array[ImageTexture] = []
var paints: Array[Resource] = []       ## what the ground is painted with, held in memory

static func exists(body_id: String) -> bool:
	return ResourceLoader.exists("res://assets/planets/%s/height.webp" % body_id)

static func load_body(b: SolarSystem.Body, with_textures := true) -> HeightField:
	var f := HeightField.new()
	f.id = b.id
	f.radius = b.radius
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/terrain.json"))
	f.style = all[b.id]
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/planets/%s/height.json" % b.id))
	f.lo = meta["lo"]
	f.hi = meta["hi"]
	f.step = meta["step"]
	f.size = int(meta["size"])
	f.gutter = int(meta["gutter"])
	f.sheet_w = f.size * 3
	var img: Image = load("res://assets/planets/%s/height.webp" % b.id)
	if img.get_format() != Image.FORMAT_RGB8:
		img.convert(Image.FORMAT_RGB8)
	f.data = img.get_data()
	if with_textures:
		f.dem_texture = ImageTexture.create_from_image(img)
	for i in 3:
		f._load_tile(i, f.style["tiles"][i], with_textures)
	for i in 4:
		f.amp[i] = f.style["amp"][i]
	f.sea = f.style.get("sea", false)
	f.gas = f.style.get("gas", false)
	f.top = f.bounds().y
	return f

func _load_tile(i: int, tile_name: String, with_textures: bool) -> void:
	# red and green are the low and high byte of a half float
	var packed: Image = (load("res://assets/tiles/%s_h.webp" % tile_name) as Image).duplicate()
	packed.convert(Image.FORMAT_RG8)
	var n := packed.get_width()
	tile_n[i] = n
	tile_size[i] = JSON.parse_string(FileAccess.get_file_as_string("res://data/tiles.json"))[tile_name]
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RH, packed.get_data())
	if with_textures:
		var m := img.duplicate() as Image
		m.generate_mipmaps()
		tile_textures.append(ImageTexture.create_from_image(m))
	img.convert(Image.FORMAT_RF)
	tiles[i] = img.get_data().to_float32_array()
	var a := INF
	var b := -INF
	for k in range(0, tiles[i].size(), 37):
		a = minf(a, tiles[i][k])
		b = maxf(b, tiles[i][k])
	tile_min[i] = a
	tile_max[i] = b

## Loose bounds of the surface, for culling boxes.
func bounds() -> Vector2:
	var up := maxf(amp[0] * tile_max[0], amp[1] * tile_max[1]) + amp[3] * tile_max[2]
	var dn := minf(amp[0] * tile_min[0], amp[1] * tile_min[1]) + amp[3] * tile_min[2]
	return Vector2((0.0 if sea else lo + dn) - 5.0, hi + up + 5.0)

func add_flat(dir: PackedFloat64Array, inner: float, outer: float, h: float) -> void:
	if flats.size() < MAX_FLATS:
		flats.append(PackedFloat64Array([dir[0] * radius, dir[1] * radius, dir[2] * radius, inner, outer, h]))

func _dem(face: int, s: float, t: float) -> Vector2:
	var s2 := s * s
	var t2 := t * t
	var n := float(size - 2 * gutter)
	var px := (s * (WARP_A + s2 * (WARP_B + s2 * WARP_C)) * 0.5 + 0.5) * n + gutter
	var py := (t * (WARP_A + t2 * (WARP_B + t2 * WARP_C)) * 0.5 + 0.5) * n + gutter
	var cx := int(floorf(px))
	var cy := int(floorf(py))
	var fx := px - cx - 0.5
	var fy := py - cy - 0.5
	var wx0 := 0.5 * (0.5 - fx) * (0.5 - fx)
	var wx1 := 0.75 - fx * fx
	var wx2 := 0.5 * (0.5 + fx) * (0.5 + fx)
	var wy0 := 0.5 * (0.5 - fy) * (0.5 - fy)
	var wy1 := 0.75 - fy * fy
	var wy2 := 0.5 * (0.5 + fy) * (0.5 + fy)
	var row := sheet_w * 3
	var o := ((cy - 1 + (face / 3) * size) * sheet_w + cx - 1 + (face % 3) * size) * 3
	var d := data
	var h := 0.0
	var m := 0.0
	h += wy0 * (wx0 * d.decode_u16(o) + wx1 * d.decode_u16(o + 3) + wx2 * d.decode_u16(o + 6))
	m += wy0 * (wx0 * d[o + 2] + wx1 * d[o + 5] + wx2 * d[o + 8])
	o += row
	h += wy1 * (wx0 * d.decode_u16(o) + wx1 * d.decode_u16(o + 3) + wx2 * d.decode_u16(o + 6))
	m += wy1 * (wx0 * d[o + 2] + wx1 * d[o + 5] + wx2 * d[o + 8])
	o += row
	h += wy2 * (wx0 * d.decode_u16(o) + wx1 * d.decode_u16(o + 3) + wx2 * d.decode_u16(o + 6))
	m += wy2 * (wx0 * d[o + 2] + wx1 * d[o + 5] + wx2 * d[o + 8])
	return Vector2(h * step + lo, m / 255.0)

func _dem_axis(axis: int, x: float, y: float, z: float) -> Vector2:
	if axis == 0:
		var a := absf(x)
		return _dem(0 if x >= 0.0 else 1, (-z if x >= 0.0 else z) / a, -y / a)
	elif axis == 1:
		var a := absf(y)
		return _dem(2 if y >= 0.0 else 3, x / a, (z if y >= 0.0 else -z) / a)
	var a2 := absf(z)
	return _dem(4 if z >= 0.0 else 5, (x if z >= 0.0 else -x) / a2, -y / a2)

## (elevation model height, ruggedness)
func dem(x: float, y: float, z: float) -> Vector2:
	var ax := absf(x)
	var ay := absf(y)
	var az := absf(z)
	var a := 0
	var m := ax
	if ax >= ay:
		if az > ax:
			a = 2; m = az
	elif ay >= az:
		a = 1; m = ay
	else:
		a = 2; m = az
	var r := _dem_axis(a, x, y, z)
	var bx := 0.0 if a == 0 else ax / m
	var by := 0.0 if a == 1 else ay / m
	var bz := 0.0 if a == 2 else az / m
	var b := 0
	var bm := bx
	if bx >= by:
		if bz > bx:
			b = 2; bm = bz
	elif by >= bz:
		b = 1; bm = by
	else:
		b = 2; bm = bz
	if bm > 0.985:
		r = r.lerp(_dem_axis(b, x, y, z), 0.5 * smoothstep(0.985, 1.0, bm))
	return r

func _tile(i: int, u: float, v: float) -> float:
	var n := tile_n[i]
	var fx := u * n - 0.5
	var fy := v * n - 0.5
	var x0 := floori(fx)
	var y0 := floori(fy)
	fx -= x0
	fy -= y0
	var mask := n - 1
	x0 &= mask
	y0 &= mask
	var x1 := (x0 + 1) & mask
	var r0 := y0 * n
	var r1 := ((y0 + 1) & mask) * n
	var t := tiles[i]
	return (t[r0 + x0] * (1.0 - fx) + t[r0 + x1] * fx) * (1.0 - fy) + (t[r1 + x0] * (1.0 - fx) + t[r1 + x1] * fx) * fy

## Is there something to stand on? Clouds hold nobody.
func firm(x: float, y: float, z: float) -> bool:
	return not gas or _deck(x, y, z) != null

func _deck(x: float, y: float, z: float) -> Variant:
	for k in decks:
		var a := x * radius - k[0]
		var b := y * radius - k[1]
		var c := z * radius - k[2]
		if a * a + b * b + c * c < k[3] * k[3]:
			return k[4]
	return null

func height(x: float, y: float, z: float, floors := true) -> float:
	if floors and not decks.is_empty():
		var on: Variant = _deck(x, y, z)
		if on != null:
			return on
	var dm := dem(x, y, z)
	var h := dm.x
	var land := clampf((h - 0.5) / 14.0, 0.0, 1.0) if sea else 1.0
	if land > 0.0:
		var g0 := land * amp[0] * dm.y
		var g1 := land * amp[1] * (1.0 - dm.y)
		var g2 := land * lerpf(amp[2], amp[3], dm.y)
		var ax := absf(x)
		var ay := absf(y)
		var az := absf(z)
		var m := maxf(ax, maxf(ay, az))
		var wx := smoothstep(0.90, 1.0, ax / m)
		var wy := smoothstep(0.90, 1.0, ay / m)
		var wz := smoothstep(0.90, 1.0, az / m)
		var ws := wx + wy + wz
		if wx > 0.001 * ws:
			h += wx / ws * _tiles((-z if x >= 0.0 else z) / ax, -y / ax, g0, g1, g2)
		if wy > 0.001 * ws:
			h += wy / ws * _tiles(x / ay, (z if y >= 0.0 else -z) / ay, g0, g1, g2)
		if wz > 0.001 * ws:
			h += wz / ws * _tiles((x if z >= 0.0 else -x) / az, -y / az, g0, g1, g2)
	for f in flats:
		var dx := x * radius - f[0]
		var dy := y * radius - f[1]
		var dz := z * radius - f[2]
		var d2 := dx * dx + dy * dy + dz * dz
		if d2 < f[4] * f[4]:
			h = lerpf(h, f[5], 1.0 - smoothstep(f[3], f[4], sqrt(d2)))
	return h

func _tiles(s: float, t: float, g0: float, g1: float, g2: float) -> float:
	var s2 := s * s
	var t2 := t * t
	var k := radius * PI * 0.25
	var u := s * (WARP_A + s2 * (WARP_B + s2 * WARP_C)) * k
	var v := t * (WARP_A + t2 * (WARP_B + t2 * WARP_C)) * k
	var h := 0.0
	if g0 > 0.001:
		h += _tile(0, u / tile_size[0], v / tile_size[0]) * g0
	if g1 > 0.001:
		h += _tile(1, u / tile_size[1], v / tile_size[1]) * g1
	return h + _tile(2, u / tile_size[2], v / tile_size[2]) * g2

func height_dir(d: PackedFloat64Array) -> float:
	return height(d[0], d[1], d[2])

func apply_to(m: ShaderMaterial) -> void:
	m.set_shader_parameter("dem_tex", dem_texture)
	m.set_shader_parameter("dem_info", Vector4(size, gutter, lo, step))
	m.set_shader_parameter("body_radius", radius)
	m.set_shader_parameter("relief_top", top)
	var k := radius * PI * 0.25
	m.set_shader_parameter("tile_k", Vector4(k / tile_size[0], k / tile_size[1], k / tile_size[2], 1.0 if sea else 0.0))
	m.set_shader_parameter("tile_amp", Vector4(amp[0], amp[1], amp[2], amp[3]))
	m.set_shader_parameter("tile_texel", Vector3(tile_size[0] / tile_n[0], tile_size[1] / tile_n[1], tile_size[2] / tile_n[2]))
	m.set_shader_parameter("tile0_h", tile_textures[0])
	m.set_shader_parameter("tile1_h", tile_textures[1])
	m.set_shader_parameter("tileb_h", tile_textures[2])
	apply_flats(m)

func apply_flats(m: ShaderMaterial) -> void:
	var p := PackedVector4Array()
	var h := PackedVector4Array()
	for i in MAX_FLATS:
		if i < flats.size():
			var f := flats[i]
			p.append(Vector4(f[0], f[1], f[2], f[3]))
			h.append(Vector4(f[5], f[4], 1.0, 0.0))
		else:
			p.append(Vector4.ZERO)
			h.append(Vector4.ZERO)
	m.set_shader_parameter("flat_pos", p)
	m.set_shader_parameter("flat_h", h)
