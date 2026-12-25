class_name VoiceClassifier
extends RefCounted
## Labels one ~30 ms audio frame as &"a", &"i", &"u", &"e", &"o", &"n", &"shi", or &"" (silence/unknown).
## Also exposes the last frame's loudness (RMS) and pitch (Hz, 0 when unvoiced).
## Voiced frames: low-pass + decimate to 16 kHz -> Hamming window -> LPC (autocorrelation, Levinson-Durbin,
## order 12) -> LPC envelope on a frequency grid -> first two envelope peaks are F1 and F2 (a missing F2 is
## looked up again at the full rate). Vowels: nearest log-formant template.
## Nasal "n": low F1 with weak energy above it. Unvoiced "shi": loud, high-band-heavy, low prediction gain.

const MIN_RMS := 0.01
## Formants are read at this rate (see classify): the frame is low-passed and decimated from the capture rate.
const ANALYSIS_RATE := 16000.0
const RESAMPLE_CUTOFF_HZ := 7200.0
const RESAMPLE_HALF_TAPS := 12
## Unvoiced frames only count as "shi" above this RMS, so quiet room noise stays silent.
const SHI_MIN_RMS := 0.04
## E(second difference) / E(signal). White noise ~6, a 4.5 kHz-centred fricative is far above 1, vowels are far below.
const SHI_MIN_HF := 1.0
## Nasal "n": F1 at or below N_F1_MAX and the second envelope peak at most N_F2_REL_MAX times F1's power.
const N_F1_MAX := 320.0
const N_F2_REL_MAX := 0.005
## Prediction gain (signal energy / LPC residual energy). Noise is near 1; voiced speech is well above.
const MIN_PREDICTION_GAIN := 4.0
## Low LPC order keeps the envelope smooth; higher orders latch onto pitch harmonics (spurious peaks).
const LPC_ORDER := 12
const F1_MIN := 200.0
const F1_MAX := 1200.0
const F2_MAX := 3500.0
const F2_MIN_GAP := 150.0 # F2 must be at least this far above F1
const GRID_STEP_HZ := 10.0
const PITCH_MIN := 60.0
const PITCH_MAX := 400.0
const PITCH_MIN_CORR := 0.5
## Formant templates (F1, F2) per vowel: one adult male and one adult female value.
const VOWEL_TEMPLATES := {
	&"a": [Vector2(800.0, 1200.0), Vector2(1000.0, 1400.0)],
	&"i": [Vector2(300.0, 2300.0), Vector2(350.0, 2800.0)],
	&"u": [Vector2(350.0, 1300.0), Vector2(400.0, 1700.0)],
	&"e": [Vector2(500.0, 1900.0), Vector2(600.0, 2300.0)],
	&"o": [Vector2(480.0, 900.0), Vector2(550.0, 1050.0)],
}

## RMS of the last classified frame.
var loudness := 0.0
## Pitch of the last classified frame in Hz; 0 when unvoiced or no clear period.
var pitch_hz := 0.0


func classify(samples: PackedFloat32Array, rate: float) -> StringName:
	loudness = 0.0
	pitch_hz = 0.0
	var n := samples.size()
	if n < 32 or rate <= 0.0:
		return &""

	var energy := 0.0
	for s in samples:
		energy += s * s
	loudness = sqrt(energy / n)
	if loudness < MIN_RMS or energy <= 0.0:
		return &""

	var hf := _hf_ratio(samples, energy)

	# Formants are read at ANALYSIS_RATE. At 44.1/48 kHz an order-12 LPC spends its poles on the top
	# octaves and loses F1 (and F2 with it), so the frame is low-passed and decimated first.
	var an := _to_analysis_rate(samples, rate)
	var ar := minf(rate, ANALYSIS_RATE)
	var lpc := _lpc(an)
	if lpc.is_empty():
		return &""
	var err: float = lpc[0]
	var a: PackedFloat64Array = lpc[1]
	if err <= 0.0 or lpc[2] / err < MIN_PREDICTION_GAIN:
		# Unvoiced: fricatives are loud and high-band heavy; quiet noise is not.
		if loudness >= SHI_MIN_RMS and hf >= SHI_MIN_HF:
			return &"shi"
		return &""

	pitch_hz = _pitch(samples, rate)

	var peaks := _envelope_peaks(a, ar, minf(F2_MAX, ar * 0.5 - 100.0))
	var f1p := _f1_peak(peaks)
	var f2p := _f2_peak(peaks, f1p)
	if f1p.x != 0.0 and f2p.x == 0.0 and rate > ANALYSIS_RATE:
		# A weak F2 can vanish in the decimated envelope: the full-rate envelope is the fallback.
		var full := _lpc(samples)
		if not full.is_empty():
			f2p = _f2_peak(_envelope_peaks(full[1], rate, minf(F2_MAX, rate * 0.5 - 100.0)), f1p)
	if f1p.x == 0.0:
		return &""
	var f1 := f1p.x
	var f2 := f2p.x
	if f1 <= N_F1_MAX and (f2 == 0.0 or f2p.y <= N_F2_REL_MAX * f1p.y):
		return &"n"
	if f2 == 0.0:
		return &""
	return _nearest_vowel(f1, f2)


## First envelope peak inside [F1_MIN, F1_MAX] as Vector2(Hz, power); Vector2.ZERO if none.
func _f1_peak(peaks: Array) -> Vector2:
	for p: Vector2 in peaks:
		if p.x >= F1_MIN and p.x <= F1_MAX:
			return p
	return Vector2.ZERO


