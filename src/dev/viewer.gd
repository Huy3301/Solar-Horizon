extends Node3D
## Developer tool: renders a list of still pictures of the world, for eyes and for tests.
##   godot --path . res://src/dev/viewer.tscn -- shots=<file.json> out=<dir> [only=name,name]
## Each shot: {name, body, lon, lat, up (m over ground) or alt (m over datum), yaw, pitch, fov, hour}

var world: World
var cam: Camera3D

func _ready() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	world = World.new()
	if args.has("quads"):
		world.quality["terrain_quads"] = int(args["quads"])
	add_child(world)
	if args.has("bg"):
		world.env.background_color = Color(args["bg"])
	cam = Camera3D.new()
	cam.near = 0.1
	cam.far = 4.0e6
	cam.fov = 60
	add_child(cam)
	cam.make_current()
	var shots: Array = JSON.parse_string(FileAccess.get_file_as_string(args["shots"]))
	var only: PackedStringArray = args.get("only", "").split(",", false)
	var out: String = args.get("out", "user://")
	DirAccess.make_dir_recursive_absolute(out)
	for s: Dictionary in shots:
		if only.size() > 0 and not (s["name"] in only):
			continue
		var t0 := Time.get_ticks_msec()
		await shoot(s, out)
		print("SHOT %s  %.1fs" % [s["name"], (Time.get_ticks_msec() - t0) / 1000.0])
	Warmup.quit(get_tree())

func shoot(s: Dictionary, out: String) -> void:
	var b := world.sol.get_body(s["body"])
	var lon := float(s.get("lon", 0.0))
	var lat := float(s.get("lat", 0.0))
	if s.has("hour"):
		world.sol.set_local_time(b, lon, float(s["hour"]))
	world.enter(b.id, lon, lat, 0.0)
	if HeightField.exists(b.id):
		world.ensure_loaded_blocking()
	var alt := float(s.get("alt", 0.0))
	if not s.has("alt"):
		alt = world.surface_height(Vector3.ZERO) + float(s.get("up", 1.8))
	world.enter(b.id, lon, lat, alt)
	cam.fov = float(s.get("fov", 60.0))
	cam.near = clampf((alt - world.surface_height(Vector3.ZERO)) * 0.1, 0.1, 50.0)
	cam.position = Vector3.ZERO
	var yaw := deg_to_rad(float(s.get("yaw", 0.0)))
	var pitch := deg_to_rad(float(s.get("pitch", 0.0)))
	if s.has("look"):
		# aim at a body, or at the sun
		var d: Vector3
		if s["look"] == "sun":
			d = world.sun_dir_at(b)
		else:
			var o := world.body_offset(world.sol.get_body(s["look"]), Vector3.ZERO)
			d = Vector3(o[0], o[1], o[2]) / D3.length(o)
		yaw += atan2(d.x, -d.z)
		if not s.has("pitch"):
			pitch = asin(clampf(d.y, -1, 1)) + deg_to_rad(float(s.get("dpitch", 0.0)))
	cam.basis = Basis(Vector3.UP, -yaw) * Basis(Vector3.RIGHT, pitch)
	world.update_view(cam.global_position, 0.0, -cam.global_basis.z)
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, s["name"]])
