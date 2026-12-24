# Minigame "変顔写真館": the photographer shows a vowel (い/う/え/お); make that face by saying
# the vowel out loud within SHOOT_SECONDS. Each vowel sound you make also changes your face on
# screen, so you can see what you are doing. A wrong vowel is not a strike; keep trying.
# A round with no matching vowel in time is a strike (a blurred photo).
# Win: clear ROUNDS rounds with fewer than MAX_STRIKES strikes. Lose: MAX_STRIKES strikes.
# finished(success) is emitted exactly once.
extends Node2D

signal finished(success: bool)

const VOWELS: Array[StringName] = [&"i", &"u", &"e", &"o"]
const SOUNDS: Array[StringName] = [&"i", &"u", &"e", &"o"]
const KANA := {&"i": "い", &"u": "う", &"e": "え", &"o": "お"}

const RULES_SECONDS := 2.0
const CUE_SECONDS := 0.8
const SHOOT_SECONDS := 1.8
const RESULT_SECONDS := 0.6
const QUICK_SECONDS := 1.0  # a match within this time is a quick "パシャ"
const ROUNDS := 5
const MAX_STRIKES := 3
const EPS := 0.000001
const SIM_STEP := 1.0 / 120.0
const VIEW_SIZE := Vector2(1280, 720)

const JP_FONT: Font = preload("res://fonts/NotoSansJP-Variable.ttf")

const COLOR_INK := Color(0.1, 0.1, 0.1)
const COLOR_CURTAIN := Color(0.95, 0.45, 0.6)
const COLOR_CURTAIN_DARK := Color(0.75, 0.25, 0.45)
const COLOR_FACE := Color(1.0, 0.85, 0.4)
const COLOR_OK := Color(0.4, 1.0, 0.5)
const COLOR_NG := Color(1.0, 0.4, 0.35)
const COLOR_GOLD := Color(1.0, 0.85, 0.3)

const FACE_CENTER := Vector2(640, 380)
const FACE_RADIUS := 170.0

enum Phase { RULES, CUE, SHOOT, RESULT, DONE }

# Vowel shown for each round. Left empty, it is rolled at the start.
var targets: Array = []
# Rounds failed so far (readable by tests and the HUD).
var strikes: int = 0

var _phase: Phase = Phase.RULES
var _phase_time: float = 0.0
var _round: int = 0
var _face: StringName = &""  # last vowel the player made; shapes the face on screen
var _flash: float = 0.0  # 1 right after a successful shot, decays
var _wrong: bool = false  # a vowel other than the target was heard during the shoot window
var _done: bool = false
var _success: bool = false
var _result_text: String = ""
var _result_time: float = 0.0
var _anim: float = 0.0


func handle_command(_name: StringName, _pressed: bool) -> void:
	pass  # this game is voice-only: every input is a vowel sound


func handle_sound(label: StringName, pressed: bool) -> void:
	if _done or not pressed or not VOWELS.has(label):
		return
	_face = label
	if _phase == Phase.SHOOT:
		if label == _target():
			_round_over(true, "パシャ！" if _phase_time <= QUICK_SECONDS else "ナイス変顔！")
		else:
			_wrong = true
	queue_redraw()


func _process(delta: float) -> void:
	advance(delta)


# Advances the simulation by delta seconds in fixed sub-steps, so that a large delta still
# runs every round's shoot window in order.
func advance(delta: float) -> void:
	var n := maxi(1, int(round(delta / SIM_STEP)))
	for i in n:
		_tick(delta / n)
	queue_redraw()


func _tick(dt: float) -> void:
	_anim += dt
	_flash = maxf(0.0, _flash - dt * 2.0)
	if _done:
		_result_time += dt
		return
	if targets.is_empty():
		_roll_targets()
	_phase_time += dt
	match _phase:
		Phase.RULES:
			if _phase_time >= RULES_SECONDS - EPS:
				_enter(Phase.CUE)
		Phase.CUE:
			if _phase_time >= CUE_SECONDS - EPS:
				_wrong = false
				_enter(Phase.SHOOT)
		Phase.SHOOT:
			if _phase_time >= SHOOT_SECONDS - EPS:
				_round_over(false, "ブレた！")
		Phase.RESULT:
			if _phase_time >= RESULT_SECONDS - EPS:
				_round += 1
				_enter(Phase.CUE)


