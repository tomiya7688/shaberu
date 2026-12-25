# Regression tests for the microphone path at the rates the game really captures (44.1 and 48 kHz).
# Found with tools/mic_harness: LPC ran at the capture rate, where order 12 spends its poles on the top
# octaves and F1/F2 disappear for low, weak first formants. Formants are now read at 16 kHz.
extends RefCounted

const VoiceSynth = preload("res://tests/voice_synth.gd")

# Nominal formants per speaker, with the weak-F1 vowels that the high-rate analysis lost.
const MALE := {&"a": [780.0, 1250.0], &"i": [290.0, 2250.0], &"u": [340.0, 1250.0],
	&"e": [520.0, 1950.0], &"o": [470.0, 850.0]}
const FEMALE := {&"a": [1000.0, 1450.0], &"i": [340.0, 2850.0], &"u": [400.0, 1650.0],
	&"e": [620.0, 2350.0], &"o": [560.0, 1050.0]}


func _frame_at(label: StringName, speaker: Dictionary, f0: float, rate: float) -> PackedFloat32Array:
	var f: Array = speaker[label]
	var sig := VoiceSynth.vowel(f[0], f[1], f0, rate, 0.5)
	return VoiceSynth.frame(sig, rate, 0.2)


func _check_speaker(speaker: Dictionary, f0: float, rate: float) -> String:
	var bad: Array[String] = []
	for label in speaker:
		var got := VoiceClassifier.new().classify(_frame_at(label, speaker, f0, rate), rate)
		if got != label:
			bad.append("%s->%s" % [label, got])
	return "" if bad.is_empty() else "%d Hz f0=%d: %s" % [int(rate), int(f0), ", ".join(bad)]


func test_male_vowels_at_44k() -> String:
	return _check_speaker(MALE, 120.0, 44100.0)


func test_male_vowels_at_48k() -> String:
	return _check_speaker(MALE, 120.0, 48000.0)


func test_female_vowels_at_44k() -> String:
	return _check_speaker(FEMALE, 220.0, 44100.0)


func test_female_vowels_at_48k() -> String:
	return _check_speaker(FEMALE, 220.0, 48000.0)


# The i vowel's first formant is weak next to F2 at the capture rate: it must still be read as i.
func test_weak_f1_i_at_44k() -> String:
	var rate := 44100.0
	var got := VoiceClassifier.new().classify(_frame_at(&"i", MALE, 110.0, rate), rate)
	return "" if got == &"i" else "weak-F1 i at 44.1 kHz labelled %s" % got


# Decimation must not change the answer much: the same vowel at 16 kHz and at 48 kHz gives the same label.
func test_same_label_at_16k_and_48k() -> String:
	var bad: Array[String] = []
	for label in MALE:
		var at16 := VoiceClassifier.new().classify(_frame_at(label, MALE, 120.0, 16000.0), 16000.0)
		var at48 := VoiceClassifier.new().classify(_frame_at(label, MALE, 120.0, 48000.0), 48000.0)
		if at16 != at48:
			bad.append("%s: 16k=%s 48k=%s" % [label, at16, at48])
	return "" if bad.is_empty() else ", ".join(bad)


# Loudness is measured on the full-rate frame, not the decimated one.
func test_loudness_is_full_rate_rms() -> String:
	var rate := 44100.0
	var frame := _frame_at(&"a", MALE, 120.0, rate)
	var c := VoiceClassifier.new()
	c.classify(frame, rate)
	var energy := 0.0
	for s in frame:
		energy += s * s
	var expected := sqrt(energy / frame.size())
	return "" if absf(c.loudness - expected) < 0.0001 else "loudness %.5f != rms %.5f" % [c.loudness, expected]
