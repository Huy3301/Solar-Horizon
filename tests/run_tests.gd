extends SceneTree
## Fast checks of everything that can break without anyone noticing.
##   godot --headless --path . --script res://tests/run_tests.gd [-- only=<group>]
## The long check, a bot that plays the whole story, is src/dev/autoplay.tscn.

const J2000 := 2451545.0
const Steady := preload("res://src/dev/steady.gd")
const Tidy := preload("res://src/dev/tidy.gd")
const GROUPS := ["resources", "data", "story", "upgrades", "suit", "frontiers", "fittings", "frontview", "orbital", "salvage", "freighter", "saves", "astronomy", "terrain", "governor", "gauge", "sites", "stones", "controls", "survey", "drive", "astray", "landing", "safe", "flights", "dive", "low", "relay", "vista", "sky", "weather", "camera", "light", "gait", "smooth", "ahead", "sound", "trial", "layout", "ore", "tracking", "marks", "change", "leave"]

var passed := 0
var failed := 0
var group := ""
var _others: Array[int] = []

func _initialize() -> void:
	_main.call_deferred()

func _main() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only = a.substr(5)
	GameState.use_folder(("tests_" + only).trim_suffix("_"))
	if only in ["", "leave"]:             # they have the whole time of the other tests to come to their end
		for how: Array in [[], ["--", "early"]]:
			_others.append(OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tests/leave.gd"] + how))
	for g: String in GROUPS:
		if only != "" and g != only:
			continue
		group = g
		var before := failed
		var n := passed
		var t0 := Time.get_ticks_msec()
		await call("test_" + g)
		check(passed > n or failed > before, "nothing was checked: the group broke off")
		print("%-10s %4d ok%s   %.1f s" % [g, passed - n, "" if failed == before else ", %d FAILED" % (failed - before), (Time.get_ticks_msec() - t0) / 1000.0])
	GameState.leave_folder()
	print("TESTS %s: %d passed, %d failed" % ["FAILED" if failed else "OK", passed, failed])
	Warmup.quit(self, 1 if failed else 0)

func check(ok: bool, what: String) -> bool:
	if ok:
		passed += 1
	else:
		failed += 1
		printerr("FAIL %s: %s" % [group, what])
	return ok

func near(a: float, b: float, tolerance: float, what: String) -> bool:
	return check(absf(a - b) <= tolerance, "%s: got %f, expected %f +- %f" % [what, a, b, tolerance])

# ---------------------------------------------------------------- files

func test_resources() -> void:
	var todo: Array[String] = ["res://src", "res://shaders"]
	while not todo.is_empty():
		var d: String = todo.pop_back()
		for s in DirAccess.get_directories_at(d):
			todo.append(d + "/" + s)
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".gd") or f.ends_with(".gdshader") or f.ends_with(".tscn"):
				check(load(d + "/" + f) != null, "%s/%s loads" % [d, f])
	var warm := FileAccess.get_file_as_string("res://src/core/warmup.tscn")
	for f in DirAccess.get_files_at("res://shaders"):
		if f.ends_with(".gdshader"):
			check(warm.contains('path="res://shaders/%s"' % f) and warm.contains('shader = ExtResource("%s")' % f.get_basename()), f + " is in src/core/warmup.tscn, or it would stutter when first seen")
	# In the shadow map the camera is the sun's. Whatever shrinks with the distance goes by the player's, or its shadow is gone.
	for f: String in ["rock", "outcrop", "bark", "foliage"]:
		var code := FileAccess.get_file_as_string("res://shaders/%s.gdshader" % f)
		check(code.contains("smoothstep(reach") and code.contains("MAIN_CAM_INV_VIEW_MATRIX[3].xyz") and not code.contains("distance(o, CAMERA_POSITION_WORLD)"), f + ": the shadow stays when the thing does")
	# A driver bug of the newest Adreno chips mixes up the samplers of a shader. With only one there is nothing to mix up.
	var textures := RegEx.create_from_string("uniform\\s+sampler\\w+\\s+(\\w+)([^;]*);")
	for d in ["res://shaders", "res://shaders/lib"]:
		for f in DirAccess.get_files_at(d):
			for m in textures.search_all(FileAccess.get_file_as_string(d + "/" + f)):
				check(m.get_string(2).contains("filter_linear_mipmap_anisotropic, repeat_enable"), "%s in %s has the same filter and wrap as all the others" % [m.get_string(1), f])
	for gpu: String in ["Adreno (TM) 830", "Adreno (TM) 840"]:
		check(Quality.mixes_up_samplers(gpu), gpu + " gets shadows that are read like pictures")
	for gpu: String in ["Adreno (TM) 750", "Samsung Xclipse 960", "Mali-G715", "NVIDIA GeForce RTX 4090", ""]:
		check(not Quality.mixes_up_samplers(gpu), "'%s' reads shadows the usual way" % gpu)
	# They are compiled on a computer. Where a phone has a setting of its own, it would not recognise them and compile them again.
	for s in ["reflections/sky_reflections/texture_array_reflections", "shading/overrides/force_lambert_over_burley"]:
		check(ProjectSettings.get_setting("rendering/" + s) == ProjectSettings.get_setting("rendering/%s.mobile" % s), s + " is the same on computers and phones")
	for f in DirAccess.get_files_at("res://data"):
		if f.ends_with(".json"):
			check(JSON.parse_string(FileAccess.get_file_as_string("res://data/" + f)) != null, f + " is valid JSON")
	for t: Array in Licences.texts():
		check(str(t[1]).length() > 200, "the licence text of %s is there" % t[0])

# ---------------------------------------------------------------- tables

func test_data() -> void:
	for id: String in Db.table("items"):
		var it := Db.item(id)
		check(not Db.codex(it["codex"]).is_empty(), "item %s has a codex entry" % id)
		check(ResourceLoader.exists("res://assets/models/%s.glb" % it["model"]), "item %s has a model" % id)
	for id: String in Db.table("codex"):
		var c := Db.codex(id)
		check(str(c.get("name", "")) != "" and str(c.get("text", "")).length() > 40, "codex %s has a name and a text" % id)
	for id: String in Db.table("upgrades"):
		var u := Db.upgrade(id)
		check(Look.icon(u["icon"]) != null, "upgrade %s has its icon" % id)
		check(u["tiers"].size() >= 2 and (u["tiers"][0]["cost"] as Dictionary).is_empty(), "upgrade %s starts free" % id)
		for t: Dictionary in u["tiers"]:
			for k: String in t["cost"]:
				check(Db.table("items").has(k), "upgrade %s costs a known item (%s)" % [id, k])
	for body: String in Db.table("sites"):
		var s := Db.site(body)
		check(not Db.codex(s["codex"]).is_empty(), "site %s has a codex entry" % body)
		check(HeightField.exists(body), "site %s has terrain" % body)
		for d: Array in s["deposits"]:
			check(Db.table("items").has(d[0]), "deposit %s at %s" % [d[0], body])
		for p: Dictionary in s["props"]:
			if p.has("codex"):
				check(not Db.codex(p["codex"]).is_empty(), "prop %s at %s has a codex entry" % [p["m"], body])

	# the codex can be completed
	var got := {"manifest": 1, "meridian": 1, "mh17": 1, "traffic": 1, "aurora": 1, "mayday": 1, "kestrel": 1, "shard": 1, "relay": 1, "horizon": 1, "gumtree": 1}       # the last two: test_sites
	if not Db.waystones().is_empty():
		got["waystone"] = 1
	for id: String in Db.table("bodies"):
		got[id] = 1
	for body: String in Db.table("sites"):
		var s := Db.site(body)
		got[s["codex"]] = 1
		for p: Dictionary in s["props"]:
			got[p.get("codex", "")] = 1
		for d: Array in s["deposits"]:
			got[Db.item(d[0])["codex"]] = 1
	for id: String in Db.table("codex"):
		check(got.has(id), "codex %s can be found somewhere" % id)

# ---------------------------------------------------------------- story

func _tags(body: String) -> Array:
	var s := Db.site(body)
	var t := ["pad"]
	for p: Dictionary in s["props"]:
		if p.has("tag"):
			t.append(p["tag"])
	for k: String in ["relay", "lava", "gate"]:
		if s.has(k):
			t.append(k)
	return t

## Walks the story on paper: nothing may ask for a place, an ore or a drive the player cannot have yet.
func test_story() -> void:
	var seen := {}
	var here := "earth"
	var tier := 0
	var hold := {}
	var shards := 0
	for s: Dictionary in Db.steps():
		var id: String = s["id"]
		check(not seen.has(id), "step id %s is unique" % id)
		seen[id] = true
		check(str(s.get("goal", "")) != "", "%s has a goal" % id)
		if s["kind"] == "travel":
			here = s["body"]
			check(Db.drive_tier(here) <= tier, "%s: drive Mk %d reaches %s" % [id, tier + 1, here])
			continue
		check(str(s.get("body", here)) == here, "%s happens where the player is (%s)" % [id, here])
		var ore := {}
		for d: Array in Db.site(here)["deposits"]:
			ore[d[0]] = true
		if s.has("tag"):
			check(s["tag"] in _tags(here), "%s: '%s' exists at %s" % [id, s["tag"], here])
		if s.has("codex"):
			check(not Db.codex(s["codex"]).is_empty(), "%s: codex %s exists" % [id, s["codex"]])
		if s.has("item"):
			check(ore.has(s["item"]), "%s: %s can be found at %s" % [id, s["item"], here])
		match str(s["kind"]):
			"mine":
				for k: String in s["need"]:
					check(ore.has(k), "%s: %s can be mined at %s" % [id, k, here])
					hold[k] = maxi(int(hold.get(k, 0)), int(s["need"][k]))
			"relay":
				check(Db.site(here).has("relay"), "%s: there is a relay at %s" % [id, here])
				shards += 1
			"craft":
				check(int(s["tier"]) == tier + 1, "%s: drives come in order" % id)
				tier = int(s["tier"])
				var cost: Dictionary = Db.upgrade(s["upgrade"])["tiers"][tier]["cost"]
				for k: String in cost:
					check(ore.has(k) or int(hold.get(k, 0)) >= int(cost[k]), "%s: %d %s without flying back" % [id, int(cost[k]), k])
					if not ore.has(k):
						hold[k] = int(hold.get(k, 0)) - int(cost[k])
	check(shards == 5, "five shards in the story")
	check(tier == Db.upgrade("drive")["tiers"].size() - 1, "the story ends with the best drive")
	check(Db.steps()[-1]["kind"] == "free", "the story ends in free flight")

# ---------------------------------------------------------------- state

func test_upgrades() -> void:
	var st := GameState.new()
	check(not st.buy("drive"), "cannot buy with an empty hold")
	var cost: Dictionary = st.next_tier("drive")["cost"]
	for k: String in cost:
		st.add(k, int(cost[k]) + 1)
	check(st.can_afford(cost), "can afford it now")
	check(st.buy("drive") and st.tier("drive") == 1, "drive goes up one tier")
	for k: String in cost:
		check(st.count(k) == 1, "%s was paid, change kept" % k)
	check(st.can_reach("mars") and not st.can_reach("jupiter"), "Mk II reaches Mars, not Jupiter")
	for k: String in Db.table("items"):
		st.add(k, 500)
	for id: String in Db.table("upgrades"):
		for i in 10:
			st.buy(id)
		check(st.next_tier(id).is_empty() and not st.buy(id), "%s stops at its last tier" % id)
	st.add("iron", -100000)
	check(st.count("iron") == 0, "the hold never goes negative")
	check(st.learn("moon") and not st.learn("moon") and not st.learn("no such thing"), "codex entries are learnt once")

## Fittings use one code per triangle, so hiding one cannot pull its neighbour
## out of shape. Check the imported model, including vertex colour compression.
func test_suit() -> void:
	root.size = Vector2i(1280, 576)
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	var mat := g.hero._mat
	var codes := {}
	var split := 0
	for part in g.hero.body:
		var arrays := part.mesh.surface_get_arrays(0)
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			var code := roundi(colours[indices[i]].b * 16.0)
			codes[code] = true
			for k in [1, 2]:
				split += int(roundi(colours[indices[i + k]].b * 16.0) != code)
	check(split == 0 and codes.size() == 13 and codes.has(0) and codes.has(12), "each fitting is independent and all tiers survive import: %s" % [codes.keys()])
	check(mat.get_shader_parameter("suit_tiers") == Vector4.ZERO, "a new journey starts in the light suit")
	for item: String in Db.table("items"):
		g.state.add(item, 200)
	var h := Hud.new()
	h.game = g
	root.add_child(h)
	await process_frame
	h.title.visible = false
	h.open("workshop")
	var levels := Vector4.ZERO
	for id: String in ["scanner", "oxygen", "laser", "jet"]:
		var slot := ["jet", "oxygen", "laser", "scanner"].find(id)
		var next := g.state.next_tier(id)
		while not next.is_empty():
			h.tablet.show_page("workshop", id)
			await _settle(g, h)
			_inspect(h, Vector2(1280, 576), "%s fitting at phone height" % next["name"])
			var shown := false
			for label: Label in h.tablet._page.find_children("*", "Label", true, false):
				if label.text == next.get("fitting", "") and label.text != "" and label.is_visible_in_tree():
					shown = true
			check(shown, "%s lists the new fitting" % next["name"])
			if not check(g.state.buy(id), "%s can be bought" % next["name"]):
				break
			levels[slot] += 1.0
			check(mat.get_shader_parameter("suit_tiers") == levels, "%s changes only its own fittings" % id)
			next = g.state.next_tier(id)
	h.tablet.dismiss()
	h.queue_free()
	await process_frame
	check(levels == Vector4(3, 3, 3, 2), "all suit upgrades restore the full model")
	g.hero.appear(false, true)
	g.hero.fade(0.05)
	check(mat.shader == g.hero._grains and mat.get_shader_parameter("suit_tiers") == levels, "the fittings stay on while boarding")
	g.save_now()
	var saved := GameState.read()
	g.new_game()
	check(mat.get_shader_parameter("suit_tiers") == Vector4.ZERO, "new game resets a previously upgraded suit")
	if check(saved != null, "the equipped suit saves"):
		g.load_game(saved)
		check(mat.get_shader_parameter("suit_tiers") == levels, "an existing save restores its suit without another purchase")
	GameState.erase()
	g.queue_free()
	await process_frame

## Track the signals from the pad and scan both sites in each expedition.
func test_frontiers() -> void:
	root.size = Vector2i(1280, 576)
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	check(g.state.expeditions_done() == 0, "new journey starts with the field log empty")
	var h := Hud.new()
	h.game = g
	root.add_child(h)
	await process_frame
	h.title.visible = false
	h.open("mission")
	await _settle(g, h)
	for b: Button in h.tablet._page.find_children("*", "Button", true, false):
		if b.text.begins_with("Expeditions"):
			b.pressed.emit()
			break
	await _settle(g, h)
	check(h.tablet.current == "expeditions", "the Journey button opens the field log")
	_inspect(h, Vector2(1280, 576), "local expedition")
	h.tablet.show_page("expeditions", Freighter.ID)
	await _settle(g, h)
	_inspect(h, Vector2(1280, 576), "orbital log")
	check(h.tablet._page.picked == Freighter.ID and g.state.expedition.is_empty(), "orbital log keeps the field route separate")
	h.tablet.show_page("expeditions", "pluto")
	await _settle(g, h)
	_inspect(h, Vector2(1280, 576), "locked expedition")
	check(not g.follow_expedition("pluto") and g.course.is_empty() and g.state.expedition.is_empty(),
			"a locked expedition cannot replace the plotted course")
	var course_button := false
	h.tablet.show_page("expeditions", "moon")
	await _settle(g, h)
	for b: Button in h.tablet._page.find_children("*", "Button", true, false):
		if b.text == "Set course":
			course_button = true
			b.pressed.emit()
			break
	check(course_button and g.course == "moon" and g.state.expedition == "moon" and g.signal_target == null,
			"the log plots travel and saves the field route without pointing to a remote signal")
	g.clear_expedition()
	g.course = ""
	h.tablet.dismiss()
	h.open("map")
	for body: String in Db.landings():
		g.state.learn(body)
		h.tablet.show_page("map", body)
		await _settle(g, h)
		_inspect(h, Vector2(1280, 576), "map of " + body)
	h.tablet.show_page("workshop", "paint")
	await _settle(g, h)
	_inspect(h, Vector2(1280, 576), "expedition paints")
	h.tablet.dismiss()
	h.queue_free()
	await process_frame
	var completed := 0
	for body: String in Db.expeditions():
		var site := Db.site(body)
		g._enter(body, site["lon"], site["lat"])
		g._park_on_pad()
		g._set_foot(true)
		g.hero.place(g.site.point("pad"), Vector3.FORWARD)
		var reward: String = site["expedition"]["reward"]
		var before := g.state.count(reward)
		var step := g.state.step
		var explored := g.state.explored(body)
		g.trace_signal()
		if not check(g.signal_target != null, "tracking starts on " + body):
			continue
		var first := g.signal_target
		g.scanner.tick(2.0)
		g.scanner.start()
		g.scanner.tick(2.0)
		check(g.scanner.revealed.has(first), "a stock scan reaches the first signal from the pad on " + body)
		g._set_foot(false)
		check(g.signal_target == null and g.state.expedition == body, "boarding hides the marker and keeps the field route on " + body)
		g.leave_ship()
		check(g.signal_target == first, "exiting the ship resumes the pinned route on " + body)
		var start := g.site.pad
		for signal_id: String in site["expedition"]["sites"]:
			var end: Vector3 = g.site.tags[signal_id]
			var slope := 0.0
			for sample in 48:
				var q := start.lerp(end, (sample + 1.0) / 48.0)
				slope = maxf(slope, g.site.normal_of(q.x, q.z, 2.0).angle_to(g.site.up_of(q.x, q.z)))
			check(rad_to_deg(slope) < 32.0, "%s follows walkable terrain (%.1f degrees)" % [signal_id, rad_to_deg(slope)])
			start = end
			if not check(g.signal_target != null and signal_id == g.signal_target.codex, "signal order on " + body):
				break
			var pos := g.site.transform * g.signal_target.pos
			check(g.destination() == pos and g.markers()[0].pos == pos, signal_id + " is marked at the actual model")
			g.hero.place(g.world.surface_point(pos + g.site.basis.x * 8.0), Vector3.FORWARD)
			g.scanner.tick(2.0)
			check(g.scanner.start() and g.scanner.target == g.signal_target, "the scanner follows " + signal_id)
			g.scanner.tick(2.0)
			check(g.state.codex.has(signal_id), "new entry for " + signal_id)
			if body == "earth" and signal_id == site["expedition"]["sites"][0]:
				g.save_now()
				var halfway := GameState.read()
				check(halfway != null and halfway.expedition == body and halfway.codex.has(signal_id), "the chosen expedition and partial readings persist")
				var legacy: Dictionary = halfway.to_dict()
				legacy.erase("expedition")
				var older := GameState.new()
				older.from_dict(legacy)
				check(older.expedition.is_empty() and older.codex.has(signal_id), "older saves keep discoveries without selecting an expedition")
				g.load_game(halfway)
				g.begin(true)
				check(g.signal_target != null and g.signal_target.codex == site["expedition"]["sites"][1], "reloading resumes at the unread signal")
			check(g.state.explored(body) > explored, "each scan advances exploration on " + body)
			explored = g.state.explored(body)
		completed += 1
		check(g.state.expeditions_done() == completed, "field log entry for " + body)
		check(g.state.expedition.is_empty() and g.signal_target == null and g.state.step == step, "the original objective returns on " + body)
		g.scanner.start()
		g.scanner.tick(2.0)
		check(g.state.count(reward) == before + 4, "a repeat scan cannot farm the reward on " + body)
		await process_frame
	g.save_now()
	var loaded := GameState.read()
	check(loaded != null and loaded.expeditions_done() == 6, "all six expeditions survive a reload")
	GameState.erase()
	g.queue_free()
	await process_frame

func test_fittings() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	var ship := g.ship
	check(not ship._kit.visible, "the starter ship draws no extra geometry")
	var parts := Props.meshes(ship._kit)
	check(parts.size() == 1 and parts[0].mesh.get_surface_count() == 1, "a single surface for the hull fittings")
	var arrays := parts[0].mesh.surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var ids := {}
	var split := 0
	for i in range(0, indices.size(), 3):
		var id := roundi(uv[indices[i]].x)
		ids[id] = true
		for j in [1, 2]:
			split += int(roundi(uv[indices[i + j]].x) != id)
	check(split == 0 and ids.size() == 9 and ids.has(1) and ids.has(9), "the imported ship retains all nine fittings")
	for item: String in Db.table("items"):
		g.state.add(item, 300)
	var levels := Vector3.ZERO
	for id: String in ["engine", "drive", "shield"]:
		var next := g.state.next_tier(id)
		while not next.is_empty():
			check(next.has("fitting"), "Workshop describes " + next["name"])
			if not check(g.state.buy(id), "install " + next["name"]):
				break
			levels[["drive", "engine", "shield"].find(id)] += 1.0
			check(ship._kit.visible and ship._hardware.get_shader_parameter("installed") == levels, "correct ship equipment for " + next["name"])
			next = g.state.next_tier(id)
	g.new_game()
	check(not ship._kit.visible, "new game removes the previous ship upgrades")
	g.queue_free()
	await process_frame

func test_frontview() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	var was := Settings.cockpit
	var quality := Quality.level
	Settings.set_value("cockpit", true)
	Quality.level = "high"
	for body: String in ["mars", "titan", "moon"]:
		var d := Db.site(body)
		g._enter(body, d["lon"], d["lat"])
		g._park_on_pad()
		g._set_foot(true)
		g.hero.place(g.site.point("pad"), Vector3.FORWARD)
		g.cam.switch(CameraRig.Mode.FOOT, 0.0)
		g.step(1.0 / 30.0)
		check(not g.cam.in_cockpit and not g.ship.console.visible, "no cockpit on foot on " + body)
		var windy := body != "moon"
		check(g.drifting.wind.visible == windy and (g.world.gust > 0.0) == windy, "only a world with air has drifting dust on " + body)
		Quality.level = "low"
		g.drifting.tick(g.world, g.cam.position)
		check(not g.drifting.wind.visible, "low graphics skip blowing dust on " + body)
		Quality.level = "high"
		g.trace_signal()
		check(Sfx._pick(g) == "expedition", "tracking a signal changes the score on " + body)
		g._set_foot(false)
		check(Sfx._pick(g) != "expedition", "boarding restores the local score on " + body)
		g.cam.switch(CameraRig.Mode.SHIP, 0.0)
		g.cam.update(0.1, Vector2.ZERO)
		check(not g.cam.in_cockpit, "the landed view stays outside on " + body)
		g.ship.place_flying(g.ship.position + g.ship.basis.y * 100.0, g.ship.basis, 100, 0.5)
		g.cam.update(0.1, Vector2.ZERO)
		check(g.cam.in_cockpit and g.ship.console.visible and not g.cam.get_cull_mask_value(Ship.EXTERIOR_LAYER), "the pilot sees the interior on " + body)
		check(g.cam.position.distance_to(g.ship.transform * Ship.PILOT) < 0.001 and g.cam.forward().dot(g.ship.forward()) > 0.99, "eyes follow the nose of the ship on " + body)
		var wings := g.ship.body_node.find_child("Wings", true, false) as MeshInstance3D
		check(wings != null and wings.mesh.get_aabb().size.x > 10.0 and wings.layers & g.cam.cull_mask != 0,
				"the wings are still drawn through the cockpit windows on " + body)
		for side: float in [-1.0, 1.0]:
			g.cam.update(0.1, Vector2(5.0 * side, 0.0))
			var local := g.ship.basis.transposed() * g.cam.forward()
			check(side * local.x > 0.9 and local.z > 0.2, "%s: the pilot can see past ninety degrees through either window" % body)
		Settings.cockpit = false
		g.cam.update(0.1, Vector2.ZERO)
		check(not g.cam.in_cockpit and not g.ship.console.visible and g.cam.get_cull_mask_value(Ship.EXTERIOR_LAYER), "return to the exterior in flight on " + body)
		Settings.cockpit = true
		await process_frame
	# Drive widens the view in both cameras and gives it back on return to manual flight.
	var shake := Settings.shake
	Settings.shake = false
	for cockpit: bool in [false, true]:
		Settings.cockpit = cockpit
		g.ship.phase = Ship.Phase.FLY
		g.ship.speed = 300.0
		for i in 120:
			g.cam.update(1.0 / 60.0, Vector2.ZERO)
		var cruise := g.cam.fov
		g.cam.update(1.0 / 60.0, Vector2(1.25, -0.21))
		var side := g.cam._free
		for i in 300:
			g.cam.update(1.0 / 60.0, Vector2.ZERO)
		check(g.cam._free.is_equal_approx(side) and g.cam.can_look_ahead(), "the view holds in flight with no input")
		g.ship.phase = Ship.Phase.DRIVE
		g.ship.drive_elapsed = 5.0
		g.ship.speed = 5.0e5
		for i in 120:
			g.cam.update(1.0 / 60.0, Vector2.ZERO)
		check(g.cam.fov > cruise + 15.0 and g.cam._free.is_equal_approx(side),
				"Drive widens the %s view without taking away the side view" % ("cockpit" if cockpit else "chase"))
		g.cam.look_ahead()
		g.cam.update(1.0 / 60.0, Vector2.ZERO)
		check(g.cam._free.length() > side.length() * 0.98, "look ahead starts gently")
		for i in 60:
			g.cam.update(1.0 / 60.0, Vector2.ZERO)
		check(g.cam._free.length() > side.length() * 0.2 and g.cam._free.length() < side.length() * 0.7,
				"look ahead is partway through after a second")
		g.cam.update(1.0 / 60.0, Vector2(-0.62, 0.2))
		var held := g.cam._free
		for i in 120:
			g.cam.update(1.0 / 60.0, Vector2.ZERO)
		check(g.cam._free.is_equal_approx(held), "a new look input interrupts the return")
		g.cam.look_ahead()
		for i in 240:
			g.cam.update(1.0 / 60.0, Vector2.ZERO)
		check(not g.cam.can_look_ahead() and (not cockpit or g.cam.forward().dot(g.ship.forward()) > 0.9999),
				"look ahead eases all the way forward in either view")
		g.ship.phase = Ship.Phase.FLY
		g.ship.speed = 300.0
		for i in 120:
			g.cam.update(1.0 / 60.0, Vector2.ZERO)
		near(g.cam.fov, cruise, 0.05, "zoom settles back to the cruising view")
		if cockpit:
			g.world.camera_alt = 2.0e5
			g.cam.update(1.0 / 60.0, Vector2.ZERO)
			check(g.cam.near <= 0.12 and g.cam.far / g.cam.near <= 8.0e6 + 1.0,
					"the cockpit keeps a valid frustum above the atmosphere")
	Settings.shake = shake
	Quality.level = quality
	Settings.cockpit = was
	g.queue_free()
	await process_frame

