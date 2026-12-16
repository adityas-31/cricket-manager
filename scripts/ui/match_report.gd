class_name MatchReport
extends RefCounted
## Match Day's Scorecard and Report tabs, and the batting and bowling tables it shares with
## the live view. m is the match screen: its engine, fixture and the boxes to fill.


static func fill_scorecards(m: Control) -> void:
	UIKit.clear(m._scorecards)
	for inn: Innings in m.engine.innings:
		var c := UIKit.card("%s%s  —  %s (%s ov)" % ["Super over: " if inn.super_over else "", inn.batting_team.name,
			inn.score_text(), Innings.overs_text(inn.legal_balls)])
		var body := UIKit.content(c)
		var rows := []
		for entry in inn.batters:
			rows.append(batting_row(entry, entry.player.name, entry.how_out))
		body.add_child(UIKit.table(batting_columns(true), rows))
		body.add_child(UIKit.stat_row("Extras", "%d (wd %d, nb %d)" % [inn.extras(), inn.wides, inn.no_balls]))
		body.add_child(UIKit.stat_row("Total", "%s (%s overs, RR %.2f)" % [inn.score_text(), Innings.overs_text(inn.legal_balls), inn.run_rate()]))
		var yet := inn.yet_to_bat().map(func(p): return p.name)
		if not yet.is_empty():
			body.add_child(UIKit.stat_row("Yet to bat", ", ".join(yet)))
		if not inn.fall_of_wickets.is_empty():
			var fow := inn.fall_of_wickets.map(func(f): return "%d-%d (%s, %s)" % [f.runs, f.wicket, f.player.surname(), Innings.overs_text(f.balls)])
			var l := UIKit.label("Fall of wickets: " + ", ".join(fow), 12, UIKit.TEXT_DIM)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			body.add_child(l)
		var bowl_rows := []
		for b in inn.bowlers:
			bowl_rows.append(bowling_row(m, b))
		body.add_child(UIKit.table(bowling_columns(), bowl_rows))
		m._scorecards.add_child(c)
	if m.engine.finished:
		m._scorecards.add_child(_ratings_card(m))


## The post-match report: the result, who decided it, ratings and, for fixtures, what it
## means for the season and the squad, so there's a pause before the next match.
static func fill_report(m: Control) -> void:
	UIKit.clear(m._report)
	if m.engine == null or not m.engine.finished:
		m._report.add_child(UIKit.label("The match report appears here when the match is over.", 14, UIKit.TEXT_DIM))
		return
	var ratings: Dictionary = m._ratings()
	var potm: CricketPlayer = m._player_of_match()
	var result := UIKit.card("Result")
	var body := UIKit.content(result)
	body.add_child(UIKit.label(m.engine.result_text, 22, UIKit.POSITIVE if m.engine.winner == m.app.club else (UIKit.NEGATIVE if m.engine.winner else UIKit.WARNING)))
	for inn: Innings in m.engine.innings:
		body.add_child(UIKit.stat_row(("Super over: " if inn.super_over else "") + inn.batting_team.name,
			"%s (%s ov)" % [inn.score_text(), Innings.overs_text(inn.legal_balls)]))
	body.add_child(UIKit.stat_row("Player of the match", "%s  %.1f" % [potm.name, ratings[potm]], UIKit.WARNING))
	body.add_child(UIKit.wrapped(m.engine.toss_text))
	m._report.add_child(result)

	var performers := UIKit.card("Key Performances")
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	UIKit.content(performers).add_child(h)
	for inn: Innings in m.engine.main_innings():
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UIKit.label("%s BATTING" % inn.batting_team.short_name, 11, UIKit.TEXT_DIM))
		var batters := inn.batters.duplicate()
		batters.sort_custom(func(a, b): return a.runs > b.runs)
		for b in batters.slice(0, 3):
			col.add_child(UIKit.stat_row(b.player.name, "%d%s (%d)" % [b.runs, "" if b.out else "*", b.balls]))
		col.add_child(UIKit.label("%s BOWLING" % inn.bowling_team.short_name, 11, UIKit.TEXT_DIM))
		var bowlers := inn.bowlers.duplicate()
		bowlers.sort_custom(func(a, b): return a.wickets > b.wickets if a.wickets != b.wickets else a.runs < b.runs)
		for b in bowlers.slice(0, 3):
			col.add_child(UIKit.stat_row(b.player.name, "%d-%d (%s)" % [b.wickets, b.runs, Innings.overs_text(b.balls)]))
		h.add_child(col)
	m._report.add_child(performers)
	if not m.fixture.is_empty():
		var talk := UIKit.card("Team Talk")
		m._add_team_talk(UIKit.content(talk), "after")
		m._report.add_child(talk)
	m._report.add_child(_ratings_card(m))
	if m.fixture.is_empty():
		return

	var season: Season = m.app.season
	var outlook := UIKit.card("Season")
	var ob := UIKit.content(outlook)
	ob.add_child(UIKit.stat_row("League position", UIKit.ordinal(season.position(m.app.club))))
	var next: Dictionary = season.next_user_fixture()
	ob.add_child(UIKit.stat_row("Next match", "None" if next.is_empty() else "%s v %s, %s" % [
		season.stage_text(next), season.opponent(next).name, season.date_text(next.day)]))
	for n in season.news.slice(m._news_before):
		ob.add_child(UIKit.wrapped("%s. %s" % [n.title, n.body], 13, UIKit.TEXT))
	ob.add_child(UIKit.wrapped("Press Done to go back to Home. Training runs on the days before the next match."))
	m._report.add_child(outlook)

	var fitness := UIKit.card("Squad After the Match")
	var rows := []
	for p: CricketPlayer in m.app.club.players:
		var c: float = season.condition[p]
		rows.append([p.name, {"text": "%d%%" % roundi(c), "colour": UIKit.condition_colour(c)},
			UIKit.form_rating(season.form[p]),
			{"text": "Injured, %d days" % season.injury_days(p) if season.is_injured(p) else "", "colour": UIKit.NEGATIVE}])
	UIKit.content(fitness).add_child(UIKit.table([{"title": "Player", "width": 0},
		{"title": "Condition", "width": 90, "align": "right"}, {"title": "Form", "width": 60, "align": "right"},
		{"title": "", "width": 140, "align": "right"}], rows))
	m._report.add_child(fitness)


