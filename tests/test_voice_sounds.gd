# Tests for the 8-label classifier (a i u e o n shi + silence), loudness/pitch, sound and command mapping.
# Crouch is driven by お (o); う (u) is sound-only; ん (n) holds stop; ya = turn; yu/yo are sound-only.
# Keyboard is development-only: keyboard_enabled defaults to OS.is_debug_build().
extends RefCounted

const VoiceSynth = preload("res://tests/voice_synth.gd")
const RATE := 16000.0
const RATE_48K := 48000.0

# Nominal formants per speaker. n uses only a low first formant (nasal hum).
const MALE := {&"a": [780.0, 1250.0], &"i": [290.0, 2250.0], &"u": [340.0, 1250.0],
	&"e": [520.0, 1950.0], &"o": [470.0, 850.0], &"n": [280.0, 0.0]}
const FEMALE := {&"a": [1000.0, 1450.0], &"i": [340.0, 2850.0], &"u": [400.0, 1650.0],
	&"e": [620.0, 2350.0], &"o": [560.0, 1050.0], &"n": [300.0, 0.0]}
const VOWELS := [&"a", &"i", &"u", &"e", &"o"]

var _commands: Array = []
var _sounds: Array = []


func _on_command(name: StringName, pressed: bool) -> void:
	_commands.append([name, pressed])


func _on_sound(label: StringName, pressed: bool) -> void:
	_sounds.append([label, pressed])


func _describe(events: Array) -> String:
	var parts: Array[String] = []
	for e in events:
		parts.append("%s%s" % [e[0], "+" if e[1] else "-"])
	return " ".join(parts)


func _speaker_frame(label: StringName, speaker: Dictionary, f0: float, scale: float) -> PackedFloat32Array:
	var f: Array = speaker[label]
	if label == &"n":
		return VoiceSynth.frame(VoiceSynth.nasal(f[0] * scale, f0, RATE, 0.5), RATE)
	return VoiceSynth.frame(VoiceSynth.vowel(f[0] * scale, f[1] * scale, f0, RATE, 0.5), RATE)


# ---- classifier -------------------------------------------------------------

func test_male_vowels_and_n() -> String:
	var c := VoiceClassifier.new()
	var bad: Array[String] = []
	for label in VOWELS:
		var got := c.classify(_speaker_frame(label, MALE, 120.0, 1.0), RATE)
		if got != label:
			bad.append("%s->%s" % [label, got])
	var got_n := c.classify(_speaker_frame(&"n", MALE, 120.0, 1.0), RATE)
	if got_n != &"n":
		bad.append("n->%s" % got_n)
	return "" if bad.is_empty() else "male nominal: " + ", ".join(bad)


func test_female_vowels_and_n() -> String:
	var c := VoiceClassifier.new()
	var bad: Array[String] = []
	for label in VOWELS:
		var got := c.classify(_speaker_frame(label, FEMALE, 220.0, 1.0), RATE)
		if got != label:
			bad.append("%s->%s" % [label, got])
	var got_n := c.classify(_speaker_frame(&"n", FEMALE, 220.0, 1.0), RATE)
	if got_n != &"n":
		bad.append("n->%s" % got_n)
	return "" if bad.is_empty() else "female nominal: " + ", ".join(bad)


func test_vowels_at_48k() -> String:
	var c := VoiceClassifier.new()
	var f: Array = MALE[&"a"]
	var got := c.classify(VoiceSynth.frame(VoiceSynth.vowel(f[0], f[1], 120.0, RATE_48K, 0.5), RATE_48K), RATE_48K)
	return "" if got == &"a" else "48 kHz male a -> %s" % got


func test_shi_from_fricative() -> String:
	var got := VoiceClassifier.new().classify(VoiceSynth.frame(VoiceSynth.fricative(RATE, 0.5, 0.1), RATE), RATE)
	return "" if got == &"shi" else "fricative -> %s" % got


func test_quiet_room_noise_is_empty() -> String:
	var c := VoiceClassifier.new()
	for rms in [0.005, 0.02]:
		var got := c.classify(VoiceSynth.frame(VoiceSynth.white_noise(RATE, 0.5, rms), RATE), RATE)
		if got != &"":
			return "quiet white noise rms %.3f -> %s" % [rms, got]
	return ""


