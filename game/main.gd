extends Node
## Wires Stage, Player and VoiceInput together. Player, VoiceInput and the minigame come from
## other branches, so they are loaded at runtime: this script parses without them.

const PLAYER_PATH := "res://game/player.gd"
const VOICE_PATH := "res://voice/voice_input.gd"
const MINIGAME_PATH := "res://minigames/hold_voice.gd"
const COMMAND_NAMES := {&"jump": "ジャンプ", &"turn": "向きを変える", &"crouch": "しゃがむ"}

var _stage: Stage
var _player = null
var _voice = null
var _minigame = null
var _in_minigame := false
var _last_label: Label
var _status_label: Label


func _ready() -> void:
	_build_hud()
	_stage = Stage.new()
	add_child(_stage)
	_stage.cleared.connect(_on_cleared)
	_stage.fell.connect(_on_fell)
	_spawn_player()
	_setup_voice()


func _physics_process(_delta: float) -> void:
	if _player == null or _stage.is_cleared():
		return
	_stage.check(_player.position)


func _process(delta: float) -> void:
	if _in_minigame and _minigame != null:
		_minigame.advance(delta)


func _spawn_player() -> void:
	var script := load(PLAYER_PATH) as GDScript
	if script == null:
		push_error("missing " + PLAYER_PATH)
		return
	_player = script.new()
	_player.name = "Player"
	add_child(_player)
	_player.position = Stage.SPAWN

	var cam := Camera2D.new()
	cam.position_smoothing_enabled = true
	cam.limit_left = -260
	cam.limit_right = 1740
	cam.limit_top = -200
	cam.limit_bottom = 720
	_player.add_child(cam)
	cam.make_current()


func _setup_voice() -> void:
	var script := load(VOICE_PATH) as GDScript
	if script == null:
		push_error("missing " + VOICE_PATH)
		return
	_voice = script.new()
	add_child(_voice)
	_voice.command.connect(_on_command)


func _on_command(cmd: StringName, pressed: bool) -> void:
	var text: String = COMMAND_NAMES.get(cmd, String(cmd))
	if cmd == &"crouch":
		text += " (ON)" if pressed else " (OFF)"
	_last_label.text = "最後の操作: " + text
	if _in_minigame:
		_minigame.handle_command(cmd, pressed)
	elif _player != null:
		_player.handle_command(cmd, pressed)


func _on_fell() -> void:
	_player.position = Stage.SPAWN
	_player.velocity = Vector2.ZERO
	_player.direction = 1
	_player.set_crouch(false)


func _on_cleared() -> void:
	_player.set_physics_process(false)
	_status_label.text = "クリア！"
	if not ResourceLoader.exists(MINIGAME_PATH):
		return
	var script := load(MINIGAME_PATH) as GDScript
	if script == null:
		return
	_minigame = script.new()
	_minigame.position = _player.position + Vector2(0, -150)
	_minigame.finished.connect(_on_minigame_finished)
	add_child(_minigame)
	_in_minigame = true
	_status_label.text = "ミニゲーム！ 「う」を伸ばして3秒で離す"


func _on_minigame_finished(success: bool) -> void:
	_in_minigame = false
	_status_label.text = "ミニゲーム成功！" if success else "ミニゲーム失敗…"


func _build_hud() -> void:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Noto Sans CJK JP", "Noto Sans JP", "Yu Gothic", "Meiryo",
		"Hiragino Sans", "MS Gothic", "sans-serif"])
	var layer := CanvasLayer.new()
	add_child(layer)
	_last_label = _make_label(layer, font, Vector2(16, 12))
	_status_label = _make_label(layer, font, Vector2(16, 44))
	var controls := _make_label(layer, font, Vector2(16, 660))
	controls.text = "声：「あ」ジャンプ　「う」しゃがむ（伸ばしている間）　「や」向きを変える\n" \
		+ "キー：Space ジャンプ　↓ しゃがむ　Tab 向きを変える"


func _make_label(layer: CanvasLayer, font: Font, pos: Vector2) -> Label:
	var label := Label.new()
	label.position = pos
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", 22)
	layer.add_child(label)
	return label
