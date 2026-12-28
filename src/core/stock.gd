class_name Stock
extends Node
## Reads what will be wanted later while the title is showing, and keeps it: sounds, icons, models, stones and plants.
## Reading a file in the middle of play costs a phone a frame or more. What the ground of a world is painted with is far
## too much to keep for all of them: that comes with its heights, see World.paints().

const FOLDERS := ["assets/audio", "assets/ui/icons", "assets/ui/fonts", "assets/models", "assets/scatter", "assets/fx", "assets/noise"]

static var kept: Array = []

var _reader: Thread                    # one of its own, see World._load_async()
var _enough := false                   # the player leaves before all of it is there

static func wanted() -> PackedStringArray:
	var out := PackedStringArray()
	for d: String in FOLDERS:
		for f in ResourceLoader.list_directory("res://" + d):
			if f.get_extension() in ["ogg", "svg", "ttf", "glb", "png"]:
				out.append("res://%s/%s" % [d, f])
	for id: String in Db.table("bodies"):
		var p := "res://assets/planets/%s/albedo_lo.jpg" % id
		if ResourceLoader.exists(p):
			out.append(p)
	return out

func _ready() -> void:
	name = "Stock"
	var todo := wanted()
	_reader = Thread.new()
	_reader.start(func() -> Array:
		var got := []
		for p in todo:
			if not _enough:
				got.append(load(p))
		return got, Thread.PRIORITY_LOW)

func _process(_dt: float) -> void:
	if not _reader.is_alive():
		kept = _reader.wait_to_finish()
		_reader = null
		queue_free()

func _exit_tree() -> void:
	_enough = true
	if _reader:
		_reader.wait_to_finish()
