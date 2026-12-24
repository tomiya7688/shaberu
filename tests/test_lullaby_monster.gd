# Tests for minigames/lullaby_monster.gd ("寝かしつけ怪獣").
# Rage starts at 50, rises 6/s. shi: -10 (0.6 s cooldown). n held: -16/s. a wakes Dad: -20/s
# for 4 s, but never below 10. Win needs rage 0 AND both a shi and a hum (held >= 0.5 s).
# Lose at rage 100 or after 14 s. Sounds only: the command channel (jump, big_jump, stop...) is ignored.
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


func test_single_a_cannot_win() -> String:
	# Dad alone floors rage at 10 and then the baby wakes up again: no win, the game ends by roar or time.
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_sound(&"a", true)
	_tick(m, 3.9)  # still rocking: rage held at the floor
	var rage: float = m.current_rage()
	var early: Array = results.duplicate()
	_tick(m, 14.5)  # play limit, then the outro
	m.free()
	if not early.is_empty():
		return "single あ finished the game early: %s" % str(early)
	if rage < 9.9 or rage > 12.0:
		return "Dad did not hold rage at the floor of 10: %.2f" % rage
	return "" if results == [false] else "single あ expected [false] at end, got %s" % str(results)


func test_five_quick_shi_count_once_and_cannot_win() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	for i in 5:
		m.handle_sound(&"shi", true)
	var rage: float = m.current_rage()
	_tick(m, 0.2)
	var quick: Array = results.duplicate()
	_tick(m, 13.0)  # roar at about 10 s, then the outro
	m.free()
	if absf(rage - 40.0) > 0.5:
		return "five quick shi expected one counted (rage 40), got %.2f" % rage
	if not quick.is_empty():
		return "five quick shi finished immediately: %s" % str(quick)
	return "" if results == [false] else "five quick shi expected [false] at end, got %s" % str(results)


func test_shi_cooldown_drops_second_press() -> String:
	# Two shi 0.3 s apart: the second is within the cooldown. Rage = 50 - 10 + 6 * 0.3 = 41.8.
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_sound(&"shi", true)
	_tick(m, 0.3)
	m.handle_sound(&"shi", true)
	var rage: float = m.current_rage()
	m.free()
	return "" if absf(rage - 41.8) < 0.5 else "shi cooldown not applied: rage %.2f" % rage


func test_mix_of_shi_and_hum_wins() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_sound(&"shi", true)
	m.handle_sound(&"n", true)
	_tick(m, 5.0)
	m.handle_sound(&"n", false)
	if not results.is_empty():
		var first: Array = results.duplicate()
		m.free()
		return "emitted before outro: %s" % str(first)
	_tick(m, 2.5)
	m.free()
	return "" if results == [true] else "shi + hum expected [true], got %s" % str(results)


func test_hum_alone_cannot_win() -> String:
	# Hum drains rage to 0 in 5 s, but without a shi it is not the lullaby that works.
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_sound(&"n", true)
	_tick(m, 5.5)
	m.handle_sound(&"n", false)
	var rage: float = m.current_rage()
	m.free()
	if not results.is_empty():
		return "hum alone finished the game: %s" % str(results)
	return "" if rage >= 0.0 else "rage negative"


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


func test_dad_cannot_be_rewoken_while_napping() -> String:
	# After Dad's 4 s rock he naps for 6 s; a second あ in that window must not start another rock.
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_sound(&"a", true)
	_tick(m, 4.2)
	m.handle_sound(&"a", true)
	var rocking: bool = m.is_dad_rocking()
	m.free()
	return "" if not rocking else "Dad rocked again during his nap"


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
	m.handle_sound(&"shi", true)
	m.handle_sound(&"n", true)
	_tick(m, 5.0)
	m.handle_sound(&"n", false)
	_tick(m, 10.0)
	m.handle_sound(&"shi", true)
	m.handle_sound(&"n", true)
	m.handle_sound(&"a", true)
	_tick(m, 10.0)
	m.free()
	return "" if results == [true] else "expected exactly one [true], got %s" % str(results)


func test_command_channel_is_ignored() -> String:
	# あ, ん and え also send jump, big_jump and stop commands; this game is on sounds only.
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_command(&"jump", true)
	m.handle_command(&"big_jump", true)
	m.handle_command(&"stop", true)
	m.handle_command(&"crouch", true)
	m.handle_command(&"turn", true)
	var rage: float = m.current_rage()
	_tick(m, 1.0)
	var dad: bool = m.is_dad_rocking()
	m.free()
	if not results.is_empty():
		return "commands finished the game: %s" % str(results)
	if dad:
		return "jump command woke Dad"
	return "" if absf(rage - 50.0) < 0.5 else "commands changed rage: %.2f" % rage


func test_declares_lullaby_sounds() -> String:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	var sounds: Array = m.SOUNDS.duplicate()
	m.free()
	return "" if sounds == [&"shi", &"n", &"a"] else "SOUNDS is %s" % str(sounds)
