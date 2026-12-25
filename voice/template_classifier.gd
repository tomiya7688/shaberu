class_name TemplateClassifier
extends RefCounted
## Per-player recogniser: labels one frame by its nearest calibration template in MFCC space (VoiceFeatures),
## with a noise gate and a rejection distance. Same interface as VoiceClassifier (classify, loudness, pitch_hz)
## so VoiceInput can use either. Built from a calibration (VoiceCalibration.build) or loaded from a saved file.
##
## Cepstral mean handling: templates are stored minus the calibration mean (mean of all calibration frames).
## At run time the input is compared after subtracting a running mean of recent loud frames, which starts at the
## calibration mean and follows slow changes in the microphone/room. Only frames that pass the noise gate
## update it, so silence does not pull it.

const SCHEMA_VERSION := 1
const LABELS: Array[StringName] = [&"a", &"i", &"u", &"e", &"o", &"n", &"shi"]
## Noise gate: at least this RMS, and GATE_FLOOR_FACTOR times the room's noise floor measured in calibration.
const MIN_GATE_RMS := 0.004
const GATE_FLOOR_FACTOR := 3.0
## Running cepstral mean: weight of each new loud frame (0.01 = about 3 s of speech).
const MEAN_RATE := 0.01
## Ratio test: the nearest template's distance must be at most this share of the nearest distance to any OTHER
## sound. A frame that fits two sounds about equally (noise, transitions) is not labelled.
const MAX_RATIO := 0.9

## RMS of the last classified frame, and pitch (not estimated by this recogniser: always 0).
var loudness := 0.0
var pitch_hz := 0.0
var gate_rms := MIN_GATE_RMS
## Squared distance above which a frame is rejected as unknown.
var reject_d2 := INF
## Squared distance from the last frame that passed the gate to its nearest template (INF before any).
var last_d2 := INF
var calibration_mean := PackedFloat32Array()

var _dim := VoiceFeatures.N_CEP
var _vec := PackedFloat32Array() # templates, flattened: template k at k * _dim
var _lab: Array[StringName] = []
var _lab_idx := PackedInt32Array() # index into LABELS for each template
var _run_mean := PackedFloat32Array()
var _features := VoiceFeatures.new()


static func gate_for_floor(floor_rms: float) -> float:
	return maxf(MIN_GATE_RMS, GATE_FLOOR_FACTOR * floor_rms)


## Builds from a calibration dictionary (see to_data). Returns null if the data is not a valid calibration.
static func from_data(d: Dictionary) -> TemplateClassifier:
	if validate(d) != "":
		return null
	var c := TemplateClassifier.new()
	c.gate_rms = float(d["gate_rms"])
	c.reject_d2 = float(d["reject_d2"])
	c.calibration_mean = _packed(d["mean"])
	c._run_mean = c.calibration_mean.duplicate()
	c._vec = _packed(d["vectors"])
	for s in d["labels"]:
		c._lab.append(StringName(s))
		c._lab_idx.append(LABELS.find(StringName(s)))
	return c


## "" when d is a usable calibration, else the reason.
static func validate(d: Dictionary) -> String:
	if int(d.get("version", -1)) != SCHEMA_VERSION:
		return "version"
	var dim := VoiceFeatures.N_CEP
	if not (d.get("mean") is Array) or (d["mean"] as Array).size() != dim:
		return "mean"
	var labels: Array = d.get("labels", [])
	var vecs: Array = d.get("vectors", [])
	if labels.is_empty() or vecs.size() != labels.size() * dim:
		return "vectors"
	for s in labels:
		if not LABELS.has(StringName(s)):
			return "label " + str(s)
	for v in vecs:
		if not (v is float or v is int):
			return "vector value"
	for k in ["gate_rms", "reject_d2"]:
		if not (d.get(k) is float or d.get(k) is int) or float(d[k]) < 0.0:
			return k
	return ""


## The stored form: plain JSON types. Labels are strings; vectors are flattened.
static func to_data(mean: PackedFloat32Array, labels: Array, vectors: PackedFloat32Array, gate: float, reject: float) -> Dictionary:
	var lab := []
	for s in labels:
		lab.append(String(s))
	return {"version": SCHEMA_VERSION, "dim": VoiceFeatures.N_CEP, "mean": Array(mean), "labels": lab,
		"vectors": Array(vectors), "gate_rms": gate, "reject_d2": reject}


static func read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


static func write_file(path: String, d: Dictionary) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(d))
	f.close()
	return true


static func _packed(a: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(a.size())
	for i in a.size():
		out[i] = float(a[i])
	return out


## Number of templates (frames) in the recogniser.
func template_count() -> int:
	return _lab.size()


## Back to the calibration mean (call when the game resets the voice input).
func reset_mean() -> void:
	_run_mean = calibration_mean.duplicate()


func classify(samples: PackedFloat32Array, rate: float) -> StringName:
	loudness = 0.0
	pitch_hz = 0.0
	var n := samples.size()
	if n < 32 or rate <= 0.0 or _lab.is_empty():
		return &""
	var energy := 0.0
	for s in samples:
		energy += s * s
	loudness = sqrt(energy / n)
	if loudness < gate_rms:
		return &""

	last_d2 = INF
	var f := _features.features(samples, rate)
	var x := PackedFloat32Array()
	x.resize(_dim)
	for j in _dim:
		x[j] = f[j] - _run_mean[j]
		_run_mean[j] += MEAN_RATE * (f[j] - _run_mean[j])

	var best := -1
	var best_d := INF
	var count := _lab.size()
	var per_label := PackedFloat64Array()
	per_label.resize(LABELS.size())
	per_label.fill(INF)
	for k in count:
		var base := k * _dim
		var d := 0.0
		for j in _dim:
			var t := x[j] - _vec[base + j]
			d += t * t
			if d >= per_label[_lab_idx[k]] and d >= best_d:
				break
		if d < per_label[_lab_idx[k]]:
			per_label[_lab_idx[k]] = d
		if d < best_d:
			best_d = d
			best = k
	last_d2 = best_d
	if best < 0 or best_d > reject_d2:
		return &""
	var other := INF
	for li in LABELS.size():
		if li != _lab_idx[best]:
			other = minf(other, per_label[li])
	if other < INF and best_d > MAX_RATIO * MAX_RATIO * other:
		return &""
	return _lab[best]
