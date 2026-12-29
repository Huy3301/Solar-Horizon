class_name Warmup
extends Node3D
## Shows the graphics driver everything the game can draw, while the loading screen or the settings still cover it.
## Building a shader for the first time can take a phone longer than a frame, and that would be felt in play.
##
## The scene lists every shader once. That is also where the shader baker finds them at export: it looks into scenes,
## and all other materials of this game are made in code. A test complains if a shader is missing here.

const FRAMES := 2

static var _keep: Array[Shader] = []       # a shader nobody holds is thrown away together with everything built from it

var world: World
var _left := FRAMES
var _seen := {}

## At the start, and again whenever Quality says that everything needs a new version.
static func start(w: World) -> void:
	var s: Warmup = (load("res://src/core/warmup.tscn") as PackedScene).instantiate()
	s.world = w
	w.get_parent().add_child(s)

## The way to end the game. When Godot 4.7 quits it asks its worker threads once whether they are done. If shaders are
## still waiting to be built at that moment, the threads with nothing to do go back to sleep, and it waits for them for
## ever: whoever opens the game and leaves at once would be looking at a frozen picture. So everything is stopped first,
## and then waits behind the last job in the queue, until nothing new has come in meanwhile. Sounds, too, are only given
## back once their own thread has noticed that they are over.
static func quit(tree: SceneTree, code := 0) -> void:
	Sfx.stop()
	RenderingServer.render_loop_enabled = false
	tree.paused = true
	var silent := Time.get_ticks_msec() + 100
	while Time.get_ticks_msec() < silent:
		OS.delay_msec(10)
		await tree.process_frame
	var before := -1
	while true:
		var last := WorkerThreadPool.add_task(Time.get_ticks_msec, false, "the last one")
		while not WorkerThreadPool.is_task_completed(last):
			OS.delay_msec(10)              # with nothing to draw it would race, and Godot counts on frames that take their time
			await tree.process_frame
		WorkerThreadPool.wait_for_task_completion(last)
		if last == before + 1:
			break
		before = last
	tree.quit(code)

func _ready() -> void:
	if _keep.is_empty():
		for n: MeshInstance3D in $World.get_children():
			_keep.append((n.material_override as ShaderMaterial).shader)
		for n: ColorRect in $Screen.get_children():
			_keep.append((n.material as ShaderMaterial).shader)
	# Each kind of mesh needs its own version of a shader. The flat ones are in the scene. These are the others:
	# whatever is out there already, what grows elsewhere, and what only comes later in the story.
	var out_there := world.get_parent().find_children("*", "GeometryInstance3D", true, false)
	for s: String in ["terrain_rock", "terrain_earth", "terrain_gas"]:
		_sample(Clipmap.sample(), _material(s))
	for i: GeometryInstance3D in out_there:
		if i is MeshInstance3D:
			_sample((i as MeshInstance3D).mesh, i.material_override)
	for who: Astronaut in world.get_parent().find_children("*", "Astronaut", true, false):
		for m in who.body:
			_sample(m.mesh, _material("hero_fade"))
	for k: String in Scatter.library():
		_sample(Scatter.library()[k], _material("rock") if k.begins_with("rock") else _material("outcrop") if Db.table("outcrops").has(k) else null)
	var dust := Vector3(0.3, 0.3, 0.3)
	var relay := Relay.new()
	$World.add_child(relay)
	relay.setup("moon", 1, 1.6, dust)
	$World.add_child(Relay.make_shard())
	var gate := Gate.new()
	$World.add_child(gate)
	gate.setup(dust)
	var pen := Control.new()
	pen.draw.connect(_shapes.bind(pen))
	$Screen.add_child(pen)
	_place()

func _process(_dt: float) -> void:
	_left -= 1
	if _left < 0:
		queue_free()
	else:
		_place()

## Right in front of the camera, so that all of it is really drawn, but smaller than a pixel.
func _place() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam:
		$World.global_transform = cam.global_transform * Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, 0, -2))

func _material(shader: String) -> Material:
	return ($World.get_node(shader) as MeshInstance3D).material_override

## One of each combination is enough.
func _sample(mesh: Mesh, paint: Material) -> void:
	if mesh == null:
		return
	var key := ""
	for s in mesh.get_surface_count():
		var m := (paint if paint else mesh.surface_get_material(s)) as ShaderMaterial
		key += "%s %x, " % [m.shader.resource_path if m else "", (mesh as ArrayMesh).surface_get_format(s) if mesh is ArrayMesh else 0]
	if _seen.has(key):
		return
	_seen[key] = true
	var i := MeshInstance3D.new()
	i.mesh = mesh
	i.material_override = paint
	$World.add_child(i)

## Buttons and markers are drawn with these: filled shapes, smooth lines, plain lines.
func _shapes(on: Control) -> void:
	var a := Vector2(40, 40)
	var b := Vector2(60, 40)
	var c := Vector2(60, 60)
	on.draw_circle(a, 9.0, Color.WHITE)
	on.draw_arc(a, 9.0, 0.0, TAU, 24, Color.WHITE, 2.0, true)
	on.draw_polyline([a, b, c], Color.WHITE, 2.0, true)
	on.draw_line(a, b, Color.WHITE, 2.0, true)
	on.draw_line(a, c, Color.WHITE, 2.0)
	on.draw_colored_polygon([a, b, c], Color.WHITE)
