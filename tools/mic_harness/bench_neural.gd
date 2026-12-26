extends SceneTree
## Per-frame cost of the neural recogniser in Godot (GDScript only), for model candidates.
##
## Usage: godot --headless --path <project> -s tools/mic_harness/bench_neural.gd -- <model.json> [<model.json> ...]
## For each file it times (a) NeuralClassifier.classify on 30 ms frames at 48 kHz (features + network, the real
## per-frame path) and (b) the network alone (_forward on a fixed input). Prints mean and p95 in ms.
## The budget in the docs is 5 ms per 30 ms frame.

const FRAMES := 400
const WARMUP := 40


func _init() -> void:
	var paths: Array = []
	for a in OS.get_cmdline_user_args():
		paths.append(a)
	if paths.is_empty():
		push_error("bench_neural: give at least one model.json path after --")
		quit(2)
		return
	for p in paths:
		_bench(str(p))
	quit(0)


func _sample(i: int) -> float:
	var t := i / 48000.0
	return 0.3 * sin(TAU * 220.0 * t) + 0.2 * sin(TAU * 1100.0 * t + 0.7) + 0.1 * sin(TAU * 2600.0 * t) \
		+ 0.05 * cos(0.001 * float(i) * float(i) + 0.3)


func _bench(path: String) -> void:
	var nc := NeuralClassifier.new(path)
	if not nc.is_ready():
		print("%s: not ready (load failed)" % path)
		return
	var frames: Array = []
	for k in FRAMES + WARMUP:
		var f := PackedFloat32Array()
		f.resize(1440)
		for i in 1440:
			f[i] = _sample(k * 1440 + i)
		frames.append(f)
	var times_total: Array = []
	for k in frames.size():
		var t0 := Time.get_ticks_usec()
		nc.classify(frames[k], 48000.0)
		var dt := (Time.get_ticks_usec() - t0) / 1000.0
		if k >= WARMUP:
			times_total.append(dt)
	# Network only: a fixed input of the right size.
	var x := PackedFloat64Array()
	x.resize(nc._n_ctx * NeuralClassifier.FEAT_DIM)
	for i in x.size():
		x[i] = sin(float(i))
	var times_net: Array = []
	for k in FRAMES + WARMUP:
		var t0 := Time.get_ticks_usec()
		nc._forward(x)
		var dt := (Time.get_ticks_usec() - t0) / 1000.0
		if k >= WARMUP:
			times_net.append(dt)
	print("%s" % path.get_file())
	print("  classify (features+network): mean %.3f ms, p95 %.3f ms" % [_mean(times_total), _pct(times_total, 0.95)])
	print("  network only:                mean %.3f ms, p95 %.3f ms" % [_mean(times_net), _pct(times_net, 0.95)])


func _mean(v: Array) -> float:
	var s := 0.0
	for x in v:
		s += x
	return s / v.size()


func _pct(v: Array, p: float) -> float:
	var c := v.duplicate()
	c.sort()
	return c[mini(c.size() - 1, int(round(p * (c.size() - 1))))]
