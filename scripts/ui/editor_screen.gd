extends Control
## The database editor: rename clubs and players, change ratings, ages, styles and potential.
## Changes go to the player's own copy (Season.CUSTOM_PATH), which new careers then use; the
## game's original is never touched, and the copy is one file that can be shared.

const ROLES := ["batter", "bowler", "all_rounder", "keeper"]
const STYLES := ["pace", "medium", "off_spin", "leg_spin", "left_arm_spin"]
const PITCHES := ["balanced", "flat", "green", "dusty"]

var _data := {}
var _team := 0
var _player := 0
var _teams: OptionButton
var _club_row: HBoxContainer
var _players: VBoxContainer
var _form: VBoxContainer
var _status: Label
var _resetting := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UIKit.make_theme(Color("#1d5fb4"))
	_load()
	_build()
	_fill()


func _load() -> void:
	_data = JSON.parse_string(FileAccess.get_file_as_string(Season.teams_path()))


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = UIKit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	margin.add_child(v)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	var heading := UIKit.label("Edit Players and Clubs", 26, Color.WHITE)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(_button("Open Folder", "Where your edited database is kept, to back up or share", _open_folder))
	top.add_child(_button("Back to Original", "Throw your edits away", _reset))
	var save := _button("Save", "New careers will use these players", _save)
	save.theme_type_variation = "AccentButton"
	top.add_child(save)
	top.add_child(_button("Done", "Back to the start screen", func(): get_tree().change_scene_to_file("res://scenes/menu.tscn")))
	v.add_child(top)
	_status = UIKit.label("Edits apply to careers started after you save. Careers already under way keep the players they have.", 13, UIKit.TEXT_DIM)
	v.add_child(_status)

	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	var left := UIKit.card("Clubs")
	left.custom_minimum_size.x = 520
	h.add_child(left)
	_teams = OptionButton.new()
	_teams.item_selected.connect(_pick_team)
	UIKit.content(left).add_child(_teams)
	_club_row = HBoxContainer.new()
	_club_row.add_theme_constant_override("separation", 6)
	UIKit.content(left).add_child(_club_row)
	_players = _scroll(UIKit.content(left))
	var right := UIKit.card("Player")
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(right)
	_form = _scroll(UIKit.content(right))


func _scroll(parent: Control) -> VBoxContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(s)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	s.add_child(v)
	return v


