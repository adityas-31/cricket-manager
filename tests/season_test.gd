extends SceneTree
## Plays a whole season headlessly (the club's matches simmed too), then checks the table,
## play-offs, champion and a save/load round-trip. Uses its own save file.
##
## Run: godot --headless --path . --script res://tests/season_test.gd

const SAVE := "user://test_career.json"

var _failures := 0


func _init() -> void:
	Season.custom_database = false
	Season.save_path = SAVE
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	var s := Season.new_career(0)
	var n := s.teams.size()
	var league_games := n * (n - 1)
	_check(s.fixtures.size() == league_games, "%d league fixtures scheduled (got %d)" % [league_games, s.fixtures.size()])
	_check(s.user_match_pending() or n % 2 == 1, "club plays on day one")
	if s.host_country != "":
		print("League: host %s, overseas %d in the XI, %d in the squad" % [s.host_country, s.overseas_xi, s.overseas_squad])
		_check(s.teams.all(func(t): return s.overseas_count(t.players) <= s.overseas_xi), "opening XIs keep the overseas limit")
	_test_transfers(s)
	_test_scouting_start(s)
	_test_morale(s)
	_test_staff(s)
	_test_impact(s)

	# Track who plays: injured players must never be picked, and the AI should rotate.
	var used := {}
	var injured_picks := 0
	var bad_xis := 0
	var injuries_seen := {}
	var engine_starts := func(f: Dictionary) -> MatchEngine:
		var e: MatchEngine = s.start_match(f)
		for t: CricketTeam in e.teams:
			if t.players.size() != 11 or not t.players.any(func(p): return p.is_keeper()):
				bad_xis += 1
			if s.overseas_xi > 0 and s.overseas_count(t.players) > s.overseas_xi:
				bad_xis += 1
			for p in t.players:
				used[p] = true
				if s.is_injured(p):
					injured_picks += 1
		return e
	var guard := 0
	while not s.is_over() and guard < 200:
		guard += 1
		for f in s.fixtures_on(s.day):
			if f.result.is_empty():
				var e: MatchEngine = engine_starts.call(f)
				while not e.finished:
					e.bowl_ball()
				s.record(f, e)
		for p in s.injuries:
			injuries_seen[p] = true
		if s.day == 30:
			var shown := s.club.squad.filter(func(p): return p.bowling_rating() >= 12 or p.batting_rating() >= 13)
			print("Day 30 condition: %s" % ", ".join(shown.map(func(p): return "%s %d%%" % [p.surname(), s.condition[p]])))
		if not s.advance() and not s.is_over():
			_check(false, "advance stalled on day %d" % s.day)
			break
	_check(injured_picks == 0, "no injured player was picked (%d were)" % injured_picks)
	_check(bad_xis == 0, "every XI had 11 players and a keeper (%d didn't)" % bad_xis)
	print("Players used: %d of %d in squads; injuries this season: %d" % [used.size(), s.stats.size(), injuries_seen.size()])
	_check(used.size() > n * 11, "clubs rotated beyond their first XI")
	_check(injuries_seen.size() > 0, "injuries happened")

	var rows := s.table()
	var points := 0
	for r in rows:
		points += r.pts
		print("%-24s P%2d W%2d L%2d T%d  %2d pts  NRR %+.3f  %s" % [r.team.name, r.p, r.w, r.l, r.t, r.pts, r.nrr, "".join(r.form.slice(-5))])
	_check(rows.all(func(r): return r.p == 2 * (n - 1)), "every team played %d league games" % (2 * (n - 1)))
	_check(points == league_games * 2, "points add up to 2 per league match (got %d)" % points)
	_check(n < 4 or s.fixtures.filter(func(f): return f.stage == "Semi-final").size() == 2, "two semi-finals")
	print("Club balance at season end: %s (wage bill %s a year)" % [Transfers.money(s.balance[s.club]),
		Transfers.money(Transfers.wage_bill(s.club, s))])
	_check(s.champion != null, "a champion was crowned")
	print("Champion: %s on %s" % [s.champion.name if s.champion else "none", s.date_text()])
	for key in ["runs", "wickets", "rating"]:
		var top: CricketPlayer = s.leaders(key, 1)[0]
		print("Top %s: %s (%s) runs %d, wkts %d, avg rating %.2f" % [key, top.name, s.team_of(top).short_name,
			s.stats[top].runs, s.stats[top].wickets, s.average_rating(top)])
	print("News items: %d, latest: %s" % [s.news.size(), s.news[-1].title])

	s.club.players.reverse()
	s.club.bat_roles[s.club.players[0]] = "Pinch Hitter"
	s.save()
	var loaded := Season.load_from(SAVE)
	_check(loaded != null, "save loads")
	if loaded:
		_check(loaded.day == s.day and loaded.champion.name == s.champion.name, "day and champion survive")
		var a := s.table().map(func(r): return [r.team.name, r.pts, snappedf(r.nrr, 0.001)])
		var b := loaded.table().map(func(r): return [r.team.name, r.pts, snappedf(r.nrr, 0.001)])
		_check(a == b, "table survives save/load")
		_check(loaded.club.players[0].id == s.club.players[0].id, "batting order survives")
		_check(Tactics.bat_role(loaded.club, loaded.club.players[0]) == "Pinch Hitter", "roles survive")
		var top: CricketPlayer = s.leaders("runs", 1)[0]
		var top_loaded: CricketPlayer = loaded.leaders("runs", 1)[0]
		_check(top.id == top_loaded.id and int(s.stats[top].runs) == int(loaded.stats[top_loaded].runs), "stats survive")
		var squads_a := s.teams.map(func(t): return t.squad.map(func(p): return p.id))
		var squads_b := loaded.teams.map(func(t): return t.squad.map(func(p): return p.id))
		_check(squads_a == squads_b, "squads (after transfers) survive")
		_check(is_equal_approx(loaded.balance[loaded.club], s.balance[s.club]), "balance survives")
		var someone: CricketPlayer = s.club.squad[0]
		_check(int(loaded.contracts[loaded.club.squad[0]].wage) == int(s.contracts[someone].wage), "contracts survive")

	_test_scouting_end(s)
	_test_next_season(s)
	_test_sacking()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("FAILURES: %d" % _failures if _failures else "ALL CHECKS PASSED")
	quit(1 if _failures else 0)


