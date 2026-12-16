class_name Morale
extends RefCounted
## How happy the club's players are, 0-100 (Season.morale), carried from match to match.
##
## Winning and playing well lift it; losing, playing badly and being left out lower it. A
## player good enough for the XI minds after missing a couple of matches, a squad player only
## after a long wait. Happy players start matches more confident and train better; unhappy
## ones want more to stay, and the really unhappy ones ask to leave.
##
## The manager can talk to a player in private (PRIVATE, once every TALK_GAP days) and to the
## team before a match, at the innings break and after it (TEAM). What works depends on the
## situation and on who's listening. Other clubs' players are left at NEUTRAL.

const NEUTRAL := 60.0
const SIGNING := 72.0
const UNHAPPY := 35.0
const WANTS_OUT := 20.0
const TALK_GAP := 6
## A promise of playing time: play PROMISE_PLAY of the next PROMISE_SPAN matches they're fit for.
const PROMISE_SPAN := 3
const PROMISE_PLAY := 2

const PRIVATE := {
	"Praise": "Tell them they're doing well. Rings hollow if they aren't.",
	"Criticise": "Ask for more. Composed players respond; others sulk, and it's unfair on anyone playing well.",
	"Promise games": "Promise they'll play 2 of the next 3 matches. Lifts them now; breaking it costs far more.",  # PROMISE_PLAY, PROMISE_SPAN
	"Explain": "Tell a player who's missing out why, and that they matter.",
}
## Team talks by moment: "before", "break" and "after".
const TEAM := {
	"before": {"Fire them up": "Passion: lifts aggressive players, rattles calm ones.",
		"No pressure": "Take the weight off: best when you're not the favourites.",
		"Demand a win": "Expect it: best when you are the favourites.",
		"Stay calm": "Steady and safe, whatever the match."},
	"break": {"Praise the effort": "Best when you're on top.",
		"Demand more": "Best when you're behind, for players who can take it.",
		"Stay calm": "Steady and safe.",
		"Fire them up": "Lifts aggressive players, rattles calm ones."},
	"after": {"Well played": "Best after a win, or a close defeat.",
		"Not good enough": "After a poor defeat it can wake up composed players. Unfair after a win.",
		"Keep it going": "Keeps feet on the ground after a win.",
		"Heads up": "Pick them up after a defeat."},
}


static func of(s: Season, p: CricketPlayer) -> float:
	return s.morale.get(p, NEUTRAL) if p in s.club.squad else NEUTRAL


static func change(s: Season, p: CricketPlayer, amount: float) -> void:
	s.morale[p] = clampf(of(s, p) + amount, 0.0, 100.0)


static func text(m: float) -> String:
	if m >= 85.0:
		return "Superb"
	if m >= 70.0:
		return "Good"
	if m >= 50.0:
		return "Okay"
	return "Poor" if m >= UNHAPPY else ("Unhappy" if m >= WANTS_OUT else "Wants out")


## Starting confidence a player brings into a match.
static func confidence(s: Season, p: CricketPlayer) -> float:
	return (of(s, p) - NEUTRAL) * 0.2


## How well a player trains, as a multiplier on what they gain.
static func training_factor(s: Season, p: CricketPlayer) -> float:
	return clampf(1.0 + (of(s, p) - NEUTRAL) * 0.006, 0.7, 1.2)


## What an unhappy player adds to the wage it takes to keep them.
static func renewal_factor(s: Season, p: CricketPlayer) -> float:
	return 1.0 + clampf((50.0 - of(s, p)) * 0.01, 0.0, 0.4)


## Whether a player thinks they should be in the XI: they're one of the squad's best eleven.
static func expects_to_play(s: Season, p: CricketPlayer) -> bool:
	var better := s.club.squad.filter(func(x): return x != p and Transfers.ability(x) > Transfers.ability(p))
	return better.size() < CricketTeam.XI_SIZE


## How good a captain someone makes, 1-20: composure first, then nous and standing in the side.
static func leadership(p: CricketPlayer) -> float:
	return clampf(p.a("composure") * 0.55 + p.a("concentration") * 0.25 + clampf((p.age - 20) * 0.5, 0.0, 6.0) * 0.67, 1.0, 20.0)


## What the captain adds to team talks while they're in the XI: 1 without one.
static func captain_factor(s: Season) -> float:
	if s.captain == null or not s.captain in s.club.players:
		return 1.0
	return 1.0 + (leadership(s.captain) - 8.0) * 0.05


