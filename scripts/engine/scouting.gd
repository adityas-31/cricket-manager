class_name Scouting
extends RefCounted
## How well the club knows each player, 0-100 (Season.knowledge). Your own squad is known
## exactly; everyone else's ratings show as ranges that narrow as you learn more:
## - every league player starts at LEAGUE_BASE (they're on TV), free agents and youngsters
##   at UNKNOWN;
## - playing against someone teaches you a little (MATCH_SEEN);
## - scouts (up to SCOUTS assignments, a player or a whole club) learn more every day;
## - during the auction there's a budget of instant scout reports (AUCTION_REPORTS).
##
## Ranges always contain the true value; where it sits inside is fixed per player and
## attribute, so the range doesn't give it away.

const SCOUTS := 3
const LEAGUE_BASE := 25.0
const UNKNOWN := 5.0
const MATCH_SEEN := 15.0
const PLAYER_RATE := 20.0  # per day, scouting one player
const TEAM_RATE := 6.0  # per day, for each player at a scouted club
const AUCTION_REPORTS := 6
## Range width at no knowledge, on the 1-20 scale.
const MAX_SPREAD := 8.0
## Knowledge at which a scout files a report.
const REPORT_AT := 90.0
## Knowledge at which you know a player's habits (see Tendencies).
const HABITS_AT := 60.0


static func known(s: Season, p: CricketPlayer) -> float:
	if p in s.club.squad:
		return 100.0
	return s.knowledge.get(p, UNKNOWN)


## [low, high] for a rating or attribute value, as far as the club knows it.
static func range_of(s: Season, p: CricketPlayer, value: float, key: String) -> Array:
	var width := roundi((100.0 - known(s, p)) / 100.0 * MAX_SPREAD)
	var v := roundi(value)
	if width <= 0:
		return [v, v]
	var below := absi(hash([p.id, key])) % (width + 1)
	var lo := clampi(v - below, 1, 20)
	var hi := clampi(v + width - below, 1, 20)
	return [lo, hi]


## A rating as text: "14", or "12-16" while the player isn't fully known.
static func text(s: Season, p: CricketPlayer, value: float, key: String) -> String:
	var r := range_of(s, p, value, key)
	return str(r[0]) if r[0] == r[1] else "%d-%d" % [r[0], r[1]]


## The middle of the known range, for colouring and sorting.
static func estimate(s: Season, p: CricketPlayer, value: float, key: String) -> float:
	var r := range_of(s, p, value, key)
	return (r[0] + r[1]) / 2.0


## Ability (as Transfers.ability) from what the club knows, for sorting lists fairly.
static func ability_estimate(s: Season, p: CricketPlayer) -> float:
	var bat := estimate(s, p, p.batting_rating(), "bat")
	var bowl := estimate(s, p, p.bowling_rating(), "bowl")
	return maxf(bat, bowl) + maxf(minf(bat, bowl) - 8.0, 0.0) * 0.3 + (0.5 if p.is_keeper() else 0.0)


## What the club knows about a player's habits ("" until they're known well enough).
static func habits(s: Season, p: CricketPlayer) -> String:
	if known(s, p) < HABITS_AT:
		return ""
	var future := ""
	if Development.room_to_grow(p) >= 0.6 and p.age <= 25:
		future = " Could become a star." if p.potential >= 16.0 else (" Has plenty more to come." if p.potential >= 14.0 else " Still improving.")
	var bowls := Selection.is_bowling_option(p)
	if bowls and p.role == CricketPlayer.Role.BOWLER:
		return Tendencies.bowling_text(p) + future
	return Tendencies.batting_text(p) + (" " + Tendencies.bowling_text(p) if bowls else "") + future


## A new career: the league's players are half known from TV, the rest barely.
static func setup(s: Season) -> void:
	for t: CricketTeam in s.teams:
		for p in t.squad:
			s.knowledge[p] = LEAGUE_BASE
	for p in s.free_agents:
		s.knowledge[p] = UNKNOWN


## Who a scout is watching: {"player": CricketPlayer} or {"team": CricketTeam}.
static func assign(s: Season, target: Dictionary) -> String:
	if s.scouting.any(func(t): return t == target):
		return "Already being scouted"
	if s.scouting.size() >= Staff.scouts(s):
		return "All %d scouts are busy: clear one first" % Staff.scouts(s)
	if target.has("player") and known(s, target.player) >= 100.0:
		return "You already know everything about %s" % target.player.name
	s.scouting.append(target)
	GameLog.event("scout_assign", {"target": _label(target)})
	return ""


static func unassign(s: Season, target: Dictionary) -> void:
	s.scouting.erase(target)


static func _label(target: Dictionary) -> String:
	return target.player.name if target.has("player") else target.team.name


static func label(target: Dictionary) -> String:
	return _label(target)


## Days pass: scouts learn about their targets; finished player assignments file a report.
static func daily(s: Season, days: int) -> void:
	for p in s.club.squad:
		s.knowledge[p] = 100.0
	var speed := Staff.scouting_speed(s)
	for target in s.scouting.duplicate():
		if target.has("player"):
			var p: CricketPlayer = target.player
			var before := known(s, p)
			s.knowledge[p] = minf(before + PLAYER_RATE * speed * days, 100.0)
			if s.knowledge[p] >= REPORT_AT:
				_report(s, p)
				s.scouting.erase(target)
		else:
			var t: CricketTeam = target.team
			for p in t.squad:
				s.knowledge[p] = minf(known(s, p) + TEAM_RATE * speed * days, 100.0)


## Facing a club teaches you something about everyone in the match.
static func after_match(s: Season, e: MatchEngine) -> void:
	if not s.club in e.teams:
		return
	for t: CricketTeam in e.teams:
		if t != s.club:
			for p in t.players:
				s.knowledge[p] = minf(known(s, p) + MATCH_SEEN, 100.0)


## An instant report during the auction (from the budget).
static func auction_report(s: Season, p: CricketPlayer) -> String:
	if s.reports_left <= 0:
		return "No scout reports left for this auction"
	if known(s, p) >= 100.0:
		return "You already know %s" % p.name
	s.reports_left -= 1
	s.knowledge[p] = 100.0
	_report(s, p)
	GameLog.event("scout_report", {"player": p.name, "auction": true})
	return ""


static func _report(s: Season, p: CricketPlayer) -> void:
	var verdict := "a star" if Transfers.ability(p) >= 16.0 else ("a strong player" if Transfers.ability(p) >= 13.5 else "a squad player")
	s.add_news("Scout report: %s" % p.name, "%s, %d, %s. Batting %d, bowling %d: %s. Value %s. %s" % [p.style_name(), p.age,
		str(CricketPlayer.Role.keys()[p.role]).capitalize().to_lower(), roundi(p.batting_rating()), roundi(p.bowling_rating()),
		verdict, Transfers.money(Transfers.value(p, s)), habits(s, p)])
