class_name Commentary
extends RefCounted
## Turns a delivery event from MatchEngine into a line of ball-by-ball commentary.

const WIDE := ["wide, sprays it down the leg side", "wide, too far outside off", "wide, the umpire stretches the arms out"]
## What kind of ball it was, said on some deliveries so the pattern shows.
const BALL := {"Yorker": ["yorker, ", "right in the blockhole, "], "Full": ["pitched up, ", "full, "],
	"Good length": ["on a length, "], "Short": ["short, ", "banged in short, "], "Wide line": ["wide of off stump, ", "dragged wide, "]}
const DOT_TO := {"Yorker": ["dug out, no run", "jammed back to the bowler", "squeezed out, good ball"], "Short": ["ducks under it", "fended off, no run", "swings and misses", "sways out of the way"],
	"Wide line": ["left alone outside off", "reaches and misses", "carved straight to the fielder"], "Full": ["driven straight to the fielder", "defended back down the pitch", "hits it hard, but picks out the man"]}
const DOT := ["defended back down the pitch", "beaten outside off!", "pushed to the fielder, no run", "left alone outside off",
	"tucked to the infield, no run", "straight bat, nothing doing", "pats it back", "looks for a gap and can't find one", "past the edge, so close!"]
const SINGLE := ["worked %s for a single", "dabbed %s, quick single", "pushed %s and they run one", "eased %s for one", "knocked %s, rotates the strike", "drops it %s and calls early"]
const TWO := ["placed %s, they come back for two", "two, driven %s and well run", "into space %s, hard running makes it two", "misfield %s and they steal a second"]
const THREE := ["three, chased down %s just inside the rope"]
const FOUR := ["FOUR! Cracked %s", "FOUR! Glorious timing, %s", "FOUR! Finds the gap %s", "FOUR! Races away %s", "FOUR! No need to run, %s", "FOUR! Bisects the fielders %s", "FOUR! Punished %s"]
const SIX := ["SIX! Launched %s", "SIX! That's huge, %s", "SIX! Clears the rope %s", "SIX! Into the crowd %s", "SIX! Right out of the middle, %s", "SIX! That's out of the ground, %s"]


static func describe(e: Dictionary, rng: RandomNumberGenerator) -> String:
	var lead := "%s to %s, " % [e.bowler.surname(), e.batter.surname()]
	if e.free_hit:
		lead = "Free hit. " + lead
	if e.get("delivery", "") != "" and (not e.wicket.is_empty() or e.delivery != "Good length"):
		lead += _pick(rng, BALL[e.delivery])
	var text: String
	if e.extra == "wd":
		text = _pick(rng, WIDE)
	elif not e.wicket.is_empty():
		text = _wicket(e)
	elif e.dropped != null:
		text = "DROPPED! %s puts down the chance. %s" % [e.dropped.surname(), _runs_text(e, rng)]
	elif e.missed_stumping:
		text = "missed stumping! The keeper can't gather"
	else:
		text = _runs_text(e, rng)
	if e.extra == "nb":
		text = "NO BALL! " + text + ". Free hit to come"
	return lead + text + _review_text(e) + moment(e)


## What the ball meant, when it meant something: milestones, hat-tricks, partnerships, the
## chase coming down to the wire. "" for an ordinary ball.
static func moment(e: Dictionary) -> String:
	var out := ""
	var b: Dictionary = e.get("batter_after", {})
	if not b.is_empty() and e.wicket.is_empty():
		var before: int = b.runs - e.runs
		if before < 100 and b.runs >= 100:
			out += " A HUNDRED for %s, off %d balls!" % [e.batter.surname(), b.balls]
		elif before < 50 and b.runs >= 50:
			out += " Fifty for %s, off %d balls." % [e.batter.surname(), b.balls]
	var w: Dictionary = e.get("bowler_after", {})
	if not e.wicket.is_empty() and e.wicket.kind != "run out" and not w.is_empty():
		if e.get("in_a_row", 0) == 3:
			out += " It's a HAT-TRICK for %s!" % e.bowler.surname()
		elif e.get("in_a_row", 0) == 2:
			out += " Two in two: %s is on a hat-trick." % e.bowler.surname()
		elif w.wickets == 5:
			out += " Five wickets for %s!" % e.bowler.surname()
	var stand: int = e.get("stand", 0)
	if e.wicket.is_empty() and stand >= 50 and stand / 50 > (stand - e.runs) / 50:
		out += " That brings up the %d partnership." % (stand / 50 * 50)
	var need: int = e.get("need", 0)
	var left: int = e.get("balls_left", 99)
	if need > 0 and left > 0 and left <= 12 and need <= left * 3 and (left <= 6 or left == 12):
		out += " %d needed off %d." % [need, left]
	return out