## Makes someone captain. Taking the job off a player hurts.
static func appoint(s: Season, p: CricketPlayer) -> void:
	if s.captain == p:
		return
	if s.captain != null and s.captain in s.club.squad:
		change(s, s.captain, -12.0)
	s.captain = p
	change(s, p, 8.0)
	s.add_news("%s is captain" % p.name, "Team talks go further with a good captain in the side.")
	GameLog.event("captain", {"player": p.name, "leadership": roundi(leadership(p))})


## Why a player feels the way they do, for their profile.
static func reason(s: Season, p: CricketPlayer) -> String:
	if s.promises.has(p):
		var pr: Dictionary = s.promises[p]
		return "You promised games: played %d of %d, %d to go." % [pr.played, PROMISE_PLAY, pr.left]
	var missed: int = s.missed.get(p, 0)
	if missed >= 2 and expects_to_play(s, p):
		return "Expects to play and has missed %d in a row." % missed
	if missed >= 5:
		return "Hasn't played for %d matches." % missed
	if of(s, p) < 50.0:
		return "Down about results or form."
	return "Settled." if of(s, p) < 75.0 else "Enjoying life at the club."


## After one of the club's matches.
static func after_match(s: Season, e: MatchEngine, ratings: Dictionary, winner: CricketTeam) -> void:
	if not s.club in e.teams:
		return
	for p: CricketPlayer in s.club.squad:
		var before := of(s, p)
		s.morale[p] = before + (NEUTRAL - before) * 0.06
		if ratings.has(p):
			s.missed[p] = 0
			var r: float = ratings[p]
			change(s, p, (3.0 if winner == s.club else (-3.5 if winner != null else 0.0)) + (4.0 if r >= 8.0 else (-2.5 if r < 5.8 else 0.0)))
		elif not s.is_injured(p):
			s.missed[p] = s.missed.get(p, 0) + 1
			if s.missed[p] >= 2 and expects_to_play(s, p):
				change(s, p, -5.0)
			elif s.missed[p] >= 5:
				change(s, p, -1.5)
		_check_promise(s, p, ratings.has(p))
		_tell(s, p, before)


static func _check_promise(s: Season, p: CricketPlayer, played: bool) -> void:
	if not s.promises.has(p) or (s.is_injured(p) and not played):
		return
	var pr: Dictionary = s.promises[p]
	pr.left -= 1
	if played:
		pr.played += 1
	if pr.played >= PROMISE_PLAY:
		s.promises.erase(p)
		change(s, p, 6.0)
		s.add_news("Promise kept", "%s is grateful you kept your word about playing time." % p.name)
	elif pr.played + pr.left < PROMISE_PLAY:
		s.promises.erase(p)
		change(s, p, -22.0)
		s.add_news("Promise broken", "%s feels let down: you said they would play %d of %d matches." % [p.name, PROMISE_PLAY, PROMISE_SPAN])


## News when a player becomes unhappy, or wants to leave.
static func _tell(s: Season, p: CricketPlayer, before: float) -> void:
	var now := of(s, p)
	if before >= UNHAPPY and now < UNHAPPY:
		s.add_news("%s is unhappy" % p.name, "%s Talk to them from the Squad screen." % reason(s, p))
	elif before >= WANTS_OUT and now < WANTS_OUT:
		s.listed[p] = true
		s.add_news("%s wants to leave" % p.name, "They have asked to go on the transfer list. Win them round, or sell.")
		GameLog.event("wants_out", {"player": p.name})


## Why the manager can't talk to a player now, or "".
static func talk_blocker(s: Season, p: CricketPlayer) -> String:
	var last: int = s.talked.get(p, -99)
	if s.day - last < TALK_GAP:
		return "You spoke recently: try again in %d days" % (TALK_GAP - (s.day - last))
	return ""


