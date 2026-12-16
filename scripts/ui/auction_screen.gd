extends ScrollContainer
## The player auction between seasons (see Auction). Retention: release players or re-sign
## your own expiring ones, with a look at who's in the pool. Live: one lot at a time, with
## the bid, who holds it, every club's purse, and Bid / Bid up to / Pass / Sim rest. Done:
## what everyone bought, then Continue starts the season.

var app: Node

var _status: Label
var _body: VBoxContainer
var _max_bid: SpinBox
var _message := ""


func title() -> String:
	return "Auction"


func subtitle() -> String:
	var s: Season = app.season
	match _stage():
		"retention":
			return "%s  ·  Retentions: release players or re-sign your own before bidding starts" % app.club.name
		"live":
			return "%s  ·  Lot %d of %d" % [app.club.name, s.auction.index + 1, s.auction.lots.size()]
		"done":
			return "%s  ·  The auction is over" % app.club.name
	return "%s  ·  The next auction is after the season" % app.club.name


func continue_label() -> String:
	match _stage():
		"retention":
			return "Start Auction"
		"live":
			return "Pass"
		"done":
			return "Start Season"
	return app.default_continue_label()


func on_continue() -> void:
	var s: Season = app.season
	match _stage():
		"retention":
			Auction.start(s)
		"live":
			Auction.club_pass(s)
		"done":
			Auction.finish(s)
			app.show_screen("home")
			return
		_:
			app.advance()
			return
	_message = ""
	on_shown()
	app.refresh_header()


func _stage() -> String:
	var s: Season = app.season
	return s.auction.get("stage", "") if s.phase == "auction" else ""


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 12)
	add_child(v)
	_status = UIKit.label("", 14, UIKit.TEXT_DIM)
	v.add_child(_status)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 12)
	v.add_child(_body)


func on_shown() -> void:
	var s: Season = app.season
	var club: CricketTeam = app.club
	_status.text = "Purse %s  ·  Squad %d (max %d)  ·  Overseas %d of %d" % [Transfers.money(Auction.purse(s, club)),
		club.squad.size(), Transfers.SQUAD_MAX, s.overseas_count(club.squad), s.overseas_squad]
	UIKit.clear(_body)
	if _message != "":
		_body.add_child(UIKit.wrapped(_message, 14, UIKit.WARNING))
	match _stage():
		"retention":
			_show_retention()
		"live":
			_show_live()
		"done":
			_show_results("Auction Results")
		_:
			_body.add_child(UIKit.wrapped("The auction runs between seasons: after the final, Continue opens it. Until then, free agents can be signed on the Transfers screen.", 14))
			if not s.auction.get("results", []).is_empty():
				_show_results("Last Auction")


func _act(error: String) -> void:
	_message = error
	on_shown()
	app.refresh_header()


# --- retention -------------------------------------------------------------------------