## First envelope peak at least F2_MIN_GAP above f1 as Vector2(Hz, power); Vector2.ZERO if none.
func _f2_peak(peaks: Array, f1: Vector2) -> Vector2:
	if f1.x == 0.0:
		return Vector2.ZERO
	for p: Vector2 in peaks:
		if p.x >= f1.x + F2_MIN_GAP:
			return p
	return Vector2.ZERO


## Hamming-windowed LPC of one frame: [prediction_error_energy, a, autocorrelation r0], or [] if silent.
func _lpc(frame: PackedFloat32Array) -> Array:
	var m := frame.size()
	var x := PackedFloat64Array()
	x.resize(m)
	for i in m:
		var w := 0.54 - 0.46 * cos(TAU * i / (m - 1))
		x[i] = frame[i] * w
	var order := LPC_ORDER
	var r := PackedFloat64Array()
	r.resize(order + 1)
	for k in order + 1:
		var acc := 0.0
		for i in m - k:
			acc += x[i] * x[i + k]
		r[k] = acc
	if r[0] <= 0.0:
		return []
	var res := _levinson(r, order)
	return [res[0], res[1], r[0]]


## Low-pass (windowed sinc, cutoff RESAMPLE_CUTOFF_HZ) and resample to ANALYSIS_RATE. Input at or below
## ANALYSIS_RATE is returned unchanged. Each output sample is evaluated at its fractional input position.
func _to_analysis_rate(samples: PackedFloat32Array, rate: float) -> PackedFloat32Array:
	if rate <= ANALYSIS_RATE:
		return samples
	var n := samples.size()
	var m := int(floor(n * ANALYSIS_RATE / rate))
	var out := PackedFloat32Array()
	out.resize(m)
	var fc := RESAMPLE_CUTOFF_HZ / rate # cycles per input sample
	for j in m:
		var t := j * rate / ANALYSIS_RATE
		var c := int(floor(t))
		var acc := 0.0
		var wsum := 0.0
		for i in range(maxi(0, c - RESAMPLE_HALF_TAPS + 1), mini(n, c + RESAMPLE_HALF_TAPS + 1)):
			var tau: float = i - t
			var h := 2.0 * fc * _sinc(2.0 * fc * tau) * (0.5 + 0.5 * cos(PI * tau / RESAMPLE_HALF_TAPS))
			acc += samples[i] * h
			wsum += h
		out[j] = acc / wsum if wsum != 0.0 else 0.0
	return out


func _sinc(x: float) -> float:
	return 1.0 if x == 0.0 else sin(PI * x) / (PI * x)


## E(second difference) / E(signal). Large for hiss, small for low-frequency voiced sound.
func _hf_ratio(samples: PackedFloat32Array, energy: float) -> float:
	var n := samples.size()
	if n < 3 or energy <= 0.0:
		return 0.0
	var d2 := 0.0
	for i in range(2, n):
		var d: float = samples[i] - 2.0 * samples[i - 1] + samples[i - 2]
		d2 += d * d
	return d2 / energy


## Autocorrelation pitch over 60-400 Hz. Frames are decimated to about 16 kHz first (plenty for pitch).
func _pitch(samples: PackedFloat32Array, rate: float) -> float:
	var step := maxi(1, int(round(rate / 16000.0)))
	var m := samples.size() / step
	var x := PackedFloat64Array()
	x.resize(m)
	for i in m:
		x[i] = samples[i * step]
	var eff_rate := rate / step
	var lag_min := maxi(2, int(eff_rate / PITCH_MAX))
	var lag_max := mini(m - 2, int(eff_rate / PITCH_MIN))
	if lag_max <= lag_min:
		return 0.0
	# prefix[k] = sum of x[0..k-1]^2 so each lag's energies are O(1).
	var prefix := PackedFloat64Array()
	prefix.resize(m + 1)
	for i in m:
		prefix[i + 1] = prefix[i] + x[i] * x[i]
	var corrs := PackedFloat64Array()
	corrs.resize(lag_max + 1)
	var best_corr := 0.0
	for lag in range(lag_min, lag_max + 1):
		var c := 0.0
		for i in m - lag:
			c += x[i] * x[i + lag]
		var e1: float = prefix[m - lag]
		var e2: float = prefix[m] - prefix[lag]
		var denom := sqrt(e1 * e2)
		var corr := c / denom if denom > 0.0 else 0.0
		corrs[lag] = corr
		best_corr = maxf(best_corr, corr)
	if best_corr < PITCH_MIN_CORR:
		return 0.0
	# Multiples of the period correlate about as well; take the shortest lag close to the maximum.
	for lag in range(lag_min, lag_max + 1):
		if corrs[lag] >= 0.9 * best_corr:
			return eff_rate / lag
	return 0.0


func _nearest_vowel(f1: float, f2: float) -> StringName:
	var best: StringName = &""
	var best_d := INF
	for label in VOWEL_TEMPLATES:
		for t: Vector2 in VOWEL_TEMPLATES[label]:
			var d := pow(log(f1 / t.x), 2) + pow(log(f2 / t.y), 2)
			if d < best_d:
				best_d = d
				best = label
	return best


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


## Local maxima of the LPC envelope 1/|A(e^jw)|^2 within [F1_MIN, f_max] as Vector2(Hz, power), ascending.
func _envelope_peaks(a: PackedFloat64Array, rate: float, f_max: float) -> Array:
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

	var peaks: Array = []
	for i in range(1, env.size() - 1):
		if env[i] > env[i - 1] and env[i] >= env[i + 1]:
			peaks.append(Vector2(freqs[i], env[i]))
	return peaks
