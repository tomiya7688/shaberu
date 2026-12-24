class_name Stage
extends Node2D
## One playable stage: a pit (jump), a low ceiling (crouch), and a dead-end wall left of the spawn.
## The key sits in that dead end, so the goal needs a turn back to fetch it.
## Builds a StaticBody2D per SOLIDS rect. Positions passed to check() are the actor's FEET.

signal cleared
signal fell
signal key_taken

const GROUND_Y := 520.0
const KILL_Y := 900.0
## Feet positions (the actor's origin is at its feet).
const SPAWN := Vector2(100, 500)
const KEY_AREA := Rect2(-150, 440, 60, 80)
const GOAL := Rect2(1600, 440, 60, 90)
const SOLIDS: Array[Rect2] = [
	Rect2(-200, 520, 960, 200),  # start floor, x -200..760
	Rect2(860, 520, 840, 200),   # floor after the pit, x 860..1700 (pit is x 760..860, 100 px)
	Rect2(1000, 380, 300, 95),   # low ceiling over x 1000..1300, bottom 475 -> 45 px gap
	Rect2(-240, 300, 40, 420),   # dead-end wall; its right face is at x -200
]

var _has_key := false
var _cleared := false


func _ready() -> void:
	for r in SOLIDS:
		var shape := RectangleShape2D.new()
		shape.size = r.size
		var cs := CollisionShape2D.new()
		cs.shape = shape
		var body := StaticBody2D.new()
		body.position = r.get_center()
		body.add_child(cs)
		add_child(body)


func reset() -> void:
	_has_key = false
	_cleared = false


func has_key() -> bool:
	return _has_key


func is_cleared() -> bool:
	return _cleared


## Call once per physics frame with the actor's feet position.
func check(feet: Vector2) -> void:
	if _cleared:
		return
	if not _has_key and KEY_AREA.has_point(feet):
		_has_key = true
		key_taken.emit()
	if _has_key and GOAL.has_point(feet):
		_cleared = true
		cleared.emit()
	elif feet.y > KILL_Y:
		fell.emit()


func _draw() -> void:
	draw_rect(Rect2(-400, -300, 2600, 1100), Color(0.10, 0.12, 0.20))  # sky
	draw_rect(Rect2(760, GROUND_Y, 100, 380), Color(0.02, 0.02, 0.05))  # pit
	for r in SOLIDS:
		draw_rect(r, Color(0.30, 0.45, 0.35))
	draw_rect(SOLIDS[2], Color(0.45, 0.30, 0.30))  # low ceiling
	draw_rect(GOAL, Color(0.95, 0.85, 0.20))
	if not _has_key:
		draw_rect(Rect2(KEY_AREA.position.x + 20, KEY_AREA.position.y + 30, 20, 30), Color(1.0, 0.8, 0.1))
		draw_circle(KEY_AREA.position + Vector2(30, 24), 12.0, Color(1.0, 0.8, 0.1))