## Rolls into the next season, checks what changed, plays it out, and round-trips the save.
## The auction between seasons: retention, a manager's bid, saving mid-auction, the AI
## finishing it, and the season opening afterwards.
func _test_auction(s: Season) -> void:
	_check(s.phase == "auction" and s.auction.stage == "retention", "the auction opens between seasons")
	_check(not s.advance(), "the calendar waits for the auction")
	var club := s.club
	var weakest: CricketPlayer = club.squad.reduce(func(a, b): return a if Transfers.ability(a) < Transfers.ability(b) else b)
	if club.squad.size() > CricketTeam.XI_SIZE:
		var released := Auction.release(s, weakest)
		_check(released == "" and weakest in s.free_agents, "release into the pool: %s" % released)
	else:
		_check(Auction.release(s, weakest) != "", "can't release below an XI")
	for p in s.auction.expired.duplicate():
		Auction.retain(s, p)
	var purses := {}
	for t: CricketTeam in s.teams:
		purses[t] = Auction.purse(s, t)
	Auction.start(s)
	_check(s.auction.stage == "live" and not s.auction.lots.is_empty(), "lots drawn up (%d)" % s.auction.lots.size())
	var first: CricketPlayer = Auction.lot(s).player
	var why := Auction.club_bid(s, Auction.purse(s, club))
	_check(why == "" or why.begins_with("Not enough") or why.begins_with("No overseas") or why.begins_with("The squad"), "manager can bid: %s" % why)
	s.save()
	var reloaded := Season.load_from(SAVE)
	_check(reloaded.phase == "auction" and reloaded.auction.stage in ["live", "done"], "a save mid-auction loads back into it")
	Auction.sim_rest(s)
	_check(s.auction.stage == "done", "the AI clubs finish the auction")
	var results: Array = s.auction.results
	var sold: Array = results.filter(func(r): return r.team != null)
	_check(sold.size() > results.size() / 3, "most lots sell (%d of %d)" % [sold.size(), results.size()])
	_check(sold.all(func(r): return r.price >= r.base), "nobody buys below the base price")
	var overspent := s.teams.filter(func(t): return t != club and purses[t] >= 0 and Auction.purse(s, t) < 0)
	_check(overspent.is_empty(), "AI clubs stay within their purses")
	var won: Array = results.filter(func(r): return r.player == first)
	var top: Array = sold.duplicate()
	top.sort_custom(func(a, b): return a.price > b.price)
	print("Auction: %d of %d sold; first lot %s went to %s for %s; top: %s" % [sold.size(), results.size(), first.name,
		won[0].team.short_name if won[0].team else "nobody", Transfers.money(won[0].price),
		", ".join(top.slice(0, 4).map(func(r): return "%s %s %s" % [r.player.name, r.team.short_name, Transfers.money(r.price)]))])
	Auction.finish(s)
	_check(s.phase == "" and s.teams.all(func(t): return t.squad.size() >= Auction.MIN_SQUAD - 2), "season opens with full squads")


