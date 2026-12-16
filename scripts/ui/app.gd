extends Control
## The game shell, laid out like FM24: a club-coloured top bar with the screen title and the
## Continue button, a navigation sidebar on the left, and the active screen in the middle.
##
## Screens are Controls that may implement title(), subtitle(), continue_label(),
## on_continue() and on_shown() (called every time the screen is opened).
##
## Continue works like FM's: on a day the club plays it goes to Tactics to pick the XI, then
## (as "Start Match") to Match Day; otherwise it plays the day's other fixtures and moves the
## calendar to the next match day. After the club's match, "Done" moves the calendar on and
## goes back to Home. Between seasons it goes to the Auction until that's over.
##
## Command-line extras (after `--`): --squad, --tactics, --training, --fixtures, --competition or --match
## opens that screen; --demo opens Match Day and auto-plays quickly; --save=<path> uses
## another career file (e.g. user://test.json) instead of user://career.json.

const NAV := [
	{"id": "home", "label": "Home", "script": "res://scripts/ui/home_screen.gd"},
	{"id": "inbox", "label": "Inbox", "script": "res://scripts/ui/inbox_screen.gd"},
	{"id": "squad", "label": "Squad", "script": "res://scripts/ui/squad_screen.gd"},
	{"id": "tactics", "label": "Tactics", "script": "res://scripts/ui/tactics_screen.gd"},
	{"id": "training", "label": "Training", "script": "res://scripts/ui/training_screen.gd"},
	{"id": "match", "label": "Match Day", "script": "res://scripts/ui/match_screen.gd"},
	{"id": "fixtures", "label": "Fixtures", "script": "res://scripts/ui/fixtures_screen.gd"},
	{"id": "competition", "label": "Competition", "script": "res://scripts/ui/competition_screen.gd"},
	{"id": "staff", "label": "Staff", "script": "res://scripts/ui/staff_screen.gd"},
	{"id": "scouting", "label": "Scouting", "script": "res://scripts/ui/scouting_screen.gd"},
	{"id": "transfers", "label": "Transfers", "script": "res://scripts/ui/transfers_screen.gd"},
	{"id": "auction", "label": "Auction", "script": "res://scripts/ui/auction_screen.gd"},
	{"id": "finances", "label": "Finances", "script": "res://scripts/ui/finances_screen.gd"},
]

var season: Season
var teams: Array = []
var club: CricketTeam

var _screens := {}
var _current: Control
var _nav_buttons := {}
var _title: Label
var _subtitle: Label
var _date: Label
var _continue: Button
var _content: MarginContainer
var _help: Button
var _guide_dialog: AcceptDialog
var _guide_text: Label
var _options: AcceptDialog
var _leave_dialog: ConfirmationDialog
var _leaving := false
var _note_dialog: ConfirmationDialog
var _note_text: TextEdit


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--save="):
			Season.save_path = arg.trim_prefix("--save=")
	season = Season.load_or_new()
	teams = season.teams
	club = season.club
	if not "--no-log" in OS.get_cmdline_user_args():
		GameLog.start({"save": Season.save_path, "club": club.name, "year": season.year, "date": season.date_text(),
			"args": Array(OS.get_cmdline_user_args())})
	theme = UIKit.make_theme(club.colour)
	_build()
	_build_note_dialog()
	_build_guide_dialog()
	_build_options()
	add_child(Sound.new())
	var start := "home"
	var args := OS.get_cmdline_user_args()
	for id in ["squad", "tactics", "training", "fixtures", "competition", "match", "transfers", "finances"]:
		if "--" + id in args:
			start = id
	if "--demo" in args:
		start = "match"
	show_screen(start)


func show_screen(id: String) -> void:
	if id == "match" and season.phase != "":  # squads aren't settled yet
		id = "auction" if season.phase == "auction" else "home"
	elif id == "transfers" and match_in_progress():  # nor can they change during a match
		id = "match"
	if not _screens.has(id):
		var entry: Dictionary = NAV.filter(func(n): return n.id == id)[0]
		var screen: Control = load(entry.script).new()
		screen.set("app", self)
		screen.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_screens[id] = screen
		_content.add_child(screen)
	for key in _screens:
		_screens[key].visible = key == id
	_current = _screens[id]
	_nav_buttons[id].button_pressed = true
	if _current.has_method("on_shown"):
		_current.call("on_shown")
	refresh_header()
	Sound.crowd(id == "match")
	_help.disabled = not Guide.has_page(id)
	if _guides_on() and Guide.has_page(id) and not Settings.guide_seen(id):
		open_guide()
	GameLog.event("screen", {"screen": id, "date": season.date_text()})


