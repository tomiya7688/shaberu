# Tests for minigames/angry_statue.gd. Timeline: 2 s rules, then play. The statue faces away for
# 2.5 s and looks (eyes open) for 1.5 s, repeating. Crouch ("お") must be held during the look
# (after a 0.25 s grace). 5 steps (あ = jump) while it faces away wins; 15 s of play is a timeout.
extends RefCounted

const SCRIPT_PATH := "res://minigames/angry_statue.gd"


func _make(results: Array) -> Node2D:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	m.finished.connect(func(ok: bool) -> void: results.append(ok))
	return m


func _jump_n(m: Node2D, n: int) -> void:
	for i in n:
		m.handle_command(&"jump", true)
		m.advance(0.1)


func test_five_steps_while_away_wins() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	_jump_n(m, 4)
	if not results.is_empty():
		m.free()
		return "won after 4 steps: %s" % str(results)
	m.handle_command(&"jump", true)
	m.free()
	return "" if results == [true] else "expected [true] after 5 steps, got %s" % str(results)


func test_moving_while_statue_looks_loses() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.handle_command(&"crouch", true)
	m.advance(2.5)  # eyes open now
	m.handle_command(&"jump", true)
	m.free()
	return "" if results == [false] else "expected [false], got %s" % str(results)


func test_not_crouching_during_look_loses_after_grace() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.advance(2.5)  # look starts, no crouch
	m.advance(0.2)
	if not results.is_empty():
		m.free()
		return "caught inside the 0.25 s grace: %s" % str(results)
	m.advance(0.1)
	m.free()
	return "" if results == [false] else "expected [false] after grace, got %s" % str(results)


func test_rock_through_look_then_steps_wins() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.handle_command(&"crouch", true)
	m.advance(4.0)  # one full away + look cycle, held the whole time
	if not results.is_empty():
		m.free()
		return "ended during the held cycle: %s" % str(results)
	m.advance(0.1)
	_jump_n(m, 5)
	m.free()
	return "" if results == [true] else "expected [true], got %s" % str(results)


func test_timeout_at_15s_of_play() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.handle_command(&"crouch", true)  # stay a rock so only the clock can end it
	m.advance(14.9)
	if not results.is_empty():
		m.free()
		return "fired before 15 s of play: %s" % str(results)
	m.advance(0.2)
	m.free()
	return "" if results == [false] else "expected [false] at 15 s, got %s" % str(results)


func test_jumps_during_rules_do_not_count() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(0.5)
	_jump_n(m, 5)
	m.advance(1.5)  # rules card ends
	_jump_n(m, 4)
	if not results.is_empty():
		m.free()
		return "counted rules-card jumps: %s" % str(results)
	m.handle_command(&"jump", true)
	m.free()
	return "" if results == [true] else "expected [true], got %s" % str(results)


func test_finished_emitted_once() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	_jump_n(m, 5)
	m.handle_command(&"crouch", true)
	m.advance(20.0)
	m.handle_command(&"jump", true)
	m.handle_sound(&"o", true)
	m.free()
	return "" if results == [true] else "expected exactly one [true], got %s" % str(results)


func test_sound_labels_are_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.handle_command(&"crouch", true)  # stay a rock so only sound labels could end the game
	m.handle_sound(&"a", true)
	m.handle_sound(&"i", true)
	m.handle_sound(&"o", true)  # crouch is a command here; a sound label must not count as a step
	m.advance(14.0)
	var early: Array = results.duplicate()
	m.free()
	return "" if early.is_empty() else "sound labels acted: %s" % str(early)
