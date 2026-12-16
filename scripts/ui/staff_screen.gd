extends ScrollContainer
## Staff: who holds each backroom job and what they do for you, and who's looking for work
## (see Staff).

var app: Node

var _current: VBoxContainer
var _market: VBoxContainer
var _message := ""
var _role := 0  # market filter: 0 = every role


func title() -> String:
	return "Staff"


func subtitle() -> String:
	return "%s  ·  Staff wages %s a year" % [app.club.name, Transfers.money(Staff.wage_bill(app.season))]


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var h := HBoxContainer.new()
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 14)
	add_child(h)
	for side in 2:
		var card := UIKit.card(["Your Staff", "Looking for Work"][side])
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		h.add_child(card)
		if side == 0:
			_current = UIKit.content(card)
		else:
			_market = UIKit.content(card)


func on_shown() -> void:
	_build_current()
	_build_market()


func _build_current() -> void:
	var s: Season = app.season
	UIKit.clear(_current)
	if _message != "":
		_current.add_child(UIKit.wrapped(_message, 14, UIKit.WARNING))
		_message = ""
	_current.add_child(UIKit.grid_header([["Role", 110], ["Name", 0], ["Rating", 50], ["Wage", 70], ["Until", 44]]))
	var i := 0
	for role in Staff.ROLES:
		var h := UIKit.grid_row(i)
		h.add_child(UIKit.grid_cell(role, 110, UIKit.TEXT_DIM, false, 13))
		if s.staff.has(role):
			var m: Dictionary = s.staff[role]
			h.add_child(UIKit.grid_cell(m.name, 0))
			h.add_child(UIKit.grid_cell(str(int(m.rating)), 50, UIKit.attr_colour(m.rating), true))
			h.add_child(UIKit.grid_cell(Transfers.money(m.wage), 70, UIKit.TEXT, true, 13))
			h.add_child(UIKit.grid_cell(str(int(m.until)), 44, UIKit.TEXT_DIM, true, 13))
		else:
			h.add_child(UIKit.grid_cell("Vacant", 0, UIKit.NEGATIVE))
		_current.add_child(h.get_parent())
		var line := UIKit.label("%s  %s" % [Staff.ROLES[role], Staff.effect_text(s, role)], 12, UIKit.TEXT_DIM)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_current.add_child(line)
		i += 1
	_current.add_child(UIKit.wrapped("Percentages are against an average club's staff. A vacant job does worse than a poor appointment."))


func _build_market() -> void:
	var s: Season = app.season
	UIKit.clear(_market)
	var filter := OptionButton.new()
	filter.add_item("Every role")
	for role in Staff.ROLES:
		filter.add_item(role)
	filter.selected = _role
	filter.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	filter.item_selected.connect(_filter)
	_market.add_child(filter)
	_market.add_child(UIKit.grid_header([["Name", 0], ["Role", 110], ["Rating", 50], ["Wage", 70], ["", 64]]))
	var list: Array = s.staff_market.filter(func(m): return _role == 0 or m.role == Staff.ROLES.keys()[_role - 1])
	list.sort_custom(func(a, b): return a.rating > b.rating)
	for i in list.size():
		var m: Dictionary = list[i]
		var h := UIKit.grid_row(i)
		h.add_child(UIKit.grid_cell(m.name, 0))
		h.add_child(UIKit.grid_cell(m.role, 110, UIKit.TEXT_DIM, false, 13))
		h.add_child(UIKit.grid_cell(str(int(m.rating)), 50, UIKit.attr_colour(m.rating), true))
		h.add_child(UIKit.grid_cell(Transfers.money(m.wage), 70, UIKit.TEXT, true, 13))
		var b := UIKit.small_button("Hire", _hire.bind(m))
		var cost := Staff.payoff(s, m.role)
		b.tooltip_text = "Paying off %s costs %s" % [s.staff[m.role].name, Transfers.money(cost)] if cost > 0 else "The job is vacant"
		h.add_child(b)
		_market.add_child(h.get_parent())
	if list.is_empty():
		_market.add_child(UIKit.label("Nobody available. The market turns over between seasons.", 13, UIKit.TEXT_DIM))


func _filter(i: int) -> void:
	_role = i
	_build_market()


func _hire(m: Dictionary) -> void:
	var why := Staff.hire(app.season, m)
	_message = why if why != "" else "%s is your new %s." % [m.name, m.role.to_lower()]
	app.season.save()
	on_shown()
	app.refresh_header()
