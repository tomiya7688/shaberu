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
const SKY_TOP := Color(0.05, 0.06, 0.15)
const SKY_BOTTOM := Color(0.20, 0.16, 0.30)
const HILL_FAR := Color(0.13, 0.15, 0.27)
const HILL_NEAR := Color(0.09, 0.17, 0.18)
const SOLID := Color(0.30, 0.45, 0.35)
const SOLID_TOP := Color(0.52, 0.74, 0.42)
const SOLID_SEAM := Color(0.10, 0.18, 0.12, 0.6)
const SPIKE := Color(0.85, 0.25, 0.25)
const SPIKE_HI := Color(1.0, 0.75, 0.7, 0.8)
const GOAL_COLOR := Color(0.95, 0.85, 0.20)
const GOAL_DARK := Color(0.55, 0.36, 0.10)
const KEY_COLOR := Color(1.0, 0.8, 0.1)
const FIRE_ON := Color(1.0, 0.45, 0.1)
const FIRE_OFF := Color(0.35, 0.25, 0.2, 0.5)
const FIRE_CORE := Color(1.0, 0.95, 0.55)

var data: StageData
var _spawn := Vector2i.ZERO
var _goal := Vector2i.ZERO
var _keys: Array[Vector2i] = []
var _spikes: Array[Vector2i] = []
var _fires: Array[Vector2i] = []
var _checkpoints: Array[Vector2i] = []
var _restart := Vector2i.ZERO  # S, or the last checkpoint passed
var _kept_keys: Dictionary = {}  # keys held when the last checkpoint was passed
var _keys_taken: Dictionary = {}  # Vector2i -> true
var _solid_runs: Array[Rect2] = []
var _cleared := false
var _clock := 0.0
var _fire_was_on := false
var fire_off_until := 0.0     ## stage clock time until which the fire pillars stay out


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
	_checkpoints = d.cells("C")
	_restart = _spawn
	_kept_keys.clear()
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
	_keys_taken = _kept_keys.duplicate()
	_cleared = false
	_clock = 0.0
	fire_off_until = 0.0
	_fire_was_on = fire_is_on_now()
	queue_redraw()


## True if the cell at this world position is solid ground.
func is_solid_at(p: Vector2) -> bool:
	var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	return c.y >= 0 and c.y < data.rows.size() and c.x >= 0 and c.x < data.width() and data.rows[c.y][c.x] == "#"


## Advances the stage clock (fire cycle). Call once per physics frame while playing.
func tick(delta: float) -> void:
	_clock += delta
	if fire_is_on_now() != _fire_was_on:
		_fire_was_on = fire_is_on_now()
	# Flames, keys and the goal animate: redraw every tick while playing (drawing only, no game state).
	queue_redraw()


func clock() -> float:
	return _clock


func fire_is_on_now() -> bool:
	return _clock >= fire_off_until and fire_is_on(_clock)


func spawn_point() -> Vector2:
	return StageData.feet(_restart)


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
	for k in _checkpoints:
		if c.x >= k.x and k.x > _restart.x:
			_restart = k
			_kept_keys = _keys_taken.duplicate()
			queue_redraw()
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
	_draw_background(size)
	for r in _solid_runs:
		_draw_solid(r)
	for c in _spikes:
		_draw_spike(c)
	for c in _fires:
		_draw_fire(c)
	_draw_goal()
	for k in _checkpoints:
		var foot := StageData.feet(k)
		var lit := _restart.x >= k.x
		draw_line(foot, foot + Vector2(0, -70), Color(0.8, 0.8, 0.85), 3.0)
		draw_colored_polygon(PackedVector2Array([foot + Vector2(0, -70), foot + Vector2(26, -60), foot + Vector2(0, -50)]),
			Color(0.3, 0.9, 0.5) if lit else Color(0.55, 0.55, 0.65))
	for k in _keys:
		if not _keys_taken.has(k):
			_draw_key(k)


## Night sky with banded gradient, twinkling stars, a moon and two rows of hills. Purely decorative.
func _draw_background(size: Vector2) -> void:
	var top := -400.0
	var bottom := size.y + 400.0
	var bands := 16
	var band_h := (bottom - top) / bands
	for i in bands:
		var col := SKY_TOP.lerp(SKY_BOTTOM, float(i) / (bands - 1))
		draw_rect(Rect2(-400, top + i * band_h, size.x + 800, band_h + 1.0), col)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261224
	for i in maxi(70, int(size.x / 40.0)):
		var sx := rng.randf_range(-400.0, size.x + 400.0)
		var sy := rng.randf_range(-400.0, size.y * 0.55)
		var r := rng.randf_range(1.0, 2.2)
		var twinkle := 0.55 + 0.45 * sin(_clock * 2.0 + float(i))
		draw_circle(Vector2(sx, sy), r, Color(1, 1, 0.9, 0.7 * twinkle))
	var moon := Vector2(size.x * 0.82, -40.0 + size.y * 0.12)
	draw_circle(moon, 46.0, Color(1.0, 0.97, 0.85, 0.08))
	draw_circle(moon, 30.0, Color(1.0, 0.97, 0.85, 0.85))
	draw_circle(moon + Vector2(-9, -6), 6.0, Color(0.85, 0.82, 0.7, 0.5))
	_draw_hills(size, HILL_FAR, size.y - 60.0, 46.0, 0.011, 0.0)
	_draw_hills(size, HILL_NEAR, size.y - 20.0, 30.0, 0.019, 2.3)