## Bad seasons cost you the job, and a new club starts you afresh.
func _test_sacking() -> void:
	var thin := Season.new_career(1)
	for p in thin.club.squad.slice(0, 12):
		thin.injuries[p] = thin.day + 20
	thin.start_match(thin.user_fixture_today())
	_check(thin.club.players.size() == 11 and thin.club.players.all(func(p): return not thin.is_injured(p)), "an injury crisis is covered from the academy")
	var real := Season.new_career(0).all_players().map(func(p): return p.name)
	var made_up := Season.new_career(0, true).all_players().map(func(p): return p.name)
	_check(made_up.size() == real.size() and made_up.all(func(n): return not n in real), "made-up names, nobody real")
	var s := Season.new_career(2)
	var old := s.club
	s.board.expected = 1
	s.board.confidence = 30.0
	_check(not Board.season_verdict(s, 9), "finishing ninth when they expected the title gets you sacked")
	s.phase = "jobs"
	s.jobs = Board.job_offers(s, s.teams.duplicate())
	_check(s.jobs.size() == Board.OFFERS and not old in s.jobs, "other clubs offer work")
	s.save()
	var loaded := Season.load_from(SAVE)
	_check(loaded.phase == "jobs" and loaded.jobs.size() == s.jobs.size() and not loaded.advance(), "out of work survives a save")
	s.take_job(s.jobs[0])
	_check(s.club != old and s.phase == "auction" and s.board.confidence == Board.START and s.staff.size() == Staff.ROLES.size(), "a fresh start at %s" % s.club.name)
	_check(Scouting.known(s, old.squad[0]) == 100.0, "you still know your old players")


func _test_next_season(s: Season) -> void:
	var ages := {}
	for p in s.all_players():
		ages[p] = p.age
	var first_year := s.year
	var balance_before: float = s.balance[s.club]
	s.board.confidence = 100.0  # sackings have their own test
	_check(s.start_next_season(), "next season starts")
	_check(s.year == first_year + 1 and s.day == 0 and not s.is_over() and not s.fixtures.is_empty(), "calendar rolled over")
	_check(s.history.size() == 1, "season recorded in history")
	var veteran: CricketPlayer = s.club.squad.filter(func(p): return not p.career.is_empty())[0]
	_check(veteran.career[0].year == first_year and veteran.career[0].apps > 0, "career figures kept (%s)" % [veteran.career[0]])
	_check(s.history[0].team.size() == 11, "team of the season picked")
	_check(s.records.size() == Records.TITLES.size(), "records set (%s)" % ", ".join(s.records.keys().map(func(k): return s.records[k].text)))
	print("Records: ", s.records.values().map(func(r): return r.text))
	var survivors := ages.keys().filter(func(p): return p in s.all_players())
	_check(survivors.all(func(p): return p.age == ages[p] + 1), "everyone aged a year")
	var fresh := s.all_players().filter(func(p): return not ages.has(p))
	var youth := fresh.filter(func(p): return s.team_of(p) != null)
	_check(youth.size() >= 1 and youth.all(func(p): return p.age <= 19 and not s.is_overseas(p)), "local youth intake arrived")
	var pool := s.free_agents.filter(func(p): return not ages.has(p))
	_check(pool.size() >= Season.POOL_SPARE and pool.any(func(p): return s.is_overseas(p)), "new players for the auction, some from overseas (%d)" % pool.size())
	_check(pool.all(func(p): return p.potential >= Transfers.ability(p) - 0.1), "nobody starts above their potential")
	_test_auction(s)
	_check(s.teams.all(func(t): return t.squad.size() >= 12 and t.squad.size() <= Transfers.SQUAD_MAX), "squads within limits")
	_check(s.overseas_squad <= 0 or s.teams.all(func(t): return s.overseas_count(t.squad) <= s.overseas_squad), "overseas squad limits kept")
	_check(s.teams.all(func(t): return t.players.size() == 11), "every club has an XI")
	_check(s.news.any(func(n): return n.title == "Year-end accounts"), "accounts settled (%s to %s)" % [Transfers.money(balance_before), Transfers.money(s.balance[s.club])])
	_check(s.teams.all(func(t): return t == s.club or s.balance[t] > 0.0), "other clubs stay solvent")
	var h: Dictionary = s.history[0]
	print("Season %d: champions %s, club %s, POTS %s, bat %s, ball %s, young %s" % [h.year, h.champion,
		Season.ordinal(h.club_finish), h.player_of_season, h.top_runs, h.top_wickets, h.young_player])
	print("Retired or released: %d players; free agents now %d; youth: %s" % [ages.size() - survivors.size() + s.free_agents.size(),
		s.free_agents.size(), ", ".join(youth.map(func(p): return "%s (%d)" % [p.name, p.age]))])
	print("Season %d starts %s; news: %s" % [s.year, s.date_text(), s.news.slice(-4).map(func(n): return n.title)])

	var guard := 0
	while not s.is_over() and guard < 200:
		guard += 1
		for f in s.fixtures_on(s.day):
			if f.result.is_empty():
				var e := s.start_match(f)
				while not e.finished:
					e.bowl_ball()
				s.record(f, e)
		if not s.advance() and not s.is_over():
			_check(false, "season 2 stalled on day %d" % s.day)
			break
	_check(s.champion != null, "season 2 finished with a champion")
	print("Season %d champion: %s" % [s.year, s.champion.name if s.champion else "none"])

	s.save()
	var loaded := Season.load_from(SAVE)
	_check(loaded != null and loaded.year == s.year and loaded.history.size() == 1, "season 2 save loads")
	if loaded:
		var p: CricketPlayer = s.club.squad[0]
		var q: CricketPlayer = loaded.club.squad[0]
		_check(q.id == p.id and q.age == p.age and is_equal_approx(q.a("technique"), p.a("technique")), "developed attributes and ages survive")
		_check(loaded.all_players().size() == s.all_players().size() and loaded.free_agents.size() == s.free_agents.size(), "free agents survive")


