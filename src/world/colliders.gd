class_name Colliders
extends RefCounted
## Simple solid shapes in the space of one anchor. No physics engine: planets are far too big for
## one, and a capsule against a few dozen boxes and drums is all this game needs.

class Shape:
	var kind := 0                      ## 0 box, 1 drum (upright cylinder)
	var inv: Transform3D
	var xf: Transform3D
	var half: Vector3
	var reach := 0.0

var shapes: Array[Shape] = []

func box(xf: Transform3D, half: Vector3) -> Shape:
	return _add(0, xf, half)

func drum(xf: Transform3D, radius: float, height: float) -> Shape:
	return _add(1, xf.translated_local(Vector3(0, height * 0.5, 0)), Vector3(radius, height * 0.5, radius))

func _add(kind: int, xf: Transform3D, half: Vector3) -> Shape:
	var s := Shape.new()
	s.kind = kind
	s.half = half
	s.xf = xf.orthonormalized()
	s.inv = s.xf.affine_inverse()
	s.reach = half.length()
	shapes.append(s)
	return s

func remove(s: Shape) -> void:
	shapes.erase(s)

## Pushes an upright capsule (feet at p, radius r, height h) out of everything solid.
## step: ledges this high are climbed. Returns {pos, floor (NAN if none), normal, hit}.
func resolve(p: Vector3, r: float, h: float, step: float) -> Dictionary:
	var ground := NAN
	var hit := false
	for s in shapes:
		var d := s.xf.origin - p
		var lim := s.reach + r + h
		if d.length_squared() > lim * lim:
			continue
		var q := s.inv * p
		var top := s.half.y
		var foot := q.y
		if foot > top + 0.02 + step or foot + h < -s.half.y:
			if foot <= top + step + 0.6:
				pass
			continue
		var outside: Vector2
		var push := Vector2.ZERO
		if s.kind == 1:
			var rad := Vector2(q.x, q.z)
			var l := rad.length()
			if l > s.half.x + r:
				continue
			if foot >= top - step and l < s.half.x + r * 0.35:
				var y := (s.xf * Vector3(q.x, top, q.z)).y
				ground = y if is_nan(ground) else maxf(ground, y)
				continue
			outside = rad / l if l > 1e-4 else Vector2.RIGHT
			push = outside * (s.half.x + r - l)
		else:
			var cx := clampf(q.x, -s.half.x, s.half.x)
			var cz := clampf(q.z, -s.half.z, s.half.z)
			var off := Vector2(q.x - cx, q.z - cz)
			var l2 := off.length()
			if l2 > r:
				continue
			if foot >= top - step and l2 < r * 0.35:
				var y2 := (s.xf * Vector3(q.x, top, q.z)).y
				ground = y2 if is_nan(ground) else maxf(ground, y2)
				continue
			if l2 > 1e-4:
				push = off / l2 * (r - l2)
			else:
				var ex := s.half.x - absf(q.x)
				var ez := s.half.z - absf(q.z)
				push = Vector2(signf(q.x) * (ex + r), 0) if ex < ez else Vector2(0, signf(q.z) * (ez + r))
		if foot >= top - step:
			continue
		p += s.xf.basis * Vector3(push.x, 0, push.y)
		hit = true
	return {"pos": p, "floor": ground, "hit": hit}

## Distance along a ray to the first solid, or INF.
func ray(o: Vector3, d: Vector3, max_d: float) -> float:
	var best := INF
	for s in shapes:
		var to := s.xf.origin - o
		var along := to.dot(d)
		if along < -s.reach or along > max_d + s.reach or (to - d * along).length() > s.reach:
			continue
		var p := s.inv * o
		var v := s.inv.basis * d
		var t0 := 0.0
		var t1 := max_d
		var ok := true
		for a in 3:
			if s.kind == 1 and a != 1:
				continue
			if absf(v[a]) < 1e-6:
				if absf(p[a]) > s.half[a]:
					ok = false
					break
				continue
			var i := (-s.half[a] - p[a]) / v[a]
			var j := (s.half[a] - p[a]) / v[a]
			t0 = maxf(t0, minf(i, j))
			t1 = minf(t1, maxf(i, j))
		if ok and s.kind == 1:
			var aa := v.x * v.x + v.z * v.z
			var bb := p.x * v.x + p.z * v.z
			var cc := p.x * p.x + p.z * p.z - s.half.x * s.half.x
			var disc := bb * bb - aa * cc
			if disc < 0.0 or aa < 1e-9:
				ok = cc < 0.0
			else:
				var q := sqrt(disc)
				t0 = maxf(t0, (-bb - q) / aa)
				t1 = minf(t1, (-bb + q) / aa)
		if ok and t0 <= t1 and t0 < best:
			best = t0
	return best
