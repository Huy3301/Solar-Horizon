extends SceneTree
## The real game, left with the phone's Back key as soon as its title is there, while threads are still busy with things
## like building shaders. It has to come to its end by itself. Started by run_tests.gd, group "leave".

var _main: Node
var _frames := 0

func _initialize() -> void:
	GameState.use_folder("tests_leaving")
	_main = (load("res://src/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)

func _process(_dt: float) -> bool:
	if _main.hud and _main.is_processing():
		_frames += 1
		if _frames == 3:
			for i in 60:
				WorkerThreadPool.add_task(OS.delay_msec.bind(50), false)
			root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	return false

func _finalize() -> void:
	GameState.leave_folder()
