# Minigame "お祭り神輿": a rhythm chant. Say "あ"・"お"・"い" in that repeating order, one per beat,
# to shout "わっしょい" and carry the mikoshi forward.
# Beat k is at BEAT_SECONDS * (k + 1) into play; a sound counts only within WINDOW_SECONDS of it.
# Sounds away from a beat are ignored. A wrong sound on a beat, or a beat with no sound, is a miss.
# Win: TARGET_HITS hits. Lose: MAX_MISSES misses (the mikoshi tips over) or PLAY_LIMIT_SECONDS.
# Flow: rules card (RULES_SECONDS) -> play -> outro (OUTRO_SECONDS) -> finished emitted once.
extends Node2D

signal finished(success: bool)

# Spoken syllables this minigame listens to. The chant order is PATTERN below.
const SOUNDS: Array[StringName] = [&"a", &"o", &"i"]
const PATTERN: Array[StringName] = [&"a", &"o", &"i"]

enum State { RULES, PLAY, OUTRO, DONE }

const RULES_SECONDS := 2.0
const PLAY_LIMIT_SECONDS := 10.0
const OUTRO_SECONDS := 2.2
const BEAT_SECONDS := 0.9
const WINDOW_SECONDS := 0.35
## VoiceInput holds a lone い back until the ya window after it has passed, so it arrives 240-420 ms after
## it was said (tests/test_mikoshi_festival.gd checks this). い is judged by when it was said, so its arrival
## is shifted back by the mid-point. Only い is shifted; the other sounds are judged on arrival.
const I_LATENCY := 0.33
const TARGET_HITS := 9
const MAX_MISSES := 4
const EPS := 0.0001

const VIEW_SIZE := Vector2(1280, 720)
const ROAD_Y := 600.0
const MIKOSHI_BASE := Vector2(250, 470)

const JP_FONT: Font = preload("res://fonts/NotoSansJP-Variable.ttf")

const COLOR_NIGHT := Color(0.12, 0.1, 0.28)
const COLOR_ROAD := Color(0.55, 0.42, 0.3)
const COLOR_GOLD := Color(1.0, 0.8, 0.2)
const COLOR_RED := Color(0.9, 0.2, 0.2)
const COLOR_INK := Color(0.1, 0.1, 0.1)
const COLOR_OK := Color(0.5, 1.0, 0.5)

var _state: State = State.RULES
var _state_time := 0.0
var _elapsed := 0.0
var _cur := 0  # index of the beat whose window is open or next to resolve
var _hits := 0
var _misses := 0
var _miss_flash := 0.0  # seconds of wobble left after a miss
var _success := false
var _result_text := ""
var _emitted := false


func _process(delta: float) -> void:
	advance(delta)


static func beat_time(k: int) -> float:
	return BEAT_SECONDS * (k + 1)


static func expected_sound(k: int) -> StringName:
	return PATTERN[k % PATTERN.size()]


# This minigame is voice-only through handle_sound; the crouch/jump/turn commands are unused.
func handle_command(_name: StringName, _pressed: bool) -> void:
	pass


## When a sound was said, as far as judging goes: い is judged I_LATENCY earlier than it arrives.
static func judged_time(label: StringName, arrival: float) -> float:
	return arrival - I_LATENCY if label == &"i" else arrival


## Beat k's window closes this long after its beat (い can arrive late, so its window closes later).
static func window_end(k: int) -> float:
	return beat_time(k) + WINDOW_SECONDS + (I_LATENCY if expected_sound(k) == &"i" else 0.0)


func handle_sound(label: StringName, pressed: bool) -> void:
	if _state != State.PLAY or not pressed or not SOUNDS.has(label):
		return
	var t := judged_time(label, _state_time)
	# A sound past the current beat's standard window cannot be for that beat any more: it is a miss, and
	# the sound is judged against the next beat. (Ones within an い beat's extended window are still judged here.)
	while _state == State.PLAY and t > beat_time(_cur) + WINDOW_SECONDS + EPS:
		_register_miss()
		_cur += 1
	if _state != State.PLAY:
		return
	# Sounds away from the beat are ignored, so stray speech does not cost a miss.
	if absf(t - beat_time(_cur)) > WINDOW_SECONDS:
		return
	if label == expected_sound(_cur):
		_hits += 1
	else:
		_register_miss()
	_cur += 1
	if _state == State.PLAY and _hits >= TARGET_HITS:
		_finish(true, "わっしょい！ 大成功！")
	queue_redraw()


func advance(delta: float) -> void:
	if _state == State.DONE:
		return
	_elapsed += delta
	_state_time += delta
	_miss_flash = maxf(0.0, _miss_flash - delta)
	match _state:
		State.RULES:
			if _state_time + EPS >= RULES_SECONDS:
				_set_state(State.PLAY)
		State.PLAY:
			# Beats whose window has passed without a matching sound are misses.
			while _state == State.PLAY and _state_time > window_end(_cur) + EPS:
				_register_miss()
				_cur += 1
			if _state == State.PLAY and _state_time + EPS >= PLAY_LIMIT_SECONDS:
				_finish(false, "まつりは おわってしまった…")
		State.OUTRO:
			if _state_time + EPS >= OUTRO_SECONDS:
				_set_state(State.DONE)
				_emit_result()
	queue_redraw()


func _register_miss() -> void:
	_misses += 1
	_miss_flash = 0.4
	if _misses >= MAX_MISSES:
		_finish(false, "ドテーン！ みこしが ひっくりかえった！")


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


