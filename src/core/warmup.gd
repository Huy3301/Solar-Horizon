extends Node3D
## Shows the graphics driver everything the game can draw, while the loading screen still covers it.
## Building a shader for the first time can take a phone longer than a frame, and that would be felt in play.
##
## The scene lists every shader once. That is also where the shader baker finds them at export: it looks into scenes,
## and all other materials of this game are made in code. A test complains if a shader is missing here.

const FRAMES := 3

static var _keep: Array[Shader] = []       # a shader nobody holds is thrown away together with everything built from it

var world: World
var _left := FRAMES

func _ready() -> void:
	if _keep.is_empty():
		for n: MeshInstance3D in $World.get_children():
			_keep.append((n.material_override as ShaderMaterial).shader)
		for n: ColorRect in $Screen.get_children():
			_keep.append((n.material as ShaderMaterial).shader)
	# Each kind of mesh needs its own version of a shader. The flat ones are in the scene, these are the others.
	for s: String in ["terrain_rock", "terrain_earth"]:
		_mesh(world.clip.sample(), s)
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

func _mesh(mesh: Mesh, shader: String) -> void:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = ($World.get_node(shader) as MeshInstance3D).material_override
	$World.add_child(m)

func _process(_dt: float) -> void:
	_left -= 1
	if _left < 0:
		queue_free()