func _show_retention() -> void:
	var s: Season = app.season
	var club: CricketTeam = app.club
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	_body.add_child(h)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 12)
	h.add_child(left)
	var squad_card := UIKit.card("Your Squad")
	left.add_child(squad_card)
	var squad := UIKit.content(squad_card)
	squad.add_child(UIKit.grid_header([["Player", 0], ["Age", 40], ["Bat", 52], ["Bowl", 52], ["Salary", 80], ["Until", 50], ["", 80]]))
	var players := club.squad.duplicate()
	players.sort_custom(func(a, b): return Transfers.ability(a) > Transfers.ability(b))
	for i in players.size():
		var p: CricketPlayer = players[i]
		var row := UIKit.grid_row(i)
		_player_cells(row, p)
		row.add_child(UIKit.grid_cell(Transfers.money(s.contracts[p].wage), 80, UIKit.TEXT, true, 13))
		row.add_child(UIKit.grid_cell(str(s.contracts[p].until), 50, UIKit.TEXT_DIM, true, 13))
		row.add_child(UIKit.small_button("Release", func(): _act(Auction.release(s, p)), false, 80))
		squad.add_child(row.get_parent())
	squad.add_child(UIKit.wrapped("Releasing a player frees their salary for the auction; they go into the pool, where anyone can buy them."))

	var expired: Array = s.auction.expired
	if not expired.is_empty():
		var exp_card := UIKit.card("Out of Contract: Retain Before the Auction")
		left.add_child(exp_card)
		var body := UIKit.content(exp_card)
		for i in expired.size():
			var p: CricketPlayer = expired[i]
			var row := UIKit.grid_row(i)
			_player_cells(row, p)
			var wage := Transfers.wage_demand(p, s)
			row.add_child(UIKit.small_button("Retain %s x%d" % [Transfers.money(wage), Transfers.demand_years(p)],
				func(): _act(Auction.retain(s, p)), false, 170))
			body.add_child(row.get_parent())

	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 640
	h.add_child(right)
	var pool_card := UIKit.card("In the Pool (%d players)" % s.free_agents.size())
	right.add_child(pool_card)
	var pool := UIKit.content(pool_card)
	pool.add_child(UIKit.label("Scout reports left: %d (instant, from the auction budget)" % s.reports_left, 12, UIKit.TEXT_DIM))
	pool.add_child(UIKit.grid_header([["Player", 0], ["Age", 40], ["Bat", 52], ["Bowl", 52], ["Base", 80], ["", 70]]))
	var best := s.free_agents.duplicate()
	best.sort_custom(func(a, b): return Scouting.ability_estimate(s, a) > Scouting.ability_estimate(s, b))
	for i in mini(best.size(), 25):
		var p: CricketPlayer = best[i]
		var row := UIKit.grid_row(i)
		_player_cells(row, p)
		row.add_child(UIKit.grid_cell(Transfers.money(Auction.base_price(s, p)), 80, UIKit.TEXT_DIM, true, 13))
		var known: bool = Scouting.known(s, p) >= 100.0
		row.add_child(UIKit.small_button("Known" if known else "Report", _report.bind(p), known or s.reports_left <= 0, 70))
		pool.add_child(row.get_parent())
	pool.add_child(UIKit.wrapped("The best of the pool go under the hammer, marquee players first. Press Start Auction when you're ready."))


func _player_cells(row: HBoxContainer, p: CricketPlayer) -> void:
	var s: Season = app.season
	var name_cell := UIKit.grid_cell(s.name_tag(p), 0)
	name_cell.tooltip_text = "%s  ·  %s  ·  %s" % [p.country, str(CricketPlayer.Role.keys()[p.role]).capitalize(), p.style_name()]
	name_cell.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(name_cell)
	row.add_child(UIKit.grid_cell(str(p.age), 40, UIKit.TEXT_DIM, true))
	for pair in [["bat", p.batting_rating()], ["bowl", p.bowling_rating()]]:
		row.add_child(UIKit.grid_cell(Scouting.text(s, p, pair[1], pair[0]), 52, UIKit.attr_colour(Scouting.estimate(s, p, pair[1], pair[0])), true))


# --- live ------------------------------------------------------------------------------

