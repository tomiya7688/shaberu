# Tests for minigames/balloon_uncle.gd ("膨らむおじさん").
# Each jump (あ) pumps; turn (や) stops. Target band 1.95..2.3; burst at 2.45.
extends RefCounted

const SCRIPT_PATH := "res://minigames/balloon_uncle.gd"
const STEP := 1.0 / 60.0


func _make(results: Array) -> Node2D:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	m.finished.connect(func(ok: bool) -> void: results.append(ok))
	return m


func _tick(m: Node2D, seconds: float) -> void:
	for i in roundi(seconds / STEP):
		m.advance(STEP)


# Pumps spaced past the 0.3 s debounce, so each one counts.
func _pump(m: Node2D, times: int) -> void:
	for i in times:
		m.handle_command(&"jump", true)
		_tick(m, 0.35)


func test_stop_inside_band_wins() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	_pump(m, 7)
	m.handle_command(&"turn", true)
	_tick(m, 2.5)
	m.free()
	return "" if results == [true] else "expected [true], got %s" % str(results)


func test_stop_too_small_loses() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	_pump(m, 6)
	m.handle_command(&"turn", true)
	_tick(m, 2.5)
	m.free()
	return "" if results == [false] else "expected [false] too small, got %s" % str(results)


func test_stop_too_big_bursts_and_loses() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	_pump(m, 9)
	m.handle_command(&"turn", true)
	_tick(m, 2.5)
	m.free()
	return "" if results == [false] else "expected [false] too big, got %s" % str(results)


func test_pumping_past_burst_loses() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	_pump(m, 10)
	if not results.is_empty():
		m.free()
		return "emitted before outro: %s" % str(results)
	_tick(m, 2.5)
	m.free()
	return "" if results == [false] else "expected [false] on burst, got %s" % str(results)


func test_no_stop_times_out() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	_pump(m, 3)
	_tick(m, 15.0)
	if not results.is_empty():
		m.free()
		return "emitted before outro: %s" % str(results)
	_tick(m, 2.5)
	m.free()
	return "" if results == [false] else "expected [false] on timeout, got %s" % str(results)


func test_rules_card_ignores_pumps() -> String:
	# Seven pumps during the card would reach the band if counted; they must not be.
	var results: Array = []
	var m := _make(results)
	for i in 7:
		m.handle_command(&"jump", true)  # all at once, during the card
	_tick(m, 2.0)
	m.handle_command(&"turn", true)
	_tick(m, 2.5)
	m.free()
	return "" if results == [false] else "pumps during rules card counted: %s" % str(results)


func test_release_does_not_pump_or_stop() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	for i in 7:
		m.handle_command(&"jump", false)
	m.handle_command(&"turn", false)
	_tick(m, 1.0)
	var size: float = m.current_size()
	m.free()
	if not results.is_empty():
		return "release affected result: %s" % str(results)
	return "" if is_equal_approx(size, 1.0) else "release pumped the balloon: %f" % size


func test_other_commands_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_command(&"crouch", true)
	m.handle_command(&"crouch", true)
	_tick(m, 1.0)
	var size: float = m.current_size()
	m.free()
	if not results.is_empty():
		return "crouch affected result: %s" % str(results)
	return "" if is_equal_approx(size, 1.0) else "crouch pumped the balloon: %f" % size


func test_finished_emitted_once() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	_pump(m, 7)
	m.handle_command(&"turn", true)
	_tick(m, 2.5)
	_pump(m, 3)
	m.handle_command(&"turn", true)
	_tick(m, 10.0)
	m.free()
	return "" if results == [true] else "expected exactly one [true], got %s" % str(results)


func test_handle_sound_does_nothing() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	for label in [&"a", &"i", &"u", &"e", &"o", &"ya", &"yu", &"yo", &"n", &"shi"]:
		m.handle_sound(label, true)
	_pump(m, 7)
	m.handle_command(&"turn", true)
	_tick(m, 2.5)
	m.free()
	return "" if results == [true] else "sounds changed result: %s" % str(results)


func test_flicker_within_debounce_counts_once() -> String:
	# Three reports of one あ inside 0.2 s are a single pump: size 1.15, not 1.45.
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_command(&"jump", true)
	_tick(m, 0.1)
	m.handle_command(&"jump", true)
	_tick(m, 0.1)
	m.handle_command(&"jump", true)
	var size: float = m.current_size()
	m.free()
	return "" if absf(size - 1.15) < 0.001 else "flicker counted as pumps: size %f" % size


func test_pumps_0_3s_apart_each_count() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_command(&"jump", true)
	_tick(m, 0.3)
	m.handle_command(&"jump", true)
	var size: float = m.current_size()
	m.free()
	return "" if absf(size - 1.3) < 0.001 else "pumps 0.3 s apart: size %f, expected 1.3" % size


func test_big_jump_and_sounds_do_not_pump() -> String:
	# ん emits big_jump and あ also emits a sound; the balloon is on the あ jump command only.
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_command(&"big_jump", true)
	m.handle_sound(&"a", true)
	m.handle_sound(&"n", true)
	var size: float = m.current_size()
	m.free()
	return "" if absf(size - 1.0) < 0.001 else "big_jump/sounds pumped: size %f" % size


func test_declares_no_sounds() -> String:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	var n: int = m.SOUNDS.size()
	m.free()
	return "" if n == 0 else "expected no sounds, got %d" % n


func test_band_sizes_are_as_designed() -> String:
	var m: Node2D = load(SCRIPT_PATH).new()
	m.handle_command(&"jump", true)  # ignored: still in the rules card
	m.free()
	var results: Array = []
	m = _make(results)
	_tick(m, 2.0)
	_pump(m, 7)
	var s7: float = m.current_size()
	m.free()
	return "" if absf(s7 - 2.05) < 0.001 else "7 pumps expected 2.05, got %f" % s7
