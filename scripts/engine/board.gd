class_name Board
extends RefCounted
## What the board wants and how much it trusts you (Season.board: {expected, confidence,
## warned}). It expects a finish in line with the squad's strength. Results move its
## confidence all season, and the final table moves it most. If it's below SACK_AT when the
## season ends you lose your job and pick from the clubs that will have you.

const START := 60.0
const WARN_AT := 35.0
const SACK_AT := 25.0
const OFFERS := 3


## A new job or a new season: what the board expects now.
static func setup(s: Season, confidence := START) -> void:
	var ranked := s.teams.duplicate()
	ranked.sort_custom(func(a, b): return s._xi_strength(a) > s._xi_strength(b))
	s.board = {"expected": ranked.find(s.club) + 1, "confidence": confidence, "warned": false}


static func text(confidence: float) -> String:
	if confidence >= 80.0:
		return "Delighted"
	if confidence >= 60.0:
		return "Happy"
	if confidence >= 45.0:
		return "Content"
	return "Concerned" if confidence >= SACK_AT else "Ready to act"


static func after_match(s: Season, f: Dictionary, winner: CricketTeam) -> void:
	if not s.involves(f, s.club) or s.board.is_empty():
		return
	# Beating a side you shouldn't counts for more; losing to one you should beat hurts.
	var edge := Morale.match_edge(s, f)
	var change := 0.0
	if winner == s.club:
		change = 3.0 - edge * 1.5
	elif winner != null:
		change = -3.0 - edge * 1.5
	if s.balance[s.club] < 0.0:
		change -= 2.0
	move(s, change)


static func move(s: Season, amount: float) -> void:
	s.board.confidence = clampf(s.board.confidence + amount, 0.0, 100.0)
	if s.board.confidence < WARN_AT and not s.board.warned:
		s.board.warned = true
		s.add_news("The board are worried", "They expected %s place and you're %s. Results need to improve by the end of the season." % [
			Season.ordinal(s.board.expected), Season.ordinal(s.position(s.club))])


## The end-of-season verdict, from where the club finished. Returns true if you keep the job.
static func season_verdict(s: Season, finish: int) -> bool:
	move(s, (s.board.expected - finish) * 6.0 + (20.0 if finish == 1 else 0.0))
	return s.board.confidence >= SACK_AT


## Clubs that would take on a sacked manager: from the bottom half of the table.
static func job_offers(s: Season, standings: Array) -> Array:
	var out: Array = standings.filter(func(t): return t != s.club)
	out.reverse()
	return out.slice(0, OFFERS)
