class_name StageFx
extends Node2D
## Short-lived effects for the stage: a dust puff on jump, a burst and ring on the goal, a burst on a fall,
## a sparkle on a key. Drawing only: particles never touch collisions, cells or game state.

const GRAVITY := 320.0
const DUST_COLOR := Color(0.95, 0.95, 1.0, 0.9)

var _parts: Array = []  # each: {pos, vel, life, max, color, radius, dust}
var _rings: Array = []  # each: {pos, color, t, life, radius}


## Forgets every effect (the stage is being replaced).
func clear() -> void:
	_parts.clear()
	_rings.clear()
	queue_redraw()


## Number of live particles and rings (tests use it to check effects end).
func effect_count() -> int:
	return _parts.size() + _rings.size()


## Dust under the feet when a jump starts: grey puffs spreading sideways and drifting up.
func puff(at: Vector2) -> void:
	for i in 6:
		var side := -1.0 if i < 3 else 1.0
		var v := Vector2(side * (40.0 + 25.0 * (i % 3)), -12.0 - 6.0 * (i % 2))
		_add(at + Vector2(side * 4.0, -2.0), v, 0.45, DUST_COLOR, 5.5, true)


## Goal reached: gold sparks and an expanding ring.
func celebrate(at: Vector2) -> void:
	_burst(at + Vector2(0, -20), Color(1.0, 0.85, 0.25), 14, 170.0, 0.9)
	_ring(at + Vector2(0, -20), Color(1.0, 0.9, 0.4), 0.6, 70.0)


## Fell or hit a hazard: red-orange sparks and a short ring.
func death(at: Vector2) -> void:
	_burst(at + Vector2(0, -20), Color(1.0, 0.45, 0.2), 12, 150.0, 0.7)
	_ring(at + Vector2(0, -20), Color(1.0, 0.3, 0.2), 0.4, 40.0)


## A key taken: a small golden sparkle.
func sparkle(at: Vector2) -> void:
	_burst(at, Color(1.0, 0.9, 0.3), 8, 110.0, 0.5)


func _burst(at: Vector2, color: Color, count: int, speed: float, life: float) -> void:
	for i in count:
		var ang := TAU * float(i) / float(count)
		var v := Vector2(cos(ang), sin(ang)) * speed * (0.6 + 0.4 * float(i % 3) / 2.0)
		_add(at, v, life, color, 2.5 + float(i % 2), false)


func _add(at: Vector2, v: Vector2, life: float, color: Color, radius: float, dust: bool) -> void:
	_parts.append({"pos": at, "vel": v, "life": life, "max": life, "color": color, "radius": radius, "dust": dust})
	queue_redraw()


func _ring(at: Vector2, color: Color, life: float, max_radius: float) -> void:
	_rings.append({"pos": at, "color": color, "t": 0.0, "life": life, "radius": max_radius})
	queue_redraw()


func _process(delta: float) -> void:
	if _parts.is_empty() and _rings.is_empty():
		return
	for p in _parts:
		p.life -= delta
		p.pos += p.vel * delta
		if not p.dust:
			p.vel.y += GRAVITY * delta
		else:
			p.vel *= maxf(0.0, 1.0 - 3.0 * delta)
	_parts = _parts.filter(func(p: Dictionary) -> bool: return p.life > 0.0)
	for r in _rings:
		r.t += delta
	_rings = _rings.filter(func(r: Dictionary) -> bool: return r.t < r.life)
	queue_redraw()


func _draw() -> void:
	for r in _rings:
		var a: float = 1.0 - float(r.t) / float(r.life)
		draw_arc(r.pos, r.radius * (r.t / r.life), 0.0, TAU, 28, Color(r.color, a), 3.0 * a + 0.5)
	for p in _parts:
		var a := clampf(p.life / p.max, 0.0, 1.0)
		var radius: float = p.radius * (1.0 + 1.5 * (1.0 - a)) if p.dust else p.radius
		draw_circle(p.pos, radius, Color(p.color, p.color.a * a))
