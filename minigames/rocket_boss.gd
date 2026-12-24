# Minigame "社長ロケット": hold crouch ("う") to charge the rocket, release to launch the company
# president. Hold seconds map to floors: floor = 1 + round(held * FLOORS_PER_SECOND).
# Win: landing floor within FLOOR_TOLERANCE of the target floor.
# Lose: overshoot (crashes through the roof), undershoot (falls back down), overheat (held
# MAX_CHARGE_SECONDS), or no press within PLAY_LIMIT_SECONDS.
# Flow: rules card (RULES_SECONDS) -> play -> flight (launch only) -> outro -> finished emitted once.
extends Node2D

signal finished(success: bool)

# This minigame only uses the "crouch" voice command; it takes no spoken syllables.
const SOUNDS: Array[StringName] = []

enum State { RULES, PLAY, FLY, OUTRO, DONE }

const RULES_SECONDS := 2.0
const PLAY_LIMIT_SECONDS := 12.0
const MAX_CHARGE_SECONDS := 5.0
# Voice latency plus release lag: a release heard ~0.35 s after the player let go.
# Landing uses the hold minus this, so releasing when the readout shows the target lands on it.
const RELEASE_LAG_SECONDS := 0.35
const FLIGHT_SECONDS := 1.0
const OUTRO_SECONDS := 2.0
const FLOORS_PER_SECOND := 5.0
const TARGET_FLOOR_MIN := 6
const TARGET_FLOOR_MAX := 22
const FLOOR_TOLERANCE := 1
const TOTAL_FLOORS := 30
const EPS := 0.0001

const VIEW_SIZE := Vector2(1280, 720)
const PAD_X := 300.0
const GROUND_Y := 650.0
const FLOOR_HEIGHT := 14.0
const TOWER_LEFT := 660.0
const TOWER_RIGHT := 1060.0

const JP_FONT: Font = preload("res://fonts/NotoSansJP-Variable.ttf")

const COLOR_SKY := Color(0.55, 0.8, 1.0)
const COLOR_GROUND := Color(0.35, 0.6, 0.3)
const COLOR_PAD := Color(0.4, 0.4, 0.45)
const COLOR_TOWER := Color(0.45, 0.48, 0.58)
const COLOR_WINDOW := Color(0.85, 0.95, 1.0)
const COLOR_TARGET := Color(1.0, 0.85, 0.2)
const COLOR_OK := Color(0.5, 1.0, 0.5)
const COLOR_INK := Color(0.1, 0.1, 0.1)
const COLOR_SUIT := Color(0.15, 0.2, 0.45)
const COLOR_SKIN := Color(1.0, 0.8, 0.65)
const COLOR_HAIR := Color(0.85, 0.85, 0.9)
const COLOR_ROCKET := Color(0.9, 0.9, 0.95)
const COLOR_FLAME := Color(1.0, 0.5, 0.1)
const COLOR_RED := Color(0.9, 0.2, 0.2)

var target_floor: int
var _state: State = State.RULES
var _state_time := 0.0
var _elapsed := 0.0
var _press_time := -1.0  # _state_time when crouch was pressed during PLAY; -1 = not pressed
var _landing_floor := 0
var _launched := false
var _success := false
var _result_text := ""
var _has_boom := false
var _boom_pos := Vector2.ZERO
var _emitted := false


func _init() -> void:
	target_floor = randi_range(TARGET_FLOOR_MIN, TARGET_FLOOR_MAX)


static func floor_for_hold(seconds: float) -> int:
	return clampi(1 + roundi(seconds * FLOORS_PER_SECOND), 1, TOTAL_FLOORS)


static func hold_for_floor(floor_no: int) -> float:
	return float(floor_no - 1) / FLOORS_PER_SECOND


func _process(delta: float) -> void:
	advance(delta)


# Countdown shown on screen: overheat while charging, time-out while waiting for a press.
func status_text() -> String:
	if _state != State.PLAY:
		return ""
	if _press_time >= 0.0:
		return "オーバーヒートまで %.1f 秒" % maxf(0.0, MAX_CHARGE_SECONDS - (_state_time - _press_time))
	return "じかんぎれまで %.1f 秒" % maxf(0.0, PLAY_LIMIT_SECONDS - _state_time)


