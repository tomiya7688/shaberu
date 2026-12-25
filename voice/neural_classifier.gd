class_name NeuralClassifier
extends RefCounted
## Speaker-independent frame classifier: the default recogniser when there is no per-player calibration.
## Same interface as VoiceClassifier (classify, loudness, pitch_hz, reset_history).
##
## Per 30 ms frame: 24 log-mel energies (VoiceFeatures.log_mel) -> 25 features (the log-mel values minus their mean,
## then the mean as the loudness cue) -> standardised -> stacked with the 4 frames before (125 inputs) -> a small
## MLP (ReLU) -> 8 classes: reject, a, i, u, e, o, n, shi. The weights come from voice/neural/model.json, trained
## on real speech by tools/train/train.py; tools/train/features.py is the Python mirror of this feature path.
## Frames quieter than MIN_RMS are silence. The history is cleared by reset_history() (VoiceInput.reset).

const MODEL_PATH := "res://voice/neural/model.json"
const FEAT_DIM := 25
const MIN_RMS := 0.01
## Probability (softmax) a label needs to be reported; below it the frame is "". 0 = plain argmax.
const MIN_PROB := 0.0

## RMS of the last classified frame.
var loudness := 0.0
## Not estimated by this recogniser: always 0 (kept so VoiceInput reads the same fields for both recognisers).
var pitch_hz := 0.0
## Class index -> sound label; index 0 (reject) gives "".
var labels: Array[StringName] = []
## Output scores (logits) of the last classified frame; empty for silent frames and before the first frame.
var last_logits := PackedFloat64Array()

var _features := VoiceFeatures.new()
var _mean := PackedFloat64Array()
var _std := PackedFloat64Array()
var _weights: Array = [] # one Dictionary per Linear layer: {w, b, out, in}
var _n_ctx := 0 # frames in the window (context_steps of the weights file)
var _ready := false
var _history: Array = [] # last CONTEXT frames' normalised features, newest first


func _init(path: String = MODEL_PATH) -> void:
	_ready = _load(path)


## True when the weights loaded and match the expected shape.
func is_ready() -> bool:
	return _ready


func classify(samples: PackedFloat32Array, rate: float) -> StringName:
	loudness = 0.0
	pitch_hz = 0.0
	last_logits = PackedFloat64Array()
	var n := samples.size()
	if not _ready or n < 32 or rate <= 0.0:
		return &""
	var energy := 0.0
	for s in samples:
		energy += s * s
	loudness = sqrt(energy / n)

	var logmel := _features.log_mel(samples, rate)
	var f := PackedFloat64Array()
	f.resize(FEAT_DIM)
	var mean := 0.0
	for m in logmel.size():
		mean += logmel[m]
	mean /= logmel.size()
	for m in logmel.size():
		f[m] = logmel[m] - mean
	f[FEAT_DIM - 1] = mean
	for d in FEAT_DIM:
		f[d] = (f[d] - _mean[d]) / _std[d]
	_push(f)
	if loudness < MIN_RMS:
		return &""

	var x := PackedFloat64Array()
	x.resize(FEAT_DIM * _n_ctx)
	for k in _history.size():
		var h: PackedFloat64Array = _history[k]
		for d in FEAT_DIM:
			x[k * FEAT_DIM + d] = h[d]
	var out := _forward(x)
	last_logits = out
	var best := 0
	for c in out.size():
		if out[c] > out[best]:
			best = c
	if best == 0:
		return &""
	if MIN_PROB > 0.0 and _softmax_max(out) < MIN_PROB:
		return &""
	return labels[best]


## Forgets the frame history (call at the start of a new stream, e.g. after a pause).
func reset_history() -> void:
	_history.clear()


## Keeps the newest frame first; before the history fills, the oldest known frame is repeated (as in training).
func _push(f: PackedFloat64Array) -> void:
	_history.push_front(f)
	while _history.size() > _n_ctx:
		_history.pop_back()
	while _history.size() < _n_ctx:
		_history.push_back(_history[_history.size() - 1])


func _forward(x: PackedFloat64Array) -> PackedFloat64Array:
	var a := x
	for li in _weights.size():
		var layer: Dictionary = _weights[li]
		var w: PackedFloat32Array = layer["w"]
		var b: PackedFloat32Array = layer["b"]
		var n_in: int = layer["in"]
		var n_out: int = layer["out"]
		var y := PackedFloat64Array()
		y.resize(n_out)
		for o in n_out:
			var acc: float = b[o]
			var base := o * n_in
			for i in n_in:
				acc += w[base + i] * a[i]
			y[o] = acc if li == _weights.size() - 1 else maxf(acc, 0.0)
		a = y
	return a


func _softmax_max(logits: PackedFloat64Array) -> float:
	var m := logits[0]
	for v in logits:
		m = maxf(m, v)
	var s := 0.0
	var best := 0.0
	for v in logits:
		s += exp(v - m)
	for v in logits:
		best = maxf(best, exp(v - m) / s)
	return best


## Reads and checks the weights file. False (and an error) if it is missing or inconsistent.
func _load(path: String) -> bool:
	if not FileAccess.file_exists(path):
		push_error("NeuralClassifier: missing " + path)
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("NeuralClassifier: cannot parse " + path)
		return false
	if int(data.get("feat_dim", 0)) != FEAT_DIM:
		push_error("NeuralClassifier: feature dimension mismatch")
		return false
	var steps: Array = data.get("context_steps", [])
	_n_ctx = steps.size()
	var mean: Array = data.get("mean", [])
	var std: Array = data.get("std", [])
	if mean.size() != FEAT_DIM or std.size() != FEAT_DIM or steps.is_empty():
		push_error("NeuralClassifier: bad normalisation in " + path)
		return false
	_mean = PackedFloat64Array(mean)
	_std = PackedFloat64Array(std)
	var names: Array = data.get("classes", [])
	labels.clear()
	for nm in names:
		labels.append(&"" if str(nm) == "reject" else StringName(str(nm)))
	var layers: Array = data.get("layers", [])
	_weights.clear()
	var d_in := FEAT_DIM * _n_ctx
	for layer in layers:
		var n_out: int = int(layer["out"])
		var n_in: int = int(layer["in"])
		var w := PackedFloat32Array(layer["w"])
		var b := PackedFloat32Array(layer["b"])
		if n_in != d_in or w.size() != n_in * n_out or b.size() != n_out:
			push_error("NeuralClassifier: layer shape mismatch in " + path)
			return false
		_weights.append({"w": w, "b": b, "out": n_out, "in": n_in})
		d_in = n_out
	if _weights.is_empty() or d_in != labels.size() or labels.size() < 2:
		push_error("NeuralClassifier: output size does not match the classes")
		return false
	return true
