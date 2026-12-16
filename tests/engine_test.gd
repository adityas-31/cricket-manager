extends SceneTree
## Engine rules: super overs settle ties, DRS overturns bad calls, the manager's bowler and
## batting-order choices are used, custom fields obey restrictions, handedness matchups
## favour the bowler who moves the ball away, and touchline messages run, cool down, wear off
## when repeated and move the numbers the way they say.
##
## Run: godot --headless --path . --script res://tests/engine_test.gd

var _failures := 0


func _init() -> void:
	Season.custom_database = false
	var teams: Array = Season.new_career(0).teams  # real selections, not the first eleven listed
	_test_super_overs(teams)
	_test_reviews(teams)
	_test_manager_choices(teams)
	_test_fields()
	_test_matchups(teams)
	_test_messages(teams)
	_test_tendencies(teams)
	_test_conditions(teams)
	_test_commentary(teams)
	print("FAILURES: %d" % _failures if _failures else "ALL CHECKS PASSED")
	quit(1 if _failures else 0)


func _test_super_overs(teams: Array) -> void:
	var found := 0
	var seed := 0
	while found < 3 and seed < 4000:
		var e := MatchEngine.new(teams[seed % 2], teams[(seed + 1) % 2], MatchFormat.t20(), "balanced", seed)
		seed += 1
		while not e.finished:
			e.bowl_ball()
		if e.super_overs == 0:
			_check(e.result_text != "Match tied", "a tie always goes to a super over")
			continue
		found += 1
		var main := e.main_innings()
		var so: Array = e.innings.filter(func(i): return i.super_over)
		_check(main[1].runs == main[1].target - 1, "main match was tied")
		_check(so.size() == 2 * e.super_overs, "super overs come in pairs")
		_check(so[0].batting_team == main[1].batting_team, "the side batting second bats first in the super over")
		_check(so.all(func(i): return i.lineup.size() == 3 and i.legal_balls <= 6 and i.wickets <= 2), "three batters, six balls, two wickets")
		_check(e.winner != null and e.result_text.contains("super over"), "super over decided it: %s" % e.result_text)
		print("Super over (seed %d): %s; SO scores %s" % [seed - 1, e.result_text,
			", ".join(so.map(func(i): return "%s %s" % [i.batting_team.short_name, i.score_text()]))])
	_check(found > 0, "found tied matches to test (%d)" % found)


func _test_reviews(teams: Array) -> void:
	var reviews := 0
	var overturned := 0
	for seed in 60:
		var e := MatchEngine.new(teams[0], teams[1], MatchFormat.t20(), "balanced", 9000 + seed)
		e.manager_team = teams[0]
		var guard := 0
		while not e.finished and guard < 1000:
			guard += 1
			var ev := e.bowl_ball()
			if ev.has("review_pending"):
				_check(ev.team == teams[0] and ev.reviews_left > 0, "only the manager's side is asked, with reviews left")
				ev = e.resolve_review(true)
			if ev.has("review"):
				reviews += 1
				if ev.review.overturned:
					overturned += 1
				_check(ev.commentary.contains("review"), "commentary covers the review")
		for inn: Innings in e.innings:
			_check(inn.reviews.values().all(func(r): return r >= 0), "reviews never go negative")
	print("Reviews in 60 matches: %d, overturned %d" % [reviews, overturned])
	_check(reviews > 0 and overturned > 0, "reviews happen and some succeed")


## The commentary notices milestones, and a hat-trick is three balls in a row.
func _test_commentary(teams: Array) -> void:
	var seen := {}
	var lines := {}
	for seed in 120:
		var e := MatchEngine.new(teams[seed % 2], teams[(seed + 1) % 2], MatchFormat.t20(), "flat", 7000 + seed)
		while not e.finished:
			var ev := e.bowl_ball()
			lines[ev.commentary.get_slice(", ", 1)] = true
			for word in ["Fifty for", "A HUNDRED", "on a hat-trick", "HAT-TRICK", "partnership", "needed off"]:
				if ev.commentary.contains(word):
					seen[word] = seen.get(word, 0) + 1
	_check(seen.get("Fifty for", 0) > 100 and seen.get("A HUNDRED", 0) > 0 and seen.get("partnership", 0) > 100, "milestones called")
	_check(seen.get("HAT-TRICK", 0) < seen.get("on a hat-trick", 0) / 3, "hat-tricks are rare (%s)" % [seen])
	_check(seen.get("needed off", 0) > 0, "close finishes get counted down")
	print("Commentary: %s, %d different lines" % [seen, lines.size()])