static func _kana(sound: StringName) -> String:
	match sound:
		&"a":
			return "あ"
		&"o":
			return "お"
		&"i":
			return "い"
	return "？"


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), COLOR_NIGHT)
	if _state == State.RULES:
		_draw_rules()
		return
	_draw_lanterns()
	draw_rect(Rect2(0.0, ROAD_Y, VIEW_SIZE.x, VIEW_SIZE.y - ROAD_Y), COLOR_ROAD)
	_draw_crowd()
	_draw_mikoshi()
	if _state == State.PLAY:
		_draw_beat_hud()
	elif _state == State.OUTRO:
		if _success:
			_draw_confetti()
		var col := COLOR_OK if _success else Color(1.0, 0.6, 0.6)
		_pop_text(_result_text, 200.0, 60, col)


func _draw_rules() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.3, 0.08, 0.1))
	var light := Color(1, 1, 1)
	_text("お祭り神輿", 200, 90, COLOR_GOLD)
	_text("ビートに合わせて「あ」「お」「い」！ わっしょいと 声を出そう", 300, 30, light)
	_text("くりかえし順番に。ずれたり 間違えたりすると 神輿が かたむく", 355, 28, light)


func _draw_lanterns() -> void:
	var colors := [Color(1, 0.4, 0.3), Color(1, 0.8, 0.2), Color(0.4, 0.9, 1.0)]
	for i in 9:
		var x := 80.0 + i * 140.0
		var sway := sin(_elapsed * 2.0 + i) * 12.0
		# Hung between the HUD lines and the mikoshi roof, so they never cover text.
		draw_line(Vector2(x, 0), Vector2(x + sway, 150), COLOR_INK, 3.0)
		draw_circle(Vector2(x + sway, 175), 26.0, colors[i % 3])


func _draw_crowd() -> void:
	var cheer := 1.0 + 0.4 * float(_hits) / float(TARGET_HITS)
	for i in 14:
		var x := 40.0 + i * 92.0
		var bob := sin(_elapsed * 9.0 + i * 1.7) * 10.0 * cheer
		draw_circle(Vector2(x, 560.0 + bob), 26.0, Color.from_hsv(fmod(i * 0.21, 1.0), 0.5, 0.9))
		draw_rect(Rect2(x - 20.0, 586.0 + bob, 40.0, 40.0), Color(0.2, 0.15, 0.3))


func _draw_mikoshi() -> void:
	var progress := float(_hits) / float(TARGET_HITS)
	var base := MIKOSHI_BASE + Vector2(progress * 700.0, 0.0)
	var tilt := 0.0
	if _state == State.PLAY:
		tilt = sin(_elapsed * 30.0) * 0.12 * (_miss_flash / 0.4)
	elif _state == State.OUTRO and not _success:
		tilt = clampf(_state_time * 3.0, 0.0, 1.0) * 1.1
	var lift := 0.0
	if _state == State.OUTRO and _success:
		lift = absf(sin(_state_time * 6.0)) * 60.0
	draw_set_transform(base + Vector2(0, -lift), tilt, Vector2.ONE)
	draw_rect(Rect2(-130, -40, 260, 40), COLOR_RED)  # base
	draw_rect(Rect2(-100, -150, 200, 110), COLOR_GOLD)  # box
	draw_colored_polygon(PackedVector2Array([Vector2(-160, -150), Vector2(0, -215), Vector2(160, -150)]), COLOR_RED)  # roof
	draw_rect(Rect2(-120, -40, 240, 10), COLOR_INK)  # poles
	draw_circle(Vector2(0, -95), 26.0, Color(0.3, 0.2, 0.1))  # face in the box
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_beat_hud() -> void:
	_text("わっしょい！  %d / %d" % [_hits, TARGET_HITS], 60, 48, COLOR_GOLD)
	var next := expected_sound(_cur)
	_text("つぎは「%s」" % _kana(next), 120, 40, Color.WHITE)
	# Beat ring shrinks onto the beat; say the syllable when it meets the bold circle.
	var until_beat := beat_time(_cur) - _state_time
	var ring := 40.0 + 120.0 * clampf(until_beat / BEAT_SECONDS, 0.0, 1.0)
	draw_arc(Vector2(640, 330), ring, 0.0, TAU, 48, Color(1, 1, 1, 0.8), 4.0)
	draw_circle(Vector2(640, 330), 36.0, Color(1, 0.8, 0.2, 0.9))
	draw_string(JP_FONT, Vector2(590, 344), _kana(next), HORIZONTAL_ALIGNMENT_CENTER, 100, 40, COLOR_INK)
	# Progress bar.
	draw_rect(Rect2(250, 660, 780, 20), Color(0.2, 0.2, 0.35))
	draw_rect(Rect2(250, 660, 780.0 * float(_hits) / float(TARGET_HITS), 20), COLOR_OK)
	draw_string(JP_FONT, Vector2(40, 700), "ミス %d / %d" % [_misses, MAX_MISSES], HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color.WHITE)


func _draw_confetti() -> void:
	for i in 40:
		var x := fmod(i * 97.3, VIEW_SIZE.x)
		var y := fmod(i * 53.7 + _elapsed * 180.0, VIEW_SIZE.y)
		draw_circle(Vector2(x, y), 7.0, Color.from_hsv(fmod(i * 0.1372, 1.0), 0.6, 1.0))
