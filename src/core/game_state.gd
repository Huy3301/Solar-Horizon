class_name GameState
extends RefCounted
## Everything worth keeping between sessions.

signal inventory_changed(id: String, delta: int)
signal upgraded(id: String, tier: int)
signal discovered(id: String)

const VERSION := 1

static var folder := "user://"         ## tests and developer tools have their own, see use_folder()

var step := 0                          ## index into the story
var step_progress := 0.0
var items: Dictionary = {}             ## id -> count
var tiers: Dictionary = {}             ## upgrade -> tier index
var codex: Dictionary = {}             ## id -> true
var shards: Array = []                 ## body ids
var echoes: Array = []                 ## body ids of the waystones that have been read
var landed: Array = []                 ## body ids of the worlds the ship has stood on
var mined: Dictionary = {}             ## deposit key -> play time when emptied
var runs: Dictionary = {}              ## body -> best seconds
var meridian := Meridian.new()
var expedition := ""                  ## the expedition selected in the field log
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

## The codex is the single record of expedition progress, including in older saves.
func missing_signals(body_id: String) -> Array:
	var field: Dictionary = Db.site(body_id).get("expedition", {})
	var signals: Array = field.get("sites", [])
	return signals.filter(func(id: String) -> bool: return not codex.has(id))

func expeditions_done() -> int:
	return Db.expeditions().filter(func(id: String) -> bool: return missing_signals(id).is_empty()).size()

## Count local discoveries only. A mineral scanned elsewhere cannot finish a world.
func explored(body_id: String) -> int:
	var site := Db.site(body_id)
	if site.is_empty():
		return 0
	var goals := {body_id: true, site["codex"]: true}
	for p: Dictionary in site["props"]:
		if p.has("codex"):
			goals[p["codex"]] = true
	var total := goals.size()
	var done := 0
	for id: String in goals:
		done += int(codex.has(id))
	if site.has("run"):
		total += 1
		done += int(runs.has(body_id))
	if site.has("relay"):
		total += 1
		done += int(body_id in (echoes if site.has("echo") else shards))
	return roundi(100.0 * done / total)

static func path() -> String:
	return folder + "save.json"

## The save before that one.
static func last() -> String:
	return folder + "save_previous.json"

## Keeps a test away from the journey and the settings of whoever runs it, and from other tests running
## at the same time. Call it before anything is read.
static func use_folder(name: String) -> void:
	folder = "user://%s/" % name
	DirAccess.make_dir_recursive_absolute(folder)

## Throws such a folder away again.
static func leave_folder() -> void:
	if folder == "user://":
		return
	for f in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(folder + f))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))
	folder = "user://"

static func exists() -> bool:
	return FileAccess.file_exists(path()) or FileAccess.file_exists(last())

static func erase() -> void:
	for p: String in [path(), last()]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))

func to_dict() -> Dictionary:
	return {"version": VERSION, "step": Db.steps()[step]["id"], "step_progress": step_progress, "items": items, "tiers": tiers,
		"codex": codex.keys(), "shards": shards, "echoes": echoes, "landed": landed, "mined": mined, "runs": runs, "accent": accent, "expedition": expedition, "play_time": play_time,
		"meridian": meridian.record(), "finished": finished, "body": body, "ship": ship, "foot": foot, "on_foot": on_foot, "spins": spins, "sol_time": sol_time}

func from_dict(d: Dictionary) -> void:
	step = maxi(Db.step_index(str(d.get("step", ""))), 0)
	step_progress = float(d.get("step_progress", 0.0))
	items = d.get("items", {})
	tiers = d.get("tiers", {})
	codex = {}
	for k: String in d.get("codex", []):
		codex[k] = true
	shards = d.get("shards", [])
	echoes = d.get("echoes", [])
	landed = d.get("landed", [])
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
	meridian.restore(d.get("meridian"))
	var pin := str(d.get("expedition", ""))
	expedition = pin if not missing_signals(pin).is_empty() else ""
	sol_time = float(d.get("sol_time", 0.0))

## Written to a side file first, and the save before it is kept: neither a crash nor a flat battery
## in the middle of writing can cost the journey.
func write() -> bool:
	var tmp := path() + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_dict()))
	f.close()
	var good := ProjectSettings.globalize_path(path())
	if _parse(path()) != null:
		DirAccess.rename_absolute(good, ProjectSettings.globalize_path(last()))
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), good) == OK

static func read() -> GameState:
	for p: String in [path(), last()]:
		var d: Variant = _parse(p)
		if d != null:
			var s := GameState.new()
			s.from_dict(d)
			return s
	return null

## The save in a file, or null if there is none or it is damaged.
static func _parse(p: String) -> Variant:
	if not FileAccess.file_exists(p):
		return null
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(p)) != OK:
		return null
	return j.data if j.data is Dictionary and (j.data as Dictionary).has("version") else null