## Dew helps the side batting second, the toss can be called again before a ball is bowled, and
## rain-shortened matches keep everything in proportion.
func _test_conditions(teams: Array) -> void:
	var chase := {}
	for dew in [0.0, 1.0]:
		var runs := 0.0
		var balls := 0.0
		for seed in 250:
			var e := MatchEngine.new(teams[0], teams[1], MatchFormat.t20(), "balanced", 3000 + seed, dew)
			while not e.finished:
				e.bowl_ball()
			runs += e.innings[1].runs
			balls += e.innings[1].legal_balls
		chase[dew] = runs * 6.0 / balls
	_check(chase[1.0] > chase[0.0] + 0.2, "dew helps the chase (%.2f v %.2f an over)" % [chase[1.0], chase[0.0]])
	var e := MatchEngine.new(teams[0], teams[1], MatchFormat.shortened(10), "balanced", 4)
	e.call_toss(true)
	_check(e.innings.size() == 1 and e.current().batting_team == e.toss_winner and e.toss_text.contains("bat"), "choosing to bat")
	e.call_toss(false)
	_check(e.innings.size() == 1 and e.current().bowling_team == e.toss_winner, "or to bowl")
	while not e.finished:
		e.bowl_ball()
	_check(e.innings[0].legal_balls <= 60 and e.innings[0].bowlers.all(func(b): return b.balls <= 12), "ten overs a side, two a bowler")


