extends SceneTree
## Saves a picture of every screen, mid-career, to look the layout over. Needs a display
## (not --headless). Pass the folder to save to after --.
##
## Run: godot --path . --resolution 1600x900 --script res://tests/screenshots.gd -- C:/shots

const SAVE := "user://shots_career.json"

var _app: Node
var _queue: Array = []
var _frames := 0
var _dir := ""


func _initialize() -> void:
	Season.custom_database = false
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			_dir = arg
	DirAccess.make_dir_recursive_absolute(_dir)
	Season.save_path = SAVE
	GameLog.dir = "user://shots_logs"
	Settings.path = "user://shots_settings.cfg"
	Settings.reload()
	for id in Guide.PAGES:
		Settings.mark_guide(id)
	Settings.store("volume", 0.0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	_app = load("res://scenes/app.tscn").instantiate()
	root.add_child(_app)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 3:
		_plan()
	if _frames < 10 or _frames % 6 != 0:
		return false
	if _queue.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
		return true
	var step: Array = _queue[0]
	if step.size() == 2:  # set up now, shoot once it has been laid out
		step[1].call()
		step.append(true)
		return false
	root.get_texture().get_image().save_png(_dir.path_join("%s.png" % step[0]))
	_queue.pop_front()
	return false


func _plan() -> void:
	var s: Season = _app.season
	_sim(s, 6)
	for id in ["home", "inbox", "squad", "tactics", "training", "staff", "fixtures", "competition", "scouting", "transfers", "finances"]:
		_queue.append([id, _app.show_screen.bind(id)])
	_queue.append(["transfers_target", func():
		_app._screens["transfers"]._target = s.teams[1].squad[0]
		_app.show_screen("transfers")])
	_queue.append(["records", func():
		_app._screens["competition"]._view = "Records"
		_app.show_screen("competition")])
	_queue.append(["guide", func():
		_app.show_screen("tactics")
		_app.open_guide()])
	_queue.append(["guide_closed", func(): _app._guide_dialog.hide()])
	_queue.append(["match_start", _app.show_screen.bind("match")])
	_queue.append(["match_mid", _play_overs.bind(8)])
	_queue.append(["match_break", _to_break])
	_queue.append(["match_chase", _play_overs.bind(6)])
	_queue.append(["match_report", _to_end])
	_queue.append(["auction_retention", func():
		while not s.is_over():
			_sim(s, 1)
		s.board.confidence = 100.0
		s.start_next_season()
		_app.show_screen("auction")])
	_queue.append(["auction_live", func(): _app._screens["auction"].on_continue()])
	_queue.append(["auction_done", func(): _app._screens["auction"]._sim_rest()])
	_queue.append(["career", _app.show_screen.bind("squad")])
	_queue.append(["menu", func():
		_app.hide()
		root.add_child(load("res://scenes/menu.tscn").instantiate())])
	_queue.append(["editor", func(): root.add_child(load("res://scenes/editor.tscn").instantiate())])


## Plays rounds without the screen, stopping on a match day with the club's match to play.
func _sim(s: Season, rounds: int) -> void:
	for i in rounds:
		if s.user_match_pending():
			s.play_ai(s.user_fixture_today())
		s.advance()


func _play_overs(n: int) -> void:
	var m: Node = _app._screens["match"]
	m._wagon_toggle.button_pressed = true
	for i in n:
		m._play("over")
		while not m.engine.pending_review.is_empty():
			m._resolve_review(false)


func _to_break() -> void:
	var m: Node = _app._screens["match"]
	while not m._break and not m.engine.finished:
		m._play("end")
		while not m.engine.pending_review.is_empty():
			m._resolve_review(false)


func _to_end() -> void:
	var m: Node = _app._screens["match"]
	while not m.engine.finished:
		m._play("end")
		while not m.engine.pending_review.is_empty():
			m._resolve_review(false)