func test_silence_is_empty() -> String:
	var silent := PackedFloat32Array()
	silent.resize(480)
	var got := VoiceClassifier.new().classify(silent, RATE)
	return "" if got == &"" else "silence -> %s" % got


func test_loudness_is_frame_rms() -> String:
	var c := VoiceClassifier.new()
	var fr := VoiceSynth.frame(VoiceSynth.vowel(780.0, 1250.0, 120.0, RATE, 0.5), RATE)
	c.classify(fr, RATE)
	var energy := 0.0
	for s in fr:
		energy += s * s
	var rms := sqrt(energy / fr.size())
	return "" if absf(c.loudness - rms) < 1e-5 else "loudness %f vs rms %f" % [c.loudness, rms]


func test_pitch_male_and_female() -> String:
	var c := VoiceClassifier.new()
	c.classify(_speaker_frame(&"a", MALE, 120.0, 1.0), RATE)
	var male := c.pitch_hz
	c.classify(_speaker_frame(&"a", FEMALE, 220.0, 1.0), RATE)
	var female := c.pitch_hz
	if absf(male - 120.0) > 3.0:
		return "male pitch %f, expected ~120" % male
	if absf(female - 220.0) > 3.0:
		return "female pitch %f, expected ~220" % female
	return ""


# ---- confusion ----------------------------------------------------------------

func _all_labels() -> Array:
	var labels: Array = VOWELS.duplicate()
	labels.append(&"n")
	return labels


# Sweep pitch and formant scale for one speaker. Returns matrix[truth][predicted] = count.
func _sweep(speaker: Dictionary, pitches: Array) -> Dictionary:
	var c := VoiceClassifier.new()
	var matrix := {}
	for lb in _all_labels():
		matrix[lb] = {}
	for f0 in pitches:
		for scale in [0.85, 0.9, 0.95, 1.0, 1.05, 1.1, 1.15]:
			for lb in _all_labels():
				var got := c.classify(_speaker_frame(lb, speaker, f0, scale), RATE)
				var row: Dictionary = matrix[lb]
				row[got] = int(row.get(got, 0)) + 1
	return matrix


func test_confusion_nominal_all_correct() -> String:
	var c := VoiceClassifier.new()
	var bad: Array[String] = []
	for speaker in [MALE, FEMALE]:
		var f0 := 120.0 if speaker == MALE else 220.0
		for lb in _all_labels():
			var got := c.classify(_speaker_frame(lb, speaker, f0, 1.0), RATE)
			if got != lb:
				bad.append("%s->%s" % [lb, got])
	return "" if bad.is_empty() else "nominal confusions: " + ", ".join(bad)


func test_confusion_report_printed() -> String:
	# Prints per-speaker sweep matrices for the report; passes only if nominal sounds are all correct.
	var cols := _all_labels()
	cols.append(&"shi")
	cols.append(&"")
	var out := ""
	for spk in [["MALE", MALE, [110.0, 120.0, 130.0, 140.0]], ["FEMALE", FEMALE, [190.0, 205.0, 220.0, 235.0]]]:
		var matrix := _sweep(spk[1], spk[2])
		out += "%s (pitch %s Hz, formant scale 0.85-1.15, 28 frames per row): cols = predicted, sil = silence\n" % [spk[0], str(spk[2])]
		var header := "truth      "
		for col in cols:
			header += ("sil" if col == &"" else str(col)).rpad(5)
		out += header + "\n"
		for truth in _all_labels():
			var row: Dictionary = matrix[truth]
			var line := str(truth).rpad(11)
			for col in cols:
				line += str(row.get(col, 0)).rpad(5)
			out += line + "\n"
	print("CONFUSION REPORT (synthetic only)\n" + out)
	return test_confusion_nominal_all_correct()


# ---- VoiceInput: sounds and commands -----------------------------------------

func _harness() -> VoiceInput:
	_commands = []
	_sounds = []
	var vi := VoiceInput.new()
	vi.use_formant_classifier()
	vi.command.connect(_on_command)
	vi.sound.connect(_on_sound)
	return vi


func _teardown(vi: VoiceInput) -> void:
	vi.command.disconnect(_on_command)
	vi.sound.disconnect(_on_sound)
	vi.free()


func _run_labels(labels: Array) -> VoiceInput:
	var vi := _harness()
	for label in labels:
		vi.push_frame(label)
	return vi


