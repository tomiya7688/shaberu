# Tests for minigames/lullaby_monster.gd ("寝かしつけ怪獣").
# Rage starts at 50, rises 6/s. shi: -10. n held: -16/s. a wakes Dad: -20/s for 4 s.
# Win at rage 0; lose at rage 100 or after 14 s.
extends RefCounted

const SCRIPT_PATH := "res://minigames/lullaby_monster.gd"
const STEP := 1.0 / 60.0


func _make(results: Array) -> Node2D:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	m.finished.connect(func(ok: bool) -> void: results.append(ok))
	return m


func _tick(m: Node2D, seconds: float) -> void:
	for i in roundi(seconds / STEP):
		m.advance(STEP)


func test_humming_calms_to_zero_and_wins() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_sound(&"n", true)
	_tick(m, 5.5)
	m.handle_sound(&"n", false)
	_tick(m, 2.5)
	m.free()
	return "" if results == [true] else "expected [true] from humming, got %s" % str(results)


func test_dad_rocking_calms_and_wins() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_sound(&"a", true)
	_tick(m, 4.0)
	_tick(m, 2.5)
	m.free()
	return "" if results == [true] else "expected [true] via Dad, got %s" % str(results)


func test_shi_presses_calm_to_zero() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	for i in 5:
		m.handle_sound(&"shi", true)
	_tick(m, 2.5)
	m.free()
	return "" if results == [true] else "five shi expected [true], got %s" % str(results)


func test_ignoring_it_roars_and_loses() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	_tick(m, 9.0)  # rage hits 100 at about 8.3 s
	if not results.is_empty():
		var first: Array = results.duplicate()
		m.free()
		return "emitted before outro: %s" % str(first)
	_tick(m, 2.5)
	m.free()
	return "" if results == [false] else "expected [false] on roar, got %s" % str(results)


func test_keeping_rage_mid_times_out() -> String:
	# One shi every 2 s: rage rises 12 and falls 10 each cycle, so it never reaches 0 or 100.
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	for i in 6:
		_tick(m, 2.0)
		m.handle_sound(&"shi", true)
	_tick(m, 2.0)  # play reaches 14 s
	if not results.is_empty():
		m.free()
		return "emitted before outro: %s" % str(results)
	_tick(m, 2.5)
	m.free()
	return "" if results == [false] else "expected [false] on timeout, got %s" % str(results)


func test_rules_card_ignores_sounds() -> String:
	# If the 50-point start rose from rules-card sounds, the rage would differ at play 1 s.
	var results: Array = []
	var m := _make(results)
	m.handle_sound(&"n", true)
	m.handle_sound(&"shi", true)
	m.handle_sound(&"a", true)
	_tick(m, 2.0)
	_tick(m, 1.0)
	var rage: float = m.current_rage()
	m.free()
	if not results.is_empty():
		return "rules sounds finished the game: %s" % str(results)
	return "" if absf(rage - 56.0) < 0.5 else "rules sounds changed rage: %.2f" % rage


func test_release_of_hum_stops_it() -> String:
	# Hum 0.5 s: 50 + 6*1.5 - 16*0.5 = 51.
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_sound(&"n", true)
	_tick(m, 0.5)
	m.handle_sound(&"n", false)
	_tick(m, 1.0)
	var rage: float = m.current_rage()
	m.free()
	return "" if absf(rage - 51.0) < 0.5 else "expected rage 51, got %.2f" % rage


func test_finished_emitted_once() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	for i in 5:
		m.handle_sound(&"shi", true)
	_tick(m, 1.0)
	m.handle_sound(&"n", true)
	m.handle_sound(&"a", true)
	m.handle_sound(&"shi", true)
	_tick(m, 10.0)
	m.free()
	return "" if results == [true] else "expected exactly one [true], got %s" % str(results)


func test_commands_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_command(&"jump", true)
	m.handle_command(&"crouch", true)
	m.handle_command(&"turn", true)
	_tick(m, 1.0)
	var rage: float = m.current_rage()
	m.free()
	if not results.is_empty():
		return "voice commands finished the game: %s" % str(results)
	return "" if absf(rage - 56.0) < 0.5 else "voice commands changed rage: %.2f" % rage


func test_declares_lullaby_sounds() -> String:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	var sounds: Array = m.SOUNDS.duplicate()
	m.free()
	return "" if sounds == [&"shi", &"n", &"a"] else "SOUNDS is %s" % str(sounds)