func refresh_header() -> void:
	if _current == null:
		return
	_title.text = _current.call("title") if _current.has_method("title") else ""
	_subtitle.text = _current.call("subtitle") if _current.has_method("subtitle") else ""
	_date.text = season.date_text()
	var busy := match_in_progress()
	_nav_buttons["transfers"].disabled = busy
	_nav_buttons["transfers"].tooltip_text = "Not while a match is being played" if busy else ""
	_nav_buttons["match"].disabled = season.phase != ""
	_nav_buttons["match"].tooltip_text = "After the auction" if season.phase != "" else ""
	_continue.text = _current.call("continue_label") if _current.has_method("continue_label") else default_continue_label()


func default_continue_label() -> String:
	if season.phase == "auction":
		return "Auction"
	if season.phase == "jobs":
		return "Find a Job"
	if season.user_match_pending():
		return "Start Match" if _on_tactics() else "Match Day"
	return "Next Season" if season.is_over() else "Continue"


func _on_continue() -> void:
	if _current and _current.has_method("on_continue"):
		_current.call("on_continue")
	else:
		advance()


## Moves the game on: to Match Day if the club plays today, otherwise to the next day with
## fixtures (playing everyone else's matches on the way), or into the next season once the
## final has been played.
func advance() -> void:
	if season.phase != "":
		show_screen("auction" if season.phase == "auction" else "home")
		return
	if season.user_match_pending():
		show_screen("match" if _on_tactics() else "tactics")
		return
	if season.is_over():
		season.start_next_season()
		GameLog.event("new_season", {"year": season.year, "club": club.name})
		show_screen("auction" if season.phase == "auction" else "home")
		return
	var from := season.date_text()
	season.advance()
	GameLog.event("advance", {"from": from, "to": season.date_text(), "position": season.position(club)})
	show_screen("tactics" if season.user_match_pending() else "home")


## After the club's match has been played and reviewed: on to the next match day, then Home.
func finish_match_day() -> void:
	if not season.is_over():
		var from := season.date_text()
		season.advance()
		GameLog.event("advance", {"from": from, "to": season.date_text(), "position": season.position(club)})
	show_screen("home")


## True while the club's match on Match Day has started and isn't finished.
func match_in_progress() -> bool:
	return _screens.has("match") and _screens["match"].in_progress()


func _on_tactics() -> bool:
	return _current != null and _current == _screens.get("tactics")


## Moves to a new club after being sacked; the whole game takes on its colours.
func take_job(t: CricketTeam) -> void:
	season.take_job(t)
	get_tree().reload_current_scene()


## Back to the start screen. The career saves itself after every match and every Continue; a
## match in progress starts again, so this asks first.
func to_menu() -> void:
	if match_in_progress() and not _leaving:
		_leaving = true
		_leave_dialog.popup_centered()
		return
	season.save()
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UIKit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	root.add_child(_build_top_bar())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	root.add_child(body)
	body.add_child(_build_sidebar())

	_content = MarginContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		_content.add_theme_constant_override("margin_" + side, 14)
	body.add_child(_content)


func _build_top_bar() -> Control:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UIKit.flat(club.colour.darkened(0.45), 0, 16, 10))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	bar.add_child(h)

	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(46, 46)
	var badge_style := UIKit.flat(club.colour, 23, 0, 0)
	badge_style.border_color = Color.WHITE
	badge_style.set_border_width_all(2)
	badge.add_theme_stylebox_override("panel", badge_style)
	var badge_text := UIKit.label(club.short_name, 13, Color.WHITE)
	badge_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(badge_text)
	h.add_child(badge)

	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = UIKit.label("", 22, Color.WHITE)
	_subtitle = UIKit.label("", 13, Color(1, 1, 1, 0.65))
	titles.add_child(_title)
	titles.add_child(_subtitle)
	h.add_child(titles)

	_date = UIKit.label("", 14, Color(1, 1, 1, 0.8))
	_date.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_date)

	_continue = Button.new()
	_continue.theme_type_variation = "AccentButton"
	_continue.custom_minimum_size = Vector2(170, 0)
	_continue.add_theme_stylebox_override("normal", _continue_style(club.colour.lightened(0.1)))
	_continue.add_theme_stylebox_override("hover", _continue_style(club.colour.lightened(0.25)))
	_continue.pressed.connect(_on_continue)
	_help = _bar_button("Help", "What this screen is for", open_guide)
	h.add_child(_help)
	h.add_child(_bar_button("Menu", "Save and go to the start screen", to_menu))
	h.add_child(_bar_button("Options", "Sound and guides", func(): _options.popup_centered()))
	var note := Button.new()
	note.text = "Note (F8)"
	note.tooltip_text = "Write a play-test note into the session log"
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	note.pressed.connect(open_note)
	h.add_child(note)
	h.add_child(_continue)
	return bar


