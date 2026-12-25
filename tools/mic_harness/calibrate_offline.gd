# Offline calibration: runs the game's VoiceCalibration over a calibration WAV (see gen_calibration.py) with
# the same 30 ms framing as VoiceInput, and writes the calibration file the game loads.
#
# Usage: godot --headless --path <repo> -s tools/mic_harness/calibrate_offline.gd -- \
#          --wav=<calib.wav> --out=<voice_calibration.json>
# Prints the step log, the noise floor, template count, collisions, and build time.
extends SceneTree

const FRAME_MS := 30.0


func _initialize() -> void:
	var wav := ""
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--wav="):
			wav = a.substr("--wav=".length())
		elif a.begins_with("--out="):
			out = a.substr("--out=".length())
	if wav == "" or out == "":
		push_error("calibrate_offline: need --wav and --out")
		quit(2)
		return
	var samples := _read_wav(wav)
	var rate := 48000.0
	var frame_n := int(rate * FRAME_MS / 1000.0)
	var cal := VoiceCalibration.new()
	var pos := 0
	var last_step := -1
	var last_msg := ""
	while pos + frame_n <= samples.size():
		cal.feed(samples.slice(pos, pos + frame_n), rate)
		pos += frame_n
		if cal.step != last_step:
			print("step %d (%s) at %.2f s  floor=%.4f" % [cal.step, cal.step_label(), float(pos) / rate, cal.floor_rms])
			last_step = cal.step
		if cal.message != last_msg and cal.message != "":
			print("  " + cal.message)
			last_msg = cal.message
	print("done=%s bursts=%s" % [cal.is_done(), str(cal.bursts.keys().map(func(k): return "%s:%d" % [k, cal.bursts_of(k)]))])
	var t0 := Time.get_ticks_usec()
	var data := cal.build()
	var build_ms := (Time.get_ticks_usec() - t0) / 1000.0
	if data.is_empty():
		push_error("calibrate_offline: nothing calibrated")
		quit(1)
		return
	var ok := TemplateClassifier.write_file(out, data)
	print("templates=%d gate=%.4f reject_d=%.3f build_ms=%.1f saved=%s" % [
		(data["labels"] as Array).size(), float(data["gate_rms"]), sqrt(float(data["reject_d2"])), build_ms, str(ok)])
	print("collisions: %s" % str(cal.collisions()))
	quit(0 if ok else 1)


# 16-bit PCM mono WAV reader. Returns samples in [-1, 1].
func _read_wav(path: String) -> PackedFloat32Array:
	var bytes := FileAccess.get_file_as_bytes(path)
	var pos := 12
	var data_at := -1
	var data_len := 0
	while pos + 8 <= bytes.size():
		var id := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var size := bytes.decode_u32(pos + 4)
		if id == "data":
			data_at = pos + 8
			data_len = mini(size, bytes.size() - data_at)
			break
		pos += 8 + size + (size & 1)
	var out := PackedFloat32Array()
	if data_at < 0:
		return out
	var n := data_len / 2
	out.resize(n)
	for i in n:
		out[i] = bytes.decode_s16(data_at + 2 * i) / 32768.0
	return out
