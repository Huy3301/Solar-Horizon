extends SceneTree
## The real game, left with the phone's Back key while threads are still busy with things like building shaders: as soon as
## its title is there, or, with "early", while it is still loading. The key is pressed twice, as people do. The game has to
## come to its end by itself. Started by run_tests.gd, group "leave".

var _main: Node
var _early := false
var _frames := 0

func _initialize() -> void:
	_early = "early" in OS.get_cmdline_user_args()
	GameState.use_folder("tests_leaving_early" if _early else "tests_leaving")
	_main = (load("res://src/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)

func _process(_dt: float) -> bool:
	if _early or _main.hud:
		_frames += 1
	if _frames == 3:
		for i in 60:
			WorkerThreadPool.add_task(OS.delay_msec.bind(50), false)
	if _frames in [3, 4]:
		root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	return false

func _finalize() -> void:
	GameState.leave_folder()