## A private word. Returns how it went.
static func talk(s: Season, p: CricketPlayer, what: String) -> String:
	var why := talk_blocker(s, p)
	if why != "":
		return why
	s.talked[p] = s.day
	var doing_well: bool = s.form[p] >= 58.0
	var doing_badly: bool = s.form[p] <= 46.0
	var tough := p.a("composure") >= 12.0
	var missing: bool = s.missed.get(p, 0) >= 2
	var amount := 0.0
	var reply := ""
	match what:
		"Praise":
			amount = 6.0 if doing_well else (2.0 if not doing_badly else -2.0)
			reply = "is delighted you've noticed" if doing_well else ("appreciates it" if not doing_badly else "knows they haven't earned it")
		"Criticise":
			if doing_well:
				amount = -9.0
				reply = "thinks that's unfair, given how they're playing"
			elif tough:
				amount = -1.0
				s.form[p] = minf(s.form[p] + 7.0, 100.0)
				reply = "takes it on the chin and promises more"
			else:
				amount = -8.0
				reply = "takes it badly"
		"Promise games":
			amount = 13.0
			s.promises[p] = {"played": 0, "left": PROMISE_SPAN}
			reply = "will hold you to it"
		"Explain":
			amount = (7.0 if tough else 3.0) if missing else 0.5
			reply = ("understands, and will wait for a chance" if tough else "listens, but wants to play") if missing else "wonders why you brought it up"
	change(s, p, amount)
	GameLog.event("talk", {"player": p.name, "what": what, "change": amount, "morale": roundi(of(s, p))})
	return "%s %s." % [p.name, reply]


## A team talk to the XI. stage: "before", "break" or "after"; edge: how the match stands from
## the club's side, -1 (well behind, or big underdogs) to 1. During a match it moves
## confidence, afterwards morale. Returns how it went down.
static func team_talk(s: Season, e: MatchEngine, stage: String, tone: String, edge: float) -> String:
	var total := 0.0
	var best: CricketPlayer = null
	var worst: CricketPlayer = null
	var most := -INF
	var least := INF
	for p: CricketPlayer in s.club.players:
		var v := _reaction(p, tone, edge)
		if v > 0.0:
			v *= captain_factor(s)
		total += v
		if v > most:
			most = v
			best = p
		if v < least:
			least = v
			worst = p
		if stage == "after":
			change(s, p, v * 0.6)
		elif e.states.has(p):
			e.states[p].confidence = clampf(e.states[p].confidence + v, 0.0, 100.0)
	var mean := total / maxf(s.club.players.size(), 1.0)
	GameLog.event("team_talk", {"stage": stage, "tone": tone, "edge": snappedf(edge, 0.01), "effect": snappedf(mean, 0.1)})
	var mood := "The team loved it" if mean >= 4.5 else ("It went down well" if mean >= 1.5 else ("Not much of a reaction" if mean > -1.0 else "That went down badly"))
	var detail := ""
	if most >= 5.0:
		detail += " %s looks fired up." % best.surname()
	if least <= -3.0:
		detail += " %s didn't like it." % worst.surname()
	return "%s.%s" % [mood, detail]


static func _reaction(p: CricketPlayer, tone: String, edge: float) -> float:
	var composure := p.a("composure") - 10.0
	var fire := p.a("aggression") - 10.0
	match tone:
		"Fire them up":
			return 2.0 + fire * 0.8
		"No pressure":
			return 2.5 - edge * 4.0
		"Demand a win":
			return 1.0 + edge * 5.0 + composure * 0.3
		"Stay calm":
			return 2.5
		"Praise the effort", "Well played":
			return 1.0 + edge * 6.0
		"Demand more", "Not good enough":
			return -1.0 - edge * 5.0 + composure * 0.8
		"Keep it going":
			return 1.5 + edge * 2.5
		"Heads up":
			return 2.5 - edge * 2.5
	return 0.0


## How much the club are favourites, -1 to 1: the two XIs and who's at home.
static func match_edge(s: Season, f: Dictionary) -> float:
	var gap := s._xi_strength(s.club) - s._xi_strength(s.opponent(f))
	return clampf(gap / 12.0 + (0.15 if f.home == s.club else -0.15), -1.0, 1.0)


## How good a first innings was for the club, -1 to 1, judged against par for the format.
static func break_edge(e: MatchEngine, club: CricketTeam) -> float:
	var first: Innings = e.main_innings()[0]
	var par := e.format.par_rate * e.format.overs * 1.13 + (8.0 if e.pitch == "flat" else 0.0)
	var edge := clampf((first.runs - par) / (par * 0.25), -1.0, 1.0)
	return edge if first.batting_team == club else -edge


## How the match ended for the club, -1 (thrashed) to 1 (thrashed them).
static func result_edge(e: MatchEngine, club: CricketTeam) -> float:
	var main := e.main_innings()
	var margin: float = float(main[0].runs - main[1].runs)
	if main[1].runs >= main[1].target:
		margin = -(main[1].max_wickets - main[1].wickets) * 6.0
	var size := clampf(0.3 + absf(margin) / 60.0, 0.3, 1.0)
	if e.winner == null:
		return 0.0
	return size if e.winner == club else -size