## The umpire's call and, if there was one, the review.
static func _review_text(e: Dictionary) -> String:
	var appeal: Dictionary = e.get("appeal", {})
	if appeal.is_empty():
		return ""
	var review: Dictionary = e.get("review", {})
	if review.is_empty():
		return "" if appeal.given_out else ". Big shout for %s, given not out" % appeal.kind
	var who: String = review.team.short_name
	var call := "given out %s" % appeal.kind if appeal.given_out else "not out %s" % appeal.kind
	if review.overturned:
		var now := "NOT OUT, the decision is overturned" if appeal.given_out else "OUT, the decision is overturned"
		return ". Originally %s; %s review and ball-tracking says %s" % [call, who, now]
	return ". %s review the %s call, but it stands (%d review%s left)" % [who, appeal.kind, review.left, "" if review.left == 1 else "s"]


static func _runs_text(e: Dictionary, rng: RandomNumberGenerator) -> String:
	var region: String = e.region
	match e.get("fielded", ""):
		"cut off":
			return "hit hard %s, but the boundary rider cuts it off. %s" % [region, _plural_runs(e.runs)]
		"stopped":
			return "drilled %s, superb stop in the ring, no run" % region
		"gap":
			return "finds the gap %s, %s" % [region, "and it races away for FOUR" if e.runs == 4 else "they come back for two"]
	match int(e.runs):
		0:
			return _pick(rng, DOT_TO.get(e.get("delivery", ""), DOT))
		1:
			return _pick(rng, SINGLE) % region
		2:
			return _pick(rng, TWO) % region
		3:
			return _pick(rng, THREE) % region
		4:
			return _pick(rng, FOUR) % region
		6:
			return _pick(rng, SIX) % region
	return "%d runs" % e.runs


static func _plural_runs(n: int) -> String:
	return "%d run%s" % [n, "" if n == 1 else "s"]


static func _wicket(e: Dictionary) -> String:
	var out: Dictionary = e.out
	if e.get("fielded", "") == "rope catch":
		return "OUT! Launched %s, but %s takes it on the rope! %s %d (%d)" % [
			e.region.trim_prefix("over "), e.wicket.fielder.surname(), out.how_out, out.runs, out.balls]
	var line := "%s %d (%d)" % [out.how_out, out.runs, out.balls]
	var fielder: CricketPlayer = e.wicket.get("fielder")
	match e.wicket.kind:
		"bowled":
			return "OUT! Clean bowled, the stumps are rearranged. " + line
		"lbw":
			return "OUT! Trapped in front, given lbw. " + line
		"stumped":
			return "OUT! Down the track, beaten, and %s whips the bails off. %s" % [fielder.surname(), line]
		"run out":
			return "OUT! Run out, %s hits the stumps. %s" % [fielder.surname(), line]
	if fielder == e.bowler:
		return "OUT! Chipped back and caught by the bowler. " + line
	if fielder.is_keeper():
		return "OUT! Edged and taken behind. " + line
	return "OUT! Picks out %s %s. %s" % [fielder.surname(), e.region, line]


static func _pick(rng: RandomNumberGenerator, options: Array) -> String:
	return options[rng.randi_range(0, options.size() - 1)]
