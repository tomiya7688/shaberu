class_name Stage
extends Node2D
## One playable stage built from a StageData (format: game/stage_data.gd).
## '#' runs become StaticBody2D colliders. check() applies the cell rules; positions are the actor's FEET.
## Fire pillars 'F' are deadly while on: on for 0-2 s, off for 2-4 s, counted by tick() from level start or respawn.
## Only the signals and check()/tick()/reset() are used from outside.

signal cleared
signal fell
signal key_taken

const CELL := StageData.CELL
const FIRE_PERIOD := 4.0
const FIRE_ON_SECONDS := 2.0
const WALL_THICKNESS := 20.0
const SKY := Color(0.10, 0.12, 0.20)
const SOLID := Color(0.30, 0.45, 0.35)
const SPIKE := Color(0.85, 0.25, 0.25)
const GOAL_COLOR := Color(0.95, 0.85, 0.20)
const KEY_COLOR := Color(1.0, 0.8, 0.1)
const FIRE_ON := Color(1.0, 0.45, 0.1)
const FIRE_OFF := Color(0.35, 0.25, 0.2, 0.5)

var data: StageData
var _spawn := Vector2i.ZERO
var _goal := Vector2i.ZERO
var _keys: Array[Vector2i] = []
var _spikes: Array[Vector2i] = []
var _fires: Array[Vector2i] = []
var _keys_taken: Dictionary = {}  # Vector2i -> true
var _solid_runs: Array[Rect2] = []
var _cleared := false
var _clock := 0.0
var _fire_was_on := false


## The cell whose bottom edge the feet stand on. Half a pixel of slack on each side means a foot
## a hair above or below the floor line still counts as standing in that cell.
static func cell_of_feet(feet: Vector2) -> Vector2i:
	return Vector2i(floori(feet.x / CELL), floori((feet.y - 0.5) / CELL))


## Rectangles of every horizontal run of `ch` in the stage, in pixels.
static func solid_runs(d: StageData, ch: String) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var w := d.width()
	for y in d.rows.size():
		var row: String = d.rows[y]
		var x := 0
		while x < w:
			if row[x] != ch:
				x += 1
				continue
			var start := x
			while x < w and row[x] == ch:
				x += 1
			out.append(Rect2(start * CELL, y * CELL, (x - start) * CELL, CELL))
	return out


## Fire state at a given stage clock time: on for the first 2 s of every 4 s.
static func fire_is_on(t: float) -> bool:
	return fmod(t, FIRE_PERIOD) < FIRE_ON_SECONDS


func load_data(d: StageData) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	data = d
	_spawn = d.cells("S")[0]
	_goal = d.cells("G")[0]
	_keys = d.cells("K")
	_spikes = d.cells("^")
	_fires = d.cells("F")
	_solid_runs = solid_runs(d, "#")
	for r in _solid_runs:
		_add_body(r)
	var h := d.rows.size() * CELL
	_add_body(Rect2(-WALL_THICKNESS, -2000, WALL_THICKNESS, 2000 + h))
	_add_body(Rect2(d.width() * CELL, -2000, WALL_THICKNESS, 2000 + h))
	reset()


func _add_body(r: Rect2) -> void:
	var shape := RectangleShape2D.new()
	shape.size = r.size
	var cs := CollisionShape2D.new()
	cs.shape = shape
	var body := StaticBody2D.new()
	body.position = r.get_center()
	body.add_child(cs)
	add_child(body)


## Respawn / retry state: keys back, not cleared, fire clock back to 0.
func reset() -> void:
	_keys_taken.clear()
	_cleared = false
	_clock = 0.0
	_fire_was_on = fire_is_on_now()
	queue_redraw()


## Advances the stage clock (fire cycle). Call once per physics frame while playing.
func tick(delta: float) -> void:
	_clock += delta
	if fire_is_on_now() != _fire_was_on:
		_fire_was_on = fire_is_on_now()
		queue_redraw()


func clock() -> float:
	return _clock


func fire_is_on_now() -> bool:
	return fire_is_on(_clock)


func spawn_point() -> Vector2:
	return StageData.feet(_spawn)


func pixel_size() -> Vector2:
	if data == null:
		return Vector2.ZERO
	return Vector2(data.width() * CELL, data.rows.size() * CELL)


func has_key() -> bool:
	return not _keys_taken.is_empty()


func keys_taken() -> int:
	return _keys_taken.size()


func key_count() -> int:
	return _keys.size()


func is_cleared() -> bool:
	return _cleared


## Call once per physics frame with the actor's feet position.
func check(feet: Vector2) -> void:
	if _cleared or data == null:
		return
	var c := cell_of_feet(feet)
	if c.y < 0 or c.y >= data.rows.size():
		fell.emit()  # below the grid
		return
	if _spikes.has(c):
		fell.emit()
		return
	if _fires.has(c) and fire_is_on_now():
		fell.emit()
		return
	if _keys.has(c) and not _keys_taken.has(c):
		_keys_taken[c] = true
		queue_redraw()
		key_taken.emit()
	if c == _goal and _keys_taken.size() == _keys.size():
		_cleared = true
		cleared.emit()


func _draw() -> void:
	if data == null:
		return
	var size := pixel_size()
	draw_rect(Rect2(-400, -400, size.x + 800, size.y + 800), SKY)
	for r in _solid_runs:
		draw_rect(r, SOLID)
	for c in _spikes:
		var x := c.x * CELL
		var y := c.y * CELL
		draw_colored_polygon(PackedVector2Array([
			Vector2(x, y + CELL), Vector2(x + CELL * 0.5, y), Vector2(x + CELL, y + CELL)]), SPIKE)
	for c in _fires:
		var rect := Rect2(c.x * CELL + 4, c.y * CELL - CELL, CELL - 8, CELL * 2)
		if fire_is_on_now():
			draw_rect(rect, FIRE_ON)
			draw_circle(rect.get_center() + Vector2(0, -8), 12.0, Color(1.0, 0.9, 0.3))
		else:
			draw_rect(rect, FIRE_OFF, false, 2.0)
	draw_rect(Rect2(_goal.x * CELL + 6, _goal.y * CELL, CELL - 12, CELL), GOAL_COLOR)
	for k in _keys:
		if not _keys_taken.has(k):
			draw_circle(Vector2(k.x * CELL + CELL * 0.5, k.y * CELL + CELL * 0.5), 10.0, KEY_COLOR)
