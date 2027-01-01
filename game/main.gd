class_name GameMain
extends Node
## Flow: title (stage select) -> play -> clear -> minigame (if any) -> result -> next / retry / title.
## Voice commands go through _on_command and sounds through _on_sound. The target is the player while
## PLAY, the minigame while MINIGAME, and nothing in menus. Debug builds add on-screen action buttons.

## Set this before changing to the main scene to start a test play from the editor. Main reads it
## once on _ready and clears it. In a test play, finishing the stage (after its minigame) or pressing
## Esc returns to the editor.
static var test_stage: StageData = null
## Folder that holds stage_NN.json. Tests point it at res://tests/fixtures.
static var stage_dir := "res://stages"
const USER_STAGE_DIR := "user://stages"
const DEFAULT_STAGE_DIR := "res://stages"
## Show the debug touch buttons on any platform (touch-capable platforms show them in debug builds).
static var force_touch_controls := false

const PLAYER_PATH := "res://game/player.gd"
const VOICE_PATH := "res://voice/voice_input.gd"
const MINIGAME_DIR := "res://minigames/"
const EDITOR_SCENE := "res://editor/editor.tscn"
const STAGE_COUNT := 20
const ENDING_TEXT := "全20ステージ クリア！おめでとう！"
const MINIGAME_LINGER := 3.0  ## seconds the minigame stays up after its verdict (result animation)
const RECORD_AUDIO := "android.permission.RECORD_AUDIO"

enum State { TITLE, PLAY, MINIGAME, RESULT, PAUSED, CALIBRATION }

## Before the first stage with no saved voice calibration, the calibration screen comes first (see _start_stage).
## Tests set this to false: they have no microphone and no player voice.
static var require_calibration := true
## Load the player's saved calibration at start. Tests set this to false to keep the fallback recogniser.
static var use_saved_calibration := true

var _state := State.TITLE
var _test_mode := false
var _stage_no := 0
var _data: StageData = null
var _world: Node2D
var _stage: Stage = null
var _gimmicks: GimmickWorld = null
var _player = null
var _voice = null
var _minigame = null
var _minigame_gen := 0       ## increments per minigame; stale linger timers check it
var _minigame_verdict := ""  ## set once the minigame has finished (while it lingers)
var _hud: CanvasLayer
var _mini_layer: CanvasLayer
var _ui_layer: CanvasLayer
var _title: TitleMenu
var _panel: Control = null
var _status_label: Label
var _hint_label: Label
var _menu_button: Button
var _touch_on := false
var _calib: CalibrationScreen = null
var _credits: Credits = null
var _pending_stage := 0  ## stage to start once the calibration is done (0 = back to the title)
var _calibration_declined := false  ## the player skipped the calibration this run: do not ask again
var _fixed_pads: Dictionary = {}  # StringName -> TouchPad
var _sound_pads: Array = []
var _sound_indicator: SoundIndicator = null  ## tester feedback: last sound heard and mic level (on the HUD)
var _fx: StageFx = null  ## jump / goal / fall / key effects, drawn in the world


func _ready() -> void:
	_touch_on = OS.is_debug_build() and (force_touch_controls or OS.has_feature("mobile") \
		or DisplayServer.is_touchscreen_available())
	_world = Node2D.new()
	add_child(_world)
	_fx = StageFx.new()
	_world.add_child(_fx)
	_mini_layer = CanvasLayer.new()
	_mini_layer.layer = 10
	add_child(_mini_layer)
	_build_hud()
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 20
	add_child(_ui_layer)
	_title = TitleMenu.new()
	_ui_layer.add_child(_title)
	_title.stage_chosen.connect(_start_stage)
	_title.editor_chosen.connect(_go_editor)
	_title.calibration_chosen.connect(_show_calibration)
	_title.credits_chosen.connect(_show_credits)
	_setup_voice()
	if test_stage != null:
		_test_mode = true
		var d := test_stage
		test_stage = null
		_start_data(d)
	else:
		_show_title()


