# Offline replay of the manifest clips through the same VoiceInput state machine, with no audio device.
# Isolates the classifier and state machine from the capture path: compare with mic_harness.gd output.
#
# Usage: godot --headless --path <repo> -s tools/mic_harness/offline_check.gd -- \
#          --manifest=<dir>/manifest.tsv --events=<file.tsv> [--templates=<voice_calibration.json>]
# Writes the same TSV as mic_harness.gd (clip/sound/command rows), so analyze.py scores it.
# Clip i is placed at 1500 + 4200 * i ms, the same spacing as the live run, with frames at 30 ms steps.
extends SceneTree

const VOICE_PATH := "res://voice/voice_input.gd"
const FRAME_MS := 30.0
const SLOT_MS := 4200.0
const WARMUP_MS := 1500.0


func _initialize() -> void:
	var manifest := ""
	var events_path := ""
	var trace := ""
	var templates := "" # calibration file (calibrate_offline.gd); empty = the fallback classifier
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--manifest="):
			manifest = a.substr("--manifest=".length())
		elif a.begins_with("--events="):
			events_path = a.substr("--events=".length())
		elif a.begins_with("--trace="):
			trace = a.substr("--trace=".length())
		elif a.begins_with("--templates="):
			templates = a.substr("--templates=".length())
	if manifest == "" or events_path == "":
		push_error("offline_check: need --manifest and --events")
		quit(2)
		return
	var clips := _read_manifest(manifest)
	var rows: Array = []
	for i in clips.size():
		var clip: Array = clips[i]
		var start_ms := WARMUP_MS + SLOT_MS * i
		rows.append(["clip", clip[0].get_file(), clip[1], start_ms])
		var samples := _read_wav(clip[0])
		var voice = (load(VOICE_PATH) as GDScript).new()
		if templates != "" and not voice.use_calibration_file(templates):
			push_error("offline_check: cannot read calibration " + templates)
			quit(2)
			return
		var sink := func(kind: String, name: StringName, pressed: bool, t: float) -> void:
			rows.append([kind, str(name), 1 if pressed else 0, start_ms + t])
		voice.sound.connect(func(l: StringName, p: bool) -> void: sink.call("sound", l, p, _t(voice)))
		voice.command.connect(func(c: StringName, p: bool) -> void: sink.call("command", c, p, _t(voice)))
		var rate := 48000.0
		var frame_n := int(rate * FRAME_MS / 1000.0)
		var frames := 0
		var pos := 0
		var classifier := VoiceClassifier.new()
		var lines := PackedStringArray()
		while pos + frame_n <= samples.size():
			var frame := samples.slice(pos, pos + frame_n)
			_frame_index = frames
			voice.process_samples(frame, rate)
			if trace != "" and clip[0].get_file().begins_with(trace):
				var lbl := classifier.classify(frame, rate)
				lines.append("%4d rms=%.4f pitch=%5.1f label=%s" % [frames, classifier.loudness, classifier.pitch_hz, lbl])
			frames += 1
			pos += frame_n
		if lines.size() > 0:
			print(clip[0].get_file())
			print("\n".join(lines))
		voice.reset()
		voice.free()
	var f := FileAccess.open(events_path, FileAccess.WRITE)
	f.store_line("type\ta\tb\tt_ms")
	for row in rows:
		f.store_line("\t".join(PackedStringArray([str(row[0]), str(row[1]), str(row[2]), "%.1f" % float(row[3])])))
	f.close()
	print("offline_check: %d clips, events in %s" % [clips.size(), events_path])
	quit(0)


var _frame_index := 0


# Time of the frame being processed, relative to the clip start, in ms.
func _t(_voice) -> float:
	return _frame_index * FRAME_MS


func _read_manifest(path: String) -> Array:
	var out: Array = []
	var lines := FileAccess.get_file_as_string(path).split("\n", false)
	var cols: PackedStringArray = lines[0].split("\t")
	var i_file := cols.find("file")
	var i_onset := cols.find("onset_s")
	var dir := path.get_base_dir()
	for li in range(1, lines.size()):
		var parts := lines[li].split("\t")
		out.append([dir.path_join(parts[i_file]), float(parts[i_onset]) * 1000.0])
	return out


# 16-bit PCM mono WAV reader (the generator writes exactly this). Returns samples in [-1, 1].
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
