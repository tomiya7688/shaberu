class_name Stage
extends Node2D
## One playable stage: a pit (jump), a low ceiling (crouch) and a dead-end wall behind the spawn
## (reached only by turning back). Holds layout data and the goal/fall check; main.gd owns the
## actor and calls check() every physics frame.

signal cleared
signal fell

const GROUND_Y := 520.0
const KILL_Y := 900.0
const SPAWN := Vector2(100, 470)
const GOAL := Rect2(1600, 440, 60, 80)
const SOLIDS: Array[Rect2] = [
	Rect2(-200, 520, 960, 200),  # start floor, x -200..760
	Rect2(880, 520, 820, 200),   # floor after the pit, x 880..1700 (pit is x 760..880, 120 px)
	Rect2(1000, 380, 300, 95),   # low ceiling over x 1000..1300, bottom 475 -> 45 px gap
	Rect2(-240, 300, 40, 420),   # dead-end wall behind the spawn
]

var _cleared := false


func reset() -> void:
	_cleared = false


func is_cleared() -> bool:
	return _cleared


## Call once per physics frame with the actor's position.
func check(pos: Vector2) -> void:
	if _cleared:
		return
	if GOAL.has_point(pos):
		_cleared = true
		cleared.emit()
	elif pos.y > KILL_Y:
		fell.emit()


func _draw() -> void:
	draw_rect(Rect2(-400, -300, 2600, 1100), Color(0.10, 0.12, 0.20))  # sky
	draw_rect(Rect2(760, GROUND_Y, 120, 380), Color(0.02, 0.02, 0.05))  # pit
	for r in SOLIDS:
		draw_rect(r, Color(0.30, 0.45, 0.35))
	draw_rect(SOLIDS[2], Color(0.45, 0.30, 0.30))  # low ceiling
	draw_rect(GOAL, Color(0.95, 0.85, 0.20))