func _show_live() -> void:
	var s: Season = app.season
	var club: CricketTeam = app.club
	var l := Auction.lot(s)
	if l.is_empty():
		return
	var p: CricketPlayer = l.player
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	_body.add_child(h)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 12)
	h.add_child(left)
	var lot_card := UIKit.card("Under the Hammer  ·  %s" % l.set)
	left.add_child(lot_card)
	var body := UIKit.content(lot_card)
	body.add_child(UIKit.label(s.name_tag(p), 26))
	body.add_child(UIKit.label("%s  ·  %s  ·  %s  ·  age %d  ·  %s" % [p.country, str(CricketPlayer.Role.keys()[p.role]).capitalize(),
		p.style_name(), p.age, "bats left" if p.left_handed else "bats right"], 13, UIKit.TEXT_DIM))
	var attrs := HFlowContainer.new()
	attrs.add_theme_constant_override("h_separation", 14)
	for pair in [["Bat", p.batting_rating()], ["Bowl", p.bowling_rating()], ["Tech", p.a("technique")], ["Timing", p.a("timing")],
			["Power", p.a("power")], ["Acc", p.a("accuracy")], ["Move", p.a("movement")], ["Var", p.a("variation")], ["Keep", p.a("keeping")]]:
		var key: String = str(pair[0]).to_lower()
		attrs.add_child(UIKit.label("%s %s" % [pair[0], Scouting.text(s, p, pair[1], key)], 14,
			UIKit.attr_colour(Scouting.estimate(s, p, pair[1], key))))
	body.add_child(attrs)
	if Scouting.habits(s, p) != "":
		body.add_child(UIKit.wrapped(Scouting.habits(s, p), 13))
	var known := Scouting.known(s, p)
	if known < 100.0:
		var report := UIKit.small_button("Scout Report (%d left)" % s.reports_left, _report.bind(p), s.reports_left <= 0, 180)
		report.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		report.tooltip_text = "%d%% known. A report shows their exact ratings." % roundi(known)
		body.add_child(report)
	body.add_child(UIKit.stat_row("Base price", Transfers.money(l.base)))
	var holder: CricketTeam = l.bidder
	var bid_text := "No bids yet" if holder == null else "%s  ·  %s" % [Transfers.money(l.price), holder.name]
	body.add_child(UIKit.label(bid_text, 24, UIKit.TEXT_DIM if holder == null else (UIKit.POSITIVE if holder == club else holder.colour.lightened(0.3))))

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	var blocker := Auction.club_blocker(s)
	var bid := Button.new()
	bid.text = "Bid %s" % Transfers.money(Auction.next_price(l))
	bid.theme_type_variation = "AccentButton"
	bid.disabled = blocker != ""
	bid.tooltip_text = blocker
	bid.pressed.connect(func(): _act(Auction.club_bid(s)))
	buttons.add_child(bid)
	var unit := Transfers.money_entry()
	_max_bid = SpinBox.new()
	_max_bid.min_value = Auction.next_price(l) / unit.div
	_max_bid.max_value = maxi(Auction.purse(s, club), Auction.next_price(l)) / unit.div
	_max_bid.step = 5000.0 / unit.div
	_max_bid.value = mini(Auction.next_price(l) * 2, maxi(Auction.purse(s, club), Auction.next_price(l))) / unit.div
	_max_bid.prefix = "up to " + unit.prefix
	_max_bid.suffix = unit.suffix
	_max_bid.custom_minimum_size.x = 160
	buttons.add_child(_max_bid)
	var up_to := Button.new()
	up_to.text = "Bid up to"
	up_to.tooltip_text = "Keep bidding for you, one step at a time, until the price passes this"
	up_to.disabled = blocker != "" and blocker != "You hold the bid"
	up_to.pressed.connect(func(): _act(Auction.club_bid(s, int(_max_bid.value * unit.div))))
	buttons.add_child(up_to)
	buttons.add_child(UIKit.small_button("Pass", func(): _act_pass(), false, 70))
	var sim := UIKit.small_button("Sim Rest", _sim_rest, false, 90)
	sim.tooltip_text = "Pass on every remaining lot and let the other clubs finish the auction"
	buttons.add_child(sim)
	body.add_child(buttons)
	if l.club_max > 0:
		body.add_child(UIKit.label("Your maximum: %s" % Transfers.money(l.club_max), 13, UIKit.POSITIVE))

	var history := ", ".join(l.history.slice(maxi(l.history.size() - 8, 0)).map(func(b): return "%s %s" % [b[0].short_name, Transfers.money(b[1])]))
	body.add_child(UIKit.wrapped("Bids: " + (history if history != "" else "none")))

	var last := UIKit.card("Sold")
	left.add_child(last)
	var results: Array = s.auction.results
	var lines := UIKit.content(last)
	for r in results.slice(maxi(results.size() - 10, 0)):
		var who: CricketTeam = r.team
		lines.add_child(UIKit.stat_row(r.player.name, "%s  %s" % [who.short_name, Transfers.money(r.price)] if who else "Unsold",
			UIKit.POSITIVE if who == club else (UIKit.TEXT_DIM if who == null else UIKit.TEXT)))
	if results.is_empty():
		lines.add_child(UIKit.label("Nobody yet", 13, UIKit.TEXT_DIM))

	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 520
	right.add_theme_constant_override("separation", 12)
	h.add_child(right)
	var clubs := UIKit.card("Clubs")
	right.add_child(clubs)
	var rows := []
	for t: CricketTeam in s.teams:
		var colour := UIKit.POSITIVE if t == holder else (t.colour.lightened(0.3) if t == club else UIKit.TEXT)
		rows.append([{"text": t.name, "colour": colour}, Transfers.money(Auction.purse(s, t)), str(t.squad.size()),
			"%d/%d" % [s.overseas_count(t.squad), s.overseas_squad]])
	UIKit.content(clubs).add_child(UIKit.table([{"title": "Club", "width": 0}, {"title": "Purse", "width": 90, "align": "right"},
		{"title": "Squad", "width": 50, "align": "right"}, {"title": "OS", "width": 50, "align": "right"}], rows))

	var needs := UIKit.card("Your Squad")
	right.add_child(needs)
	var nb := UIKit.content(needs)
	nb.add_child(UIKit.stat_row("Keepers", str(club.squad.filter(func(x): return x.is_keeper()).size())))
	nb.add_child(UIKit.stat_row("Bowling options", str(club.squad.filter(func(x): return Selection.is_bowling_option(x)).size())))
	nb.add_child(UIKit.stat_row("Batters", str(club.squad.filter(func(x): return not x.is_keeper() and not Selection.is_bowling_option(x)).size())))
	nb.add_child(UIKit.stat_row("Squad", "%d (16-%d is normal)" % [club.squad.size(), Transfers.SQUAD_MAX]))

	var coming := UIKit.card("Coming Up")
	right.add_child(coming)
	var cb := UIKit.content(coming)
	var lots: Array = s.auction.lots
	for i in range(s.auction.index + 1, mini(s.auction.index + 9, lots.size())):
		var q: CricketPlayer = lots[i]
		cb.add_child(UIKit.stat_row(s.name_tag(q), "%s  ·  base %s" % [Auction.set_of(q), Transfers.money(Auction.base_price(s, q))]))


