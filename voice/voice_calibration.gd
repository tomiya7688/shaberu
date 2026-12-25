class_name VoiceCalibration
extends RefCounted
## Collects one player's voice for the TemplateClassifier. Driven frame by frame (feed) so the same code runs
## in the calibration screen (fed by VoiceInput.frame_received) and offline (tools/mic_harness/calibrate_offline.gd).
##
## Steps, in order: "silence" (SILENCE_FRAMES of room noise: sets the noise floor), then each sound in
## TemplateClassifier.LABELS, BURSTS_NEEDED utterances each. A burst is a run of loud frames, ended by
## BURST_END_SILENT quiet frames. Too short or too long bursts are dropped with a message and the player is asked
## again. Each accepted burst keeps the frames near its peak loudness (KEEP_REL), so onsets and tails are left out.
##
## build() turns the bursts into templates. collisions() finds sounds that the other sounds' templates would
## take for them (leave-one-burst-out), so the screen can offer a redo.

const SILENCE_FRAMES := 45 ## 1.35 s of room noise
const BURSTS_NEEDED := 3
const MIN_BURST_FRAMES := 2 ## 60 ms (TTS mora-length takes are 2-5 frames)
const MAX_BURST_FRAMES := 40 ## 1.2 s: longer loud runs are noise, not a sound
const BURST_END_SILENT := 3 ## 90 ms of quiet ends a burst
const KEEP_REL := 0.1 ## keep the frames at or above this fraction of the burst's peak RMS
const MIN_ACTIVE_RMS := 0.006
const REJECT_SCALE := 1.5 ## rejection distance = REJECT_SCALE x the 95th percentile of leave-one-out distances
## ...but never below this share of the median distance from a frame to the nearest frame of another sound, so a
## very uniform calibration cannot make the rejection so tight that the player's own sounds are dropped.
const REJECT_FLOOR_SCALE := 0.5
const COLLISION_FRAC := 0.25 ## a sound is in collision when this share of its frames is taken for another sound

const STEP_SILENCE := &"silence"

var step := 0
var floor_rms := 0.0
var message := ""
## label -> Array of bursts; a burst is an Array of PackedFloat32Array features (c1..c12).
var bursts := {}

var _features := VoiceFeatures.new()
var _silence: PackedFloat64Array = PackedFloat64Array()
var _cur: Array = [] # [features, rms] of the burst being heard
var _cur_rms: PackedFloat64Array = PackedFloat64Array()
var _in_burst := false
var _silent_run := 0
var _heard := false # any loud frame in this step yet (for the "too quiet" hint)


func _init() -> void:
	for s in TemplateClassifier.LABELS:
		bursts[s] = []


## Steps in order: silence, then the sounds.
static func step_names() -> Array[StringName]:
	var out: Array[StringName] = [STEP_SILENCE]
	out.append_array(TemplateClassifier.LABELS)
	return out


func step_label() -> StringName:
	var names := step_names()
	return names[mini(step, names.size() - 1)]


func is_done() -> bool:
	return step >= step_names().size()


func bursts_of(label: StringName) -> int:
	return (bursts.get(label, []) as Array).size()


## 0..1 progress through the whole calibration (silence counts as one step).
func progress() -> float:
	return clampf(float(step) / float(step_names().size()), 0.0, 1.0)


## Loud-enough threshold for a frame in the current step.
func active_gate() -> float:
	return maxf(MIN_ACTIVE_RMS, TemplateClassifier.GATE_FLOOR_FACTOR * floor_rms)


func feed(frame: PackedFloat32Array, rate: float) -> void:
	if is_done():
		return
	var rms := _rms(frame)
	if step_label() == STEP_SILENCE:
		_silence.append(rms)
		if _silence.size() >= SILENCE_FRAMES:
			floor_rms = _percentile(_silence, 0.9)
			_silence.clear()
			step += 1
			message = ""
		return
	var loud := rms >= active_gate()
	if not _in_burst:
		if loud:
			_in_burst = true
			_heard = true
			_silent_run = 0
			_cur.clear()
			_cur_rms.clear()
			_push(frame, rate, rms)
		elif not _heard:
			message = "「%s」と言ってください" % _sound_name(step_label())
		return
	if loud:
		_silent_run = 0
		_push(frame, rate, rms)
		if _cur.size() > MAX_BURST_FRAMES:
			_drop_burst("長すぎます。ひと息で言ってください")
	else:
		_silent_run += 1
		if _silent_run >= BURST_END_SILENT:
			_close_burst()


## Re-asks for one sound: its bursts are dropped and the calibration returns to it.
func redo(label: StringName) -> void:
	var names := step_names()
	var idx := names.find(label)
	if idx < 0:
		return
	bursts[label] = []
	_in_burst = false
	_cur.clear()
	_cur_rms.clear()
	_heard = false
	step = idx
	message = "「%s」をもう一度言ってください" % _sound_name(label)


## Templates from every accepted burst (features minus the calibration mean), with the gate and reject distance.
## Returns the stored calibration dictionary (TemplateClassifier.to_data form), or {} if nothing usable.
func build() -> Dictionary:
	var all := _all_frames() # Array of [label, burst_index, features]
	if all.is_empty():
		return {}
	var dim := VoiceFeatures.N_CEP
	var mean := PackedFloat32Array()
	mean.resize(dim)
	for e in all:
		var f: PackedFloat32Array = e[2]
		for j in dim:
			mean[j] += f[j]
	for j in dim:
		mean[j] /= all.size()
	var labels: Array = []
	var vectors := PackedFloat32Array()
	for e in all:
		labels.append(String(e[0]))
		var f: PackedFloat32Array = e[2]
		for j in dim:
			vectors.append(f[j] - mean[j])
	var gate := TemplateClassifier.gate_for_floor(floor_rms)
	var d2 := _leave_one_out(all)
	var reject := INF
	if not d2.is_empty():
		var inter := _nearest_other_label_d2s(all)
		var spread := REJECT_SCALE * sqrt(_percentile(d2, 0.95))
		var floor_d := REJECT_FLOOR_SCALE * sqrt(_percentile(inter, 0.5))
		reject = pow(maxf(spread, floor_d), 2)
	return TemplateClassifier.to_data(mean, labels, vectors, gate, reject)


