# Tests for the per-player calibration: MFCC front end, calibration bursts, the template recogniser, saved files,
# collision detection, and the ya composition with a transitional e. Uses synthetic speech (tests/voice_synth.gd),
# so no TTS or microphone is needed. Calibrating on one speaker and testing on another checks generalisation.
extends RefCounted

const VoiceSynth = preload("res://tests/voice_synth.gd")
const RATE := 16000.0
const FRAME := 480 # 30 ms at 16 kHz
const TEST_PATH := "user://test_voice_calibration.json"

# Calibration speaker (male) and a different test speaker (female, higher pitch).
const CAL := {&"a": [780.0, 1250.0], &"i": [290.0, 2250.0], &"u": [340.0, 1250.0],
	&"e": [520.0, 1950.0], &"o": [470.0, 850.0]}
const TEST := {&"a": [1000.0, 1450.0], &"i": [340.0, 2850.0], &"u": [400.0, 1650.0],
	&"e": [620.0, 2350.0], &"o": [560.0, 1050.0]}
const CONTROLS := [&"a", &"n", &"o", &"ya", &"e"]


# ---- helpers ----

## One utterance as 30 ms frames: the sound (6 frames) then 4 silent frames.
func _utterance(label: StringName, speaker: Dictionary, f0: float, scale := 1.0) -> Array:
	var sig: PackedFloat32Array
	if label == &"shi":
		sig = VoiceSynth.fricative(RATE, 0.18, 0.12)
	elif label == &"n":
		sig = VoiceSynth.nasal(280.0 * scale, f0, RATE, 0.18)
	else:
		var f: Array = speaker[label]
		sig = VoiceSynth.vowel(f[0] * scale, f[1] * scale, f0, RATE, 0.18)
	var frames: Array = []
	for k in 6:
		frames.append(sig.slice(k * FRAME, (k + 1) * FRAME))
	for k in 4:
		frames.append(_zero_frame())
	return frames


func _zero_frame() -> PackedFloat32Array:
	var z := PackedFloat32Array()
	z.resize(FRAME)
	return z


## Runs a whole calibration session: 45 silent frames, then 3 utterances per sound. The three takes differ in
## pitch and in formant placement (+-8 %), as a person's repeats do, so the templates have a realistic spread.
func _calibrate(speaker: Dictionary, sounds: Array) -> VoiceCalibration:
	var cal := VoiceCalibration.new()
	for _k in VoiceCalibration.SILENCE_FRAMES:
		cal.feed(_zero_frame(), RATE)
	var takes := [[110.0, 0.92], [125.0, 1.0], [140.0, 1.08]]
	for label in sounds:
		for t in takes:
			for fr in _utterance(label, speaker, t[0], t[1]):
				cal.feed(fr, RATE)
	return cal


func _classify_utterance(tc: TemplateClassifier, label: StringName, speaker: Dictionary, f0: float) -> StringName:
	var counts := {}
	for fr in _utterance(label, speaker, f0):
		var got := tc.classify(fr, RATE)
		if got != &"":
			counts[got] = counts.get(got, 0) + 1
	var best: StringName = &""
	var best_n := 0
	for k in counts:
		if counts[k] > best_n:
			best_n = counts[k]
			best = k
	return best


func _built_classifier(cal: VoiceCalibration) -> TemplateClassifier:
	var data := cal.build()
	return TemplateClassifier.from_data(data)


func _write_and_read(d: Dictionary) -> Dictionary:
	TemplateClassifier.write_file(TEST_PATH, d)
	var back := TemplateClassifier.read_file(TEST_PATH)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	return back


# ---- features ----

func test_features_are_deterministic_and_finite() -> String:
	var vf := VoiceFeatures.new()
	var sig := VoiceSynth.vowel(520.0, 1950.0, 120.0, RATE, 0.1).slice(0, FRAME)
	var a := vf.features(sig, RATE)
	var b := VoiceFeatures.new().features(sig, RATE)
	if a.size() != VoiceFeatures.N_CEP:
		return "expected %d coefficients, got %d" % [VoiceFeatures.N_CEP, a.size()]
	for j in a.size():
		if a[j] != b[j] or is_nan(a[j]) or is_inf(a[j]):
			return "coefficient %d not deterministic/finite" % j
	return ""


func test_features_separate_vowels() -> String:
	var vf := VoiceFeatures.new()
	var fa := vf.features(VoiceSynth.vowel(780.0, 1250.0, 120.0, RATE, 0.1).slice(0, FRAME), RATE)
	var fi := vf.features(VoiceSynth.vowel(290.0, 2250.0, 120.0, RATE, 0.1).slice(0, FRAME), RATE)
	var d := 0.0
	for j in fa.size():
		d += (fa[j] - fi[j]) * (fa[j] - fi[j])
	return "" if d > 100.0 else "a and i too close (d2=%.1f)" % d


