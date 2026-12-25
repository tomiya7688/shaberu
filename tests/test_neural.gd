# Tests for the speaker-independent neural recogniser (voice/neural_classifier.gd): the weights load, the feature
# path matches the Python training code (tools/train/features.py) and the network matches its Python forward pass
# (tests/fixtures/neural_parity.json, written by tools/train/export_parity.py), silence is silent, the per-frame
# cost is small, and the frame history resets.
extends RefCounted

const FIXTURE := "res://tests/fixtures/neural_parity.json"
const MODEL := "res://voice/neural/model.json"
const RATE_48K := 48000.0
const RATE_16K := 16000.0
const RATE_441 := 44100.0
const TOL := 2e-3


## The signal shared with tools/train/export_parity.py (keep the two identical). Global sample index i.
func _sample(i: int, rate: float) -> float:
	var t := i / rate
	var x := 0.3 * sin(TAU * 220.0 * t) + 0.2 * sin(TAU * 1100.0 * t + 0.7) + 0.1 * sin(TAU * 2600.0 * t) \
		+ 0.05 * cos(0.001 * float(i) * float(i) + 0.3)
	return x # stored as float32 by _frame, as the game does


func _frame(rate: float, n: int, k: int, start := 0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = _sample(start + k * n + i, rate)
	return out


## The 25 Python features from a GDScript log-mel vector: log-mel minus its mean, then the mean.
func _features_from_logmel(lm: PackedFloat64Array) -> PackedFloat64Array:
	var mean := 0.0
	for v in lm:
		mean += v
	mean /= lm.size()
	var f := PackedFloat64Array()
	for v in lm:
		f.append(v - mean)
	f.append(mean)
	return f


func _fixture() -> Dictionary:
	var text := FileAccess.get_file_as_string(FIXTURE)
	var data = JSON.parse_string(text)
	return data if typeof(data) == TYPE_DICTIONARY else {}


func _check_features(expected: Array, rate: float, n: int, frame_index: int, start: int, label: String) -> String:
	var vf := VoiceFeatures.new()
	var lm := vf.log_mel(_frame(rate, n, frame_index, start), rate)
	var got := _features_from_logmel(lm)
	var want: Array = expected[frame_index]
	for d in got.size():
		if absf(got[d] - float(want[d])) > TOL:
			return "%s: feature %d is %f, python says %f" % [label, d, got[d], want[d]]
	return ""


func test_weights_load() -> String:
	var nc := NeuralClassifier.new()
	if not nc.is_ready():
		return "model.json did not load"
	if nc.labels.size() != 8:
		return "expected 8 classes, got %d" % nc.labels.size()
	return ""


func test_silence_is_empty() -> String:
	var nc := NeuralClassifier.new()
	var silent := PackedFloat32Array()
	silent.resize(1440)
	for k in 5:
		if nc.classify(silent, RATE_48K) != &"":
			return "silence gave a label"
	return ""


func test_features_match_python() -> String:
	var data := _fixture()
	if data.is_empty():
		return "fixture missing: " + FIXTURE
	var e := _check_features(data["features_48k"], RATE_48K, 1440, 0, 0, "48 kHz frame 0")
	if e != "":
		return e
	e = _check_features(data["features_48k"], RATE_48K, 1440, 1, 0, "48 kHz frame 1")
	if e != "":
		return e
	return _check_features(data["features_44k1"], RATE_441, 1323, 0, 1323 * 3, "44.1 kHz frame")


## The training/runtime context contract: the fixture's logits come from the training code's context
## (train.context_index on the 10 ms grid, see export_parity.py). The runtime, fed consecutive 30 ms frames, must
## reproduce them, so any change to which frames form the context fails here.
func test_context_matches_training() -> String:
	var data := _fixture()
	if data.is_empty():
		return "fixture missing: " + FIXTURE
	var model = JSON.parse_string(FileAccess.get_file_as_string(MODEL))
	if typeof(model) != TYPE_DICTIONARY:
		return "model.json did not parse"
	var want_steps: Array = data.get("context_steps", [])
	var got_steps: Array = model.get("context_steps", [])
	if want_steps != got_steps:
		return "fixture context_steps %s != model.json %s: re-run tools/train/export_parity.py" % [want_steps, got_steps]
	return ""


func test_logits_match_python() -> String:
	var data := _fixture()
	if data.is_empty():
		return "fixture missing: " + FIXTURE
	var nc := NeuralClassifier.new()
	var logits_want: Array = data["logits_train_ctx_16k"]
	for t in logits_want.size():
		nc.classify(_frame(RATE_16K, 480, t), RATE_16K)
		var got := nc.last_logits
		var want: Array = logits_want[t]
		if got.size() != want.size():
			return "frame %d: %d logits, expected %d" % [t, got.size(), want.size()]
		for c in got.size():
			if absf(got[c] - float(want[c])) > TOL:
				return "frame %d logit %d is %f, python says %f" % [t, c, got[c], want[c]]
	return ""


func test_reset_history_is_deterministic() -> String:
	var a := NeuralClassifier.new()
	var b := NeuralClassifier.new()
	for k in 4:
		a.classify(_frame(RATE_16K, 480, k), RATE_16K)
	a.reset_history()
	a.classify(_frame(RATE_16K, 480, 9), RATE_16K)
	b.classify(_frame(RATE_16K, 480, 9), RATE_16K)
	for c in a.last_logits.size():
		if absf(a.last_logits[c] - b.last_logits[c]) > 1e-9:
			return "after reset_history the first frame differs from a fresh recogniser"
	return ""


func test_frame_cost_is_small() -> String:
	# Real-time budget: a 30 ms frame has 30 ms of audio. A phone should need a small fraction of that; this
	# check runs in a debug build on the test machine, so its bound is loose.
	var nc := NeuralClassifier.new()
	var frames: Array = []
	for k in 200:
		frames.append(_frame(RATE_48K, 1440, k))
	var t0 := Time.get_ticks_usec()
	for f in frames:
		nc.classify(f, RATE_48K)
	var per_frame_ms := (Time.get_ticks_usec() - t0) / 1000.0 / frames.size()
	print("neural frame cost: %.3f ms per 30 ms frame (48 kHz input)" % per_frame_ms)
	if per_frame_ms > 5.0:
		return "%.3f ms per frame is too slow for real time" % per_frame_ms
	return ""
