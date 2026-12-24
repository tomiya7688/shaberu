# Synthetic speech helpers for voice tests. Not a test suite (no test_ prefix).
# Vowels/nasals: impulse train at pitch f0 through formant resonators. Fricative: noise through a resonator.
extends RefCounted

static func resonate(input: PackedFloat32Array, f: float, bw: float, rate: float) -> PackedFloat32Array:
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


static func normalize_peak(y: PackedFloat32Array, peak_target: float) -> PackedFloat32Array:
	var peak := 0.0
	for s in y:
		peak = maxf(peak, absf(s))
	if peak > 0.0:
		for i in y.size():
			y[i] = y[i] * peak_target / peak
	return y


static func impulse_train(f0: float, rate: float, seconds: float) -> PackedFloat32Array:
	var n := int(rate * seconds)
	var period := int(round(rate / f0))
	var src := PackedFloat32Array()
	src.resize(n)
	for i in n:
		src[i] = 1.0 if i % period == 0 else 0.0
	return src


# Two-formant vowel (a, i, u, e, o).
static func vowel(f1: float, f2: float, f0: float, rate: float, seconds: float) -> PackedFloat32Array:
	var src := impulse_train(f0, rate, seconds)
	var y := resonate(resonate(src, f1, 80.0, rate), f2, 100.0, rate)
	return normalize_peak(y, 0.5)


# Nasal hum (n): one low formant, weak energy above it.
static func nasal(f1: float, f0: float, rate: float, seconds: float) -> PackedFloat32Array:
	var src := impulse_train(f0, rate, seconds)
	var low := resonate(src, f1, 100.0, rate)
	var high := resonate(src, 1000.0, 150.0, rate)
	var y := PackedFloat32Array()
	y.resize(low.size())
	for i in low.size():
		y[i] = low[i] + 0.05 * high[i]
	return normalize_peak(y, 0.5)


# Unvoiced fricative (shi): white noise shaped around 4.5 kHz, scaled to the given RMS.
static func fricative(rate: float, seconds: float, rms: float, seed_value: int = 7) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var n := int(rate * seconds)
	var noise := PackedFloat32Array()
	noise.resize(n)
	for i in n:
		noise[i] = rng.randf_range(-1.0, 1.0)
	var y := resonate(noise, 4500.0, 1500.0, rate)
	var energy := 0.0
	for s in y:
		energy += s * s
	var k := rms / maxf(sqrt(energy / n), 1e-9)
	for i in n:
		y[i] = y[i] * k
	return y


# White noise with the given RMS (uniform distribution).
static func white_noise(rate: float, seconds: float, rms: float, seed_value: int = 11) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var n := int(rate * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	var amp := rms * sqrt(3.0)  # uniform on [-amp, amp] has RMS amp / sqrt(3)
	for i in n:
		out[i] = rng.randf_range(-amp, amp)
	return out


# One 30 ms frame taken from the middle of the signal (past filter start-up).
static func frame(sig: PackedFloat32Array, rate: float, start_sec: float = 0.2) -> PackedFloat32Array:
	var n := int(rate * 0.03)
	var start := int(rate * start_sec)
	return sig.slice(start, start + n)
