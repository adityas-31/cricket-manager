class_name Records
extends RefCounted
## The league's all-time records (Season.records: key -> {value, text}) and each player's
## year-by-year figures (CricketPlayer.career), kept as the matches and seasons go by.

const TITLES := {
	"highest_total": "Highest total",
	"lowest_total": "Lowest total",
	"best_score": "Highest individual score",
	"best_bowling": "Best bowling",
	"fastest_fifty": "Fastest fifty",
	"most_runs": "Most runs in a season",
	"most_wickets": "Most wickets in a season",
}


## Updates the records from a finished match. Shortened matches don't count for totals.
static func after_match(s: Season, f: Dictionary, e: MatchEngine) -> void:
	var when := "%s v %s, %s" % [f.home.short_name, f.away.short_name, s.date_text(f.day)]
	for inn: Innings in e.main_innings():
		if e.format.overs == s.format.overs:
			_higher(s, f, "highest_total", inn.runs, "%s %s (%s)" % [inn.batting_team.name, inn.score_text(), when])
			if inn.wickets >= inn.max_wickets:
				_higher(s, f, "lowest_total", -inn.runs, "%s %s (%s)" % [inn.batting_team.name, inn.score_text(), when])
		for b in inn.batters:
			_higher(s, f, "best_score", b.runs, "%s %d%s off %d (%s)" % [b.player.name, b.runs, "" if b.out else "*", b.balls, when])
		for b in inn.bowlers:
			_higher(s, f, "best_bowling", b.wickets * 1000 - b.runs, "%s %d-%d (%s)" % [b.player.name, b.wickets, b.runs, when])
	for p in e.fifty_balls:
		_higher(s, f, "fastest_fifty", -e.fifty_balls[p], "%s, %d balls (%s)" % [p.name, e.fifty_balls[p], when])


## Takes a record if it's beaten, with news when it's one of the club's players or matches.
static func _higher(s: Season, f: Dictionary, key: String, value: int, text: String) -> void:
	var held: Dictionary = s.records.get(key, {})
	if not held.is_empty() and value <= int(held.value):
		return
	s.records[key] = {"value": value, "text": text}
	if not held.is_empty() and s.history.size() >= 1 and not f.is_empty() and s.involves(f, s.club):
		s.add_news("League record: %s" % TITLES[key].to_lower(), "%s. The old record: %s." % [text, held.text])


## At the end of a season: everyone's figures go into their career, and season records fall.
static func end_season(s: Season) -> void:
	for p: CricketPlayer in s.all_players():
		if not s.stats.has(p) or s.stats[p].apps == 0:
			continue
		var st: Dictionary = s.stats[p]
		var t := s.team_of(p)
		p.career.append({"year": s.year, "club": t.short_name if t else "-", "apps": int(st.apps), "runs": int(st.runs),
			"balls": int(st.balls), "wickets": int(st.wickets), "conceded": int(st.bowl_runs), "bowled": int(st.bowl_balls),
			"rating": snappedf(s.average_rating(p), 0.01)})
		_higher(s, {}, "most_runs", st.runs, "%s %d (%d)" % [p.name, st.runs, s.year])
		_higher(s, {}, "most_wickets", st.wickets, "%s %d (%d)" % [p.name, st.wickets, s.year])


## A player's seasons as table rows, latest first: year, club, apps, runs, SR, wickets, econ.
static func career_rows(p: CricketPlayer) -> Array:
	var rows := []
	for c in p.career:
		rows.push_front([str(int(c.year)), c.club, str(int(c.apps)), str(int(c.runs)), "%.0f" % (c.runs * 100.0 / maxf(c.balls, 1.0)),
			str(int(c.wickets)), "%.2f" % (c.conceded * 6.0 / c.bowled) if c.bowled > 0 else "-"])
	return rows
