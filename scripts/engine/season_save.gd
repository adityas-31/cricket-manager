class_name SeasonSave
extends RefCounted
## Careers to and from JSON. Saves are self-contained: they carry every player (ages and
## attributes change between seasons) and every club, so editing teams.json only affects new
## careers. Players are referred to by id and clubs by their place in the list. Anything
## added since SAVE_VERSION is read with a default, so older careers still load.


static func to_dict(s: Season) -> Dictionary:
	var data := {
		"version": Season.SAVE_VERSION,
		"year": s.year,
		"club": s.teams.find(s.club),
		"day": s.day,
		"champion": s.teams.find(s.champion) if s.champion else -1,
		"next_player_id": s.next_player_id,
		"news": s.news,
		"history": s.history,
		"credits": s.credits,
		"league": s.league_rules(),
		"people": s.all_players().map(func(p): return p.to_dict()),
		"free_agents": s.free_agents.map(func(p): return p.id),
		"teams": [],
		"players": {},
		"fixtures": [],
	}
	for t: CricketTeam in s.teams:
		data.teams.append({
			"name": t.name,
			"short": t.short_name,
			"colour": "#" + t.colour.to_html(false),
			"pitch": t.home_pitch,
			"squad": t.squad.map(func(p): return p.id),
			"balance": s.balance[t],
			"wage_budget": s.wage_budget[t],
			"order": t.players.map(func(p): return p.id),
			"bat_roles": _roles_by_id(t.bat_roles),
			"bowl_roles": _roles_by_id(t.bowl_roles),
			"bat_approach": t.default_bat_approach,
			"bowl_approach": t.default_bowl_approach,
			"assistant_selects": t.assistant_selects,
		})
	data.injuries = {}
	for p: CricketPlayer in s.injuries:
		data.injuries[str(p.id)] = s.injuries[p]
	data.contracts = {}
	for p: CricketPlayer in s.contracts:
		data.contracts[str(p.id)] = s.contracts[p]
	data.ledger = s.ledger
	data.offers = s.offers.map(func(o): return {"player": o.player.id, "from": s.teams.find(o.from), "fee": o.fee,
		"day": o.day, "status": o.status})
	data.listed = s.listed.keys().map(func(p): return p.id)
	data.training_template = s.training_template
	data.training_plan = {}
	for d: int in s.training_plan:
		data.training_plan[str(d)] = s.training_plan[d]
	data.match_prep = s.match_prep
	data.staff = s.staff
	data.staff_market = s.staff_market
	data.next_staff_id = s.next_staff_id
	data.morale = {}
	for p: CricketPlayer in s.club.squad:
		data.morale[str(p.id)] = {"morale": Morale.of(s, p), "missed": s.missed.get(p, 0), "talked": s.talked.get(p, -99),
			"promise": s.promises.get(p, {})}
	data.records = s.records
	data.captain = s.captain.id if s.captain else -1
	data.board = s.board
	data.jobs = s.jobs.map(func(t): return s.teams.find(t))
	data.phase = s.phase
	if s.phase == "auction":
		var a: Dictionary = s.auction
		var results := []
		for r in a.results:
			results.append({"player": r.player.id, "team": s.teams.find(r.team) if r.team else -1, "price": r.price, "base": r.base})
		data.auction = {"stage": a.stage, "index": a.index, "released": a.get("released", 0),
			"lots": a.lots.map(func(p): return p.id), "expired": a.expired.map(func(p): return p.id), "results": results}
	data.training_focus = {}
	for p: CricketPlayer in s.training_focus:
		data.training_focus[str(p.id)] = s.training_focus[p]
	for p: CricketPlayer in s.stats:
		data.players[str(p.id)] = {"form": s.form[p], "condition": s.condition[p], "stats": s.stats[p],
			"knowledge": s.knowledge.get(p, Scouting.UNKNOWN), "zones": s.zones.get(p, {}), "phases": s.phases.get(p, {})}
	data.scouting = []
	for target in s.scouting:
		data.scouting.append({"player": target.player.id} if target.has("player") else {"team": s.teams.find(target.team)})
	data.reports_left = s.reports_left
	for f in s.fixtures:
		var fd := {"day": f.day, "home": s.teams.find(f.home), "away": s.teams.find(f.away), "stage": f.stage,
			"round": f.round, "result": {}}
		if not f.result.is_empty():
			var res: Dictionary = f.result
			var ratings := {}
			for p in res.ratings:
				ratings[str(p.id)] = res.ratings[p]
			fd.result = {
				"winner": s.teams.find(res.winner) if res.winner else -1,
				"text": res.text,
				"innings": res.innings.map(func(i): return {"team": s.teams.find(i.team), "runs": i.runs,
					"wickets": i.wickets, "balls": i.balls, "all_out": i.all_out}),
				"potm": res.potm.id,
				"ratings": ratings,
				"overs": res.get("overs", s.format.overs),
			}
		data.fixtures.append(fd)
	return data