func _roll_targets() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in ROUNDS:
		targets.append(VOWELS[rng.randi() % VOWELS.size()])


func _enter(phase: Phase) -> void:
	_phase = phase
	_phase_time = 0.0
	queue_redraw()


func _target() -> StringName:
	return StringName(targets[_round])


func _round_over(ok: bool, text: String) -> void:
	if ok:
		_flash = 1.0
	else:
		strikes += 1
	if strikes >= MAX_STRIKES:
		_finish(false, "出入り禁止です！")
	elif _round == ROUNDS - 1:
		_finish(true, "大賞！ 壁に飾られました")
	else:
		_result_text = text
		_enter(Phase.RESULT)


func _finish(success: bool, text: String) -> void:
	_done = true
	_success = success
	_result_text = text
	_result_time = 0.0
	_phase = Phase.DONE
	queue_redraw()
	finished.emit(success)


# ---- drawing -------------------------------------------------------------

func _text(text: String, y: float, size: int, color: Color = COLOR_INK) -> void:
	draw_string(JP_FONT, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, size, color)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.98, 0.92, 0.85))
	# Curtains on both sides.
	draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(260, 0), Vector2(160, 720), Vector2(0, 720)]), COLOR_CURTAIN)
	draw_colored_polygon(PackedVector2Array([Vector2(1280, 0), Vector2(1020, 0), Vector2(1120, 720), Vector2(1280, 720)]), COLOR_CURTAIN)
	draw_rect(Rect2(0, 0, VIEW_SIZE.x, 40), COLOR_CURTAIN_DARK)
	_draw_face()
	_draw_camera()
	if _flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(1, 1, 1, _flash * 0.8))
	match _phase:
		Phase.RULES:
			_draw_rules()
		Phase.DONE:
			_draw_result()
		_:
			_draw_hud()


func _draw_face() -> void:
	var c := FACE_CENTER
	if _done and _success:
		c.y -= absf(sin(_result_time * 8.0)) * 30.0  # cheerful bounce
	draw_circle(c, FACE_RADIUS, COLOR_FACE)
	# Eyes narrow for い, plain otherwise.
	var eye_scale := Vector2(1.0, 0.55) if _face == &"i" else Vector2.ONE
	draw_set_transform(c + Vector2(-60, -40), 0.0, eye_scale)
	draw_circle(Vector2.ZERO, 22.0, COLOR_INK)
	draw_set_transform(c + Vector2(60, -40), 0.0, eye_scale)
	draw_circle(Vector2.ZERO, 22.0, COLOR_INK)
	draw_set_transform(Vector2.ZERO)
	var m := c + Vector2(0, 70)
	match _face:
		&"i":  # wide smile, stretched sideways
			draw_set_transform(m, 0.0, Vector2(1.6, 1.0))
			draw_arc(Vector2.ZERO, 40.0, 0.2, PI - 0.2, 20, COLOR_INK, 8.0)
			draw_set_transform(Vector2.ZERO)
		&"u":  # pursed lips
			draw_arc(m, 16.0, 0.0, TAU, 24, COLOR_INK, 6.0)
		&"e":  # wide open, sideways ellipse
			draw_set_transform(m, 0.0, Vector2(1.5, 0.7))
			draw_circle(Vector2.ZERO, 40.0, COLOR_INK)
			draw_set_transform(Vector2.ZERO)
		&"o":  # round O
			draw_circle(m, 34.0, COLOR_INK)
			draw_circle(m, 18.0, Color(0.6, 0.1, 0.2))
		_:
			draw_line(m + Vector2(-40, 0), m + Vector2(40, 0), COLOR_INK, 7.0)


