# Minigame "寝かしつけ怪獣": a giant baby monster is throwing a tantrum. Calm its rage meter to zero.
# Rage rises by RAGE_RISE per second. Each "しー" (shi, press) lowers it by SHI_DROP, with a
# SHI_COOLDOWN between counted shi, so five quick shi count once.
# Holding "ん" (n) hums and lowers it by HUM_DROP per second while held.
# Each "あ" (a, press) wakes Dad, who rocks the baby for DAD_ROCK_SECONDS (DAD_ROCK_DROP per second).
# Dad cannot push rage below DAD_FLOOR, and naps for DAD_COOLDOWN seconds afterwards.
# Win: rage reaches 0 AND the baby has been both shushed (shi) and hummed to (n, held HUM_MIN_SECONDS).
# A single あ or spammed しー cannot win on its own.
# Lose: rage reaches RAGE_MAX (roar), or PLAY_LIMIT_SECONDS.
# This game listens to sounds only; the jump / big_jump / stop / crouch commands are ignored.
# Flow: rules card (RULES_SECONDS) -> play -> outro (OUTRO_SECONDS) -> finished emitted once.
extends Node2D

signal finished(success: bool)

# Spoken syllables this minigame listens to.
const SOUNDS: Array[StringName] = [&"shi", &"n", &"a"]

enum State { RULES, PLAY, OUTRO, DONE }

const RULES_SECONDS := 2.0
const PLAY_LIMIT_SECONDS := 14.0
const OUTRO_SECONDS := 2.2
const RAGE_START := 50.0
const RAGE_MAX := 100.0
const RAGE_RISE := 6.0
const SHI_DROP := 10.0
const HUM_DROP := 16.0
const DAD_ROCK_DROP := 20.0
const DAD_ROCK_SECONDS := 4.0
const DAD_COOLDOWN := 6.0
const DAD_FLOOR := 10.0
const SHI_COOLDOWN := 0.6
const HUM_MIN_SECONDS := 0.5
const EPS := 0.0001

const VIEW_SIZE := Vector2(1280, 720)
const MONSTER_CENTER := Vector2(560, 390)
const DAD_HOME := Vector2(1110, 560)
const DAD_ROCK_X := 930.0

const JP_FONT: Font = preload("res://fonts/NotoSansJP-Variable.ttf")

const COLOR_WALL := Color(0.25, 0.2, 0.4)
const COLOR_FLOOR := Color(0.4, 0.3, 0.45)
const COLOR_MONSTER := Color(0.55, 0.85, 0.5)
const COLOR_INK := Color(0.1, 0.1, 0.1)
const COLOR_RED := Color(0.9, 0.2, 0.2)
const COLOR_GOLD := Color(1.0, 0.85, 0.3)
const COLOR_DAD := Color(0.5, 0.6, 0.9)
const COLOR_SKIN := Color(1.0, 0.8, 0.65)

var _state: State = State.RULES
var _state_time := 0.0
var _elapsed := 0.0
var _rage := RAGE_START
var _humming := false
var _hum_time := 0.0  # how long the current hum has lasted
var _shi_cd := 0.0  # seconds until the next shi counts
var _shi_used := false
var _hum_used := false
var _rock_left := 0.0  # seconds Dad is still rocking the baby
var _nap_left := 0.0  # seconds until Dad can be woken again
var _success := false
var _result_text := ""
var _emitted := false


func _process(delta: float) -> void:
	advance(delta)


# Rage is shown as a 0..RAGE_MAX meter.
func current_rage() -> float:
	return _rage


func is_dad_rocking() -> bool:
	return _rock_left > 0.0


# This minigame is voice-only through handle_sound; the crouch/jump/turn commands are unused.
func handle_command(_name: StringName, _pressed: bool) -> void:
	pass


func handle_sound(label: StringName, pressed: bool) -> void:
	if _state != State.PLAY or not SOUNDS.has(label):
		return
	if label == &"n":
		if pressed:
			_humming = true
		else:
			_humming = false
			_hum_time = 0.0
	elif pressed and label == &"shi":
		if _shi_cd <= 0.0:
			_rage -= SHI_DROP
			_shi_used = true
			_shi_cd = SHI_COOLDOWN
	elif pressed and label == &"a":
		if _rock_left <= 0.0 and _nap_left <= 0.0:
			_rock_left = DAD_ROCK_SECONDS
	_check_outcome()
	queue_redraw()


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
			_update_rage(delta)
			if _state == State.PLAY and _state_time + EPS >= PLAY_LIMIT_SECONDS:
				_finish(false, "まだ なきやまない…")
		State.OUTRO:
			if _state_time + EPS >= OUTRO_SECONDS:
				_set_state(State.DONE)
				_emit_result()
	queue_redraw()