func _report(p: CricketPlayer) -> void:
	_act(Scouting.auction_report(app.season, p))


func _sim_rest() -> void:
	Auction.sim_rest(app.season)
	_act("")


func _act_pass() -> void:
	Auction.club_pass(app.season)
	_act("")


# --- results ---------------------------------------------------------------------------

func _show_results(heading: String) -> void:
	var s: Season = app.season
	var club: CricketTeam = app.club
	var results: Array = s.auction.get("results", [])
	var ours: Array = results.filter(func(r): return r.team == club)
	var spent: int = ours.reduce(func(acc, r): return acc + r.price, 0)
	var card := UIKit.card(heading)
	_body.add_child(card)
	var body := UIKit.content(card)
	body.add_child(UIKit.label("You bought %d players for %s a year." % [ours.size(), Transfers.money(spent)], 16))
	var rows := []
	var sorted := results.duplicate()
	sorted.sort_custom(func(a, b): return a.price > b.price)
	for r in sorted:
		var who: CricketTeam = r.team
		rows.append([{"text": s.name_tag(r.player), "colour": UIKit.POSITIVE if who == club else UIKit.TEXT},
			{"text": who.name if who else "Unsold", "colour": who.colour.lightened(0.3) if who else UIKit.TEXT_DIM},
			Transfers.money(r.price) if who else "-", Transfers.money(r.base)])
	body.add_child(UIKit.table([{"title": "Player", "width": 0}, {"title": "Club", "width": 200},
		{"title": "Price", "width": 90, "align": "right"}, {"title": "Base", "width": 90, "align": "right"}], rows))
