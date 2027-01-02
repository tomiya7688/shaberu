class_name TitleMenu
extends Control
## Title screen: stage select (stage_01..stage_20 in the stage folder) and an editor button.
## Mouse/touch operable (Buttons), so it works without the microphone.

signal stage_chosen(number: int)
signal editor_chosen
signal calibration_chosen
signal credits_chosen

const COLUMNS := 5
const BUTTON_SIZE := Vector2(220, 70)
const GAP := 12.0
const GRID_TOP := 150.0
const SCREEN := Vector2(1280, 720)

var _message: Label
var _buttons: Dictionary = {}  # int -> Button
var _editor: Button
var _calibrate: Button
var _quit: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var title := _label(Vector2(0, 30), 44, "しゃべる")
	title.size = Vector2(SCREEN.x, 60)
	_message = _label(Vector2(0, 100), 22, "")
	_message.size = Vector2(SCREEN.x, 36)
	var grid_w := COLUMNS * BUTTON_SIZE.x + (COLUMNS - 1) * GAP
	var x0 := (SCREEN.x - grid_w) * 0.5
	for n in range(1, GameMain.STAGE_COUNT + 1):
		var col := (n - 1) % COLUMNS
		var row := (n - 1) / COLUMNS
		var b := Button.new()
		b.position = Vector2(x0 + col * (BUTTON_SIZE.x + GAP), GRID_TOP + row * (BUTTON_SIZE.y + GAP))
		b.size = BUTTON_SIZE
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(_on_stage_pressed.bind(n))
		add_child(b)
		_buttons[n] = b
	_editor = Button.new()
	_editor.text = "エディター"
	_editor.position = Vector2(440, 580)
	_editor.size = Vector2(400, 70)
	_editor.add_theme_font_size_override("font_size", 30)
	_editor.pressed.connect(func() -> void: editor_chosen.emit())
	_editor.visible = false
	add_child(_editor)
	_calibrate = Button.new()
	_calibrate.text = "声の登録"
	_calibrate.position = Vector2(20, 620)
	_calibrate.size = Vector2(320, 64)
	_calibrate.add_theme_font_size_override("font_size", 24)
	_calibrate.pressed.connect(func() -> void: calibration_chosen.emit())
	add_child(_calibrate)
	var credits := Button.new()
	credits.text = "ライセンス"
	credits.position = Vector2(1060, 24)
	credits.size = Vector2(200, 48)
	credits.add_theme_font_size_override("font_size", 20)
	credits.pressed.connect(func() -> void: credits_chosen.emit())
	add_child(credits)
	var skin := Button.new()
	skin.position = Vector2(20, 24)
	skin.size = Vector2(260, 48)
	skin.add_theme_font_size_override("font_size", 20)
	skin.text = "主人公：" + Player.SKINS[Progress.skin()]
	skin.pressed.connect(func() -> void:
		var ids := Player.SKINS.keys()
		Progress.set_skin(ids[(ids.find(Progress.skin()) + 1) % ids.size()])
		skin.text = "主人公：" + Player.SKINS[Progress.skin()])
	add_child(skin)
	# Phones close apps from the system; a desktop (Steam) player needs a way out without a keyboard.
	_quit = Button.new()
	_quit.text = "ゲームを終了"
	_quit.position = Vector2(940, 620)
	_quit.size = Vector2(320, 64)
	_quit.add_theme_font_size_override("font_size", 24)
	_quit.pressed.connect(func() -> void: get_tree().quit())
	_quit.visible = not OS.has_feature("mobile")
	add_child(_quit)


## Refreshes the labels from the stage files (GameMain.load_stage). `message` is shown under the title.
func show_menu(show_editor: bool, message := "") -> void:
	_message.text = message
	for n in _buttons:
		var b: Button = _buttons[n]
		var data := GameMain.load_stage(n)
		if data != null:
			b.disabled = false
			b.text = "%s%d  %s" % ["★ " if Progress.is_cleared(n) else "", n, data.name if data.name != "" else "(無題)"]
		else:
			b.disabled = true
			var broken := GameMain.missing_stage_message(n).find("壊れている") >= 0
			b.text = "%d  %s" % [n, "壊れている" if broken else "未作成"]
	_editor.visible = show_editor


func is_playable(n: int) -> bool:
	return _buttons.has(n) and not _buttons[n].disabled


func _on_stage_pressed(n: int) -> void:
	stage_chosen.emit(n)


func _label(pos: Vector2, font_size: int, text: String) -> Label:
	var l := Label.new()
	l.position = pos
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	add_child(l)
	return l
