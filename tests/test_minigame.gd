# Tests for minigames/hold_voice.gd (Task 4).
# Hold crouch ("う") and release as close as possible to 3.0 s.
extends RefCounted

const SCRIPT_PATH := "res://minigames/hold_voice.gd"


func _make(results: Array) -> Node2D:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	m.finished.connect(func(ok: bool) -> void: results.append(ok))
	return m


# Press crouch, hold for `seconds`, release. Returns the list of emitted results.
func _hold(seconds: float) -> Array:
	var results: Array = []
	var m := _make(results)
	m.handle_command(&"crouch", true)
	m.advance(seconds)
	m.handle_command(&"crouch", false)
	m.free()
	return results


func test_release_at_3s_succeeds() -> String:
	var r := _hold(3.0)
	return "" if r == [true] else "expected [true], got %s" % str(r)


func test_release_within_half_second_succeeds() -> String:
	var early := _hold(2.5)
	var late := _hold(3.5)
	if early != [true]:
		return "2.5 s expected [true], got %s" % str(early)
	if late != [true]:
		return "3.5 s expected [true], got %s" % str(late)
	return ""


func test_release_at_1s_fails() -> String:
	var r := _hold(1.0)
	return "" if r == [false] else "expected [false], got %s" % str(r)


func test_release_outside_tolerance_fails() -> String:
	var early := _hold(2.4)
	var late := _hold(3.6)
	if early != [false]:
		return "2.4 s expected [false], got %s" % str(early)
	if late != [false]:
		return "3.6 s expected [false], got %s" % str(late)
	return ""


func test_timeout_without_press_fails() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(8.0)
	m.free()
	return "" if results == [false] else "expected [false] at 8 s, got %s" % str(results)


func test_timeout_fires_at_8s_not_before() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(7.9)
	if not results.is_empty():
		m.free()
		return "fired before 8 s: %s" % str(results)
	m.advance(0.2)
	m.free()
	return "" if results == [false] else "expected [false] after 8 s, got %s" % str(results)


func test_holding_past_8s_fails_and_stays_finished() -> String:
	var results: Array = []
	var m := _make(results)
	m.handle_command(&"crouch", true)
	m.advance(8.0)
	m.handle_command(&"crouch", false)
	m.advance(1.0)
	m.free()
	return "" if results == [false] else "expected [false], got %s" % str(results)


func test_no_result_before_release() -> String:
	var results: Array = []
	var m := _make(results)
	m.handle_command(&"crouch", true)
	m.advance(2.0)
	m.free()
	return "" if results.is_empty() else "emitted before release: %s" % str(results)


func test_release_without_press_is_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(1.0)
	m.handle_command(&"crouch", false)
	if not results.is_empty():
		m.free()
		return "release without press emitted %s" % str(results)
	m.handle_command(&"crouch", true)
	m.advance(3.0)
	m.handle_command(&"crouch", false)
	m.free()
	return "" if results == [true] else "expected [true] after later press, got %s" % str(results)


func test_hold_measured_from_press_not_start() -> String:
	# Waiting 2 s before pressing must not count against the 3 s hold.
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.handle_command(&"crouch", true)
	m.advance(3.0)
	m.handle_command(&"crouch", false)
	m.free()
	return "" if results == [true] else "expected [true], got %s" % str(results)


func test_finished_emitted_once() -> String:
	var results: Array = []
	var m := _make(results)
	m.handle_command(&"crouch", true)
	m.advance(3.0)
	m.handle_command(&"crouch", false)
	m.handle_command(&"crouch", false)
	m.handle_command(&"crouch", true)
	m.advance(10.0)
	m.free()
	return "" if results == [true] else "expected exactly one [true], got %s" % str(results)


func test_other_commands_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	m.handle_command(&"jump", true)
	m.handle_command(&"turn", true)
	m.advance(3.0)
	m.handle_command(&"jump", false)
	m.free()
	return "" if results.is_empty() else "non-crouch command affected result: %s" % str(results)


func test_late_press_is_winnable_timeout_restarts_from_press() -> String:
	# No press until 6 s; the 8 s limit restarts from the press, so releasing at 9 s (held 3 s) succeeds.
	var results: Array = []
	var m := _make(results)
	m.advance(6.0)
	m.handle_command(&"crouch", true)
	m.advance(3.0)
	m.handle_command(&"crouch", false)
	m.free()
	return "" if results == [true] else "expected [true], got %s" % str(results)


func test_timeout_8s_after_press_fails() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(6.0)
	m.handle_command(&"crouch", true)
	m.advance(7.9)
	if not results.is_empty():
		m.free()
		return "fired before 8 s after press: %s" % str(results)
	m.advance(0.2)
	m.free()
	return "" if results == [false] else "expected [false] 8 s after press, got %s" % str(results)


func test_sound_labels_do_not_act_as_crouch() -> String:
	# This game only uses the command; the お sound label must not start or release the hold.
	var results: Array = []
	var m := _make(results)
	m.handle_sound(&"o", true)
	m.advance(3.0)
	m.handle_sound(&"o", false)
	m.free()
	return "" if results.is_empty() else "sound label affected the result: %s" % str(results)
