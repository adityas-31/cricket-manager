class_name Tendencies
extends RefCounted
## What makes players different beyond their ratings: the areas a batter likes to score in,
## the delivery they punish and the one that troubles them, and the mix a bowler bowls.
##
## The match data we import has no shot directions or lengths, so these are invented: worked
## out from the player's id and attributes, the same every time. A player in teams.json can
## have their own instead: "tendencies": {"zones": {"Midwicket": 1.8}, "strong": "Short",
## "weak": "Yorker", "mix": {"Yorker": 2.0}} (zones and mix are multipliers, 1 = average).

const DELIVERIES := ["Yorker", "Full", "Good length", "Short", "Wide line"]
## The share of each delivery from an average seamer and spinner.
const PACE_MIX := {"Yorker": 0.1, "Full": 0.23, "Good length": 0.35, "Short": 0.2, "Wide line": 0.12}
const SPIN_MIX := {"Yorker": 0.04, "Full": 0.3, "Good length": 0.42, "Short": 0.1, "Wide line": 0.14}
## Where shots go for an average batter: along the ground or over the infield, and for big hits.
const ZONE_SHARE := {"Straight": 0.224, "Cover": 0.229, "Point": 0.1, "Third man": 0.059,
	"Midwicket": 0.229, "Square leg": 0.1, "Fine leg": 0.059}
const BIG_HIT_SHARE := {"Straight": 0.3, "Cover": 0.14, "Point": 0.02, "Third man": 0.01,
	"Midwicket": 0.37, "Square leg": 0.13, "Fine leg": 0.03}
## How each delivery moves shots towards areas (multipliers; anything missing is 1).
const DELIVERY_ZONES := {
	"Yorker": {"Straight": 1.8, "Point": 0.5, "Square leg": 0.6},
	"Full": {"Straight": 1.5, "Cover": 1.3, "Point": 0.6, "Third man": 0.6},
	"Good length": {},
	"Short": {"Straight": 0.3, "Cover": 0.7, "Point": 1.5, "Third man": 1.4, "Square leg": 2.0, "Fine leg": 1.7},
	"Wide line": {"Cover": 1.6, "Point": 1.9, "Third man": 1.6, "Midwicket": 0.4, "Square leg": 0.3, "Fine leg": 0.3},
}
## What each delivery does to the outcome weights (see DeliveryModel.BASE).
const DELIVERY_W := {
	"Yorker": {"0": 1.1, "4": 0.75, "6": 0.5, "W": 1.0},
	"Full": {"0": 0.9, "4": 1.15, "6": 1.25, "W": 1.0},
	"Good length": {"0": 1.03, "4": 0.97, "6": 0.95, "W": 0.97},
	"Short": {"4": 1.05, "6": 1.25, "W": 1.05},
	"Wide line": {"0": 1.1, "1": 0.95, "6": 0.8, "W": 0.85},
}
## Getting the ball a batter hates, or the one they love.
const WEAK_W := {"0": 1.2, "4": 0.75, "6": 0.7, "W": 1.35}
const STRONG_W := {"0": 0.85, "4": 1.3, "6": 1.35, "W": 0.75}
## Bowling to a plan: how many more of that delivery come, and what a batter who sees it
## coming gains. Plans only pay against a weakness.
const PLAN_PULL := 4.0
const PREDICTABLE_W := {"4": 1.12, "6": 1.12}


## {"zones": {zone: multiplier}, "strong": delivery, "weak": delivery, "mix": {delivery:
## multiplier}} for a player, worked out once.
static func of(p: CricketPlayer) -> Dictionary:
	if not p.tendencies.is_empty():
		return p.tendencies
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([p.id, "tendencies"])
	var zones := {}
	for z in Fields.ZONES:
		zones[z] = exp(rng.randfn(0.0, 0.55))
	zones["Straight"] *= 1.0 + (p.a("technique") - 10.0) * 0.03
	zones["Midwicket"] *= 1.0 + (p.a("power") - 10.0) * 0.03
	# Big hitters like it in their arc; good techniques keep the yorker out.
	var strong_odds := {"Yorker": 0.2, "Full": 1.0, "Good length": 0.5, "Short": 1.0, "Wide line": 0.8}
	var weak_odds := {"Yorker": 1.0, "Full": 0.4, "Good length": 0.8, "Short": 1.0, "Wide line": 0.8}
	if p.a("power") >= 13.0:
		strong_odds["Full"] = 1.8
	if p.a("technique") >= 13.0:
		weak_odds["Yorker"] = 0.4
	var strong := _pick(rng, strong_odds)
	weak_odds.erase(strong)
	var mix := {}
	for d in DELIVERIES:
		mix[d] = exp(rng.randfn(0.0, 0.35))
	mix["Yorker"] *= 1.0 + (p.a("variation") - 10.0) * 0.08
	mix["Short"] *= 1.0 + (p.a("speed") - 10.0) * 0.04 if not p.is_spinner() else 1.0
	var out := {"zones": zones, "strong": strong, "weak": _pick(rng, weak_odds), "mix": mix}
	for key in ["zones", "mix"]:
		var given = p.given_tendencies.get(key, {})
		if typeof(given) == TYPE_DICTIONARY:
			for k in given:
				if out[key].has(k):
					out[key][k] = maxf(float(given[k]), 0.01)
	for key in ["strong", "weak"]:
		if p.given_tendencies.get(key, "") in DELIVERIES:
			out[key] = p.given_tendencies[key]
	p.tendencies = out
	return out


