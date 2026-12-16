extends SceneTree
## A clumsy manager: plays whole seasons through the app, pressing random buttons and
## changing random pickers on every screen along the way, to find crashes the tidy tests miss.
##
## Run: godot --headless --path . --script res://tests/soak.gd -- [seed]

const SEASONS := 3
const PRESSES := 5
## Buttons that leave the app or open folders.
const AVOID := ["Menu", "Note (F8)", "Help", "Options", "Open Folder", "Quit"]
const AVOID_START := "Take over"  # reloads the scene, which needs the real app

var _app: Node
var _rng := RandomNumberGenerator.new()
var _frames := 0
var _steps := 0
var _pressed := {}
var _started := false


func _initialize() -> void:
	Season.custom_database = false
	GameLog.dir = "user://soak_logs"
	Settings.path = "user://soak_settings.cfg"
	Settings.reload()
	var args := OS.get_cmdline_user_args()
	_rng.seed = int(args[0]) if not args.is_empty() else 1
	Season.save_path = "user://soak_%d.json" % _rng.seed
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Season.save_path))
	_app = load("res://scenes/app.tscn").instantiate()
	root.add_child(_app)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	var s: Season = _app.season
	if s.year >= Season.FIRST_YEAR + SEASONS or _steps > 900:
		print("SOAK DONE: %d steps, reached %s at %s, %d kinds of button pressed, squad %d, balance %s" % [_steps, s.date_text(),
			s.club.name, _pressed.size(), s.club.squad.size(), Transfers.money(s.balance[s.club])])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Season.save_path))
		return true
	_steps += 1
	if _app._screens.has("match") and _app._screens["match"].engine and not _app._screens["match"].engine.finished:
		var m: Node = _app._screens["match"]
		for t in m.engine.teams:
			for p in t.players:
				if not m.engine.states.has(p):
					print("step %d %s phase '%s': %s is new at %s; engine fixture %s, in progress %s" % [_steps, s.date_text(), s.phase, p.name, t.name, m.fixture.get("id", "friendly"), m.in_progress()])
	for id in _app.NAV:
		if _rng.randf() < 0.25 and not _app.match_in_progress():
			_app.show_screen(id.id)
			_fiddle()
	if s.phase == "jobs":
		s.take_job(s.jobs[0])
		_app.club = s.club  # the real app reloads its scene here
		_app.show_screen("auction")
	elif s.phase == "auction":
		_app.show_screen("auction")
		_fiddle()
		_app._screens["auction"].on_continue()
		if s.phase == "auction" and s.auction.stage == "live" and _rng.randf() < 0.1:
			_app._screens["auction"]._sim_rest()
	elif s.user_match_pending():
		_app.show_screen("tactics")
		_fiddle()
		_app.show_screen("match")
		_play_match()
		_app._on_continue()
	else:
		_app.advance()
	return false


func _play_match() -> void:
	var m: Node = _app._screens["match"]
	var guard := 0
	while not m.engine.finished and guard < 200:
		guard += 1
		_fiddle()
		if not m.engine.pending_review.is_empty():
			m._resolve_review(_rng.randf() < 0.5)
		m._play(["ball", "over", "end"][_rng.randi_range(0, 2)])
	assert(m.engine.finished, "match finishes")


## Presses a few random things on the current screen.
func _fiddle() -> void:
	for i in PRESSES:
		var screen: Control = _app._current
		var things: Array = screen.find_children("*", "Button", true, false).filter(
			func(b): return b.is_visible_in_tree() and not b.disabled and not b.text in AVOID and not b.text.begins_with(AVOID_START))
		if things.is_empty():
			return
		var b: Button = things[_rng.randi_range(0, things.size() - 1)]
		if b is OptionButton:
			if b.item_count > 0:
				var pick := _rng.randi_range(0, b.item_count - 1)
				b.selected = pick
				b.item_selected.emit(pick)
		else:
			_pressed["%s: %s" % [screen.title(), b.text.left(12)]] = true
			b.pressed.emit()
		_check_field("%s: %s" % [screen.title(), b.text])


## Everyone on the field has to be known to the match in progress.
func _check_field(last: String) -> void:
	if not _app.match_in_progress():
		return
	var e: MatchEngine = _app._screens["match"].engine
	for t: CricketTeam in e.teams:
		for p in t.players:
			if not e.states.has(p):
				print("STRANGER on the field: %s for %s after pressing %s (fixture %s)" % [p.name, t.name, last, _app._screens["match"].fixture.get("id", "friendly")])
				quit(1)
				return
