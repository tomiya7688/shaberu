# Tests for game/sound_indicator.gd (the HUD readout of the heard sound and the mic level).
# Each test_* returns "" on pass or a failure message. The indicator is never added to the tree.
extends RefCounted

const IndicatorScript := preload("res://game/sound_indicator.gd")
const VoiceInputScript := preload("res://voice/voice_input.gd")

const EPS := 0.001


## Stands in for a recogniser: a sound signal and a loudness property, whatever classifier sits behind it.
class FakeSource extends Node:
	signal sound(label: StringName, pressed: bool)
	var loudness := 0.0


func _make():
	return IndicatorScript.new()


func test_every_sound_has_a_kana() -> String:
	for label in [&"a", &"i", &"u", &"e", &"o", &"ya", &"yu", &"yo", &"n", &"shi"]:
		var k: String = IndicatorScript.kana_for(label)
		if k == "" or k == String(label):
			return "no kana for %s (got '%s')" % [label, k]
	if IndicatorScript.kana_for(&"ya") != "や" or IndicatorScript.kana_for(&"n") != "ん":
		return "wrong kana for ya/n"
	return ""


func test_unknown_label_shows_its_name() -> String:
	if IndicatorScript.kana_for(&"zz") != "zz":
		return "unknown label should be shown as-is"
	return ""


func test_meter_scale() -> String:
	if IndicatorScript.level_for_rms(0.0) != 0.0:
		return "silence should be an empty meter"
	if absf(IndicatorScript.level_for_rms(1.0) - 1.0) > EPS:
		return "full scale should be a full meter, got %s" % IndicatorScript.level_for_rms(1.0)
	# -20 dB is 0.1 RMS: (−20 + 60) / 60 = 2/3.
	if absf(IndicatorScript.level_for_rms(0.1) - 2.0 / 3.0) > EPS:
		return "0.1 RMS should be 2/3 of the meter, got %s" % IndicatorScript.level_for_rms(0.1)
	if IndicatorScript.level_for_rms(0.00001) != 0.0:
		return "a level far below the floor should clamp to 0"
	return ""


func test_press_shows_kana_and_release_fades() -> String:
	var ind = _make()
	ind.on_sound(&"a", true)
	if ind.current_label != &"a" or not ind.is_sounding or ind.kana_alpha != 1.0:
		ind.free()
		return "press should show the sound at full opacity"
	ind.on_sound(&"a", false)
	ind._process(0.2)
	if ind.kana_alpha != 1.0:
		ind.free()
		return "kana should stay fully visible just after the release, alpha=%s" % ind.kana_alpha
	ind._process(IndicatorScript.HOLD_SECONDS + IndicatorScript.FADE_SECONDS / 2.0)
	var mid: float = ind.kana_alpha
	if not (mid > 0.0 and mid < 1.0):
		ind.free()
		return "kana should be part-faded mid-fade, alpha=%s" % mid
	ind._process(IndicatorScript.FADE_SECONDS * 2.0)
	var gone: float = ind.kana_alpha
	ind.free()
	if gone != 0.0:
		return "kana should be gone after the fade, alpha=%s" % gone
	return ""


func test_new_sound_replaces_the_old_one() -> String:
	var ind = _make()
	ind.on_sound(&"e", true)
	ind.on_sound(&"n", true)
	ind.on_sound(&"e", false) # a late release of the old sound must not end the new one
	var ok: bool = ind.current_label == &"n" and ind.is_sounding
	ind.free()
	return "" if ok else "the latest press should be the one shown and still sounding"


func test_pulse_shows_the_composite() -> String:
	# "ya" is one composite sound: press and release arrive together and must still show や.
	var ind = _make()
	ind.on_sound(&"ya", true)
	ind.on_sound(&"ya", false)
	var ok: bool = ind.current_label == &"ya" and not ind.is_sounding and ind.kana_alpha == 1.0
	ind._process(0.0)
	ind.free()
	return "" if ok and IndicatorScript.kana_for(&"ya") == "や" else "a pulsed ya should show や at full opacity"


func test_bound_voice_input_drives_the_indicator() -> String:
	# Real state machine: two i frames, then two a frames make the ya composite (VoiceInput.push_frame).
	var voice = VoiceInputScript.new()
	voice.keyboard_enabled = false
	var ind = _make()
	ind.bind(voice)
	for label in [&"i", &"i", &"a", &"a"]:
		voice.push_frame(label)
	var got: StringName = ind.current_label
	voice.free()
	ind.free()
	return "" if got == &"ya" else "expected the indicator to show ya from the voice input, got '%s'" % got


func test_bound_source_drives_the_meter() -> String:
	var src := FakeSource.new()
	src.loudness = 0.1
	var ind = _make()
	ind.bind(src)
	ind._process(0.016)
	var ok := absf(ind.level - 2.0 / 3.0) < EPS
	var before_fall: float = ind.peak
	src.loudness = 0.0
	ind._process(1.0)
	var ok2: bool = ind.level == 0.0 and ind.peak < before_fall
	ind.free()
	src.free()
	if not ok:
		return "meter should follow the source loudness, level=%s" % ind.level
	if not ok2:
		return "the meter should drop to 0 in silence and the peak marker should fall"
	return ""


func test_peak_marker_holds_the_loudest_level() -> String:
	var ind = _make()
	ind.set_loudness(0.5)
	var high: float = ind.peak
	ind.set_loudness(0.001)
	ind._process(0.0)
	var ok: bool = high >= ind.level and ind.peak == high
	ind.free()
	return "" if ok else "the peak should stay at the loudest level until it falls"


func test_rebinding_disconnects_the_old_source() -> String:
	var a := FakeSource.new()
	var b := FakeSource.new()
	var ind = _make()
	ind.bind(a)
	ind.bind(b)
	a.sound.emit(&"o", true) # the old source is no longer listened to
	var none: bool = ind.current_label == &""
	b.sound.emit(&"u", true)
	var now: bool = ind.current_label == &"u"
	ind.free()
	a.free()
	b.free()
	if not none:
		return "the old source still drives the indicator"
	return "" if now else "the new source does not drive the indicator"