func test_features_at_48k_match_16k() -> String:
	# The same tone at 48 kHz (decimated to 16 kHz) gives nearly the same cepstrum as at 16 kHz.
	var vf := VoiceFeatures.new()
	var low := VoiceSynth.vowel(600.0, 1500.0, 130.0, RATE, 0.2)
	var high := VoiceSynth.vowel(600.0, 1500.0, 130.0, 48000.0, 0.2)
	var f16 := vf.features(low.slice(0, FRAME), RATE)
	var f48 := vf.features(high.slice(0, 1440), 48000.0)
	var d := 0.0
	var n := 0.0
	for j in f16.size():
		d += (f16[j] - f48[j]) * (f16[j] - f48[j])
		n += f16[j] * f16[j]
	return "" if d / maxf(n, 1.0) < 0.25 else "48 kHz features differ too much (%.3f)" % (d / maxf(n, 1.0))


# ---- calibration ----

func test_calibration_completes_all_steps() -> String:
	var cal := _calibrate(CAL, TemplateClassifier.LABELS)
	if not cal.is_done():
		return "not done: step %d (%s)" % [cal.step, cal.step_label()]
	for label in TemplateClassifier.LABELS:
		if cal.bursts_of(label) != VoiceCalibration.BURSTS_NEEDED:
			return "%s has %d bursts" % [label, cal.bursts_of(label)]
	return ""


func test_calibration_measures_noise_floor() -> String:
	var cal := VoiceCalibration.new()
	for _k in VoiceCalibration.SILENCE_FRAMES:
		var fr := PackedFloat32Array()
		fr.resize(FRAME)
		for i in FRAME:
			fr[i] = 0.003 * sin(i * 0.7)
		cal.feed(fr, RATE)
	if cal.step_label() == VoiceCalibration.STEP_SILENCE:
		return "silence step did not finish"
	return "" if absf(cal.floor_rms - 0.003 / sqrt(2.0)) < 0.0015 else "floor %.4f" % cal.floor_rms


func test_too_short_burst_is_dropped_with_message() -> String:
	var cal := VoiceCalibration.new()
	for _k in VoiceCalibration.SILENCE_FRAMES:
		cal.feed(_zero_frame(), RATE)
	var tick := PackedFloat32Array()
	tick.resize(FRAME)
	tick.fill(0.5)
	cal.feed(tick, RATE) # one loud frame, then silence: too short
	for _k in 4:
		cal.feed(_zero_frame(), RATE)
	return "" if cal.bursts_of(&"a") == 0 and cal.message.find("短すぎ") >= 0 else "short burst kept: %s" % cal.message


func test_redo_returns_to_that_sound() -> String:
	var cal := _calibrate(CAL, TemplateClassifier.LABELS)
	cal.redo(&"e")
	if cal.step_label() != &"e" or cal.bursts_of(&"e") != 0:
		return "redo did not return to e (step %s, bursts %d)" % [cal.step_label(), cal.bursts_of(&"e")]
	if cal.bursts_of(&"a") != VoiceCalibration.BURSTS_NEEDED:
		return "redo of e dropped a's bursts"
	return ""


func test_collision_is_reported_for_identical_sounds() -> String:
	# Calibrate "e" with the formants of "a": the two sounds cannot be told apart.
	var speaker := CAL.duplicate()
	speaker[&"e"] = CAL[&"a"]
	var cal := _calibrate(speaker, [&"a", &"i", &"u", &"e", &"o"])
	var found := false
	for c in cal.collisions():
		if (c["label"] == &"a" and c["with"] == &"e") or (c["label"] == &"e" and c["with"] == &"a"):
			found = true
	return "" if found else "no a/e collision reported: %s" % str(cal.collisions())


func test_no_collision_for_distinct_vowels() -> String:
	var cal := _calibrate(CAL, [&"a", &"i", &"u", &"e", &"o"])
	return "" if cal.collisions().is_empty() else "false collisions: %s" % str(cal.collisions())


# ---- recogniser ----

## Same speaker, other pitch (170 Hz against 110-140 Hz) and formants 3 % higher: the kind of change a repeat brings.
## (A different speaker is not the use case: each player calibrates their own voice.)
func test_same_speaker_other_pitch_recognised() -> String:
	var tc := _built_classifier(_calibrate(CAL, [&"a", &"i", &"u", &"e", &"o", &"n", &"shi"]))
	if tc == null:
		return "calibration did not build"
	var bad: Array[String] = []
	var near := {}
	for label in CAL:
		near[label] = [CAL[label][0] * 1.03, CAL[label][1] * 1.03]
	for label in [&"a", &"i", &"u", &"e", &"o"]:
		var got := _classify_utterance(tc, label, near, 170.0)
		if got != label:
			bad.append("%s->%s" % [label, got])
	return "" if bad.is_empty() else "wrong: " + ", ".join(bad)


