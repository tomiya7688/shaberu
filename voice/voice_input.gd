class_name VoiceInput
extends Node
## Turns vowel/sound labels (one per ~30 ms frame) into sound events and game commands.
## Sounds: &"a" &"i" &"u" &"e" &"o" &"ya" &"yu" &"yo" &"n" &"shi" (ya/yu/yo = i then a/u/o within 150 ms).
## Commands come from SOUND_COMMANDS only: pulse commands fire once at onset, hold commands are
## pressed on onset and released when the sound ends (after a 90 ms dropout tolerance).
## Keyboard (Space, Tab, Shift, Down, digit keys 1-0) is development-only: see keyboard_enabled.

signal command(cmd: StringName, pressed: bool)
signal sound(label: StringName, pressed: bool)

const FRAME_MS := 30.0
const BUS_NAME := &"VoiceMic"
const RECORD_AUDIO_PERMISSION := "android.permission.RECORD_AUDIO"
## An onset label must be seen this many frames in a row before it counts (2 x 30 ms).
const DEBOUNCE_FRAMES := 2
## A held label ends only after this many consecutive non-matching frames (3 x 30 ms = 90 ms),
## so short dropouts inside a sustained sound do not re-trigger.
const DROPOUT_FRAMES := 3
## A vowel after "i" within 150 ms (5 frames) is a "y" composite (ya/yu/yo) instead of a plain sound.
const TURN_WINDOW_FRAMES := 5

## The one place that maps sounds to game commands. "hold": true = pressed on onset, released at end.
const SOUND_COMMANDS := {
	&"a": {"name": &"jump", "hold": false},
	&"n": {"name": &"big_jump", "hold": false},
	&"e": {"name": &"stop", "hold": true},
	&"o": {"name": &"crouch", "hold": true},
	&"ya": {"name": &"turn", "hold": false},
}
## "i" followed by a vowel within the window: the composite sound that replaces the vowel.
const Y_COMPOSITES := {&"a": &"ya", &"u": &"yu", &"o": &"yo"}
## Keyboard debug mapping (development builds only).
const DIGIT_SOUNDS := {
	KEY_1: &"a", KEY_2: &"i", KEY_3: &"u", KEY_4: &"e", KEY_5: &"o",
	KEY_6: &"ya", KEY_7: &"yu", KEY_8: &"yo", KEY_9: &"n", KEY_0: &"shi",
}
## Keys that hold a command while down (development builds only).
const KEY_HOLDS := {KEY_DOWN: &"crouch", KEY_SHIFT: &"stop"}

## Keyboard input is for development only. Tests may set this to false to check release behaviour.
var keyboard_enabled := OS.is_debug_build()
## False until a microphone capture is running (no permission, or no input device, keeps it false).
## Re-checked by recheck_mic(), e.g. when the player retries after a microphone was connected.
var mic_available := false
## How many audio input devices are connected. A Callable so tests can stand in for plugging a mic in.
var input_device_count: Callable = func() -> int: return AudioServer.get_input_device_list().size()
## Loudness (RMS) and pitch (Hz) of the last classified frame.
var loudness := 0.0
var pitch_hz := 0.0

var _pending: StringName = &""
var _pending_count := 0
var _stable: StringName = &""
var _run_composite := false
var _miss := 0
var _frame := 0
var _last_i_frame := -1
## An "i" onset is held back until the ya window passes; a following a/u/o makes ya/yu/yo and the i is dropped.
var _i_deferred := false
## The "i" sound has been emitted (press) and its release is still owed.
var _i_sounding := false

var _held_voice := {}   # command name -> held by voice
var _held_keys := {}    # command name -> held by keyboard
var _emitted := {}      # command name -> last emitted state
var _held_digits := {}  # keycode -> sound label currently pressed

var _classifier := VoiceClassifier.new()
var _capture: AudioEffectCapture
var _mic_player: AudioStreamPlayer
var _mic_wait_permission := false
var _accum := PackedFloat32Array()
var _frame_samples := 0
var _rate := 0.0


# ---- state machine (no audio needed; drive it with push_frame / process_samples) ----

## Classify one 30 ms frame of audio and feed the label into the state machine.
func process_samples(frame: PackedFloat32Array, rate: float) -> void:
	var label := _classifier.classify(frame, rate)
	loudness = _classifier.loudness
	pitch_hz = _classifier.pitch_hz
	push_frame(label)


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
		_end_run(old)
		_start_run(_stable, idx - _pending_count + 1)
	elif _stable != &"" and _miss >= DROPOUT_FRAMES:
		_stable = &""
		_end_run(old)
	_check_deferred_i(idx)


func _start_run(label: StringName, run_start: int) -> void:
	_run_composite = false
	var ya_window := _last_i_frame >= 0 and run_start - _last_i_frame <= TURN_WINDOW_FRAMES
	if ya_window and Y_COMPOSITES.has(label):
		_i_deferred = false # the i was part of ya/yu/yo: emit no i at all
		_run_composite = true
		_pulse(Y_COMPOSITES[label])
		return
	if label == &"i":
		_i_deferred = true
		return
	if _i_deferred:
		_emit_deferred_i(true) # a different sound came first: the i was a lone one
	sound.emit(label, true)
	if SOUND_COMMANDS.has(label):
		var spec: Dictionary = SOUND_COMMANDS[label]
		if spec["hold"]:
			_set_voice_hold(spec["name"], true)
		else:
			command.emit(spec["name"], true)


