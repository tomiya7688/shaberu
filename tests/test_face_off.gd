# Tests for minigames/face_off.gd. Timeline: 2 s rules, then "や" to start (8 s limit), then
# 5 rounds of: 1.0 s wind-up, finger lands, 0.3 s grace for a flip (covers ~200 ms voice latency),
# 0.8 s pause. 3 hits lose; a round with at most 2 hits overall wins.
extends RefCounted

const SCRIPT_PATH := "res://minigames/face_off.gd"


func _make(results: Array) -> Node2D:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	m.finished.connect(func(ok: bool) -> void: results.append(ok))
	return m


# Starts the game (rules card, then や). Returns the head state (false = facing left).
func _start(m: Node2D) -> void:
	m.advance(2.0)
	m.handle_command(&"turn", true)


# A round played perfectly: flips only when the face is in the finger's path. Returns new head state.
func _perfect_round(m: Node2D, pointing_right: bool, head_right: bool) -> bool:
	m.advance(0.5)
	if head_right == pointing_right:
		m.handle_command(&"turn", true)
		head_right = not head_right
	m.advance(0.5)  # wind-up ends, finger lands
	m.advance(0.3)  # grace ends, resolved
	m.advance(0.8)  # pause
	return head_right


func _round_no_flip(m: Node2D) -> void:
	m.advance(1.0)
	m.advance(0.3)
	m.advance(0.8)


func test_perfect_player_wins() -> String:
	var results: Array = []
	var m := _make(results)
	m.directions = [true, false, true, true, false]
	_start(m)
	var head := false
	for d in m.directions.slice(0, 4):
		head = _perfect_round(m, d, head)
	if not results.is_empty():
		m.free()
		return "finished before the last round: %s" % str(results)
	_perfect_round(m, m.directions[4], head)
	m.free()
	return "" if results == [true] else "expected [true], got %s" % str(results)


func test_three_hits_lose_before_last_round() -> String:
	var results: Array = []
	var m := _make(results)
	m.directions = [false, false, false, false, false]
	_start(m)
	_round_no_flip(m)
	_round_no_flip(m)
	if not results.is_empty() or m.hits != 2:
		m.free()
		return "after 2 hits: results %s, hits %d" % [str(results), m.hits]
	_round_no_flip(m)
	m.free()
	return "" if results == [false] else "expected [false] after 3 hits, got %s" % str(results)


func test_no_start_times_out_after_8s() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.advance(7.9)
	if not results.is_empty():
		m.free()
		return "fired before 8 s without a start: %s" % str(results)
	m.advance(0.2)
	m.free()
	return "" if results == [false] else "expected [false] after 8 s, got %s" % str(results)


func test_start_during_rules_card_is_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(0.5)
	m.handle_command(&"turn", true)  # rules card still up: must not start the game
	m.advance(1.5)  # rules end at 2.0 s
	m.advance(7.5)  # 7.5 s of waiting, still under the 8 s limit
	if not results.is_empty():
		m.free()
		return "rules-card や started the game: %s" % str(results)
	m.advance(0.6)  # 8.1 s of waiting: timeout
	m.free()
	return "" if results == [false] else "expected [false] from timeout, got %s" % str(results)


func test_flip_within_grace_counts() -> String:
	var results: Array = []
	var m := _make(results)
	m.directions = [false, false, false, false, false]
	_start(m)
	m.advance(1.2)  # finger is out (POINT), inside the grace window
	m.handle_command(&"turn", true)  # face now right: dodges the left point
	m.advance(0.2)  # grace ends at 1.3 s
	m.free()
	return "" if results.is_empty() else "unexpected result: %s" % str(results)


func test_flip_after_grace_is_too_late() -> String:
	var results: Array = []
	var m := _make(results)
	m.directions = [false, false, false, false, false]
	_start(m)
	m.advance(1.35)  # grace is over; the hit has landed
	var hits_before: int = m.hits
	m.handle_command(&"turn", true)  # too late: must be ignored
	m.advance(0.5)
	var hits: int = m.hits
	m.free()
	if hits_before != 1 or hits != 1:
		return "expected 1 hit with a late flip, got %d / %d" % [hits_before, hits]
	return ""


func test_finished_emitted_once() -> String:
	var results: Array = []
	var m := _make(results)
	m.directions = [true, true, true, true, true]
	_start(m)
	var head := false
	for i in 5:
		head = _perfect_round(m, true, head)
	m.handle_command(&"turn", true)
	m.advance(10.0)
	m.free()
	return "" if results == [true] else "expected exactly one [true], got %s" % str(results)


func test_sound_labels_do_not_flip_the_face() -> String:
	# A vowel is not the や command: the face must stay put, so the left point lands.
	var results: Array = []
	var m := _make(results)
	m.directions = [false, false, false, false, false]
	_start(m)
	m.handle_sound(&"i", true)
	m.advance(1.35)
	var hits: int = m.hits
	m.free()
	return "" if hits == 1 else "sound label flipped the face: %d hits" % hits


func test_doing_nothing_always_loses() -> String:
	# Generated sequences (no explicit directions): a player who never says や must lose.
	for trial in 20:
		var results: Array = []
		var m := _make(results)
		_start(m)
		var left := 0
		for d in m.directions:
			if not bool(d):
				left += 1
		if left < 3:
			m.free()
			return "generated sequence has only %d left-pointing rounds: %s" % [left, str(m.directions)]
		for r in 5:
			if not results.is_empty():
				break
			_round_no_flip(m)
		m.free()
		if results != [false]:
			return "doing nothing did not lose: %s directions %s" % [str(results), str(m.directions)]
	return ""