func _check_labels(labels: Array, expected_cmd: String, expected_snd: String) -> String:
	var vi := _run_labels(labels)
	var cmd := _describe(_commands)
	var snd := _describe(_sounds)
	_teardown(vi)
	if cmd != expected_cmd:
		return "commands: expected [%s] got [%s]" % [expected_cmd, cmd]
	if snd != expected_snd:
		return "sounds: expected [%s] got [%s]" % [expected_snd, snd]
	return ""


func test_a_jumps_and_sounds() -> String:
	return _check_labels([&"", &"", &"a", &"a", &"a", &"", &"", &""], "jump+", "a+ a-")


func test_o_holds_crouch() -> String:
	return _check_labels([&"o", &"o", &"o", &"", &"", &"", &""], "crouch+ crouch-", "o+ o-")


func test_u_is_sound_only() -> String:
	return _check_labels([&"u", &"u", &"u", &"", &"", &"", &""], "", "u+ u-")


func test_n_is_big_jump_pulse() -> String:
	return _check_labels([&"n", &"n", &"n", &"", &"", &""], "big_jump+", "n+ n-")


func test_e_holds_stop() -> String:
	return _check_labels([&"e", &"e", &"", &"", &"", &""], "stop+ stop-", "e+ e-")


func test_shi_is_sound_only() -> String:
	return _check_labels([&"shi", &"shi", &"", &"", &"", &""], "", "shi+ shi-")


func test_ya_turns_and_sounds() -> String:
	return _check_labels([&"i", &"i", &"a", &"a", &"a", &"", &"", &""], "turn+", "ya+ ya-")


func test_yu_is_sound_only() -> String:
	return _check_labels([&"i", &"i", &"u", &"u", &"u", &"", &"", &""], "", "yu+ yu-")


func test_yo_does_not_crouch() -> String:
	return _check_labels([&"i", &"i", &"o", &"o", &"o", &"", &"", &""], "", "yo+ yo-")


func test_composites_emit_no_i() -> String:
	# The i must not appear as a sound when ya/yu/yo follows within the window.
	var a := _check_labels([&"i", &"i", &"a", &"a", &"a", &"", &"", &""], "turn+", "ya+ ya-")
	if a != "":
		return a
	return _check_labels([&"i", &"i", &"o", &"o", &"o", &"", &"", &""], "", "yo+ yo-")


func test_lone_i_is_emitted_after_window() -> String:
	# Not before the 150 ms window has passed without a vowel...
	var early := _check_labels([&"i", &"i", &"", &"", &"", &""], "", "")
	if early != "":
		return early
	# ...then once: press and release.
	return _check_labels([&"i", &"i", &"", &"", &"", &"", &"", &""], "", "i+ i-")


func test_long_lone_i_is_emitted_once() -> String:
	var labels: Array = []
	for k in 8:
		labels.append(&"i")
	for k in 6:
		labels.append(&"")
	return _check_labels(labels, "", "i+ i-")


func test_i_then_n_flushes_i_first() -> String:
	return _check_labels([&"i", &"i", &"n", &"n", &"n", &"", &"", &""], "big_jump+", "i+ i- n+ n-")


func test_sustained_o_dropout_crouches_once() -> String:
	return _check_labels([&"o", &"o", &"", &"", &"o", &"o", &"", &"", &""], "crouch+ crouch-", "o+ o-")


func test_reset_releases_crouch() -> String:
	var vi := _run_labels([&"o", &"o"])
	vi.reset()
	var cmd := _describe(_commands)
	_teardown(vi)
	return "" if cmd == "crouch+ crouch-" else "reset gave [%s]" % cmd


func test_reset_releases_stop() -> String:
	var vi := _run_labels([&"e", &"e"])
	vi.reset()
	var cmd := _describe(_commands)
	var snd := _describe(_sounds)
	_teardown(vi)
	if cmd != "stop+ stop-":
		return "reset commands [%s]" % cmd
	return "" if snd == "e+ e-" else "reset sounds [%s]" % snd


func test_reset_clears_state() -> String:
	# One a frame, reset, one more a frame: no onset yet, so no jump.
	var vi := _run_labels([&"a"])
	vi.reset()
	vi.push_frame(&"a")
	var cmd := _describe(_commands)
	_teardown(vi)
	return "" if cmd == "" else "after reset got [%s]" % cmd