## Sounds that the other sounds' templates would take for them. Each: {"label": sound, "with": other sound}.
func collisions() -> Array:
	var all := _all_frames()
	if all.is_empty():
		return []
	var confusion := {} # true label -> {predicted label -> count}
	var total := {}
	for i in all.size():
		var li: StringName = all[i][0]
		var pred := _nearest_other(all, i)
		total[li] = total.get(li, 0) + 1
		if pred != li and pred != &"":
			var row: Dictionary = confusion.get(li, {})
			row[pred] = row.get(pred, 0) + 1
			confusion[li] = row
	var out: Array = []
	for li in confusion:
		var wrong := 0
		var worst: StringName = &""
		var worst_n := 0
		var row: Dictionary = confusion[li]
		for p in row:
			wrong += row[p]
			if row[p] > worst_n:
				worst_n = row[p]
				worst = p
		if float(wrong) / float(total[li]) >= COLLISION_FRAC:
			out.append({"label": li, "with": worst})
	return out


static func _sound_name(label: StringName) -> String:
	match label:
		&"a": return "あ"
		&"i": return "い"
		&"u": return "う"
		&"e": return "え"
		&"o": return "お"
		&"n": return "ん"
		&"shi": return "し"
		STEP_SILENCE: return "無音"
	return String(label)


func _push(frame: PackedFloat32Array, rate: float, rms: float) -> void:
	_cur.append(_features.features(frame, rate))
	_cur_rms.append(rms)


func _drop_burst(text: String) -> void:
	_in_burst = false
	_cur.clear()
	_cur_rms.clear()
	_silent_run = 0
	message = text


func _close_burst() -> void:
	_in_burst = false
	_silent_run = 0
	var label := step_label()
	var n := _cur.size()
	if n < MIN_BURST_FRAMES:
		_drop_burst("短すぎます。もう一度「%s」" % _sound_name(label))
		return
	var peak := 0.0
	for r in _cur_rms:
		peak = maxf(peak, r)
	var kept: Array = []
	for k in n:
		if _cur_rms[k] >= KEEP_REL * peak:
			kept.append(_cur[k])
	(bursts[label] as Array).append(kept)
	_cur.clear()
	_cur_rms.clear()
	message = "%s 登録 (%d/%d)" % [_sound_name(label), bursts_of(label), BURSTS_NEEDED]
	if bursts_of(label) >= BURSTS_NEEDED:
		step = _next_incomplete(step + 1)
		message = "%s 登録できました" % _sound_name(label)
		_heard = false
	else:
		_heard = false


## The first step at or after `from` that still needs bursts; the end of the steps if none.
func _next_incomplete(from: int) -> int:
	var names := step_names()
	for k in range(from, names.size()):
		var name: StringName = names[k]
		if name == STEP_SILENCE or bursts_of(name) < BURSTS_NEEDED:
			return k
	return names.size()


## Every accepted frame as [label, burst index (unique across the whole calibration), features].
func _all_frames() -> Array:
	var out: Array = []
	var burst_id := 0
	for label in TemplateClassifier.LABELS:
		for burst in bursts[label]:
			for f in burst:
				out.append([label, burst_id, f])
			burst_id += 1
	return out


## Squared distance from frame i to its nearest frame in any other burst (the leave-one-burst-out distance).
func _nearest_other_d2(all: Array, i: int) -> Array:
	var dim := VoiceFeatures.N_CEP
	var fi: PackedFloat32Array = all[i][2]
	var bi: int = all[i][1]
	var best := INF
	var best_label: StringName = &""
	for k in all.size():
		if all[k][1] == bi:
			continue
		var fk: PackedFloat32Array = all[k][2]
		var d := 0.0
		for j in dim:
			var t := fi[j] - fk[j]
			d += t * t
		if d < best:
			best = d
			best_label = all[k][0]
	return [best, best_label]


func _nearest_other(all: Array, i: int) -> StringName:
	return _nearest_other_d2(all, i)[1]


## For each frame: squared distance to the nearest frame of a different sound.
func _nearest_other_label_d2s(all: Array) -> PackedFloat64Array:
	var dim := VoiceFeatures.N_CEP
	var out := PackedFloat64Array()
	for i in all.size():
		var fi: PackedFloat32Array = all[i][2]
		var best := INF
		for k in all.size():
			if all[k][0] == all[i][0]:
				continue
			var fk: PackedFloat32Array = all[k][2]
			var d := 0.0
			for j in dim:
				var t := fi[j] - fk[j]
				d += t * t
			best = minf(best, d)
		if best < INF:
			out.append(best)
	return out


func _leave_one_out(all: Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i in all.size():
		var r: Array = _nearest_other_d2(all, i)
		if r[0] < INF:
			out.append(r[0])
	return out


static func _rms(frame: PackedFloat32Array) -> float:
	if frame.is_empty():
		return 0.0
	var e := 0.0
	for s in frame:
		e += s * s
	return sqrt(e / frame.size())


static func _percentile(values, p: float) -> float:
	if values.size() == 0:
		return 0.0
	var v := PackedFloat64Array()
	for x in values:
		v.append(float(x))
	v.sort()
	var k := clampi(int(round(p * (v.size() - 1))), 0, v.size() - 1)
	return v[k]