func _physics_process(delta: float) -> void:
	if _state != State.PLAY or _stage == null or _player == null:
		return
	_stage.tick(delta)
	_gimmicks.update(delta, _player)
	_stage.check(_player.position)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if _test_mode:
		_go_editor()
	elif _state == State.PLAY:
		_open_pause()
	elif _state == State.PAUSED:
		_resume()


## Android back button, and leaving the app (a phone call, another window).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_open_pause()  # does nothing outside a stage


func _go_back() -> void:
	if _credits != null:
		_close_credits()
	elif _test_mode:
		_go_editor()
	elif _state == State.PLAY:
		_open_pause()
	elif _state == State.PAUSED:
		_resume()
	elif _state == State.TITLE:
		get_tree().quit()
	else:
		_show_title()


func _show_credits() -> void:
	_close_credits()
	_credits = Credits.new()
	_ui_layer.add_child(_credits)
	_credits.closed.connect(_close_credits)


func _close_credits() -> void:
	if _credits != null:
		_remove_free(_credits)
	_credits = null


# ---- accessors (used by tests/run_integration.gd) ----

func get_state() -> int:
	return _state


func get_stage_no() -> int:
	return _stage_no


func is_test_mode() -> bool:
	return _test_mode


func get_stage():
	return _stage


func get_player():
	return _player


func get_voice():
	return _voice


func get_sound_indicator() -> SoundIndicator:
	return _sound_indicator


func get_fx() -> StageFx:
	return _fx


func get_minigame():
	return _minigame


func get_title() -> TitleMenu:
	return _title


func get_pad(id: StringName) -> TouchPad:
	return _fixed_pads.get(id) as TouchPad


func get_status_text() -> String:
	return _status_label.text


## Presses the panel button with this text (result / pause / mic panels). Returns false if absent.
func press_panel_button(text: String) -> bool:
	var b := _find_button(_panel, text) if _panel != null else null
	if b == null:
		return false
	b.pressed.emit()
	return true


# ---- flow ----

## Candidate files for stage `no`, best first. The user:// copy (what an exported build's editor saved)
## comes first only when `use_user` is set; the res:// file is always the last candidate.
static func stage_candidates(no: int, dir: String, user_dir: String, use_user: bool) -> Array[String]:
	var out: Array[String] = []
	if use_user:
		out.append("%s/stage_%02d.json" % [user_dir, no])
	out.append("%s/stage_%02d.json" % [dir, no])
	return out


## Whether user:// stages apply: only for the default folder, and never when running from the editor
## (the editor then shows and tests exactly the res:// stages).
static func uses_user_stages(dir: String, running_from_editor: bool) -> bool:
	return dir == DEFAULT_STAGE_DIR and not running_from_editor


## The first candidate that loads and validates, or null.
static func first_valid_stage(paths: Array[String]) -> StageData:
	for p in paths:
		var d := StageData.load_file(p)
		if d != null and d.validate() == "":
			return d
	return null


## Stage `no` as it will be played (valid data only), or null.
static func load_stage(no: int) -> StageData:
	return first_valid_stage(stage_candidates(no, stage_dir, USER_STAGE_DIR,
		uses_user_stages(stage_dir, OS.has_feature("editor"))))


## Title message for a stage that cannot be played: broken if a file exists, otherwise not made yet.
static func missing_stage_message(no: int) -> String:
	for p in stage_candidates(no, stage_dir, USER_STAGE_DIR,
			uses_user_stages(stage_dir, OS.has_feature("editor"))):
		if FileAccess.file_exists(p):
			return "ステージ %d は壊れている（読み込めません）" % no
	return "ステージ %d はまだ作られていません" % no


func _start_stage(no: int) -> void:
	var data := load_stage(no)
	if data == null:
		_show_title(missing_stage_message(no))
		return
	if _needs_calibration():
		_pending_stage = no
		_show_calibration()
		return
	_stage_no = no
	_start_data(data)


## The first play asks for the voice calibration: no saved calibration, a microphone to listen to, and the player
## has not skipped it in this run.
func _needs_calibration() -> bool:
	return require_calibration and not _calibration_declined and _voice != null \
		and not bool(_voice.get("calibrated")) and bool(_voice.get("mic_available"))


