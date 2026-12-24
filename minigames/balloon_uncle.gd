# Minigame "膨らむおじさん": each "あ" (jump, press only) pumps air into a giant balloon uncle.
# Say "や" (turn, press only) to stop the pump while he is inside the target size.
# Win: stop inside [TARGET_MIN, TARGET_MAX]. Lose: stop too small (he deflates), stop too big
# (he bursts on the spot), pump past BURST_SIZE (burst), or no stop within PLAY_LIMIT_SECONDS.
# Flow: rules card (RULES_SECONDS) -> play -> outro (OUTRO_SECONDS) -> finished emitted once.
extends Node2D

signal finished(success: bool)

# This minigame only uses the "jump" and "turn" voice commands; it takes no spoken syllables.
const SOUNDS: Array[StringName] = []

enum State { RULES, PLAY, OUTRO, DONE }

const RULES_SECONDS := 2.0
const PLAY_LIMIT_SECONDS := 15.0
const OUTRO_SECONDS := 2.2
const BASE_SIZE := 1.0
const PUMP_SIZE := 0.15
# A classifier flicker can report one あ twice; pumps closer than this are ignored.
const PUMP_DEBOUNCE := 0.3
const TARGET_MIN := 1.95
const TARGET_MAX := 2.3
const BURST_SIZE := 2.45
const EPS := 0.0001

const VIEW_SIZE := Vector2(1280, 720)
const CENTER := Vector2(520, 400)
const GROUND_Y := 650.0
const GAUGE_X := 1160.0
const GAUGE_TOP := 150.0
const GAUGE_BOTTOM := 650.0
const GAUGE_MIN := 0.5
const GAUGE_MAX := 3.0

const JP_FONT: Font = preload("res://fonts/NotoSansJP-Variable.ttf")

const COLOR_SKY := Color(1.0, 0.85, 0.6)
const COLOR_GROUND := Color(0.45, 0.75, 0.35)
const COLOR_INK := Color(0.1, 0.1, 0.1)
const COLOR_BALLOON := Color(1.0, 0.4, 0.5)
const COLOR_SKIN := Color(1.0, 0.8, 0.65)
const COLOR_CHEEK := Color(1.0, 0.55, 0.6, 0.6)
const COLOR_MUSTACHE := Color(0.35, 0.22, 0.1)
const COLOR_ZONE := Color(0.4, 0.9, 0.5, 0.7)

var _state: State = State.RULES
var _state_time := 0.0
var _elapsed := 0.0
var _pumps := 0
var _last_pump := -1000.0  # _state_time of the last counted pump
var _success := false
var _result_text := ""
var _burst := false
var _emitted := false


func _process(delta: float) -> void:
	advance(delta)


# Pumps seen so far scale the balloon: BASE_SIZE + PUMP_SIZE * pumps.
func current_size() -> float:
	return BASE_SIZE + PUMP_SIZE * _pumps


func handle_command(name: StringName, pressed: bool) -> void:
	if _state != State.PLAY or not pressed:
		return
	# Only the "jump" command pumps. Sounds and "big_jump" are other channels and are ignored here.
	if name == &"jump":
		if _state_time - _last_pump >= PUMP_DEBOUNCE - EPS:
			_last_pump = _state_time
			_pumps += 1
			if current_size() >= BURST_SIZE - EPS:
				_finish(false, "パーン！", true)
	elif name == &"turn":
		var s := current_size()
		if s < TARGET_MIN - EPS:
			_finish(false, "ちいさすぎ…", false)
		elif s <= TARGET_MAX + EPS:
			_finish(true, "ドンピシャ！", false)
		else:
			_finish(false, "おおきすぎ！ パーン！", true)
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
			if _state_time + EPS >= PLAY_LIMIT_SECONDS:
				_finish(false, "しぼんでしまった…", false)
		State.OUTRO:
			if _state_time + EPS >= OUTRO_SECONDS:
				_set_state(State.DONE)
				_emit_result()
	queue_redraw()


func _finish(success: bool, text: String, burst: bool) -> void:
	if _state != State.PLAY:
		return
	_success = success
	_result_text = text
	_burst = burst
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


func _gauge_y(v: float) -> float:
	var t := clampf((v - GAUGE_MIN) / (GAUGE_MAX - GAUGE_MIN), 0.0, 1.0)
	return lerpf(GAUGE_BOTTOM, GAUGE_TOP, t)