func _draw_camera() -> void:
	var cam := Vector2(640, 600)
	draw_rect(Rect2(cam + Vector2(-140, -40), Vector2(280, 110)), Color(0.2, 0.2, 0.25))
	draw_circle(cam + Vector2(0, 15), 40.0, Color(0.1, 0.1, 0.2))
	draw_circle(cam + Vector2(0, 15), 20.0, Color(0.4, 0.6, 1.0))


func _draw_rules() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.0, 0.0, 0.0, 0.6))
	var light := Color(1, 1, 1)
	_text("変顔写真館", 200, 72, light)
	_text("写真家が指定した母音を、声に出して変顔を作ろう", 300, 34, light)
	_text("「い」「う」「え」「お」を %.1f 秒以内に言えたら パシャ！" % SHOOT_SECONDS, 360, 30, light)
	_text("3回ブレたら出入り禁止。5枚撮れたら大賞", 420, 30, light)
	_text("まもなく撮影…", 570, 28, Color(1.0, 0.9, 0.5))


func _draw_hud() -> void:
	var round_no := mini(_round + 1, ROUNDS)
	draw_string(JP_FONT, Vector2(300, 80), "%d 枚目 / %d" % [round_no, ROUNDS], HORIZONTAL_ALIGNMENT_LEFT, -1, 36, COLOR_INK)
	var chances := ""
	for i in MAX_STRIKES:
		chances += "×" if i < strikes else "○"
	draw_string(JP_FONT, Vector2(820, 80), "撮影チャンス " + chances, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, COLOR_INK)
	if _phase == Phase.CUE or _phase == Phase.SHOOT:
		var pulse := 1.0 + 0.08 * sin(_anim * 8.0)
		draw_set_transform(Vector2(VIEW_SIZE.x * 0.5, 170.0), 0.0, Vector2(pulse, pulse))
		draw_string(JP_FONT, Vector2(-VIEW_SIZE.x * 0.5, 0), "「%s」！" % KANA[_target()], HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, 96, COLOR_NG)
		draw_set_transform(Vector2.ZERO)
	if _phase == Phase.SHOOT:
		var bar := clampf(1.0 - _phase_time / SHOOT_SECONDS, 0.0, 1.0)
		draw_rect(Rect2(340, 676, 600, 14), Color(0.8, 0.75, 0.7))
		draw_rect(Rect2(340, 676, 600.0 * bar, 14), COLOR_GOLD)
		if _wrong:
			_text("ちがう…！ もう一度", 716, 26, COLOR_NG)
	elif _phase == Phase.RESULT:
		_text(_result_text, 290, 40, COLOR_INK)


func _draw_result() -> void:
	var s := 1.0 + 0.15 * sin(_result_time * 14.0) * exp(-_result_time) + 0.6 * maxf(0.0, 1.0 - _result_time * 2.0)
	var color := COLOR_OK if _success else COLOR_NG
	if _success:
		for i in 30:
			var pos := Vector2(
				fmod(i * 97.3 + _result_time * 260.0 * (1 + i % 3), VIEW_SIZE.x),
				fmod(i * 53.1 + _result_time * 180.0, VIEW_SIZE.y))
			draw_circle(pos, 8.0, Color.from_hsv(float(i) / 30.0, 0.8, 1.0))
	else:
		# Blurred photo: streaks across the picture.
		for i in 12:
			var y := 40.0 + i * 55.0
			draw_line(Vector2(0, y), Vector2(VIEW_SIZE.x, y + sin(_result_time * 20.0 + i) * 30.0), Color(0.3, 0.2, 0.3, 0.5), 12.0)
	draw_set_transform(Vector2(VIEW_SIZE.x * 0.5, 360.0), 0.0, Vector2(s, s))
	draw_string(JP_FONT, Vector2(-VIEW_SIZE.x * 0.5, 0), _result_text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, 80, color)
	draw_set_transform(Vector2.ZERO)