func _end_run(label: StringName) -> void:
	if label == &"" or _run_composite:
		_run_composite = false
		return
	if label == &"i":
		if _i_sounding:
			_i_sounding = false
			sound.emit(&"i", false)
		return
	sound.emit(label, false)
	if SOUND_COMMANDS.has(label):
		var spec: Dictionary = SOUND_COMMANDS[label]
		if spec["hold"]:
			_set_voice_hold(spec["name"], false)


## Emit a held-back "i". run_ended: the i run has already ended, so release at once.
func _emit_deferred_i(run_ended: bool) -> void:
	_i_deferred = false
	sound.emit(&"i", true)
	if run_ended:
		sound.emit(&"i", false)
	else:
		_i_sounding = true


## Once the ya window after the last i frame has passed with no a/u/o, the i was a lone い: emit it.
func _check_deferred_i(idx: int) -> void:
	if _i_deferred and idx > _last_i_frame + TURN_WINDOW_FRAMES:
		_emit_deferred_i(_stable != &"i")


## A composite sound: press and release at once; its command (if any) fires once.
func _pulse(label: StringName) -> void:
	sound.emit(label, true)
	sound.emit(label, false)
	if SOUND_COMMANDS.has(label):
		var spec: Dictionary = SOUND_COMMANDS[label]
		if not spec["hold"]:
			command.emit(spec["name"], true)


func _set_voice_hold(cmd: StringName, on: bool) -> void:
	_held_voice[cmd] = on
	_sync(cmd)


## One command stream per name: held by voice and/or keyboard; emits only on real change.
func _sync(cmd: StringName) -> void:
	var want: bool = _held_voice.get(cmd, false) or _held_keys.get(cmd, false)
	if want != _emitted.get(cmd, false):
		_emitted[cmd] = want
		command.emit(cmd, want)


# ---- keyboard (development builds only) ----

func handle_key(code: Key, pressed: bool) -> void:
	if not keyboard_enabled:
		return
	if KEY_HOLDS.has(code):
		var cmd: StringName = KEY_HOLDS[code]
		_held_keys[cmd] = pressed
		_sync(cmd)
		return
	if DIGIT_SOUNDS.has(code):
		var label: StringName = DIGIT_SOUNDS[code]
		if pressed and not _held_digits.has(code):
			_held_digits[code] = label
			sound.emit(label, true)
		elif not pressed and _held_digits.has(code):
			_held_digits.erase(code)
			sound.emit(label, false)
		return
	if pressed and code == KEY_SPACE:
		command.emit(&"jump", true)
	elif pressed and code == KEY_TAB:
		command.emit(&"turn", true)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo:
		return
	handle_key(key.keycode, key.pressed)


func _notification(what: int) -> void:
	# Losing focus while a key holds a command would otherwise leave it stuck on.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		for cmd in _held_keys.keys():
			_held_keys[cmd] = false
			_sync(cmd)
		for code in _held_digits.keys():
			sound.emit(_held_digits[code], false)
		_held_digits.clear()


## Release everything held and clear all state (e.g. when the game pauses or changes scene).
func reset() -> void:
	if _stable != &"":
		_end_run(_stable)
	for cmd in _held_voice.keys():
		_held_voice[cmd] = false
		_sync(cmd)
	for cmd in _held_keys.keys():
		_held_keys[cmd] = false
		_sync(cmd)
	for code in _held_digits.keys():
		sound.emit(_held_digits[code], false)
	_held_digits.clear()
	_i_deferred = false
	_i_sounding = false
	_stable = &""
	_pending = &""
	_pending_count = 0
	_run_composite = false
	_miss = 0
	_frame = 0
	_last_i_frame = -1
	_accum = PackedFloat32Array()
	loudness = 0.0
	pitch_hz = 0.0


# ---- microphone ----

func _ready() -> void:
	if OS.get_name() == "Android" and not _has_record_permission():
		OS.request_permission("RECORD_AUDIO")
		_mic_wait_permission = true
		mic_available = false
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
		process_samples(frame, _rate)


func _has_record_permission() -> bool:
	return RECORD_AUDIO_PERMISSION in OS.get_granted_permissions()


## Re-runs the microphone check (permission and input device) and restarts the capture if it can now run.
## Returns mic_available. Called on retry, so a microphone connected after launch is picked up.
func recheck_mic() -> bool:
	if OS.get_name() == "Android" and not _has_record_permission():
		mic_available = false
		return false
	_mic_wait_permission = false
	_start_mic()
	return mic_available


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
	if is_inside_tree(): # a player outside the scene tree cannot play (tests and detached use)
		_mic_player.play()
	mic_available = _capture != null and input_device_count.call() > 0