func handle_command(name: StringName, pressed: bool) -> void:
	if name != &"crouch" or _state != State.PLAY:
		return
	if pressed:
		if _press_time < 0.0:
			_press_time = _state_time
	elif _press_time >= 0.0:
		_launch(_state_time - _press_time)
	queue_redraw()


# Sounds are not used by this minigame.
func handle_sound(_label: StringName, _pressed: bool) -> void:
	pass


func advance(delta: float) -> void:
	if _state == State.DONE:
		return
	_elapsed += delta
	_state_time += delta
	match _state:
		State.RULES:
			if _state_time + EPS >= RULES_SECONDS:
				_set_state(State.PLAY)
		State.PLAY:
			if _press_time >= 0.0 and _state_time - _press_time + EPS >= MAX_CHARGE_SECONDS:
				_has_boom = true
				_boom_pos = Vector2(PAD_X, GROUND_Y - 50.0)
				_finish(false, "オーバーヒート！ ドカーン！", false)
			elif _press_time < 0.0 and _state_time + EPS >= PLAY_LIMIT_SECONDS:
				_finish(false, "ロケットは ねむったまま…", false)
		State.FLY:
			if _state_time + EPS >= FLIGHT_SECONDS:
				_set_state(State.OUTRO)
		State.OUTRO:
			if _state_time + EPS >= OUTRO_SECONDS:
				_set_state(State.DONE)
				_emit_result()
	queue_redraw()


func _launch(held: float) -> void:
	_landing_floor = floor_for_hold(maxf(0.0, held - RELEASE_LAG_SECONDS))
	var diff := _landing_floor - target_floor
	if absi(diff) <= FLOOR_TOLERANCE:
		_finish(true, "ちゃくりく せいこう！", true)
	elif diff > 0:
		_has_boom = true
		_boom_pos = Vector2(PAD_X, _apex_y())
		_finish(false, "やりすぎ！ てんじょうを つきやぶった！", true)
	else:
		_finish(false, "たりない！ まっさかさま！", true)


func _finish(success: bool, text: String, launched: bool) -> void:
	if _state != State.PLAY:
		return
	_success = success
	_result_text = text
	_launched = launched
	_set_state(State.FLY if launched else State.OUTRO)


func _set_state(s: State) -> void:
	_state = s
	_state_time = 0.0


func _emit_result() -> void:
	if _emitted:
		return
	_emitted = true
	finished.emit(_success)


# ---- drawing -------------------------------------------------------------

func _text(text: String, y: float, size: int, color: Color = COLOR_INK) -> void:
	draw_string(JP_FONT, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, size, color)