func _update_rage(delta: float) -> void:
	_rage += RAGE_RISE * delta
	_shi_cd = maxf(0.0, _shi_cd - delta)
	if _humming:
		_rage -= HUM_DROP * delta
		_hum_time += delta
		if _hum_time + EPS >= HUM_MIN_SECONDS:
			_hum_used = true
	if _rock_left > 0.0:
		# Dad eases rage down, but cannot take it below DAD_FLOOR on his own.
		_rage = maxf(_rage - DAD_ROCK_DROP * delta, minf(_rage, DAD_FLOOR))
		_rock_left = maxf(0.0, _rock_left - delta)
		if _rock_left <= 0.0:
			_nap_left = DAD_COOLDOWN
	elif _nap_left > 0.0:
		_nap_left = maxf(0.0, _nap_left - delta)
	_rage = clampf(_rage, 0.0, RAGE_MAX)
	_check_outcome()


func _check_outcome() -> void:
	if _state != State.PLAY:
		return
	if _rage <= EPS and _shi_used and _hum_used:
		_finish(true, "すやすや… ねんねできた！")
	elif _rage >= RAGE_MAX - EPS:
		_finish(false, "ガオーーッ！ 起きちゃった！")


func _finish(success: bool, text: String) -> void:
	if _state != State.PLAY:
		return
	_success = success
	_result_text = text
	_set_state(State.OUTRO)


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


func _pop_text(text: String, y: float, size: int, color: Color) -> void:
	var grow := clampf(_state_time / 0.3, 0.0, 1.0)
	var s := lerpf(0.2, 1.0, 1.0 - pow(1.0 - grow, 3.0)) * (1.0 + 0.06 * sin(_elapsed * 14.0))
	draw_set_transform(Vector2(VIEW_SIZE.x * 0.5, y), 0.0, Vector2(s, s))
	draw_string(JP_FONT, Vector2(-VIEW_SIZE.x * 0.5 + 5.0, 5.0), text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, size, COLOR_INK)
	draw_string(JP_FONT, Vector2(-VIEW_SIZE.x * 0.5, 0.0), text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, size, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), COLOR_WALL)
	if _state == State.RULES:
		_draw_rules()
		return
	draw_rect(Rect2(0.0, 600.0, VIEW_SIZE.x, 120.0), COLOR_FLOOR)

	var angry := clampf(_rage / RAGE_MAX, 0.0, 1.0)
	var awake := _state == State.OUTRO and not _success
	var sleeping := _state == State.OUTRO and _success
	var shake := 0.0
	if _state == State.PLAY:
		shake = sin(_elapsed * 60.0) * angry * 10.0
	if awake:
		shake = sin(_elapsed * 90.0) * 22.0 * clampf(_state_time * 4.0, 0.0, 1.0)
	_draw_monster(MONSTER_CENTER + Vector2(shake, 0.0), angry, sleeping, awake)
	_draw_dad()

	if _state == State.PLAY:
		_draw_rage_meter(angry)
		_text("寝かしつけ怪獣", 60, 44, COLOR_GOLD)
		var dad := "パパ: ねんね中" if _nap_left > 0.0 else ("パパ: ゆらゆら中！" if _rock_left > 0.0 else "パパ: 起こせる")
		draw_string(JP_FONT, Vector2(40, 90), dad, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)
		draw_string(JP_FONT, Vector2(40, 700), "「しー」で なだめる ／ 「ん〜」で ねんね ／ 「あ」で パパを起こす", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
	elif _state == State.OUTRO:
		var col := COLOR_GOLD if _success else Color(1.0, 0.6, 0.6)
		_pop_text(_result_text, 150.0, 60, col)


func _draw_rules() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.1, 0.08, 0.2))
	var light := Color(1, 1, 1)
	_text("寝かしつけ怪獣", 200, 90, COLOR_GOLD)
	_text("赤ちゃん怪獣が ぐずっている！ 「しー」でなだめ、「ん〜」で ねんねさせよう", 300, 28, light)
	_text("「あ」で パパを起こすと、少しの間 パパが ゆらしてくれる", 355, 28, light)
	_text("いかりゲージが MAX になると ガオーッ！", 410, 28, Color(1.0, 0.7, 0.7))


