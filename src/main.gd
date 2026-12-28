extends Node
## Start-up, title, play, pause, and the phone's own events.

var game: Game
var hud: Hud
var _cover: ColorRect
var _bar: ColorRect
var _boot := 0
const STEPS := 9.0
var _swap := ""
var _swap_t := 0.0
var _leaving := false

func _ready() -> void:
	Settings.load_all()
	get_tree().quit_on_go_back = false
	get_tree().auto_accept_quit = false
	_build_cover()
	if RenderingServer.get_rendering_device() == null and DisplayServer.get_name() != "headless":
		_no_vulkan()
		return
	Quality.begin()
	Quality.apply_view(get_viewport())

func _build_cover() -> void:
	var l := CanvasLayer.new()
	l.layer = 100
	add_child(l)
	_cover = ColorRect.new()
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.color = Color(0.008, 0.012, 0.024)
	l.add_child(_cover)
	var t := Look.label("SOLAR HORIZON", "medium", 34, Look.INK)
	t.add_theme_font_override("font", Look.spaced("medium", 12))
	t.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cover.add_child(t)
	_bar = ColorRect.new()
	_bar.color = Look.ORANGE
	_bar.set_anchors_preset(Control.PRESET_CENTER)
	_bar.position = Vector2(-130, 40)
	_bar.size = Vector2(0, 3)
	_cover.add_child(_bar)

## Without Vulkan Godot turns to OpenGL, and that cannot draw the ground of these worlds. Better to say so than to show a mess.
func _no_vulkan() -> void:
	set_process(false)
	_bar.visible = false
	var v := Look.column(26)
	v.theme = Look.theme()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_top = 230.0
	_cover.add_child(v)
	var t := Look.label("This phone has no Vulkan graphics driver, and the game cannot draw its worlds without one.\nA system update may bring it.", "text_m", 20, Look.DIM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var b := Look.button("CLOSE", "", true)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(get_tree().quit)
	v.add_child(b)

func _process(delta: float) -> void:
	if _boot < STEPS:
		_start_up()
		return
	var dt := minf(delta, 0.05)
	Quality.survive(delta)
	Quality.govern(get_viewport(), delta, game.world)
	hud.refresh_layout()
	Phone.claim_edges(game.playing and not hud.tablet.visible and not hud.title.visible)
	if _swap != "":
		_swapping(dt)
	if not hud.paused():
		hud.touch.feed(dt)
		game.step(dt)
	else:
		Sfx.ambience(game, dt)
	hud.tick(dt)
	if _cover.visible:
		_cover.modulate.a = move_toward(_cover.modulate.a, 0.0, dt * 1.3)
		_cover.visible = _cover.modulate.a > 0.0

## Spread over a few frames so the loading bar can move.
func _start_up() -> void:
	_boot += 1
	_bar.size.x = 260.0 * _boot / STEPS
	match _boot:
		2:
			var s := Sfx.new()
			add_child(s)
		3:
			game = Game.new()
			add_child(game)
		4:
			_to_title_scene()
		5:
			hud = Hud.new()
			hud.game = game
			add_child(hud)
			hud.title.chosen.connect(_on_chosen)
			hud.quit_to_title.connect(func() -> void: _begin_swap("title"))
			hud.show_title()
			game.scatter.fill_now(game.cam.position)
			Sfx.music("title")
			Warmup.start(game.world)
			add_child(Stock.new())

func _to_title_scene() -> void:
	game.new_game()
	game.menu_scene()

func _on_chosen(what: String) -> void:
	if what == "new":
		GameState.erase()
		hud.title.close()
		game.new_game()
		game.begin(false)
		return
	_begin_swap("continue")

## Everything that needs a different place happens behind black.
func _begin_swap(what: String) -> void:
	if _swap != "":
		return
	_swap = what
	_swap_t = 0.45
	hud.fade(1.0, 0.4, Color.BLACK)

func _swapping(dt: float) -> void:
	_swap_t -= dt
	if _swap_t > 0.0:
		return
	var what := _swap
	_swap = ""
	match what:
		"continue":
			hud.title.visible = false
			var s := GameState.read()
			if s:
				game.load_game(s)
				game.begin(true)
			else:
				game.new_game()
				game.begin(false)
			game.cam.switch(game.cam.mode, 0.0)
			game.cut()
			game.scatter.fill_now(game.player_position())
		"title":
			hud.tablet.visible = false
			Sfx.quiet(false)
			_to_title_scene()
			hud.show_title()
			Sfx.music("title")
	hud.fade(0.0, 0.8, Color.BLACK)

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if _leaving:
				return                                   # it is on its way
			elif not is_processing():                    # see _no_vulkan()
				get_tree().quit()
			elif hud == null or not hud.back():
				_leave()
		NOTIFICATION_WM_CLOSE_REQUEST:
			_leave()
		NOTIFICATION_APPLICATION_PAUSED:
			if game and game.playing:
				game.save_now()
				hud.open("menu")                         # a call, another app: the game waits until its player is back
			Quality.survived()
			AudioServer.set_bus_mute(0, true)
		NOTIFICATION_APPLICATION_RESUMED:
			AudioServer.set_bus_mute(0, false)
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			if hud and OS.has_feature("mobile"):
				hud.touch.release_all()

func _leave() -> void:
	if _leaving:
		return
	_leaving = true
	if game and game.playing:
		game.save_now()                                  # a window can be closed in the middle of a flight
	Quality.survived()
	set_process(false)
	Sfx.stop()
	_bar.visible = false
	_cover.modulate.a = 1.0
	_cover.visible = true
	for i in 2:
		await get_tree().process_frame
	Warmup.quit(get_tree())

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_ESCAPE and hud and (hud.tablet.visible or hud.title.visible):
		hud.back()
