class_name CalibrationScreen
extends Control
## Voice calibration: the player says each sound a few times, and the game learns their voice (VoiceCalibration).
## Voice-driven: a silence first (the room's noise floor), then each sound in turn. Each step advances by itself
## once enough utterances are heard. At the end the templates are saved and used at once. If two sounds were
## taken for each other, the screen offers a redo button for them; the rest is not a keyboard task.
## Mouse/touch buttons: redo, save, and skip (skip keeps the fallback recogniser).

signal finished(saved: bool)

## Where the calibration is saved. Tests point it elsewhere.
static var path := "user://voice_calibration.json"
const SCREEN := Vector2(1280, 720)
const PROMPT_FONT := 64
const SOUND_LABEL_FONT := 30

var _voice = null
var _cal: VoiceCalibration = null
var _prompt: Label
var _message: Label
var _progress: ProgressBar
var _status: Label
var _buttons_box: Control
var _done := false
var _collisions: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var title := _label(Vector2(0, 30), 40, "声の登録")
	title.size = Vector2(SCREEN.x, 60)
	_prompt = _label(Vector2(0, 150), PROMPT_FONT, "")
	_prompt.size = Vector2(SCREEN.x, 110)
	_message = _label(Vector2(0, 290), 26, "")
	_message.size = Vector2(SCREEN.x, 44)
	_progress = ProgressBar.new()
	_progress.position = Vector2(340, 360)
	_progress.size = Vector2(600, 26)
	_progress.max_value = 1.0
	add_child(_progress)
	_status = _label(Vector2(0, 420), SOUND_LABEL_FONT, "")
	_status.size = Vector2(SCREEN.x, 110)
	_buttons_box = Control.new()
	_buttons_box.position = Vector2(0, 560)
	_buttons_box.size = Vector2(SCREEN.x, 140)
	add_child(_buttons_box)
	var skip := _button("声なしで続ける（今回は登録しない）", Vector2(20, 640), Vector2(420, 60), self)
	skip.pressed.connect(_on_skip)
	if _cal != null:
		_refresh()


## Starts listening to the voice input. Call once, after adding the screen to the tree.
func start(voice) -> void:
	_voice = voice
	_cal = VoiceCalibration.new()
	_done = false
	_collisions = []
	if _voice != null and _voice.has_signal("frame_received"):
		_voice.frame_received.connect(_on_frame)
	_refresh()


func _exit_tree() -> void:
	if _voice != null and is_instance_valid(_voice) and _voice.frame_received.is_connected(_on_frame):
		_voice.frame_received.disconnect(_on_frame)


func current_step() -> StringName:
	return _cal.step_label() if _cal != null else &""


func is_done() -> bool:
	return _done


## The calibration state (tests read it; the screen shows it).
func calibration() -> VoiceCalibration:
	return _cal


func _on_frame(frame: PackedFloat32Array, rate: float) -> void:
	if _done or _cal == null:
		return
	_cal.feed(frame, rate)
	if _cal.is_done():
		_finish_capture()
	_refresh()


func _process(_delta: float) -> void:
	if not _done:
		_refresh()


func _finish_capture() -> void:
	_done = true
	_collisions = _cal.collisions()
	if _collisions.is_empty():
		_save()
	else:
		_refresh()


## Builds and saves the templates; calls finished(true) when they are in use.
func _save() -> void:
	var data := _cal.build()
	if data.is_empty() or not TemplateClassifier.write_file(path, data):
		_message.text = "うまく登録できませんでした。もう一度試してください"
		_done = false
		_cal = VoiceCalibration.new()
		return
	if _voice != null and _voice.has_method("use_calibration"):
		_voice.use_calibration(data)
	_disconnect()
	finished.emit(true)


func _on_save_pressed() -> void:
	_save()


func _on_skip() -> void:
	_disconnect()
	finished.emit(false)


func _on_redo(label: StringName) -> void:
	_done = false
	_collisions = []
	_cal.redo(label)
	_refresh()


func _disconnect() -> void:
	if _voice != null and is_instance_valid(_voice) and _voice.frame_received.is_connected(_on_frame):
		_voice.frame_received.disconnect(_on_frame)


func _refresh() -> void:
	if _cal == null or not is_node_ready():
		return
	_progress.value = _cal.progress()
	if _done and not _collisions.is_empty():
		_prompt.text = "よく似た声があります"
		var parts: Array[String] = []
		for c in _collisions:
			parts.append("「%s」と「%s」" % [CalibrationScreen.sound_name(c["label"]), CalibrationScreen.sound_name(c["with"])])
		_message.text = "%s が混ざりやすいです。言い直すと正確になります" % "、".join(parts)
	elif _done:
		_prompt.text = "登録できました"
		_message.text = "ゲームを始めます"
	elif _cal.is_done():
		_prompt.text = "登録できました"
	elif _cal.step_label() == VoiceCalibration.STEP_SILENCE:
		_prompt.text = "静かにしてください"
		_message.text = "周りの音を覚えています"
	else:
		var label := _cal.step_label()
		_prompt.text = "「%s」と言ってください" % CalibrationScreen.sound_name(label)
		_message.text = _cal.message if _cal.message != "" else "3回くり返してください"
	_status.text = _status_text()
	_rebuild_buttons()


func _status_text() -> String:
	var parts: Array[String] = []
	for label in TemplateClassifier.LABELS:
		var n := _cal.bursts_of(label)
		var mark := "✓" if n >= VoiceCalibration.BURSTS_NEEDED else "%d/%d" % [n, VoiceCalibration.BURSTS_NEEDED]
		parts.append("%s %s" % [CalibrationScreen.sound_name(label), mark])
	return "   ".join(parts)


func _rebuild_buttons() -> void:
	var want: Array = []
	if _done and not _collisions.is_empty():
		for c in _collisions:
			want.append(["「%s」を言い直す" % CalibrationScreen.sound_name(c["label"]), c["label"]])
		want.append(["このまま保存", &"save"])
	var key := str(want)
	if _buttons_box.has_meta("key") and _buttons_box.get_meta("key") == key:
		return
	_buttons_box.set_meta("key", key)
	for ch in _buttons_box.get_children():
		ch.queue_free()
	var x := 20.0
	for w in want:
		var b := _button(w[0], Vector2(x, 20), Vector2(340, 60), _buttons_box)
		if w[1] == &"save":
			b.pressed.connect(_on_save_pressed)
		else:
			b.pressed.connect(_on_redo.bind(w[1]))
		x += 360.0


## Display name of a sound.
static func sound_name(label: StringName) -> String:
	match label:
		&"a": return "あ"
		&"i": return "い"
		&"u": return "う"
		&"e": return "え"
		&"o": return "お"
		&"n": return "ん"
		&"shi": return "し"
	return String(label)


func _label(pos: Vector2, font_size: int, text: String) -> Label:
	var l := Label.new()
	l.position = pos
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	add_child(l)
	return l


func _button(text: String, pos: Vector2, size: Vector2, parent: Control) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	b.add_theme_font_size_override("font_size", 24)
	parent.add_child(b)
	return b
