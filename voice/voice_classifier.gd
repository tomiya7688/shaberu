class_name VoiceClassifier
extends RefCounted
## Labels one ~30 ms audio frame as a Japanese vowel: &"a", &"u", &"i", or &"" (silence/unknown).
## Method: Hamming window -> LPC (autocorrelation, Levinson-Durbin) -> LPC envelope sampled on a
## frequency grid -> first two envelope peaks are F1 and F2 -> rule-based vowel decision.
## No pre-emphasis: a fixed 0.97 tilt is rate-dependent and hid F1 at 48 kHz.

const MIN_RMS := 0.01
## Prediction gain (signal energy / LPC residual energy). Noise is near 1; voiced speech is well above.
const MIN_PREDICTION_GAIN := 4.0
## Low LPC order keeps the envelope smooth; higher orders latch onto pitch harmonics (spurious peaks).
const LPC_ORDER := 12
const F1_MIN := 200.0
const F1_MAX := 1200.0
const F2_MAX := 3500.0
const F2_MIN_GAP := 150.0    # F2 must be at least this far above F1
const A_F1_THRESHOLD := 550.0 # F1 at or above this -> a
const U_I_F2_THRESHOLD := 2000.0 # F2 below this -> u, otherwise i
const GRID_STEP_HZ := 10.0


func classify(samples: PackedFloat32Array, rate: float) -> StringName:
	var n := samples.size()
	if n < 32 or rate <= 0.0:
		return &""

	var energy := 0.0
	for s in samples:
		energy += s * s
	if sqrt(energy / n) < MIN_RMS:
		return &""

	# Hamming window.
	var x := PackedFloat64Array()
	x.resize(n)
	for i in n:
		var s: float = samples[i]
		var w := 0.54 - 0.46 * cos(TAU * i / (n - 1))
		x[i] = s * w

	var order := LPC_ORDER
	var r := PackedFloat64Array()
	r.resize(order + 1)
	for k in order + 1:
		var acc := 0.0
		for i in n - k:
			acc += x[i] * x[i + k]
		r[k] = acc
	if r[0] <= 0.0:
		return &""

	var lpc := _levinson(r, order)
	var err: float = lpc[0]
	var a: PackedFloat64Array = lpc[1]
	if err <= 0.0 or r[0] / err < MIN_PREDICTION_GAIN:
		return &""

	var f1 := 0.0
	var f2 := 0.0
	var peaks := _envelope_peaks(a, rate, minf(F2_MAX, rate * 0.5 - 100.0))
	for p in peaks:
		if f1 == 0.0:
			if p >= F1_MIN and p <= F1_MAX:
				f1 = p
		elif p >= f1 + F2_MIN_GAP:
			f2 = p
			break
	if f1 == 0.0 or f2 == 0.0:
		return &""

	if f1 >= A_F1_THRESHOLD:
		return &"a"
	return &"u" if f2 < U_I_F2_THRESHOLD else &"i"


## Returns [prediction_error_energy, a] where a[0] = 1 and A(z) = sum a[k] z^-k.
func _levinson(r: PackedFloat64Array, order: int) -> Array:
	var a := PackedFloat64Array()
	a.resize(order + 1)
	a[0] = 1.0
	var err := r[0]
	for i in range(1, order + 1):
		var acc := r[i]
		for j in range(1, i):
			acc += a[j] * r[i - j]
		var k := -acc / err
		var next := a.duplicate()
		for j in range(1, i):
			next[j] = a[j] + k * a[i - j]
		next[i] = k
		a = next
		err *= (1.0 - k * k)
		if err <= 0.0:
			break
	return [err, a]


## Local maxima of the LPC envelope 1/|A(e^jw)|^2 within [F1_MIN, f_max], in Hz, ascending.
func _envelope_peaks(a: PackedFloat64Array, rate: float, f_max: float) -> PackedFloat64Array:
	var freqs := PackedFloat64Array()
	var env := PackedFloat64Array()
	var f := F1_MIN
	while f <= f_max:
		var w := TAU * f / rate
		var re := 0.0
		var im := 0.0
		for k in a.size():
			re += a[k] * cos(w * k)
			im -= a[k] * sin(w * k)
		freqs.append(f)
		env.append(1.0 / maxf(re * re + im * im, 1e-12))
		f += GRID_STEP_HZ

	var peaks := PackedFloat64Array()
	for i in range(1, env.size() - 1):
		if env[i] > env[i - 1] and env[i] >= env[i + 1]:
			peaks.append(freqs[i])
	return peaks