func _draw_hills(size: Vector2, col: Color, base_y: float, amp: float, freq: float, phase: float) -> void:
	var pts := PackedVector2Array()
	var x := -400.0
	while x <= size.x + 400.0:
		pts.append(Vector2(x, base_y - amp * (0.6 + 0.4 * sin(x * freq + phase)) * (0.5 + 0.5 * sin(x * freq * 0.37))))
		x += 40.0
	pts.append(Vector2(size.x + 400.0, size.y + 400.0))
	pts.append(Vector2(-400.0, size.y + 400.0))
	draw_colored_polygon(pts, col)


## A grass-topped block: a lit top edge, brick seams per cell, and a darker base.
func _draw_solid(r: Rect2) -> void:
	draw_rect(r, SOLID)
	draw_rect(Rect2(r.position, Vector2(r.size.x, 6.0)), SOLID_TOP)
	draw_rect(Rect2(r.position + Vector2(0, r.size.y - 4.0), Vector2(r.size.x, 4.0)), SOLID_SEAM)
	var mid := r.position.y + CELL * 0.5
	var x := r.position.x
	while x < r.end.x:
		draw_line(Vector2(x, mid), Vector2(minf(x + CELL, r.end.x), mid), SOLID_SEAM, 1.5)
		draw_line(Vector2(x, mid), Vector2(x, r.position.y + r.size.y), SOLID_SEAM, 1.5)
		x += CELL


## A metal spike in its cell: the same triangle as before, with a highlight on the lit side.
func _draw_spike(c: Vector2i) -> void:
	var x := c.x * CELL
	var y := c.y * CELL
	var tri := PackedVector2Array([Vector2(x, y + CELL), Vector2(x + CELL * 0.5, y), Vector2(x + CELL, y + CELL)])
	draw_colored_polygon(tri, SPIKE)
	draw_colored_polygon(PackedVector2Array([Vector2(x + 4, y + CELL - 4), Vector2(x + CELL * 0.5, y + 6),
		Vector2(x + CELL * 0.5, y + CELL - 4)]), SPIKE_HI)
	draw_line(Vector2(x, y + CELL - 1), Vector2(x + CELL, y + CELL - 1), GOAL_DARK, 2.0)


## A fire pillar: a flickering flame while on, faint embers while off. The cell rule is unchanged.
func _draw_fire(c: Vector2i) -> void:
	var rect := Rect2(c.x * CELL + 4, c.y * CELL - CELL, CELL - 8, CELL * 2)
	if not fire_is_on_now():
		draw_rect(rect, FIRE_OFF, false, 2.0)
		for i in 3:
			var ey := rect.end.y - fmod(_clock * 30.0 + i * 17.0, rect.size.y)
			draw_circle(Vector2(rect.get_center().x + sin(_clock * 3.0 + i) * 6.0, ey), 1.8, Color(0.6, 0.4, 0.3, 0.5))
		return
	var cx := rect.get_center().x
	var base := rect.end.y
	var wob := sin(_clock * 14.0 + c.x) * 5.0
	# Convex flame shapes (outer, then inner) so the polygons triangulate cleanly.
	draw_colored_polygon(PackedVector2Array([
		Vector2(rect.position.x, base), Vector2(rect.position.x - 1.0, base - 30.0), Vector2(cx + wob, rect.position.y),
		Vector2(rect.end.x + 1.0, base - 30.0), Vector2(rect.end.x, base)]), FIRE_ON)
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx - 8.0, base - 4.0), Vector2(cx - 6.0, rect.position.y + 40.0), Vector2(cx + wob * 0.5, rect.position.y + 22.0),
		Vector2(cx + 6.0, rect.position.y + 40.0), Vector2(cx + 8.0, base - 4.0)]), Color(1.0, 0.85, 0.3))
	draw_circle(Vector2(cx, base - 12.0), 7.0, FIRE_CORE)


## The goal: an arched gold door with a pulsing glow, standing in the goal cell.
func _draw_goal() -> void:
	var c := Vector2(_goal.x * CELL + CELL * 0.5, _goal.y * CELL)
	var pulse := 0.5 + 0.5 * sin(_clock * 3.0)
	draw_circle(c + Vector2(0, -CELL * 0.5), CELL * 0.8, Color(GOAL_COLOR, 0.08 + 0.08 * pulse))
	var half := CELL * 0.5 - 6.0
	var arch_c := Vector2(c.x, c.y - CELL + 6.0 + half)  # centre of the round top of the door
	var door := PackedVector2Array()
	for i in 13:
		var a := PI + PI * float(i) / 12.0  # from the left, over the top, to the right
		door.append(arch_c + Vector2(cos(a) * half, sin(a) * half))
	door.append(Vector2(c.x + half, c.y))
	door.append(Vector2(c.x - half, c.y))
	draw_colored_polygon(door, GOAL_COLOR)
	# Dark panel inside the door, with a knob.
	draw_rect(Rect2(c.x - half + 6.0, arch_c.y, 2.0 * half - 12.0, c.y - arch_c.y - 6.0), GOAL_DARK)
	draw_circle(Vector2(c.x + half * 0.45, c.y - CELL * 0.35), 2.5, GOAL_COLOR)


## A golden key with a bob: ring, shaft and two teeth.
func _draw_key(k: Vector2i) -> void:
	var centre := Vector2(k.x * CELL + CELL * 0.5 - 4, k.y * CELL + CELL * 0.5 + sin(_clock * 3.0 + k.x) * 3.0)
	draw_circle(centre, 14.0, Color(KEY_COLOR, 0.18))
	draw_arc(centre, 8.0, 0.0, TAU, 20, KEY_COLOR, 4.0)
	draw_line(centre + Vector2(7, 0), centre + Vector2(18, 0), KEY_COLOR, 4.0)
	draw_line(centre + Vector2(14, 0), centre + Vector2(14, 6), KEY_COLOR, 3.0)
	draw_line(centre + Vector2(18, 0), centre + Vector2(18, 5), KEY_COLOR, 3.0)
