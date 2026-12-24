class_name VoiceInput
extends Node
## Turns vowel labels (one per ~30 ms frame) into game commands, and maps the keyboard to the same commands.
## Commands: &"jump" (pressed=true only), &"turn" (pressed=true only), &"crouch" (true on start, false on end).

signal command(name: StringName, pressed: bool)

const FRAME_MS := 30.0
const BUS_NAME := &"VoiceMic"
const RECORD_AUDIO_PERMISSION := "android.permission.RECORD_AUDIO"
## An onset label must be seen this many frames in a row before it counts (2 x 30 ms).
const DEBOUNCE_FRAMES := 2
## A held label ends only after this many consecutive non-matching frames (3 x 30 ms = 90 ms),
## so short dropouts inside a sustained vowel do not re-trigger.
const DROPOUT_FRAMES := 3
## "i" followed by "a" within 150 ms (5 frames) is "ya" -> turn instead of jump.
const TURN_WINDOW_FRAMES := 5

var _pending: StringName = &""
var _pending_count := 0
var _stable: StringName = &""
var _miss := 0
var _frame := 0
var _last_i_frame := -1

## Crouch is held by the keyboard Down key and/or by a voiced "u"; one crouch signal stream for both.
var _key_crouch := false
var _voice_crouch := false
var _crouch_emitted := false

var _classifier := VoiceClassifier.new()
var _capture: AudioEffectCapture
var _mic_player: AudioStreamPlayer
var _mic_wait_permission := false
var _accum := PackedFloat32Array()
var _frame_samples := 0
var _rate := 0.0


# ---- state machine (no audio needed; drive it with push_frame in tests) ----

func push_frame(label: StringName) -> void:
	var idx := _frame
	_frame += 1
	if label == _pending:
		_pending_count += 1
	else:
		_pending = label
		_pending_count = 1

	# Dropout tracking for the held label.
	if _stable != &"":
		if label == _stable:
			_miss = 0
		else:
			_miss += 1
	if label == &"i" and (_stable == &"i" or _pending_count >= DEBOUNCE_FRAMES):
		_last_i_frame = idx

	var old := _stable
	if _pending != &"" and _pending_count >= DEBOUNCE_FRAMES and _pending != _stable:
		_stable = _pending
		_miss = 0
		_transition(old, _stable, idx - _pending_count + 1)
	elif _stable != &"" and _miss >= DROPOUT_FRAMES:
		_stable = &""
		_transition(old, &"", idx)


func _transition(from: StringName, to: StringName, run_start: int) -> void:
	if from == &"u":
		_voice_crouch = false
		_sync_crouch()
	if to == &"u":
		_voice_crouch = true
		_sync_crouch()
	elif to == &"a":
		var ya := _last_i_frame >= 0 and run_start - _last_i_frame <= TURN_WINDOW_FRAMES
		if ya:
			command.emit(&"turn", true)
		else:
			command.emit(&"jump", true)


func _sync_crouch() -> void:
	var want := _key_crouch or _voice_crouch
	if want != _crouch_emitted:
		_crouch_emitted = want
		command.emit(&"crouch", want)


# ---- keyboard fallback ----

func handle_key(code: Key, pressed: bool) -> void:
	match code:
		KEY_SPACE:
			if pressed:
				command.emit(&"jump", true)
		KEY_DOWN:
			_key_crouch = pressed
			_sync_crouch()
		KEY_TAB:
			if pressed:
				command.emit(&"turn", true)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo:
		return
	handle_key(key.keycode, key.pressed)


func _notification(what: int) -> void:
	# Losing focus while Down is held would otherwise leave the player crouched.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_key_crouch = false
		_sync_crouch()


# ---- microphone ----

func _ready() -> void:
	if OS.get_name() == "Android" and not _has_record_permission():
		OS.request_permission("RECORD_AUDIO")
		_mic_wait_permission = true
	else:
		_start_mic()


func _process(_delta: float) -> void:
	if _mic_wait_permission:
		if not _has_record_permission():
			return
		_mic_wait_permission = false
		_start_mic()
	if _capture == null or _frame_samples <= 0:
		return
	var avail := _capture.get_frames_available()
	if avail <= 0:
		return
	var buf: PackedVector2Array = _capture.get_buffer(avail)
	for s in buf:
		_accum.append((s.x + s.y) * 0.5)
	while _accum.size() >= _frame_samples:
		var frame: PackedFloat32Array = _accum.slice(0, _frame_samples)
		_accum = _accum.slice(_frame_samples)
		push_frame(_classifier.classify(frame, _rate))


func _has_record_permission() -> bool:
	return RECORD_AUDIO_PERMISSION in OS.get_granted_permissions()


func _start_mic() -> void:
	var bus_idx := AudioServer.get_bus_index(BUS_NAME)
	if bus_idx == -1:
		AudioServer.add_bus()
		bus_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus_idx, BUS_NAME)
	# Mute every time: the bus may already exist (e.g. created by another node or a reload).
	AudioServer.set_bus_mute(bus_idx, true)
	if AudioServer.get_bus_effect_count(bus_idx) == 0:
		AudioServer.add_bus_effect(bus_idx, AudioEffectCapture.new())
	_capture = AudioServer.get_bus_effect(bus_idx, 0) as AudioEffectCapture

	_rate = AudioServer.get_mix_rate()
	_frame_samples = int(_rate * FRAME_MS / 1000.0)

	# Reuse one player; stop and play again so a player started before permission was granted gets audio.
	if _mic_player == null:
		_mic_player = AudioStreamPlayer.new()
		_mic_player.stream = AudioStreamMicrophone.new()
		_mic_player.bus = BUS_NAME
		add_child(_mic_player)
	_mic_player.stop()
	_mic_player.play()
