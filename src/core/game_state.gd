class_name GameState
extends RefCounted
## Everything worth keeping between sessions.

signal inventory_changed(id: String, delta: int)
signal upgraded(id: String, tier: int)
signal discovered(id: String)

const PATH := "user://save.json"
const VERSION := 1

var step := 0                          ## index into the story
var step_progress := 0.0
var items: Dictionary = {}             ## id -> count
var tiers: Dictionary = {}             ## upgrade -> tier index
var codex: Dictionary = {}             ## id -> true
var shards: Array = []                 ## body ids
var mined: Dictionary = {}             ## deposit key -> play time when emptied
var runs: Dictionary = {}              ## body -> best seconds
var accent := 0
var play_time := 0.0
var finished := false
var body := "earth"
var ship: Dictionary = {}              ## {bp: [3], axes: [9], landed}
var foot: Dictionary = {}              ## {bp: [3], yaw}
var on_foot := true
var spins: Dictionary = {}             ## body -> spin0, so the time of day survives
var sol_time := 0.0

func count(id: String) -> int:
	return int(items.get(id, 0))

func add(id: String, n: int) -> void:
	items[id] = maxi(count(id) + n, 0)
	inventory_changed.emit(id, n)

func tier(id: String) -> int:
	return int(tiers.get(id, 0))

func tier_data(id: String) -> Dictionary:
	return Db.upgrade(id)["tiers"][tier(id)]

func next_tier(id: String) -> Dictionary:
	var t: Array = Db.upgrade(id)["tiers"]
	return t[tier(id) + 1] if tier(id) + 1 < t.size() else {}

func can_afford(cost: Dictionary) -> bool:
	for k: String in cost:
		if count(k) < int(cost[k]):
			return false
	return true

func buy(id: String) -> bool:
	var n := next_tier(id)
	if n.is_empty() or not can_afford(n["cost"]):
		return false
	for k: String in n["cost"]:
		add(k, -int(n["cost"][k]))
	tiers[id] = tier(id) + 1
	upgraded.emit(id, tier(id))
	return true

func can_reach(body_id: String) -> bool:
	return tier("drive") >= Db.drive_tier(body_id)

func learn(id: String) -> bool:
	if codex.has(id) or Db.codex(id).is_empty():
		return false
	codex[id] = true
	discovered.emit(id)
	return true

static func exists() -> bool:
	return FileAccess.file_exists(PATH)

static func erase() -> void:
	if exists():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

func to_dict() -> Dictionary:
	return {"version": VERSION, "step": Db.steps()[step]["id"], "step_progress": step_progress, "items": items, "tiers": tiers,
		"codex": codex.keys(), "shards": shards, "mined": mined, "runs": runs, "accent": accent, "play_time": play_time,
		"finished": finished, "body": body, "ship": ship, "foot": foot, "on_foot": on_foot, "spins": spins, "sol_time": sol_time}

func from_dict(d: Dictionary) -> void:
	step = maxi(Db.step_index(str(d.get("step", ""))), 0)
	step_progress = float(d.get("step_progress", 0.0))
	items = d.get("items", {})
	tiers = d.get("tiers", {})
	codex = {}
	for k: String in d.get("codex", []):
		codex[k] = true
	shards = d.get("shards", [])
	mined = d.get("mined", {})
	runs = d.get("runs", {})
	accent = int(d.get("accent", 0))
	play_time = float(d.get("play_time", 0.0))
	finished = bool(d.get("finished", false))
	body = str(d.get("body", "earth"))
	ship = d.get("ship", {})
	foot = d.get("foot", {})
	on_foot = bool(d.get("on_foot", true))
	spins = d.get("spins", {})
	sol_time = float(d.get("sol_time", 0.0))

## Written to a side file first, so a crash or a flat battery cannot ruin the save.
func write() -> bool:
	var tmp := PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_dict()))
	f.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(PATH)) == OK

static func read() -> GameState:
	if not exists():
		return null
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if d is not Dictionary or not d.has("version"):
		return null
	var s := GameState.new()
	s.from_dict(d)
	return s
