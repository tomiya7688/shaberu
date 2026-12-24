# Tests for minigames/mikoshi_festival.gd ("お祭り神輿").
# Beat k is at 0.9 * (k + 1) s into play; sounds count within 0.35 s. Pattern a, o, i repeats.
extends RefCounted

const SCRIPT_PATH := "res://minigames/mikoshi_festival.gd"
const BEAT := 0.9


func _make(results: Array) -> Node2D:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	m.finished.connect(func(ok: bool) -> void: results.append(ok))
	return m


# Hits beats 0..count-1 exactly on the beat. Returns the play time after the last beat.
func _hit_beats(m: Node2D, count: int) -> float:
	var t := 0.0
	for k in count:
		var bt: float = m.beat_time(k)
		m.advance(bt - t)
		t = bt
		m.handle_sound(m.expected_sound(k), true)
	return t


func test_nine_on_beat_chants_win() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	var t := _hit_beats(m, 9)
	if not results.is_empty():
		m.advance(0.0)
	m.advance(2.5)
	m.free()
	return "" if results == [true] else "expected [true] at beat %.2f, got %s" % [t, str(results)]


func test_four_misses_loses() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.advance(4.0)  # beats 0..3 pass with no sound: 4 misses
	m.advance(2.5)
	m.free()
	return "" if results == [false] else "expected [false] after 4 misses, got %s" % str(results)


func test_wrong_syllable_on_beat_is_a_miss() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	var t := 0.0
	for k in 4:
		var bt: float = m.beat_time(k)
		m.advance(bt - t)
		t = bt
		# A chant syllable, but the wrong one for this beat.
		m.handle_sound(m.PATTERN[(k + 1) % 3], true)
	m.advance(2.5)
	m.free()
	return "" if results == [false] else "4 wrong syllables expected [false], got %s" % str(results)


func test_sounds_away_from_beat_are_ignored() -> String:
	# Four early wrong sounds are off-beat, so they must not count as misses.
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.advance(0.1)
	for i in 4:
		m.handle_sound(&"o", true)  # a chant syllable, but 0.8 s before beat 0
	var t := 0.1
	for k in 9:
		var bt: float = m.beat_time(k)
		m.advance(bt - t)
		t = bt
		m.handle_sound(m.expected_sound(k), true)
	m.advance(2.5)
	m.free()
	return "" if results == [true] else "off-beat sounds were counted: %s" % str(results)


func test_timeout_at_10s() -> String:
	# Seven hits (beats 0..6), then nothing. Beats 7 and 8 are misses; the 10 s limit ends play first.
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	_hit_beats(m, 7)
	m.advance(9.9 - 6.3)
	if not results.is_empty():
		m.free()
		return "fired before 10 s: %s" % str(results)
	m.advance(0.2)
	m.advance(2.5)
	m.free()
	return "" if results == [false] else "expected [false] at timeout, got %s" % str(results)


func test_rules_card_sounds_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	for k in 9:
		m.handle_sound(m.expected_sound(k), true)
	m.advance(2.0)
	m.free()
	return "" if results.is_empty() else "sounds during rules card finished the game: %s" % str(results)


func test_release_is_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	for k in 9:
		m.handle_sound(m.expected_sound(k), false)
	m.advance(3.0)
	m.free()
	return "" if results.is_empty() else "release counted: %s" % str(results)


func test_finished_emitted_once() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	var t := _hit_beats(m, 9)
	for i in 3:
		m.handle_sound(&"a", true)
		m.handle_sound(&"o", true)
	m.advance(10.0)
	m.free()
	return "" if results == [true] else "expected exactly one [true] (last beat %.2f), got %s" % [t, str(results)]


func test_commands_ignored() -> String:
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	m.handle_command(&"jump", true)
	m.handle_command(&"crouch", true)
	m.handle_command(&"turn", true)
	m.handle_command(&"big_jump", true)  # ん's command: the sound is the channel here
	m.handle_command(&"stop", true)
	m.advance(1.0)
	m.free()
	return "" if results.is_empty() else "voice commands affected result: %s" % str(results)


func test_declares_chant_sounds() -> String:
	var script: GDScript = load(SCRIPT_PATH)
	var m: Node2D = script.new()
	var sounds: Array = m.SOUNDS.duplicate()
	m.free()
	return "" if sounds == [&"a", &"o", &"i"] else "SOUNDS is %s" % str(sounds)


func test_beat_times_are_regular() -> String:
	var m: Node2D = load(SCRIPT_PATH).new()
	var ok := is_equal_approx(m.beat_time(0), BEAT) and is_equal_approx(m.beat_time(4), BEAT * 5.0)
	m.free()
	return "" if ok else "beat grid is not 0.9 s"


