# Tests for minigames/rocket_boss.gd ("社長ロケット").
# Hold crouch to charge; release launches. Win when the landing floor is within 1 of the target.
extends RefCounted

const SCRIPT_PATH := "res://minigames/rocket_boss.gd"
const STEP := 1.0 / 60.0


func _make(results: Array) -> Node2D:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	m.finished.connect(func(ok: bool) -> void: results.append(ok))
	return m


func _tick(m: Node2D, seconds: float) -> void:
	for i in roundi(seconds / STEP):
		m.advance(STEP)


# Hold needed to land on `floor_no` when releasing as the readout shows it: the release is heard
# RELEASE_LAG_SECONDS late, and the game compensates for that lag.
func _release_for(m: Node2D, floor_no: int) -> float:
	return m.hold_for_floor(floor_no) + m.RELEASE_LAG_SECONDS


# Rules card (2 s), then press, hold `seconds`, release. Leaves the minigame in its flight/outro.
func _launch_with_hold(m: Node2D, seconds: float) -> void:
	_tick(m, 2.0)
	m.handle_command(&"crouch", true)
	_tick(m, seconds)
	m.handle_command(&"crouch", false)


func test_hold_for_target_floor_wins() -> String:
	var results: Array = []
	var m := _make(results)
	_launch_with_hold(m, _release_for(m, m.target_floor))
	_tick(m, 3.2)
	m.free()
	return "" if results == [true] else "expected [true], got %s" % str(results)


func test_within_one_floor_wins() -> String:
	for off in [-1, 1]:
		var results: Array = []
		var m := _make(results)
		_launch_with_hold(m, _release_for(m, m.target_floor + off))
		_tick(m, 3.2)
		m.free()
		if results != [true]:
			return "floor offset %d expected [true], got %s" % [off, str(results)]
	return ""


func test_overshoot_loses() -> String:
	var results: Array = []
	var m := _make(results)
	_launch_with_hold(m, _release_for(m, m.target_floor + 3))
	_tick(m, 3.2)
	m.free()
	return "" if results == [false] else "expected [false] overshoot, got %s" % str(results)


func test_undershoot_loses() -> String:
	var results: Array = []
	var m := _make(results)
	_launch_with_hold(m, _release_for(m, m.target_floor - 3))
	_tick(m, 3.2)
	m.free()
	return "" if results == [false] else "expected [false] undershoot, got %s" % str(results)


func test_overheat_loses() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_command(&"crouch", true)
	_tick(m, 5.0)
	_tick(m, 2.5)
	m.free()
	return "" if results == [false] else "expected [false] on overheat, got %s" % str(results)


func test_no_press_times_out_at_12s() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0 + 11.9)
	if not results.is_empty():
		m.free()
		return "fired before 12 s of play: %s" % str(results)
	_tick(m, 0.2)
	_tick(m, 2.5)
	m.free()
	return "" if results == [false] else "expected [false] after timeout, got %s" % str(results)


func test_rules_card_ignores_input() -> String:
	# A press during the 2 s card must not start a charge; the release afterwards must not launch.
	var results: Array = []
	var m := _make(results)
	m.handle_command(&"crouch", true)
	_tick(m, 2.0)
	m.handle_command(&"crouch", false)
	_tick(m, 0.5)
	m.free()
	return "" if results.is_empty() else "input during rules card affected result: %s" % str(results)


func test_no_result_before_flight_and_outro_finish() -> String:
	var results: Array = []
	var m := _make(results)
	_launch_with_hold(m, _release_for(m, m.target_floor))
	_tick(m, 0.5)
	if not results.is_empty():
		m.free()
		return "emitted during flight: %s" % str(results)
	_tick(m, 3.0)
	m.free()
	return "" if results == [true] else "expected [true] after outro, got %s" % str(results)


func test_status_shows_overheat_countdown_while_charging() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_command(&"crouch", true)
	_tick(m, 3.0)
	var text: String = m.status_text()
	m.free()
	return "" if text == "オーバーヒートまで 2.0 秒" else "overheat countdown was '%s'" % text


func test_status_shows_timeout_countdown_while_waiting() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0 + 5.0)
	var text: String = m.status_text()
	m.free()
	return "" if text == "じかんぎれまで 7.0 秒" else "timeout countdown was '%s'" % text


func test_big_jump_and_stop_commands_do_not_launch() -> String:
	# ん emits big_jump and え emits stop alongside their sounds; this game uses only the お command.
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_command(&"big_jump", true)
	m.handle_command(&"stop", true)
	_tick(m, 1.0)
	m.free()
	return "" if results.is_empty() else "big_jump/stop affected result: %s" % str(results)


func test_other_commands_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	m.handle_command(&"jump", true)
	m.handle_command(&"turn", true)
	_tick(m, 1.0)
	m.free()
	return "" if results.is_empty() else "non-crouch command affected result: %s" % str(results)


func test_finished_emitted_once() -> String:
	var results: Array = []
	var m := _make(results)
	_launch_with_hold(m, _release_for(m, m.target_floor))
	_tick(m, 4.0)
	m.handle_command(&"crouch", true)
	m.handle_command(&"crouch", false)
	m.handle_sound(&"a", true)
	_tick(m, 10.0)
	m.free()
	return "" if results == [true] else "expected exactly one [true], got %s" % str(results)


func test_handle_sound_does_nothing() -> String:
	var results: Array = []
	var m := _make(results)
	_tick(m, 2.0)
	for label in [&"a", &"i", &"u", &"e", &"o", &"ya", &"yu", &"yo", &"n", &"shi"]:
		m.handle_sound(label, true)
	_tick(m, 15.0)  # 12 s play limit, then the 2 s outro
	m.free()
	return "" if results == [false] else "sounds changed result: %s" % str(results)


func test_declares_no_sounds() -> String:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	var n: int = m.SOUNDS.size()
	m.free()
	return "" if n == 0 else "expected no sounds, got %d" % n


func test_floor_mapping_round_trips() -> String:
	var m: Node2D = load(SCRIPT_PATH).new()
	for f in range(1, 31):
		var got: int = m.floor_for_hold(m.hold_for_floor(f))
		if got != f:
			m.free()
			return "floor %d maps back to %d" % [f, got]
	m.free()
	return ""