func _bar_button(text: String, tip: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(action)
	return b


## Guides pop up by themselves in normal play, not in tests, demos or screenshots.
func _guides_on() -> bool:
	return DisplayServer.get_name() != "headless" and not "--demo" in OS.get_cmdline_user_args() and not "--no-guides" in OS.get_cmdline_user_args()


func _build_guide_dialog() -> void:
	_guide_dialog = AcceptDialog.new()
	_guide_dialog.ok_button_text = "Got it"
	_guide_dialog.min_size = Vector2i(560, 200)
	_guide_text = UIKit.wrapped("", 15, UIKit.TEXT)
	_guide_text.custom_minimum_size.x = 520
	_guide_dialog.add_child(_guide_text)
	add_child(_guide_dialog)


## The current screen's guide (Guide.PAGES).
func open_guide() -> void:
	var id: String = _screens.find_key(_current)
	if not Guide.has_page(id):
		return
	_guide_dialog.title = Guide.PAGES[id][0]
	_guide_text.text = Guide.text(id)
	_guide_dialog.reset_size()
	_guide_dialog.popup_centered()
	Settings.mark_guide(id)


func _build_options() -> void:
	_options = AcceptDialog.new()
	_options.title = "Options"
	_options.ok_button_text = "Close"
	_options.min_size = Vector2i(420, 160)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	var row := HBoxContainer.new()
	row.add_child(UIKit.label("Sound", 14))
	var slider := HSlider.new()
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = Settings.fetch("volume", 0.6)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(_set_volume)
	row.add_child(slider)
	v.add_child(row)
	v.add_child(_bar_button("Show every guide again", "Each screen will explain itself the next time you open it", Settings.reset_guides))
	_options.add_child(v)
	add_child(_options)
	_leave_dialog = ConfirmationDialog.new()
	_leave_dialog.title = "Leave the match?"
	_leave_dialog.dialog_text = "This match isn't finished. It will start again from the toss next time."
	_leave_dialog.ok_button_text = "Leave"
	_leave_dialog.confirmed.connect(to_menu)
	_leave_dialog.canceled.connect(func(): _leaving = false)
	add_child(_leave_dialog)


func _set_volume(v: float) -> void:
	Settings.store("volume", v)
	Sound.set_volume(v)
	Sound.play("hit")


## Play-test notes: F8 (or the top-bar button) opens a box; the note goes into the session log
## with where you were (screen, date, match score) so it can be matched up later.
func _build_note_dialog() -> void:
	_note_dialog = ConfirmationDialog.new()
	_note_dialog.title = "Play-test note"
	_note_dialog.ok_button_text = "Save Note"
	_note_dialog.min_size = Vector2i(520, 260)
	var v := VBoxContainer.new()
	v.add_child(UIKit.label("What happened, or what felt off? Saved to the session log with the current game state.", 13, UIKit.TEXT_DIM))
	_note_text = TextEdit.new()
	_note_text.custom_minimum_size = Vector2(480, 150)
	_note_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(_note_text)
	_note_dialog.add_child(v)
	_note_dialog.confirmed.connect(_save_note)
	add_child(_note_dialog)


func open_note() -> void:
	_note_text.text = ""
	_note_dialog.popup_centered()
	_note_text.grab_focus()


func _save_note() -> void:
	var text := _note_text.text.strip_edges()
	if text == "":
		return
	var context := {"text": text, "screen": _title.text, "subtitle": _subtitle.text, "date": season.date_text(),
		"year": season.year, "position": season.position(club)}
	if _current and _current.has_method("log_context"):
		context.merge(_current.call("log_context"))
	GameLog.event("note", context)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8:
		open_note()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		if GameLog.is_running() and season:
			GameLog.stop({"date": season.date_text(), "year": season.year, "position": season.position(club)})


func _continue_style(colour: Color) -> StyleBoxFlat:
	var s := UIKit.flat(colour, 3, 22, 10)
	s.border_color = Color(1, 1, 1, 0.35)
	s.set_border_width_all(1)
	return s


func _build_sidebar() -> Control:
	var side := PanelContainer.new()
	side.custom_minimum_size.x = 210
	side.add_theme_stylebox_override("panel", UIKit.flat(UIKit.SIDEBAR, 0, 0, 12))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	side.add_child(v)

	var club_name := UIKit.label(club.name.to_upper(), 12, UIKit.TEXT_DIM)
	club_name.custom_minimum_size.y = 34
	club_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(club_name)

	var group := ButtonGroup.new()
	for entry in NAV:
		var b := Button.new()
		b.text = entry.label
		b.theme_type_variation = "NavButton"
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		b.button_group = group
		b.add_theme_font_size_override("font_size", 15)
		if entry.has("script"):
			b.pressed.connect(show_screen.bind(entry.id))
		else:
			b.disabled = true
			b.tooltip_text = "Coming soon"
		_nav_buttons[entry.id] = b
		v.add_child(b)
	return side
