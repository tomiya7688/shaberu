# Minigame "真顔でおー": hold crouch ("お") and release as close as possible to 3.0 s.
# Success if the release is within 0.5 s of the target. Times out (fail) 8 s after start,
# or 8 s after the press if the player has pressed.
extends Node2D

signal finished(success: bool)

const SOUNDS: Array[StringName] = []  # this game only uses the commands (crouch)

const TARGET_SECONDS := 3.0
const TOLERANCE_SECONDS := 0.5
const TIMEOUT_SECONDS := 8.0
const VIEW_SIZE := Vector2(1280, 720)
const BAR_ORIGIN := Vector2(240, 600)
const BAR_WIDTH := 800.0
const BAR_HEIGHT := 30.0

const JP_FONT: Font = preload("res://fonts/NotoSansJP-Variable.ttf")

const COLOR_BG := Color(0.1, 0.12, 0.2)
const COLOR_INK := Color(0.1, 0.1, 0.1)
const COLOR_FACE := Color(1.0, 0.85, 0.3)
const COLOR_ZONE := Color(0.4, 0.9, 0.5, 0.6)
const COLOR_MARKER := Color(1.0, 0.4, 0.4)

var _elapsed: float = 0.0
var _press_time: float = -1.0  # elapsed time when crouch was pressed; -1 = not pressed
var _done: bool = false
var _success: bool = false
var _result_text: String = ""


func handle_command(name: StringName, pressed: bool) -> void:
	if _done or name != &"crouch":
		return
	if pressed:
		if _press_time < 0.0:
			_press_time = _elapsed
			queue_redraw()
	elif _press_time >= 0.0:
		var held := _elapsed - _press_time
		var ok := absf(held - TARGET_SECONDS) <= TOLERANCE_SECONDS
		var verdict := "ばっちり！" if ok else "おしい！"
		_finish(ok, "%s %.2f秒" % [verdict, held])


# Sound labels (a i u e o ya yu yo n shi) are not used by this game.
func handle_sound(_label: StringName, _pressed: bool) -> void:
	pass


func _process(delta: float) -> void:
	advance(delta)


# Before the first press the 8 s limit counts from the start; after it, from the press.
func advance(delta: float) -> void:
	if _done:
		return
	_elapsed += delta
	var limit_start := 0.0 if _press_time < 0.0 else _press_time
	if _elapsed - limit_start >= TIMEOUT_SECONDS:
		_finish(false, "じかんぎれ…")
	else:
		queue_redraw()


func _finish(success: bool, text: String) -> void:
	_done = true
	_success = success
	_result_text = text
	queue_redraw()
	finished.emit(success)


func _current_hold() -> float:
	return 0.0 if _press_time < 0.0 else _elapsed - _press_time


func _text(text: String, y: float, size: int, color: Color = COLOR_INK) -> void:
	draw_string(JP_FONT, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, VIEW_SIZE.x, size, color)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), COLOR_BG)
	var light := Color(1, 1, 1)
	_text("真顔でおー", 90, 56, light)
	_text("「お」（しゃがみ）を押し続けて、3秒でパッと離そう！", 150, 28, light)

	# Silly, expressionless face ("真顔") with a round "お" mouth.
	var face := Vector2(640, 380)
	draw_circle(face, 150, COLOR_FACE)
	draw_line(face + Vector2(-95, -70), face + Vector2(-35, -70), COLOR_INK, 8)  # flat brows
	draw_line(face + Vector2(35, -70), face + Vector2(95, -70), COLOR_INK, 8)
	draw_circle(face + Vector2(-65, -20), 20, COLOR_INK)  # eyes
	draw_circle(face + Vector2(65, -20), 20, COLOR_INK)
	draw_circle(face + Vector2(0, 80), 20.0, COLOR_INK)  # "お" mouth: round O
	draw_circle(face + Vector2(0, 80), 9.0, Color(0.6, 0.1, 0.2))
	if _press_time >= 0.0 and not _done:
		draw_circle(face + Vector2(-150, -120), 14, Color(0.5, 0.8, 1.0))  # sweat drop

	# Hold gauge: 0 .. TIMEOUT_SECONDS, green zone around the target.
	var x_of := func(sec: float) -> float: return BAR_ORIGIN.x + BAR_WIDTH * clampf(sec / TIMEOUT_SECONDS, 0.0, 1.0)
	draw_rect(Rect2(BAR_ORIGIN, Vector2(BAR_WIDTH, BAR_HEIGHT)), Color(0.25, 0.25, 0.35))
	var zone_l: float = x_of.call(TARGET_SECONDS - TOLERANCE_SECONDS)
	var zone_r: float = x_of.call(TARGET_SECONDS + TOLERANCE_SECONDS)
	draw_rect(Rect2(zone_l, BAR_ORIGIN.y, zone_r - zone_l, BAR_HEIGHT), COLOR_ZONE)
	var marker_x: float = x_of.call(_current_hold())
	draw_rect(Rect2(marker_x - 3.0, BAR_ORIGIN.y - 8.0, 6.0, BAR_HEIGHT + 16.0), COLOR_MARKER)

	if _done:
		var color := Color(0.6, 1.0, 0.6) if _success else Color(1.0, 0.6, 0.6)
		_text(_result_text, 520, 44, color)
	elif _press_time < 0.0:
		_text("「お」で スタート！", 520, 36, light)
