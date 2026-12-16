class_name Auction
extends RefCounted
## The player auction between seasons, IPL style. Season.auction holds the state; these
## functions run it.
##
## 1. open(): AI clubs release their weakest and most overpaid players, and everyone out of
##    contract joins the pool. The manager's stage is "retention": release players, or re-sign
##    their own expiring ones before anyone else can bid.
## 2. start(): the best of the pool go under the hammer one lot at a time (marquee players
##    first, then by role). A winning bid is the player's yearly salary, paid out of the
##    club's purse: its wage budget less its wage bill. Contracts run demand_years().
## 3. Each lot opens at a base price. AI clubs bid up to what the player is worth to them
##    (fair salary, squad needs, star appeal, some opinion of their own), keeping enough back
##    to fill their squad. The manager bids one step at a time or sets a maximum to bid up to,
##    and can pass. Nobody bids: unsold, still a free agent to sign later.
## 4. finish(): short squads are topped up from free agency and the season can begin.

const MARQUEE := 8  # the strongest players go first
## AI clubs release down to this many players before the auction, and aim to be at
## AI_TARGET after it; nobody bids once a squad holds SQUAD_FULL.
const AI_KEEP := 15
const AI_TARGET := 18
const SQUAD_FULL := 21
const MIN_SQUAD := 16
## Base price slabs: a lot opens at the highest slab below half the player's fair salary.
const SLABS := [20000, 30000, 50000, 75000, 100000, 150000, 200000, 300000]
## Released if paid this many times their fair salary (AI clubs).
const OVERPAID := 1.6
const ROLE_ORDER := ["Marquee", "Batters", "Wicketkeepers", "All-rounders", "Fast bowlers", "Spinners"]


## The club's money left for salaries this season.
static func purse(s: Season, t: CricketTeam) -> int:
	return int(s.wage_budget[t]) - Transfers.wage_bill(t, s)


static func base_price(s: Season, p: CricketPlayer) -> int:
	var half := Transfers.wage_demand(p, s) * 0.5
	var base: int = SLABS[0]
	for slab: int in SLABS:
		if slab <= half:
			base = slab
	return base


static func increment(price: int) -> int:
	if price < 100000:
		return 5000
	return 10000 if price < 300000 else 20000


static func set_of(p: CricketPlayer) -> String:
	if p.is_keeper():
		return "Wicketkeepers"
	if p.role == CricketPlayer.Role.ALL_ROUNDER:
		return "All-rounders"
	if Selection.is_bowling_option(p):
		return "Spinners" if p.is_spinner() else "Fast bowlers"
	return "Batters"


## Before the auction: AI releases, the pool, and the manager's retention stage. expired:
## the club's players whose contracts just ran out (they can be retained).
static func open(s: Season, expired: Array) -> void:
	var released := []
	for t: CricketTeam in s.teams:
		if t == s.club:
			continue
		var ranked := t.squad.duplicate()
		ranked.sort_custom(func(a, b): return Transfers.ability(a) < Transfers.ability(b))
		for p: CricketPlayer in ranked:
			var overpaid: bool = s.contracts[p].wage > Transfers.wage_demand(p, s) * OVERPAID
			if t.squad.size() > AI_KEEP or (overpaid and t.squad.size() > Transfers.SQUAD_MIN):
				_release(s, t, p)
				released.append(p)
	s.auction = {"stage": "retention", "lots": [], "index": 0, "results": [], "lot": {},
		"expired": expired.filter(func(p): return p in s.free_agents), "released": released.size()}
	s.phase = "auction"
	s.reports_left = Scouting.AUCTION_REPORTS
	s.add_news("The auction", "%d players are in the pool, %d of them released by other clubs. Before bidding starts you can release players or re-sign your own whose contracts have run out. Purse: %s." % [
		s.free_agents.size(), released.size(), Transfers.money(purse(s, s.club))])
	GameLog.event("auction_open", {"pool": s.free_agents.size(), "released": released.size(), "purse": purse(s, s.club)})


static func _release(s: Season, t: CricketTeam, p: CricketPlayer) -> void:
	s.knowledge[p] = Scouting.known(s, p)
	t.squad.erase(p)
	t.players.erase(p)
	t.bat_roles.erase(p)
	t.bowl_roles.erase(p)
	s.contracts.erase(p)
	s.listed.erase(p)
	s.free_agents.append(p)


## The manager releases a player into the pool (retention stage only).
static func release(s: Season, p: CricketPlayer) -> String:
	if s.auction.get("stage", "") != "retention":
		return "Releases are only before the auction starts"
	if not p in s.club.squad:
		return "%s isn't one of yours" % p.name
	if s.club.squad.size() <= CricketTeam.XI_SIZE:
		return "You need at least %d players" % CricketTeam.XI_SIZE
	_release(s, s.club, p)
	s.add_news("%s released" % p.name, "%s goes into the auction pool." % p.name)
	GameLog.event("auction_release", {"player": p.name})
	return ""