func _draw_rage_meter(angry: float) -> void:
	var x := 290.0
	var w := 700.0
	draw_rect(Rect2(x, 100.0, w, 22.0), Color(0.15, 0.15, 0.25))
	draw_rect(Rect2(x, 100.0, w * angry, 22.0), Color(1.0 - angry * 0.6, 0.4 + angry * 0.1, 0.3))
	draw_rect(Rect2(x, 100.0, w, 22.0), Color.WHITE, false, 2.0)


func _draw_monster(c: Vector2, angry: float, sleeping: bool, awake: bool) -> void:
	var scale_s := 1.0 + (0.15 * angry if not sleeping else 0.0) + (0.1 * sin(_elapsed * 2.0) if sleeping else 0.0)
	draw_set_transform(c, 0.0, Vector2(scale_s, scale_s))
	draw_circle(Vector2.ZERO, 200.0, COLOR_MONSTER)  # huge round body
	draw_rect(Rect2(-120, 120, 240, 60), Color(0.95, 0.95, 0.9))  # diaper
	draw_circle(Vector2(-150, -170), 30.0, Color(0.9, 0.7, 0.4))  # horns (tiny)
	draw_circle(Vector2(150, -170), 30.0, Color(0.9, 0.7, 0.4))
	if sleeping:
		draw_arc(Vector2(-75, -20), 30.0, PI + 0.4, TAU - 0.4, 16, COLOR_INK, 6.0)  # closed eyes
		draw_arc(Vector2(75, -20), 30.0, PI + 0.4, TAU - 0.4, 16, COLOR_INK, 6.0)
		draw_arc(Vector2(0, 60), 26.0, 0.3, PI - 0.3, 14, COLOR_INK, 5.0)  # smile
	else:
		var brow := 12.0 + angry * 40.0
		draw_line(Vector2(-110, -60), Vector2(-40, -60 + brow * 0.6), COLOR_INK, 10.0)
		draw_line(Vector2(110, -60), Vector2(40, -60 + brow * 0.6), COLOR_INK, 10.0)
		draw_circle(Vector2(-75, -20), 28.0, Color.WHITE)
		draw_circle(Vector2(75, -20), 28.0, Color.WHITE)
		draw_circle(Vector2(-75, -20), 12.0, COLOR_INK)
		draw_circle(Vector2(75, -20), 12.0, COLOR_INK)
		if angry > 0.6 or awake:
			draw_circle(Vector2(0, 70), 60.0 + angry * 30.0, COLOR_RED)  # wide roaring mouth
		else:
			draw_arc(Vector2(0, 60), 30.0, 0.3, PI - 0.3, 14, COLOR_INK, 6.0)  # pouty mouth
		if angry > 0.3:
			draw_circle(Vector2(-160, -10), 22.0, Color(0.5, 0.8, 1.0, 0.8))  # tears
			draw_circle(Vector2(160, -10), 22.0, Color(0.5, 0.8, 1.0, 0.8))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if sleeping:
		_text_at("zzz", c + Vector2(180, -200), 48, Color.WHITE)


func _text_at(text: String, pos: Vector2, size: int, color: Color) -> void:
	draw_string(JP_FONT, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _draw_dad() -> void:
	var ratio := 1.0 if is_dad_rocking() else 0.0
	var x := lerpf(DAD_HOME.x, DAD_ROCK_X, ratio)
	var sway := sin(_elapsed * 8.0) * 14.0 * ratio
	var pos := Vector2(x + sway, DAD_HOME.y)
	draw_rect(Rect2(pos.x - 60.0, pos.y - 20.0, 120.0, 80.0), COLOR_DAD)  # body
	draw_circle(pos + Vector2(0, -40), 36.0, COLOR_SKIN)  # head
	if is_dad_rocking():
		draw_circle(pos + Vector2(0, -40), 3.0, COLOR_INK)
		draw_arc(pos + Vector2(0, -22), 12.0, 0.2, PI - 0.2, 12, COLOR_INK, 3.0)  # open-mouth grin
		draw_line(pos + Vector2(-50, 10), pos + Vector2(-90, -10), COLOR_DAD, 14.0)  # arms out
		draw_line(pos + Vector2(50, 10), pos + Vector2(90, -10), COLOR_DAD, 14.0)
	else:
		draw_line(pos + Vector2(-20, -44), pos + Vector2(-6, -40), COLOR_INK, 3.0)  # closed eyes
		draw_line(pos + Vector2(6, -40), pos + Vector2(20, -44), COLOR_INK, 3.0)
		_text_at("zzz", pos + Vector2(20, -90), 30, Color.WHITE)
