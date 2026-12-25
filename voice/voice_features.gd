class_name VoiceFeatures
extends RefCounted
## MFCC front end for the calibrated recogniser. One 30 ms frame in, 12 cepstral coefficients out (c1..c12;
## c0 is dropped because loudness is handled separately by the noise gate).
## Chain: low-pass + decimate to 16 kHz -> pre-emphasis (0.97) -> Hamming window over 480 samples, zero-padded
## to 512 -> |FFT|^2 -> 24 triangular mel filters (100-7600 Hz) -> log -> DCT-II.
## Instances hold the FFT twiddles, bit-reversal table, mel weights and DCT matrix, so one instance per
## recogniser; features() allocates only its output and a few scratch arrays.

const RATE := 16000.0
const FRAME := 480 # 30 ms at 16 kHz
const NFFT := 512
const NBINS := 257 # NFFT / 2 + 1
const N_MEL := 24
const N_CEP := 12 # c1..c12
const F_LO := 100.0
const F_HI := 7600.0
const PREEMPH := 0.97
const RESAMPLE_CUTOFF_HZ := 7200.0
const RESAMPLE_HALF_TAPS := 12

var _window := PackedFloat64Array()
var _bitrev := PackedInt32Array()
var _cos_t := PackedFloat64Array() # twiddles for k in 0..NFFT/2-1
var _sin_t := PackedFloat64Array()
## Sparse mel filters: for filter m, bins _mel_start[m] .. _mel_start[m] + _mel_w[m].size() - 1.
var _mel_start := PackedInt32Array()
var _mel_w: Array = [] # Array of PackedFloat64Array
## DCT-II basis, row j (0..N_CEP-1 for c1..c12) at j * N_MEL.
var _dct := PackedFloat64Array()
var _re := PackedFloat64Array()
var _im := PackedFloat64Array()
var _pow := PackedFloat64Array()
var _k_rate := -1.0
var _k_n := -1
var _k_start := PackedInt32Array()
var _k_w: Array = []


func _init() -> void:
	_window.resize(FRAME)
	for i in FRAME:
		_window[i] = 0.54 - 0.46 * cos(TAU * i / (FRAME - 1))
	_bitrev.resize(NFFT)
	var bits := 9
	for i in NFFT:
		var r := 0
		for b in bits:
			r = (r << 1) | ((i >> b) & 1)
		_bitrev[i] = r
	_cos_t.resize(NFFT / 2)
	_sin_t.resize(NFFT / 2)
	for k in NFFT / 2:
		_cos_t[k] = cos(TAU * k / NFFT)
		_sin_t[k] = -sin(TAU * k / NFFT)
	_build_mel()
	_dct.resize(N_CEP * N_MEL)
	for j in N_CEP:
		for m in N_MEL:
			_dct[j * N_MEL + m] = cos(PI * (j + 1) * (m + 0.5) / N_MEL)
	_re.resize(NFFT)
	_im.resize(NFFT)
	_pow.resize(NBINS)


static func hz_to_mel(f: float) -> float:
	return 2595.0 * log(1.0 + f / 700.0) / log(10.0)


static func mel_to_hz(m: float) -> float:
	return 700.0 * (pow(10.0, m / 2595.0) - 1.0)


func _build_mel() -> void:
	var m_lo := hz_to_mel(F_LO)
	var m_hi := hz_to_mel(F_HI)
	var pts := PackedFloat64Array()
	pts.resize(N_MEL + 2)
	for i in N_MEL + 2:
		pts[i] = mel_to_hz(m_lo + (m_hi - m_lo) * i / (N_MEL + 1))
	_mel_start.resize(N_MEL)
	_mel_w.clear()
	for m in N_MEL:
		var lo := pts[m]
		var mid := pts[m + 1]
		var hi := pts[m + 2]
		var first := -1
		var w := PackedFloat64Array()
		for b in NBINS:
			var f := b * RATE / NFFT
			var v := 0.0
			if f > lo and f < mid:
				v = (f - lo) / (mid - lo)
			elif f >= mid and f < hi:
				v = (hi - f) / (hi - mid)
			if v > 0.0:
				if first < 0:
					first = b
				w.append(v)
		_mel_start[m] = maxi(first, 0)
		_mel_w.append(w)


