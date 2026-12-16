class_name Sound
extends Node
## Match sounds, made from scratch when the game starts (no audio files, so nothing to
## license): bat on ball, the crowd for boundaries and wickets, and a murmur behind it all.
##
## Sound.play("four") from anywhere; Sound.crowd(true) while a match is on screen. Volume is
## Settings' "volume", 0-1.

const RATE := 22050
static var _node: Sound = null

var _samples := {}
var _players: Array = []
var _murmur: AudioStreamPlayer
var _next := 0


func _ready() -> void:
	_node = self
	var began := Time.get_ticks_msec()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	_samples = {
		"hit": _wav(_bat(rng, 0.11, 0.8)),
		"dot": _wav(_bat(rng, 0.07, 0.35)),
		"four": _wav(_mix(_bat(rng, 0.12, 1.0), _cheer(rng, 1.7, 0.5, 0.25))),
		"six": _wav(_mix(_bat(rng, 0.14, 1.0), _cheer(rng, 2.8, 0.8, 0.5))),
		"wicket": _wav(_mix(_stumps(rng), _cheer(rng, 2.4, 0.75, 0.08))),
		"end": _wav(_cheer(rng, 4.0, 0.7, 0.6)),
	}
	for i in 4:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_murmur = AudioStreamPlayer.new()
	var loop := _wav(_cheer(rng, 6.0, 0.22, 0.0, false))
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = loop.data.size() / 2
	_murmur.stream = loop
	add_child(_murmur)
	print_verbose("Sounds made in %d ms" % (Time.get_ticks_msec() - began))
	set_volume(Settings.fetch("volume", 0.6))


func _exit_tree() -> void:
	if _node == self:
		_node = null


static func play(name: String) -> void:
	if _node == null or not _node._samples.has(name):
		return
	var p: AudioStreamPlayer = _node._players[_node._next]
	_node._next = (_node._next + 1) % _node._players.size()
	p.stream = _node._samples[name]
	p.play()


## The murmur of a crowd, on while a match is being watched.
static func crowd(on: bool) -> void:
	if _node == null or _node._murmur.playing == on:
		return
	if on:
		_node._murmur.play()
	else:
		_node._murmur.stop()


static func set_volume(volume: float) -> void:
	AudioServer.set_bus_mute(0, volume <= 0.01)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.01)))


## The sound a delivery makes.
static func for_ball(e: Dictionary) -> String:
	if not e.wicket.is_empty():
		return "wicket"
	if e.runs == 6:
		return "six"
	if e.runs == 4 and e.boundary:
		return "four"
	if e.extra == "wd":
		return ""
	return "hit" if e.runs > 0 else "dot"


# --- making the samples --------------------------------------------------------------

## A bat's knock: a short woody tone under a click of noise.
static func _bat(rng: RandomNumberGenerator, length: float, level: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(length * RATE))
	for i in out.size():
		var t := float(i) / RATE
		var tone := sin(TAU * 620.0 * t) * 0.6 + sin(TAU * 1130.0 * t) * 0.3
		out[i] = (tone * exp(-t * 60.0) + rng.randf_range(-1.0, 1.0) * exp(-t * 220.0)) * level
	return out


## Ball into stumps: two quick knocks and a rattle.
static func _stumps(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(0.3 * RATE))
	for start: float in [0.0, 0.035, 0.09]:
		var pitch := rng.randf_range(850.0, 1500.0)
		for i in range(int(start * RATE), out.size()):
			var t := float(i) / RATE - start
			out[i] += (sin(TAU * pitch * t) * 0.5 + rng.randf_range(-0.4, 0.4)) * exp(-t * 45.0) * 0.8
	return out


## A crowd: band-limited noise that wavers like many voices, swelling over `rise` seconds
## and dying away (or steady, for a loop).
static func _cheer(rng: RandomNumberGenerator, length: float, level: float, rise: float, fades := true) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(length * RATE))
	var low := 0.0
	var high := 0.0
	for i in out.size():
		var t := float(i) / RATE
		low += (rng.randf_range(-1.0, 1.0) - low) * 0.22
		high += (low - high) * 0.03
		var waver := 0.8 + 0.2 * sin(TAU * 2.0 / length * 3.0 * t) * sin(TAU * 1.0 / length * 7.0 * t)
		var envelope := 1.0
		if fades:
			envelope = minf(t / maxf(rise, 0.02), 1.0) * pow(1.0 - t / length, 1.4)
		out[i] = (low - high) * 2.2 * waver * envelope * level
	return out


static func _mix(a: PackedFloat32Array, b: PackedFloat32Array) -> PackedFloat32Array:
	var out := a if a.size() >= b.size() else b
	var other := b if a.size() >= b.size() else a
	out = out.duplicate()
	for i in other.size():
		out[i] += other[i]
	return out


static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav
