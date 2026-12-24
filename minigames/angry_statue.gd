# Minigame "大仏がこっちを見た": sneak up on a giant statue with あ steps (jump command).
# The statue faces away most of the time. Every so often it opens its eyes and looks at you:
# hold お (crouch) and freeze like a rock. Letting go of お, or taking a step (あ), gets you caught.
# Win: take STEPS_TO_GOAL steps before getting caught or before TIME_LIMIT seconds of play run out.
# finished(success) is emitted exactly once.
extends Node2D

signal finished(success: bool)

const SOUNDS: Array[StringName] = []  # this game only uses the あ行 / や行 commands

const RULES_SECONDS := 2.0
const TIME_LIMIT := 15.0
const STEPS_TO_GOAL := 5
const AWAY_SECONDS := 2.5  # statue faces away
const LOOK_SECONDS := 1.5  # statue faces you, eyes open
const WARN_SECONDS := 0.6  # eyelids twitch before it turns around
const LOOK_GRACE := 0.6  # time to react (and voice latency) after the eyes open before お is checked
const STEP_COOLDOWN := 0.5  # an あ sooner than this after the last step is a stumble (no step)
const CYCLE_SECONDS := AWAY_SECONDS + LOOK_SECONDS
const EPS := 0.000001
const SIM_STEP := 1.0 / 120.0
const VIEW_SIZE := Vector2(1280, 720)

const JP_FONT: Font = preload("res://fonts/NotoSansJP-Variable.ttf")

const COLOR_INK := Color(0.1, 0.1, 0.1)
const COLOR_SKY := Color(0.45, 0.75, 0.95)
const COLOR_GROUND := Color(0.45, 0.7, 0.35)
const COLOR_BRONZE := Color(0.78, 0.65, 0.3)
const COLOR_BRONZE_DARK := Color(0.55, 0.42, 0.18)
const COLOR_HAIR := Color(0.2, 0.15, 0.1)
const COLOR_STONE := Color(0.55, 0.55, 0.6)
const COLOR_FIREFLY := Color(1.0, 0.95, 0.4)
const COLOR_WARN := Color(1.0, 0.3, 0.2)

const STATUE_BASE := Vector2(1040, 560)
const HEAD_CENTER := Vector2(1040, 250)
const HEAD_RADIUS := 130.0
const START_X := 150.0
const GOAL_X := 880.0

var _rules_time: float = 0.0
var _play_time: float = 0.0
var _anim: float = 0.0  # animation clock (rules, play and result)
var _step_anim: float = -10.0  # _anim value when the last step was taken
var _last_step_play: float = -10.0  # play time of the last counted step
var _steps: int = 0
var _crouching: bool = false
var _done: bool = false
var _success: bool = false
var _result_text: String = ""
var _result_time: float = 0.0


func handle_command(name: StringName, pressed: bool) -> void:
	if _done:
		return
	if name == &"crouch":
		_crouching = pressed  # held state is tracked from the start, so holding お during the rules counts
		queue_redraw()
		return
	if name != &"jump" or not pressed or not _is_playing():
		return
	if _is_looking():
		_finish(false, "みつかった！")
		return
	if _play_time - _last_step_play < STEP_COOLDOWN - EPS:
		return  # stumble: too soon after the last step, so it does not count
	_steps += 1
	_last_step_play = _play_time
	_step_anim = _anim
	if _steps >= STEPS_TO_GOAL:
		_finish(true, "ついた！")
	queue_redraw()


# Sound labels (a i u e o ya yu yo n shi) are not used by this game.
func handle_sound(_label: StringName, _pressed: bool) -> void:
	pass


func _process(delta: float) -> void:
	advance(delta)


# Advances the simulation by delta seconds, in fixed sub-steps so catches and timeouts
# are detected even when a caller passes a large delta.
func advance(delta: float) -> void:
	var n := maxi(1, int(round(delta / SIM_STEP)))
	for i in n:
		_tick(delta / n)
	queue_redraw()


func _tick(dt: float) -> void:
	_anim += dt
	if _done:
		_result_time += dt
		return
	if not _is_playing():
		_rules_time += dt
		return
	_play_time += dt
	if _play_time >= TIME_LIMIT - EPS:
		_finish(false, "じかんぎれ…")
	elif _is_looking() and _look_time() >= LOOK_GRACE - EPS and not _crouching:
		_finish(false, "みつかった！")


func _is_playing() -> bool:
	return _rules_time >= RULES_SECONDS - EPS


func _cycle_pos() -> float:
	return fmod(_play_time, CYCLE_SECONDS)


func _is_looking() -> bool:
	return _is_playing() and _cycle_pos() >= AWAY_SECONDS - EPS


func _look_time() -> float:
	return _cycle_pos() - AWAY_SECONDS


func _is_warning() -> bool:
	if not _is_playing() or _is_looking():
		return false
	return _cycle_pos() >= AWAY_SECONDS - WARN_SECONDS


func _finish(success: bool, text: String) -> void:
	_done = true
	_success = success
	_result_text = text
	_result_time = 0.0
	queue_redraw()
	finished.emit(success)


# ---- drawing -------------------------------------------------------------

func _text(text: String, y: float, size: int, color: Color = COLOR_INK) -> void:
	draw_string(JP_FONT, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, size, color)


func _draw() -> void:
	var shake := Vector2.ZERO
	if _done and not _success:
		shake = Vector2(sin(_result_time * 70.0) * 18.0 * exp(-_result_time * 3.0), 0.0)
	draw_set_transform(shake)
	_draw_scene()
	draw_set_transform(Vector2.ZERO)
	if not _is_playing():
		_draw_rules()
	elif _done:
		_draw_result()
	else:
		_draw_hud()


func _draw_scene() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), COLOR_SKY)
	draw_rect(Rect2(0, 560, VIEW_SIZE.x, 160), COLOR_GROUND)
	var looking := _done or _is_looking()
	_draw_statue(looking)
	_draw_player()


func _draw_statue(looking: bool) -> void:
	var head := HEAD_CENTER
	var bob := 0.0
	if _done and _success:
		bob = -absf(sin(_result_time * 10.0)) * 40.0  # head bobs up and down, cheering
		head.y += bob
	# Robe body.
	var b := STATUE_BASE
	var robe := PackedVector2Array([
		b + Vector2(-230, 0), b + Vector2(230, 0), b + Vector2(180, -200), b + Vector2(-180, -200),
	])
	draw_colored_polygon(robe, COLOR_BRONZE)
	draw_line(b + Vector2(-120, -10), b + Vector2(-60, -180), COLOR_BRONZE_DARK, 6.0)
	draw_line(b + Vector2(120, -10), b + Vector2(60, -180), COLOR_BRONZE_DARK, 6.0)
	# Head, bun on top, curls of hair.
	draw_circle(head + Vector2(0, -HEAD_RADIUS), 40.0, COLOR_BRONZE)
	draw_circle(head, HEAD_RADIUS, COLOR_BRONZE)
	draw_circle(head + Vector2(-HEAD_RADIUS, 0), 30.0, COLOR_BRONZE)  # ears
	draw_circle(head + Vector2(HEAD_RADIUS, 0), 30.0, COLOR_BRONZE)
	for k in 6:
		var a := PI * (0.15 + 0.14 * k)
		draw_circle(head + Vector2(cos(a), -sin(a)) * (HEAD_RADIUS - 24.0), 14.0, COLOR_HAIR)
	if not looking:
		# Back of the head: just curls, no face.
		draw_circle(head + Vector2(0, -20), 18.0, COLOR_HAIR)
		draw_arc(head + Vector2(0, 40), 40.0, 0.2, PI - 0.2, 20, COLOR_BRONZE_DARK, 6.0)
		if _is_warning():
			# Eyelids twitch: a warning glimpse of the face before it turns.
			draw_line(head + Vector2(-80, 20), head + Vector2(-20, 20), COLOR_HAIR, 6.0)
			draw_line(head + Vector2(20, 20), head + Vector2(80, 20), COLOR_HAIR, 6.0)
		return
	# Face: eyes wide open, pupils locked on the player (to the left).
	var eye_l := head + Vector2(-50, -10)
	var eye_r := head + Vector2(50, -10)
	draw_circle(eye_l, 32.0, Color.WHITE)
	draw_circle(eye_r, 32.0, Color.WHITE)
	draw_circle(eye_l + Vector2(-12, 0), 14.0, COLOR_INK)
	draw_circle(eye_r + Vector2(-12, 0), 14.0, COLOR_INK)
	draw_line(head + Vector2(-90, -60), head + Vector2(-30, -75), COLOR_INK, 7.0)  # brows
	draw_line(head + Vector2(30, -75), head + Vector2(90, -60), COLOR_INK, 7.0)
	if _done and not _success:
		draw_circle(head + Vector2(0, 60), 30.0, COLOR_INK)  # gasp
	else:
		draw_arc(head + Vector2(0, 50), 40.0, 0.2, PI - 0.2, 20, COLOR_INK, 6.0)  # smile


