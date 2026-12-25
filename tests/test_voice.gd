# Tests for VoiceClassifier (formant-based vowel labels) and VoiceInput (frame state machine).
extends RefCounted

const RATE := 16000.0
const FRAME_MS := 30.0

var _events: Array = []


func _on_command(name: StringName, pressed: bool) -> void:
	_events.append([name, pressed])


# ---- synthesis helpers -------------------------------------------------------

# Two-pole resonator (cascade stage), bandwidth bw Hz.
func _resonate(input: PackedFloat32Array, f: float, bw: float, rate: float) -> PackedFloat32Array:
	var r := exp(-PI * bw / rate)
	var c1 := 2.0 * r * cos(TAU * f / rate)
	var c2 := -r * r
	var out := PackedFloat32Array()
	out.resize(input.size())
	var y1 := 0.0
	var y2 := 0.0
	for i in input.size():
		var y: float = input[i] + c1 * y1 + c2 * y2
		out[i] = y
		y2 = y1
		y1 = y
	return out


# Impulse train at pitch f0 through two formant resonators.
func _vowel(f1: float, f2: float, f0: float, rate: float, seconds: float) -> PackedFloat32Array:
	var n := int(rate * seconds)
	var period := int(round(rate / f0))
	var src := PackedFloat32Array()
	src.resize(n)
	for i in n:
		src[i] = 1.0 if i % period == 0 else 0.0
	var y := _resonate(_resonate(src, f1, 80.0, rate), f2, 100.0, rate)
	var peak := 0.0
	for s in y:
		peak = maxf(peak, absf(s))
	if peak > 0.0:
		for i in y.size():
			y[i] = y[i] * 0.5 / peak
	return y


# One 30 ms frame taken from the middle of the signal, past the filter start-up.
func _frame(sig: PackedFloat32Array, rate: float, start_sec: float) -> PackedFloat32Array:
	var n := int(rate * FRAME_MS / 1000.0)
	var start := int(rate * start_sec)
	return sig.slice(start, start + n)


func _vowel_frame(f1: float, f2: float, f0: float, rate: float) -> PackedFloat32Array:
	return _frame(_vowel(f1, f2, f0, rate, 0.5), rate, 0.2)


# ---- classifier --------------------------------------------------------------

func test_classify_male_a() -> String:
	var label := VoiceClassifier.new().classify(_vowel_frame(800, 1200, 120, RATE), RATE)
	return "" if label == &"a" else "male a labelled %s" % label


func test_classify_male_u() -> String:
	var label := VoiceClassifier.new().classify(_vowel_frame(350, 1300, 120, RATE), RATE)
	return "" if label == &"u" else "male u labelled %s" % label


func test_classify_male_i() -> String:
	var label := VoiceClassifier.new().classify(_vowel_frame(300, 2300, 120, RATE), RATE)
	return "" if label == &"i" else "male i labelled %s" % label


func test_classify_female_a() -> String:
	var label := VoiceClassifier.new().classify(_vowel_frame(1000, 1400, 220, RATE), RATE)
	return "" if label == &"a" else "female a labelled %s" % label


func test_classify_female_u() -> String:
	var label := VoiceClassifier.new().classify(_vowel_frame(400, 1700, 220, RATE), RATE)
	return "" if label == &"u" else "female u labelled %s" % label


func test_classify_female_i() -> String:
	var label := VoiceClassifier.new().classify(_vowel_frame(350, 2800, 220, RATE), RATE)
	return "" if label == &"i" else "female i labelled %s" % label


func test_classify_at_48k() -> String:
	var rate := 48000.0
	var label := VoiceClassifier.new().classify(_vowel_frame(800, 1200, 120, rate), rate)
	return "" if label == &"a" else "48 kHz a labelled %s" % label


func test_silence_is_empty() -> String:
	var silent := PackedFloat32Array()
	silent.resize(int(RATE * FRAME_MS / 1000.0))
	var label := VoiceClassifier.new().classify(silent, RATE)
	return "" if label == &"" else "silence labelled %s" % label


func test_noise_is_empty() -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var noise := PackedFloat32Array()
	noise.resize(int(RATE * FRAME_MS / 1000.0))
	for i in noise.size():
		noise[i] = rng.randf_range(-0.02, 0.02)
	var label := VoiceClassifier.new().classify(noise, RATE)
	return "" if label == &"" else "quiet room noise labelled %s" % label


# ---- VoiceInput state machine ------------------------------------------------

func _run(labels: Array) -> String:
	_events = []
	var vi := VoiceInput.new()
	vi.use_formant_classifier()
	vi.command.connect(_on_command)
	for label in labels:
		vi.push_frame(label)
	vi.command.disconnect(_on_command)
	vi.free()
	return _describe(_events)


func _describe(events: Array) -> String:
	var parts: Array[String] = []
	for e in events:
		parts.append("%s%s" % [e[0], "+" if e[1] else "-"])
	return " ".join(parts)


func _check(labels: Array, expected: String) -> String:
	var got := _run(labels)
	return "" if got == expected else "expected [%s] got [%s]" % [expected, got]


func test_sustained_a_jumps_once() -> String:
	var labels: Array = [&"", &""]
	for i in 10:
		labels.append(&"a")
	return _check(labels, "jump+")