## 12 cepstral coefficients (c1..c12) of one frame at `rate`. `frame` may be any length >= 32.
func features(frame: PackedFloat32Array, rate: float) -> PackedFloat32Array:
	var logmel := log_mel(frame, rate)
	var out := PackedFloat32Array()
	out.resize(N_CEP)
	for j in N_CEP:
		var c := 0.0
		var base := j * N_MEL
		for m in N_MEL:
			c += _dct[base + m] * logmel[m]
		out[j] = c
	return out


## Natural log of the power in each of the N_MEL mel bands of one frame at `rate` (the front end before the DCT).
## The neural recogniser (NeuralClassifier) builds its features from this, mirrored in tools/train/features.py.
func log_mel(frame: PackedFloat32Array, rate: float) -> PackedFloat64Array:
	var x := _resample_16k(frame, rate)
	var n := mini(x.size(), FRAME)
	# Pre-emphasis + window into the FFT buffer.
	for i in NFFT:
		_re[i] = 0.0
		_im[i] = 0.0
	var prev := 0.0
	for i in n:
		var s := float(x[i])
		var e := s - PREEMPH * prev
		prev = s
		_re[i] = e * _window[i] if i < FRAME else 0.0
	_fft()
	for b in NBINS:
		_pow[b] = _re[b] * _re[b] + _im[b] * _im[b]
	var logmel := PackedFloat64Array()
	logmel.resize(N_MEL)
	for m in N_MEL:
		var acc := 0.0
		var w: PackedFloat64Array = _mel_w[m]
		var s0: int = _mel_start[m]
		for k in w.size():
			acc += w[k] * _pow[s0 + k]
		logmel[m] = log(maxf(acc, 1e-10))
	return logmel


## In-place iterative radix-2 FFT on _re/_im (length NFFT, forward transform).
func _fft() -> void:
	for i in NFFT:
		var r: int = _bitrev[i]
		if r > i:
			var tr := _re[i]
			_re[i] = _re[r]
			_re[r] = tr
			var ti := _im[i]
			_im[i] = _im[r]
			_im[r] = ti
	var size := 2
	while size <= NFFT:
		var half := size >> 1
		var step := NFFT / size
		var start := 0
		while start < NFFT:
			for k in half:
				var wr: float = _cos_t[k * step]
				var wi: float = _sin_t[k * step]
				var a := start + k
				var b := a + half
				var tr: float = _re[b] * wr - _im[b] * wi
				var ti: float = _re[b] * wi + _im[b] * wr
				_re[b] = _re[a] - tr
				_im[b] = _im[a] - ti
				_re[a] += tr
				_im[a] += ti
			start += size
		size <<= 1


## Low-pass (windowed sinc) and decimate to RATE. Input at or below RATE is returned unchanged.
## The filter taps for each output sample depend only on the rate and the output index, so they are computed
## once per rate (see _kernels_for) and reused every frame.
func _resample_16k(samples: PackedFloat32Array, rate: float) -> PackedFloat32Array:
	if rate <= RATE:
		return samples
	var n := samples.size()
	var m := int(floor(n * RATE / rate))
	_kernels_for(rate, n)
	var out := PackedFloat32Array()
	out.resize(m)
	for j in m:
		var c0: int = _k_start[j]
		var w: PackedFloat64Array = _k_w[j]
		var acc := 0.0
		for k in w.size():
			acc += samples[c0 + k] * w[k]
		out[j] = acc
	return out


## Builds the normalised resampling taps for `n` input samples at `rate` (cached while rate and n are unchanged).
func _kernels_for(rate: float, n: int) -> void:
	if rate == _k_rate and n == _k_n:
		return
	_k_rate = rate
	_k_n = n
	var m := int(floor(n * RATE / rate))
	_k_start = PackedInt32Array()
	_k_w = []
	var fc := RESAMPLE_CUTOFF_HZ / rate
	for j in m:
		var t := j * rate / RATE
		var c := int(floor(t))
		var lo := maxi(0, c - RESAMPLE_HALF_TAPS + 1)
		var hi := mini(n, c + RESAMPLE_HALF_TAPS + 1)
		var w := PackedFloat64Array()
		var wsum := 0.0
		for i in range(lo, hi):
			var tau: float = i - t
			var px := 2.0 * fc * tau
			var sinc := 1.0 if px == 0.0 else sin(PI * px) / (PI * px)
			var h := 2.0 * fc * sinc * (0.5 + 0.5 * cos(PI * tau / RESAMPLE_HALF_TAPS))
			w.append(h)
			wsum += h
		for k in w.size():
			w[k] = w[k] / wsum if wsum != 0.0 else 0.0
		_k_start.append(lo)
		_k_w.append(w)
