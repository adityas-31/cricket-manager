extends Control
## The start screen: pick up a saved career, or begin one with any club, with the database's
## players or the same ones under made-up names (the version to share with other people).
##
## Careers live in user://careers/ (and user://career.json, where the first one was kept).
## Launching with any of the app's own options (--save=, --demo, --match...) skips this.

const FOLDER := "user://careers"
const FIRST := "user://career.json"
const APP := "res://scenes/app.tscn"
const SKIP := ["--demo", "--home", "--squad", "--tactics", "--training", "--fixtures", "--competition", "--match", "--transfers", "--finances"]

var _list: VBoxContainer
var _club: OptionButton
var _about: Label
var _made_up: CheckBox
var _clubs: Array = []
var _deleting := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--save=") or arg in SKIP:
			get_tree().change_scene_to_file.call_deferred(APP)
			return
	_clubs = CricketTeam.load_all(Season.teams_path())
	theme = UIKit.make_theme(Color("#1d5fb4"))
	_build()
	_fill_careers()


## Every saved career, most recently played first: {path, club, colour, year, date, played}.
static func careers() -> Array:
	var paths := []
	if FileAccess.file_exists(FIRST):
		paths.append(FIRST)
	if DirAccess.dir_exists_absolute(FOLDER):
		for f in DirAccess.get_files_at(FOLDER):
			if f.ends_with(".json"):
				paths.append(FOLDER.path_join(f))
	var out := []
	for path in paths:
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(data) != TYPE_DICTIONARY or int(data.get("version", 0)) != Season.SAVE_VERSION:
			continue
		var t: Dictionary = data.teams[int(data.club)]
		out.append({"path": path, "club": str(t.name), "colour": Color(str(t.colour)), "year": int(data.year),
			"day": int(data.day), "seasons": data.history.size(), "played": FileAccess.get_modified_time(path)})
	out.sort_custom(func(a, b): return a.played > b.played)
	return out


func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UIKit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 980
	v.add_theme_constant_override("separation", 18)
	centre.add_child(v)
	v.add_child(UIKit.label("CRICKET MANAGER", 40, Color.WHITE))
	v.add_child(UIKit.label("Run a T20 franchise: the auction, the dressing room and every ball.", 16, UIKit.TEXT_DIM))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	v.add_child(h)

	var saved := UIKit.card("Your Careers")
	saved.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(saved)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 380
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIKit.content(saved).add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)

	var fresh := UIKit.card("New Career")
	fresh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(fresh)
	var body := UIKit.content(fresh)
	body.add_child(UIKit.label("CLUB", 11, UIKit.TEXT_DIM))
	_club = OptionButton.new()
	for t: CricketTeam in _clubs:
		_club.add_item(t.name)
	_club.item_selected.connect(func(_i): _describe())
	body.add_child(_club)
	_about = UIKit.wrapped("", 14, UIKit.TEXT)
	body.add_child(_about)
	_made_up = CheckBox.new()
	_made_up.text = "Made-up player names"
	body.add_child(_made_up)
	body.add_child(UIKit.wrapped("The same players and ratings under invented names. Use this if you're sharing or streaming the game.", 12))
	var start := Button.new()
	start.text = "Start Career"
	start.theme_type_variation = "AccentButton"
	start.pressed.connect(_start)
	body.add_child(start)
	var edit := Button.new()
	edit.text = "Edit Players and Clubs"
	edit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	edit.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/editor.tscn"))
	v.add_child(edit)
	var quit := Button.new()
	quit.text = "Quit"
	quit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	quit.pressed.connect(func(): get_tree().quit())
	v.add_child(quit)
	_describe()


func _describe() -> void:
	var t: CricketTeam = _clubs[_club.selected]
	var best := t.squad.duplicate()
	best.sort_custom(func(a, b): return Transfers.ability(a) > Transfers.ability(b))
	var names := ", ".join(best.slice(0, 3).map(func(p): return p.name))
	_about.text = "%s pitch at home. %d players, led by %s." % [t.home_pitch.capitalize(), t.squad.size(), names]


func _fill_careers() -> void:
	UIKit.clear(_list)
	var all := careers()
	if all.is_empty():
		_list.add_child(UIKit.wrapped("Nothing saved yet. Pick a club on the right to begin.", 14))
	for c in all:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var play := Button.new()
		play.text = "%s  ·  %d season" % [c.club, c.year]
		play.alignment = HORIZONTAL_ALIGNMENT_LEFT
		play.add_theme_color_override("font_color", c.colour.lightened(0.45))
		play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		play.tooltip_text = "%d seasons completed. Last played %s." % [c.seasons, Time.get_datetime_string_from_unix_time(c.played, true)]
		play.pressed.connect(_play.bind(c.path))
		row.add_child(play)
		row.add_child(UIKit.small_button("Sure?" if _deleting == c.path else "Delete", _delete.bind(c.path), false, 64))
		_list.add_child(row)


func _play(path: String) -> void:
	Season.save_path = path
	get_tree().change_scene_to_file(APP)


func _delete(path: String) -> void:
	if _deleting != path:
		_deleting = path
	else:
		_deleting = ""
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_fill_careers()


## A fresh file for a new career, so it never replaces another.
static func free_path() -> String:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var n := 1
	while FileAccess.file_exists(FOLDER.path_join("career-%d.json" % n)):
		n += 1
	return FOLDER.path_join("career-%d.json" % n)


func _start() -> void:
	Season.save_path = free_path()
	var s := Season.new_career(_club.selected, _made_up.button_pressed)
	s.save()
	get_tree().change_scene_to_file(APP)
