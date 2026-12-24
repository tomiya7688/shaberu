extends Node
## Wires Stage, Player and VoiceInput together. Player, VoiceInput and the minigame are loaded at
## runtime (load()), so this script parses even when those files are missing.

const PLAYER_PATH := "res://game/player.gd"
const VOICE_PATH := "res://voice/voice_input.gd"
const MINIGAME_PATH := "res://minigames/hold_voice.gd"
const COMMAND_NAMES := {&"jump": "ジャンプ", &"turn": "向きを変える", &"crouch": "しゃがむ"}

var _stage: Stage
var _player = null
var _voice = null
var _minigame = null
var _in_minigame := false
var _mini_layer: CanvasLayer
var _last_label: Label
var _status_label: Label


func _ready() -> void:
	_build_hud()
	_stage = Stage.new()
	add_child(_stage)
	_stage.cleared.connect(_on_cleared)
	_stage.fell.connect(_on_fell)
	_stage.key_taken.connect(_on_key_taken)
	_spawn_player()
	_setup_voice()


func _physics_process(_delta: float) -> void:
	if _player == null or _stage.is_cleared():
		return
	_stage.check(_player.position)


# ---- accessors (used by tests/run_integration.gd) ----

func get_stage() -> Stage:
	return _stage


func get_player():
	return _player


func get_voice():
	return _voice


func is_minigame_active() -> bool:
	return _in_minigame


# ---- wiring ----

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
	cam.position = Vector2(0, -30)  # the origin is at the feet; centre on the body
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


# ---- stage events ----

func _on_key_taken() -> void:
	_status_label.text = "鍵を手に入れた！ 右へ向きを変えて、ゴールへ進もう"


func _on_fell() -> void:
	_player.position = Stage.SPAWN
	_player.velocity = Vector2.ZERO
	_player.direction = 1
	_player.set_crouch(false)


func _on_cleared() -> void:
	_player.set_physics_process(false)  # pause the player while the minigame runs
	_status_label.text = "クリア！"
	if not ResourceLoader.exists(MINIGAME_PATH):
		return
	var script := load(MINIGAME_PATH) as GDScript
	if script == null:
		return
	_minigame = script.new()
	_minigame.finished.connect(_on_minigame_finished)
	_mini_layer.add_child(_minigame)  # the minigame draws in screen coordinates
	_in_minigame = true
	_status_label.text = "ミニゲーム！ 「う」を伸ばして3秒で離す"


func _on_minigame_finished(success: bool) -> void:
	_in_minigame = false
	_status_label.text = "ミニゲーム成功！" if success else "ミニゲーム失敗…"


# ---- HUD (default font) ----

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_mini_layer = CanvasLayer.new()
	_mini_layer.layer = 10
	add_child(_mini_layer)
	_last_label = _make_label(layer, Vector2(16, 12))
	_status_label = _make_label(layer, Vector2(16, 44))
	_status_label.text = "目標：左の鍵を取り、右のゴールへ"
	var hints := _make_label(layer, Vector2(16, 620))
	hints.text = "声：「あ」ジャンプ　「う」しゃがむ（伸ばしている間）　「や」向きを変える\n" \
		+ "キー：Space ジャンプ　↓ しゃがむ　Tab 向きを変える\n" \
		+ "ヒント：ゴールには左の鍵が必要。左を向いて鍵を取ってから、右を向いて進もう"


func _make_label(layer: CanvasLayer, pos: Vector2) -> Label:
	var label := Label.new()
	label.position = pos
	label.add_theme_font_size_override("font_size", 22)
	layer.add_child(label)
	return label