func test_salvage() -> void:
	GameState.erase()
	var st := GameState.new()
	var old := st.to_dict()
	old.erase("meridian")
	st.meridian.accept()
	st.from_dict(old)
	check(st.meridian.stage == Meridian.Stage.UNASSIGNED, "pre-salvage saves have a full wreck")
	st.expedition = "earth"
	st.add("titanium", 9)
	var m := st.meridian
	check(not m.identify() and not m.recover() and not m.install(), "no steps before the briefing")
	check(m.accept() and not m.accept(), "a single assignment")
	check(not m.cut(true, 9.0) and m.cut_seconds == 0.0, "read the registry before cutting")
	check(m.identify() and not m.identify(), "identify Meridian once")
	check(not m.cut(false, 10.0) and m.cut_seconds == 0.0, "cutting a sealed compartment is unsafe")
	check(not m.cut(true, 1.25) and not m.recover(), "a partial cut leaves the relay in place")
	check(st.write(), "write the unfinished cut")
	st = GameState.read()
	m = st.meridian
	check(is_equal_approx(m.cut_seconds, 1.25) and m.stage == Meridian.Stage.IDENTIFIED, "the groove survives a restart")
	check(m.cut(true, Meridian.CUT_SECONDS - 1.25) and not m.cut(true, 1.0), "open the vented hatch once")
	check(st.write() and GameState.read().meridian.stage == Meridian.Stage.OPEN, "leave before lifting the relay")
	check(m.recover() and not m.recover() and st.write(), "taking the relay empties its mount")
	st = GameState.read()
	check(st.meridian.stage == Meridian.Stage.ABOARD and not st.meridian.recover(), "a recovered part cannot respawn")
	check(st.expedition == "earth" and st.count("titanium") == 9, "expedition and spendable cargo are independent")
	check(st.meridian.install() and st.write(), "restore Flight Control")
	m = GameState.read().meridian
	check(m.stage == Meridian.Stage.INSTALLED and not m.install() and not m.accept(), "no second installation or payment")
	m.restore({"stage": "IDENTIFIED", "cut": -3.0})
	check(m.cut_seconds == 0.0, "invalid elapsed time cannot add work")
	m.restore({"stage": "unknown", "cut": 100})
	check(m.stage == Meridian.Stage.UNASSIGNED and m.cut_seconds == 0.0, "unknown records give no free reward")
	GameState.erase()

