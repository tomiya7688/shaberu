# Tests for minigames/cow_audition.gd. Three auditions with targets 1.5 / 2.5 / 3.5 s (tolerance
# 0.4 s). Each: 1.0 s cue, お (sound "o") must start within 3.0 s, held length judged on release,
# capped at 6.0 s. 2 passes win, 2 fails lose; decided at the verdict that settles it.
extends RefCounted

const SCRIPT_PATH := "res://minigames/cow_audition.gd"


func _make(results: Array) -> Node2D:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	m.finished.connect(func(ok: bool) -> void: results.append(ok))
	return m


# One audition: cue, a short wait, moo for `hold` seconds, release. Then the 0.8 s verdict.
func _audition(m: Node2D, hold: float) -> void:
	m.advance(1.0)
	m.advance(0.2)
	m.handle_sound(&"o", true)
	m.advance(hold)
	m.handle_sound(&"o", false)


func test_two_passes_win_before_third_audition() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	_audition(m, 1.5)
	m.advance(0.8)
	_audition(m, 2.5)
	m.free()
	return "" if results == [true] else "expected [true] after two passes, got %s" % str(results)


func test_two_fails_lose() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	_audition(m, 0.5)  # too short
	m.advance(0.8)
	if not results.is_empty():
		m.free()
		return "lost after one fail: %s" % str(results)
	_audition(m, 0.5)
	m.free()
	return "" if results == [false] else "expected [false], got %s" % str(results)


func test_no_shows_time_out_and_lose() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.advance(1.0)
	m.advance(2.9)  # still inside the 3 s wait
	if not results.is_empty():
		m.free()
		return "failed before the 3 s wait limit: %s" % str(results)
	m.advance(0.1)  # first no-show
	m.advance(0.8)
	m.advance(1.0)
	m.advance(3.0)  # second no-show
	m.free()
	return "" if results == [false] else "expected [false] after two no-shows, got %s" % str(results)


func test_holding_past_cap_fails_and_release_is_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.advance(1.0)
	m.advance(0.2)
	m.handle_sound(&"o", true)
	m.advance(7.0)  # auto-fails at 6.0 s
	if not results.is_empty():
		m.free()
		return "emitted before the verdict was decided: %s" % str(results)
	m.handle_sound(&"o", false)  # ignored after the verdict
	m.advance(0.8)
	_audition(m, 2.5)
	m.advance(0.8)
	_audition(m, 3.5)
	m.free()
	return "" if results == [true] else "expected [true] (fail, pass, pass), got %s" % str(results)


func test_finished_emitted_once() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	_audition(m, 1.5)
	m.advance(0.8)
	_audition(m, 2.5)
	m.handle_sound(&"o", true)
	m.handle_sound(&"o", false)
	m.advance(10.0)
	m.free()
	return "" if results == [true] else "expected exactly one [true], got %s" % str(results)


func test_press_during_cue_does_not_start_the_moo() -> String:
	# The cue screen does not ask for お, so an early press is ignored: the game stays in the
	# wait phase (enum value 2 = WAIT_PRESS) and no hold is measured.
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.advance(0.5)  # cue
	m.handle_sound(&"o", true)
	m.advance(0.6)  # cue ends at 1.0 s; the press was not a hold
	var phase: int = m._phase
	m.free()
	return "" if phase == 2 and results.is_empty() else "early press started the moo: phase %d" % phase
