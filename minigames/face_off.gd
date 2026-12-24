# Minigame "あっち向いてや！": a giant baked sweet potato king points left or right.
# If your face is turned toward the pointing finger when it lands, you get hit.
# Say や to flip your head to the other side before the finger lands.
# Telegraph: the king winds up for WINDUP_SECONDS (the direction is visible), then the finger
# lands. A flip counts until GRACE_SECONDS after the point, which covers ~200 ms voice latency.
# Start: say や after the rules card (WAIT_START_LIMIT seconds to do so, else timeout).
# 5 rounds; 3 hits lose immediately; win with at most 2 hits. The sequence always contains at
# least 3 rounds pointing at the side you start facing, so doing nothing always loses.
# finished(success) emitted exactly once.
extends Node2D

signal finished(success: bool)

const SOUNDS: Array[StringName] = []  # this game only uses the あ行 / や行 commands

const RULES_SECONDS := 2.0
const WAIT_START_LIMIT := 8.0
const ROUNDS := 5
const MAX_HITS := 3
const WINDUP_SECONDS := 1.0
const GRACE_SECONDS := 0.3  # flips up to this long after the finger lands still count
const PAUSE_SECONDS := 0.8
const EPS := 0.000001
const SIM_STEP := 1.0 / 120.0
const VIEW_SIZE := Vector2(1280, 720)

const JP_FONT: Font = preload("res://fonts/NotoSansJP-Variable.ttf")

const COLOR_INK := Color(0.1, 0.1, 0.1)
const COLOR_TABLE := Color(0.95, 0.85, 0.7)
const COLOR_BG := Color(0.85, 0.92, 1.0)
const COLOR_POTATO := Color(0.6, 0.35, 0.18)
const COLOR_POTATO_SKIN := Color(0.75, 0.5, 0.25)
const COLOR_CROWN := Color(1.0, 0.82, 0.2)
const COLOR_HEAD := Color(1.0, 0.92, 0.6)
const COLOR_WARN := Color(1.0, 0.35, 0.25)

const KING_CENTER := Vector2(640, 250)
const KING_RADIUS := 190.0
const PLAYER_CENTER := Vector2(640, 540)
const ARM_Y := 300.0

enum Phase { RULES, WAIT_START, WINDUP, POINT, PAUSE, DONE }

# Pointing direction per round: true = right, false = left. Left empty, it is rolled at start.
var directions: Array = []
# Number of hits taken so far (readable by tests and the HUD).
var hits: int = 0

var _phase: Phase = Phase.RULES
var _phase_time: float = 0.0
var _round: int = 0
var _head_right: bool = false  # player's face direction; starts facing left
var _last_resolve_hit: bool = false
var _done: bool = false
var _success: bool = false
var _result_text: String = ""
var _result_time: float = 0.0
var _anim: float = 0.0


func handle_command(name: StringName, pressed: bool) -> void:
	if _done or name != &"turn" or not pressed:
		return
	match _phase:
		Phase.WAIT_START:
			_start_round(0)
		Phase.WINDUP, Phase.POINT:
			_head_right = not _head_right  # flip the face to the other side
			queue_redraw()
		_:
			pass  # rules card and pause: ignored


# Sound labels (a i u e o ya yu yo n shi) are not used by this game.
func handle_sound(_label: StringName, _pressed: bool) -> void:
	pass


func _process(delta: float) -> void:
	advance(delta)


# Advances the simulation by delta seconds, in fixed sub-steps so that a large delta
# still runs every phase boundary in order.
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
				_enter(Phase.WAIT_START)
		Phase.WAIT_START:
			if _phase_time >= WAIT_START_LIMIT - EPS:
				_finish(false, "まってるよ…")
		Phase.WINDUP:
			if _phase_time >= WINDUP_SECONDS - EPS:
				_enter(Phase.POINT)
		Phase.POINT:
			if _phase_time >= GRACE_SECONDS - EPS:
				_resolve()
		Phase.PAUSE:
			if _phase_time >= PAUSE_SECONDS - EPS:
				_start_round(_round + 1)


func _enter(phase: Phase) -> void:
	_phase = phase
	_phase_time = 0.0
	queue_redraw()