## Buy a player, sell one through an AI bid, renew a contract, and check the money moves.
func _test_transfers(s: Season) -> void:
	var club := s.club
	var start_balance: float = s.balance[club]
	var target: CricketPlayer = null
	for t: CricketTeam in s.teams:
		if t != club:
			var bench := t.reserves()
			bench.sort_custom(func(a, b): return Transfers.value(a, s) < Transfers.value(b, s))
			target = bench[0]
			break
	var seller := s.team_of(target)
	var ask := Transfers.asking_price(target, s)
	var low := Transfers.respond(target, int(ask * 0.5), s)
	var fair := Transfers.respond(target, ask, s)
	_check(low.result == "reject" and fair.result == "accept", "bids: half the asking price rejected, asking price accepted")
	var wage := Transfers.wage_demand(target, s, true)
	var blocker := Transfers.blockers(target, club, ask, wage, s)
	_check(blocker == "", "can afford a reserve (%s)" % blocker)
	Transfers.complete(target, club, ask, wage, Transfers.demand_years(target), s)
	_check(target in club.squad and not target in seller.squad, "player moved clubs")
	_check(is_equal_approx(s.balance[club], start_balance - ask), "fee paid")
	print("Bought %s from %s for %s (value %s, wage %s)" % [target.name, seller.short_name, Transfers.money(ask),
		Transfers.money(Transfers.value(target, s)), Transfers.money(wage)])

	var sold: CricketPlayer = club.reserves()[0]
	s.listed[sold] = true
	var buyer: CricketTeam = s.teams.filter(func(t): return t != club and t.squad.size() < Transfers.SQUAD_MAX)[0]
	var offer := {"player": sold, "from": buyer, "fee": Transfers.value(sold, s), "day": s.day, "status": "pending"}
	s.offers.append(offer)
	var err := Transfers.accept_offer(offer, s)
	_check(err == "" and sold in buyer.squad and not s.listed.has(sold), "AI bid accepted (%s)" % err)

	var renewed: CricketPlayer = club.players[0]
	err = Transfers.renew(renewed, s)
	_check(err == "" and Transfers.contract_years(renewed, s) >= 1, "contract renewed (%s)" % err)
	var tiny := Transfers.respond(club.players[0], 1, s)
	_check(tiny.result == "reject", "a £1 bid is rejected")