## The delivery the bowler sends down. plan: a delivery to aim for ("" = their own mix);
## accurate bowlers hit it more often. pull: extra weight per delivery from a touchline message.
static func delivery(rng: RandomNumberGenerator, bowler: CricketPlayer, plan := "", pull := {}) -> String:
	var base := SPIN_MIX if bowler.is_spinner() else PACE_MIX
	var mix: Dictionary = of(bowler).mix
	var w := {}
	for d in DELIVERIES:
		w[d] = base[d] * mix[d] * pull.get(d, 1.0)
	if plan != "":
		w[plan] = maxf(w[plan], 0.12) * PLAN_PULL * (0.4 + bowler.a("accuracy") * 0.06)
	return _pick(rng, w)


## Multipliers on the outcome weights for this delivery to this batter.
static func outcome_weights(batter: CricketPlayer, kind: String, planned: bool) -> Dictionary:
	var out := {"0": 1.0, "1": 1.0, "2": 1.0, "3": 1.0, "4": 1.0, "6": 1.0, "W": 1.0}
	var parts: Array = [DELIVERY_W[kind]]
	var t := of(batter)
	if t.weak == kind:
		parts.append(WEAK_W)
	elif t.strong == kind:
		parts.append(STRONG_W)
	if planned:
		parts.append(PREDICTABLE_W)
	for part in parts:
		for k in part:
			out[k] *= part[k]
	return out


## How likely each area is for a shot: the batter's habits and the delivery.
static func zone_weights(batter: CricketPlayer, kind: String, big_hit := false) -> Dictionary:
	var base := BIG_HIT_SHARE if big_hit else ZONE_SHARE
	var habits: Dictionary = of(batter).zones
	var shift: Dictionary = DELIVERY_ZONES.get(kind, {})
	var out := {}
	for z in base:
		out[z] = base[z] * habits[z] * shift.get(z, 1.0)
	return out


## A direction for a shot, in degrees (positive = off side).
static func shot_angle(rng: RandomNumberGenerator, batter: CricketPlayer, kind: String, big_hit: bool) -> float:
	return Fields.angle_in(_pick(rng, zone_weights(batter, kind, big_hit)), rng)


## The batter's areas, most productive first.
static func favourite_zones(p: CricketPlayer, n := 2) -> Array:
	var w := zone_weights(p, "Good length")
	var names := w.keys()
	names.sort_custom(func(a, b): return w[a] > w[b])
	return names.slice(0, n)


static func batting_text(p: CricketPlayer) -> String:
	var t := of(p)
	return "Scores through %s. Punishes %s, troubled by %s." % [
		" and ".join(favourite_zones(p).map(func(z): return z.to_lower())), ball_name(t.strong), ball_name(t.weak)]


static func bowling_text(p: CricketPlayer) -> String:
	var base := SPIN_MIX if p.is_spinner() else PACE_MIX
	var mix: Dictionary = of(p).mix
	var best := ""
	var most := 0.0
	for d in DELIVERIES:
		if mix[d] > most:
			most = mix[d]
			best = d
	var total := 0.0
	for d in DELIVERIES:
		total += base[d] * mix[d]
	return "Bowls %s more than most (%d%% of the time)." % [ball_name(best), roundi(100.0 * base[best] * most / total)]


static func ball_name(kind: String) -> String:
	return {"Yorker": "yorkers", "Full": "full balls", "Good length": "good-length balls", "Short": "short balls",
		"Wide line": "a wide line"}[kind]


static func _pick(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0.0
	for k in weights:
		total += weights[k]
	var r := rng.randf() * total
	var last := ""
	for k in weights:
		last = k
		r -= weights[k]
		if r <= 0.0:
			break
	return last