# Big result text that pops in with overshoot and a wobble, with a drop shadow.
func _pop_text(text: String, y: float, size: int, color: Color) -> void:
	var grow := clampf(_state_time / 0.3, 0.0, 1.0)
	var s := lerpf(0.2, 1.0, 1.0 - pow(1.0 - grow, 3.0)) * (1.0 + 0.06 * sin(_elapsed * 14.0))
	draw_set_transform(Vector2(VIEW_SIZE.x * 0.5, y), 0.0, Vector2(s, s))
	draw_string(JP_FONT, Vector2(-VIEW_SIZE.x * 0.5 + 5.0, 5.0), text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, size, COLOR_INK)
	draw_string(JP_FONT, Vector2(-VIEW_SIZE.x * 0.5, 0.0), text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, size, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _floor_y(f: int) -> float:
	return GROUND_Y - f * FLOOR_HEIGHT


func _apex_y() -> float:
	if _landing_floor > target_floor + FLOOR_TOLERANCE:
		return _floor_y(TOTAL_FLOORS) - 40.0  # crashes through the roof
	return _floor_y(_landing_floor)


func _rocket_y() -> float:
	var rest := GROUND_Y - 50.0
	if _state == State.FLY:
		var t := clampf(_state_time / FLIGHT_SECONDS, 0.0, 1.0)
		return lerpf(rest, _apex_y(), 1.0 - pow(1.0 - t, 3.0))
	if _state == State.OUTRO and _launched:
		if _landing_floor < target_floor - FLOOR_TOLERANCE:
			return lerpf(_apex_y(), rest, clampf(_state_time * 2.5, 0.0, 1.0))  # falls back down
		return _apex_y()
	return rest


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), COLOR_SKY)
	if _state == State.RULES:
		_draw_rules()
		return
	_draw_tower()
	draw_rect(Rect2(0.0, GROUND_Y, VIEW_SIZE.x, VIEW_SIZE.y - GROUND_Y), COLOR_GROUND)
	draw_rect(Rect2(PAD_X - 70.0, GROUND_Y - 10.0, 140.0, 14.0), COLOR_PAD)

	var pos := Vector2(PAD_X, _rocket_y())
	var flame := 0.0
	var happy := _state == State.OUTRO and _success
	var squash := 0.0
	if _state == State.PLAY and _press_time >= 0.0:
		var held := _state_time - _press_time
		pos.x += sin(_elapsed * 60.0) * held * 3.0  # shakes harder the longer it is charged
		flame = 0.3 + held / MAX_CHARGE_SECONDS
		_draw_floor_line(floor_for_hold(held), "いま %d階" % floor_for_hold(held))
	elif _state == State.FLY:
		flame = 1.0
	elif _state == State.OUTRO and _launched and _landing_floor < target_floor - FLOOR_TOLERANCE:
		squash = clampf((_state_time - 0.4) * 4.0, 0.0, 1.0) * 0.5
	if _state == State.OUTRO and _has_boom:
		_draw_starburst(_boom_pos, clampf(_state_time * 400.0, 40.0, 160.0))
	if _state == State.OUTRO and _success:
		_draw_confetti()
	if not (_state == State.OUTRO and _has_boom and _state_time > 0.2):
		_draw_rocket_and_president(pos, flame, happy, squash)

	if _state == State.PLAY:
		_text("目標 %d階" % target_floor, 62, 52, COLOR_TARGET)
		_text("「お」を おして ためる → はなして 発射！", 705, 26, Color.WHITE)
		_text(status_text(), 115, 30, Color(0.6, 0.05, 0.05))
	elif _state == State.FLY:
		_text("発射！", 62, 52, COLOR_TARGET)
	elif _state == State.OUTRO:
		var col := COLOR_OK if _success else Color(1.0, 0.6, 0.6)
		_pop_text(_result_text, 150.0, 64, col)


func _draw_rules() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.12, 0.1, 0.25))
	var light := Color(1, 1, 1)
	_text("社長ロケット", 200, 90, Color(1.0, 0.85, 0.3))
	_text("「お」を おしつづけて ロケットに ちからを ためよう！", 300, 32, light)
	_text("はなすと 社長が 発射！ 目標の階で ピタッと止めよう", 355, 30, light)
	_text("目標は %d階！" % target_floor, 450, 64, COLOR_TARGET)


func _draw_tower() -> void:
	var top := _floor_y(TOTAL_FLOORS) - 10.0
	draw_rect(Rect2(TOWER_LEFT, top, TOWER_RIGHT - TOWER_LEFT, GROUND_Y - top), COLOR_TOWER)
	for f in range(1, TOTAL_FLOORS + 1):
		var y := _floor_y(f)
		if f == target_floor:
			var glow := Color(COLOR_TARGET, 0.4 + 0.3 * sin(_elapsed * 8.0))
			if _state == State.OUTRO and _success:
				glow = Color(COLOR_OK, 0.8)
			draw_rect(Rect2(TOWER_LEFT, y - FLOOR_HEIGHT, TOWER_RIGHT - TOWER_LEFT, FLOOR_HEIGHT), glow)
			draw_string(JP_FONT, Vector2(TOWER_RIGHT + 12.0, y + 6.0), "目標 %d階" % f, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, COLOR_TARGET)
		for i in 3:
			draw_rect(Rect2(TOWER_LEFT + 30.0 + i * 110.0, y - 10.0, 60.0, 8.0), COLOR_WINDOW)
	for f in range(5, TOTAL_FLOORS + 1, 5):
		draw_string(JP_FONT, Vector2(TOWER_LEFT - 50.0, _floor_y(f) + 6.0), str(f), HORIZONTAL_ALIGNMENT_RIGHT, 40, 20, Color.WHITE)


