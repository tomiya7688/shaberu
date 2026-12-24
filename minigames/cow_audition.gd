# Minigame "牛のオーディション": a cow auditions for the stage by mooing "もー" with the お sound.
# Each audition shows a target length; press お to start the moo and release it as close as
# possible to the target (within TOLERANCE seconds). Holding past MAX_HOLD fails the audition.
# Win: 2 passes. Lose: 2 fails. A no-show (no お within WAIT_PRESS_LIMIT) counts as a fail.
# finished(success) is emitted exactly once, at the verdict that decides the game.
extends Node2D

signal finished(success: bool)

const SOUNDS: Array[StringName] = [&"o"]  # お: the moo

const TARGETS: Array[float] = [1.5, 2.5, 3.5]
const RULES_SECONDS := 2.0
const CUE_SECONDS := 1.0
const WAIT_PRESS_LIMIT := 3.0
const MAX_HOLD := 6.0
const VERDICT_SECONDS := 0.8
const TOLERANCE := 0.4
const PASSES_TO_WIN := 2
const FAILS_TO_LOSE := 2
const EPS := 0.000001
const SIM_STEP := 1.0 / 120.0
const VIEW_SIZE := Vector2(1280, 720)

const JP_FONT: Font = preload("res://fonts/NotoSansJP-Variable.ttf")

const COLOR_INK := Color(0.1, 0.1, 0.1)
const COLOR_STAGE := Color(0.18, 0.08, 0.3)
const COLOR_SPOT := Color(1.0, 0.95, 0.6, 0.18)
const COLOR_COW := Color(0.98, 0.98, 0.95)
const COLOR_SPOTS := Color(0.15, 0.15, 0.15)
const COLOR_NOSE := Color(1.0, 0.6, 0.7)
const COLOR_OK := Color(0.4, 1.0, 0.5)
const COLOR_NG := Color(1.0, 0.4, 0.35)
const COLOR_GOLD := Color(1.0, 0.85, 0.3)

const COW_CENTER := Vector2(430, 400)
const PANEL_CENTER := Vector2(1000, 420)

enum Phase { RULES, CUE, WAIT_PRESS, HOLD, VERDICT, DONE }

var _phase: Phase = Phase.RULES
var _phase_time: float = 0.0
var _audition: int = 0
var _passes: int = 0
var _fails: int = 0
var _last_pass: bool = false
var _last_text: String = ""
var _last_held: float = 0.0
var _done: bool = false
var _success: bool = false
var _result_text: String = ""
var _result_time: float = 0.0
var _anim: float = 0.0


func handle_command(_name: StringName, _pressed: bool) -> void:
	pass  # this game is voice-only: every input is a sound


func handle_sound(label: StringName, pressed: bool) -> void:
	if _done or label != &"o":
		return
	if pressed and _phase == Phase.WAIT_PRESS:
		_enter(Phase.HOLD)  # the moo starts; _phase_time now measures the held length
	elif not pressed and _phase == Phase.HOLD:
		var held := _phase_time
		var target := _target()
		if absf(held - target) <= TOLERANCE + EPS:
			_verdict(true, "ばっちり！", held)
		elif held < target:
			_verdict(false, "みじかい！", held)
		else:
			_verdict(false, "ながすぎ！", held)
	queue_redraw()


func _process(delta: float) -> void:
	advance(delta)


# Advances the simulation by delta seconds in fixed sub-steps, so that a large delta still
# runs the hold cap and the no-show limit in order.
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
	_phase_time += dt
	match _phase:
		Phase.RULES:
			if _phase_time >= RULES_SECONDS - EPS:
				_enter(Phase.CUE)
		Phase.CUE:
			if _phase_time >= CUE_SECONDS - EPS:
				_enter(Phase.WAIT_PRESS)
		Phase.WAIT_PRESS:
			if _phase_time >= WAIT_PRESS_LIMIT - EPS:
				_verdict(false, "まってます…", 0.0)
		Phase.HOLD:
			if _phase_time >= MAX_HOLD - EPS:
				_verdict(false, "ながすぎ！", MAX_HOLD)
		Phase.VERDICT:
			if _phase_time >= VERDICT_SECONDS - EPS:
				_audition += 1
				_enter(Phase.CUE)


func _enter(phase: Phase) -> void:
	_phase = phase
	_phase_time = 0.0
	queue_redraw()


func _target() -> float:
	return TARGETS[_audition]


func _verdict(pass_it: bool, text: String, held: float) -> void:
	if pass_it:
		_passes += 1
	else:
		_fails += 1
	_last_pass = pass_it
	_last_text = text
	_last_held = held
	if _passes >= PASSES_TO_WIN:
		_finish(true, "合格！ モーで会場がゆれた！")
	elif _fails >= FAILS_TO_LOSE:
		_finish(false, "退場です…")
	else:
		_enter(Phase.VERDICT)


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
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), COLOR_STAGE)
	# Spotlights.
	draw_colored_polygon(PackedVector2Array([Vector2(300, 0), Vector2(120, 720), Vector2(480, 720)]), COLOR_SPOT)
	draw_colored_polygon(PackedVector2Array([Vector2(900, 0), Vector2(700, 720), Vector2(1100, 720)]), COLOR_SPOT)
	draw_rect(Rect2(0, 600, VIEW_SIZE.x, 120), Color(0.3, 0.2, 0.15))
	_draw_cow()
	_draw_panel()
	match _phase:
		Phase.RULES:
			_draw_rules()
		Phase.DONE:
			_draw_result()
		_:
			_draw_status()