## Rebuilds a career from a save, or null if it's from an older version of the game.
static func load_from(path: String) -> Season:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or int(data.get("version", 0)) != Season.SAVE_VERSION:
		return null
	var s := Season.new()
	var by_id := {}
	for pd in data.people:
		var p := CricketPlayer.from_dict(pd)
		by_id[p.id] = p
	var players_for := func(ids: Array) -> Array:
		return ids.filter(func(id): return by_id.has(int(id))).map(func(id): return by_id[int(id)])

	for td in data.teams:
		var t := CricketTeam.from_dict({"name": td.name, "short": td.short, "colour": td.colour, "pitch": td.pitch})
		t.squad = players_for.call(td.squad)
		t.players = players_for.call(td.order).filter(func(p): return p in t.squad)
		t.bat_roles = _roles_from_ids(td.bat_roles, by_id)
		t.bowl_roles = _roles_from_ids(td.bowl_roles, by_id)
		t.default_bat_approach = int(td.bat_approach)
		t.default_bowl_approach = int(td.bowl_approach)
		t.assistant_selects = bool(td.assistant_selects)
		s.teams.append(t)
		s.balance[t] = float(td.balance)
		s.wage_budget[t] = int(td.wage_budget)
	s.free_agents = players_for.call(data.free_agents)
	s._init_players()

	for key in data.injuries:
		s.injuries[by_id[int(key)]] = int(data.injuries[key])
	for key in data.contracts:
		s.contracts[by_id[int(key)]] = {"wage": int(data.contracts[key].wage), "until": int(data.contracts[key].until)}
	s.ledger = data.ledger
	for od in data.offers:
		s.offers.append({"player": by_id[int(od.player)], "from": s.teams[int(od.from)], "fee": int(od.fee),
			"day": int(od.day), "status": od.status})
	for id in data.listed:
		s.listed[by_id[int(id)]] = true
	if Training.TEMPLATES.has(data.get("training_template")):
		s.training_template = data.training_template
	var plan: Dictionary = data.get("training_plan", {})
	for key in plan:
		var sessions: Array = plan[key]
		if sessions.size() == 2 and sessions.all(func(x): return Training.SESSIONS.has(x)):
			s.training_plan[int(key)] = sessions
	s.match_prep = int(data.get("match_prep", 0))
	s.next_staff_id = int(data.get("next_staff_id", 0))
	s.staff = data.get("staff", {})
	s.staff_market = data.get("staff_market", [])
	var feelings: Dictionary = data.get("morale", {})
	for key in feelings:
		var p: CricketPlayer = by_id.get(int(key))
		if p == null:
			continue
		s.morale[p] = float(feelings[key].morale)
		s.missed[p] = int(feelings[key].missed)
		s.talked[p] = int(feelings[key].talked)
		var pr: Dictionary = feelings[key].promise
		if not pr.is_empty():
			s.promises[p] = {"played": int(pr.played), "left": int(pr.left)}
	s.phase = str(data.get("phase", ""))
	if s.phase == "auction":
		var ad: Dictionary = data.auction
		var results := []
		for r in ad.results:
			results.append({"player": by_id[int(r.player)], "team": s.teams[int(r.team)] if int(r.team) >= 0 else null,
				"price": int(r.price), "base": int(r.base)})
		s.auction = {"stage": ad.stage, "index": int(ad.index), "released": int(ad.get("released", 0)), "lot": {},
			"lots": players_for.call(ad.lots), "expired": players_for.call(ad.expired), "results": results}
	var focus: Dictionary = data.get("training_focus", {})
	for key in focus:
		if by_id.has(int(key)) and focus[key] in Training.INDIVIDUAL:
			s.training_focus[by_id[int(key)]] = focus[key]
	for key in data.players:
		var p: CricketPlayer = by_id.get(int(key))
		if p == null:
			continue
		var pd: Dictionary = data.players[key]
		s.form[p] = float(pd.form)
		s.condition[p] = float(pd.condition)
		for stat in pd.stats:
			s.stats[p][stat] = pd.stats[stat]
		s.knowledge[p] = float(pd.get("knowledge", Scouting.LEAGUE_BASE))
		var zd: Dictionary = pd.get("zones", {})
		if not zd.is_empty():
			s.zones[p] = {}
			for z in zd:
				s.zones[p][z] = int(zd[z])
		var phd: Dictionary = pd.get("phases", {})
		if not phd.is_empty():
			s.phases[p] = {}
			for ph in phd:
				s.phases[p][ph] = int(phd[ph])
	for target in data.get("scouting", []):
		if target.has("player") and by_id.has(int(target.player)):
			s.scouting.append({"player": by_id[int(target.player)]})
		elif target.has("team"):
			s.scouting.append({"team": s.teams[int(target.team)]})
	s.reports_left = int(data.get("reports_left", 0))

	for fd in data.fixtures:
		s._add_fixture(int(fd.day), s.teams[int(fd.home)], s.teams[int(fd.away)], fd.stage, int(fd.round))
		var rd: Dictionary = fd.result
		if rd.is_empty():
			continue
		var ratings := {}
		for key in rd.ratings:
			ratings[by_id[int(key)]] = float(rd.ratings[key])
		s.fixtures[-1].result = {
			"winner": s.teams[int(rd.winner)] if int(rd.winner) >= 0 else null,
			"text": rd.text,
			"innings": rd.innings.map(func(i): return {"team": s.teams[int(i.team)], "runs": int(i.runs),
				"wickets": int(i.wickets), "balls": int(i.balls), "all_out": i.all_out}),
			"potm": by_id.get(int(rd.potm)),
			"ratings": ratings,
			"overs": int(rd.get("overs", s.format.overs)),
		}

	s.year = int(data.year)
	s.club = s.teams[int(data.club)]
	s.day = int(data.day)
	s.champion = s.teams[int(data.champion)] if int(data.champion) >= 0 else null
	s.next_player_id = int(data.next_player_id)
	s.news = data.news
	s.history = data.history
	s.credits = data.get("credits", [])
	s._set_league(data.get("league", {}))
	s.records = data.get("records", {})
	s.captain = by_id.get(int(data.get("captain", -1)))
	for i in data.get("jobs", []):
		s.jobs.append(s.teams[int(i)])
	if data.has("board"):
		s.board = {"expected": int(data.board.expected), "confidence": float(data.board.confidence), "warned": bool(data.board.warned)}
	else:
		Board.setup(s)
	if not data.has("staff"):  # careers from before there were staff
		Staff.setup(s)
	if s.phase == "auction":
		Auction.resume(s)  # a live lot starts again
	return s


static func _roles_by_id(roles: Dictionary) -> Dictionary:
	var out := {}
	for p in roles:
		out[str(p.id)] = roles[p]
	return out


static func _roles_from_ids(roles: Dictionary, by_id: Dictionary) -> Dictionary:
	var out := {}
	for key in roles:
		if by_id.has(int(key)):
			out[by_id[int(key)]] = roles[key]
	return out
