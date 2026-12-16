extends SceneTree
## Simulates many seasons, auctions included, and prints the league's talent each year: it
## should hold steady, not drain away as the first players retire.
##
## Run: godot --headless --path . --script res://tests/long_run.gd

const SAVE := "user://long_run.json"
const SEASONS := 8


func _init() -> void:
	Season.custom_database = false
	Season.save_path = SAVE
	var s := Season.new_career(0)
	for n in SEASONS:
		_report(s)
		while not s.is_over():
			if s.user_match_pending():
				s.play_ai(s.user_fixture_today())
			s.advance()
		s.start_next_season()
		if s.phase == "jobs":
			print("  sacked by %s" % s.club.name)
			s.take_job(s.jobs[0])
		for p in s.auction.expired.duplicate():
			Auction.retain(s, p)
		Auction.start(s)
		while s.auction.stage == "live":  # bid for anyone better than the squad's average
			var p: CricketPlayer = Auction.lot(s).player
			if Auction.club_blocker(s) == "" and s.club.squad.size() < 18 and Auction.lot(s).club_max == 0:
				Auction.club_bid(s, int(Transfers.wage_demand(p, s) * 1.3))
			else:
				Auction.club_pass(s)
		Auction.finish(s)
	_report(s)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	quit()


func _report(s: Season) -> void:
	var best := []
	var ages := 0.0
	var squads := []
	var overseas := 0
	var count := 0
	for t: CricketTeam in s.teams:
		squads.append(t.squad.size())
		for p in t.squad:
			best.append(Transfers.ability(p))
			ages += p.age
			count += 1
			overseas += 1 if s.is_overseas(p) else 0
	best.sort()
	best.reverse()
	var top: float = best.slice(0, 30).reduce(func(a, b): return a + b, 0.0) / 30.0
	var xi: float = best.slice(0, 110).reduce(func(a, b): return a + b, 0.0) / 110.0
	print("%d: top 30 %.1f, best 110 %.1f, age %.1f, overseas %d, squads %s, balance %s, purse %s, %s" % [s.year, top, xi, ages / count,
		overseas, squads, Transfers.money(s.balance[s.club]), Transfers.money(Auction.purse(s, s.club)),
		"free agents %d" % s.free_agents.size()])