# ---- い through the real VoiceInput state machine ----
# VoiceInput defers a lone い (it may be the i of ya/yu/yo), so the minigame hears it late. These tests
# feed 30 ms frames through VoiceInput.push_frame exactly as the microphone would.

const FRAME := 0.03
## Silent frames after an utterance: the deferred い comes out 14 frames after its first frame at most.
const TAIL_FRAMES := 8


# Pushes an utterance of `frames` い frames, the first on play time `onset`, then silence.
func _utter_i(m: Node2D, vi: VoiceInput, onset: float, frames: int) -> void:
	for j in frames + TAIL_FRAMES:
		m.advance(maxf(0.0, onset + j * FRAME - m._state_time))
		vi.push_frame(&"i" if j < frames else &"")


func _voice_for(m: Node2D) -> VoiceInput:
	var vi := VoiceInput.new()  # not in a tree: only the frame state machine runs
	vi.sound.connect(m.handle_sound)
	return vi


func test_on_beat_i_hits_for_every_utterance_length() -> String:
	# 90-270 ms utterances starting on beat 2 (the い beat) must all score.
	for frames in range(3, 10):
		var results: Array = []
		var m := _make(results)
		var vi := _voice_for(m)
		m.advance(2.0)
		_hit_beats(m, 2)
		_utter_i(m, vi, m.beat_time(2), frames)
		m.advance(3.5 - m._state_time)
		var hits: int = m._hits
		var misses: int = m._misses
		m.free()
		vi.free()
		if hits != 3 or misses != 0:
			return "い of %d frames (%d ms) on beat: hits=%d misses=%d, expected 3 and 0" % [
				frames, frames * 30, hits, misses]
	return ""


func test_voice_defers_lone_i_by_the_latency_compensated_for() -> String:
	# The compensation constant must sit inside the real deferral range (240-420 ms).
	var m := _make([])
	var vi := _voice_for(m)
	var emitted_at: Array = []
	vi.sound.connect(func(label: StringName, pressed: bool) -> void:
		if label == &"i" and pressed:
			emitted_at.append(m._state_time))
	m.advance(2.0)
	for frames in range(3, 10):
		emitted_at.clear()
		m.advance(0.0)  # keep the clock where it is; onset relative to 0 below
		var onset: float = m._state_time
		_utter_i(m, vi, onset, frames)
		if emitted_at.size() != 1:
			m.free()
			vi.free()
			return "%d frames: い emitted %d times" % [frames, emitted_at.size()]
		var delay: float = emitted_at[0] - onset
		if absf(delay - m.I_LATENCY) > 0.1:
			m.free()
			vi.free()
			return "%d frames: deferral %.3f s is far from I_LATENCY %.3f" % [frames, delay, m.I_LATENCY]
	m.free()
	vi.free()
	return ""


func test_i_spam_within_one_beat_scores_once() -> String:
	# A second い just after the first (same beat) must not add a hit.
	var results: Array = []
	var m := _make(results)
	var vi := _voice_for(m)
	m.advance(2.0)
	_hit_beats(m, 2)
	_utter_i(m, vi, m.beat_time(2), 4)
	_utter_i(m, vi, m.beat_time(2) + 0.2, 4)
	m.advance(3.5 - m._state_time)
	var hits: int = m._hits
	var misses: int = m._misses
	m.free()
	vi.free()
	return "" if hits == 3 and misses == 0 else "spam scored: hits=%d misses=%d" % [hits, misses]


func test_i_far_off_beat_is_not_a_hit() -> String:
	var results: Array = []
	var m := _make(results)
	var vi := _voice_for(m)
	m.advance(2.0)
	_hit_beats(m, 2)
	_utter_i(m, vi, m.beat_time(2) + 0.6, 3)
	m.advance(3.9 - m._state_time)
	var hits: int = m._hits
	var misses: int = m._misses
	m.free()
	vi.free()
	return "" if hits == 2 and misses == 1 else "late い scored: hits=%d misses=%d" % [hits, misses]


func test_a_on_next_beat_counts_when_い_was_missed() -> String:
	# No い on beat 2; an あ on beat 3 that arrives before beat 2's extended window closes must still count.
	var results: Array = []
	var m := _make(results)
	m.advance(2.0)
	_hit_beats(m, 2)
	m.advance(3.3 - m._state_time)
	m.handle_sound(&"a", true)
	m.advance(3.9 - m._state_time)
	var hits: int = m._hits
	var misses: int = m._misses
	m.free()
	return "" if hits == 3 and misses == 1 else "あ on beat 3 lost: hits=%d misses=%d" % [hits, misses]