## The manager re-signs one of their own expiring players at their asking salary.
static func retain(s: Season, p: CricketPlayer) -> String:
	if s.auction.get("stage", "") != "retention" or not p in s.auction.expired:
		return "Only your own expiring players can be retained, before the auction"
	var wage := Transfers.wage_demand(p, s)
	var why := _cannot_afford(s, s.club, p, wage)
	if why != "":
		return why
	s.auction.expired.erase(p)
	Transfers.complete(p, s.club, 0, wage, Transfers.demand_years(p), s)
	GameLog.event("auction_retain", {"player": p.name, "wage": wage})
	return ""


static func _cannot_afford(s: Season, t: CricketTeam, p: CricketPlayer, price: int) -> String:
	if t.squad.size() >= Transfers.SQUAD_MAX:
		return "The squad is full (%d)" % Transfers.SQUAD_MAX
	if not s.overseas_room(t.squad, p):
		return "No overseas places left (%d)" % s.overseas_squad
	if price > purse(s, t):
		return "Not enough in the purse (%s left)" % Transfers.money(purse(s, t))
	return ""


## Ends the retention stage: picks the lots and opens the first.
static func start(s: Season) -> void:
	var a: Dictionary = s.auction
	var open_places := 0
	for t: CricketTeam in s.teams:
		open_places += maxi(SQUAD_FULL - t.squad.size(), 0)
	var pool := s.free_agents.duplicate()
	pool.sort_custom(func(x, y): return Transfers.ability(x) > Transfers.ability(y))
	pool = pool.slice(0, mini(pool.size(), open_places + 10))
	var lots := pool.slice(0, MARQUEE)
	for group in ROLE_ORDER.slice(1):
		lots.append_array(pool.slice(MARQUEE).filter(func(p): return set_of(p) == group))
	a.lots = lots
	a.index = 0
	a.stage = "live"
	GameLog.event("auction_start", {"lots": lots.size(), "purse": purse(s, s.club)})
	_open_lot(s)


## Reopens the lot that was under the hammer when the game was saved.
static func resume(s: Season) -> void:
	if s.auction.get("stage", "") == "live":
		_open_lot(s)


## The lot under the hammer: {player, set, base, price, bidder, max (AI club -> top bid),
## club_max (the manager's standing maximum, 0 = none), club_out, waiting, history}.
static func lot(s: Season) -> Dictionary:
	return s.auction.get("lot", {})


static func _open_lot(s: Season) -> void:
	var a: Dictionary = s.auction
	if a.index >= a.lots.size():
		a.lot = {}
		a.stage = "done"
		return
	var p: CricketPlayer = a.lots[a.index]
	var maxes := {}
	for t: CricketTeam in s.teams:
		if t != s.club:
			maxes[t] = ai_max(s, t, p)
	a.lot = {"player": p, "set": "Marquee" if a.index < MARQUEE else set_of(p), "base": base_price(s, p),
		"price": 0, "bidder": null, "max": maxes, "club_max": 0, "club_out": false, "waiting": false, "history": []}
	_run(s)


## The price the next bid has to be.
static func next_price(l: Dictionary) -> int:
	return l.base if l.bidder == null else l.price + increment(l.price)


## Why the manager can't bid the next price, or "".
static func club_blocker(s: Season) -> String:
	var l := lot(s)
	if l.is_empty():
		return "No lot"
	if l.bidder == s.club:
		return "You hold the bid"
	return _cannot_afford(s, s.club, l.player, next_price(l))


## The manager bids the next price, or sets a maximum to bid up to (max_price > 0).
static func club_bid(s: Season, max_price := 0) -> String:
	var l := lot(s)
	var why := club_blocker(s)
	if why != "" and not (why == "You hold the bid" and max_price > 0):
		return why
	if max_price > 0:
		l.club_max = mini(max_price, purse(s, s.club))
	if l.bidder != s.club:
		_bid(l, s.club, next_price(l))
	l.waiting = false
	_run(s)
	return ""


## The manager drops out of this lot; the AI clubs settle it and the next lot opens.
static func club_pass(s: Season) -> void:
	var l := lot(s)
	if l.is_empty():
		return
	l.club_out = true
	l.waiting = false
	_run(s)


## The manager sits out the rest: every remaining lot is settled by the AI clubs.
static func sim_rest(s: Season) -> void:
	var guard := 0
	while s.auction.stage == "live" and guard < 2000:
		guard += 1
		club_pass(s)


static func _bid(l: Dictionary, t: CricketTeam, price: int) -> void:
	l.price = price
	l.bidder = t
	l.history.append([t, price])


