class_name Gauge
## How well the game runs on this phone. Every frame somebody plays is counted, sorted by place and by what they did, since
## half a minute on one world is lost in the average of half an hour. The settings show the sum, and copy the whole table
## for whoever wants to report it. Nothing leaves the phone by itself.

const COLUMN := 0.5                    ## ms
const COLUMNS := 240                   ## the last one takes everything from 120 ms up
const SPACE := 60000.0                 ## m above the ground: from here on it is not that world any more that is drawn

class Part:
	var frames := 0
	var time := 0.0                    ## s
	var worst := 0.0                   ## ms
	var late := 0                      ## frames that took half as long again as they should have
	var scale := 0.0                   ## sum over the frames
	var least := 9.0
	var heat := 0.0                    ## the highest Android has foretold. At 1 a phone slows down hard
	var _column := PackedInt32Array()

	func _init() -> void:
		_column.resize(COLUMNS)

	func add(dt: float, goal: float, sharp: float, warm: float) -> void:
		frames += 1
		time += dt
		worst = maxf(worst, dt * 1000.0)
		late += int(dt > goal * 1.5)
		scale += sharp
		least = minf(least, sharp)
		heat = maxf(heat, warm)
		_column[clampi(int(dt * 1000.0 / COLUMN), 0, COLUMNS - 1)] += 1

	## This share of the frames was done within so many milliseconds.
	func within(share: float) -> float:
		var left := frames * share
		for i in COLUMNS - 1:
			left -= _column[i]
			if left <= 0.0:
				return minf((i + 1) * COLUMN, worst)
		return worst

	func row(what: String) -> String:
		return "| %s | %.1f | %.1f | %.1f | %.1f | %.0f | %.1f %% | %.0f–%.0f %% | %.2f |" % [what, time / 60.0, within(0.5), within(0.95), within(0.99),
			worst, 100.0 * late / frames, least * 100.0, scale / frames * 100.0, heat]

static var all := Part.new()
static var parts := {}                 ## "earth, on foot" -> Part
static var built := 0                  ## shaders the driver had to build in the middle of play, each of them a hitch
static var _seen := -1
static var _look := 0.0

static func reset() -> void:
	all = Part.new()
	parts = {}
	built = 0
	_seen = -1

static func place(g: Game) -> String:
	var id := g.world.ref.id if g.world.ref else ""
	if g.on_foot:
		return id + ", on foot"
	if g.ship.phase == Ship.Phase.DRIVE:
		return "travelling"
	if id == "" or g.ship.ground > SPACE:
		return "in space"
	return "%s, %s" % [id, {Ship.Phase.LANDED: "standing", Ship.Phase.TAKEOFF: "taking off", Ship.Phase.LANDING: "landing"}.get(g.ship.phase, "flying")]

## Every frame of play, with the real time it took.
static func tick(g: Game, dt: float) -> void:
	var p := place(g)
	if not parts.has(p):
		parts[p] = Part.new()
	for t: Part in [all, parts[p]]:
		t.add(dt, 1.0 / Settings.fps, Quality.scale, Quality.headroom)
	_look -= dt
	if _look <= 0.0:
		_look = 1.0
		var now := _shaders()
		built += now - _seen if _seen >= 0 else 0
		_seen = now

## Every frame of anything else. What gets built behind a menu disturbs nobody.
static func rest() -> void:
	_seen = -1
	_look = 0.0

static func _shaders() -> int:
	var n := 0
	for k: int in [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW]:
		n += RenderingServer.get_rendering_info(k)
	return n

static func in_short() -> String:
	if all.time < 1.0:
		return "Play for a while first"
	return "%.0f pictures a second at %.0f %% resolution" % [all.frames / all.time, all.scale / all.frames * 100.0]

static func report() -> String:
	var size := DisplayServer.window_get_size()
	var out := PackedStringArray([
		"Solar Horizon %s, %s%s, %d pictures a second wanted" % [ProjectSettings.get_setting("application/config/version", "?"), Quality.level, " (auto)" if Settings.quality == "auto" else "", Settings.fps],
		"%s, %s %s, %.1f GB, %s, Vulkan %s, %d × %d" % [OS.get_model_name(), OS.get_name(), OS.get_version(), int(OS.get_memory_info().get("physical", 0)) / 1073741824.0,
			RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version(), size.x, size.y],
		"%d shaders built in the middle of play%s" % [built, ", plain shadows" if Quality.plain_shadows else ""],
		"",
		"| where | min | half within ms | 95 % | 99 % | worst | late | resolution, least–mean | heat |",
		"|---|---|---|---|---|---|---|---|---|"])
	if all.frames > 0:
		out.append(all.row("everything"))
	var names := parts.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return parts[a].time > parts[b].time)
	for k: String in names:
		out.append(parts[k].row(k))
	return "\n".join(out)
