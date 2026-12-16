class_name Staff
extends RefCounted
## The club's backroom staff, one per role (Season.staff: role -> member), hired from a small
## market (Season.staff_market) that turns over every season. A member is {id, name, role,
## rating (1-20), wage (a year), until (last season)}.
##
## Coaches decide how much training sessions teach, the physio how often players break down
## and for how long, the chief scout how fast scouts learn and how many you can send out, and
## the assistant suggests team talks. Other clubs are treated as having average staff
## (rating AVERAGE), and so is nobody: an empty role does worse than that.

const AVERAGE := 10.0
const VACANT := 4.0  # what an empty role is worth
const MARKET_PER_ROLE := 3
const ROLES := {
	"Batting coach": "Batting sessions teach more.",
	"Bowling coach": "Bowling sessions teach more.",
	"Fielding coach": "Fielding sessions teach more.",
	"Fitness coach": "Fitness sessions teach more, and players recover faster between matches.",
	"Physio": "Fewer injuries, and shorter ones.",
	"Chief scout": "Scouts learn faster; a good one runs an extra scout.",
	"Assistant": "Mental sessions teach more, and a good one suggests which team talk to give.",
}
## Which coach runs each group of attributes.
const GROUP_COACH := {"Batting": "Batting coach", "Bowling": "Bowling coach", "Fielding": "Fielding coach",
	"Physical": "Fitness coach", "Mental": "Assistant"}
const ADVICE_AT := 10.0  # an assistant this good suggests team talks


static func rating(s: Season, role: String) -> float:
	return float(s.staff[role].rating) if s.staff.has(role) else VACANT


## How much a training session teaches with this coach: 1 with an average one.
static func coaching(s: Season, group: String) -> float:
	return 1.0 + (rating(s, GROUP_COACH[group]) - AVERAGE) * 0.03


static func injury_chance(s: Season) -> float:
	return 1.0 - (rating(s, "Physio") - AVERAGE) * 0.03


static func injury_length(s: Season) -> float:
	return 1.0 - (rating(s, "Physio") - AVERAGE) * 0.025


static func recovery(s: Season) -> float:
	return 1.0 + (rating(s, "Fitness coach") - AVERAGE) * 0.02


static func scouting_speed(s: Season) -> float:
	return 1.0 + (rating(s, "Chief scout") - AVERAGE) * 0.05


static func scouts(s: Season) -> int:
	return Scouting.SCOUTS + (1 if rating(s, "Chief scout") >= 14.0 else 0)


static func wage_bill(s: Season) -> int:
	return s.staff.values().reduce(func(acc, m): return acc + int(m.wage), 0)


static func fair_wage(value: float) -> int:
	return maxi(5000, int(round(6000.0 * pow(1.17, value - 4.0) / 1000.0)) * 1000)


## A new career starts with ordinary staff in every role.
static func setup(s: Season) -> void:
	var names := Development.load_names()
	for role in ROLES:
		s.staff[role] = _member(s, names, role, s.rng.randi_range(7, 11))
	refresh_market(s)


static func refresh_market(s: Season) -> void:
	var names := Development.load_names()
	s.staff_market = []
	for role in ROLES:
		for i in MARKET_PER_ROLE:
			s.staff_market.append(_member(s, names, role, clampi(roundi(s.rng.randfn(11.5, 3.2)), 5, 19)))


static func _member(s: Season, names: Dictionary, role: String, value: int) -> Dictionary:
	var pool := names
	var abroad: Dictionary = names.get("by_country", {})
	if not abroad.is_empty() and s.rng.randf() < 0.4:
		pool = abroad[abroad.keys()[s.rng.randi_range(0, abroad.size() - 1)]]
	var name := "Coach %d" % s.next_staff_id
	if not pool.get("first", []).is_empty() and not pool.get("last", []).is_empty():
		name = "%s %s" % [pool.first[s.rng.randi_range(0, pool.first.size() - 1)], pool.last[s.rng.randi_range(0, pool.last.size() - 1)]]
	s.next_staff_id += 1
	return {"id": s.next_staff_id, "name": name, "role": role, "rating": value,
		"wage": int(fair_wage(value) * s.rng.randf_range(0.9, 1.15) / 1000.0) * 1000, "until": s.year + s.rng.randi_range(1, 2)}


## Paying off whoever has the job now: half a year's wages per season left.
static func payoff(s: Season, role: String) -> int:
	return int(s.staff[role].wage * 0.5 * maxi(s.staff[role].until - s.year + 1, 1)) if s.staff.has(role) else 0


## Hires someone from the market, paying off the person they replace. Returns "" or why not.
static func hire(s: Season, member: Dictionary) -> String:
	if not member in s.staff_market:
		return "%s is no longer available" % member.name
	var cost := payoff(s, member.role)
	if cost > s.balance[s.club]:
		return "Paying off %s would cost %s, more than the club has" % [s.staff[member.role].name, Transfers.money(cost)]
	if cost > 0:
		s.balance[s.club] -= cost
		s.log_money(-cost, "Paid off %s" % s.staff[member.role].name)
	s.staff_market.erase(member)
	s.staff[member.role] = member
	s.add_news("%s joins the staff" % member.name, "Your new %s, on %s a year until %d." % [member.role.to_lower(), Transfers.money(member.wage), member.until])
	GameLog.event("staff_hire", {"role": member.role, "rating": member.rating, "wage": member.wage, "payoff": cost})
	return ""


## Between seasons: contracts run out (good clubs' staff mostly stay on) and the market turns over.
static func new_season(s: Season) -> void:
	var left := []
	for role in s.staff.keys():
		var m: Dictionary = s.staff[role]
		if int(m.until) >= s.year:
			continue
		if s.rng.randf() < 0.75:
			m.until = s.year + 1
			m.wage = maxi(int(m.wage), fair_wage(m.rating))
		else:
			left.append("%s (%s)" % [m.name, role.to_lower()])
			s.staff.erase(role)
	if not left.is_empty():
		s.add_news("Staff leave", "%s left at the end of their contract. Find replacements on the Staff screen." % ", ".join(left))
	refresh_market(s)


## The tone the assistant suggests for a team talk, or "" if they aren't up to it.
static func advice(s: Season, stage: String, edge: float) -> String:
	if rating(s, "Assistant") < ADVICE_AT:
		return ""
	var best := ""
	var most := -INF
	for tone in Morale.TEAM[stage]:
		var v := 0.0
		for p in s.club.players:
			v += Morale._reaction(p, tone, edge)
		if v > most:
			most = v
			best = tone
	return best


## What a role is doing for the club right now.
static func effect_text(s: Season, role: String) -> String:
	var pct := func(v: float) -> String: return "%+d%%" % roundi((v - 1.0) * 100.0)
	match role:
		"Physio":
			return "Injuries %s, time out %s" % [pct.call(injury_chance(s)), pct.call(injury_length(s))]
		"Chief scout":
			return "Scouting speed %s, %d scouts" % [pct.call(scouting_speed(s)), scouts(s)]
		"Fitness coach":
			return "Fitness gains %s, recovery %s" % [pct.call(coaching(s, "Physical")), pct.call(recovery(s))]
		"Assistant":
			return "Mental gains %s%s" % [pct.call(coaching(s, "Mental")), ", suggests team talks" if rating(s, role) >= ADVICE_AT else ""]
	return "Gains %s" % pct.call(coaching(s, {"Batting coach": "Batting", "Bowling coach": "Bowling", "Fielding coach": "Fielding"}[role]))