func test_voiced_onset_after_silence_jumps() -> String:
	return _check([&"", &"", &"a", &"a", &"a", &"a"], "jump+")


func test_u_crouches_until_it_ends() -> String:
	return _check([&"", &"o", &"o", &"o", &"", &"", &"", &""], "crouch+ crouch-")


func test_dropout_inside_sustained_a_jumps_once() -> String:
	# 60 ms gap (2 frames) inside a sustained a must not end it, so no second jump.
	return _check([&"a", &"a", &"", &"", &"a", &"a", &"a"], "jump+")


func test_dropout_inside_u_does_not_toggle_crouch() -> String:
	return _check([&"o", &"o", &"", &"", &"o", &"o", &"o"], "crouch+")


func test_gap_of_three_frames_ends_u() -> String:
	return _check([&"o", &"o", &"", &"", &"", &"o", &"o"], "crouch+ crouch- crouch+")


func test_ya_after_dropout_inside_i_still_turns() -> String:
	# i, dropout, i, then a within 150 ms of the last i -> turn, not jump.
	return _check([&"i", &"i", &"", &"", &"i", &"i", &"a", &"a"], "turn+")


func _key_then_frames(steps: Array) -> String:
	# steps: [kind, value]; kind "f" = push_frame(label), "k" = handle_key(code, pressed).
	_events = []
	var vi := VoiceInput.new()
	vi.use_formant_classifier()
	vi.command.connect(_on_command)
	for step in steps:
		if step[0] == "f":
			vi.push_frame(step[1])
		elif step[0] == "k":
			vi.handle_key(step[1], step[2])
		elif step[0] == "focus":
			vi._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	vi.command.disconnect(_on_command)
	vi.free()
	return _describe(_events)


func test_voice_u_then_keyboard_down_share_crouch() -> String:
	var got := _key_then_frames([["f", &"o"], ["f", &"o"], ["k", KEY_DOWN, true], ["k", KEY_DOWN, false], ["f", &""], ["f", &""], ["f", &""]])
	return "" if got == "crouch+ crouch-" else "voice u + key share gave [%s]" % got


func test_keyboard_down_then_voice_u_share_crouch() -> String:
	var got := _key_then_frames([["k", KEY_DOWN, true], ["f", &"o"], ["f", &"o"], ["k", KEY_DOWN, false], ["f", &""], ["f", &""], ["f", &""]])
	return "" if got == "crouch+ crouch-" else "key down + voice u gave [%s]" % got


func test_focus_loss_releases_keyboard_crouch() -> String:
	var got := _key_then_frames([["k", KEY_DOWN, true], ["focus"]])
	return "" if got == "crouch+ crouch-" else "focus loss gave [%s]" % got


func test_u_then_a_ends_crouch_and_jumps() -> String:
	return _check([&"o", &"o", &"a", &"a"], "crouch+ crouch- jump+")


func test_ya_turns_without_jump() -> String:
	return _check([&"i", &"i", &"a", &"a", &"a"], "turn+")


func test_ya_with_gap_under_150ms_turns() -> String:
	# i, i, silence, silence (60 ms gap), a, a
	return _check([&"i", &"i", &"", &"", &"a", &"a"], "turn+")


func test_a_after_i_beyond_150ms_jumps() -> String:
	var labels: Array = [&"i", &"i"]
	for i in 8:
		labels.append(&"")
	labels.append_array([&"a", &"a"])
	return _check(labels, "jump+")


func test_single_frame_blip_is_ignored() -> String:
	return _check([&"", &"a", &"", &"", &""], "")


func test_single_frame_u_is_ignored() -> String:
	return _check([&"", &"u", &"", &"", &""], "")


func test_keyboard_fallback() -> String:
	_events = []
	var vi := VoiceInput.new()
	vi.use_formant_classifier()
	vi.command.connect(_on_command)
	vi.handle_key(KEY_SPACE, true)
	vi.handle_key(KEY_DOWN, true)
	vi.handle_key(KEY_DOWN, false)
	vi.handle_key(KEY_TAB, true)
	vi.command.disconnect(_on_command)
	vi.free()
	var got := _describe(_events)
	return "" if got == "jump+ crouch+ crouch- turn+" else "keyboard gave [%s]" % got


# ---- microphone retry ----

func test_mic_connected_after_launch_is_found_on_recheck() -> String:
	# Launch with no input device, then a microphone is connected: the retry must see it.
	var vi := VoiceInput.new()
	vi.use_formant_classifier()
	var devices := [0]
	vi.input_device_count = func() -> int: return devices[0]
	vi.recheck_mic()
	if vi.mic_available:
		vi.free()
		return "no device, but mic_available is true"
	devices[0] = 1
	var found: bool = vi.recheck_mic()
	vi.free()
	return "" if found else "mic connected after launch was not picked up on recheck"


func test_mic_unplugged_is_reported_on_recheck() -> String:
	var vi := VoiceInput.new()
	vi.use_formant_classifier()
	var devices := [1]
	vi.input_device_count = func() -> int: return devices[0]
	vi.recheck_mic()
	devices[0] = 0
	var found: bool = vi.recheck_mic()
	vi.free()
	return "" if not found else "unplugged mic still reported as available"
