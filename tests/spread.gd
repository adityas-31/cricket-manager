extends SceneTree
## How widely scores are spread, against the real thing: T20 league first innings have a
## standard deviation of about 30, under 1% of sides are out for less than 70, and about 10%
## pass 220.
##
## Run: godot --headless --path . --script res://tests/spread.gd

const ROUNDS := 5


func _init() -> void:
	Season.custom_database = false
	var s := Season.new_career(0)
	var first := []
	var second := []
	var chases := 0
	for k in ROUNDS:
		for f in s.fixtures:
			if s.weather(f).overs != 20:
				continue
			var e := s.start_match(f)
			while not e.finished:
				e.bowl_ball()
			first.append(e.innings[0].runs)
			second.append(e.innings[1].runs)
			chases += 1 if e.winner == e.innings[1].batting_team else 0
	for pair in [["first", first], ["second", second]]:
		var a: Array = pair[1]
		a.sort()
		var n := a.size()
		var mean: float = a.reduce(func(x, y): return x + y, 0.0) / n
		var sd := sqrt(a.reduce(func(x, y): return x + (y - mean) * (y - mean), 0.0) / n)
		print("%s innings (%d): mean %.0f, sd %.0f, lowest %d, 5%% under %d, 95%% under %d, highest %d; under 70: %.1f%%, 220+: %.1f%%" % [
			pair[0], n, mean, sd, a[0], a[n / 20], a[n * 19 / 20], a[-1],
			100.0 * a.filter(func(x): return x < 70).size() / n, 100.0 * a.filter(func(x): return x >= 220).size() / n])
	print("chasing sides won %.0f%%" % (100.0 * chases / first.size()))
	quit()