## One swap a side at the innings break, within the overseas limit, and the XI comes back after.
func _test_impact(s: Season) -> void:
	var f := s.user_fixture_today()
	var e := s.start_match(f)
	e.manager_team = s.club
	var xi := s.club.players.duplicate()
	_check(s.impact_rule and not e.can_impact(s.club), "no impact player before the break")
	while e.innings.size() == 1:
		e.bowl_ball()
		if not e.pending_review.is_empty():
			e.resolve_review(false)
	var rival := e.other(s.club)
	_check(e.impact_subs.has(rival), "the AI captain makes a swap")
	var swap := CaptainAI.impact(e, s.club)
	_check(not swap.is_empty() and e.bring_on(s.club, swap.out, swap.on) != "", "and so can the manager")
	_check(swap.on in s.club.players and s.club.players.size() == 11 and e.bring_on(s.club, s.club.players[0], e.bench[s.club][0]) == "", "once")
	_check(s.overseas_count(s.club.players) <= s.overseas_xi and s.overseas_count(rival.players) <= s.overseas_xi, "within the overseas limit")
	while not e.finished:
		e.bowl_ball()
		if not e.pending_review.is_empty():
			e.resolve_review(false)
	var ratings := MatchRatings.compute(e)
	_check(ratings.size() == 24 and ratings.has(swap.out) and ratings.has(swap.on), "both players get a rating")
	for t in e.impact_subs:
		t.players = e.impact_subs[t].xi
	_check(s.club.players == xi, "the XI is as it was")


## Better staff do more, hiring pays off the person they replace, and they survive a save.
func _test_staff(s: Season) -> void:
	_check(s.staff.size() == Staff.ROLES.size() and s.staff_market.size() == Staff.ROLES.size() * Staff.MARKET_PER_ROLE, "staff and a market to start with")
	var coach: Dictionary = s.staff_market.filter(func(m): return m.role == "Batting coach").reduce(func(a, b): return a if a.rating >= b.rating else b)
	coach.rating = 18
	var before := Staff.coaching(s, "Batting")
	var money: float = s.balance[s.club]
	var cost := Staff.payoff(s, "Batting coach")
	_check(Staff.hire(s, coach) == "" and s.staff["Batting coach"] == coach, "hired")
	_check(Staff.coaching(s, "Batting") > before and is_equal_approx(s.balance[s.club], money - cost), "better coaching, paid for")
	_check(Staff.hire(s, coach) != "", "can't hire the same person twice")
	s.save()
	var loaded := Season.load_from(SAVE)
	_check(int(loaded.staff["Batting coach"].rating) == 18 and loaded.staff_market.size() == s.staff_market.size(), "staff survive a save")


## Being left out hurts those who expect to play, promises are kept or broken, talks depend on
## the player and the moment, and it all survives a save.
func _test_morale(s: Season) -> void:
	var club := s.club
	var ranked := club.squad.duplicate()
	ranked.sort_custom(func(a, b): return Transfers.ability(a) > Transfers.ability(b))
	var star: CricketPlayer = ranked[0]
	var kid: CricketPlayer = ranked[-1]
	_check(Morale.expects_to_play(s, star) and not Morale.expects_to_play(s, kid), "stars expect to play, squad players don't")
	var e := s.start_match(s.user_fixture_today())
	var keep := [s.morale.duplicate(), s.missed.duplicate(), s.form.duplicate(), s.news.duplicate()]
	_check(Morale.talk(s, star, "Promise games").contains("hold you to it") and s.promises.has(star), "a promise is made")
	_check(Morale.talk(s, star, "Praise").begins_with("You spoke"), "one private talk at a time")
	for i in 4:  # four defeats without either of them
		Morale.after_match(s, e, {}, s.opponent(s.user_fixture_today()))
	_check(not s.promises.has(star) and s.news.any(func(n): return n.title == "Promise broken"), "a broken promise is noticed")
	var calm: CricketPlayer = club.players.reduce(func(a, b): return a if Morale.leadership(a) >= Morale.leadership(b) else b)
	Morale.appoint(s, calm)
	_check(Morale.captain_factor(s) > 1.0, "a good captain helps team talks (%.2f)" % Morale.captain_factor(s))
	_check(Morale.of(s, star) < Morale.of(s, kid) - 15.0, "the star minds more (%d v %d)" % [Morale.of(s, star), Morale.of(s, kid)])
	_check(Transfers.wage_demand(star, s) > Transfers.wage_demand(star, s, true) / 1.15, "unhappy players cost more to keep")
	var before := func(): return club.players.reduce(func(a, p): return a + e.states[p].confidence, 0.0)
	var c0: float = before.call()
	Morale.team_talk(s, e, "before", "Demand a win", 0.9)
	var c1: float = before.call()
	Morale.team_talk(s, e, "before", "Demand a win", -0.9)
	_check(c1 > c0 and before.call() < c1, "demanding a win suits favourites, not underdogs")
	s.save()
	var loaded := Season.load_from(SAVE)
	var twin: CricketPlayer = loaded.club.squad.filter(func(p): return p.id == star.id)[0]
	_check(absf(Morale.of(loaded, twin) - Morale.of(s, star)) < 0.01 and loaded.missed[twin] == s.missed[star], "morale survives a save")
	print("Morale after four matches out: %s %d, %s %d" % [star.name, Morale.of(s, star), kid.name, Morale.of(s, kid)])
	s.morale = keep[0]
	s.missed = keep[1]
	s.form = keep[2]
	s.news = keep[3]
	s.listed.clear()