## The calibration screen: the player says each sound, then the stage (or the title) continues.
func _show_calibration() -> void:
	_close_calibration()
	_set_state(State.CALIBRATION)
	_calib = CalibrationScreen.new()
	_ui_layer.add_child(_calib)
	_calib.finished.connect(_on_calibration_finished)
	_calib.start(_voice)


func _on_calibration_finished(saved: bool) -> void:
	if not saved:
		_calibration_declined = true
	var next := _pending_stage
	_pending_stage = 0
	_close_calibration()
	if next > 0:
		_start_stage(next)
	else:
		_show_title()


func _close_calibration() -> void:
	if _calib != null:
		_calib.queue_free()
		_calib = null


func _start_data(data: StageData) -> bool:
	var err := data.validate()
	if err != "":
		_show_title("ステージが壊れています: " + err)
		return false
	_clear_play()
	_data = data
	_stage = Stage.new()
	_world.add_child(_stage)
	_world.move_child(_fx, _stage.get_index() + 1) # effects draw over the stage background, under the player
	_stage.load_data(data)
	_gimmicks = GimmickWorld.new()
	_world.add_child(_gimmicks)
	_world.move_child(_gimmicks, _stage.get_index() + 1)
	_stage.cleared.connect(_on_cleared)
	_stage.fell.connect(_on_fell)
	_stage.key_taken.connect(_on_key_taken)
	if not _spawn_player():
		_show_title("プレイヤーを読み込めませんでした")
		return false
	_respawn()
	_set_state(State.PLAY)
	_status_label.text = "目標：鍵をすべて取って、右のゴールへ" if data.cells("K").size() > 0 \
		else "目標：右のゴールへ"
	if _mic_problem() != "":
		_show_mic_panel()
	return true


func _on_cleared() -> void:
	if _state != State.PLAY:
		return
	_fx.celebrate(_player.position)
	if not _test_mode:
		Progress.mark_cleared(_stage_no)
	_release_held()
	_status_label.text = "クリア！"
	if _data.minigame == "":
		_finish_stage("")
		return
	_start_minigame(_data.minigame)


func _start_minigame(id: String) -> void:
	var path := MINIGAME_DIR + id + ".gd"
	var script = null
	if id.is_valid_identifier() and id == id.to_lower() and ResourceLoader.exists(path):
		script = load(path) as GDScript
	var m = null
	if script != null and script.can_instantiate():
		m = script.new()
	if m == null or not (m is Node) or not m.has_signal("finished"):
		push_warning("minigame unavailable: " + id)
		_finish_stage("ミニゲーム「%s」が見つからないので飛ばしました" % id)
		return
	_minigame = m
	_minigame_gen += 1
	_minigame_verdict = ""
	_minigame.connect("finished", _on_minigame_finished)
	_set_state(State.MINIGAME)
	_build_sound_pads(script)
	_mini_layer.add_child(_minigame)
	_status_label.text = "ミニゲーム！"


## The verdict arrives at the moment of finishing. The minigame stays up for MINIGAME_LINGER seconds
## so its result animation can play, then the stage result is shown.
func _on_minigame_finished(success: bool) -> void:
	if _state != State.MINIGAME or _minigame_verdict != "":
		return
	_minigame_verdict = "ミニゲーム成功！" if success else "ミニゲーム失敗…"
	_status_label.text = _minigame_verdict
	var gen := _minigame_gen
	get_tree().create_timer(MINIGAME_LINGER).timeout.connect(_end_minigame.bind(gen))


func _end_minigame(gen: int) -> void:
	if _state != State.MINIGAME or gen != _minigame_gen:
		return
	var verdict := _minigame_verdict
	_discard_minigame()
	_release_held()
	_finish_stage(verdict)


func _finish_stage(message: String) -> void:
	if _test_mode:
		_go_editor()
		return
	_show_result(message)


