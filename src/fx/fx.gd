class_name Fx
## Shared particle and beam building blocks.

static func quad(size: float, mat: Material) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = mat
	return q

static func puff_material(additive := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/puff_add.gdshader" if additive else "res://shaders/puff.gdshader")
	m.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	return m

## Soft lit smoke or dust.
static func puffs(count: int, life: float, size: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = count
	p.lifetime = life
	p.local_coords = false
	p.fixed_fps = 30
	p.draw_pass_1 = quad(size, puff_material())
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-60, -20, -60), Vector3(120, 60, 120))
	var m := ParticleProcessMaterial.new()
	m.gravity = Vector3.ZERO
	m.scale_min = 0.5
	m.scale_max = 1.1
	m.angle_min = -180.0
	m.angle_max = 180.0
	m.angular_velocity_min = -20.0
	m.angular_velocity_max = 20.0
	m.scale_curve = _curve([[0.0, 0.25], [0.4, 0.8], [1.0, 1.35]])
	m.alpha_curve = _curve([[0.0, 0.0], [0.12, 1.0], [0.5, 0.55], [1.0, 0.0]])
	p.process_material = m
	return p

## Short-lived glowing specks.
static func sparks(count: int, life: float, size: float, color: Color) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = count
	p.lifetime = life
	p.local_coords = false
	var mat := puff_material(true)
	mat.set_shader_parameter("color", color)
	p.draw_pass_1 = quad(size, mat)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-20, -20, -20), Vector3(40, 40, 40))
	var m := ParticleProcessMaterial.new()
	m.gravity = Vector3.ZERO
	m.scale_min = 0.4
	m.scale_max = 1.0
	m.alpha_curve = _curve([[0.0, 1.0], [0.6, 0.8], [1.0, 0.0]])
	p.process_material = m
	return p

static func _curve(pts: Array) -> CurveTexture:
	var c := Curve.new()
	c.max_value = 2.0
	for q: Array in pts:
		c.add_point(Vector2(q[0], q[1]))
	var t := CurveTexture.new()
	t.curve = c
	return t