func _start_round(round_index: int) -> void:
	if directions.is_empty():
		# At least 3 of 5 point left (the side the face starts on), so a player who does
		# nothing is hit 3 times and loses. Shuffled so the order is not predictable.
		directions = [false, false, false, true, true]
		directions.shuffle()
	_round = round_index
	_enter(Phase.WINDUP)


func _pointing_right() -> bool:
	return bool(directions[_round])


func _resolve() -> void:
	_last_resolve_hit = _head_right == _pointing_right()
	if _last_resolve_hit:
		hits += 1
	if hits >= MAX_HITS:
		_finish(false, "ばーん！ ぶっとびー！")
	elif _round == ROUNDS - 1:
		_finish(true, "かんぺき！ 焼き芋王もびっくり！")
	else:
		_enter(Phase.PAUSE)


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
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), COLOR_BG)
	draw_rect(Rect2(0, 600, VIEW_SIZE.x, 120), COLOR_TABLE)
	_draw_king()
	_draw_player()
	match _phase:
		Phase.RULES:
			_draw_rules()
		Phase.WAIT_START:
			var pulse := 1.0 + 0.08 * sin(_anim * 6.0)
			draw_set_transform(Vector2(VIEW_SIZE.x * 0.5, 120.0), 0.0, Vector2(pulse, pulse))
			draw_string(JP_FONT, Vector2(-VIEW_SIZE.x * 0.5, 0), "「や」で スタート！", HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, 56, COLOR_INK)
			draw_set_transform(Vector2.ZERO)
		Phase.DONE:
			_draw_result()
		_:
			_draw_hud()


func _draw_king() -> void:
	var center := KING_CENTER
	var wobble := 0.0
	if _done and _success:
		wobble = sin(_result_time * 9.0) * 0.05
	elif _phase == Phase.PAUSE and not _last_resolve_hit:
		wobble = sin(_phase_time * 20.0) * 0.04  # startled when the finger misses
	var body_scale := Vector2(1.0 + wobble, 0.85 + wobble)
	draw_set_transform(center, 0.0, body_scale)
	draw_circle(Vector2.ZERO, KING_RADIUS, COLOR_POTATO)
	draw_circle(Vector2(0, -10), KING_RADIUS * 0.85, COLOR_POTATO_SKIN)
	draw_set_transform(Vector2.ZERO)
	# Crown.
	var crown := PackedVector2Array([
		center + Vector2(-110, -150), center + Vector2(-120, -250), center + Vector2(-50, -200),
		center + Vector2(0, -270), center + Vector2(50, -200), center + Vector2(120, -250),
		center + Vector2(110, -150),
	])
	draw_colored_polygon(crown, COLOR_CROWN)
	# Face, with an extra-large mustache.
	draw_circle(center + Vector2(-70, -40), 22.0, COLOR_INK)
	draw_circle(center + Vector2(70, -40), 22.0, COLOR_INK)
	draw_line(center + Vector2(-120, -90), center + Vector2(-30, -70), COLOR_INK, 8.0)
	draw_line(center + Vector2(120, -90), center + Vector2(30, -70), COLOR_INK, 8.0)
	draw_arc(center + Vector2(0, 40), 60.0, 0.2, PI - 0.2, 24, COLOR_INK, 8.0)
	_draw_arm()


func _draw_arm() -> void:
	# Telegraph: the arm lifts toward the side it will point to during the wind-up,
	# then the finger snaps fully out at the point.
	var reach := 0.0
	var finger := false
	match _phase:
		Phase.WINDUP:
			reach = 120.0 + 120.0 * clampf(_phase_time / WINDUP_SECONDS, 0.0, 1.0)
		Phase.POINT, Phase.PAUSE:
			reach = 420.0
			finger = true
		Phase.DONE:
			reach = 420.0
			finger = true
		_:
			return
	var pointing := _pointing_right()
	var side := 1.0 if pointing else -1.0
	var shoulder := KING_CENTER + Vector2(side * 150.0, ARM_Y - KING_CENTER.y)
	var tip := KING_CENTER + Vector2(side * (KING_RADIUS + reach), ARM_Y - KING_CENTER.y)
	draw_line(shoulder, tip, COLOR_POTATO, 40.0)
	draw_circle(tip, 26.0, COLOR_POTATO_SKIN)
	if finger:
		draw_line(tip, tip + Vector2(side * 60.0, 0), COLOR_POTATO_SKIN, 22.0)
	if _phase == Phase.WINDUP:
		var arrow := "→" if pointing else "←"
		draw_string(JP_FONT, KING_CENTER + Vector2(side * 260.0 - 60.0, -180.0), arrow, HORIZONTAL_ALIGNMENT_CENTER, 120, 110, COLOR_WARN)


