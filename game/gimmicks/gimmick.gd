class_name Gimmick
extends Node2D
## Base of the gimmick characters. position = the character's feet. Subclasses live one file per
## category and switch on `id`. Art is a placeholder (coloured body, eyes, name) until sprites exist.

const C := 40.0

var id := ""
var world: GimmickWorld
var home := Vector2.ZERO
var size := Vector2(40, 40)
var color := Color(0.8, 0.8, 0.8)
var t := 0.0
var cooldown := 0.0
var state := 0
var count := 0
var awake := true   ## false while far from the actor: neither moves nor listens
var always := false  ## never sleeps (a timed effect on the actor must run out wherever they are)
var timer := 0.0
var dir := 1.0
var body: StaticBody2D   ## platform the player can stand on, moving with the character
var door: StaticBody2D   ## a wall this character controls
var extra: Array[StaticBody2D] = []
var _was_on_top := false


func setup(w: GimmickWorld, gimmick_id: String, at: Vector2) -> void:
	world = w
	id = gimmick_id
	position = at
	home = at
	color = Color.from_hsv(fmod(GimmickRegistry.index_of(id) * 0.137, 1.0), 0.55, 0.9)
	init()


## Subclass hooks.
func init() -> void:
	pass


func step(_delta: float, _p: Player) -> void:
	pass


func voice(_cmd: StringName, _pressed: bool) -> void:
	pass


# ---- geometry ----

func rect() -> Rect2:
	return Rect2(position.x - size.x * 0.5, position.y - size.y, size.x, size.y)


static func player_rect(p: Player) -> Rect2:
	var s := p.get_shape_rect().size
	return Rect2(p.position.x - s.x * 0.5, p.position.y - s.y, s.x, s.y)


func touches(p: Player, grow := 0.0) -> bool:
	return rect().grow(grow).intersects(player_rect(p))


func near(p: Player, distance: float) -> bool:
	return absf(p.position.x - position.x) <= distance and absf(p.position.y - position.y) <= 3.0 * C


## Falling onto the head.
func stomped(p: Player) -> bool:
	return touches(p) and p.velocity.y > 0.0 and p.position.y <= rect().position.y + 20.0


## Standing on the platform body.
func on_top(p: Player) -> bool:
	if body == null:
		return false
	var top := rect().position.y
	return absf(p.position.y - top) <= 6.0 and absf(p.position.x - position.x) <= size.x * 0.5 + 18.0 \
		and p.velocity.y >= 0.0


## True on the first frame of a contact only.
func landed(p: Player) -> bool:
	var now := on_top(p)
	var first := now and not _was_on_top
	_was_on_top = now
	return first


# ---- colliders ----

func make_platform() -> void:
	body = world.add_solid(rect(), true)


## Moves the character with its platform, carrying a rider.
func move_to(at: Vector2, p: Player) -> void:
	var delta := at - position
	var riding := on_top(p)
	position = at
	if body != null:
		body.position = rect().get_center()
		if riding:
			p.position += delta


func set_platform(on: bool) -> void:
	if on and body == null:
		make_platform()
	elif not on and body != null:
		body.queue_free()
		body = null


## A wall `cells_ahead` to the right of home, `height` cells tall.
func make_door(cells_ahead: int, height := 4) -> void:
	door = world.add_solid(Rect2(home.x + cells_ahead * C - 8.0, home.y - height * C, 16.0, height * C), false)


func open_door() -> void:
	if door != null:
		door.queue_free()
		door = null


## A fixed platform given in cells relative to home (x right, y up).
func add_step(dx: int, up: int, width: int) -> StaticBody2D:
	var b := world.add_solid(Rect2(home.x - C * 0.5 + dx * C, home.y - up * C, width * C, 12.0), true)
	extra.append(b)
	return b


func clear_steps() -> void:
	for b in extra:
		b.queue_free()
	extra.clear()


func die() -> void:
	world.dying = true


func _exit_tree() -> void:
	set_platform(false)
	open_door()
	clear_steps()


# ---- placeholder drawing ----

func _draw() -> void:
	var r := Rect2(-size.x * 0.5, -size.y, size.x, size.y)
	draw_rect(r.grow(-1.0), color)
	draw_rect(Rect2(r.position, Vector2(r.size.x, 5.0)), color.lightened(0.35))
	var eye := Vector2(dir * minf(size.x * 0.2, 14.0), -size.y * 0.65)
	for off in [-5.0, 5.0]:
		draw_circle(eye + Vector2(off, 0), 3.0, Color.WHITE)
		draw_circle(eye + Vector2(off + dir, 0), 1.6, Color.BLACK)
	for b in extra + ([door] if door != null else []):
		var s: Vector2 = ((b.get_child(0) as CollisionShape2D).shape as RectangleShape2D).size
		draw_rect(Rect2(b.position - position - s * 0.5, s), color.darkened(0.25))
	draw_string(ThemeDB.fallback_font, Vector2(-60, -size.y - 6.0), GimmickRegistry.title(id),
		HORIZONTAL_ALIGNMENT_CENTER, 120, 12)