func test_keyboard_digits_emit_sounds() -> String:
	var vi := _harness()
	vi.keyboard_enabled = true
	var keys := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0]
	for k in keys:
		vi.handle_key(k, true)
		vi.handle_key(k, false)
	var snd := _describe(_sounds)
	_teardown(vi)
	var want := "a+ a- i+ i- u+ u- e+ e- o+ o- ya+ ya- yu+ yu- yo+ yo- n+ n- shi+ shi-"
	return "" if snd == want else "digits gave [%s]" % snd


func test_keyboard_ignored_when_disabled() -> String:
	# Release builds: keyboard_enabled is false, so no key produces anything.
	var vi := _harness()
	vi.keyboard_enabled = false
	vi.handle_key(KEY_DOWN, true)
	vi.handle_key(KEY_SHIFT, true)
	vi.handle_key(KEY_1, true)
	vi.handle_key(KEY_SPACE, true)
	var cmd := _describe(_commands)
	var snd := _describe(_sounds)
	_teardown(vi)
	return "" if cmd == "" and snd == "" else "disabled keys gave [%s] [%s]" % [cmd, snd]


func test_keyboard_down_crouches() -> String:
	var vi := _harness()
	vi.keyboard_enabled = true
	vi.handle_key(KEY_DOWN, true)
	vi.handle_key(KEY_DOWN, false)
	var cmd := _describe(_commands)
	_teardown(vi)
	return "" if cmd == "crouch+ crouch-" else "down gave [%s]" % cmd


func test_keyboard_shift_holds_stop() -> String:
	var vi := _harness()
	vi.keyboard_enabled = true
	vi.handle_key(KEY_SHIFT, true)
	vi.handle_key(KEY_SHIFT, false)
	var cmd := _describe(_commands)
	_teardown(vi)
	return "" if cmd == "stop+ stop-" else "shift gave [%s]" % cmd


func test_shift_and_voice_e_share_stop() -> String:
	var vi := _harness()
	vi.keyboard_enabled = true
	vi.handle_key(KEY_SHIFT, true)
	vi.push_frame(&"e")
	vi.push_frame(&"e")
	vi.handle_key(KEY_SHIFT, false)
	vi.push_frame(&"")
	vi.push_frame(&"")
	vi.push_frame(&"")
	var cmd := _describe(_commands)
	_teardown(vi)
	return "" if cmd == "stop+ stop-" else "shared stop gave [%s]" % cmd


func test_voice_o_and_keyboard_down_share_crouch() -> String:
	var vi := _harness()
	vi.keyboard_enabled = true
	vi.push_frame(&"o")
	vi.push_frame(&"o")
	vi.handle_key(KEY_DOWN, true)
	vi.handle_key(KEY_DOWN, false)
	vi.push_frame(&"")
	vi.push_frame(&"")
	vi.push_frame(&"")
	var cmd := _describe(_commands)
	_teardown(vi)
	return "" if cmd == "crouch+ crouch-" else "shared crouch gave [%s]" % cmd


func test_focus_loss_releases_shift_stop() -> String:
	var vi := _harness()
	vi.keyboard_enabled = true
	vi.handle_key(KEY_SHIFT, true)
	vi._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var cmd := _describe(_commands)
	_teardown(vi)
	return "" if cmd == "stop+ stop-" else "focus loss gave [%s]" % cmd


func test_mic_unavailable_until_started() -> String:
	# No microphone has been started (node not in a tree), so the game must see mic_available == false.
	var vi := VoiceInput.new()
	vi.use_formant_classifier()
	var ok := not vi.mic_available
	vi.free()
	return "" if ok else "mic_available true before any mic start"


func test_process_samples_sets_loudness_and_pitch() -> String:
	var vi := _harness()
	var fr := VoiceSynth.frame(VoiceSynth.vowel(780.0, 1250.0, 120.0, RATE, 0.5), RATE)
	vi.process_samples(fr, RATE)
	vi.process_samples(fr, RATE)
	var snd := _describe(_sounds)
	var pitch := vi.pitch_hz
	var loud := vi.loudness
	_teardown(vi)
	if snd != "a+":
		return "process_samples sounds [%s]" % snd
	if absf(pitch - 120.0) > 3.0:
		return "pitch %f" % pitch
	return "" if loud > 0.0 else "loudness not set"
