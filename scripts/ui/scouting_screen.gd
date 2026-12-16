extends ScrollContainer
## Scouting: your scouts' assignments (a player or a whole club; see Scouting), a club to
## send one to, and every player outside your club with their ratings as far as you know them.

const ROLE_FILTERS := ["All roles", "Batters", "Bowlers", "All-rounders", "Keepers"]
const SHOWN := 50

var app: Node

var _assignments: VBoxContainer
var _players: VBoxContainer
var _message := ""
var _role_filter := 0
var _club_filter := 0  # 0 = everyone, 1 = free agents, then each other club


func title() -> String:
	return "Scouting"


func subtitle() -> String:
	var s: Season = app.season
	return "%s  ·  %d of %d scouts busy%s" % [app.club.name, s.scouting.size(), Staff.scouts(s),
		"  ·  %d auction reports left" % s.reports_left if s.phase == "auction" else ""]


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var h := HBoxContainer.new()
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 14)
	add_child(h)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 460
	left.add_theme_constant_override("separation", 12)
	h.add_child(left)
	var assign_card := UIKit.card("Scouts")
	left.add_child(assign_card)
	_assignments = UIKit.content(assign_card)
	var players_card := UIKit.card("Players")
	players_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(players_card)
	_players = UIKit.content(players_card)


func on_shown() -> void:
	_build_assignments()
	_build_players()


func _others() -> Array:
	return app.season.teams.filter(func(t): return t != app.club)


func _build_assignments() -> void:
	var s: Season = app.season
	UIKit.clear(_assignments)
	if _message != "":
		_assignments.add_child(UIKit.wrapped(_message, 13, UIKit.WARNING))
	for target in s.scouting:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		var name := UIKit.label(Scouting.label(target), 14)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(name)
		var progress: float
		if target.has("player"):
			progress = Scouting.known(s, target.player)
		else:
			progress = target.team.squad.reduce(func(acc, p): return acc + Scouting.known(s, p), 0.0) / maxf(target.team.squad.size(), 1.0)
		h.add_child(UIKit.label("%d%% known" % roundi(progress), 13, UIKit.TEXT_DIM))
		h.add_child(UIKit.small_button("Recall", _recall.bind(target), false, 70))
		_assignments.add_child(h)
	for i in Staff.scouts(s) - s.scouting.size():
		_assignments.add_child(UIKit.label("Free scout", 13, UIKit.TEXT_DIM))
	_assignments.add_child(HSeparator.new())
	_assignments.add_child(UIKit.label("WATCH A CLUB", 11, UIKit.TEXT_DIM))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var clubs := OptionButton.new()
	clubs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t: CricketTeam in _others():
		clubs.add_item(t.name)
	row.add_child(clubs)
	row.add_child(UIKit.small_button("Send", func(): _assign({"team": _others()[clubs.selected]}), false, 70))
	_assignments.add_child(row)
	_assignments.add_child(UIKit.wrapped("A scout on one player learns %d%% a day and files a report at %d%%; one on a club learns %d%% a day about all of its players. Playing a club teaches you %d%% about everyone in its XI.%s" % [
		roundi(Scouting.PLAYER_RATE * Staff.scouting_speed(s)), roundi(Scouting.REPORT_AT), roundi(Scouting.TEAM_RATE * Staff.scouting_speed(s)), roundi(Scouting.MATCH_SEEN),
		" During the auction there are also instant reports (%d left)." % s.reports_left if s.phase == "auction" else ""]))


func _build_players() -> void:
	var s: Season = app.season
	UIKit.clear(_players)
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 8)
	var roles := OptionButton.new()
	for r in ROLE_FILTERS:
		roles.add_item(r)
	roles.selected = _role_filter
	roles.item_selected.connect(func(i):
		_role_filter = i
		_build_players())
	filters.add_child(roles)
	var clubs := OptionButton.new()
	clubs.add_item("All clubs and free agents")
	clubs.add_item("Free agents")
	for t: CricketTeam in _others():
		clubs.add_item(t.name)
	clubs.selected = _club_filter
	clubs.item_selected.connect(func(i):
		_club_filter = i
		_build_players())
	filters.add_child(clubs)
	_players.add_child(filters)

	var pool: Array = s.free_agents.duplicate() if _club_filter <= 1 else []
	if _club_filter == 0:
		for t: CricketTeam in _others():
			pool.append_array(t.squad)
	elif _club_filter >= 2:
		pool = _others()[_club_filter - 2].squad.duplicate()
	pool = pool.filter(func(p): return _matches_role(p))
	pool.sort_custom(func(a, b): return Scouting.ability_estimate(s, a) > Scouting.ability_estimate(s, b))
	_players.add_child(UIKit.grid_header([["Player", 0], ["Club", 46], ["Age", 40], ["Bat", 56], ["Bowl", 56], ["Known", 60], ["", 90]]))
	for i in mini(pool.size(), SHOWN):
		var p: CricketPlayer = pool[i]
		var h := UIKit.grid_row(i)
		h.add_child(UIKit.grid_cell(s.name_tag(p), 0))
		var team := s.team_of(p)
		h.add_child(UIKit.grid_cell(team.short_name if team else "FA", 46, team.colour.lightened(0.3) if team else UIKit.POSITIVE, true, 13))
		h.add_child(UIKit.grid_cell(str(p.age), 40, UIKit.TEXT_DIM, true))
		for pair in [["bat", p.batting_rating()], ["bowl", p.bowling_rating()]]:
			h.add_child(UIKit.grid_cell(Scouting.text(s, p, pair[1], pair[0]), 56, UIKit.attr_colour(Scouting.estimate(s, p, pair[1], pair[0])), true))
		var known := Scouting.known(s, p)
		h.add_child(UIKit.grid_cell("%d%%" % roundi(known), 60, UIKit.POSITIVE if known >= 100.0 else UIKit.TEXT_DIM, true, 13))
		if s.phase == "auction" and team == null:
			h.add_child(UIKit.small_button("Report", _auction_report.bind(p), known >= 100.0 or s.reports_left <= 0, 90))
		else:
			var watching: bool = s.scouting.any(func(t): return t.get("player") == p)
			h.add_child(UIKit.small_button("Watching" if watching else "Scout", func(): _assign({"player": p}), watching or known >= 100.0, 90))
		_players.add_child(h.get_parent())
	_players.add_child(UIKit.wrapped("Ranges always contain the true rating; they narrow as you learn more. Lists are sorted by what you know."))


func _matches_role(p: CricketPlayer) -> bool:
	match _role_filter:
		1:
			return p.role == CricketPlayer.Role.BATTER
		2:
			return p.role == CricketPlayer.Role.BOWLER
		3:
			return p.role == CricketPlayer.Role.ALL_ROUNDER
		4:
			return p.is_keeper()
	return true


func _assign(target: Dictionary) -> void:
	_message = Scouting.assign(app.season, target)
	on_shown()
	app.refresh_header()


func _recall(target: Dictionary) -> void:
	Scouting.unassign(app.season, target)
	_message = ""
	on_shown()
	app.refresh_header()


func _auction_report(p: CricketPlayer) -> void:
	_message = Scouting.auction_report(app.season, p)
	on_shown()
	app.refresh_header()
