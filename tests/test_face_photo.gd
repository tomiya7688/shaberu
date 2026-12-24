# Tests for minigames/face_photo.gd. 2 s rules, then 5 rounds: 0.8 s cue, 1.8 s shoot window,
# 0.6 s result. The FIRST vowel said in the shoot window decides the shot: the shown vowel takes
# the photo; any other vowel, or silence until the window closes, is a strike. 3 strikes lose;
# clearing all 5 rounds with fewer than 3 strikes wins.
extends RefCounted

const SCRIPT_PATH := "res://minigames/face_photo.gd"


func _make(results: Array) -> Node2D:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	m.finished.connect(func(ok: bool) -> void: results.append(ok))
	return m


# Cue, then say `vowel` (empty = say nothing, so the window runs out), then the result pause.
func _round(m: Node2D, vowel: StringName) -> void:
	m.advance(0.8)
	if vowel != &"":
		m.handle_sound(vowel, true)
		m.advance(0.6)  # decided: straight to the result
		return
	m.advance(1.8)  # shoot window ends with no vowel: a strike
	m.advance(0.6)


func test_clearing_all_rounds_wins() -> String:
	var results: Array = []
	var m := _make(results)
	m.targets = [&"i", &"u", &"e", &"o", &"i"]
	m.advance(2.0)
	for v in [&"i", &"u", &"e", &"o"]:
		if not results.is_empty():
			m.free()
			return "finished before the last round: %s" % str(results)
		_round(m, v)
	_round(m, &"i")
	m.free()
	return "" if results == [true] else "expected [true], got %s" % str(results)


func test_wrong_first_vowel_is_a_strike() -> String:
	var results: Array = []
	var m := _make(results)
	m.targets = [&"i", &"i", &"i", &"i", &"i"]
	m.advance(2.0)
	m.advance(0.8)
	m.handle_sound(&"u", true)  # wrong: decides the shot as a miss
	var strikes: int = m.strikes
	m.handle_sound(&"i", true)  # too late: the result is already showing
	m.advance(0.6)
	var after: int = m.strikes
	m.free()
	if strikes != 1 or after != 1:
		return "expected 1 strike, got %d then %d" % [strikes, after]
	return "" if results.is_empty() else "unexpected result: %s" % str(results)


func test_saying_every_vowel_fast_does_not_win() -> String:
	# Spamming all four vowels in one window: only the first one counts.
	var results: Array = []
	var m := _make(results)
	m.targets = [&"e", &"e", &"e", &"e", &"e"]
	m.advance(2.0)
	m.advance(0.8)
	for v in [&"i", &"u", &"e", &"o"]:
		m.handle_sound(v, true)
		m.advance(0.1)
	var strikes: int = m.strikes
	m.free()
	return "" if strikes == 1 and results.is_empty() else "spam: strikes %d, results %s" % [strikes, str(results)]


func test_three_strikes_lose() -> String:
	var results: Array = []
	var m := _make(results)
	m.targets = [&"i", &"i", &"i", &"i", &"i"]
	m.advance(2.0)
	_round(m, &"")
	_round(m, &"")
	if not results.is_empty() or m.strikes != 2:
		m.free()
		return "after 2 strikes: results %s, strikes %d" % [str(results), m.strikes]
	_round(m, &"")
	m.free()
	return "" if results == [false] else "expected [false] after 3 strikes, got %s" % str(results)


func test_no_vowel_in_window_is_a_strike_not_a_loss_yet() -> String:
	var results: Array = []
	var m := _make(results)
	m.targets = [&"e", &"e", &"e", &"e", &"e"]
	m.advance(2.0)
	m.advance(0.8)
	m.advance(1.7)  # 1.7 s into the 1.8 s window: still open
	if m.strikes != 0 or not results.is_empty():
		m.free()
		return "timed out early: strikes %d, results %s" % [m.strikes, str(results)]
	m.advance(0.2)  # window ends
	var strikes: int = m.strikes
	m.free()
	return "" if strikes == 1 and results.is_empty() else "expected 1 strike, got %d" % strikes


func test_vowels_during_cue_do_not_count() -> String:
	var results: Array = []
	var m := _make(results)
	m.targets = [&"i", &"i", &"i", &"i", &"i"]
	m.advance(2.0)
	m.handle_sound(&"i", true)  # during the cue: only changes the face
	m.advance(0.4)
	var strikes: int = m.strikes
	m.free()
	return "" if strikes == 0 and results.is_empty() else "cue vowel decided the shot: strikes %d, results %s" % [strikes, str(results)]


func test_other_sounds_are_not_a_vowel() -> String:
	# あ is not one of the photo vowels: it must neither match nor strike.
	var results: Array = []
	var m := _make(results)
	m.targets = [&"i", &"i", &"i", &"i", &"i"]
	m.advance(2.0)
	m.advance(0.8)
	m.handle_sound(&"a", true)
	m.advance(0.5)
	var strikes: int = m.strikes
	m.free()
	return "" if strikes == 0 and results.is_empty() else "あ affected the shot: strikes %d, results %s" % [strikes, str(results)]


func test_finished_emitted_once() -> String:
	var results: Array = []
	var m := _make(results)
	m.targets = [&"o", &"o", &"o", &"o", &"o"]
	m.advance(2.0)
	for i in 5:
		_round(m, &"o")
	m.handle_sound(&"i", true)
	m.advance(10.0)
	m.free()
	return "" if results == [true] else "expected exactly one [true], got %s" % str(results)