func _draw_cow() -> void:
	var c := COW_CENTER
	var puff := 0.0
	if _phase == Phase.HOLD:
		puff = sin(_anim * 18.0) * 0.03
	draw_set_transform(c, 0.0, Vector2(1.0 + puff, 0.7))
	draw_circle(Vector2.ZERO, 170.0, COLOR_COW)
	draw_set_transform(Vector2.ZERO)
	draw_circle(c + Vector2(-60, -40), 30.0, COLOR_SPOTS)
	draw_circle(c + Vector2(70, 30), 42.0, COLOR_SPOTS)
	draw_circle(c + Vector2(-10, 90), 24.0, COLOR_SPOTS)
	# Head, eyes, nose; the mouth opens while mooing.
	var head := c + Vector2(-190, -90)
	draw_circle(head, 90.0, COLOR_COW)
	draw_circle(head + Vector2(-30, -30), 14.0, COLOR_INK)
	draw_circle(head + Vector2(30, -30), 14.0, COLOR_INK)
	draw_circle(head + Vector2(-36, 40), 30.0, COLOR_NOSE)
	if _phase == Phase.HOLD:
		var mouth := 24.0 + 10.0 * minf(_phase_time, MAX_HOLD)
		draw_circle(head + Vector2(0, 70), mouth, COLOR_INK)
		var moo := "も"
		for i in int(_phase_time * 2.0) + 1:
			moo += "ー"
		draw_string(JP_FONT, Vector2(head.x - 300, head.y - 140), moo, HORIZONTAL_ALIGNMENT_CENTER, 600, 56, COLOR_GOLD)
	else:
		draw_arc(head + Vector2(0, 60), 26.0, 0.2, PI - 0.2, 16, COLOR_INK, 5.0)


func _draw_panel() -> void:
	# Judge's panel: the paddle flips on each verdict.
	draw_rect(Rect2(PANEL_CENTER + Vector2(-200, -140), Vector2(400, 280)), Color(0.95, 0.9, 0.8))
	var label := "目標 %.1f 秒" % _target() if _audition < TARGETS.size() else ""
	draw_string(JP_FONT, PANEL_CENTER + Vector2(-180, -90), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, COLOR_INK)
	var score := "合格 %d / 不合格 %d" % [_passes, _fails]
	draw_string(JP_FONT, PANEL_CENTER + Vector2(-180, 110), score, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, COLOR_INK)
	if _phase == Phase.VERDICT or _phase == Phase.DONE:
		var t := _phase_time if _phase == Phase.VERDICT else _result_time
		var s := 1.0 + 0.6 * maxf(0.0, 1.0 - t * 3.0)
		var color := COLOR_OK if _last_pass else COLOR_NG
		draw_set_transform(PANEL_CENTER + Vector2(0, -20), 0.0, Vector2(s, s))
		draw_string(JP_FONT, Vector2(-200, 0), "◯" if _last_pass else "×", HORIZONTAL_ALIGNMENT_CENTER, 400, 120, color)
		draw_set_transform(Vector2.ZERO)


func _draw_status() -> void:
	match _phase:
		Phase.CUE:
			_text("次の挑戦者… 目標の秒数をチェック！", 90, 40, Color.WHITE)
		Phase.WAIT_PRESS:
			_text("「お」で スタート！", 90, 40, COLOR_GOLD)
			var bar := clampf(1.0 - _phase_time / WAIT_PRESS_LIMIT, 0.0, 1.0)
			draw_rect(Rect2(240, 130, 800, 14), Color(0.3, 0.2, 0.4))
			draw_rect(Rect2(240, 130, 800.0 * bar, 14), COLOR_GOLD)
		Phase.HOLD:
			_text("%.1f 秒（目標 %.1f 秒）" % [_phase_time, _target()], 90, 40, Color.WHITE)
			_text("離すと判定！", 150, 28, Color(0.9, 0.9, 1.0))
		Phase.VERDICT:
			_text("%s  %.1f 秒" % [_last_text, _last_held], 90, 44, COLOR_OK if _last_pass else COLOR_NG)


func _draw_rules() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.0, 0.0, 0.0, 0.6))
	var light := Color(1, 1, 1)
	_text("牛のオーディション", 200, 72, light)
	_text("「お」で「もー」と鳴いて、目標の秒数で離そう", 300, 34, light)
	_text("ぴったりに近いほど合格。3回のうち2回合格でステージ行き", 360, 30, light)
	_text("まもなくオーディション開始…", 570, 28, Color(1.0, 0.9, 0.5))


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
		# The cow gets kicked off the stage.
		var off := Vector2(_result_time * 700.0, -_result_time * 500.0)
		draw_set_transform(off, _result_time * 2.0)
		draw_circle(COW_CENTER, 170.0, COLOR_COW)
		draw_set_transform(Vector2.ZERO)
	draw_set_transform(Vector2(VIEW_SIZE.x * 0.5, 360.0), 0.0, Vector2(s, s))
	draw_string(JP_FONT, Vector2(-VIEW_SIZE.x * 0.5, 0), _result_text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, 80, color)
	draw_set_transform(Vector2.ZERO)