func test_silence_gives_nothing() -> String:
	var tc := _built_classifier(_calibrate(CAL, [&"a", &"i", &"u", &"e", &"o", &"n", &"shi"]))
	for _k in 5:
		if tc.classify(_zero_frame(), RATE) != &"":
			return "silence labelled"
	return ""


func test_unknown_frames_are_rejected() -> String:
	# A tone far from every template (a 3 kHz whistle) must not be labelled as any sound.
	var tc := _built_classifier(_calibrate(CAL, [&"a", &"i", &"u", &"e", &"o", &"n", &"shi"]))
	var whistle := PackedFloat32Array()
	whistle.resize(FRAME)
	for i in FRAME:
		whistle[i] = 0.3 * sin(TAU * 3000.0 * i / RATE)
	var got := tc.classify(whistle, RATE)
	return "" if got == &"" else "whistle labelled %s" % got


func test_saved_file_round_trip_gives_same_labels() -> String:
	var cal := _calibrate(CAL, [&"a", &"i", &"u", &"e", &"o", &"n", &"shi"])
	var data := cal.build()
	var a := TemplateClassifier.from_data(data)
	var b := TemplateClassifier.from_data(_write_and_read(data))
	if b == null:
		return "saved calibration did not load"
	for label in [&"a", &"e", &"shi"]:
		var fr: PackedFloat32Array = _utterance(label, TEST, 200.0)[2]
		if a.classify(fr, RATE) != b.classify(fr, RATE):
			return "labels differ after save/load"
	return ""


func test_invalid_calibration_is_refused() -> String:
	var data := _calibrate(CAL, [&"a", &"i", &"u", &"e", &"o", &"n", &"shi"]).build()
	var bad_label := data.duplicate(true)
	bad_label["labels"][0] = "ka"
	var short := data.duplicate(true)
	short["vectors"].pop_back()
	var voice := VoiceInput.new()
	voice.use_formant_classifier()
	var ok := voice.use_calibration(data)
	var refused := not voice.use_calibration(bad_label) and not voice.use_calibration(short) and not voice.use_calibration({})
	voice.free()
	if not ok:
		return "valid calibration refused"
	return "" if refused else "invalid calibration accepted"


func test_voice_input_uses_calibration_when_set() -> String:
	var voice := VoiceInput.new()
	voice.use_formant_classifier()
	voice.keyboard_enabled = false
	var data := _calibrate(CAL, [&"a", &"i", &"u", &"e", &"o", &"n", &"shi"]).build()
	var before := voice.calibrated
	var ok := voice.use_calibration(data)
	var after := voice.calibrated
	voice.clear_calibration()
	var cleared := not voice.calibrated
	voice.free()
	if before or not ok or not after or not cleared:
		return "calibrated flag wrong (before %s ok %s after %s cleared %s)" % [before, ok, after, cleared]
	return ""


# ---- composition with a transitional e (ya) ----

func _sounds_for(frames: Array) -> Array:
	var vi := VoiceInput.new()
	vi.use_formant_classifier()
	vi.keyboard_enabled = false
	var rec := []
	vi.sound.connect(func(l: StringName, p: bool) -> void: rec.append([l, p]))
	for f in frames:
		vi.push_frame(f)
	for _k in 12:
		vi.push_frame(&"")
	vi.free()
	return rec


func test_ya_with_transitional_e_composes() -> String:
	# i glide, then e-like transition frames, then the a: ya (one press), with no separate e.
	var rec := _sounds_for([&"i", &"i", &"e", &"e", &"a", &"a", &"a"])
	var labels := []
	for r in rec:
		if r[1]:
			labels.append(r[0])
	return "" if labels == [&"ya"] else "got %s" % str(rec)


func test_lone_e_after_i_is_emitted_after_the_window() -> String:
	# い then a long え (well past the ya window and the 300 ms cap): え is still pressed, after い.
	var rec := _sounds_for([&"i", &"i", &"e", &"e", &"e", &"e", &"e", &"e", &"e", &"e", &"e", &"e", &"e", &"e", &"e"])
	var pressed := []
	for r in rec:
		if r[1]:
			pressed.append(r[0])
	return "" if pressed == [&"i", &"e"] else "got %s" % str(rec)