func _show_result(message: String) -> void:
	_set_state(State.RESULT)
	var buttons: Array = []
	if _stage_no > 0 and _stage_no < STAGE_COUNT and load_stage(_stage_no + 1) != null:
		buttons.append(["次のステージへ", _start_stage.bind(_stage_no + 1)])
	buttons.append(["リトライ", _retry])
	buttons.append(["タイトルへ", _show_title])
	_show_panel("ステージクリア！", result_body(_stage_no, message), buttons)


## The result panel's text: the minigame verdict, and on the last stage the ending after it.
static func result_body(stage_no: int, message: String) -> String:
	if stage_no < STAGE_COUNT:
		return message
	return ENDING_TEXT if message == "" else message + "\n" + ENDING_TEXT


func _open_pause() -> void:
	if _state != State.PLAY:
		return
	_release_held()
	_set_state(State.PAUSED)
	var end_label := "エディターへ戻る" if _test_mode else "タイトルへ"
	var end_action: Callable = _go_editor if _test_mode else _show_title
	_show_panel("ポーズ", "", [["つづける", _resume], ["リトライ", _retry], [end_label, end_action]])


func _resume() -> void:
	if _state != State.PAUSED:
		return
	_close_panel()
	if _mic_problem() != "":
		_show_mic_panel()
		return
	_set_state(State.PLAY)


func _retry() -> void:
	_close_panel()
	if _data != null:
		_start_data(_data)


func _show_title(message := "") -> void:
	_clear_play()
	_set_state(State.TITLE)
	_title.show_menu(show_editor_button(OS.is_debug_build(), ResourceLoader.exists(EDITOR_SCENE)), message)


func _go_editor() -> void:
	_close_panel()
	if not ResourceLoader.exists(EDITOR_SCENE):
		_show_title("エディターが見つかりません")
		return
	get_tree().change_scene_to_file(EDITOR_SCENE)


func _show_mic_panel() -> void:
	_set_state(State.PAUSED)
	_show_panel("マイクを許可してください", _mic_problem(),
		[["もう一度試す", _retry_mic], ["タイトルへ", _show_title]])


## Retry from the mic panel: looks for the microphone again, since it may have been connected after launch.
func _retry_mic() -> void:
	if _voice != null:
		_voice.recheck_mic()
	_resume()


## The stage editor is a debug-build tool; released builds never show its button.
static func show_editor_button(is_debug: bool, scene_exists: bool) -> bool:
	return is_debug and scene_exists


## "" when voice can be used. Android needs the microphone permission; a release build on desktop
## needs a microphone that the voice input found at startup (debug builds run without one).
func _mic_problem() -> String:
	var voice_ok := _voice != null
	var granted := not (OS.get_name() == "Android") or (RECORD_AUDIO in OS.get_granted_permissions())
	var mic_ok: bool = voice_ok and bool(_voice.get("mic_available"))
	return mic_problem_text(voice_ok, OS.get_name() == "Android", granted, OS.is_debug_build(), mic_ok)


## Pure rule behind _mic_problem (tests call it directly). "" means voice can be used.
static func mic_problem_text(voice_ok: bool, android: bool, granted: bool, is_debug: bool, mic_ok: bool) -> String:
	if not voice_ok:
		return "マイクの機能を読み込めませんでした。"
	if android and not granted:
		return "設定でこのアプリのマイクを許可してください。許可すると声で遊べます。"
	if not is_debug and not android and not mic_ok:
		return "マイクが見つかりません。マイクを接続してから「もう一度試す」を押してください。"
	return ""


# ---- state helpers ----

func _set_state(s: State) -> void:
	_state = s
	if s != State.CALIBRATION:
		_close_calibration()
	var playing := s == State.PLAY
	_hud.visible = playing or s == State.MINIGAME
	_hint_label.visible = playing
	_menu_button.visible = playing
	_title.visible = s == State.TITLE
	if _player != null:
		_player.set_physics_process(playing)


func _clear_play() -> void:
	_close_panel()
	_discard_minigame()
	_remove_free(_player)
	_player = null
	_remove_free(_gimmicks)
	_gimmicks = null
	_remove_free(_stage)
	_stage = null
	_fx.clear()