## A new career: own players known, others as ranges that hold the truth; scouts sent out.
func _test_scouting_start(s: Season) -> void:
	var rival: CricketTeam = s.teams.filter(func(t): return t != s.club)[0]
	_check(Scouting.known(s, s.club.squad[0]) == 100.0, "own players fully known")
	_check(Scouting.known(s, rival.squad[0]) == Scouting.LEAGUE_BASE, "rivals half known")
	var holds := true
	for t: CricketTeam in s.teams:
		for p: CricketPlayer in t.squad:
			for pair in [["bat", p.batting_rating()], ["bowl", p.bowling_rating()]]:
				var r := Scouting.range_of(s, p, pair[1], pair[0])
				if roundi(pair[1]) < r[0] or roundi(pair[1]) > r[1]:
					holds = false
	_check(holds, "every range contains the true rating")
	var r0 := Scouting.range_of(s, rival.squad[0], rival.squad[0].batting_rating(), "bat")
	_check(r0[1] - r0[0] >= 4, "a half-known player's range is wide (%d-%d)" % r0)
	_check(Scouting.assign(s, {"team": rival}) == "", "scout a club")
	var target: CricketPlayer = s.teams.filter(func(t): return t != s.club and t != rival)[0].squad[0]
	_check(Scouting.assign(s, {"player": target}) == "", "scout a player")
	_check(Transfers.money(290000) == ("14.50 cr" if Transfers.currency == "INR" else "£290k"), "money shows as %s" % Transfers.money(290000))


## After the season: scouting progressed, reports filed, scoring zones and bowling phases kept,
## all saved.
func _test_scouting_end(s: Season) -> void:
	var rival: CricketTeam = s.teams.filter(func(t): return t != s.club)[0]
	var avg: float = rival.squad.reduce(func(acc, p): return acc + Scouting.known(s, p), 0.0) / rival.squad.size()
	_check(avg >= 90.0, "a scouted club is well known by the end (%d%%)" % roundi(avg))
	_check(s.news.any(func(n): return str(n.title).begins_with("Scout report")), "a scout filed a report")
	var batter: CricketPlayer = s.leaders("runs", 1)[0]
	var z: Dictionary = s.zones.get(batter, {})
	var zone_runs: int = z.values().reduce(func(a, b): return a + b, 0)
	_check(zone_runs > 0 and zone_runs <= int(s.stats[batter].runs), "scoring zones recorded (%d of %d runs)" % [zone_runs, s.stats[batter].runs])
	var bowler: CricketPlayer = s.leaders("wickets", 1)[0]
	_check(not s.phases.get(bowler, {}).is_empty(), "bowling phases recorded")
	s.save()
	var loaded := Season.load_from(SAVE)
	var lb: CricketPlayer = loaded.all_players().filter(func(p): return p.id == batter.id)[0]
	_check(loaded.zones.get(lb, {}) == z and loaded.scouting.size() == s.scouting.size(), "scouting and zones survive a save")
	print("Scouting: %s known %d%%; %s scored %s; %s bowled %s" % [rival.short_name, roundi(avg), batter.name, z, bowler.name, s.phases[bowler]])


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		print("FAIL: " + what)