## Batters score where they like to, bowling to a weakness works and to a strength backfires,
## a captain's tailored field covers the favourite area, and habits survive a save.
func _test_tendencies(teams: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var batter: CricketPlayer = teams[0].players[0]
	var bowler: CricketPlayer = teams[1].squad.filter(func(p): return Selection.is_bowling_option(p))[0]
	var t := Tendencies.of(batter)
	_check(t.strong != t.weak, "strength and weakness differ")
	var results := {}
	for plan in ["", t.weak, t.strong]:
		var runs := 0.0
		var outs := 0.0
		var by_zone := {}
		for i in 12000:
			var r := DeliveryModel.bowl(rng, {"batter": batter, "batter_balls": 20, "bowler": bowler, "intent": 0.2,
				"phase": "middle", "pitch": "balanced", "progress": 0.5, "fielding": teams[1], "free_hit": false, "plan": plan})
			runs += r.runs
			outs += 0.0 if r.wicket.is_empty() else 1.0
			if r.runs > 0 and r.distance > 0.0:
				var z := Fields.zone(r.angle)
				by_zone[z] = by_zone.get(z, 0) + 1
		results[plan] = {"avg": runs / outs, "zones": by_zone}
	var zones: Dictionary = results[""].zones
	var top: String = zones.keys().reduce(func(a, b): return a if zones[a] >= zones[b] else b)
	_check(top in Tendencies.favourite_zones(batter, 3), "%s scores most in a favourite area (%s)" % [batter.name, top])
	_check(results[t.weak].avg < results[""].avg, "bowling to a weakness works")
	_check(results[t.strong].avg > results[t.weak].avg * 1.2, "bowling to a strength backfires")
	print("%s: average %.1f normally, %.1f against %s (weak), %.1f against %s (strong)" % [batter.name, results[""].avg,
		results[t.weak].avg, t.weak, results[t.strong].avg, t.strong])
	var leg := {"Straight": 0.1, "Cover": 0.05, "Point": 0.05, "Third man": 0.05, "Midwicket": 0.6, "Square leg": 0.1, "Fine leg": 0.05}
	var before: Array = Fields.PRESETS["Middle overs"]
	var after := Fields.tailor(before, leg)
	var covering := func(f): return f.filter(func(x): return Fields.zone(x[0]) == "Midwicket").size()
	_check(after.size() == 9 and covering.call(after) == covering.call(before) + 1, "the captain moves a fielder to the batter's side")
	var copy := CricketPlayer.from_dict(JSON.parse_string(JSON.stringify(batter.to_dict())))
	_check(Tendencies.of(copy).weak == t.weak and is_equal_approx(Tendencies.of(copy).zones.Cover, t.zones.Cover), "habits survive a save")
	var custom := CricketPlayer.from_dict({"id": 5, "tendencies": {"strong": "Short", "weak": "Yorker", "zones": {"Cover": 4.0}}})
	_check(Tendencies.of(custom).weak == "Yorker" and Tendencies.favourite_zones(custom, 1)[0] == "Cover", "the database can set habits")


func _test_messages(teams: Array) -> void:
	var e := MatchEngine.new(teams[0], teams[1], MatchFormat.t20(), "balanced", 5)
	e.ai_messages = false
	var inn := e.current()
	var bat: CricketTeam = inn.batting_team
	var bowl: CricketTeam = inn.bowling_team
	_check(e.send_message(bat, "Yorkers") == "", "a batting side can't send a bowling message")
	_check(e.send_message(bat, "Rotate the strike") != "", "message sent")
	_check(not e.can_send_message(bat) and e.can_send_message(bowl), "one message at a time per side")
	_check(e.send_message(bowl, "Encourage") != "", "either side can encourage")
	var legal := 0
	while e.messages.has(bat) and e.current() == inn:
		if e.bowl_ball().get("legal", true):
			legal += 1
	_check(legal == Touchline.MESSAGE_BALLS, "a message lasts %d legal balls (%d)" % [Touchline.MESSAGE_BALLS, legal])
	_check(not e.can_send_message(bat), "then the side waits")
	while e.message_wait.get(bat, 0) > 0 and e.current() == inn:
		e.bowl_ball()
	_check(e.can_send_message(bat), "and can send again")
	e.send_message(bat, "Rotate the strike")
	_check(is_equal_approx(e.messages[bat].factor, Touchline.REPEAT_FACTOR), "a repeated message is weaker")

	# Effect sizes: a first innings with one side sending the same message whenever it can.
	var base := _innings_with("", "bowl")
	print("Messages (300 first innings each; runs, wickets): none %.1f, %.2f" % [base.runs, base.wickets])
	var results := {}
	for name in Touchline.MESSAGES:
		var side: String = "bat" if Touchline.MESSAGES[name].side == "bat" else "bowl"
		results[name] = _innings_with(name, side)
		print("  %-18s %.1f, %.2f" % [name, results[name].runs, results[name].wickets])
	_check(results["Dry it up"].runs < base.runs - 3.0, "Dry it up saves runs")
	_check(results["Attack the stumps"].wickets > base.wickets, "Attack the stumps takes more wickets")
	_check(results["Lift the tempo"].runs > base.runs, "Lift the tempo scores faster")
	_check(results["Rotate the strike"].wickets < base.wickets, "Rotate the strike loses fewer wickets")


## Average first-innings runs and wickets when one side ("bat" or "bowl") sends the message
## whenever it can (or nothing, for "").
func _innings_with(message: String, side: String) -> Dictionary:
	var teams: Array = Season.new_career(0).teams  # real selections, not the first eleven listed
	var runs := 0.0
	var wickets := 0.0
	for seed in 300:
		var e := MatchEngine.new(teams[0], teams[1], MatchFormat.t20(), "balanced", 1000 + seed)
		e.ai_messages = false
		var inn := e.current()
		var team: CricketTeam = inn.batting_team if side == "bat" else inn.bowling_team
		while e.current() == inn and not e.finished:
			if message != "" and e.can_send_message(team):
				e.send_message(team, message)
				e.message_uses.clear()  # full strength every time, to measure the message itself
			e.bowl_ball()
		runs += inn.runs
		wickets += inn.wickets
	return {"runs": runs / 300.0, "wickets": wickets / 300.0}


func _test_manager_choices(teams: Array) -> void:
	var e := MatchEngine.new(teams[0], teams[1], MatchFormat.t20(), "balanced", 77)
	var inn := e.current()
	e.manager_team = inn.bowling_team
	var pick: CricketPlayer = e.eligible_bowlers(inn)[-1]
	e.set_next_bowler(inn.bowling_team, pick)
	e.bowl_ball()
	_check(inn.bowlers[0].player == pick, "the manager's bowler opens (%s)" % pick.surname())
	var waiting := inn.yet_to_bat()
	inn.promote(waiting[-1])
	_check(inn.yet_to_bat()[0] == waiting[-1], "promoted batter is next in")
	while inn.wickets == 0 and not e.finished:
		var ev := e.bowl_ball()
		if ev.has("review_pending"):
			e.resolve_review(false)
	_check(inn.batters[2].player == waiting[-1], "promoted batter came in at the first wicket")


func _test_fields() -> void:
	for name in Fields.PRESETS:
		var outside := Fields.outside_count(Fields.PRESETS[name])
		_check(outside <= 5, "%s preset has %d outside the circle" % [name, outside])
		var pp := Fields.legalise(Fields.PRESETS[name], "powerplay")
		_check(Fields.outside_count(pp) <= 2, "%s is made powerplay-legal" % name)
	var all_out := []
	for i in 9:
		all_out.append([i * 40.0 - 160.0, 65.0])
	_check(Fields.outside_count(Fields.legalise(all_out, "middle")) == 5, "nine boundary riders cut to five")
	_check(not Fields.outside_ring([150, 19]), "first slip is inside the circle")
	var back := Fields.spot_at(Fields.position([55.0, 25.0]))
	_check(absf(back[0] - 55.0) < 0.01 and absf(back[1] - 25.0) < 0.01, "spot_at inverts position")


func _test_matchups(teams: Array) -> void:
	# Same off-spinner, same batter, only the batting hand changes.
	var bowler := CricketPlayer.from_dict({"id": 1, "name": "Off Spinner", "role": "bowler", "style": "off_spin",
		"attributes": {"accuracy": 13, "movement": 13, "variation": 12}})
	var runs := {}
	for hand in ["right", "left"]:
		var batter := CricketPlayer.from_dict({"id": 2, "name": "Batter", "bats": hand, "role": "batter",
			"attributes": {"technique": 13, "timing": 13, "power": 12, "vs_spin": 12}})
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var total := 0
		for i in 20000:
			var r := DeliveryModel.bowl(rng, {"batter": batter, "batter_balls": 20, "bowler": bowler, "intent": 0.0,
				"phase": "middle", "pitch": "balanced", "progress": 0.5, "fielding": teams[0], "free_hit": false})
			total += r.runs + r.extra_runs
		runs[hand] = total * 6.0 / 20000.0
	print("Off-spinner economy: v right-hander %.2f, v left-hander %.2f" % [runs.right, runs.left])
	_check(runs.left < runs.right, "off-spin turning away from the left-hander is harder to score off")


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		print("FAIL: " + what)