func _button(text: String, tip: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.pressed.connect(action)
	return b


func _fill() -> void:
	_teams.clear()
	for t in _data.teams:
		_teams.add_item(t.name)
	_teams.selected = _team
	var t: Dictionary = _data.teams[_team]
	UIKit.clear(_club_row)
	_club_row.add_child(_text(t, "name", 200))
	_club_row.add_child(_text(t, "short", 60))
	var colour := ColorPickerButton.new()
	colour.custom_minimum_size = Vector2(44, 0)
	colour.color = Color(str(t.colour))
	colour.color_changed.connect(func(c: Color): t.colour = "#" + c.to_html(false))
	_club_row.add_child(colour)
	_club_row.add_child(_choice(t, "pitch", PITCHES))
	_fill_players()
	_fill_form()


func _fill_players() -> void:
	UIKit.clear(_players)
	var rows := []
	for d in _data.teams[_team].players:
		var p := CricketPlayer.from_dict(d)
		rows.append([p.name, str(p.age), {"text": "%d" % roundi(p.batting_rating()), "colour": UIKit.attr_colour(p.batting_rating())},
			{"text": "%d" % roundi(p.bowling_rating()), "colour": UIKit.attr_colour(p.bowling_rating())}])
	_players.add_child(UIKit.table([{"title": "Player", "width": 0}, {"title": "Age", "width": 36, "align": "right"},
		{"title": "Bat", "width": 40, "align": "center"}, {"title": "Bowl", "width": 40, "align": "center"}], rows, _pick_player, _player))


func _pick_team(i: int) -> void:
	_team = i
	_player = 0
	_fill()


func _pick_player(i: int) -> void:
	_player = i
	_fill_players()
	_fill_form()


func _fill_form() -> void:
	UIKit.clear(_form)
	var d: Dictionary = _data.teams[_team].players[_player]
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	_form.add_child(grid)
	for pair in [["Name", _text(d, "name", 240)], ["Country", _text(d, "country", 160)], ["Age", _number(d, "age", 16, 45)],
			["Role", _choice(d, "role", ROLES)], ["Style", _choice(d, "style", STYLES)], ["Bats", _choice(d, "bats", ["right", "left"])],
			["Bowls", _choice(d, "bowls", ["right", "left"])], ["Potential", _number(d, "potential", 0, 20)]]:
		grid.add_child(UIKit.label(pair[0], 13, UIKit.TEXT_DIM))
		grid.add_child(pair[1])
	_form.add_child(UIKit.wrapped("Potential is the best overall ability the player can reach. Leave it at 0 and the game decides."))
	var groups := HFlowContainer.new()
	groups.add_theme_constant_override("h_separation", 30)
	groups.add_theme_constant_override("v_separation", 14)
	_form.add_child(groups)
	for group in CricketPlayer.ATTRIBUTES:
		var box := VBoxContainer.new()
		box.custom_minimum_size.x = 210
		box.add_child(UIKit.label(group.to_upper(), 11, UIKit.TEXT_DIM))
		for attr in CricketPlayer.ATTRIBUTES[group]:
			var row := HBoxContainer.new()
			var l := UIKit.label(attr.capitalize(), 13)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			row.add_child(_number(d.attributes, attr, 1, 20))
			box.add_child(row)
		groups.add_child(box)


func _text(d: Dictionary, key: String, width: float) -> LineEdit:
	var e := LineEdit.new()
	e.text = str(d.get(key, ""))
	e.custom_minimum_size.x = width
	e.text_changed.connect(func(t: String): d[key] = t.strip_edges())
	e.focus_exited.connect(_names_changed)
	return e


func _names_changed() -> void:
	_teams.set_item_text(_team, _data.teams[_team].name)
	_fill_players.call_deferred()


func _number(d: Dictionary, key: String, low: int, high: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = low
	s.max_value = high
	s.value = float(d.get(key, low))
	s.value_changed.connect(func(v: float): d[key] = int(v))
	return s


func _choice(d: Dictionary, key: String, options: Array) -> OptionButton:
	var o := OptionButton.new()
	for x in options:
		o.add_item(str(x).capitalize())
	o.selected = maxi(options.find(d.get(key, options[0])), 0)
	o.item_selected.connect(func(i: int): d[key] = options[i])
	return o


## Why the database can't be saved as it stands, or "".
func problem() -> String:
	for t in _data.teams:
		if str(t.name) == "" or str(t.short) == "":
			return "Every club needs a name and a short code"
		if not t.players.any(func(p): return p.role == "keeper"):
			return "%s need a wicketkeeper" % t.name
		if t.players.any(func(p): return str(p.name) == ""):
			return "Someone at %s has no name" % t.name
	return ""


func _save() -> void:
	var why := problem()
	if why != "":
		_say(why, UIKit.NEGATIVE)
		return
	var file := FileAccess.open(Season.CUSTOM_PATH, FileAccess.WRITE)
	if file == null:
		_say("Couldn't write the file", UIKit.NEGATIVE)
		return
	file.store_string(JSON.stringify(_data, "  "))
	file.close()
	_say("Saved. New careers will use your players.", UIKit.POSITIVE)
	_fill_players()


func _reset() -> void:
	if not _resetting:
		_resetting = true
		_say("Press Back to Original again to throw away every edit.", UIKit.WARNING)
		return
	_resetting = false
	if FileAccess.file_exists(Season.CUSTOM_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Season.CUSTOM_PATH))
	_load()
	_team = 0
	_player = 0
	_fill()
	_say("Back to the original players.", UIKit.TEXT_DIM)


func _open_folder() -> void:
	OS.shell_open(ProjectSettings.globalize_path("user://"))


func _say(text: String, colour: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", colour)
