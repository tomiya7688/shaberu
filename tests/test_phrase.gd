# Tests for PhraseMatcher: a sound sequence completes when each sound follows within max_gap seconds.
extends RefCounted


func _seq(labels: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for l in labels:
		out.append(l)
	return out


func _feed_all(m: PhraseMatcher, steps: Array) -> bool:
	# steps: [label, time]; returns true if any feed completed the phrase.
	var done := false
	for s in steps:
		if m.feed(s[0], s[1]):
			done = true
	return done


func test_completes_on_full_sequence() -> String:
	var m := PhraseMatcher.new(_seq([&"a", &"o", &"i"]), 0.6)
	var last := m.feed(&"a", 0.0)
	last = m.feed(&"o", 0.2) or last
	var done := m.feed(&"i", 0.4)
	return "" if done and not last else "expected completion on final sound"


func test_gap_longer_than_max_resets() -> String:
	var m := PhraseMatcher.new(_seq([&"a", &"o", &"i"]), 0.6)
	m.feed(&"a", 0.0)
	m.feed(&"o", 1.0)  # 1.0 s after a: too late, progress resets
	var done := m.feed(&"i", 1.2)
	return "" if not done else "phrase completed across a long gap"


func test_wrong_sound_resets() -> String:
	var m := PhraseMatcher.new(_seq([&"a", &"o", &"i"]), 0.6)
	var done := _feed_all(m, [[&"a", 0.0], [&"u", 0.1], [&"o", 0.2], [&"i", 0.3]])
	return "" if not done else "phrase completed after a wrong sound"


func test_first_sound_restarts() -> String:
	var m := PhraseMatcher.new(_seq([&"a", &"o", &"i"]), 0.6)
	var done := _feed_all(m, [[&"a", 0.0], [&"a", 0.1], [&"o", 0.2], [&"i", 0.3]])
	return "" if done else "restart on first sound did not complete"


func test_completion_resets_progress() -> String:
	var m := PhraseMatcher.new(_seq([&"a", &"o", &"i"]), 0.6)
	_feed_all(m, [[&"a", 0.0], [&"o", 0.1], [&"i", 0.2]])
	var done := m.feed(&"i", 0.3)
	return "" if not done else "progress not reset after completion"


func test_empty_label_is_ignored() -> String:
	var m := PhraseMatcher.new(_seq([&"a", &"o", &"i"]), 0.6)
	var done := _feed_all(m, [[&"a", 0.0], [&"", 0.05], [&"o", 0.1], [&"i", 0.2]])
	return "" if done else "silence broke the phrase"


func test_reset_clears_progress() -> String:
	var m := PhraseMatcher.new(_seq([&"a", &"o", &"i"]), 0.6)
	m.feed(&"a", 0.0)
	m.feed(&"o", 0.1)
	m.reset()
	var done := m.feed(&"i", 0.2)
	return "" if not done else "reset did not clear progress"