func _discard_minigame() -> void:
	_minigame_gen += 1  # invalidates any pending linger timer
	if _minigame != null:
		_remove_free(_minigame)
	_minigame = null
	_minigame_verdict = ""
	_clear_sound_pads()


func _spawn_player() -> bool:
	var script := load(PLAYER_PATH) as GDScript
	if script == null or not script.can_instantiate():
		push_error("missing " + PLAYER_PATH)
		return false
	var p = script.new()
	if not (p is CharacterBody2D):
		push_error("player script did not create a CharacterBody2D")
		return false
	_player = p
	_player.name = "Player"
	_player.skin = Progress.skin()
	_world.add_child(_player)
	_player.jumped.connect(_on_player_jumped)
	var cam := Camera2D.new()
	cam.position_smoothing_enabled = true
	cam.position = Vector2(0, -30)  # the origin is at the feet; centre on the body
	var size := _stage.pixel_size()
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = int(size.x)
	cam.limit_bottom = int(size.y)
	_player.add_child(cam)
	cam.make_current()
	return true


## Puts the player back on the spawn point with nothing held, and resets the stage (keys, fire clock).
func _respawn() -> void:
	_stage.reset()
	_gimmicks.reset(_stage)
	_release_held()
	_player.reset_for_respawn(_stage.spawn_point())


func _on_fell() -> void:
	if _state != State.PLAY or _player == null:
		return
	_fx.death(_player.position)
	_respawn()
	_status_label.text = "落ちた！ スタートからやり直し"


func _on_player_jumped() -> void:
	_fx.puff(_player.position)


func _on_key_taken() -> void:
	_fx.sparkle(_player.position + Vector2(0, -30))
	_status_label.text = "鍵を手に入れた！ (%d/%d)" % [_stage.keys_taken(), _stage.key_count()]


## Releases held state in the player and the voice input. Called on respawn and on minigame transitions.
func _release_held() -> void:
	if _player != null:
		_player.release_held()
	if _voice != null:
		_voice.reset()


# ---- input routing ----

func _setup_voice() -> void:
	var script := load(VOICE_PATH) as GDScript
	if script == null or not script.can_instantiate():
		push_error("missing " + VOICE_PATH)
		_voice = null
		return
	_voice = script.new()
	add_child(_voice)
	if use_saved_calibration:
		_voice.use_calibration_file(CalibrationScreen.path)
	_voice.command.connect(_on_command)
	if _voice.has_signal("sound"):
		_voice.sound.connect(_on_sound)
	if _sound_indicator != null:
		_sound_indicator.bind(_voice)


## "お" arrives as both the crouch command and the "o" sound; both are forwarded to the minigame.
func _on_command(cmd: StringName, pressed: bool) -> void:
	if _state == State.PLAY:
		if _gimmicks != null:
			_gimmicks.voice(cmd, pressed)
		if _player != null:
			_player.handle_command(cmd, pressed)
	elif _state == State.MINIGAME:
		if _minigame != null and _minigame.has_method("handle_command"):
			_minigame.handle_command(cmd, pressed)


func _on_sound(label: StringName, pressed: bool) -> void:
	if _state == State.MINIGAME and _minigame != null and _minigame.has_method("handle_sound"):
		_minigame.handle_sound(label, pressed)


func _on_pad(pressed: bool, id: StringName) -> void:
	_on_command(id, pressed)


func _on_sound_pad(pressed: bool, label: StringName) -> void:
	_on_sound(label, pressed)


# ---- HUD and debug touch buttons ----