func test_saves() -> void:
	GameState.erase()
	check(GameState.read() == null, "no save, nothing to read")
	var a := GameState.new()
	a.step = Db.step_index("mars_res")
	a.step_progress = 2.5
	a.add("titanium", 7)
	a.tiers = {"drive": 1, "jet": 2}
	a.learn("mars")
	a.shards = ["moon"]
	a.play_time = 1234.5
	a.body = "mars"
	a.on_foot = true
	a.accent = 3
	a.runs = {"moon": 61.25}
	a.foot = {"bp": [0.25, -0.5, 0.8291], "yaw": 1.5}
	a.sol_time = 99.5
	check(a.write(), "save is written")
	var b := GameState.read()
	if check(b != null, "save is read back"):
		var plain := func(s: GameState) -> Variant: return JSON.parse_string(JSON.stringify(s.to_dict()))
		check(plain.call(a) == plain.call(b), "and holds the same: %s / %s" % [a.to_dict(), b.to_dict()])
		check(b.count("titanium") == 7 and b.tier("jet") == 2, "counts are whole numbers again")
	a.play_time = 2000.0
	a.write()
	for junk: String in ["", "{", "[1,2]", "{\"step\":\"mars\"}"]:
		_put(GameState.path(), junk)
		var c := GameState.read()
		check(c != null and c.play_time == 1234.5, "a damaged save falls back to the one before (%s)" % junk)
	b = GameState.read()
	b.play_time = 3000.0
	b.write()
	check(GameState.read().play_time == 3000.0, "and the next save is good again")
	_put(GameState.path(), "{")
	check(GameState.read().play_time == 1234.5, "a damaged file never replaces the good one")
	_put(GameState.last(), "}")
	check(GameState.read() == null, "two damaged files are refused, not loaded")
	GameState.erase()
	check(not GameState.exists(), "erased")
	# what the first version of the game has left behind
	var file := GameState.folder + "save_data.json"
	check(not Legacy.there() and Legacy.hand_over(GameState.new()) == "", "nothing is there, nothing comes along")
	for junk: String in ["", "[1]", "{", "{}", '{"inventory": [3], "discoveries": 7, "unlocked_upgrades": null, "player": "x"}']:
		_put(file, junk)
		check(Legacy.hand_over(GameState.new()) == "", "nor from a damaged file (%s)" % junk)
		for f: String in [file, file + ".done"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	var first := {"version": 1, "credits": 900, "dominant_body": "Moon", "ship_state": {"position": [1.0, 2.0, 3.0]},
		"inventory": {"items": {"iron_ore": 14, "steel_plate": 3, "he3": 250, "silicate": 9, "carbon": "many", "ice": -4}, "max_slots": 20, "max_mass": 250.0},
		"unlocked_upgrades": {"mining_speed": 2, "suit_o2_tank": 9, "warp": 1},
		"discoveries": {"iron_ore_deposit": {"planet_id": "Moon"}, "crystal": {"planet_id": "Krypton"}, "x": 5}}
	for shape in 3:                           # as it was written, half written with a copy beside it, and in the older shape
		for f: String in [file, file + ".bak", file + ".done", file + ".bak.done"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
		if shape == 2:
			_put(file, JSON.stringify({"player": {"inventory": first["inventory"]["items"], "upgrades": first["unlocked_upgrades"], "discoveries": first["discoveries"]}}))
		else:
			_put(file, JSON.stringify(first) if shape == 0 else "{")
			if shape == 1:
				_put(file + ".bak", JSON.stringify(first))
		check(Legacy.there(), "an old journey is noticed (%d)" % shape)
		var s := GameState.new()
		var said := Legacy.hand_over(s)
		check(s.count("iron") == 20 and s.count("helium") == Legacy.MOST and s.count("ice") == 0 and s.count("carbon") == 0 and s.items.size() == 2, "its ore comes along (%s)" % [s.items])
		check(s.tier("laser") == 2 and s.tier("oxygen") == 3 and s.tiers.size() == 2, "its equipment too, as far as there is such a thing (%s)" % [s.tiers])
		check(s.codex.has("moon") and s.codex.has("iron") and not s.codex.has("krypton"), "and what it had discovered (%s)" % [s.codex.keys()])
		check(said.contains("20 Iron") and said.contains("mining beam") and s.step == 0, "it says so, and the story begins at the beginning (%s)" % said)
		check(not Legacy.there() and Legacy.hand_over(GameState.new()) == "", "only once")

func _put(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)

# ---------------------------------------------------------------- real sky, real distances

func _at(jd: float) -> SolarSystem:
	var s := SolarSystem.new()
	s._place(JSON.parse_string(FileAccess.get_file_as_string("res://data/bodies.json")), jd)
	return s

func _au(s: SolarSystem, a: String, b: String) -> float:
	return s.distance(a, b) / SolarSystem.KM / SolarSystem.AU_KM

func _apart(s: SolarSystem, from: String, a: String, b: String) -> float:
	var u := D3.normalized(D3.sub(s.bodies[a].pos, s.bodies[from].pos))
	var v := D3.normalized(D3.sub(s.bodies[b].pos, s.bodies[from].pos))
	return rad_to_deg(acos(clampf(D3.dot(u, v), -1.0, 1.0)))

func test_astronomy() -> void:
	var s := _at(J2000)
	near(_au(s, "earth", "sun"), 0.9833, 0.001, "Earth to Sun, 1 January 2000")
	near(_au(s, "mars", "sun"), 1.3912, 0.005, "Mars to Sun, 1 January 2000")
	near(_au(s, "jupiter", "sun"), 4.965, 0.02, "Jupiter to Sun, 1 January 2000")
	s = _at(2452878.91)
	near(_au(s, "earth", "mars"), 0.3727, 0.002, "Mars at its closest in 60 000 years, 27 August 2003")
	s = _at(2459205.25)
	check(_apart(s, "earth", "jupiter", "saturn") < 0.35, "Jupiter and Saturn meet in the sky, 21 December 2020 (%.2f deg)" % _apart(s, "earth", "jupiter", "saturn"))
	s = _at(2457217.99)
	near(_au(s, "pluto", "sun"), 32.9, 0.3, "Pluto to Sun when New Horizons flew by, 14 July 2015")
	s = _at(2457987.27)
	check(_apart(s, "earth", "sun", "moon") < 1.6, "solar eclipse, 21 August 2017 (%.2f deg)" % _apart(s, "earth", "sun", "moon"))
	s = SolarSystem.new()
	near(s.distance("earth", "moon") / SolarSystem.KM, 384400.0, 29000.0, "Earth to Moon in km")
	for id: String in s.bodies:
		var b: SolarSystem.Body = s.bodies[id]
		near(D3.length(b.pole), 1.0, 1e-9, id + " pole is a unit vector")
		var ll := Vector2(33.0, -21.0)
		var back := SolarSystem.lonlat_from_dir(b, SolarSystem.dir_from_lonlat(b, ll.x, ll.y))
		check(back.distance_to(ll) < 0.001, id + " longitude and latitude survive the round trip")

# ---------------------------------------------------------------- ground

func test_terrain() -> void:
	var sol := SolarSystem.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for id: String in Db.table("sites"):
		var b := sol.get_body(id)
		var f := HeightField.load_body(b, false)
		var lim := f.bounds()
		var worst := 0.0
		var out := 0
		for i in 2600:
			var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			if i % 2 == 0:                       # half of them right on the seams of the cube
				d = Vector3(1.0, 1.0 + rng.randf_range(-1e-5, 1e-5), rng.randf_range(-1.0, 1.0)).normalized()
				d = [d, Vector3(d.z, d.x, -d.y), Vector3(-d.y, d.z, d.x)][i / 2 % 3]
			var side := d.cross(Vector3(0.3, 0.8, 0.5)).normalized() / b.radius      # one metre
			var a := D3.normalized(D3.v(d.x, d.y, d.z))
			var c := D3.normalized(D3.v(d.x + side.x, d.y + side.y, d.z + side.z))
			var h0 := f.height_dir(a)
			var h1 := f.height_dir(c)
			if f.sea:                            # the water hides what is below it
				h0 = maxf(h0, 0.0)
				h1 = maxf(h1, 0.0)
			worst = maxf(worst, absf(h1 - h0))
			if is_nan(h0) or h0 < lim.x - 1.0 or h0 > lim.y + 1.0:
				out += 1
		check(out == 0, "%s: heights stay within bounds (%d did not)" % [id, out])
		check(worst < 4.0, "%s: no cracks, biggest step over one metre is %.2f m" % [id, worst])

# ---------------------------------------------------------------- frame rate

func test_governor() -> void:
	Settings.quality = "high"
	Settings.fps = 60
	Quality.refresh()
	var top := Quality.scale
	var play := func(ms: float, seconds: float) -> void:
		for i in int(seconds * 1000.0 / ms):
			Quality.watch(ms / 1000.0)
	play.call(16.7, 40.0)
	check(Quality.scale == top, "full resolution while the phone keeps up")
	play.call(24.0, 8.0)
	check(Quality.scale < top, "too slow: resolution gives way (%.2f)" % Quality.scale)
	play.call(24.0, 60.0)
	near(Quality.scale, 0.5, 0.001, "but never below half")
	check(Quality._slow > 9.0, "still too slow: time for a lower level")
	play.call(16.7, 400.0)
	near(Quality.scale, top, 0.001, "and it comes back when there is room again")
	await _steps_down()
	await _fills_up()
	Settings.quality = "auto"
	Settings.tuned = ""
	Quality.refresh()

## A lower level in the middle of the game: fewer pixels, not more, and less in the grass without a gap in it.
func _steps_down() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	g.locked = 0.0
	Settings.quality = "auto"
	Settings.tuned = "high"
	Quality.apply_all(g.world, root)
	g.step(1.0 / 30.0)
	g.scatter.fill_now(g.cam.position)
	var cells := g.scatter._cells.size()
	Quality.scale = 0.5
	Quality.apply_view(root)
	Settings.tuned = "medium"
	Quality.apply_all(g.world, root, true)
	near(root.scaling_3d_scale, 0.5, 0.001, "a lower level never means more pixels")
	check(g.world.clip.n == Quality.SET["medium"]["quads"], "it means coarser ground")
	var tuft: Dictionary = g.scatter._layers[0].d
	check(g.scatter._layers[0].count == g.scatter._how_many(tuft) and g.scatter._layers[0].count < int(tuft["n"]) * 0.7, "and fewer plants (%d of %d places)" % [g.scatter._layers[0].count, tuft["n"]])
	var least := cells
	var took := 0.0
	var old := func() -> int: return g.scatter._cells.values().filter(func(c: Scatter.Cell) -> bool: return c.count != g.scatter._layers[c.layer].count).size()
	while took < 20.0 and int(old.call()) > 0:
		g.scatter.update(g.cam.position, 1.0 / 30.0)
		least = mini(least, g.scatter._cells.size())
		OS.delay_msec(4)
		took += 1.0 / 30.0
	check(int(old.call()) == 0 and least > cells * 0.95, "one patch after the other, without gaps (%.1f s, %d of %d there at the worst)" % [took, least, cells])
	Quality.scale = 0.5
	for i in 9000:
		Quality.watch(0.0167)
	near(Quality.scale, Quality.SET["medium"]["scale"], 0.001, "and the pixels come back once there is time for them")
	# another choice in the settings where no ground is loaded: on the way to another world
	for body: String in ["saturn", "io", "earth"]:
		var b := g.world.sol.get_body(body)
		g.world._fields.erase(body)
		if g.world.ref != b:
			g.world._switch(b, g.cam.position)
		g.world.field = null
		Settings.quality = "ultra" if Settings.quality != "ultra" else "low"
		Quality.apply_all(g.world, root)
		check(g.world.clip == null, "%s: no ground yet" % body)
		var warm := root.find_children("*", "Warmup", true, false)
		check(not warm.is_empty() and warm[-1].get_node("World").get_child_count() > 25, "%s: every shader is built all the same" % body)
		for i in 5:
			await process_frame
		check(root.find_children("*", "Warmup", true, false).is_empty(), "%s: and that comes to an end" % body)
		var d := Db.site(body)
		g._enter(body, d["lon"], d["lat"])
		g._park_on_pad()
		g.step(1.0 / 30.0)
		check(g.world.clip != null and g.world.clip.n == Quality.opt("quads"), "%s: then the ground comes, in the new way" % body)
	Quality.survived()
	g.queue_free()
	await process_frame

# ---------------------------------------------------------------- controls

## Keys, a gamepad and fingers, each for itself: they have to do the same, and do it once.
func test_controls() -> void:
	root.size = Vector2i(1280, 576)
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	g.set_process(false)
	var t := TouchLayer.new()
	t.game = g
	root.add_child(t)
	# Both touch events can arrive before the next game frame.
	g.locked = 0.0
	t.active = true
	t.tick(0.03)
	var button := t.pad("jump")
	t.press(2, button.c)
	t.release(2)
	t.feed(0.03)
	g.step(0.03)
	check(not g.hero.grounded and not g.hero.jetting and not g.controls.jump, "a tap shorter than a frame jumps without holding thrust")
	t.feed(0.03)
	g.step(0.03)
	check(not g.hero.jetting and g.hero.fuel == 1.0, "the same tap is consumed only once")
	var fly := func(seconds: float, hz := 30.0) -> void:
		for i in roundi(seconds * hz):
			t.feed(1.0 / hz)
			g.step(1.0 / hz)
			t.tick(1.0 / hz)
	var up_there := func(throttle: float, look := Basis.IDENTITY, speed := 0.0) -> void:
		g._set_foot(false)
		g.locked = 0.0
		g.dead = false
		g.ship.place_flying(g.world.surface_point(g.site.point("pad")) + g.world.up_at(g.site.point("pad")) * 900.0, look, speed, throttle)
		t.active = true
		t.tick(0.03)
	# Boost stays on through a long burn and restarts at the very next press.
	up_there.call(1.0)
	var burn := Controls.new()
	burn.boost = true
	var gaps := 0
	for tick in 600:
		g.ship.simulate(1.0 / 30.0, burn)
		gaps += int(not g.ship.boost)
	check(gaps == 0, "twenty seconds at full boost without a single cutout")
	burn.boost = false
	g.ship.simulate(1.0 / 30.0, burn)
	check(not g.ship.boost, "releasing boost returns to cruise")
	burn.boost = true
	g.ship.simulate(1.0 / 30.0, burn)
	check(g.ship.boost, "boost resumes immediately")
	g.set_course("moon")
	var guide := MarkerLayer.new()
	guide.game = g
	guide._marks = g.markers()
	guide._track_course(0.25)
	check(guide._route != null and guide._route.space and guide._estimate.begins_with("Drive "), "in manual flight the course takes priority over a local objective")
	g.drive()
	guide._track_course(0.25)
	check(guide._route == null, "Drive takes over from the manual flight guide")
	guide.free()
	g.step(1.0 / 30.0)
	var eta := g.ship.drive_eta
	g.step(1.0 / 30.0)
	check(eta > 1.0 and g.ship.drive_eta < eta, "the flight countdown starts as soon as Drive engages")
	g.controls.tap("land")
	g.step(1.0 / 30.0)
	check(g.ship.phase == Ship.Phase.FLY and g.course == "moon" and g.ship.drive_eta == 0.0, "take the helm with the landing key and keep the plotted course")
	g.drive()
	check(g.ship.phase == Ship.Phase.DRIVE and g.ship.drive_elapsed == 0.0, "drive can re-engage immediately with a fresh ETA")
	g.drive()
	g.course = ""
	up_there.call(0.25)
	var local := g.course_mark("earth")
	check(not local.space and absf(local.dist - g.ship.position.distance_to(g.site.point("pad"))) < 0.01, "the last leg uses local metres measured from the ship")
	check(Db.eta_text(59.5) == "1:00" and Db.eta_text(0.05) == "0:01", "ETAs round up through a minute boundary")
	# A common warp clock keeps the trails moving through changes in speed, even at the wrap.
	var trails: Array[float] = []
	for hz in [30, 120]:
		var warp := Warp.new()
		for target: float in [0.2, 1.0, 0.7, 0.1]:
			for tick in 6 * hz:
				var last := warp._travel
				warp.set_level(target, 0.0, 1.0 / hz)
				if fposmod(warp._travel - last, 16.0) > 1.4 / hz:
					check(false, "warp never skips ahead on a change of speed")
					break
		trails.append(warp._travel)
		warp.free()
	near(trails[0], trails[1], 0.0001, "warp travel at 30 and 120 Hz")
	var pulse := Warp.new()
	pulse.pulse(0.5)
	pulse.set_level(0.0, 0.0, 0.15)
	var far_pulse: float = pulse._mat.get_shader_parameter("pulse_pos")
	check(pulse.visible, "the disengage pulse stays visible while the trails fade")
	pulse.set_level(0.0, 0.0, 0.25)
	check(pulse._mat.get_shader_parameter("pulse_pos") < far_pulse, "the pulse travels toward the cockpit")
	pulse.set_level(0.0, 0.0, 0.5)
	check(not pulse.visible, "the pulse clears when the ship returns to manual flight")
	var path := Vector3.FORWARD.rotated(Vector3.UP, 0.7)
	pulse.aim_along(path, 0.05)
	check((-pulse.basis.z).angle_to(path) < 0.7 and (-pulse.basis.z).angle_to(path) > 0.2, "the warp vanishing point eases toward the flight path")
	pulse.aim_along(path, 2.0)
	check((-pulse.basis.z).is_equal_approx(path), "looking aside leaves the warp tunnel aligned to flight")
	pulse.free()
	# ---- hold to accelerate across input devices, then release to hover
	var speeds: Array[float] = []
	for hz: float in [30.0, 60.0, 120.0]:
		up_there.call(0.0)
		Input.action_press("sh_throttle_up")
		fly.call(0.5, hz)
		Input.action_release("sh_throttle_up")
		speeds.append(g.ship.speed)
		check(g.ship.throttle == 1.0 and g.ship.speed > 65.0, "holding R accelerates at %d Hz" % int(hz))
		fly.call(2.0, hz)
		check(g.ship.throttle == 0.0 and g.ship.vel.length() < 1.0, "releasing R slows to a hover at %d Hz" % int(hz))
	near(speeds[0], speeds[2], 3.0, "acceleration is consistent at 30 and 120 Hz")
	up_there.call(0.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	fly.call(0.5)
	check(g.ship.throttle > 0.95 and g.ship.speed > 65.0, "holding the right trigger accelerates")
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	fly.call(1.5)
	check(g.ship.throttle == 0.0 and g.ship.speed < 1.0, "left trigger brakes with the right held")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	up_there.call(0.0)
	fly.call(0.5)
	t.press(3, t.pad("forward").c)
	fly.call(0.25)
	var during := g.ship.speed
	fly.call(0.25)
	check(g.ship.speed > during and g.ship.throttle == 1.0, "holding Forward accelerates")
	t.release(3)
	fly.call(2.0)
	check(g.ship.throttle == 0.0 and g.ship.vel.length() < 1.0, "lifting a finger brakes to a hover")
	# Leaving with a field still loading must work. Approaching it must brake.
	var away := g.world.up_at(g.ship.position)
	var north := g.world.north_at(g.ship.position)
	up_there.call(1.0, Basis.looking_at((away + north * 0.3).normalized(), north))
	var field := g.world.field
	g.world.field = null
	var hand := Controls.new()
	hand.throttle = 1.0
	var initial := g.world.altitude(g.ship.position)
	for i in 30:
		g.ship.simulate(1.0 / 30.0, hand)
	check(g.world.altitude(g.ship.position) > initial + 50.0, "an outbound pilot can climb before terrain has loaded")
	g.ship.basis = Basis.looking_at(-away, north)
	for i in 30:
		g.ship.simulate(1.0 / 30.0, hand)
	check(g.ship.speed < 25.0, "the same missing terrain still limits an inbound pilot")
	g.world.field = field
	# Keep holding through the atmosphere. The warp effects come up in free flight.
	up_there.call(0.0, Basis.looking_at((away + north * 0.3).normalized(), north))
	Input.action_press("sh_throttle_up")
	fly.call(90.0)
	Input.action_release("sh_throttle_up")
	var from_earth := D3.length(g.world.body_offset(g.world.sol.get_body("earth"), g.ship.position)) / SolarSystem.KM / SolarSystem.AU_KM
	check(g.ship.phase == Ship.Phase.FLY and g.ship.free_warp() > 0.5 and g.warp.level > 0.5, "free flight develops warp trails without a plotted course")
	check(g.ship.speed < 0.27 * Ship.BY_HAND * g.ship.engine_mult and from_earth > 0.02 and from_earth < 1.0, "manual flight leaves Earth and keeps a top speed (%.2f AU out)" % from_earth)
	fly.call(5.0)
	check(g.ship.free_warp() == 0.0 and g.ship.speed < 1.0, "releasing thrust drops out of free warp and slows to a hover")
	g._on_reference("earth")
	g._enter("earth", Db.site("earth")["lon"], Db.site("earth")["lat"])
	# ---- the stick
	var turned := {}
	for how: String in ["keys", "gamepad", "finger"]:
		up_there.call(0.5, Basis.IDENTITY, 120.0)
		match how:
			"keys": Input.action_press("sh_right")
			"gamepad": _axis(JOY_AXIS_LEFT_X, 1.0)
			"finger":
				t.press(1, Vector2(150, 430))
				t.drag(1, Vector2(290, 430))
		var from := g.ship.forward()
		fly.call(1.0)
		Input.action_release("sh_right")
		_axis(JOY_AXIS_LEFT_X, 0.0)
		t.release(1)
		turned[how] = rad_to_deg(from.signed_angle_to(g.ship.forward(), -g.world.up_at(g.ship.position)))
	check(turned["keys"] > 25.0 and absf(turned["keys"] - turned["gamepad"]) < 1.0 and absf(turned["keys"] - turned["finger"]) < 1.0, "a second of full right turns the ship by the same angle (%s)" % str(turned))
	# ---- "Level the ship by itself"
	var up := g.world.up_at(g.ship.position)
	var level := func() -> float: return absf(rad_to_deg(atan2(g.ship.basis.x.dot(g.world.up_at(g.ship.position)), g.ship.basis.y.dot(g.world.up_at(g.ship.position)))))
	var nose := func() -> float: return rad_to_deg(asin(g.ship.forward().dot(g.world.up_at(g.ship.position))))
	var tilted := Basis(Vector3.BACK, deg_to_rad(40.0))
	for on: bool in [true, false]:
		Settings.auto_level = on
		up_there.call(0.4, tilted, 100.0)
		fly.call(3.0)
		check(level.call() < 3.0 if on else level.call() > 35.0, "levelling %s: tilted by 40 degrees and left alone, 3 s later %.0f" % ["on" if on else "off", level.call()])
		up_there.call(0.0, Basis(Vector3.RIGHT, deg_to_rad(25.0)), 0.0)
		fly.call(4.0)
		check(nose.call() < 8.0 if on else nose.call() > 20.0, "levelling %s: nose up by 25 degrees in the hover, 4 s later %.0f" % ["on" if on else "off", nose.call()])
		# whatever is chosen, the ship looks after itself
		up_there.call(0.6, Basis(Vector3.RIGHT, deg_to_rad(-35.0)), 150.0)
		var least := INF
		for i in 450:
			fly.call(1.0 / 30.0)
			least = minf(least, g.world.altitude(g.ship.position) - g.world.surface_height(g.ship.position))
		check(least > 3.0 and g.ship.hull > 0.99 and not g.dead, "levelling %s: nose down to the ground at 150 m/s: %.0f m left, hull %.2f" % ["on" if on else "off", least, g.ship.hull])
	Settings.auto_level = true
	t.queue_free()
	g.queue_free()
	await process_frame

## How soon rocks and plants are there after the camera was set down somewhere else. The workers get all the time they
## need, so this is only about how fast they are given something to do.
func _fills_up() -> void:
	Settings.quality = "high"
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	g.set_process(false)
	var there := func() -> int:
		var n := 0
		for c: Scatter.Cell in g.scatter._cells.values():
			n += c.node.multimesh.instance_count if c.node.multimesh else 0
		return n
	for body: String in ["mars", "earth"]:
		var d := Db.site(body)
		g._enter(body, d["lon"], d["lat"])
		g._park_on_pad()
		g._set_foot(true)
		g.leave_ship()
		g.locked = 0.0
		g.step(1.0 / 30.0)
		g.scatter.fill_now(g.cam.position)
		var all: int = there.call()
		g.scatter.clear()
		g.scatter.set_body(body, g.site)
		var seen: Array[int] = []
		for i in 150:
			g.scatter.update(g.cam.position, 1.0 / 30.0)
			for t: int in g.scatter._tasks:
				while not WorkerThreadPool.is_task_completed(t):
					OS.delay_usec(50)
			if i in [29, 89, 149]:
				seen.append(there.call())
		check(seen[1] > all * 0.8 and seen[2] == all, "%s: the scenery is there within five seconds (%s after 1, 3 and 5 s, of %d)" % [body, str(seen), all])
	g.queue_free()
	await process_frame

func _axis(a: JoyAxis, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = v
	Input.parse_input_event(e)
	Input.flush_buffered_events()

## The numbers a player can copy in the settings, to report how the game runs on their phone.
func test_gauge() -> void:
	Settings.fps = 60
	Settings.quality = "auto"
	Quality.refresh()
	Gauge.reset()
	check(Gauge.in_short() == "Play for a while first" and Gauge.report().count("|---") == 9, "it can be asked before there is anything to say")
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	var feed := func(ms: float, n: int) -> void:
		for i in n:
			Gauge.tick(g, ms / 1000.0)
	feed.call(16.6, 940)
	feed.call(27.0, 50)
	feed.call(70.0, 10)
	var p: Gauge.Part = Gauge.parts.get("earth, on foot")
	if check(p != null and Gauge.parts.size() == 1 and p.frames == 1000, "it knows who walks where (%s)" % [Gauge.parts.keys()]):
		near(p.within(0.5), 16.6, 0.5, "half of the frames")
		near(p.within(0.94), 16.6, 0.5, "94 % of them")
		near(p.within(0.95), 27.0, 0.51, "95 %")
		near(p.within(0.995), 70.0, 0.51, "the last few")
		near(p.worst, 70.0, 0.01, "the worst")
		check(p.late == 60, "60 of them came late (%d)" % p.late)
	Quality.scale = 0.5
	Quality.headroom = 0.83
	g.on_foot = false
	for how: Array in [[Ship.Phase.LANDED, 0.0, "earth, standing"], [Ship.Phase.TAKEOFF, 9.0, "earth, taking off"], [Ship.Phase.FLY, 900.0, "earth, flying"],
			[Ship.Phase.FLY, 90000.0, "in space"], [Ship.Phase.DRIVE, 1e6, "travelling"], [Ship.Phase.LANDING, 200.0, "earth, landing"]]:
		g.ship.phase = how[0]
		g.ship.ground = how[1]
		feed.call(250.0, 3)
		check(Gauge.parts.has(how[2]) and Gauge.parts[how[2]].frames == 3, "%s has a line of its own" % how[2])
	check(is_equal_approx(p.scale / p.frames, Quality.SET[Quality.level]["scale"]) and is_equal_approx(Gauge.all.least, 0.5) and is_equal_approx(Gauge.all.heat, 0.83), "it notes the resolution and the heat")
	check(is_equal_approx(Gauge.parts["travelling"].within(0.5), 250.0), "a very long frame is not made shorter")
	var lines := Gauge.report().split("\n")
	var rows := Array(lines).filter(func(l: String) -> bool: return l.begins_with("|"))
	check(rows.size() == 2 + 1 + 7 and rows.all(func(l: String) -> bool: return l.count("|") == 10), "the report is a table: a line for everything and one for each (%d)" % rows.size())
	check(rows[2].begins_with("| everything") and rows[3].begins_with("| earth, on foot"), "the longest comes first")
	print("  " + "\n  ".join(lines))
	Gauge.reset()
	Quality.headroom = 0.0
	Quality.refresh()
	g.queue_free()
	await process_frame

# ---------------------------------------------------------------- places

func test_sites() -> void:
	root.size = Vector2i(1280, 576)
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	for body: String in Db.table("sites"):
		var d := Db.site(body)
		if g.site:
			g._on_reference(body)
		g._enter(body, d["lon"], d["lat"])
		g._park_on_pad()
		g._set_foot(true)
		g.leave_ship()
		g.locked = 0.0
		for i in 40:
			g.step(1.0 / 30.0)
		if not check(g.site != null and g.world.ref.id == body, "%s: site is built" % body):
			continue
		var gap := g.world.altitude(g.hero.position) - g.world.ground_height(g.hero.position)
		check(gap > -0.4 and gap < 2.5, "%s: the astronaut stands on the ground (%.2f m)" % [body, gap])
		check(g.ship.phase == Ship.Phase.LANDED, "%s: the ship is parked" % body)
		check(g.site.deposits.size() >= (d["deposits"] as Array).size() if "deposits" in g.site else true, "%s: deposits are there" % body)
		for tag: String in _tags(body):
			var p := g.site.point(tag)
			var h := g.world.altitude(p) - g.world.surface_height(p)
			check(absf(h) < 60.0, "%s: '%s' is near the ground (%.1f m)" % [body, tag, h])
		for high: float in [9.0, 60.0]:
			_drop(g, high, body)
		_walk(g, body)
		await process_frame                    # what the last world left behind is gone now
		_painted(g, body)
		if d.has("run"):
			_survey_clearance(g, body)
		if g.site.lava_radius > 0.0:
			_lava(g, body)
		if body == "earth":
			_scan(g, g.ship.position + g.ship.basis.x * 7.0, "horizon")
			g.scatter.fill_now(g.hero.position)
			var tree := g.scatter.nearest_tree(g.hero.position, 2000.0)
			if check(tree != Vector3.INF, "there are trees at Adelaide"):
				_scan(g, tree + g.ship.basis.x * 4.0, "gumtree")
	g.queue_free()
	await process_frame

## The ship should be able to follow the line through the centres, with room to
## line up before the start and pull away after the finish.
func _survey_clearance(g: Game, body: String) -> void:
	var finished := g.state.finished
	g.state.finished = true
	g._make_run()
	g.state.finished = finished
	if not check(g.run != null and g.run.timed, "%s: has its survey course" % body):
		return
	var points: Array[Vector3] = []
	for p in g.run.points:
		points.append(g.site.transform * p)
	points.push_front(points[0] + points[1].direction_to(points[0]) * 150.0)
	points.append(points[-1] + points[-2].direction_to(points[-1]) * 150.0)
	var low := INF
	var leg := 0
	for i in range(1, points.size()):
		for j in 41:
			var at := points[i - 1].lerp(points[i], j / 40.0)
			var clear := g.world.altitude(at) - g.world.barrier(at)
			if clear < low:
				low = clear
				leg = i
	check(low > SurveyRun.RADIUS + 3.0, "%s: room to fly leg %d of the survey course (%.1f m)" % [body, leg, low])

## What lies and stands on the ground: solid where it looks solid, not where people walk, and there on a slow phone, too.
func test_stones() -> void:
	var known := Db.table("outcrops")
	var lib := Scatter.library()
	for k: String in known:
		var m: Mesh = lib.get(k)
		if not check(m != null and lib.has(k + "_lo"), "%s: there is a model of it, and a plainer one" % k):
			continue
		var box := m.get_aabb()
		var out := 0.0
		var top := 0.0
		var cover := 0.0
		for b: Array in known[k]["solid"]:
			var mid := Vector3(b[0], b[1], b[2])
			var half := Vector3(b[3], b[4], b[5])
			var over := (mid + half - box.end).max(box.position - mid + half)
			out = maxf(out, maxf(over.x, over.z))
			top = maxf(top, mid.y + half.y)
			cover += half.x * half.z * 4.0
		check(out < 0.35, "%s: what is solid does not stick out of it (%.2f m)" % [k, out])
		check(absf(top - box.end.y) < 0.8 and cover > box.size.x * box.size.z * 0.3, "%s: but it fills it (%.1f of %.1f m high, %.0f of %.0f m2)" % [k, top, box.end.y, cover, box.size.x * box.size.z])
		check(absf(float(known[k]["size"][0]) - box.size.x) < 0.3 and absf(float(known[k]["size"][2]) - box.size.z) < 0.3, "%s: data/outcrops.json belongs to this model" % k)
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	Settings.quality = "low"
	Quality.apply_all(g.world, root)
	for body: String in Db.table("scatter"):
		for l: Dictionary in Db.table("scatter")[body]["layers"]:
			g.scatter.amount = Quality.SET["low"]["scatter"]
			var left := float(g.scatter._how_many(l)) / float(l["n"])
			if known.has(l["m"][0]):
				check(left == 1.0, "%s: a slow phone shows every one of the big shapes" % body)
			elif float(l["range"]) > 600.0 and l["m"][0] is not String:
				check(left > 0.55, "%s: and most of the boulders seen from afar (%.0f %%)" % [body, left * 100.0])
			elif float(l["range"]) < 100.0:
				check(left < 0.25, "%s: it does without gravel first (%.0f %%)" % [body, left * 100.0])
	Settings.quality = "high"
	Quality.apply_all(g.world, root)
	for body: String in Db.table("scatter"):
		if body == "earth":
			continue                               # there are buildings between the pad and the trees
		var d := Db.site(body)
		g._enter(body, d["lon"], d["lat"])
		g._park_on_pad()
		var pad := g.site.transform * g.site.pad
		var way_out: Array[Vector3] = []
		for t in g.site.things:
			way_out.append(g.site.transform * t.pos)
		if g.site.relay:
			way_out.append(g.site.transform * g.site.relay.position)
		var rocks := Colliders.new()
		for p: Dictionary in g.site.data.get("rocks", []):
			var one := g.site.solids.shapes.size()
			g.site._outcrop(p)                 # once more, only to know which of the solid shapes are rocks
			rocks.shapes.append_array(g.site.solids.shapes.slice(one))
			g.site.solids.shapes.resize(one)
		var blocked: Array[String] = []
		var steps := 0
		for goal in way_out:
			var n := int(pad.distance_to(goal) / 1.5)
			for i in range(1, n - 2):
				var p := g.world.surface_point(pad.lerp(goal, float(i) / n))
				g.scatter.survey(p, 12.0, true)
				steps += 1
				for a: Array in [[g.site.transform, rocks]] + g.scatter.around(p, 12.0):
					var xf: Transform3D = a[0]
					var local := xf.affine_inverse() * p
					if (a[1] as Colliders).resolve(local, 0.45, 1.7, 0.45)["hit"]:
						blocked.append("%d m out" % roundi(p.distance_to(pad)))
		check(steps > 40 and blocked.is_empty(), "%s: nothing solid between the ship and what there is to see, in %d steps %s" % [body, steps, blocked.slice(0, 4)])
		if d.has("paint"):
			_bare(g, body, d["paint"])
		await process_frame
	g.queue_free()
	Settings.quality = "auto"
	await process_frame

## Tracks and swept places on the picture of a landing site stay free of stones.
func _bare(g: Game, body: String, paint: Dictionary) -> void:
	var f := "res://assets/sites/%s.png" % body
	if not check(ResourceLoader.exists(f), "%s: the picture of the site is there" % body):
		return
	if not paint.has("bare"):
		return
	var pic: Image = load("res://assets/sites/%s_m.webp" % body)
	var n := pic.get_width()
	var white := 0
	for i in n * n:
		white += int(pic.get_pixel(i % n, i / n).r > 0.5)
	check(n == pic.get_height() and white > 100 and white < n * n * 0.6, "%s: it says where the ground is bare (%.1f %%)" % [body, 100.0 * white / (n * n)])
	g.scatter.fill_now(g.site.transform * g.site.on_ground(paint["at"][0], paint["at"][1], 2.0))
	var wrong := 0
	var near_ := 0
	for c: Scatter.Cell in g.scatter._cells.values():
		if c.node.multimesh == null:
			continue
		var b := c.node.multimesh.buffer
		for i in c.node.multimesh.instance_count:
			var at := g.site.transform.affine_inverse() * (c.node.transform * Vector3(b[i * 16 + 3], b[i * 16 + 7], b[i * 16 + 11]))
			var uv := (Vector2(at.x, at.z) - Vector2(paint["at"][0], paint["at"][1])) / float(paint["size"]) + Vector2(0.5, 0.5)
			if uv.x > 0.0 and uv.y > 0.0 and uv.x < 1.0 and uv.y < 1.0:
				near_ += 1
				wrong += int(pic.get_pixelv(Vector2i(uv * n)).r > 0.97)
	check(near_ > 60 and wrong <= near_ / 100, "%s: and there no stones lie (%d of %d do)" % [body, wrong, near_])

## A marker never leads into the lava: wherever one comes from, it stands on the shore, and there one can scan.
func _lava(g: Game, body: String) -> void:
	for d in g.site.deposits:
		check(g._hazard(g.site.transform * d.position) == 0.0, "%s: no ore in the lava" % body)
	var was: String = g.story.current()["id"]
	g.story.jump_to("loki")
	g.story.waiting = 0.0
	var pool := g.site.point("lava")
	var up := g.world.up_at(pool)
	check(g._hazard(pool - up) > 0.0, "%s: the lava is hot" % body)
	for i in 8:
		for far: float in [70.0, 10.0]:
			var side := g.world.north_at(pool).rotated(up, TAU * i / 8.0)
			g.hero.place(g.world.surface_point(pool + side * far), -side)
			var m := g.story.marker()
			check(g._hazard(g.world.surface_point(m)) == 0.0 and (m - pool).normalized().dot(side) > 0.98, "%s: the marker is on the near shore, seen from %d degrees and %.0f m" % [body, i * 45, far])
			g.hero.place(g.world.surface_point(m), -side)
			g.scanner.clear()
			g.scanner._cool = 0.0
			g.scanner.start()
			check(g.scanner.target != null and g.scanner.target.codex == "loki", "%s: and the scan works from there" % body)
	g.scanner.clear()
	g.story.jump_to(was)

## The jetpack catches a fall by itself: no world may hurt someone who only jumped off something.
func _drop(g: Game, high: float, body: String) -> void:
	var at := g.site.transform * Vector3(24.0, 0.0, 24.0)
	g.hero.place(g.world.surface_point(at) + g.world.up_at(at) * high, Vector3.FORWARD)
	g.hero.grounded = false
	g.hero.health = 1.0
	var hit := [-1.0]
	var seen := func(v: float) -> void:
		if hit[0] < 0.0:
			hit[0] = v
	g.hero.touched.connect(seen)
	var t := 0.0
	while hit[0] < 0.0 and t < 40.0:
		g.step(1.0 / 30.0)
		t += 1.0 / 30.0
	g.hero.touched.disconnect(seen)
	check(hit[0] >= 0.0 and hit[0] < 9.0 and g.hero.health > 0.99, "%s: a fall from %d m ends softly (%.1f m/s after %.1f s, health %.2f)" % [body, high, hit[0], t, g.hero.health])

## Boots leave prints in dust and ice, and the prints stay in place when the origin moves.
func _walk(g: Game, body: String) -> void:
	g.prints.clear()
	g.controls.steer = Vector2(0.0, 1.0)
	for i in 100:
		g.step(1.0 / 30.0)
	g.controls.steer = Vector2.ZERO
	var n := g.prints._at.size()
	if not Footprints.CONTRAST.has(body):
		check(n == 0, "%s: no boot prints in grass" % body)
	elif check(n >= 4, "%s: boots leave prints (%d)" % [body, n]):
		var first: float = g.prints._at[0].origin.distance_to(g.hero.position)
		g.world.rebase(g.hero.position)
		var after: float = g.prints._at[0].origin.distance_to(g.hero.position)
		check(first > 3.0 and absf(first - after) < 0.05, "%s: and they stay there (%.2f m away, then %.2f m)" % [body, first, after])

## Models are imported without a material, so whatever the game forgets to paint would be plain white.
func _painted(g: Game, body: String) -> void:
	g.scatter.fill_now(g.hero.position)
	var bare: Array[String] = []
	var n := 0
	for i: GeometryInstance3D in g.find_children("*", "GeometryInstance3D", true, false):
		var m: Mesh = null
		if i is MeshInstance3D:
			m = (i as MeshInstance3D).mesh
		elif i is MultiMeshInstance3D and (i as MultiMeshInstance3D).multimesh:
			m = (i as MultiMeshInstance3D).multimesh.mesh
		elif i is GPUParticles3D:
			m = (i as GPUParticles3D).draw_pass_1
		for s in (m.get_surface_count() if m else 0):
			n += 1
			if i.material_override == null and m.surface_get_material(s) == null:
				bare.append(str(g.get_path_to(i)))
	check(n > 30 and bare.is_empty(), "%s: all %d surfaces are painted %s" % [body, n, bare])

func _scan(g: Game, from: Vector3, want: String) -> void:
	g.hero.place(g.world.surface_point(from), Vector3.FORWARD)
	g.scanner.clear()
	for i in 60:
		g.step(1.0 / 30.0)
	g.scanner.start()
	for i in 60:
		g.step(1.0 / 30.0)
	check(g.state.codex.has(want), "a scan nearby recognises '%s'" % want)

# ---------------------------------------------------------------- journeys

## Fly the same course at different frame rates. Each crossing is partway through a frame.
func test_survey() -> void:
	var g := Game.new()
	root.add_child(g)
	var h := Hud.new()
	h.game = g
	root.add_child(h)
	await process_frame
	g.new_game()
	g.begin(false)
	g.story.jump_to("free")
	g.state.finished = true
	g._set_foot(false)
	g._make_run()
	var r := g.run
	var results: Array[float] = []
	g.medal.connect(func(_place: int, seconds: float, _best: bool) -> void: results.append(seconds))
	for i in 3:
		check(r.medal(r.limit(i)) == i and r.medal(r.limit(i) + 0.001) == i + 1, "medal boundary %d" % i)
	g.set_course("moon")
	var gate := r.ring()
	g.ship.place_flying(gate.origin - gate.basis.y * 35.0, Basis.looking_at(gate.basis.y), 110.0, 0.5)
	var way := g.ship.forward()
	check("ETA 0.6 s" in h.marks._approach(66.0, way), "short approaches have a tenth of a second readout")
	g.ship.vel = way * 55.0
	check("ETA 1.2 s" in h.marks._approach(66.0, way), "ETA uses current motion as the ship accelerates")
	g.ship.vel = g.ship.basis.x * 90.0
	check("ETA" not in h.marks._approach(66.0, way), "no arrival time while sliding sideways")
	g.ship.vel = way * Ship.SHIFT_SPEED
	g.ship.speed = Ship.SHIFT_SPEED * 2.0
	check("ETA 0:15" in h.marks._approach(120000.0, way), "fast flight accounts for motion of the world")
	g.ship.speed = 110.0
	g.ship.vel = way * g.ship.speed
	h.marks.tick(0.2)
	check(h.marks._route.kind == "body", "the blue starting ring leaves the plotted route alone")
	r.tick(gate * Vector3(24, -5, 0), gate * Vector3(24, 5, 0), 0.1)
	check(not r.running, "flying past the outside edge does not start the timer")
	r.tick(gate * Vector3(0, -1, 0), gate * Vector3(0, 3, 0), 0.04)
	check(r.running and absf(r.clock - 0.03) < 0.0001, "the first gate starts the clock at the crossing")
	g.ship.position = r.current() - r.ring().basis.y * 4.0
	h.marks.tick(0.2)
	check(h.marks._route.kind == "ring" and h.marks._route.dist < 5.0, "guidance stays on the ring even in the final metres")
	check("Bronze target" in h._survey_pace(r), "first run aims for bronze")
	r.tick(g.ship.position, g.ship.position, r.par * 3.1)
	h.marks.tick(0.2)
	check(not r.running and r.next == 0 and r.split == 0.0 and results.is_empty(), "timeout clears the split without a medal")
	check(h.marks._route.kind == "body" and g.course == "moon", "the plotted route returns on timeout")
	for fps: int in [30, 60, 120]:
		var dt := 1.0 / fps
		var elapsed := 0.0
		var total := r.par * 1.51
		for i in r.points.size():
			var at := 0.007 + total * i / (r.points.size() - 1)
			var start := floorf(at * fps) * dt
			var ring := r.ring()
			var a := ring.origin + ring.basis.y * (start - at) * 140.0
			var b := a + ring.basis.y * dt * 140.0
			r.tick(a, a, start - elapsed)
			r.tick(a, b, dt)
			elapsed = start + dt
			if i == 1:
				var pace := r.pace_delta(r.par)
				check(absf(pace - (at - 0.007 - r.points[0].distance_to(r.points[1]) / 165.0)) < 0.0001, "split follows the distance flown at %d FPS" % fps)
				r.tick(b, b, dt)
				elapsed += dt
				check(r.pace_delta(r.par) == pace, "a split holds between rings at %d FPS" % fps)
		check(not r.running and r.next == 0 and absf(results[-1] - total) < 0.0001, "finish measured at the last gate at %d FPS" % fps)
	check(results.size() == 3 and is_equal_approx(g.state.runs["earth"], results.min()), "only the fastest time is saved")
	h.marks.tick(0.2)
	check(h.marks._route.kind == "body" and g.course == "moon", "finishing returns to the plotted course")
	check("Silver target" in h._survey_pace(r), "bronze unlocks a silver target")
	var result := h._medal.get_rect()
	check(result.position.y >= h._m.y + 80.0 and result.end.y < h._m.y + 188.0,
			"the result and next target fit between navigation and the flight sight")
	g.state.runs["earth"] = r.par * 1.1
	check("Gold target" in h._survey_pace(r), "silver unlocks a gold target")
	g.state.runs["earth"] = r.par * 0.9
	check("Personal best" in h._survey_pace(r), "gold invites another run against your own record")
	r.tick(gate * Vector3(0, -2, 0), gate * Vector3(0, 2, 0), 0.04)
	g.drive()
	g.step(1.0 / 60.0)
	check(g.ship.phase == Ship.Phase.DRIVE and not r.running and results.size() == 3, "leaving on Drive immediately releases the course")
	h.queue_free()
	g.queue_free()
	await process_frame

## Walk the real deck, including its pressure frames and door, with ordinary movement input.
func _deck_walk(g: Game, destination: Vector3) -> void:
	for i in 240:
		var to := (g.station.to_global(destination) - g.hero.position).slide(g.station.basis.y)
		if to.length() < 0.55:
			break
		g.cam.aim = to.normalized()
		g.controls.steer = Vector2.DOWN
		g.step(1.0 / 30.0)
	g.controls.clear()
	_fly(g, 0.35, func() -> bool: return false)
	var local := g.station.to_local(g.hero.position)
	check(local.distance_to(destination) < 1.7 and g.hero.on_metal(), "walk to %s, standing at %s" % [destination, local])

func _undock_and_visit(g: Game, id: String) -> bool:
	g.interact()
	g.land_or_launch()
	_fly(g, 12.0, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
	if not check(g.course == id and g.can_drive(), "departure for " + id):
		return false
	g.drive()
	_fly(g, 100.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	if not check(g.can_dock() and g.station.route == id, "arrive at " + id):
		return false
	g.land_or_launch()
	_fly(g, 40.0, func() -> bool: return g.ship.phase == Ship.Phase.LANDED)
	if not check(g.docked() and g.ship.stand.berth == id, "capture at " + id):
		return false
	g.interact()
	_fly(g, 2.0, func() -> bool: return false)
	return check(g.on_foot and g.hero.on_metal(), "walk on " + id)

func test_freighter() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	_new_flight(g)
	g.controls.clear()
	g.story.jump_to("free")
	g.ship.park(g.station.stand())
	g.state.learn("mayday")
	g.state.learn("kestrel")
	g.state.tiers["drive"] = 0
	g.leave_ship()
	_fly(g, 2.0, func() -> bool: return false)
	g.hero.place(g.station.to_global(Vector3(0, 0, -34)), -g.station.basis.z, true)
	check(not g.can_visit(Freighter.ID) and g.prompt() == "BRIEFING", "briefing after Last light")
	g.interact()
	check(not g.can_visit(Freighter.ID) and g.state.codex.has("manifest"), "assignment respects the Mars drive tier")
	g.state.tiers["drive"] = 1
	check(g.set_course(Freighter.ID) and g.course_mark(Freighter.ID).space, "plot the Mars wreck from AURORA")
	g.save_now()
	g.load_game(GameState.read())
	g.begin(true)
	_fly(g, 2.0, func() -> bool: return false)
	check(g.docked() and g.station is Aurora and g.course == Freighter.ID, "preserve a different departure course while docked")
	_deck_walk(g, Vector3(0, 0, -26))
	_deck_walk(g, Vector3(0, 0, -19))
	_deck_walk(g, Vector3(6, 0, -6))
	if not _undock_and_visit(g, Freighter.ID):
		g.queue_free()
		await process_frame
		return
	check(g.state.codex.has("meridian") and "mars" not in g.state.landed, "the salvage deck does not count as a Mars landing")
	_deck_walk(g, Vector3(0, 0, -15.8))
	check(g.prompt() == "READ LOG", "the registry faces the landing circle")
	g.interact()
	_deck_walk(g, Vector3(-6, 0, -28.6))
	check(g.hatch_in_reach() < 0 and g.state.codex.has("mh17"), "read the record and find a pressurised door")
	g.controls.use = true
	_fly(g, 3.5, func() -> bool: return false)
	g.controls.clear()
	check(g.state.meridian.cut_seconds == 0.0 and g.hero.aim == Vector3.INF, "interlock prevents an unsafe cut")
	_deck_walk(g, Vector3(6, 0, -28.6))
	check(g.hatch_in_reach() > 0, "the vented side accepts the cutter")
	g.controls.use = true
	_fly(g, 1.2, func() -> bool: return false)
	g.controls.clear()
	g.step(0.03)
	g.save_now()
	g.load_game(GameState.read())
	g.begin(true)
	_fly(g, 2.0, func() -> bool: return false)
	check(g.station is Freighter and g.docked() and g.hatch_in_reach() > 0 and g.state.meridian.cut_seconds > 1.1, "resume at the same hatch")
	g.controls.use = true
	_fly(g, 2.6, func() -> bool: return false)
	g.controls.clear()
	check(g.prompt() == "RECOVER" and g.hero.aim == Vector3.INF, "stop the beam after opening the hatch")
	g.interact()
	g.interact()
	g.load_game(GameState.read())
	g.begin(true)
	_fly(g, 2.0, func() -> bool: return false)
	check(g.state.meridian.stage == Meridian.Stage.ABOARD and g.prompt() == "" and g.course == Aurora.ID, "resume with protected cargo and a route home")
	check(not g.station.find_child("Relay", true, false).visible and not g.station.find_child("Hatch", true, false).visible, "empty mount after reload")
	_deck_walk(g, Vector3(6, 0, -6))
	if not _undock_and_visit(g, Aurora.ID):
		g.queue_free()
		await process_frame
		return
	_deck_walk(g, Vector3(0, 0, -20))
	_deck_walk(g, Vector3(0, 0, -34))
	check(g.prompt() == "INSTALL", "delivery at Flight Control")
	g.interact()
	g.interact()
	g.load_game(GameState.read())
	g.begin(true)
	_fly(g, 2.0, func() -> bool: return false)
	check(g.state.codex.has("traffic") and g.prompt() == "" and g.station.find_child("Traffic", true, false).visible, "restored display persists")
	g.queue_free()
	await process_frame

func test_orbital() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	_new_flight(g)
	g.story.jump_to("free")
	g.controls.clear()
	g.state.tiers["drive"] = 0
	check(g.set_course(Aurora.ID) and g.can_drive(), "the starter ship can visit AURORA")
	g.drive()
	var seconds := _fly(g, 75.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	check(g.can_dock(), "Drive reaches the lane in %.1f s at %s" % [seconds, g.station.to_local(g.ship.position)])
	check(g.course_mark(Aurora.ID).pos.distance_to(g.station.position) < 0.5, "the marker hands off to the berth")
	g.controls.tap("land")
	g.step(0.03)
	if not check(g.ship.phase == Ship.Phase.LANDING and g.ship.landing.spot.orbital, "Dock engages the station guide"):
		g.queue_free()
		await process_frame
		return
	g.controls.tap("land")
	g.step(0.03)
	check(g.ship.phase == Ship.Phase.FLY and g.can_dock(), "the pilot can break away and retry")
	g.land_or_launch()
	g.controls.steer = Vector2.RIGHT
	_fly(g, 40.0, func() -> bool: return g.ship.phase != Ship.Phase.LANDING)
	g.controls.clear()
	if not check(g.docked(), "guided capture survives steering and never retargets the ground"):
		g.queue_free()
		await process_frame
		return
	check(g.state.codex.has(Aurora.ID) and g.course == "", "berth secured and logged")
	g.interact()
	_fly(g, 1.5, func() -> bool: return false)
	check(g.on_foot and g.hero.on_metal(), "exit onto a solid deck")
	_deck_walk(g, Vector3(0, 0, -20))
	_deck_walk(g, Vector3(0, 0, -34))
	check(g.prompt() == "LISTEN", "distress call at Flight Control")
	g.interact()
	g.save_now()
	var saved := GameState.read()
	check(saved != null and saved.codex.has("mayday"), "the distress message survives")
	g.load_game(saved)
	g.begin(true)
	_fly(g, 2.0, func() -> bool: return false)
	check(g.docked() and g.on_foot and g.station.to_local(g.hero.position).distance_to(Vector3(0, 0, -34)) < 2.0, "resume inside Flight Control")
	var before := g.state.count("titanium")
	_deck_walk(g, Vector3(-7, 0, -30))
	check(g.prompt() == "LINK ONE", "one-bar freight circuit")
	g.interact()
	check(not g.state.codex.has("kestrel") and g.state.count("titanium") == before, "wrong lane is recoverable")
	_deck_walk(g, Vector3(7, 0, -30))
	check(g.prompt() == "LINK TWO", "two-bar rescue circuit")
	g.interact()
	g.interact()
	_fly(g, 3.0, func() -> bool: return false)
	g.save_now()
	check((g.station as Aurora).inbound_seconds > 0.0 and g.state.count("titanium") == before, "cargo waits for capture")
	g.load_game(GameState.read())
	g.begin(true)
	_fly(g, 6.0, func() -> bool: return false)
	g.interact()
	check(g.state.count("titanium") == before + 3 and GameState.read().codex.has("kestrel"), "rescue and cargo saved exactly once")
	_deck_walk(g, Vector3(0, 0, -26))
	_deck_walk(g, Vector3(0, 0, -19))
	_deck_walk(g, Vector3(6, 0, -6))
	check(g.prompt() == "BOARD", "back to the airlock")
	g.interact()
	g.land_or_launch()
	_fly(g, 10.0, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
	check(not g.on_foot and g.ship.phase == Ship.Phase.FLY and g.ship.forward().dot(g.station.basis.z) > 0.8, "launch points out of the dock")
	g.set_course("earth")
	g.drive()
	_fly(g, 75.0, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
	check(g.can_land() and g.near_site(Game.PAD_REACH), "the Earth route still returns to Adelaide")
	g.set_course("moon")
	g.drive()
	_fly(g, 90.0, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
	check(g.world.ref.id == "moon" and not g.station, "leaving Earth unloads AURORA")
	g.set_course(Aurora.ID)
	g.drive()
	_fly(g, 100.0, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
	check(g.can_dock(), "approach AURORA directly from the Moon")
	_fly(g, 4.0, func() -> bool: return false)
	check(g.ship.forward().dot(g.ship.position.direction_to(g.station.position)) > 0.96, "hover keeps the berth in view")
	var start := g.station.to_global(Vector3(0, 45, 0))
	g.ship.position = g.station.to_global(Vector3(0, -20, 0))
	g.station.protect_approach(g.ship, start)
	check(g.station.to_local(g.ship.position).y > 3.0, "a fast manual approach cannot tunnel through the deck")
	var stopped := g.ship.position
	g.ship.position = start
	g.station.protect_approach(g.ship, stopped)
	check(g.ship.position == start, "the pilot can always fly back out")
	g.queue_free()
	await process_frame

## The autopilot must bring the ship to every world on the map, at rest and with the world in view.
func test_drive() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	_new_flight(g)
	g.controls.throttle = -1.0
	# the left thumb is often still pushing the stick when LAND is pressed
	g.controls.steer = Vector2(0.0, 1.0)
	g.land()
	_fly(g, 0.6, func() -> bool: return false)
	check(g.ship.phase == Ship.Phase.LANDING, "a landing survives the stick that was already pushed")
	g.controls.steer = Vector2.ZERO
	_fly(g, 0.2, func() -> bool: return false)
	g.controls.steer = Vector2(0.0, 1.0)
	_fly(g, 0.5, func() -> bool: return false)
	check(g.ship.phase == Ship.Phase.LANDING and g.ship.landing.shifting, "a fresh push moves the place where it comes down")
	g.controls.steer = Vector2.ZERO
	g.controls.throttle = 0.7
	_fly(g, 0.1, func() -> bool: return false)
	g.controls.throttle = -1.0
	check(g.ship.phase == Ship.Phase.FLY, "thrust cancels a hands-off landing")
	g.land()
	_fly(g, 0.3, func() -> bool: return false)
	g.land_or_launch()
	check(g.ship.phase == Ship.Phase.FLY, "and so does a second tap")
	_fly(g, 3.0, func() -> bool: return g.ship.ground > 60.0)
	# a slow phone: the ground of the Moon is still being read when the ship gets there
	g.set_course("moon")
	g.controls.tap("drive")
	_fly(g, 0.1, func() -> bool: return false)
	check(g.ship.phase == Ship.Phase.DRIVE, "a gamepad can start the drive")
	g.world._loading = "held back by the test"
	_fly(g, 60.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	check(g.ship.phase == Ship.Phase.DRIVE and g.ship.altitude > g.world.ref.radius * 0.1 and g.ship.speed < 50.0, "waits above a world whose ground is not there yet (%.0f m up)" % g.ship.altitude)
	g.world._loading = ""
	_fly(g, 1.0, func() -> bool: return false)
	g.world._loaded()
	_fly(g, 60.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	check(g.world.field != null and g.ship.ground > 100.0, "and comes down once it is")
	g.set_course("earth")
	g.drive()
	_fly(g, 60.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	# picking another world on the map under way changes course
	g.set_course("mars")
	g.drive()
	_fly(g, 9.0, func() -> bool: return false)
	g.set_course("moon")
	check(g.ship.phase == Ship.Phase.DRIVE and g.ship.auto_target == "moon", "a new course under way turns the ship")
	_fly(g, 90.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	check(g.world.ref.id == "moon", "and takes it there (%s)" % g.world.ref.id)
	g.set_course("earth")
	g.drive()
	_fly(g, 60.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	var mars := g.world.sol.get_body("mars")
	var jezero := Db.site("mars")
	g.world.sol.set_local_time(mars, jezero["lon"], 180.0)
	# at the south pole of Enceladus the sun stays down for years around 2048, only its jets reach up into the light
	for id: String in ["moon", "mars", "venus", "mercury", "jupiter", "ganymede", "callisto", "io", "europa", "saturn", "enceladus", "titan", "uranus", "neptune", "triton", "pluto", "charon", "earth"]:
		if not check(Db.table("codex").has(id) and g.set_course(id), "%s is a destination" % id):
			continue
		g.drive()
		var t := _fly(g, 120.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
		var b := g.world.sol.get_body(id)
		var to := g.world.body_offset(b, g.ship.position)
		var d := D3.length(to)
		check(g.world.ref.id == id and t < 100.0, "%s: arrives (%.0f s, at %s)" % [id, t, g.world.ref.id])
		if Db.site(id).is_empty():
			var off := rad_to_deg(g.ship.forward().angle_to(Vector3(to[0] / d, to[1] / d, to[2] / d)))
			check(d > b.radius * 2.0 and d < b.radius * 6.0 and off < 12.0 and g.ship.speed < 1.0, "%s: stops in front of it (%.1f radii, %.0f deg off)" % [id, d / b.radius, off])
		else:
			g.world.ensure_loaded_blocking()
			_fly(g, 0.2, func() -> bool: return false)
			var pad := g.site.point("pad") if g.site else Vector3.INF
			var up := g.world.up_at(g.ship.position)
			check(g.site != null and g.ship.position.distance_to(pad) < 2500.0, "%s: arrives at the site" % id)
			check(g.ship.ground > 250.0 and g.ship.ground < 1100.0 and g.ship.speed < 260.0, "%s: high above it and slow (%.0f m, %.0f m/s)" % [id, g.ship.ground, g.ship.speed])
			var sun := g.world.sol.sun_elevation(b, Db.site(id)["lon"], Db.site(id)["lat"])
			check(sun > 12.0 or id in ["earth", "enceladus"], "%s: the first visit comes by day (sun %.0f deg up)" % [id, sun])
			var ahead := (pad - g.ship.position).normalized()
			check(absf(g.ship.forward().dot(up)) < 0.5 and rad_to_deg(g.ship.forward().angle_to(ahead)) < 40.0, "%s: looks at it (nose %.0f deg, site %.0f deg off)" % [id, rad_to_deg(asin(g.ship.forward().dot(up))), rad_to_deg(g.ship.forward().angle_to(ahead))])
	# giving up out there: the title screen shows the base again, and the next journey starts there
	for far: float in [5.0, 120.0]:
		g.set_course("saturn")
		g.drive()
		_fly(g, far, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
		var where := "in the middle of a drive" if g.ship.phase == Ship.Phase.DRIVE else "above " + g.world.ref.id
		g.new_game()
		var pad := g.site.point("pad") if g.site else Vector3.INF
		check(g.world.ref.id == "earth" and g.ship.phase == Ship.Phase.LANDED and g.ship.position.distance_to(pad) < 4.0 and g.hero.position.distance_to(pad) < 80.0, "a new journey begins at the base, also " + where)
		_new_flight(g)
	g.queue_free()
	await process_frame

## A player who does things in the wrong order, or leaves in the middle, always has a way to go on.
func test_astray() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	# a hint says what can be done now, and goes when it is done
	_new_flight(g)
	g.state.tiers["drive"] = 4
	var never := func() -> bool: return false
	var said: Array[String] = []
	var note := func(what: String, want: String) -> void:
		check(g.story.advice() == want, "%s: the hint is '%s'" % [what, g.story.advice()])
	g.story.jump_to("to_mars")
	_fly(g, 0.1, never)
	note.call("in the air on the way to Mars", "Tap Drive to go there.")
	g.set_course("venus")
	note.call("with a course to Venus", "Pick it on the map, then tap Drive.")
	g.set_course("mars")
	g.drive()
	_fly(g, 1.0, never)
	note.call("on the way", "")
	g.drive()
	_fly(g, 0.5, never)
	g._park_on_pad()
	note.call("on the ground", "Take off, then tap Drive.")
	g.land_or_launch()
	_fly(g, 0.5, never)
	note.call("taking off", "")
	g._on_reference("mars")
	g._enter("mars", Db.site("mars")["lon"], Db.site("mars")["lat"])
	g._set_foot(false)
	g.story.jump_to("mars_land")
	var pad0 := g.site.point("pad")
	g.ship.place_flying(pad0 + g.world.up_at(pad0) * 300.0, Basis.looking_at(g.world.north_at(pad0), g.world.up_at(pad0)), 60.0, 0.3)
	_fly(g, 0.1, never)
	note.call("over Mars", "Tap Land. The ship will find the beacon.")
	g.land()
	_fly(g, 1.0, never)
	note.call("coming down", "")
	# leaves in the middle of the flying lesson: the way back is offered, and the rings are still there
	_new_flight(g)
	g.story.jump_to("rings")
	check(g.run != null and not g.run.timed, "the flying lesson has its rings")
	g.set_course("moon")
	g.drive()
	_fly(g, 90.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	_fly(g, 1.0, func() -> bool: return false)
	check(g.world.ref.id == "moon" and g.run == null and g.course == "earth" and g.can_drive(), "from the Moon, DRIVE leads back to the lesson")
	g.save_now()
	g.new_game()
	g.load_game(GameState.read())
	g.begin(true)
	_fly(g, 2.0, func() -> bool: return false)
	check(g.world.ref.id == "moon" and g.course == "earth", "also after a break")
	g.drive()
	_fly(g, 90.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	_fly(g, 1.0, func() -> bool: return false)
	check(g.world.ref.id == "earth" and g.run != null and not g.run.timed and g.story.marker() != Vector3.INF, "and the rings are back")
	# the player quits while the astronaut is fainting: none of that may reach the main menu or the next journey
	g.set_course("saturn")
	g.story.queue([["h", "Something left to say."]])
	g.hero.oxygen = 0.0
	g.hero.fuel = 0.0
	g.ship.hull = 0.1
	g._on_fainted()
	g.new_game()
	g.menu_scene()
	_fly(g, 3.0, func() -> bool: return false)
	check(g.cam.mode == CameraRig.Mode.ORBIT and not g.dead, "the main menu keeps its view after a faint")
	check(g.course == "" and not g.story.speaking(), "no old course, no old lines")
	check(g.hero.oxygen == 1.0 and g.hero.health == 1.0 and g.hero.fuel == 1.0 and g.ship.hull == 1.0, "and everyone is well again")
	# stops high above the Moon, where no landing site is in reach
	g.new_game()
	g.begin(false)
	var moon := Db.site("moon")
	g._on_reference("moon")
	g._enter("moon", moon["lon"], moon["lat"])
	g._park_on_pad()
	g.story.jump_to("moon_land")
	g.ship.position += g.world.up_at(g.ship.position) * g.world.ref.radius * 1.5
	g.ship.phase = Ship.Phase.FLY
	g._set_foot(false)
	g.save_now()
	g.new_game()
	g.load_game(GameState.read())
	g.begin(true)
	_fly(g, 1.0, func() -> bool: return false)
	check(g.world.ref.id == "moon" and g.site == null and g.course == "moon" and g.can_drive(), "high above the Moon, DRIVE leads down")
	g.drive()
	_fly(g, 90.0, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	check(g.site != null and g.near_site(6000.0) and g.course == "", "to the landing site")
	# lands on the far side: DRIVE leads around the Moon to the pad, and the mark stands on the horizon till then
	g._enter("moon", moon["lon"] + 170.0, -moon["lat"])
	g._ensure_site()
	g.ship.place_flying(g.world.surface_point(Vector3.ZERO) + Vector3.UP * 300.0, Basis.IDENTITY, 60.0, 0.3)
	_fly(g, 1.0, func() -> bool: return false)
	g.land_or_launch()
	_fly(g, 20.0, func() -> bool: return g.ship.phase == Ship.Phase.LANDED)
	check(g.ship.phase == Ship.Phase.LANDED and g.site != null and not g.near_site(60000.0), "lands on the far side of the Moon")
	check(g.course == "moon" and g.way_back() == "moon", "and is shown the way back")
	check(g.course_name("moon") == "Tranquility Base" and g.course_name("mars") == "Mars", "to the pad, not to the Moon it is on")
	var goal := g.markers()[0]
	var dip := (goal.pos - g.ship.position).angle_to(g.world.up_at(g.ship.position))
	check(goal.kind == "goal" and absf(dip - PI * 0.5) < 0.1 and goal.dist > 90000.0, "the mark is on the horizon: %.0f degrees from the zenith, %.0f km" % [rad_to_deg(dip), goal.dist / 1000.0])
	g.land_or_launch()
	_fly(g, 10.0, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
	_fly(g, 5.0, func() -> bool: return g.can_drive())
	g.drive()
	var low := [INF]
	var took := _fly(g, 120.0, func() -> bool:
		low[0] = minf(low[0], g.ship.ground)
		return g.ship.phase != Ship.Phase.DRIVE)
	check(g.near_site(Game.NEAR) and low[0] > 15.0, "the drive goes around to the pad: %.0f s, never lower than %.0f m" % [took, low[0]])
	_fly(g, 1.0, func() -> bool: return false)
	check(g.course == "", "and is done")
	# the survey run of the Moon is an offer, and does not wear the colour of the way on before it is flown
	g.state.shards = ["moon"]
	g.story.jump_to("to_mars")
	g._drop_run()
	g._make_run()
	g.ship.place_flying(g.run.current() + g.world.up_at(g.run.current()) * 30.0, Basis.IDENTITY, 60.0, 0.3)
	_fly(g, 0.5, func() -> bool: return false)
	var kinds := g.markers().map(func(m: Game.Mark) -> String: return m.kind)
	check("offer" in kinds and "ring" not in kinds, "a survey run is offered: %s" % [kinds])
	g.run.running = true
	kinds = g.markers().map(func(m: Game.Mark) -> String: return m.kind)
	check("ring" in kinds and "offer" not in kinds, "and leads on once it is flown: %s" % [kinds])
	# is quicker than the radio: what is done is not explained any more
	g.story.forget()
	g.story.jump_to("iron")
	g.story.queue([["c", "By the way."]])
	g.story.complete()
	check(g.story._lines == [["c", "By the way."]], "no instructions for what is done: %s" % [g.story._lines])
	# spends everything on other things: the Moon grows new titanium, sooner if the next drive waits for it
	g.new_game()
	g.begin(false)
	g._on_reference("moon")
	g._enter("moon", moon["lon"], moon["lat"])
	g._park_on_pad()
	g.hero.place(g.site.point("pad"), g.ship.basis.x)
	g.story.jump_to("drive2")
	_fly(g, 2.0, func() -> bool: return false)
	_empty(g, "titanium")
	_empty(g, "helium")
	check(g.story.marker().distance_to(g.ship.position) < 10.0, "nothing left to mine")
	_fly(g, 30.0, func() -> bool: return false)
	check(_full(g, "titanium") == 5 and _full(g, "helium") == 4, "what the drive needs grows back in half a minute")
	check(g.story.marker().distance_to(g.ship.position) > 15.0, "and is marked again")
	for i in 60:
		g.state.add("titanium", 1)
		g.state.add("helium", 1)
	_empty(g, "titanium")
	_fly(g, 30.0, func() -> bool: return false)
	check(_full(g, "titanium") == 0, "what nobody waits for takes its time")
	g.state.play_time += Deposit.REGROW
	_fly(g, 2.0, func() -> bool: return false)
	check(_full(g, "titanium") == 5, "but comes back too, while the player is still there")
	# is on the wrong world for it
	g.state.items = {}
	g.new_game()
	g.begin(false)
	g.story.jump_to("drive2")
	check(g.way_back() == "moon", "titanium for the drive: to the Moon")
	g.state.tiers["drive"] = 1
	g.story.jump_to("drive3")
	check(g.way_back() == "", "iron and carbon are here as well")
	g.state.add("iron", 12)
	g.state.add("carbon", 12)
	check(g.way_back() == "", "and once everything is there, nobody has to go anywhere")
	g.queue_free()
	await process_frame

func _empty(g: Game, item: String) -> void:
	for d in g.site.deposits:
		if d.item == item and d.alive():
			g.state.mined[d.key] = g.state.play_time
			d.vanish()
			g.site.solids.remove(d.shape)

func _full(g: Game, item: String) -> int:
	return g.site.deposits.filter(func(d: Deposit) -> bool: return d.item == item and d.alive()).size()

## From the main menu to a hundred steps above the pad, able to go anywhere.
func _new_flight(g: Game) -> void:
	g.new_game()
	g.begin(false)
	g.state.tiers["drive"] = 4
	g.hero.place(g.ship.position - g.ship.basis.x * 6.0, g.ship.basis.x)
	g.locked = 0.0
	g.board()
	_fly(g, 1.0, func() -> bool: return false)
	g.land_or_launch()
	_fly(g, 6.0, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
	g.controls.throttle = 0.6
	g.controls.steer = Vector2(0.0, 0.4)
	_fly(g, 6.0, func() -> bool: return g.ship.ground > 60.0)

func _fly(g: Game, limit: float, done: Callable) -> float:
	var t := 0.0
	while t < limit and not done.call():
		g.world._loaded(g.world._loading)        # no frames pass in here, so nothing else would
		g.step(1.0 / 30.0)
		t += 1.0 / 30.0
	return t

## Watches a landing or a take-off: nobody on board may be thrown about.
class Ride:
	var g: Game
	var v := Vector3.ZERO
	var push := 0.0                        ## the strongest, m/s2
	var room := INF                        ## the least height over the ground before the last metres
	var sink := 0.0                        ## the last speed downwards before the feet touched

	func _init(game: Game) -> void:
		g = game
		v = g.ship.vel
		g.world.rebased.connect(_turn)

	func _turn(xf: Transform3D) -> void:
		v = xf.basis * v

	func look(dt: float) -> void:
		push = maxf(push, (g.ship.vel - v).length() / dt)
		v = g.ship.vel
		if g.ship.landing:
			sink = g.ship.landing.sink
			if g.ship.landing.away > 14.0:
				room = minf(room, g.world.altitude(g.ship.position) - g.world.surface_height(g.ship.position))

	func stop() -> void:
		g.world.rebased.disconnect(_turn)

func _comes_down(g: Game, where: String, limit := 40.0) -> bool:
	var ride := Ride.new(g)
	_fly(g, limit, func() -> bool:
		if g.ship.phase == Ship.Phase.LANDING:
			ride.look(1.0 / 30.0)
		return g.ship.phase == Ship.Phase.LANDED)
	ride.stop()
	if not check(g.ship.phase == Ship.Phase.LANDED, "%s: the ship lands (%s, %s)" % [where, Ship.Phase.keys()[g.ship.phase], g.ship.landing.word() if g.ship.landing else "-"]):
		return false
	check(ride.push < 90.0 and ride.sink < 2.6, "%s: gently (%.0f m/s2 at most, %.1f m/s at the end)" % [where, ride.push, ride.sink])
	check(ride.room > 4.0 or g.world.field.gas, "%s: over the hills (by %.1f m)" % [where, ride.room])
	_fly(g, 1.0, func() -> bool: return false)
	var s := g.ship.stand
	check(s.good() and g.ship.position.distance_to(s.at) < 0.05 and absf(g.ship._bank) < 0.01 and absf(g.ship.squat) < 0.05, "%s: and stands on its feet (%.2f m off, bank %.3f)" % [where, g.ship.position.distance_to(s.at), g.ship._bank])
	check(rad_to_deg(g.ship.basis.y.angle_to(g.world.up_at(g.ship.position))) < 20.0, "%s: level" % where)
	for l in Footing.LEGS:                 # in the ground or over it
		var f := g.ship.position + g.ship.basis * (l - Vector3(0, Ship.GEAR_HEIGHT, 0))
		var gap := g.world.altitude(f) - g.footing.floor_height(f)
		check(absf(gap) < 0.5, "%s: every foot on the ground (%.2f m)" % [where, gap])
	return true

## Down anywhere, out, and in again. Call the ship. And up: DRIVE is there as soon as the ship is.
func test_landing() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	g.state.tiers["drive"] = 4
	g.story.jump_to("free")
	for side: float in [-1.0, 1.0]:
		var feet := Vector3(side * 6.1, -Ship.GEAR_HEIGHT, 5.7)
		check(g.ship_solids.resolve(feet, Astronaut.RADIUS, Astronaut.HEIGHT, Astronaut.STEP).hit, "the low wing blocks a helmet")
		var eye := Vector3(side * 6.71, -0.43, 1.0)
		check(g.ship_solids.ray(eye, Vector3.BACK, 6.0, true) < 4.0, "the camera detects the rising tip of the wing")
		feet.z = 1.0
		check(not g.ship_solids.resolve(feet, Astronaut.RADIUS, Astronaut.HEIGHT, Astronaut.STEP).hit, "the path ahead of the wing stays open")
	var rng := RandomNumberGenerator.new()
	rng.seed = 43
	var eye := Steady.new(g)
	for body: String in Db.table("sites"):
		g._on_reference(body)
		for i in 2:
			var where := ""
			for k in 50:
				var lon := rng.randf_range(-180.0, 180.0)
				var lat := rng.randf_range(-70.0, 70.0)
				where = "%s at %.0f, %.0f" % [body, lon, lat]
				g._enter(body, lon, lat)
				if not g.world.field.sea or g.world.ground_height(Vector3.ZERO) > 30.0:
					break
			g._set_foot(false)
			g.locked = 0.0
			g.ship.place_flying(g.world.surface_point(Vector3.ZERO) + Vector3.UP * 400.0, Basis.IDENTITY, 80.0, 0.3)
			g.cam.switch(CameraRig.Mode.SHIP, 0.0)
			g.step(1.0 / 30.0)
			var said := [""]
			var hear := func(_k: String, t: String, _x: String) -> void: said[0] = t
			g.toast.connect(hear)
			g.land_or_launch()
			g.toast.disconnect(hear)
			if g.world.field.gas:
				check(g.ship.phase == Ship.Phase.FLY and said[0] == "Nothing but clouds below", "%s: no landing on clouds (%s)" % [where, said[0]])
				continue
			if g.ship.phase == Ship.Phase.FLY:              # mountains everywhere: then it says so
				check(said[0] in ["Too steep to land here", "No solid ground below"], "%s: says why it does not land (%s)" % [where, said[0]])
				continue
			eye.forget()
			eye.faults.clear()
			if not _comes_down(g, where):
				continue
			g.interact()
			_fly(g, 3.0, func() -> bool: return false)
			check(g.on_foot and g.prompt() == "BOARD", "%s: out, and the hatch is within reach (%.0f m)" % [where, g.hero.position.distance_to(g.ship.position)])
			g._on_fainted()
			_fly(g, 6.0, func() -> bool: return not g.dead and g.locked <= 0.0)
			_fly(g, 1.0, func() -> bool: return false)
			check(g.prompt() == "BOARD", "%s: and after a rescue as well" % where)
			g.hero.place(g.world.surface_point(g.ship.position + g.world.north_at(g.ship.position) * 150.0), g.world.north_at(g.ship.position))
			check(g.can_call(), "%s: 150 m away the ship can be called" % where)
			said[0] = ""
			g.toast.connect(hear)
			g.call_ship()
			g.toast.disconnect(hear)
			if said[0] == "No room to land here":
				continue
			var s := g.ship.landing.spot
			check(s.good() and s.at.distance_to(g.hero.position) > 12.0, "%s: it comes down beside the astronaut, not on them (%.0f m, %s)" % [where, s.at.distance_to(g.hero.position), s.why])
			_fly(g, 30.0, func() -> bool: return g.ship.phase == Ship.Phase.LANDED)
			var way := g.hero.position.distance_to(g.ship.position)
			check(g.ship.phase == Ship.Phase.LANDED and way < 175.0, "%s: it comes (%.0f m away now)" % [where, way])
		var d := Db.site(body)
		g._enter(body, d["lon"], d["lat"])
		var pad := g._pad_stand()
		check(pad.good() and pad.pad and pad.lean < 0.02, "%s: the landing pad carries the ship (%s)" % [body, pad.why])
		g._park_on_pad()
		g._set_foot(false)
		g.course = "mars" if body != "mars" else "moon"
		var ride := Ride.new(g)
		g.land_or_launch()
		_fly(g, 9.0, func() -> bool:
			ride.look(1.0 / 30.0)
			return g.ship.phase == Ship.Phase.FLY)
		ride.stop()
		check(g.ship.phase == Ship.Phase.FLY and g.ship.speed > 60.0 and ride.push < 60.0, "%s: up and away (%.0f m/s, %.0f m/s2 at most)" % [body, g.ship.speed, ride.push])
		var gone := [0]
		_fly(g, 8.0, func() -> bool:
			gone[0] += int(not g.can_drive())
			return false)
		check(gone[0] == 0 and g.ship.hull == 1.0, "%s: DRIVE is there from the end of take-off on, hands off (missing for %.1f s)" % [body, gone[0] / 30.0])
		g.drive()
		_fly(g, 5.0, func() -> bool: return false)
		check(g.world.altitude(g.ship.position) > 800.0 and g.ship.hull == 1.0, "%s: and it leaves unharmed" % body)
	# low, with a ridge between the ship and the only level ground: over it, not up along its side
	for q: Array in [["moon", 172.01, -12.60, 15.0, 1.81, 76.0], ["mars", -133.57, 17.43, 50.0, 4.10, 122.0], ["io", -20.03, -54.24, 33.0, 3.74, 28.0], ["pluto", -162.55, -19.81, 31.0, 1.06, 88.0]]:
		var where := "%s at %.0f, %.0f, behind a ridge" % [q[0], q[1], q[2]]
		g._on_reference(q[0])
		g._enter(q[0], q[1], q[2])
		g._set_foot(false)
		g.locked = 0.0
		g.ship.place_flying(g.world.surface_point(Vector3.ZERO) + Vector3.UP * q[3], Basis(Vector3.UP, q[4]), q[5], 0.4)
		g.cam.switch(CameraRig.Mode.SHIP, 0.0)
		g.step(1.0 / 60.0)
		g.land_or_launch()
		eye.forget()
		eye.faults.clear()
		var ride := Ride.new(g)
		for i in 1800:
			g.world._loaded(g.world._loading)
			g.step(1.0 / 60.0)
			eye.look(1.0 / 60.0, where)
			if g.ship.phase != Ship.Phase.LANDING:
				break
			ride.look(1.0 / 60.0)
		ride.stop()
		check(g.ship.phase == Ship.Phase.LANDED and ride.room > 3.0, "%s: over it and down (%.1f m to spare)" % [where, ride.room])
		check(eye.faults.is_empty(), "nothing leaps: %s" % [eye.faults.slice(0, 2)])
	# begun in the middle of a dive, with hardly any height left: it pulls out in time
	for q: Array in [["enceladus", 90.0], ["charon", 210.0], ["mars", 150.0]]:
		var where := "%s, out of a dive" % q[0]
		var home := Db.site(q[0])
		g._on_reference(q[0])
		g._enter(q[0], home["lon"], home["lat"])
		g._set_foot(false)
		g.locked = 0.0
		var pad := g.site.point("pad")
		var way := g.world.north_at(pad).rotated(g.world.up_at(pad), deg_to_rad(q[1]))
		var p := g.world.surface_point(pad - way * 3200.0)
		p += g.world.up_at(p) * (260.0 + maxf(g.world.altitude(pad) - g.world.altitude(p), 0.0))
		g.ship.place_flying(p, Basis.looking_at(way, g.world.up_at(pad)), 420.0, 0.6)
		g.land_or_launch()
		var ride := Ride.new(g)
		_fly(g, 30.0, func() -> bool:
			if g.ship.phase == Ship.Phase.LANDING:
				ride.look(1.0 / 30.0)
			return g.ship.phase == Ship.Phase.LANDED)
		ride.stop()
		check(g.ship.phase == Ship.Phase.LANDED and ride.room > 8.0 and ride.push < 150.0, "%s: it pulls out in time (%.1f m to spare, %.0f m/s2 at most)" % [where, ride.room, ride.push])
	# the pilot moves the place where it comes down, and over ground that will not do the ship waits
	var d := Db.site("io")
	g._on_reference("io")
	g._enter("io", d["lon"], d["lat"])
	g._set_foot(false)
	g.locked = 0.0
	var lava := g.site.transform * g.site.lava
	var up := g.world.up_at(lava)
	var side := g.world.north_at(lava)
	g.ship.place_flying(lava + side * 90.0 + up * 60.0, Basis.looking_at(-side, up), 10.0, 0.0)
	g.cam.switch(CameraRig.Mode.SHIP, 0.0)
	g.step(1.0 / 30.0)
	g.ship.begin_landing(g.footing.find(lava + side * 90.0, -side))
	var before := g.ship.landing.spot.ground
	_fly(g, 1.0, func() -> bool: return false)
	for i in 500:
		g.controls.steer = Vector2(0.0, 1.0)
		g.step(1.0 / 30.0)
		if g.ship.landing == null or g.ship.landing.spot.why == "Too close to the lava":
			break
	g.controls.steer = Vector2.ZERO
	check(g.ship.landing != null and g.ship.landing.spot.ground.distance_to(before) > 15.0 and g.ship.landing.spot.why == "Too close to the lava", "the stick moves the place, up to the lava (%s)" % (g.ship.landing.word() if g.ship.landing else "landed"))
	check(g.ship.landing != null and g.ship.landing.height > 5.0, "and the ship waits above it")
	_comes_down(g, "beside the lava of Io")
	check(g.footing.near_lava(g.ship.position) >= Footing.HEAT - 0.5, "on cold ground (%.0f m from the lava)" % g.footing.near_lava(g.ship.position))
	g.queue_free()
	await process_frame

## Whatever is saved can be loaded: never into lava, into the sea or into thin air, whenever the player leaves.
func test_safe() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	var again := func(where: String) -> void:
		g.save_now()
		g.new_game()
		g.load_game(GameState.read())
		g.begin(true)
		_fly(g, 0.5, func() -> bool: return false)
		if g.ship.phase == Ship.Phase.LANDED:
			check(g.ship.stand.good() and g.footing.look(g.ship.position, g.ship.forward(), true).good(), "%s: stands where it can stand (%s)" % [where, g.ship.stand.why])
		else:
			check(g.ship.ground > 25.0 and not g.on_foot, "%s: or waits in the air (%.0f m)" % [where, g.ship.ground])
		check(g.ship.hull == 1.0, "%s: unharmed" % where)
		if g.on_foot:
			check(g.footing.can_stand(g.hero.position) and g.hero.health > 0.9, "%s: and so does the astronaut" % where)
	for body: String in ["io", "moon", "earth", "jupiter"]:
		var d := Db.site(body)
		g.new_game()
		g.begin(false)
		g.state.tiers["drive"] = 4
		g.story.jump_to("free")
		g._on_reference(body)
		g._enter(body, d["lon"], d["lat"])
		g._set_foot(false)
		g.locked = 0.0
		for k: float in [0.2, 3.0, 6.0, 9.0, 11.0, 13.0]:
			g._on_reference(body)
			g._enter(body, d["lon"], d["lat"])
			g._set_foot(false)
			g.locked = 0.0
			var goal := g.site.transform * g.site.lava if body == "io" else g.site.point("pad")
			var up := g.world.up_at(goal)
			g.ship.place_flying(goal + up * 300.0 + g.world.north_at(goal) * 600.0, Basis.looking_at(-g.world.north_at(goal), up), 90.0, 0.4)
			g.step(1.0 / 30.0)
			g.land_or_launch()
			_fly(g, k, func() -> bool: return g.ship.phase == Ship.Phase.LANDED)
			again.call("%s, leaves %.1f s into a landing" % [body, k])
		# at every moment of a take-off
		g._on_reference(body)
		g._enter(body, d["lon"], d["lat"])
		for k: float in [0.4, 2.0, 4.0]:
			g._park_on_pad()
			g._set_foot(false)
			g.land_or_launch()
			_fly(g, k, func() -> bool: return false)
			again.call("%s, leaves %.1f s into a take-off" % [body, k])
	# called to somebody who stands at the edge of the lava
	for turn: float in [0.0, 1.6, 3.1, 4.7]:
		var d := Db.site("io")
		g._on_reference("io")
		g._enter("io", d["lon"], d["lat"])
		g._park_on_pad()
		var lava := g.site.transform * g.site.lava
		var up := g.world.up_at(lava)
		var p := lava + g.world.north_at(lava).rotated(up, turn) * (g.site.lava_radius + 4.0)
		g.hero.place(g.world.surface_point(p), (lava - p).normalized())
		g._set_foot(true)
		g.locked = 0.0
		g.cam.aim = g.hero.face
		_fly(g, 0.3, func() -> bool: return false)
		g.call_ship()
		if g.ship.phase == Ship.Phase.LANDING:
			var s := g.ship.landing.spot
			check(s.good() and g.footing.near_lava(s.ground) >= Footing.HEAT, "called to the lava: it comes down %.0f m away from it (%s)" % [g.footing.near_lava(s.ground), s.why])
			_fly(g, 4.0, func() -> bool: return false)
			again.call("Io, leaves while the ship comes")
		else:
			check(g.ship.phase == Ship.Phase.LANDED and g.ship.stand.good(), "called to the lava: it stays where it is")
	# an old save, or one that was written by a bug: the ship in the lava, the astronaut too
	var d := Db.site("io")
	g._on_reference("io")
	g._enter("io", d["lon"], d["lat"])
	g._park_on_pad()
	g._set_foot(false)
	g.leave_ship()
	g.locked = 0.0
	_fly(g, 0.5, func() -> bool: return false)
	g.save_now()
	var bad := GameState.read()
	var lava := g.site.transform * g.site.lava
	bad.ship["bp"] = Array(g.world.to_body(lava))
	bad.foot["bp"] = Array(g.world.to_body(lava))
	g.new_game()
	g.load_game(bad)
	g.begin(true)
	_fly(g, 1.0, func() -> bool: return false)
	check(g.ship.phase != Ship.Phase.LANDED or g.footing.near_lava(g.ship.stand.ground) >= Footing.HEAT - 0.1, "a ship that was saved in the lava stands beside it (%.0f m)" % g.footing.near_lava(g.ship.position))
	check(not g.on_foot or g.footing.can_stand(g.hero.position), "and the astronaut too")
	g.queue_free()
	await process_frame

## From the pad of one world to the pad of the next, all the way round: up, across, down, out, a few steps, and back in.
func test_flights() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	g.state.tiers = {"drive": 4, "scanner": 3, "suit": 3, "engine": 3, "hull": 3}
	g._apply_upgrades()
	g.story.jump_to("free")
	g.board()
	g.locked = 0.0
	var tour: Array = ["moon", "mercury", "venus", "mars", "jupiter", "io", "europa", "ganymede", "callisto", "saturn", "titan", "enceladus", "uranus", "neptune", "triton", "pluto", "charon", "earth"]
	check(tour.size() == Db.landings().size(), "the tour goes to all %d of them" % Db.landings().size())
	for id: String in tour:
		if not check(g.ship.phase == Ship.Phase.LANDED and g.set_course(id), "%s is the next stop" % id):
			break
		var said := g.ship.trip_time(id)
		g.land_or_launch()
		var t := _fly(g, 9.0, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
		t += _fly(g, 3.0, func() -> bool: return g.can_drive())
		check(g.can_drive(), "%s: DRIVE is offered after take-off" % id)
		g.drive()
		var early := [0.0]
		t += _fly(g, 130.0, func() -> bool:
			early[0] += 1.0 / 30.0 if g.world.ref.id == id and g.world.field else 0.0
			return g.ship.phase != Ship.Phase.DRIVE)
		check(early[0] > 5.0, "%s: a slow phone has time enough to read the ground (%.1f s)" % [id, early[0]])
		g.world.ensure_loaded_blocking()
		_fly(g, 0.3, func() -> bool: return false)
		if not check(g.world.ref.id == id and g.site != null and g.can_land(), "%s: arrives and can land (%s, %.0f m up)" % [id, g.world.ref.id, g.ship.ground]):
			break
		g.land_or_launch()
		check(g.ship.landing != null and g.ship.landing.spot.pad, "%s: LAND leads to the pad" % id)
		if not _comes_down(g, id):
			break
		var place := g.site.point("pad")
		check(g.ship.position.distance_to(place) < 5.0 and g.ship.hull == 1.0, "%s: on the pad (%.1f m from its middle), unharmed" % [id, g.ship.position.distance_to(place)])
		check(id in g.state.landed, "%s: is counted" % id)
		check(g.prompt() == "EXIT SHIP", "%s: the way out is offered (%s)" % [id, g.prompt()])
		g.interact()
		_fly(g, 2.5, func() -> bool: return g.on_foot and g.locked <= 0.0)
		g.controls.steer = Vector2(0.0, 1.0)
		var from := g.hero.position
		_fly(g, 1.5, func() -> bool: return false)
		g.controls.steer = Vector2.ZERO
		_fly(g, 0.5, func() -> bool: return false)
		check(g.on_foot and g.hero.position.distance_to(from) > 1.0, "%s: a walk (%.1f m)" % [id, g.hero.position.distance_to(from)])
		check(g.world.altitude(g.hero.position) - g.footing.floor_height(g.hero.position) < 1.2, "%s: on solid ground" % id)
		g.hero.place(g.ship.stand.door, -g.ship.basis.z)
		_fly(g, 0.3, func() -> bool: return false)
		check(g.prompt() == "BOARD", "%s: and back in (%s)" % [id, g.prompt()])
		g.interact()
		_fly(g, 1.5, func() -> bool: return not g.on_foot and g.locked <= 0.0)
		print("  %-10s %3.0f s from the pad to the sky of the next world, the map says %3.0f s" % [id, t, said])
		check(absf(t - said) < 5.0 + said * 0.2, "%s: the trip takes as long as the map says (%.0f s, not %.0f)" % [id, t, said])
	check(g.state.landed.size() == Db.landings().size(), "all worlds landed on: %d of %d" % [g.state.landed.size(), Db.landings().size()])
	g.queue_free()
	await process_frame

## Low over the ground, straight at the tallest rocks, hands off: the ship passes over them. Slowly against a wall of
## rock, it is stopped by it.
func test_low() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	g.story.jump_to("free")
	Settings.quality = "high"
	Quality.apply_all(g.world, root)
	for body: String in ["mars", "europa"]:
		var home := Db.site(body)
		g._on_reference(body)
		g._enter(body, home["lon"], home["lat"])
		g._park_on_pad()
		g._set_foot(false)
		g.step(1.0 / 60.0)
		g.scatter.fill_now(g.ship.position)
		var rocks: Array = []                  # how high, where in body space, the cell's solids, and which of them
		for c: Scatter.Cell in g.scatter._cells.values():
			for t: Array in c.tall:
				var mid := c.node.transform * Vector3(t[0], 0, t[1])
				rocks.append([g.scatter.roof(mid, 0.5) - g.world.surface_height(mid), g.world.to_body(mid), c, t])
		rocks.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		if not check(rocks.size() > 30 and rocks[0][0] > 6.0, "%s: there are tall rocks (%d, up to %.1f m)" % [body, rocks.size(), rocks[0][0] if rocks else 0.0]):
			continue
		var off := 0.0
		for k: Array in rocks.slice(0, 40):
			var p := g.world.surface_point(g.world.from_body(k[1]))
			var top := -INF
			for s: Array in g.scatter.around(p, 60.0):
				for sh: Colliders.Shape in (s[1] as Colliders).shapes:
					var o := (s[0] as Transform3D) * sh.xf.origin
					if (o - p).slide(g.world.up_at(p)).length() < sh.half.x + 7.0:
						top = maxf(top, g.world.altitude(o) + sh.half.y)
			off = maxf(off, absf(g.scatter.roof(p, 7.0) - top))
		check(off < 0.1, "%s: the ship knows how high they are (%.2f m off at most)" % [body, off])
		var inside := 0
		var low := INF
		for n in 5:
			var k: Array = rocks[n]
			var mid := g.world.from_body(k[1])
			var way := g.world.north_at(mid).rotated(g.world.up_at(mid), n * 0.9)
			var from := g.world.surface_point(mid - way * 420.0)
			from += g.world.up_at(from) * maxf(k[0] * 0.7, 5.0)
			g.ship.hull = 1.0
			g.ship.place_flying(from, Basis.looking_at(way, g.world.up_at(from)), 110.0, 0.35)
			g.cam.switch(CameraRig.Mode.SHIP, 0.0)
			g.scatter.fill_now(g.cam.position)
			for i in 360:
				g.world._loaded(g.world._loading)
				g.controls.clear()
				g.step(1.0 / 60.0)
				var p := g.ship.position
				low = minf(low, g.world.altitude(p) - g.world.surface_height(p))
				for s: Array in g.scatter.around(p, 8.0):
					inside += int((s[1] as Colliders).resolve((s[0] as Transform3D).affine_inverse() * p - Vector3(0, 1.5, 0), 3.0, 3.0, 0.0)["hit"])
			check(g.ship.hull == 1.0, "%s: over a rock of %.0f m without a scratch (%.2f)" % [body, k[0], g.ship.hull])
		check(inside == 0 and low > 3.0, "%s: never through one (%d steps), nor through the ground (%.1f m)" % [body, inside, low])
		# creeping up to the tallest one, nose down
		var k: Array = rocks[0]
		var mid := g.world.from_body(k[1])
		var up := g.world.up_at(mid)
		var way := g.world.north_at(mid)
		var from := g.world.surface_point(mid - way * 45.0)
		g.ship.place_flying(from + g.world.up_at(from) * 3.5, Basis.looking_at(way, up), 16.0, 0.12)
		g.scatter.fill_now(g.ship.position)
		var deep := 0.0
		for i in 360:
			g.world._loaded(g.world._loading)
			g.controls.clear()
			g.controls.steer = Vector2(0.0, -0.4)
			g.step(1.0 / 60.0)
			var p := g.ship.position
			for s: Array in g.scatter.around(p, 8.0):
				var q := (s[0] as Transform3D).affine_inverse() * p - Vector3(0, 1.6, 0)
				var r := (s[1] as Colliders).resolve(q, 3.4, 3.2, 0.0)
				if r["hit"]:
					deep = maxf(deep, (r["pos"] as Vector3).distance_to(q))
		check(deep < 0.6, "%s: against the wall of a rock it stops (%.2f m into it)" % [body, deep])
	Settings.quality = "auto"
	g.queue_free()
	await process_frame

## Straight at a world with everything the engines have, and nobody who pulls up.
func test_dive() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	for id: String in ["mercury", "earth", "enceladus", "titan", "jupiter", "uranus"]:
		g.new_game()
		g.begin(false)
		g.state.tiers = {"drive": 4, "engine": 3, "hull": 0}
		g._apply_upgrades()
		g.story.jump_to("free")
		var b := g.world.sol.get_body(id)
		var d := Db.site(id)
		g._on_reference(id)
		g._enter(id, d["lon"] + 40.0, d["lat"] * 0.5)
		g._set_foot(false)
		g.locked = 0.0
		var up := g.world.up_at(g.ship.position)
		var p := g.world.surface_point(g.ship.position) + up * b.radius * 1.5
		g.ship.place_flying(p, Basis.looking_at(-up, g.world.north_at(p)), 900.0, 1.0)
		g.cam.switch(CameraRig.Mode.SHIP, 0.0)
		var words := [""]
		var hear := func(t: String, h: String) -> void: words[0] += t + "/" + h + ";"
		g.ship.message.connect(hear)
		var least := INF
		var under := 0
		var along := 0
		for i in 3600:
			g.world._loaded(g.world._loading)
			g.controls.clear()
			g.controls.throttle = 1.0
			g.controls.boost = true
			g.step(1.0 / 30.0)
			if g.ship.ground < -90.0:            # deep in the clouds: the view goes along, and there is nothing left of the sky
				under += 1
				along += int(g.cam.position.distance_to(g.ship.position) < 34.0 and g.world.camera_alt < g.world.camera_ground - 20.0
						and g.world.mist > 0.9 and g.wisps.visible and not g.world.sky.visible)
			if g.world.ref.id != id or g.ship.hull <= 0.0 or g.locked > 0.0:      # past it, or broken
				break
			least = minf(least, g.ship.ground)
		var gas := id in ["jupiter", "uranus"]
		g.ship.message.disconnect(hear)
		if gas:
			check(least > -Ship.TOO_DEEP * 1.6 and least < 200.0, "%s: the clouds stop the dive (%.0f m)" % [id, least])
			check("The clouds press on the hull" in words[0], "%s: and the ship says so (%s)" % [id, words[0].left(80)])
			check(under > 30 and along > under - 8, "%s: the view follows the ship into the clouds (%d of %d pictures)" % [id, along, under])
		else:
			check(least > -3.0, "%s: never under the ground (%.1f m)" % [id, least])
			check(under == 0 or g.world.mist == 0.0, id + ": no fog without a cloud")
		_fly(g, 6.0, func() -> bool: return g.locked <= 0.0)
	g.queue_free()
	await process_frame

## A driver that chokes on a graphics level must not lock the player out.
func test_trial() -> void:
	var was := {}
	for k in ["quality", "tuned", "trying", "tries", "no_plain"]:
		was[k] = Settings.get_value(k)
	var plain := Quality.plain_shadows
	var start := func(q: String, tuned: String) -> void:
		Settings.trying = ""
		Settings.tries = 0
		Quality.note = ""
		Settings.no_plain = false
		Settings.quality = q
		Settings.tuned = tuned
		Quality.plain_shadows = false
		Quality.begin()
	start.call("auto", "")
	check(Quality.level == "high" and Settings.trying == "high", "what is tried is written down")
	var c := ConfigFile.new()
	c.load(GameState.folder + "settings.cfg")
	check(c.get_value("s", "trying", "") == "high", "on the disk, before anything is drawn")
	for i in 11:
		Quality.survive(0.4)
	check(Settings.trying == "high", "a few pictures are not enough")
	for i in 40:
		Quality.survive(0.4)
	c.load(GameState.folder + "settings.cfg")
	check(Settings.trying == "" and c.get_value("s", "trying", "?") == "", "12 seconds are")
	start.call("auto", "")
	Quality.begin()
	check(Quality.level == "high" and Quality.note == "", "one start that dies changes nothing")
	Quality.survived()
	Quality.begin()
	Quality.begin()
	check(Quality.level == "high" and Quality.note == "", "nor does one more after a good one")
	Quality.begin()
	check(Quality.level == "medium" and Settings.quality == "auto" and Quality.note.contains("Medium"), "two in a row do: " + Quality.note)
	Quality.begin()
	Quality.begin()
	check(Quality.level == "low", "two more: low")
	Quality.begin()
	Quality.begin()
	check(Quality.level == "low", "there is nothing below that")
	start.call("ultra", "medium")
	Quality.survived()
	Quality.refresh()
	Quality._try("ultra", 1)               # just chosen in the settings
	Quality.begin()
	check(Quality.level == "medium" and Quality.note != "", "a level that dies right after it was chosen is taken back at once")
	Settings.trying = ""
	Settings.tries = 0
	Settings.quality = "high"
	Settings.tuned = ""
	Quality.plain_shadows = true
	Quality.begin()
	check(Settings.trying == "high plain", "the second way to read shadows is on trial as well")
	Quality.plain_shadows = true
	Quality.begin()
	check(Quality.plain_shadows, "it stays after one bad start")
	Quality.plain_shadows = true
	Quality.begin()
	check(not Quality.plain_shadows and Quality.level == "medium", "and goes after two")
	Quality.plain_shadows = true
	Quality.survived()
	Quality.begin()
	check(not Quality.plain_shadows, "for good")
	Quality.survived()
	for k: String in was:
		Settings.set_value(k, was[k])
	Quality.plain_shadows = plain
	Quality.note = ""
	Quality.refresh()
	Settings.save()

## The light hunt on all five worlds: lose it, touch the stone again, win it, take the shard.
func test_relay() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	var kinds := func(k: String) -> int:
		return g.markers().filter(func(m: Game.Mark) -> bool: return m.kind == k).size()
	for id: String in ["moon", "mars", "io", "europa", "titan"]:
		var d := Db.site(id)
		g._on_reference(id)
		g._enter(id, d["lon"], d["lat"])
		g._park_on_pad()
		g._set_foot(true)
		g.hero.oxygen = 1.0
		var r := g.site.relay
		var stone := g.site.point("relay")
		var back := func() -> void: g.hero.place(g.world.surface_point(stone + g.world.north_at(stone) * 2.6), g.world.north_at(stone))
		back.call()
		_fly(g, 2.0, func() -> bool: return g.prompt() == "TOUCH")
		check(g.prompt() == "TOUCH", "%s: the stone can be touched" % id)
		g.scanner.start()
		_fly(g, 5.0, func() -> bool: return kinds.call("item") > 0)
		check(kinds.call("item") > 0, "%s: the scanner marks ore" % id)
		g.interact()
		var n: int = d["nodes"]
		check(r.nodes.size() == n and kinds.call("node") == n and kinds.call("item") == 0, "%s: now only the %d lights are marked" % [id, n])
		check(g.prompt() != "TOUCH", "%s: and the stone waits" % id)
		var limit := r.time_total
		var t := _fly(g, limit + 5.0, func() -> bool: return r.state != Relay.State.RUNNING)
		check(r.state == Relay.State.ASLEEP and absf(t - limit) < 1.0 and kinds.call("node") == 0, "%s: the lights go out after %.0f s, not %.0f" % [id, limit, t])
		back.call()
		_fly(g, 1.0, func() -> bool: return g.prompt() == "TOUCH")
		g.interact()
		check(r.nodes.size() == n, "%s: there is a second try" % id)
		for i in n:
			var left := r.nodes.size()
			var light := r.nodes[-1].global_position
			_fly(g, 1.0, func() -> bool:
				g.hero.position = light - g.world.up_at(light)
				return r.nodes.size() < left)
		check(r.state == Relay.State.OPEN and r.time_left > 0.0, "%s: all lights caught, the shard comes" % id)
		_fly(g, 6.0, func() -> bool:
			if r.shard:
				g.hero.place(g.world.surface_point(r.shard.global_position), g.world.north_at(stone))
			return r.state == Relay.State.DONE)
		check(g.state.shards.count(id) == 1, "%s: and is taken once" % id)
		back.call()
		_fly(g, 0.5, func() -> bool: return false)
		check(g.prompt() != "TOUCH", "%s: the stone has nothing more to give" % id)
	check(g.state.shards.size() == 5, "five shards: %s" % [g.state.shards])
	g.queue_free()
	await process_frame

# ---------------------------------------------------------------- screens

## With a wall at the back the view is from inside the helmet, and never from inside the wall.
func test_camera() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	for id: String in ["moon", "titan"]:
		var d := Db.site(id)
		g._on_reference(id)
		g._enter(id, d["lon"], d["lat"])
		g._park_on_pad()
		g._set_foot(true)
		var stone := g.site.transform * g.site.relay.position
		var up := g.world.up_at(stone)
		var inside := 0
		var in_the_way := 0
		var lost := 0
		for turn in 8:
			var way := g.world.north_at(stone).rotated(up, TAU * turn / 8.0)
			for look: float in [-0.5, 0.0, 0.5]:
				g.hero.place(g.world.surface_point(stone + way * 1.9), way)
				g.cam.aim = way.rotated(up, look * 1.5)
				g.cam.snap()
				_fly(g, 1.0, func() -> bool: return false)
				var c := g.cam.position
				var gap := c.distance_to(g.hero.position + up * 1.5)
				in_the_way += int(gap < 1.0 and not g.hero.aside)
				inside += int((c - stone - up * (c - stone).dot(up)).length() < 1.5)
			g.hero.place(g.world.surface_point(stone + way * 9.0), way)
			g.cam.aim = way
			_fly(g, 1.5, func() -> bool: return false)
			lost += int(g.hero.aside or g.cam.position.distance_to(g.hero.position) < 2.0)
		check(in_the_way == 0, "%s: the astronaut never fills the screen (%d of 24)" % [id, in_the_way])
		check(inside == 0, "%s: the camera stays out of the stone (%d of 24)" % [id, inside])
		check(lost == 0, "%s: and is back behind the player in the open (%d of 8)" % [id, lost])
	# however far the thumb drags, the view of a parked ship stays above what it stands on
	for id: String in ["mars", "jupiter", "neptune"]:
		var d := Db.site(id)
		g._on_reference(id)
		g._enter(id, d["lon"], d["lat"])
		g._park_on_pad()
		g._set_foot(false)
		g.cam.switch(CameraRig.Mode.SHIP, 0.0)
		g.cam.snap()
		var low := INF
		for pull: float in [2.0, -2.0]:
			for i in 90:
				g.controls.clear()
				g.controls.look = Vector2(0.06, pull / 30.0)
				g.step(1.0 / 30.0)
				low = minf(low, g.world.altitude(g.cam.position) - g.world.surface_height(g.cam.position))
		check(low > 1.0, "%s: the view of the parked ship stays %.1f m above the ground or the deck" % [id, low])
	# whoever climbs in, from whichever side, sees the ship from there: the camera goes around it, not over its back
	for id: String in ["earth", "neptune"]:
		var d := Db.site(id)
		g._on_reference(id)
		g._enter(id, d["lon"], d["lat"])
		var over := 0
		var quickest := 0.0
		var wrong := 0
		for turn in 16:
			g._park_on_pad()
			g._set_foot(true)
			var up := g.world.up_at(g.ship.position)
			var way := g.ship.basis.z.rotated(up, TAU * turn / 16.0)
			way = (way - up * way.dot(up)).normalized()
			g.hero.place(g.world.surface_point(g.ship.position + way * 11.5), -way)
			g.cam.aim = -way
			g.cam.switch(CameraRig.Mode.FOOT, 0.0)
			g.cam.snap()
			_fly(g, 0.5, func() -> bool: return false)
			g.board()
			for i in 90:
				var was := g.cam.basis.get_rotation_quaternion()
				g.controls.clear()
				g.step(1.0 / 30.0)
				var c := (g.cam.position - g.ship.position) * g.ship.basis
				over += int(absf(c.x) < 7.5 and c.z > -9.5 and c.z < 8.5 and c.y < 5.0)
				quickest = maxf(quickest, was.angle_to(g.cam.basis.get_rotation_quaternion()) * 30.0)
			if absf(way.dot(g.ship.basis.x)) > 0.2:
				wrong += int(((g.cam.position - g.ship.position).dot(g.ship.basis.x) > 0.0) != (way.dot(g.ship.basis.x) > 0.0))
		check(over == 0, "%s: climbing in from 16 sides, the camera is over or in the ship for %d frames" % [id, over])
		check(wrong == 0, "%s: and in the end it stands on the side the player came from (%d wrong)" % [id, wrong])
		check(quickest < CameraRig.TURN * 1.15, "%s: it never turns faster than %.1f radians a second" % [id, quickest])
		# from right beside the hull, whichever way the player looks
		var in_hull := func() -> bool:
			var c := g.ship.transform.affine_inverse() * g.cam.position
			for s in g.ship_solids.shapes:
				var q := (s.inv * c).abs()
				if q.x < s.half.x and q.y < s.half.y and q.z < s.half.z:
					return true
			return false
		var ways := 0
		over = 0
		for turn in 24:
			g._park_on_pad()
			g._set_foot(true)
			var up := g.world.up_at(g.ship.position)
			var way := g.ship.basis.z.rotated(up, TAU * turn / 24.0)
			way = (way - up * way.dot(up)).normalized()
			g.hero.place(g.world.surface_point(g.ship.position + way * (4.5 + turn % 3)), -way)
			g.cam.aim = (-way).rotated(up, (turn % 5 - 2) * 0.7)
			g.cam.switch(CameraRig.Mode.FOOT, 0.0)
			g.cam.snap()
			_fly(g, 0.5, func() -> bool: return false)
			if in_hull.call():                 # crouched under the belly, the eye touches it anyway
				continue
			ways += 1
			g.board()
			for i in 90:
				g.controls.clear()
				g.step(1.0 / 30.0)
				over += int(in_hull.call())
		check(ways >= 18 and over == 0, "%s: climbing in from right beside the hull, %d ways, the camera is in it for %d frames" % [id, ways, over])
	# what the player is after never disappears behind the astronaut's back
	for at: Array in [["moon", "eagle"], ["mars", "rover"], ["titan", "huygens"]]:
		var d := Db.site(at[0])
		g._on_reference(at[0])
		g._enter(at[0], d["lon"], d["lat"])
		g._park_on_pad()
		g._set_foot(true)
		g.story.jump_to(at[1])
		g.story.waiting = 0.0
		var goal := g.story.marker()
		if not check(goal != Vector3.INF, "%s: there is something to go to" % at[0]):
			continue
		var up := g.world.up_at(goal)
		var hidden: Array[String] = []
		var swaps := 0
		for far: float in [9.0, 20.0, 60.0]:
			var from := g.world.surface_point(goal + g.world.north_at(goal).rotated(up, 0.9) * far)
			var way := goal - from
			way = (way - up * way.dot(up)).normalized()
			for turn in range(-24, 25, 3):
				g.hero.place(from, way)
				g.cam.aim = way.rotated(up, deg_to_rad(turn))
				g.cam.snap()
				_fly(g, 1.8, func() -> bool: return false)
				var side := signf(g.cam._over)
				_fly(g, 1.0, func() -> bool: return false)
				swaps += int(signf(g.cam._over) != side)
				var eye := g.cam.position
				var a := (g.hero.position - eye).slide(up)
				var b := (g.story.marker() - eye).slide(up)
				if absf(a.signed_angle_to(b, up)) < atan(0.27 / a.length()):
					hidden.append("%d m, %d degrees" % [far, turn])
		check(hidden.is_empty(), "%s: the goal is never behind the astronaut %s" % [at[0], hidden])
		check(swaps == 0, "%s: and the camera then stays on that side (%d changes)" % [at[0], swaps])
	# whatever begins on a flight, the view gets going gently and does not jerk
	var shook := Settings.shake
	Settings.shake = false
	var shown := StatusLayer.new()
	shown.game = g
	for id: String in ["earth", "moon"]:
		var d := Db.site(id)
		g.story.jump_to("free")
		g._on_reference(id)
		g._enter(id, d["lon"], d["lat"])
		g._park_on_pad()
		g._set_foot(true)
		g.leave_ship()
		var eye := Eye.new(g)
		eye.watch("standing there", 3.0)
		g.board()
		eye.watch("climbing in", 6.0)
		near(shown.height(), 0.0, 0.5, "%s: on the pad the ship is 0 m high" % id)
		g.land_or_launch()
		eye.watch("taking off", 12.0, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
		eye.watch("flying", 2.5)
		eye.look = Vector2(0.03, 0.01)
		eye.watch("looking round", 0.5)
		eye.look = Vector2.ZERO
		g.controls.tap("look_ahead")
		eye.watch("looking ahead again", 5.0)
		g.controls.boost = true
		eye.watch("boost", 1.5)
		g.controls.boost = false
		eye.watch("no boost", 2.0)
		g.land_or_launch()
		eye.watch("coming down", 60.0, func() -> bool: return g.ship.phase == Ship.Phase.LANDED)
		eye.watch("being down", 6.0)
		g.leave_ship()
		eye.watch("climbing out", 4.0)
		check(g.ship.phase == Ship.Phase.LANDED and g.on_foot, "%s: up, around, down and out" % id)
		check(eye.turn[0] < 18.0, "%s: the view turns without a jerk (%.0f deg/s in one step, %s)" % [id, eye.turn[0], eye.turn[1]])
		check(eye.move[0] < 6.0, "%s: it moves without one (%.1f m/s, %s)" % [id, eye.move[0], eye.move[1]])
		check(eye.zoom[0] < 12.0, "%s: so does the zoom (%.0f deg/s, %s)" % [id, eye.zoom[0], eye.zoom[1]])
	Settings.shake = shook
	shown.free()
	g.queue_free()
	await process_frame

## Watches the view: how much its turning, its way around the ship and its zoom change from one step to the next.
class Eye:
	const DT := 1.0 / 60.0
	var g: Game
	var look := Vector2.ZERO               ## the player's finger. What it does at once is no jerk
	var turn: Array = [0.0, ""]            ## the greatest change, and when
	var move: Array = [0.0, ""]
	var zoom: Array = [0.0, ""]
	var _at := Transform3D.IDENTITY
	var _off := Vector3.ZERO
	var _fov := 0.0
	var _speeds: Array = []                # of all three, a step ago
	var _moves := -1

	func _init(game: Game) -> void:
		g = game

	func watch(part: String, seconds: float, done := Callable()) -> void:
		var steps := roundi(seconds / DT)
		while steps > 0 and not (done.is_valid() and done.call()):
			steps -= 1
			g.world._loaded(g.world._loading)
			g.controls.look = look
			g.step(DT)
			var at := g.cam.transform
			var off := at.origin - (g.hero.position if g.on_foot else g.ship.position)
			var q := (_at.basis.inverse() * at.basis).get_rotation_quaternion()
			var now: Array = [Vector3(q.x, q.y, q.z) * signf(q.w) * 2.0 / DT, (off - _off) / DT, (g.cam.fov - _fov) / DT]
			if look != Vector2.ZERO or _moves != g.world.moves:
				now = []                               # render space has moved, or the finger
			if now and _speeds:
				_worst(turn, rad_to_deg((now[0] - _speeds[0]).length()), part)
				if g.ship.phase != Ship.Phase.LANDED:  # climbing in and out it goes from one to the other
					_worst(move, (now[1] - _speeds[1]).length(), part)
				_worst(zoom, absf(now[2] - _speeds[2]), part)
			_speeds = now
			_at = at
			_off = off
			_fov = g.cam.fov
			_moves = g.world.moves

	func _worst(what: Array, much: float, part: String) -> void:
		if much > what[0]:
			what[0] = much
			what[1] = part

## Every thing stands in its own light. Once the whole landscape went dark whenever the camera was in the shade of a hill.
func test_light() -> void:
	var g := Game.new()
	g.set_process(false)
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	var w := g.world
	var play := func(t: float) -> void:
		for i in ceili(t * 30.0):
			g.controls.clear()
			g.step(1.0 / 30.0)
	play.call(1.0)
	check(w.sunmap.first == 0 and w.sunmap.size == Vector2i(Quality.opt("shade") * SunMap.LEVELS, Quality.opt("shade")), "on the ground there is a map of the shade")
	var at_noon: float = w.sun_light.light_energy
	check(w.sun_light.visible and at_noon > 0.5, "at Adelaide Base the sun shines")
	# the pad on Mars lies at the foot of a cliff: in its shade in the morning, in the sun in the afternoon
	g._on_reference("mars")
	var d := Db.site("mars")
	var mars := w.sol.get_body("mars")
	for hour: float in [-65.0, 45.0]:
		w.sol.set_local_time(mars, d["lon"], hour)
		g._enter("mars", d["lon"], d["lat"])
		g._park_on_pad()
		g._set_foot(true)
		g.leave_ship()
		g.locked = 0.0
		g.cam.switch(CameraRig.Mode.FOOT, 0.0)
		g.cam.snap()
		play.call(3.0)
		var lit := hour > 0.0
		near(w.sun_visible, 1.0 if lit else 0.0, 0.05, "sunlight at the camera, sun at %d degrees" % hour)
		near(g.hero._lit, 1.0 if lit else 0.0, 0.05, "sunlight on the astronaut, sun at %d degrees" % hour)
		check(w.sun_light.visible and w.sun_light.light_energy > 1.0, "the sun shines on the landscape, sun at %d degrees, the camera in the %s" % [hour, "sun" if lit else "shade"])
	# whoever arrives gets out in the sun, and sees the edge of the shade close by
	w.sol.set_local_time(mars, d["lon"], d["hour"])
	g._enter("mars", d["lon"], d["lat"])
	play.call(0.2)
	var pad := g.site.point("pad")
	var east := w.up_at(pad).cross(w.north_at(pad)) * -1.0
	if east.dot(w.sun_dir) < 0.0:                       # the sun is in the east in the morning
		east = -east
	var dark := w.surface_point(pad + east * 60.0)
	var bright := w.surface_point(pad - east * 60.0)
	check(w.hill_light(pad) > 0.95 and w.hill_light(bright) > 0.95 and w.hill_light(dark) < 0.05, "at the hour of the arrival the pad lies in the sun, and 60 m east of it there is shade")
	check(w.hill_light(dark + w.up_at(dark) * 200.0) > 0.95, "but 200 m above that place the sun shines")
	g.ship.position = dark + w.up_at(dark) * 2.0
	g.hero.place(bright, east)
	g.cam.snap()
	for i in 40:
		g._sunshine(1.0 / 30.0)
	check(g.ship._lit < 0.05 and g.hero._lit > 0.95, "the ship is in the shade (%.2f) while the astronaut is in the sun (%.2f)" % [g.ship._lit, g.hero._lit])
	# The search is spread over the frames, and must find the same as one that is done at once.
	var spot := World.Spot.new()
	spot.tick(w, bright, 0.0)
	var frames := 0
	while spot.light > 0.02 and frames < 200:
		spot.tick(w, dark, 1.0 / 60.0)
		frames += 1
	check(spot.light <= 0.02 and frames > 10 and frames < 120, "what walks into the shade gets dark little by little, in %d frames" % frames)
	# the pictures of the shade follow the camera, but not without need
	var m := w.sunmap
	var cam := g.cam.position
	w.update_view(cam, 0.0)
	var n := m.asked
	var most := 0
	for i in 60:
		var was := m.asked
		w.update_view(cam, 1.0 / 60.0)
		most = maxi(most, m.asked - was)
	check(most == 1 and m.asked - n <= 21, "a camera at rest has one picture drawn at a time, %d in a second" % (m.asked - n))
	n = m.asked
	w.update_view(cam + east * 3.2, 1.0 / 60.0)
	check(m.asked > n, "three steps on the finest is drawn anew")
	var gap := 2.0 * SunMap.reach(0) / m.size.y
	check((m.middles[0] / gap).distance_to((m.middles[0] / gap).round()) < 0.001, "its pixels keep their places on the ground")
	w.rebase(cam + east * 3.2)
	n = m.asked
	w.update_view(Vector3.ZERO, 1.0 / 60.0)
	check(m.asked >= n + SunMap.LEVELS, "all of them when the middle of the world has moved")
	w.update_view(w.up_at(cam) * 1000.0, 1.0 / 60.0)
	check(m.first == 2, "from 1000 m high nobody sees the two finest, the first in use is %d" % m.first)
	w.update_view(w.up_at(cam) * 60000.0, 1.0 / 60.0)
	n = m.asked
	w.update_view(w.up_at(cam) * 60000.0, 1.0)
	check(m.first == SunMap.LEVELS and m.asked == n, "and very high up nobody needs any")
	# the steps in the edges of long shadows are as short as they can be
	check(absf(w.sun_light.basis.x.dot(w.up_at(cam))) > absf(w.sun_light.basis.y.dot(w.up_at(cam))), "the shadow map has its many points along the way the shadows fall")
	# in the lee of a hill on Enceladus there is still the light of Saturn, from above and back from the ground
	d = Db.site("enceladus")
	g._on_reference("enceladus")
	g._enter("enceladus", d["lon"], d["lat"])
	for i in 2:                                         # where Saturn stands is known after the first
		w.update_view(g.site.point("pad") + w.up_at(g.site.point("pad")) * 2.0, 0.0)
	var back := w.bounced.y / (w.ground_color().y * w.exposure * w.exposure_bias * w.sun_strength(w.ref))
	check(w.sun_visible < 0.05 and back > World.STARLIGHT.y * 2.0, "in the shade the ground of a moon gives back the light of its planet: %.4f of the sun, %.4f are from the stars" % [back, World.STARLIGHT.y])
	# at night the lamp is out, and behind the edge of the night it still lights the day side in view
	var earth := w.sol.get_body("earth")
	g._on_reference("earth")
	for hour: float in [180.0, 91.5]:
		w.sol.set_local_time(earth, 0.0, hour)
		g._enter("earth", 0.0, 0.0)
		w.update_view(Vector3(0, 60.0, 0), 0.0)
		check(w.sun_light.visible == (hour < 100.0), "%d degrees after noon the lamp is %s" % [hour, "on" if hour < 100.0 else "off"])
	g.queue_free()
	await process_frame
	# what the sun shines on has to ask whether something stands in between
	var lit_ones := 0
	for f in DirAccess.get_files_at("res://shaders"):
		if not f.ends_with(".gdshader"):
			continue
		var code := FileAccess.get_file_as_string("res://shaders/" + f)
		if code.contains("lib/hero.gdshaderinc"):      # the astronaut's shaders share all of their code
			code += FileAccess.get_file_as_string("res://shaders/lib/hero.gdshaderinc")
		var mode := RegEx.create_from_string("render_mode([^;]*);").search(code)
		if code.begins_with("shader_type spatial") and not (mode and mode.get_string(1).contains("unshaded")):
			lit_ones += 1
			check(code.contains("v_lit = ") or code.contains("lib/terrain.gdshaderinc"), f + " knows the shade of hills")
	check(lit_ones >= 7, "%d shaders are lit by the sun" % lit_ones)

## Follow the actual boot nodes, including the rotations inherited from the hips.
func test_gait() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	var a := g.hero
	var pad := g.site.point("pad")
	var c := Controls.new()
	var steps: Array[float] = []
	a.printed.connect(func(_at: Vector3, side: float) -> void: steps.append(side))
	var boot := a._part("FootL")
	for stick: float in [0.55, 1.0]:
		a.place(pad, Vector3.FORWARD)
		steps.clear()
		c.steer = Vector2(0.0, stick)
		var planted := Vector3.INF
		var contacts := 0
		var slip := 0.0
		var high := 0.0
		for i in 120:
			a.simulate(1.0 / 60.0, c, Vector3.FORWARD)
			if i < 24:
				continue
			var ankle := a.to_local(boot.global_position)
			high = maxf(high, ankle.y)
			# Only compare positions while the entire sole rests on the ground.
			if boot.global_basis.y.dot(a.basis.y) > 0.99999 and absf(ankle.y - Astronaut.SOLE) < 0.001:
				if planted != Vector3.INF:
					contacts += 1
					slip = maxf(slip, boot.global_position.distance_to(planted))
				planted = boot.global_position
			else:
				planted = Vector3.INF
		check(contacts >= 3 and slip < 0.003, "stick %.2f: boots stay planted (%d frames, %.4f m slip)" % [stick, contacts, slip])
		check(high > (0.35 if stick > 0.9 else 0.20), "the trailing boot clears the ground (%.3f m)" % high)
		check(steps.size() >= 4 and steps.count(-1.0) >= 2 and steps.count(1.0) >= 2, "both boots make prints")
	# A deck seam can change the support normal in one physics frame.
	var up := a.basis.y
	a.ground_normal = up.rotated(a.basis.x, 0.38)
	a._animate(1.0 / 60.0, up, a.face * a.speed / 60.0)
	var first_tilt := a._pose_normal.angle_to(up)
	for i in 30:
		a._animate(1.0 / 60.0, up, a.face * a.speed / 60.0)
	check(first_tilt > 0.0 and first_tilt < 0.10 and a._pose_normal.angle_to(a.ground_normal) < 0.01,
			"boots ease onto a change in ground slope without delaying the physical contact")
	a.ground_normal = up
	# Boarding finishes the last stride as the suit fades. Its motion is now visual only.
	var phase := a._phase
	steps.clear()
	a.appear(false, true)
	for tick in 8:
		a.fade(1.0 / 30.0)
	check(a.there > 0.0 and a.there < 0.2 and a._phase != phase and steps.is_empty(),
			"the stride continues through the boarding fade without leaving more prints")
	a.appear(true)
	# Against a wall the stick still calls for a run, but neither boot should step.
	a.place(pad, Vector3.FORWARD)
	var wall := Colliders.new()
	wall.box(Transform3D(Basis.IDENTITY, Vector3(0, 1, -1)), Vector3(2, 1, 0.2))
	a.solids = [[a.transform, wall]]
	for i in 30:
		a.simulate(1.0 / 30.0, c, Vector3.FORWARD)
	steps.clear()
	for i in 30:
		a.simulate(1.0 / 30.0, c, Vector3.FORWARD)
	check(steps.is_empty(), "no footsteps while pushing on a wall")
	# Touch down, absorb the impact, then straighten up.
	a.solids.clear()
	a.place(pad, Vector3.FORWARD)
	c.clear()
	c.jump = true
	a.simulate(1.0 / 60.0, c, Vector3.FORWARD)
	c.jump = false
	var hips := a._part("Hips")
	var low := INF
	var drop := 0.0
	for i in 96:
		var before := hips.position.y
		a.simulate(1.0 / 60.0, c, Vector3.FORWARD)
		if a.grounded:
			drop = maxf(drop, before - hips.position.y)
			low = minf(low, hips.position.y)
	check(drop < 0.055 and hips.position.y - low > 0.07, "the knees absorb the landing over several frames")
	# The floor drops away under the boots. A late jump is allowed only after walking off.
	for hz: int in [30, 60, 120]:
		var dt := 1.0 / hz
		for delay: float in [0.06, 0.14]:
			a.place(pad, Vector3.FORWARD)
			a.position += a.basis.y * 2.0
			a.fuel = 1.0
			a.simulate(dt, c, Vector3.FORWARD)
			check(not a.grounded and a.can_jump(), "just over the edge at %d Hz" % hz)
			for i in maxi(0, roundi(delay * hz) - 1):
				a.simulate(dt, c, Vector3.FORWARD)
			c.tap("jump")
			a.simulate(dt, c, Vector3.FORWARD)
			if delay < Astronaut.LEDGE_GRACE:
				check(not a.jetting and a.fuel == 1.0 and a.vel.dot(a.basis.y) > 4.0, "a late jump still pushes off at %d Hz" % hz)
				c.tap("jump")
				a.simulate(dt, c, Vector3.FORWARD)
				check(a.jetting and a.fuel < 1.0, "a second press lights the jet, never a second jump")
			else:
				check(a.jetting and a.fuel < 1.0, "the jet takes over after the grace period at %d Hz" % hz)
			a.simulate(dt, c, Vector3.FORWARD)
			check(not a.jetting, "a short press cannot latch the jet on")
	# Climb onto a rock over a metal deck. Only the highest support supplies the contact.
	var slabs := Colliders.new()
	slabs.drum(Transform3D.IDENTITY, 12.0, 0.12)
	var outcrop := slabs.box(Transform3D(Basis.IDENTITY, Vector3.UP * 0.2), Vector3(10, 0.2, 10))
	outcrop.natural = true
	a.solids = [[Transform3D(Basis.IDENTITY, pad), slabs]]
	a.place(pad, Vector3.FORWARD)
	steps.clear()
	c.steer = Vector2(0.0, 0.6)
	for i in 45:
		a.simulate(1.0 / 30.0, c, Vector3.FORWARD)
	check(a.grounded and g._underfoot() == "step_dust" and steps.is_empty(), "a rock sounds dry and takes no prints")
	check(Sfx.ground_sound("europa", a.surface) == "step_ice", "frozen outcrops crunch underfoot")
	slabs.remove(outcrop)
	for i in 30:
		a.simulate(1.0 / 30.0, c, Vector3.FORWARD)
	check(a.grounded and g._underfoot() == "step_metal" and steps.is_empty(), "the deck below is metal again")
	a.solids.clear()
	# The floating station is firm underfoot, even though no soil is there to take a print.
	var station := Db.site("jupiter")
	g._on_reference("jupiter")
	g._enter("jupiter", station["lon"], station["lat"])
	var deck := g.site.point("pad")
	a.place(deck, Vector3.FORWARD)
	steps.clear()
	c.steer = Vector2(0.0, 0.6)
	for i in 30:
		a.simulate(1.0 / 30.0, c, Vector3.FORWARD)
	check(a.grounded and a.on_metal() and a.position.distance_to(deck) > 1.0 and steps.is_empty(),
			"walking across the Jupiter station leaves no dusty prints")
	g.queue_free()
	await process_frame

## The player can turn either way as the view closes in on the door,
## even past the point where the shorter route around the ship changes.
func _turn_at_door(g: Game) -> void:
	var up := g.world.up_at(g.ship.position)
	var way := g.world.north_at(g.ship.position)
	var start := g.ship.position + way * 18.5 + up * 4.3
	for side: float in [-1.0, 1.0]:
		var goal := g.ship.position + way.rotated(up, side * 2.85) * 5.0
		g.cam._arc = g.cam._around_ship(start, goal)
		g.cam._arc_change = 0.0
		var last := start
		var most := 0.0
		for i in 151:
			var turn := side * (2.85 + 0.9 * smoothstep(0.0, 32.0, i))
			goal = g.ship.position + way.rotated(up, turn) * 5.0
			var eye := g.cam._between(start, goal, smoothstep(0.0, 150.0, i))
			most = maxf(most, eye.distance_to(last))
			last = eye
		check(most < 0.9 and last.distance_to(goal) < 0.001, "turning past half a circle keeps the same arc and reaches the door (%.2f m per frame)" % most)

## What the eye follows must never leap, and nothing may stutter or blink: a whole outing at 60 frames a second.
func test_smooth() -> void:
	var g := Game.new()
	g.set_process(false)
	root.add_child(g)
	var h := Hud.new()
	h.game = g
	root.add_child(h)
	await process_frame
	h.title.visible = false
	g.new_game()
	g.begin(false)
	g.state.tiers["drive"] = 4
	_turn_at_door(g)
	var c := g.controls
	var eye := Steady.new(g, h)
	# plays on for a while and checks how steady it was
	var watch := func(what: String, seconds: float, burns: int, hold: Callable, done: Callable) -> void:
		eye.reset()
		var before := eye.faults.size()
		for i in int(seconds * 60.0):
			if done.call():
				break
			c.clear()
			hold.call()
			g.world._loaded(g.world._loading)
			g.step(1.0 / 60.0)
			h.tick(1.0 / 60.0)
			eye.look(1.0 / 60.0, what)
		check(eye.faults.size() == before, "nothing leaps or blinks: %s" % [eye.faults.slice(before, before + 3)])
		check(eye.most[0] < 0.9 and eye.most[1] < 3.0 and eye.most[2] < 1.6, "%s: the view moves softly (%.2f m, %.1f degrees, zoom %.2f in one frame)" % [what, eye.most[0], eye.most[1], eye.most[2]])
		check(eye.burns <= burns, "%s: the burner does not stutter (on or off %d times)" % [what, eye.burns])
	var never := func() -> bool: return false
	var nothing := func() -> void: pass
	var elsewhere := func() -> void:                # cut: what comes now is another scene
		g.cam.snap()
		_fly(g, 1.0, never)
		eye.forget()
	_fly(g, 0.1, never)
	watch.call("standing", 1.0, 0, nothing, never)
	watch.call("walking", 2.0, 0, func() -> void: c.steer = Vector2(0.3, 1.0), never)
	watch.call("jetpack until empty", 6.0, 4, func() -> void: c.jump = true, never)
	watch.call("coming down", 4.0, 2, nothing, never)
	var ore: Deposit = g.site.deposits.filter(func(d: Deposit) -> bool: return d.alive())[0]
	var at := g.site.transform * ore.position
	g.hero.place(g.world.surface_point(at + g.world.north_at(at) * 3.0), -g.world.north_at(at))
	g.cam.aim = -g.world.north_at(at)
	elsewhere.call()
	watch.call("mining", 1.0, 0, func() -> void: c.use = true, never)
	watch.call("mining no more", 1.0, 0, nothing, never)
	g.hero.place(g.ship.position - g.ship.basis.x * 6.0, g.ship.basis.x)
	g.cam.aim = g.ship.basis.x
	elsewhere.call()
	g.board()
	watch.call("getting in", 2.0, 0, nothing, never)
	g.land_or_launch()
	watch.call("take-off", 6.0, 0, nothing, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
	watch.call("hovering", 2.0, 0, nothing, never)
	watch.call("uninterrupted boost", 14.0, 5, func() -> void:
		c.throttle = 1.0
		c.boost = true
		c.steer = Vector2(0.0, 0.5 if g.ship.altitude < 600.0 else 0.0), never)
	watch.call("boost let go", 2.0, 1, func() -> void: c.throttle = 0.7, never)
	watch.call("turning hard", 3.0, 0, func() -> void: c.steer = Vector2(1.0, -0.4), never)
	var pad := g.site.point("pad")
	var north := g.world.north_at(pad)
	g.ship.place_flying(pad + g.world.up_at(pad) * 260.0 + north * 500.0, Basis.looking_at(-north, g.world.up_at(pad)), 90.0, 0.4)
	elsewhere.call()
	g.land_or_launch()
	watch.call("landing begins", 2.0, 0, nothing, never)
	g.land_or_launch()
	watch.call("landing called off", 2.0, 0, nothing, never)
	g.land_or_launch()
	watch.call("landing", 16.0, 0, nothing, func() -> bool: return g.ship.phase == Ship.Phase.LANDED)
	watch.call("landed", 1.0, 0, nothing, never)
	g.leave_ship()
	watch.call("getting out, looking about", 2.0, 0, func() -> void: c.look = Vector2(0.018, 0.0), never)
	g.board()
	watch.call("getting in again", 2.0, 0, nothing, never)
	g.land_or_launch()
	watch.call("take-off again", 6.0, 0, nothing, func() -> bool: return g.ship.phase == Ship.Phase.FLY)
	g.set_course("moon")
	g.cam.switch(CameraRig.Mode.SHIP, 2.2)                 # as after CONTINUE in the title screen
	g.drive()
	watch.call("drive begins", 6.0, 0, nothing, never)
	g.drive()
	watch.call("drive stopped on the way", 2.0, 0, nothing, never)
	g.drive()
	watch.call("drive to the Moon", 90.0, 0, nothing, func() -> bool: return g.ship.phase != Ship.Phase.DRIVE)
	watch.call("arrived", 3.0, 0, nothing, never)
	# the pad on Mars in the morning: the edge of the shade of a cliff runs across the place
	var mars := g.world.sol.get_body("mars")
	var d := Db.site("mars")
	g._on_reference("mars")
	g.world.sol.set_local_time(mars, d["lon"], -42.0)
	g._enter("mars", d["lon"], d["lat"])
	pad = g.site.point("pad")
	north = g.world.north_at(pad)
	g.ship.place_flying(pad + g.world.up_at(pad) * 260.0 - north * 500.0, Basis.looking_at(north, g.world.up_at(pad)), 90.0, 0.4)
	elsewhere.call()
	g.land_or_launch()
	watch.call("landing on Mars in the morning", 20.0, 0, nothing, func() -> bool: return g.ship.phase == Ship.Phase.LANDED)
	check(g.ship.phase == Ship.Phase.LANDED, "the ship stands on Mars")
	g.leave_ship()
	watch.call("walking out of the shade", 12.0, 0, func() -> void: c.steer = Vector2(0.0, 1.0), never)
	h.queue_free()
	g.queue_free()
	await process_frame

## Nothing is read from storage in the middle of play, and what grows and lies about is there before the player is.
func test_ahead() -> void:
	var stock := Stock.new()
	root.add_child(stock)
	while is_instance_valid(stock):
		await process_frame
	check(Stock.kept.size() > 150 and null not in Stock.kept, "sounds, icons, models and plants are read while the title is showing (%d files)" % Stock.kept.size())
	var ready := {"res://assets/sky/milkyway.jpg": true}         # the sky has it from the start
	for f in Stock.wanted():
		ready[f] = true
	var g := Game.new()
	g.set_process(false)
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	for body: String in Db.table("sites"):
		g._on_reference(body)
		g._enter(body, Db.site(body)["lon"], Db.site(body)["lat"])
		await process_frame                    # the rocks of the last world are gone now
		var here := ready.duplicate()
		for f in World.paints(body):
			here[f] = true
		var late := {}
		var look := func(m: Material) -> void:
			if m is ShaderMaterial and m.shader:
				for u: Dictionary in m.shader.get_shader_uniform_list():
					var t: Variant = m.get_shader_parameter(u["name"])
					if t is Texture and t.resource_path != "" and not here.has(t.resource_path):
						late[t.resource_path] = true
		look.call(g.world.terrain_mat)
		g.scatter.fill_now(g.cam.position)
		for n: Node in g.site.find_children("*", "", true, false) + g.scatter.get_children():
			if n.scene_file_path != "" and not here.has(n.scene_file_path):
				late[n.scene_file_path] = true
			if n is GeometryInstance3D:
				look.call(n.material_override)
				var mesh: Mesh = n.mesh if n is MeshInstance3D else n.multimesh.mesh if n is MultiMeshInstance3D and n.multimesh else null
				for k in mesh.get_surface_count() if mesh else 0:
					look.call(mesh.surface_get_material(k))
		check(late.is_empty(), "%s: all pictures and models are there on arrival, except %s" % [body, late.keys()])
	# low and fast over the base
	g._on_reference("earth")
	g._enter("earth", Db.site("earth")["lon"], Db.site("earth")["lat"])
	g._set_foot(false)
	g.locked = 0.0
	g.ship.place_flying(g.world.surface_point(Vector3.ZERO) + Vector3.UP * 60.0, Basis(Vector3.UP, 1.2), Ship.LOCAL_SPEED, 1.0)
	g.cam.switch(CameraRig.Mode.SHIP, 0.0)
	g.step(1.0 / 60.0)
	g.scatter.fill_now(g.cam.position)
	var empty := 0
	var all := 0
	for i in 240:
		g.controls.clear()
		g.controls.throttle = 1.0
		g.controls.steer = Vector2(0.0, clampf((60.0 - g.ship.ground) * 0.02, -0.6, 0.6))
		g.step(1.0 / 60.0)
		var since := Time.get_ticks_msec()     # on a phone the other threads have a whole frame for it
		while g.scatter._done.size() < g.scatter._jobs.size() and Time.get_ticks_msec() - since < 300:
			OS.delay_msec(1)
		if i > 60 and i % 12 == 0:
			for y in g.scatter._layers:
				if y.reach < g.ship.speed:
					continue
				for key: Vector4i in y.want:
					if y.want[key] < y.reach * y.reach * 0.3:
						all += 1
						empty += int(not g.scatter._cells.has(key))
	check(g.ship.speed > 200.0 and all > 1000 and empty < all * 0.05, "at %.0f m/s trees and rocks are there in time: %d of %d places near the ship are still empty" % [g.ship.speed, empty, all])
	g.queue_free()
	await process_frame

## Every sound that loops, played over its seam by the game's own decoder. A jump there would tick each time round.
func test_sound() -> void:
	var loops := {}
	for f: String in ["res://src/audio/sfx.gd", "res://src/play/game.gd"]:
		for m in RegEx.create_from_string("loop\\(\"(\\w+)\"").search_all(FileAccess.get_file_as_string(f)):
			loops[m.get_string(1)] = true
	for n: String in Sfx.WINDS:
		loops[n] = true
	for f in DirAccess.get_files_at(Sfx.DIR):
		if f.begins_with("music_") and f.ends_with(".ogg"):
			loops[f.get_basename()] = true
	for body: String in Db.table("sites"):
		check(Sfx.TRACKS.has(body) and loops.has("music_" + Sfx.TRACKS[body]), "%s has its music" % body)
		for n: String in Sfx.WEATHER.get(body, {}):
			check(n in Sfx.WINDS, "%s: %s is a sound that the weather may use" % [body, n])
	check(loops.size() > 20, "found the sounds that loop: %d" % loops.size())
	for n: String in loops:
		var s := load(Sfx.DIR + n + ".ogg").duplicate() as AudioStreamOggVorbis
		if not check(s != null, n + ".ogg is there"):
			continue
		s.loop = true
		var p := s.instantiate_playback()
		var second := int(AudioServer.get_mix_rate())
		p.start(s.get_length() - 1.0)
		var w := p.mix_audio(1.0, second * 2)
		var bends: PackedFloat32Array = []        # how far each step is off the mean of its neighbours
		var tick := 0.0
		for i in range(2, w.size() - 1):
			var d := w[i] * 1.5 - w[i - 1] * 1.5 + w[i - 2] * 0.5 - w[i + 1] * 0.5
			var bend := maxf(absf(d.x), absf(d.y))
			bends.append(bend)
			if absi(i - second) < 8:
				tick = maxf(tick, bend)
		bends.sort()
		check(tick < maxf(bends[int(bends.size() * 0.999)] * 1.5, 0.0015), "%s does not tick where it starts again (%.4f, usually up to %.4f)" % [n, tick, bends[int(bends.size() * 0.999)]])
	var fx := Sfx.new()
	root.add_child(fx)
	check(Sfx.ground_sound("earth", Astronaut.Surface.GROUND) == "step_grass", "dry ground at Adelaide")
	check(Sfx.ground_sound("earth", Astronaut.Surface.WATER) == "step_wet", "wading uses wet steps")
	check(Sfx.ground_sound("earth", Astronaut.Surface.METAL) == "step_metal", "deck plates have a metallic step")
	check(Sfx.ground_sound("moon", Astronaut.Surface.GROUND) == "step_dust" and Sfx.ground_sound("europa", Astronaut.Surface.GROUND) == "step_ice", "dust and ice have different boot contacts")
	for surface: String in ["metal", "dust", "grass", "ice", "wet"]:
		var prefix := "step_" + surface
		var previous := -1
		var varied := true
		for step_index in 96:
			var take := fx._boot_take(prefix)
			varied = varied and take >= 0 and take < 3 and take != previous
			previous = take
		check(varied, "successive " + surface + " steps use different recordings")
		for version in 3:
			var clip := fx._stream(prefix + str(version))
			check(clip != null and clip.get_length() > 0.25 and clip.get_length() < 0.65, "a short boot contact on " + surface)
	check(AudioServer.get_bus_effect_count(0) > 0 and AudioServer.get_bus_effect(0, 0) is AudioEffectHardLimiter, "many loud sounds at once are held back before they crackle")
	# Exercise a live playback too. Wind and engine levels change throughout flight.
	fx.set_process(false)
	for target: float in [0.75, 0.18, 0.0, 0.45]:
		Sfx.loop("engine_low", target)
		for i in 60:
			fx._process(1.0 / 60.0)
			if i % 10 == 0:
				await process_frame
		var engine: AudioStreamPlayer = fx._loops["engine_low"]["p"]
		if target > 0.0:
			check(engine.playing and absf(engine.volume_linear - target) < 0.002, "live engine fades to %.2f" % target)
		else:
			check(not engine.playing, "the engine stops once the fade is over")
	fx.queue_free()
	await process_frame

## Opens every screen at the shapes phones and tablets come in. Buttons must be reachable and big
## enough for a thumb, and no text may be cut off.
func test_layout() -> void:
	var g := Game.new()
	root.add_child(g)
	var h := Hud.new()
	h.game = g
	root.add_child(h)
	await process_frame
	for px: Vector2i in [Vector2i(3120, 1440), Vector2i(1920, 1080), Vector2i(2560, 1600)]:
		root.size = px
		var view := Vector2(px) * (1280.0 / px.x if float(px.x) / px.y < 1280.0 / 576.0 else 576.0 / px.y)
		root.content_scale_size = Vector2i(1280, 576)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		var shape := "%d:%d" % [px.x, px.y]
		g.new_game()
		g.menu_scene()
		Quality.note = "The game stopped too early last time, so its graphics are on Medium now. SETTINGS can change that."
		h.show_title()
		await _settle(g, h)
		_inspect(h, view, shape + " title")
		var free := h.title._note.get_global_rect()
		check(Rect2(Vector2.ZERO, view).encloses(free) and not free.intersects(h.title._menu.get_global_rect()), shape + " the note stands beside the menu")
		Quality.note = ""
		h.title._show_credits()
		await _settle(g, h)
		_inspect(h, view, shape + " credits")
		h.title._show_licences()
		await _settle(g, h)
		_inspect(h, view, shape + " licences")
		check(h.title.back() and not h.title._credits, shape + " back closes the licences")
		h.hide_title()
		h.title.visible = false
		g.new_game()
		g.begin(false)
		for k: String in Db.table("items"):
			g.state.add(k, 88)
		for id: String in Db.table("codex"):
			g.state.codex[id] = true
		await _settle(g, h)
		_inspect(h, view, shape + " on foot")
		# messages stay on the screen, however much they have to say
		h.toast("info", "Aboard from your first journey", "99 Iron, 99 Carbon, 99 Water ice, 99 Helium-3, mining beam, oxygen tanks, main engines")
		h.toast("codex", "Mandjet and Mahilani", "New place in the codex")
		h.toast("info", "Survey run abandoned", "Fly through the blue ring to start again")
		await _settle(g, h)
		for p: Control in h._toasts.get_children():
			check(Rect2(Vector2.ZERO, view).encloses(p.get_global_rect()), "%s: a message stays on the screen (%s)" % [shape, p.get_global_rect()])
		_inspect(h, view, shape + " messages")
		# the orange mark is on the goal when that is in view, and at the edge of the screen when it is not
		g.story.jump_to("dish")
		for turn: float in [0.0, PI]:
			g.cam.aim = (g.story.marker() - g.hero.position).normalized().rotated(Vector3.UP, turn)
			g.cam.snap()
			await _settle(g, h)
			check(("goal" if turn == 0.0 else "goal>") in h.marks.drawn, "%s: the goal is marked, looking %s (%s)" % [shape, "at it" if turn == 0.0 else "away", h.marks.drawn])
		h.open("mission")
		for tab: String in ["mission", "expeditions", "map", "workshop", "codex", "settings"]:
			h.page(tab)
			await _settle(g, h)
			_inspect(h, view, "%s %s" % [shape, tab])
			if tab == "settings":
				var tall := h.tablet.find_children("*", "ScrollContainer", true, false).filter(func(c: ScrollContainer) -> bool: return c.is_visible_in_tree() and c.get_child(0).get_combined_minimum_size().y > c.size.y + 0.5)
				check(tall.is_empty(), shape + " all settings are in view at once")
		h.close()
		await _settle(g, h)
	h.queue_free()
	g.queue_free()
	await process_frame

## The first steps on a new world: there is a look at the world over its horizon, whichever way the ship came in, and
## nobody has to look for longer than they like.
func test_vista() -> void:
	root.size = Vector2i(1280, 576)
	var g := Game.new()
	root.add_child(g)
	var h := Hud.new()
	h.game = g
	root.add_child(h)
	await process_frame
	h.title.visible = false
	var view := g.cam.get_viewport().get_visible_rect()
	var spoken: Array[String] = []
	g.new_game()
	g.begin(false)
	g.story.say.connect(func(_who: String, text: String) -> void: spoken.append(text))
	var never := func() -> bool: return false
	var go_to := func(id: String) -> void:
		g._on_reference(id)
		g._enter(id, Db.site(id)["lon"], Db.site(id)["lat"])
		g.arrived_at = id
		g._set_foot(false)
		_fly(g, 0.1, never)
	var land := func(id: String, yaw: float) -> bool:
		g.state.landed.erase(id)
		var pad := g.site.point("pad")
		var up := g.world.up_at(pad)
		var way := g.world.north_at(pad).rotated(up, -deg_to_rad(yaw))
		g.ship.place_flying(pad + up * 150.0 - way * 260.0, Basis.looking_at(way, up), 50.0, 0.3)
		g.locked = 0.0
		g.land_or_launch()
		_fly(g, 60.0, func() -> bool: return g.ship.phase == Ship.Phase.LANDED)
		_fly(g, 0.5, never)
		return check(g.ship.phase == Ship.Phase.LANDED, "%s from %d degrees: the ship is down" % [id, yaw])
	var worlds := {"io": ["jupiter", "loki"], "europa": ["jupiter", "europa_scan"], "ganymede": ["jupiter", "free"], "callisto": ["jupiter", "free"],
			"enceladus": ["saturn", "free"], "charon": ["pluto", "free"], "moon": ["", "eagle"], "mars": ["", "rover"]}
	for id: String in worlds:
		go_to.call(id)
		for yaw: float in ([20.0, 110.0, 200.0, 290.0] if worlds[id][0] != "" else [20.0]):
			var where := "%s from %d degrees" % [id, yaw]
			g.story.jump_to(worlds[id][1])
			g.story.forget()
			g.story.begin()
			if not land.call(id, yaw):
				continue
			g.story._lines.clear()
			g.story._line_wait = 0.0
			spoken.clear()
			g.leave_ship()
			g.story.queue([["h", "Something that can wait."]])
			var goal := g.story.marker()
			if worlds[id][0] == "":
				check(not g.vista.on(), where + ": nothing large stands low in this sky, so nothing holds the view")
				if goal != Vector3.INF:
					check(g.cam.aim.angle_to(g.level(goal - g.hero.position)) < 0.3 or not g.cam.free_way(g.hero.chest(), g.level(goal - g.hero.position), 14.0), where + ": the view goes to where the way goes on, unless the ship is in it")
				g.board()
				continue
			check(g.vista.on() and g.vista.globe.body.id == worlds[id][0], "%s: a look at %s" % [where, worlds[id][0]])
			if not g.vista.on():
				continue
			var t := 0.0
			var seen := 0
			var looked := 0
			var fastest := 0.0
			var faint := 1.0
			var quiet := true
			while g.vista.on() and t < 12.0:
				var globe := g.vista.globe
				var was := g.cam.aim
				g.step(1.0 / 30.0)
				h.tick(1.0 / 30.0)
				t += 1.0 / 30.0
				quiet = quiet and (spoken.is_empty() or not g.vista.on())
				if t > 0.1:
					fastest = maxf(fastest, was.angle_to(g.cam.aim) * 30.0)
				if t > 2.3 and t < Vista.REST:
					looked += 1
					faint = minf(faint, h._show)
					var at := g.cam.position + globe.dir * 5000.0
					var on := g.cam.unproject_position(at) if not g.cam.is_position_behind(at) else Vector2.INF
					var r := g.cam.unproject_position(at + g.cam.basis.x * globe.ang * 5000.0).distance_to(on) if on != Vector2.INF else 0.0
					var l := (at - (g.hero.position + g.world.up_at(g.hero.position) * 1.6)) * g.cam.basis
					if view.grow(-r * 0.4).has_point(on) and CameraRig.beside(l, g.cam._shoulder, g.cam._reach) > 0.0 and g.cam.free_way(g.cam.position, globe.dir, 30.0):
						seen += 1
			check(looked > 20 and seen == looked, "%s: %s is in the picture all the while, beside the astronaut and not behind the ship (%d of %d)" % [where, worlds[id][0], seen, looked])
			check(t < Vista.REST + Vista.TURN + 0.1, "%s: it is over after %.1f s" % [where, t])
			check(fastest < 2.0, "%s: the view turns calmly (%.0f degrees in a second)" % [where, rad_to_deg(fastest)])
			check(faint < 0.25, "%s: the interface steps back (%.2f)" % [where, faint])
			check(quiet, where + ": the radio waits")
			if goal != Vector3.INF:
				check(g.cam.aim.angle_to(g.level(goal - g.hero.position)) < 0.3, "%s: in the end one looks where the way goes on (%.0f degrees beside it)" % [where, rad_to_deg(g.cam.aim.angle_to(g.level(goal - g.hero.position)))])
			for i in 30:
				g.step(1.0 / 30.0)
				h.tick(1.0 / 30.0)
			check("Something that can wait." in spoken and h._show > 0.95, where + ": then everything goes on")
			g.board()
	# the first touch ends it, and the view stays where it is
	go_to.call("charon")
	for what: String in ["look", "walk", "jump", "tap"]:
		land.call("charon", 100.0)
		g.leave_ship()
		_fly(g, 1.5, never)
		check(g.vista.on(), "Charon once more, before the player wants to " + what)
		var was := g.cam.aim
		match what:
			"look": g.controls.look = Vector2(0.01, 0.0)
			"walk": g.controls.steer = Vector2(0.0, 1.0)
			"jump": g.controls.jump = true
			"tap": g.controls.tap("scan")
		g.step(1.0 / 30.0)
		check(not g.vista.on() and was.angle_to(g.cam.aim) < 0.03, "%s: it ends at once, without a jerk (%.3f)" % [what, was.angle_to(g.cam.aim)])
		g.controls.clear()
		_fly(g, 2.0, never)
		g.board()
	# and the second time nobody holds anybody up
	g.leave_ship()
	check(not g.vista.on(), "it comes once in a world")
	h.queue_free()
	g.queue_free()
	await process_frame

## Clouds in banks with open sky between them, always the same ones at the same place, and the dust of Mars.
func test_sky() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	g.begin(false)
	_fly(g, 1.0, func() -> bool: return false)
	var cu := g.world.cumulus
	var pad := g.site.point("pad")
	var up := g.world.up_at(pad)
	var overhead := INF
	for c: Dictionary in cu._clouds:
		var r := cu.global_transform * (c["o"] as Vector3) - pad
		overhead = minf(overhead, rad_to_deg(r.angle_to(up) - atan(float(c["w"]) * 0.42 / r.length())))
	check(overhead > 40.0 and cu.shade > 0.98, "on the first morning the sky is open over the hangar (%.0f degrees around the zenith) and the sun shines" % overhead)
	check(cu._clouds.size() > 40, "and there are clouds all around (%d)" % cu._clouds.size())
	# through the middle of the biggest cloud around
	var big: Dictionary = cu._clouds[0]
	for c in cu._clouds:
		big = c if c.has("o") and c["w"] > big["w"] else big
	g.board()
	g.locked = 0.0
	var mid := cu.global_transform * (big["o"] as Vector3)
	var way := g.world.north_at(mid)
	g.ship.place_flying(mid + g.world.up_at(mid) * float(big["w"]) * 0.02 - way * float(big["w"]), Basis.looking_at(way, g.world.up_at(mid)), 160.0, 0.6)
	g.cam.switch(CameraRig.Mode.SHIP, 0.0)
	var foggy := 0
	var thickest := 0.0
	for i in 900:
		g.world._loaded(g.world._loading)
		g.step(1.0 / 30.0)
		foggy += int(g.world.mist > 0.3)
		thickest = maxf(thickest, g.world.mist)
	check(thickest > 0.8 and foggy > 60, "through a cloud one flies in fog (%.2f, for %.1f s)" % [thickest, foggy / 30.0])
	check(g.world.mist < 0.05 and g.world.sky.visible and not g.wisps.visible, "and behind it the air is clear again")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var radius := g.world.ref.radius
	var most := 0
	var narrow := INF
	var bare := 0
	var close := 0
	var same := true
	for k in 120:
		var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		cu._gather(d, radius, Basis.IDENTITY)
		var here: Array[Dictionary] = cu._clouds.duplicate()
		most = maxi(most, here.size())
		bare += int(here.size() < 12)
		var east := Vector3.UP.cross(d).normalized()
		var north := d.cross(east)
		var at := PackedVector2Array()
		for c in here:
			at.append(Vector2((c["p"] as Vector3).dot(east), (c["p"] as Vector3).dot(north)) * radius)
		var open := 0.0
		for y in range(-8, 9, 2):
			for x in range(-8, 9, 2):
				var gap := INF
				for i in at.size():
					gap = minf(gap, at[i].distance_to(Vector2(x, y) * 1000.0) - float(here[i]["w"]) * 0.42)
				open = maxf(open, gap)
		narrow = minf(narrow, open)
		for i in at.size():
			for j in i:
				if at[i].distance_to(at[j]) < 1500.0:
					close += 1
					break
		# 600 m on the same clouds stand where they stood
		cu._gather((d + east * 600.0 / radius).normalized(), radius, Basis.IDENTITY)
		var next := {}
		for c in cu._clouds:
			next[c["p"]] = c["w"]
		for i in at.size():
			if at[i].length() < CloudField.REACH - 700.0:
				same = same and next.get(here[i]["p"], -1.0) == here[i]["w"]
	check(most < CloudField.MAX / 2, "there is room for all of them (%d of %d)" % [most, CloudField.MAX])
	check(narrow > 1500.0, "everywhere is open sky between the banks (at least %.0f m around one place)" % narrow)
	check(bare < 12 and close > 4000, "they stand together (%d with a neighbour), and hardly a place is without any (%d of 120)" % [close, bare])
	check(same, "who flies on sees the same clouds, only from nearer")
	for id: String in ["mars", "moon", "io", "earth"]:
		if id != "earth":
			g._on_reference(id)
		g._enter(id, Db.site(id)["lon"], Db.site(id)["lat"])
		g._park_on_pad()
		g._set_foot(true)
		g.leave_ship()
		_fly(g, 0.5, func() -> bool: return false)
		check((g.world.dust > 0.2) == (id == "mars"), "%s: dust in the distance: %.2f" % [id, g.world.dust])
		if id == "mars":
			pad = g.site.point("pad")
			g._set_foot(false)
			g.ship.place_flying(pad + g.world.up_at(pad) * 1500.0, Basis.looking_at(g.world.north_at(pad), g.world.up_at(pad)), 60.0, 0.3)
			g.cam.switch(CameraRig.Mode.SHIP, 0.0)
			_fly(g, 0.5, func() -> bool: return false)
			check(g.world.dust < 0.01, "and from 1500 m up the air is clear (%.2f)" % g.world.dust)
	# A round atmosphere would detach from the poles of a flattened giant in orbit.
	var giant := g.world.sol.get_body("jupiter")
	g._on_reference(giant.id)
	for distance: float in [7.0, 3.5, 0.8]:
		g.world.enter(giant.id, 45.0, -10.0, giant.radius * distance)
		g.world.update_view(Vector3.ZERO, 0.0, Vector3.DOWN)
		var air_shape: Vector4 = (g.world.dome.material_override as ShaderMaterial).get_shader_parameter("polar")
		var globe: Celestial.Globe = g.world.sky.globes[giant.id]
		var shape: Vector3 = globe.mat.get_shader_parameter("oblate")
		check(is_equal_approx(shape.y, air_shape.w) and (shape.y < 1.0 if distance > 2.0 else shape.y == 1.0),
				"the atmosphere follows Jupiter’s polar radius on approach (%.3f)" % air_shape.w)
	g.queue_free()
	await process_frame

## The centre of a cluster's bounding box can be empty between crystals.
func _hits_ore(d: Deposit) -> bool:
	var triangles := PackedVector3Array()
	for mi in Props.meshes(d._visual):
		for v in mi.mesh.get_faces():
			triangles.append(mi.transform * v)
	var focus := d.target()
	for i in 16:
		var eye := focus + Vector3(5, 1, 0).rotated(Vector3.UP, TAU * i / 16.0)
		var hit := false
		for j in range(0, triangles.size(), 3):
			if Geometry3D.ray_intersects_triangle(eye, focus - eye, triangles[j], triangles[j + 1], triangles[j + 2]) != null:
				hit = true
				break
		if not hit:
			return false
	return true

## Ore sits below the reference sphere in many valleys. All the ways of
## finding it must agree on a point on the model, even as it is mined.
func test_ore() -> void:
	for id: String in Db.table("items").keys() + ["canister"]:
		var d := Deposit.new()
		d.setup(id, "sample", 1.0, Vector3.ZERO, "canister" if id == "canister" else "")
		check(_hits_ore(d), "%s: the pin falls on the model from every side" % id)
		d.free()
	var g := Game.new()
	root.add_child(g)
	var h := Hud.new()
	h.game = g
	root.add_child(h)
	await process_frame
	h.title.visible = false
	g.new_game()
	g.begin(false)
	for pair: Array in [["moon", "drive2"], ["mars", "drive3"], ["europa", "europa_scan"]]:
		var id: String = pair[0]
		var data := Db.site(id)
		g._on_reference(id)
		g._enter(id, data["lon"], data["lat"])
		g._park_on_pad()
		g._set_foot(true)
		g.story.jump_to(pair[1])
		g.story.forget()
		var ore := g.site.deposits[0]
		var base := g.site.transform * ore.position
		var way := g.world.north_at(base)
		g.hero.place(g.world.surface_point(base - way * 6.0), way)
		g.cam.switch(CameraRig.Mode.FOOT, 0.0)
		g.cam.aim = (way - g.world.up_at(base) * 0.19).normalized()
		g.cut()
		g.cam.update(0.1, Vector2.ZERO)
		var centre := g.site.transform * ore.target()
		if id in ["moon", "mars"]:
			check(g.world.altitude(base) < -60.0, "%s: ore lies in a deep basin" % id)
		var goal := g.markers()[0]
		check(goal.kind == "goal" and goal.pos.distance_to(centre) < 0.001 and goal.dist < Game.MINE_RANGE,
				"%s: the objective is on the deposit, even below the datum" % id)
		var pixel := g.cam.unproject_position(centre)
		var spot := h.marks._spot(goal)
		check(spot != null and not spot.off and spot.p.distance_to(pixel) < 0.1, "%s: objective projects onto the ore" % id)
		var message := Control.new()
		message.position = pixel - Vector2(30, 20)
		message.size = Vector2(60, 40)
		h.marks.covered = [message]
		check(h.marks._spot(goal).p.distance_to(pixel) < 0.1, "%s: a message cannot move the pin away from the ore" % id)
		h.marks.covered.clear()
		message.free()
		g.scanner.tick(2.0)
		g.scanner.start()
		g.scanner.tick(0.25)
		var scan := g.scanner.target
		if not check(scan != null and scan.node == ore and g.scanner.revealed.has(scan), "%s: scan identifies the marked ore" % id):
			continue
		check((g.site.transform * scan.pos).distance_to(centre) < 0.001, "%s: analysis centres on the same point" % id)
		g.story.jump_to("free")
		g.story.forget()
		var items := g.markers().filter(func(m: Game.Mark) -> bool: return m.kind == "item")
		if check(not items.is_empty(), "%s: the scanner shows a pin in free exploration" % id):
			var pin := h.marks._spot(items[0])
			check(pin != null and not pin.off and pin.p.distance_to(pixel) < 0.1, "%s: the pin tip stays on the ore" % id)
		g.world.rebase(g.hero.position)
		check(g.cam.unproject_position(g.site.transform * scan.pos).distance_to(pixel) < 0.1, "%s: moving the origin keeps the pin aligned" % id)
		g.controls.use = true
		g._mine(0.6)
		check(g.mining == ore and g.hero.aim.distance_to(g.site.transform * scan.pos) < 0.001, "%s: the beam hits the pin" % id)
		var before := scan.pos
		ore.animate(0.2)
		check(before.distance_to(scan.pos) > 0.01 and scan.pos == ore.target(), "%s: the pin follows the shrinking mesh" % id)
		g._mine(6.0)
		g.controls.use = false
		g._mine(0.0)
		g.scanner.tick(0.1)
		check(not g.scanner.busy and not g.scanner.revealed.has(scan) and g.near_deposit() == null, "%s: no pin, scan or mining target after depletion" % id)
	h.queue_free()
	g.queue_free()
	await process_frame

## A Workshop detour leads to the same rock for the whole walk. It can finish
## mid-mission without changing the story step or the next flight.
func test_tracking() -> void:
	root.size = Vector2i(1280, 576)
	var g := Game.new()
	root.add_child(g)
	var h := Hud.new()
	h.game = g
	root.add_child(h)
	await process_frame
	h.title.visible = false
	g.new_game()
	g.begin(false)
	g.story.jump_to("dish")
	g.story.forget()
	g.course = "moon"
	var mission := g.story.marker()
	g.track("engine", "titanium")
	check(g.tracked == null and g.destination() == mission, "no titanium on Earth to track")
	g.track("engine", "iron")
	var first := g.tracked
	var rock := g.destination()
	check(first == g.site.deposits[1] and g.tracked_cost() == 8, "the nearest iron for the next engine tier")
	check(rock != mission and g.markers()[0].pos == rock, "the orange diamond follows the detour")
	var to := rock - g.hero.position
	var left := to.length() - Game.MINE_RANGE
	check(left > 1.0 and h._gather_text().ends_with("m to mining range"), "distance to beam range when stopped")
	g.hero.vel = to.normalized() * 3.0
	check(h._gather_text().ends_with("Mining range in " + Db.eta_text(left / 3.0)), "ETA counts down to beam range")
	g.hero.vel = -g.hero.vel
	check(h._gather_text().ends_with("m to mining range"), "no false countdown walking away")
	var other := g.site.transform * g.site.deposits[0].target()
	var between := g.world.surface_point(rock.lerp(other, 0.62))
	g.hero.place(between, (other - rock).normalized())
	g.stop_tracking()
	g.story.jump_to("iron")
	g.cam.aim = (rock - between).normalized()
	g.cam.snap()
	g.cam.update(0.0, Vector2.ZERO)
	check(g.destination() == other and g.near_deposit() == g.site.deposits[0], "mining follows the mission diamond even while facing a second deposit")
	g.story.jump_to("dish")
	g.story.forget()
	g.hero.place(g.world.surface_point(rock), Vector3.FORWARD)
	g.track("engine", "iron")
	g.hero.place(between, (other - rock).normalized())
	g._update_tracking()
	check(g.local_deposit("iron") != first and g.tracked == first, "walking past other iron keeps the chosen rock")
	check(g.near_deposit() == first and h._gather_text().ends_with("Ready to mine"), "in reach of two deposits, mine the marked one")
	g.scanner.start()
	check(g.scanner.target != null and g.scanner.target.node == first, "the scanner also picks the marked rock")
	g.controls.use = true
	g._mine(6.0)
	g._update_tracking()
	check(g.state.count("iron") == 4 and g.tracked == g.site.deposits[0], "another live deposit is marked after depletion")
	g._mine(6.0)
	g.controls.use = false
	g.step(1.0 / 60.0)
	check(g.state.count("iron") == 8 and not g.tracked and g.tracked_upgrade.is_empty(), "enough for the recipe ends the walk")
	check(g.story.current()["id"] == "dish" and g.destination() == mission and g.course == "moon", "the story and planned flight are intact")
	g.track("engine", "iron")
	check(not g.tracked, "a full hold for this ingredient needs no detour")
	g.track("shield", "carbon")
	check(g.tracked != null and g.tracked.item == "carbon", "another recipe can be followed")
	g._set_foot(false)
	check(not g.tracked and not g.local_deposit("carbon"), "boarding ends the walk")
	var moon := Db.site("moon")
	g._enter("moon", moon["lon"], moon["lat"])
	g._park_on_pad()
	g._set_foot(true)
	g.hero.place(g.site.point("pad"), Vector3.FORWARD)
	g.track("drive", "titanium")
	h.open("workshop")
	await _settle(g, h)
	_inspect(h, Vector2(1280, 576), "two ingredient actions at phone height")
	check(h.tablet._page.picked == "drive" and g.tracked and g.local_deposit("helium") != null, "both lunar ingredients are available")
	h.close()
	g.site.relay.begin()
	g._update_tracking()
	check(not g.tracked and not g.local_deposit("helium"), "a timed relay takes priority")
	h.queue_free()
	g.queue_free()
	await process_frame

## Goal, ship and the lights of a relay, wherever the player looks: at the edge of the screen each can be read.
func test_marks() -> void:
	var g := Game.new()
	root.add_child(g)
	var h := Hud.new()
	h.game = g
	root.add_child(h)
	await process_frame
	h.title.visible = false
	for px: Vector2i in [Vector2i(3120, 1440), Vector2i(2560, 1600)]:
		root.size = px
		root.content_scale_size = Vector2i(1280, 576)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		var shape := "%d:%d" % [px.x, px.y]
		g.new_game()
		g.begin(false)
		g.story.jump_to("eagle")
		var d := Db.site("moon")
		g._on_reference("moon")
		g._enter("moon", d["lon"], d["lat"])
		g._park_on_pad()
		g._set_foot(true)
		var goal := g.story.marker()
		var way := goal - g.ship.position
		for spot: Array in [["both in line", goal + way.normalized() * 25.0], ["goal behind the ship", g.ship.position - way.normalized() * 30.0], ["in between", goal - way * 0.4], ["beside", goal + way.cross(g.world.up_at(goal)).normalized() * 40.0]]:
			g.hero.place(g.world.surface_point(spot[1]), way.normalized())
			await _look_round(g, h, "%s %s" % [shape, spot[0]], 10)
		var stone := g.site.point("relay")
		g.story.jump_to("moon_res")
		g.hero.place(g.world.surface_point(stone + g.world.north_at(stone) * 2.6), g.world.north_at(stone))
		_fly(g, 2.0, func() -> bool: return g.prompt() == "TOUCH")
		g.interact()
		await _look_round(g, h, shape + " relay", 20)
	# the way to another world: over the ground the compass shows it, and nothing floats over the ship; in space an arrow does
	g.story.jump_to("to_mars")
	g._on_reference("earth")
	g._enter("earth", Db.site("earth")["lon"], Db.site("earth")["lat"])
	g._set_foot(false)
	g.set_course("mars")
	for high: float in [400.0, 0.6 * g.world.ref.radius]:
		var up := g.world.up_at(g.site.point("pad"))
		g.ship.place_flying(g.site.point("pad") + up * high, Basis.looking_at(g.world.north_at(g.site.point("pad")), up), 60.0, 0.3)
		g.cam.switch(CameraRig.Mode.SHIP, 0.0)
		g.cut()
		_fly(g, 0.2, func() -> bool: return false)
		var arrows := 0
		var dots := 0
		for turn in 24:
			g.cam._free = Vector2(TAU * turn / 24.0, 0.0)
			g.cam._free_idle = 0.0
			g.cam.update(0.0, Vector2.ZERO)
			h.marks.tick(0.0)
			arrows += int(h.marks._spots.any(func(s: MarkerLayer.Spot) -> bool: return s.off and s.mark.kind == "body"))
			dots += int(h.marks.has_compass() and h.marks._marks.any(func(m: Game.Mark) -> bool: return m.kind == "body"))
		if high < 1000.0:
			check(arrows == 0 and dots == 24, "over the ground the compass alone shows where Mars is (%d arrows, %d dots)" % [arrows, dots])
		else:
			check(arrows > 8 and dots == 0, "in space an arrow shows where it is (%d arrows, %d dots)" % [arrows, dots])
	h.queue_free()
	g.queue_free()
	await process_frame

## From standing beside the ship to standing on another world the controls change a dozen times.
func test_change() -> void:
	root.size = Vector2i(1280, 576)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	var g := Game.new()
	root.add_child(g)
	var h := Hud.new()
	h.game = g
	root.add_child(h)
	await process_frame
	h.title.visible = false
	g.new_game()
	g.begin(false)
	g.state.tiers = {"drive": 4, "jet": 1, "engine": 1}
	g._apply_upgrades()
	g.story.jump_to("to_moon")
	var tidy := Tidy.new(g, h)
	var play := func(part: String, seconds: float, done := Callable()) -> void:
		var throttle := g.controls.throttle
		var steer := g.controls.steer
		for i in roundi(seconds * 60.0):
			if done.is_valid() and done.call():
				break
			g.world._loaded(g.world._loading)
			if not h.paused():
				g.controls.throttle = throttle
				g.controls.steer = steer
				g.step(1.0 / 60.0)
			h.tick(1.0 / 60.0)
			tidy.look(1.0 / 60.0, part)
		g.controls.clear()
	var flies := func() -> bool: return g.ship.phase == Ship.Phase.FLY
	var down := func() -> bool: return g.ship.phase == Ship.Phase.LANDED
	await _settle(g, h)
	play.call("standing there", 1.0)
	g.board()
	play.call("climbing in", 0.1)
	check(g.hero.visible and g.hero.there < 0.8 and g.hero._mat.shader == g.hero._grains, "whoever goes aboard is not gone from one picture to the next (%.2f)" % g.hero.there)
	play.call("climbing in", 2.9)
	check(not g.hero.visible, "but then is on board")
	g.land_or_launch()
	play.call("taking off", 15.0, flies)
	play.call("flying", 2.0)
	g.land_or_launch()
	play.call("coming down", 1.2)
	check(h.marks._spots.is_empty() and h.touch.pad("land").text == "Stop" and not h.touch.pad("land").hot, "on the way down the picture is free of marks, and there is a button to stop, which is not orange")
	g.land_or_launch()
	play.call("going up again", 2.0)
	check(h.marks._spots.any(func(s: MarkerLayer.Spot) -> bool: return s.mark.kind == "body") or h.marks.has_compass(), "in the air the way is marked again")
	g.controls.throttle = 1.0
	g.controls.steer = Vector2(0.0, 0.5)
	play.call("speeding up", 2.0)
	g.drive()
	play.call("the drive begins", 5.0)
	g.drive()
	play.call("stopping on the way", 2.0)
	g.drive()
	play.call("the drive", 150.0, flies)
	play.call("being there", 2.0)
	g.land_or_launch()
	play.call("landing", 60.0, down)
	play.call("being down", 3.0)
	g.leave_ship()
	play.call("climbing out", 5.0)
	check(g.hero.visible and g.hero.there == 1.0 and g.hero._mat.shader == g.hero._whole, "outside the astronaut is all there, painted without a hole")
	g.controls.steer = Vector2(0.0, 1.0)
	play.call("walking away", 8.0)
	check(g.on_foot and g.world.ref.id == "moon" and down.call(), "from Earth to the Moon and out of the ship")
	check(tidy.sets == ["foot", "parked", "air", "auto", "air", "drive", "air", "drive", "air", "auto", "parked", "foot"], "takeoff keeps the in-flight controls, then each later phase has its own set (%s)" % [tidy.sets])
	check(tidy.said == ["low", "down", "low", "drive", "high", "drive", "low", "down", "lungs"], "and all kinds of numbers (%s)" % [tidy.said])
	# what the radio says waits while a menu is open, and what it says next does not cut it short
	g.said.emit("c", "A message of a good length, so that nobody has read it to the end after a second.")
	play.call("a message", 1.2)
	h.open("map")
	play.call("the menu", 12.0)
	h.close()
	play.call("the menu is closed", 1.0)
	check(h._comms.visible and h._line.text.begins_with("A message") and h._comms.modulate.a > 0.9, "the message has waited for the menu to be closed")
	g.said.emit("h", "The next one.")
	play.call("another message", 1.0)
	check(h._line.text == "The next one." and h._comms.modulate.a > 0.9, "the next one comes after it")
	check(tidy.faults.is_empty(), "all changes softly, and nothing lies on anything else (%d faults) %s" % [tidy.faults.size(), tidy.faults.slice(0, 8)])
	# all that can be up at the same time on foot and in the air
	var up := {"foot": ["jump", "use", "scan", "call", "go", "shop"], "air": ["boost", "scan", "land", "drive", "shop"], "parked": ["land", "go", "shop"], "auto": ["land", "shop"], "drive": ["drive", "shop"]}
	for set_: String in up:
		h.touch._set = set_
		h.touch._room = 1.0
		for p: TouchLayer.Pad in h.touch.pads.values():
			p.alpha = float(p.id in ["menu", "map"] or p.id in up[set_])
			if p.id in ["go", "drive", "shop"]:
				p.text = {"go": "Place shards", "drive": "Drive to Enceladus", "shop": "Open workshop"}[p.id]
				p.wide = Look.width(p.text, 19) + 76.0
		h.touch._layout()
		check(tidy.overlaps().is_empty(), "%s: there is room for all buttons at once %s" % [set_, tidy.overlaps()])
	h.queue_free()
	g.queue_free()
	await process_frame

func _look_round(g: Game, h: Hud, where: String, calm: int) -> void:
	await _settle(g, h)
	var ahead := g.cam.aim
	var up := g.world.up_at(g.hero.position)
	var clash := 0
	var astray := 0
	var missing := 0
	var leaps := 0
	var was := {}
	for turn in 720:
		g.cam.aim = ahead.rotated(up, TAU * turn / 720.0)
		g.cam.snap()
		g.cam.update(0.0, Vector2.ZERO)
		h.marks._t = 0.0
		h.marks.tick(0.0)
		var all := h.marks._spots
		var now := {}
		for i in all.size():
			var s := all[i]
			var x := g.cam.to_local(s.mark.pos).normalized().x
			astray += int(s.off and absf(x) > 0.05 and s.d.x * x <= 0.0)
			now[s.mark.key] = s.p
			for k in i:
				if (s.off or all[k].off) and minf(s.a, all[k].a) > 0.5:
					for a in _words(h, s):
						for b in _words(h, all[k]):
							if a.intersects(b):
								clash += 1
		missing += int(not now.has("goal"))
		for id: String in now:
			if was.has(id) and now[id].distance_to(was[id]) > 60.0:
				leaps += 1
		was = now
	check(clash == 0, "%s: marks at the edge do not cover each other (%d overlaps in one turn)" % [where, clash])
	check(astray == 0, "%s: they point the right way (%d of 720 do not)" % [where, astray])
	check(missing == 0, "%s: the goal is always marked (%d of 720 without)" % [where, missing])
	check(leaps <= calm, "%s: they do not hop to and fro (%d leaps in one turn)" % [where, leaps])

## The room icon and words of a mark take.
func _words(h: Hud, s: MarkerLayer.Spot) -> Array[Rect2]:
	if s.off and h.marks._named(s.mark):
		var half := h.marks._pill_half(s.mark)
		return [Rect2(s.p - half, half * 2.0)]
	var out: Array[Rect2] = [Rect2(s.p - Vector2(14, 14), Vector2(28, 28))]
	var over := s.off and s.p.y > h.marks.size.y * 0.6
	var said: Array = {"goal": [9.0, 16, -21, 31], "ring": [9.0, 16, -21, 31], "ship": [40.0, 14, -21, 32], "node": [0.0, 15, -24, 34]}.get(s.mark.kind, [])
	if said and s.mark.dist > said[0]:
		var w := Look.width(Db.distance_text(s.mark.dist), said[1], "num_s")
		out.append(Rect2(s.p.x - w * 0.5, s.p.y + (said[2] if over else said[3]) - said[1] * 0.75, w, said[1] * 0.75))
	return out

func _settle(g: Game, h: Hud) -> void:
	for i in 24:
		h.refresh_layout()
		if not h.paused():
			g.step(1.0 / 30.0)
		h.tick(1.0 / 30.0)
		if i % 4 == 0:
			await process_frame

func _inspect(h: Node, view: Vector2, where: String) -> void:
	var small := ""
	var outside := ""
	for b: BaseButton in h.find_children("*", "BaseButton", true, false):
		if not b.is_visible_in_tree() or b.get_global_rect().size.x < 1.0 or b.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			continue
		var r := b.get_global_rect()
		var scrolls := false
		var n: Node = b.get_parent()
		while n:
			scrolls = scrolls or n is ScrollContainer
			n = n.get_parent()
		if minf(r.size.x, r.size.y) < 43.5:
			small += " %s %s" % [b.name, r.size]
		if not scrolls and not Rect2(Vector2.ZERO, view).grow(1.0).encloses(r):
			outside += " %s %s" % [b.name, r]
	check(small == "", "%s: every button is thumb sized:%s" % [where, small])
	check(outside == "", "%s: every button is on the screen:%s" % [where, outside])
	var cut := ""
	for l: Label in h.find_children("*", "Label", true, false):
		if not l.is_visible_in_tree() or l.text == "" or l.modulate.a < 0.02:
			continue
		if l.autowrap_mode == TextServer.AUTOWRAP_OFF:
			var need := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
			if l.clip_text and need > l.size.x + 1.0:
				cut += " '%s'" % l.text
		elif l.get_line_count() > l.get_visible_line_count() and l.visible_characters < 0 and l.visible_ratio >= 1.0:
			cut += " '%s'" % l.text.left(30)
	check(cut == "", "%s: no text is cut off:%s" % [where, cut])

# ---------------------------------------------------------------- the end

## See Warmup.quit() and tests/leave.gd.
func test_leave() -> void:
	var until := Time.get_ticks_msec() + 60000
	for i in _others.size():
		var when: String = ["at the title", "while the game is loading"][i]
		while OS.is_process_running(_others[i]) and Time.get_ticks_msec() < until:
			await create_timer(0.1).timeout
		if check(not OS.is_process_running(_others[i]), "whoever leaves %s is not kept waiting for ever, even if shaders are still being built" % when):
			check(OS.get_process_exit_code(_others[i]) == 0, "and the game comes to a proper end, code %d" % OS.get_process_exit_code(_others[i]))
		else:
			OS.kill(_others[i])

func test_weather() -> void:
	var g := Game.new()
	root.add_child(g)
	await process_frame
	g.new_game()
	var w := g.world
	var site := Db.site("mars")
	g._enter("mars", site.lon, site.lat)
	var eye := w.surface_point(Vector3.ZERO, 1.7)
	w.sol.set_local_time(w.ref, site.lon, -30.0)
	w.update_view(eye, 0.0)
	var f := w.front
	var quality := Quality.level
	Quality.level = "high"
	w.sol.advance(fposmod(-560.0 - f.distance, DustFront.SPACING) / DustFront.SPEED)
	w.update_view(eye, 0.0)
	g.drifting.tick(w, eye)
	var clear := w.sun_light.light_energy
	check(f.active and is_zero_approx(f.intensity) and f.report().begins_with("Dust front in"), "a front has a local forecast before it arrives")
	check(g.drifting.bank.visible and g.drifting.bank.position.distance_to(eye) > 500.0, "see the front approach from a distance")
	check(f.report(80.0).ends_with("upwind"), "in flight the forecast gives distance rather than a stationary timer")
	var center := w.surface_point(g.drifting.bank.position)
	check(absf(f.offset(w, center)) < 2.0, "the visible bank meets the ground on the forecast line")
	var saved := w.sol.time
	var ground := w.surface_point(eye)
	g.prints.add(w, ground, Vector3.FORWARD, 1.0)
	g.prints.erode(w, 1.0)
	check(g.prints._depth[0] == 1.0, "clear skies leave tracks alone")
	var behind := eye - f.wind * 960.0
	check(DustFront.density(f.offset(w, behind)) > 0.99, "a pilot can fly into the same front while the pad is clear")
	w.sol.advance(34.0)
	w.update_view(eye, 0.0)
	check(f.intensity > 0.75 and w.mist > 0.22 and w.dust > 0.7 and w.sun_light.light_energy < clear, "the front cuts sunlight and visibility together")
	var lee := w.surface_point(g.site.point("pad"), 1.7)
	w.update_view(lee, 0.0)
	check(f.shelter > 0.6 and f.intensity < 0.48 and f.report().begins_with("Sheltered"), "the Jezero pad sits in the lee of the crater wall")
	w.update_view(eye, 0.0)
	g.prints.add(w, w.surface_point(lee), Vector3.FORWARD, -1.0)
	g.prints.erode(w, 16.0)
	check(g.prints._depth[0] <= 0.01 and g.prints._depth[1] > 0.5, "wind fills exposed prints before sheltered ones")
	Quality.level = "low"
	g.drifting.tick(w, eye)
	check(not g.drifting.bank.visible and not g.drifting.wind.visible and f.intensity > 0.0, "low quality retains weather without extra geometry or particles")
	Quality.level = quality
	var before := f.distance
	var xf := w.rebase(eye + Vector3(1550, 0, 0))
	eye = xf * eye
	w.update_view(eye, 0.0)
	check(absf(f.distance - before) < 0.01, "rebasing keeps the same weather")
	w.sol.advance(saved - w.sol.time)
	w.update_view(eye, 0.0)
	check(absf(f.distance + 560.0) < 0.01, "restoring the solar clock restores the forecast")
	w.update_view(w.surface_point(eye, 2800.0), 0.0)
	check(not f.active and f.report() == "" and w.gust == 0.0, "the storm stays below the ship")
	var moon := Db.site("moon")
	g._enter("moon", moon.lon, moon.lat)
	w.update_view(Vector3.ZERO, 0.0)
	check(not f.active and w.mist == 0.0 and w.dust == 0.0 and g.prints._at.is_empty(), "no storm or tracks follow the ship to the Moon")
	g.queue_free()
	await process_frame
