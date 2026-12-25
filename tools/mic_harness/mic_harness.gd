# Microphone end-to-end harness. Not a test suite (no test_ prefix).
#
# Runs the game's real VoiceInput node with the real AudioServer capture and AudioStreamMicrophone.
# Each clip of the manifest is played with paplay into the virtual sink whose monitor is the default
# source (see run_mic_harness.sh), and every sound/command signal the node emits is logged with a
# timestamp. analyze.py scores the log against the manifest.
#
# Usage (run_mic_harness.sh does this):
#   xvfb-run -a godot --path <repo> --audio-driver PulseAudio -s tools/mic_harness/mic_harness.gd -- \
#     --manifest=<dir>/manifest.tsv --events=<file.tsv> [--mic-dump=<file.wav>] [--stall-ms=<ms>]
# --mic-dump also records the virtual source as raw s16le 48 kHz stereo with parecord (diagnostic).
# --templates=<file> uses a per-player calibration (calibrate_offline.gd) instead of the fallback classifier.
# --stall-ms blocks the frame loop for that long at each clip start (diagnostic: slow frames).
#
# Output TSV columns: type, a, b, t_ms
#   clip     a=file            b=expected onset in clip (ms since clip start)  t_ms=time paplay was started
#   sound    a=label           b=pressed (1/0)   t_ms=time the signal was emitted
#   command  a=command name    b=pressed (1/0)   t_ms=time the signal was emitted
#   frames   a=frames processed by VoiceInput  b=frames expected from elapsed time  t_ms=end of run
#   info     a=key             b=value           t_ms=0
extends SceneTree

const VOICE_PATH := "res://voice/voice_input.gd"
const PAPLAY := "/usr/bin/paplay"
const PARECORD := "/usr/bin/parecord"
## Quiet time before the first clip: lets the capture start and the node settle.
const WARMUP_MS := 1500.0
## Silence after each clip so the voice state machine returns to rest before the next one.
const GAP_MS := 1200.0

var _voice
var _clips: Array = [] # [file, onset_ms, duration_ms]
var _events_path := ""
var _rows: Array = []
var _start_us := 0
var _index := -1
var _clip_end_ms := WARMUP_MS
var _mic_checked := false
var _finished := false
var _dump_pid := -1
var _last_tick_ms := 0.0
var _stall_ms := 0.0
var _max_gap_ms := 0.0
var _mic_dump := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var manifest := ""
	var templates := "" # calibration file (calibrate_offline.gd); empty = the fallback classifier
	for a in args:
		if a.begins_with("--manifest="):
			manifest = a.substr("--manifest=".length())
		elif a.begins_with("--events="):
			_events_path = a.substr("--events=".length())
		elif a.begins_with("--stall-ms="):
			_stall_ms = float(a.substr("--stall-ms=".length()))
		elif a.begins_with("--mic-dump="):
			_mic_dump = a.substr("--mic-dump=".length())
		elif a.begins_with("--templates="):
			templates = a.substr("--templates=".length())
	if manifest == "" or _events_path == "":
		push_error("mic_harness: need --manifest=<file> and --events=<file>")
		quit(2)
		return
	_clips = _read_manifest(manifest)
	if _clips.is_empty():
		push_error("mic_harness: no clips in " + manifest)
		quit(2)
		return
	var script := load(VOICE_PATH) as GDScript
	_voice = script.new()
	if templates != "" and not _voice.use_calibration_file(templates):
		push_error("mic_harness: cannot read calibration " + templates)
		quit(2)
		return
	_voice.sound.connect(_on_sound)
	_voice.command.connect(_on_command)
	root.add_child(_voice)
	_start_us = Time.get_ticks_usec()
	if _mic_dump != "":
		# Diagnostic: record what the virtual source delivers, next to what VoiceInput receives.
		_dump_pid = OS.create_process(PARECORD, ["--device=vmic", "--raw", "--format=s16le", "--rate=48000", "--channels=2", _mic_dump])
	_rows.append(["info", "mix_rate", AudioServer.get_mix_rate(), 0])
	_rows.append(["info", "input_devices", str(AudioServer.get_input_device_list()), 0])
	_rows.append(["info", "clip_count", _clips.size(), 0])


func _process(_delta: float) -> bool:
	if _finished:
		return false
	var now := _now_ms()
	# Frame gaps: while a frame runs long, the capture buffer keeps filling, so long gaps can drop audio.
	if _last_tick_ms > 0.0:
		_max_gap_ms = maxf(_max_gap_ms, now - _last_tick_ms)
	_last_tick_ms = now
	if not _mic_checked:
		if now < WARMUP_MS:
			return false
		_mic_checked = true
		var rate: Variant = _voice.get("_rate")
		_rows.append(["info", "capture_rate", rate, 0])
		_rows.append(["info", "mic_available", _voice.mic_available, 0])
		if not _voice.mic_available:
			push_error("mic_harness: no microphone capture; is PulseAudio up and the default source set?")
			_finish(1)
			return true
	if now < _clip_end_ms:
		return false
	_index += 1
	if _index >= _clips.size():
		_finish(0)
		return true
	var clip: Array = _clips[_index]
	var file: String = clip[0]
	_rows.append(["clip", file, clip[1], now])
	# Non-blocking: paplay runs alongside the frame loop, which keeps draining the capture buffer.
	OS.create_process(PAPLAY, [file])
	if _stall_ms > 0.0:
		# Diagnostic: block the frame loop while the clip plays, as a slow frame would.
		OS.delay_msec(int(_stall_ms))
	_clip_end_ms = now + float(clip[2]) + GAP_MS
	return false


func _on_sound(label: StringName, pressed: bool) -> void:
	_rows.append(["sound", str(label), 1 if pressed else 0, _now_ms()])


func _on_command(cmd: StringName, pressed: bool) -> void:
	_rows.append(["command", str(cmd), 1 if pressed else 0, _now_ms()])


func _now_ms() -> float:
	return (Time.get_ticks_usec() - _start_us) / 1000.0


func _finish(code: int) -> void:
	_finished = true
	if _dump_pid > 0:
		OS.kill(_dump_pid)
	var seen: int = int(_voice.get("_frame"))
	var expected := int(_now_ms() / 30.0)
	_rows.append(["frames", seen, expected, _now_ms()])
	_rows.append(["info", "max_frame_gap_ms", "%.1f" % _max_gap_ms, 0])
	var f := FileAccess.open(_events_path, FileAccess.WRITE)
	if f == null:
		push_error("mic_harness: cannot write " + _events_path)
		quit(2)
		return
	f.store_line("type\ta\tb\tt_ms")
	for row in _rows:
		f.store_line("\t".join(PackedStringArray([str(row[0]), str(row[1]), str(row[2]), "%.1f" % float(row[3])])))
	f.close()
	quit(code)


func _read_manifest(path: String) -> Array:
	var out: Array = []
	var text := FileAccess.get_file_as_string(path)
	var dir := path.get_base_dir()
	var lines := text.split("\n", false)
	var cols: PackedStringArray = lines[0].split("\t")
	var i_file := cols.find("file")
	var i_onset := cols.find("onset_s")
	var i_dur := cols.find("duration_s")
	for li in range(1, lines.size()):
		var parts := lines[li].split("\t")
		if parts.size() < cols.size():
			continue
		out.append([dir.path_join(parts[i_file]), float(parts[i_onset]) * 1000.0, float(parts[i_dur]) * 1000.0])
	return out