func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 12  # above the minigame layer so the pads and status stay visible
	add_child(_hud)
	var strip := ColorRect.new()
	strip.color = Color(0, 0, 0, 0.55)
	strip.size = Vector2(1096, 72)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(strip)
	_status_label = _make_label(Vector2(16, 6), 22)
	_hint_label = _make_label(Vector2(16, 40), 18)
	_hint_label.text = "「あ」小ジャンプ　「ん」大ジャンプ　「お」しゃがむ　「え」とまる　「や」向きを変える"
	_menu_button = Button.new()
	_menu_button.text = "メニュー"
	_menu_button.position = Vector2(1112, 10)
	_menu_button.size = Vector2(152, 52)
	_menu_button.add_theme_font_size_override("font_size", 22)
	_menu_button.pressed.connect(_open_pause)
	_hud.add_child(_menu_button)
	_sound_indicator = SoundIndicator.new()
	_sound_indicator.position = Vector2(1000, 120)
	_hud.add_child(_sound_indicator)
	if _touch_on:
		_add_fixed_pad(&"turn", "や\n向きを変える", Rect2(24, 480, 200, 118))
		_add_fixed_pad(&"stop", "え\nとまる", Rect2(24, 606, 200, 90))
		_add_fixed_pad(&"jump", "あ 小ジャンプ", Rect2(1036, 480, 220, 58))
		_add_fixed_pad(&"big_jump", "ん 大ジャンプ", Rect2(1036, 544, 220, 58))
		_add_fixed_pad(&"crouch", "お\nしゃがむ", Rect2(1036, 608, 220, 88))


func _add_fixed_pad(id: StringName, caption: String, rect: Rect2) -> void:
	var p := TouchPad.new()
	p.caption = caption
	p.position = rect.position
	p.size = rect.size
	p.changed.connect(_on_pad.bind(id))
	_hud.add_child(p)
	_fixed_pads[id] = p


## Sound buttons for the minigame's SOUNDS list (debug builds only).
func _build_sound_pads(script: GDScript) -> void:
	if not _touch_on:
		return
	var sounds = script.get_script_constant_map().get("SOUNDS", [])
	var n: int = sounds.size()
	var w := 140.0
	var gap := 12.0
	var x: float = 640.0 - (n * w + (n - 1) * gap) * 0.5
	for s in sounds:
		var p := TouchPad.new()
		p.caption = String(s)
		p.position = Vector2(x, 230)
		p.size = Vector2(w, 70)
		p.changed.connect(_on_sound_pad.bind(StringName(s)))
		_hud.add_child(p)
		_sound_pads.append(p)
		x += w + gap


func _clear_sound_pads() -> void:
	for p in _sound_pads:
		_remove_free(p)
	_sound_pads.clear()


func _make_label(pos: Vector2, font_size: int) -> Label:
	var label := Label.new()
	label.position = pos
	label.add_theme_font_size_override("font_size", font_size)
	_hud.add_child(label)
	return label


# ---- panels ----

func _show_panel(title: String, body: String, buttons: Array) -> void:
	_close_panel()
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)
	var box := VBoxContainer.new()
	box.position = Vector2(340, 130)
	box.size = Vector2(600, 460)
	box.add_theme_constant_override("separation", 14)
	root.add_child(box)
	box.add_child(_panel_label(title, 44, 0))
	if body != "":
		box.add_child(_panel_label(body, 26, 600))
	for pair in buttons:
		var b := Button.new()
		b.text = pair[0]
		b.custom_minimum_size = Vector2(420, 62)
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		b.add_theme_font_size_override("font_size", 30)
		b.pressed.connect(_on_panel_button.bind(pair[1]))
		box.add_child(b)
	_panel = root
	_ui_layer.add_child(root)


func _on_panel_button(action: Callable) -> void:
	_close_panel()
	action.call()


func _panel_label(text: String, font_size: int, width: float) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	if width > 0.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(width, 0)
	return l


func _close_panel() -> void:
	if _panel != null:
		_remove_free(_panel)
	_panel = null


# ---- helpers ----

func _remove_free(n) -> void:
	if n == null or not is_instance_valid(n):
		return
	var p = n.get_parent()
	if p != null:
		p.remove_child(n)
	n.queue_free()


func _find_button(node: Node, text: String) -> Button:
	for child in node.get_children():
		if child is Button and child.text == text:
			return child
		var found := _find_button(child, text)
		if found != null:
			return found
	return null