# Size shown on screen: swells before a burst, floats up on success, shrinks when it deflates.
func _shown_size() -> float:
	if _state != State.OUTRO:
		return current_size()
	if _success:
		return current_size()
	if _burst:
		return current_size() * (1.0 + 0.3 * clampf(_state_time * 8.0, 0.0, 1.0))
	return current_size() * (1.0 - 0.6 * clampf(_state_time * 1.5, 0.0, 1.0))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), COLOR_SKY)
	if _state == State.RULES:
		_draw_rules()
		return
	draw_rect(Rect2(0.0, GROUND_Y, VIEW_SIZE.x, VIEW_SIZE.y - GROUND_Y), COLOR_GROUND)

	var s := _shown_size()
	var lift := 0.0
	if _state == State.OUTRO and _success:
		lift = clampf(_state_time * 0.6, 0.0, 1.0) * 150.0
	var burst_pop := _state == State.OUTRO and _burst
	if burst_pop:
		_draw_burst_pieces()
	if not (burst_pop and _state_time > 0.12):
		_draw_uncle(s, lift)
	_draw_gauge(current_size())

	if _state == State.PLAY:
		_text("膨らむおじさん", 60, 48)
		_text("「あ」で ふくらませる ／ 「や」で とめる", 105, 26)
		var left := ceilf(PLAY_LIMIT_SECONDS - _state_time)
		draw_string(JP_FONT, Vector2(40, 700), "のこり %d びょう" % left, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color.WHITE)
		draw_string(JP_FONT, Vector2(40, 640), "%.2f倍" % current_size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, COLOR_INK)
	elif _state == State.OUTRO:
		var col := Color(0.3, 0.9, 0.4) if _success else Color(0.6, 0.1, 0.1)
		_pop_text(_result_text, 330.0, 76, col)


func _draw_rules() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.35, 0.15, 0.3))
	var light := Color(1, 1, 1)
	_text("膨らむおじさん", 200, 90, Color(1.0, 0.85, 0.3))
	_text("「あ」を いうたびに おじさんが ふくらむ！", 300, 32, light)
	_text("ちょうどいい大きさで「や」！ ふくらみすぎると パーン！", 355, 30, light)


func _draw_uncle(s: float, lift: float) -> void:
	var c := CENTER + Vector2(0, -lift)
	if _state == State.PLAY and s >= TARGET_MIN and s <= TARGET_MAX:
		c.x += sin(_elapsed * 40.0) * 8.0  # trembles inside the target size
	draw_line(c + Vector2(0, 100.0 * s), Vector2(c.x, GROUND_Y), COLOR_INK, 3.0)  # string
	for side in [-1.0, 1.0]:
		draw_line(c + Vector2(90.0 * side * s, 30.0 * s), c + Vector2(170.0 * side * s, -10.0 * s), COLOR_SKIN, 12.0)
		draw_circle(c + Vector2(170.0 * side * s, -10.0 * s), 16.0, COLOR_SKIN)  # waving hands

	draw_set_transform(c, 0.0, Vector2(s * 0.95, s))
	draw_circle(Vector2.ZERO, 100.0, COLOR_BALLOON)
	draw_circle(Vector2(-35, -25), 14.0, Color.WHITE)
	draw_circle(Vector2(35, -25), 14.0, Color.WHITE)
	draw_circle(Vector2(-33, -25), 6.0, COLOR_INK)
	draw_circle(Vector2(37, -25), 6.0, COLOR_INK)
	draw_line(Vector2(-55, -52), Vector2(-18, -44), COLOR_INK, 6.0)
	draw_line(Vector2(55, -52), Vector2(18, -44), COLOR_INK, 6.0)
	draw_circle(Vector2(-65, 25), 12.0, COLOR_CHEEK)
	draw_circle(Vector2(65, 25), 12.0, COLOR_CHEEK)
	# Handlebar mustache drawn as thick strokes (self-intersecting polygons fail to triangulate).
	for side in [-1.0, 1.0]:
		draw_line(Vector2(0, 15), Vector2(70.0 * side, 6), COLOR_MUSTACHE, 18.0)
		draw_line(Vector2(70.0 * side, 6), Vector2(100.0 * side, -25), COLOR_MUSTACHE, 12.0)
	draw_circle(Vector2(0, 52), 20.0, COLOR_INK)  # "お!" mouth
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_burst_pieces() -> void:
	var c := CENTER
	var t := _state_time
	for i in 16:
		var angle := i * TAU / 16.0 + i * 0.37
		var dist := t * 500.0 * (0.6 + 0.4 * fmod(i * 0.618, 1.0))
		draw_circle(c + Vector2.from_angle(angle) * dist, 14.0, Color.from_hsv(fmod(i * 0.0625, 1.0), 0.7, 1.0))


func _draw_gauge(size_now: float) -> void:
	draw_rect(Rect2(GAUGE_X - 14.0, GAUGE_TOP, 28.0, GAUGE_BOTTOM - GAUGE_TOP), Color(0.25, 0.25, 0.35))
	var band_top := _gauge_y(TARGET_MAX)
	var band_bottom := _gauge_y(TARGET_MIN)
	draw_rect(Rect2(GAUGE_X - 14.0, band_top, 28.0, band_bottom - band_top), COLOR_ZONE)
	var burst_y := _gauge_y(BURST_SIZE)
	draw_line(Vector2(GAUGE_X - 30.0, burst_y), Vector2(GAUGE_X + 30.0, burst_y), Color(1.0, 0.3, 0.3), 4.0)
	draw_circle(Vector2(GAUGE_X, _gauge_y(size_now)), 12.0, Color.WHITE)