## FM-style player ratings for both sides, best first.
static func _ratings_card(m: Control) -> Control:
	var ratings: Dictionary = m._ratings()
	var potm: CricketPlayer = m._player_of_match()
	var c := UIKit.card("Player Ratings")
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	UIKit.content(c).add_child(h)
	for team: CricketTeam in m.engine.teams:
		var players: Array = team.players.duplicate()
		for p in ratings:  # anyone an impact player replaced
			if m.engine.impact_subs.has(team) and not p in players and (p == m.engine.impact_subs[team].out or p == m.engine.impact_subs[team].in):
				players.append(p)
		players.sort_custom(func(a, b): return ratings[a] > ratings[b])
		var rows := []
		for p: CricketPlayer in players:
			var r: float = ratings[p]
			var colour := UIKit.POSITIVE if r >= 7.5 else (UIKit.NEGATIVE if r < 6.0 else UIKit.TEXT)
			rows.append([p.name + ("  ★" if p == potm else ""), {"text": "%.1f" % r, "colour": colour}])
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UIKit.label(team.name.to_upper(), 11, UIKit.TEXT_DIM))
		col.add_child(UIKit.table([{"title": "Player", "width": 0}, {"title": "Rating", "width": 60, "align": "right"}], rows))
		h.add_child(col)
	return c


# --- table helpers -------------------------------------------------------------

static func batting_columns(with_dismissal: bool) -> Array:
	var cols := [{"title": "Batter", "width": 0}]
	if with_dismissal:
		cols.append({"title": "", "width": 260})
	for t in ["R", "B", "4s", "6s"]:
		cols.append({"title": t, "width": 34, "align": "right"})
	cols.append({"title": "SR", "width": 52, "align": "right"})
	return cols


static func batting_row(entry: Dictionary, shown_name: String, how_out := "") -> Array:
	var row: Array = [shown_name]
	if how_out != "":
		row.append({"text": how_out, "colour": UIKit.TEXT_DIM, "size": 13})
	var runs_colour := UIKit.WARNING if entry.runs >= 50 else UIKit.TEXT
	row.append_array([{"text": str(entry.runs), "colour": runs_colour}, entry.balls, entry.fours, entry.sixes,
		"%.1f" % (100.0 * entry.runs / maxi(entry.balls, 1))])
	return row


## compact leaves out maidens, for the narrow live panel.
static func bowling_columns(compact := false) -> Array:
	var cols := [{"title": "Bowler", "width": 0}]
	for t in ["O", "R", "W"] if compact else ["O", "M", "R", "W"]:
		cols.append({"title": t, "width": 26, "align": "right"})
	cols.append({"title": "Econ", "width": 42, "align": "right"})
	cols.append({"title": "Fit", "width": 38, "align": "right"})
	return cols


static func bowling_row(m: Control, b: Dictionary, compact := false) -> Array:
	var p: CricketPlayer = b.player
	var condition: float = m.engine.states[p].condition
	var row := [p.surname(), Innings.overs_text(b.balls), b.maidens, b.runs,
		{"text": str(b.wickets), "colour": UIKit.POSITIVE if b.wickets >= 3 else UIKit.TEXT},
		"%.2f" % (b.runs * 6.0 / maxi(b.balls, 1)),
		{"text": "%d%%" % roundi(condition), "colour": UIKit.condition_colour(condition)}]
	if compact:
		row.remove_at(2)
	return row