## Bidding until the manager has a decision to make or the lot is settled (then the next
## lot opens and runs too).
static func _run(s: Season) -> void:
	var guard := 0
	while s.auction.stage == "live" and guard < 20000:
		guard += 1
		var l := lot(s)
		var np := next_price(l)
		var club_in: bool = not l.club_out and l.bidder != s.club and _cannot_afford(s, s.club, l.player, np) == ""
		# A standing maximum bids for the manager without asking.
		if club_in and l.club_max >= np:
			_bid(l, s.club, np)
			continue
		var bidders := _ai_bidders(s, l, np)
		if bidders.is_empty():
			if club_in and l.club_max == 0:
				l.waiting = true  # the manager can still bid, or pass to close it
				return
			_settle(s)
			continue
		var total := 0
		for t in bidders:
			total += l.max[t] - np + 1
		var roll := s.rng.randi_range(0, total - 1)
		var pick: CricketTeam = bidders[0]
		for t in bidders:
			roll -= l.max[t] - np + 1
			if roll < 0:
				pick = t
				break
		_bid(l, pick, np)
		if not l.club_out and l.club_max < next_price(l) and _cannot_afford(s, s.club, l.player, next_price(l)) == "":
			l.waiting = true
			return


static func _ai_bidders(s: Season, l: Dictionary, price: int) -> Array:
	return l.max.keys().filter(func(t): return t != l.bidder and l.max[t] >= price and _cannot_afford(s, t, l.player, price) == "")


static func _settle(s: Season) -> void:
	var a: Dictionary = s.auction
	var l := lot(s)
	var p: CricketPlayer = l.player
	var buyer: CricketTeam = l.bidder
	if buyer:
		Transfers.complete(p, buyer, 0, l.price, Transfers.demand_years(p), s)
	a.results.append({"player": p, "team": buyer, "price": l.price if buyer else 0, "base": l.base})
	if buyer == s.club:
		GameLog.event("auction_buy", {"player": p.name, "price": l.price, "base": l.base, "bids": l.history.size()})
	a.index += 1
	_open_lot(s)


## What a player is worth to an AI club this auction, capped by what it can spend while
## keeping enough back to reach MIN_SQUAD. 0 if it can't or won't bid.
static func ai_max(s: Season, t: CricketTeam, p: CricketPlayer) -> int:
	if t.squad.size() >= SQUAD_FULL or not s.overseas_room(t.squad, p):
		return 0
	var size := t.squad.size()
	var need := 1.3 if size < MIN_SQUAD else (1.0 if size < AI_TARGET else 0.6)
	var keepers := t.squad.filter(func(x): return x.is_keeper()).size()
	var bowlers := t.squad.filter(func(x): return Selection.is_bowling_option(x)).size()
	if p.is_keeper() and keepers < 2:
		need *= 1.4
	elif Selection.is_bowling_option(p) and bowlers < 8:
		need *= 1.25
	elif not Selection.is_bowling_option(p) and size - bowlers < 8:
		need *= 1.15
	var r := RandomNumberGenerator.new()
	r.seed = hash([p.id, t.name, s.year])
	var star := 1.0 + maxf(Transfers.ability(p) - 14.0, 0.0) * 0.2
	var worth := Transfers.wage_demand(p, s) * need * star * r.randf_range(0.75, 1.35)
	var reserve := maxi(MIN_SQUAD - size - 1, 0) * SLABS[0]
	var cap := purse(s, t) - reserve
	var top := mini(int(worth), cap)
	return top if top >= base_price(s, p) else 0


## After the last lot: short squads are filled from free agency, and the season can start.
static func finish(s: Season) -> void:
	var a: Dictionary = s.auction
	var bought: Array = a.results.filter(func(r): return r.team == s.club)
	var sold: Array = a.results.filter(func(r): return r.team != null)
	var top: Array = sold.duplicate()
	top.sort_custom(func(x, y): return x.price > y.price)
	var lines := top.slice(0, 3).map(func(r): return "%s to %s for %s" % [r.player.name, r.team.short_name, Transfers.money(r.price)])
	s.add_news("Auction over", "%d of %d players sold. Top buys: %s. You bought %s." % [sold.size(), a.results.size(),
		", ".join(lines), ", ".join(bought.map(func(r): return "%s (%s)" % [r.player.name, Transfers.money(r.price)])) if not bought.is_empty() else "nobody"])
	GameLog.event("auction_end", {"sold": sold.size(), "lots": a.results.size(), "bought": bought.map(func(r): return r.player.name),
		"spent": bought.reduce(func(acc, r): return acc + r.price, 0), "purse_left": purse(s, s.club)})
	a.stage = "closed"
	s.phase = ""
	s.finish_preseason()