func _draw_player() -> void:
	var t := clampf(float(_steps) / STEPS_TO_GOAL, 0.0, 1.0)
	var pos := Vector2(lerpf(START_X, GOAL_X, t), 526.0)
	if _done and not _success:
		pos += Vector2(-_result_time * 500.0, -_result_time * 700.0)  # launched by the sneeze
	var since_step := _anim - _step_anim
	if since_step < 0.3:
		pos.y -= 60.0 * sin(PI * since_step / 0.3)  # hop
	if _crouching:
		var rock := PackedVector2Array([
			pos + Vector2(-36, 34), pos + Vector2(-30, -6), pos + Vector2(-6, -30),
			pos + Vector2(26, -22), pos + Vector2(38, 10), pos + Vector2(30, 34),
		])
		draw_colored_polygon(rock, COLOR_STONE)
		draw_string(JP_FONT, pos + Vector2(-14, 12), "石", HORIZONTAL_ALIGNMENT_CENTER, 40, 28, Color.WHITE)
	else:
		draw_circle(pos, 34.0, COLOR_FIREFLY)
		draw_circle(pos + Vector2(-12, -6), 6.0, COLOR_INK)
		draw_circle(pos + Vector2(12, -6), 6.0, COLOR_INK)


func _draw_rules() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.0, 0.0, 0.0, 0.6))
	var light := Color(1, 1, 1)
	_text("大仏がこっちを見た", 200, 72, light)
	_text("「あ」（ジャンプ）で 1歩ずつ 大仏に近づこう（連打はつまずく）", 300, 34, light)
	_text("大仏が目を開けたら 「お」を押し続けて 石のふり！", 360, 34, light)
	_text("動いたら見つかる！ 15秒以内に5歩で大仏にタッチでクリア", 420, 30, light)
	_text("まもなくスタート…", 580, 28, Color(1.0, 0.9, 0.5))


func _draw_hud() -> void:
	var light := Color(1, 1, 1)
	_text("あと %d 歩" % (STEPS_TO_GOAL - _steps), 100, 44, light)
	var remain := clampf(1.0 - _play_time / TIME_LIMIT, 0.0, 1.0)
	draw_rect(Rect2(240, 20, 800, 16), Color(0.1, 0.2, 0.3))
	draw_rect(Rect2(240, 20, 800.0 * remain, 16), Color(1.0, 0.85, 0.3))
	if _is_looking() and not _crouching:
		_text("目が合った！ 「お」！", 170, 48, COLOR_WARN)
	elif _is_warning():
		_text("大仏が目を開けそう…", 170, 32, COLOR_WARN)
	elif _is_looking():
		_text("石のふり中…", 170, 32, light)


func _draw_result() -> void:
	var scale_f := 1.0 + 0.15 * sin(_result_time * 14.0) * exp(-_result_time) + 0.6 * maxf(0.0, 1.0 - _result_time * 2.0)
	var color := Color(0.6, 1.0, 0.6) if _success else Color(1.0, 0.5, 0.5)
	if _success:
		for i in 30:
			var pos := Vector2(
				fmod(i * 97.3 + _result_time * 260.0 * (1 + i % 3), VIEW_SIZE.x),
				fmod(i * 53.1 + _result_time * 180.0, VIEW_SIZE.y))
			draw_circle(pos, 8.0, Color.from_hsv(float(i) / 30.0, 0.8, 1.0))
	else:
		var burst := "ハクション！" if _result_time < 1.5 else "……"
		draw_string(JP_FONT, Vector2(560, 300), burst, HORIZONTAL_ALIGNMENT_CENTER, 400, 64, Color(1, 0.9, 0.3))
	draw_set_transform(Vector2(VIEW_SIZE.x * 0.5, 360.0), 0.0, Vector2(scale_f, scale_f))
	draw_string(JP_FONT, Vector2(-VIEW_SIZE.x * 0.5, 0), _result_text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, 96, color)
	draw_set_transform(Vector2.ZERO)