func _draw_player() -> void:
	var pos := PLAYER_CENTER
	if _done and not _success:
		pos += Vector2(0.0, -minf(_result_time, 1.0) * 360.0)  # head pops off
	draw_circle(pos, 80.0, COLOR_HEAD)
	var look := 1.0 if _head_right else -1.0
	var facing := "→" if _head_right else "←"
	draw_string(JP_FONT, pos + Vector2(-200, -110), "あなたの顔： " + facing, HORIZONTAL_ALIGNMENT_CENTER, 400, 36, COLOR_INK)
	draw_circle(pos + Vector2(-26 + 20 * look, -18), 12.0, COLOR_INK)
	draw_circle(pos + Vector2(26 + 20 * look, -18), 12.0, COLOR_INK)
	draw_arc(pos + Vector2(0, 20), 24.0, 0.2, PI - 0.2, 16, COLOR_INK, 5.0)


func _draw_rules() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.0, 0.0, 0.0, 0.6))
	var light := Color(1, 1, 1)
	_text("あっち向いてや！", 150, 72, light)
	_text("焼き芋王が指さした方向に 顔が向いていたら ぶつかる！", 250, 32, light)
	_text("「や」は指が伸びる前に言おう（少し遅れてもOK）", 310, 32, light)
	_text("5ラウンド。3回ぶつかったら負け", 370, 32, light)
	_text("まもなく…", 560, 28, Color(1.0, 0.9, 0.5))


func _draw_hud() -> void:
	var round_no := mini(_round + 1, ROUNDS)
	draw_string(JP_FONT, Vector2(40, 60), "ラウンド %d / %d" % [round_no, ROUNDS], HORIZONTAL_ALIGNMENT_LEFT, -1, 36, COLOR_INK)
	var hearts := ""
	for i in MAX_HITS:
		hearts += "♥" if i >= hits else "×"
	draw_string(JP_FONT, Vector2(40, 120), "ライフ " + hearts, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, COLOR_WARN)
	if _phase == Phase.WINDUP:
		_text("指さしの予告！", 690, 36, COLOR_WARN)
	elif _phase == Phase.POINT:
		_text("！！！", 690, 64, COLOR_WARN)
	elif _phase == Phase.PAUSE:
		_text("ぶつかった！" if _last_resolve_hit else "よけた！", 690, 48, COLOR_INK)


func _draw_result() -> void:
	var s := 1.0 + 0.15 * sin(_result_time * 14.0) * exp(-_result_time) + 0.6 * maxf(0.0, 1.0 - _result_time * 2.0)
	var color := Color(0.4, 0.9, 0.4) if _success else Color(1.0, 0.4, 0.3)
	if _success:
		for i in 30:
			var pos := Vector2(
				fmod(i * 97.3 + _result_time * 260.0 * (1 + i % 3), VIEW_SIZE.x),
				fmod(i * 53.1 + _result_time * 180.0, VIEW_SIZE.y))
			draw_circle(pos, 8.0, Color.from_hsv(float(i) / 30.0, 0.8, 1.0))
	else:
		draw_string(JP_FONT, Vector2(300, 400), "ドーン！", HORIZONTAL_ALIGNMENT_CENTER, 400, 80, COLOR_WARN)
	draw_set_transform(Vector2(VIEW_SIZE.x * 0.5, 360.0), 0.0, Vector2(s, s))
	draw_string(JP_FONT, Vector2(-VIEW_SIZE.x * 0.5, 0), _result_text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, 80, color)
	draw_set_transform(Vector2.ZERO)