func _draw_floor_line(f: int, label: String) -> void:
	var y := _floor_y(f)
	draw_line(Vector2(PAD_X + 80.0, y), Vector2(TOWER_LEFT, y), Color(1, 1, 1, 0.8), 3.0)
	draw_string(JP_FONT, Vector2(PAD_X + 90.0, y - 8.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color.WHITE)


func _draw_rocket_and_president(pos: Vector2, flame: float, happy: bool, squash: float) -> void:
	draw_set_transform(pos, 0.0, Vector2(1.0 + squash * 0.25, 1.0 - squash * 0.4))
	if flame > 0.0:
		var len := 80.0 * flame * (0.8 + 0.2 * sin(_elapsed * 40.0))
		draw_colored_polygon(PackedVector2Array([Vector2(-24, 62), Vector2(24, 62), Vector2(0, 62 + len)]), COLOR_FLAME)
	# Capsule rocket with fins; the president pokes out of the top.
	draw_rect(Rect2(-55, -50, 110, 120), COLOR_ROCKET)
	draw_circle(Vector2(0, -50), 55, COLOR_ROCKET)
	draw_colored_polygon(PackedVector2Array([Vector2(-55, 20), Vector2(-95, 80), Vector2(-55, 70)]), COLOR_RED)
	draw_colored_polygon(PackedVector2Array([Vector2(55, 20), Vector2(95, 80), Vector2(55, 70)]), COLOR_RED)
	draw_rect(Rect2(-40, -10, 80, 14), COLOR_WINDOW)
	# President.
	draw_colored_polygon(PackedVector2Array([Vector2(-30, -72), Vector2(-18, -104), Vector2(0, -80), Vector2(18, -106), Vector2(30, -72)]), COLOR_HAIR)
	draw_circle(Vector2(0, -62), 30, COLOR_SKIN)
	draw_rect(Rect2(-36, -36, 72, 62), COLOR_SUIT)
	draw_colored_polygon(PackedVector2Array([Vector2(0, -30), Vector2(9, -20), Vector2(0, 10), Vector2(-9, -20)]), COLOR_RED)
	draw_circle(Vector2(-11, -66), 4.0, COLOR_INK)
	draw_circle(Vector2(11, -66), 4.0, COLOR_INK)
	if happy:
		draw_arc(Vector2(0, -54), 12.0, 0.2, PI - 0.2, 12, COLOR_INK, 3.0)
		draw_line(Vector2(-36, -24), Vector2(-70, -72), COLOR_SUIT, 12.0)
		draw_line(Vector2(36, -24), Vector2(70, -72), COLOR_SUIT, 12.0)
		draw_circle(Vector2(-70, -72), 10.0, COLOR_SKIN)
		draw_circle(Vector2(70, -72), 10.0, COLOR_SKIN)
	else:
		draw_circle(Vector2(0, -50), 7.0, COLOR_INK)  # surprised "O" mouth
		draw_line(Vector2(-36, -24), Vector2(-80, -40), COLOR_SUIT, 12.0)
		draw_line(Vector2(36, -24), Vector2(80, -40), COLOR_SUIT, 12.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_starburst(center: Vector2, radius: float) -> void:
	for i in 12:
		var dir := Vector2.from_angle(i * TAU / 12.0)
		draw_line(center, center + dir * radius, Color(1.0, 0.6 + 0.4 * sin(i), 0.1), 8.0)


func _draw_confetti() -> void:
	for i in 40:
		var x := fmod(i * 97.3, VIEW_SIZE.x)
		var y := fmod(i * 53.7 + _elapsed * 180.0, VIEW_SIZE.y)
		draw_circle(Vector2(x, y), 7.0, Color.from_hsv(fmod(i * 0.1372, 1.0), 0.6, 1.0))
