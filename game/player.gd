class_name Player
extends CharacterBody2D
## The firefly. Auto-runs forward; voice commands turn, jump and crouch.

const SPEED := 220.0
const JUMP_VELOCITY := -520.0
const GRAVITY := 1400.0
const STAND_SIZE := Vector2(40, 60)
const CROUCH_SIZE := Vector2(40, 30)

## 1 = right, -1 = left.
var direction: int = 1
var crouching: bool = false
## Set from is_on_floor() each physics frame. Also settable by tests.
var on_floor: bool = false

var _shape_node: CollisionShape2D
var _rect: RectangleShape2D
## True while the player has released crouch but has not yet stood up
## (blocked by a ceiling). Cleared by a new crouch press.
var _stand_requested: bool = false
var _stand_probe: RectangleShape2D


func _init() -> void:
	_rect = RectangleShape2D.new()
	_rect.size = STAND_SIZE
	_shape_node = CollisionShape2D.new()
	_shape_node.shape = _rect
	_stand_probe = RectangleShape2D.new()
	_stand_probe.size = STAND_SIZE
	_place_shape()
	add_child(_shape_node)


func get_shape_node() -> CollisionShape2D:
	return _shape_node


func get_shape_rect() -> RectangleShape2D:
	return _rect


func jump() -> void:
	# Only from the floor. A press in the air is dropped, not stored.
	if not on_floor:
		return
	velocity.y = JUMP_VELOCITY
	on_floor = false


func turn() -> void:
	direction = -direction


func set_crouch(on: bool) -> void:
	if on:
		_stand_requested = false
		_set_box(true)
	else:
		release_crouch()
		try_stand(_stand_blocked())


## Records that crouch was released. Does not change the box.
func release_crouch() -> void:
	_stand_requested = true


## Stands up only if a release is pending and the standing box is clear.
## `blocked` is true when the 60px box would overlap world geometry.
func try_stand(blocked: bool) -> void:
	if not crouching or not _stand_requested:
		return
	if blocked:
		return
	_stand_requested = false
	_set_box(false)


func handle_command(command: StringName, pressed: bool) -> void:
	match command:
		&"jump":
			if pressed:
				jump()
		&"turn":
			if pressed:
				turn()
		&"crouch":
			set_crouch(pressed)


## Pure velocity step: forward speed from direction, gravity, floor clamp.
func step_velocity(v: Vector2, floor_contact: bool, delta: float) -> Vector2:
	var out := Vector2(direction * SPEED, v.y + GRAVITY * delta)
	if floor_contact and out.y > 0.0:
		out.y = 0.0
	return out


## One frame of game logic, without move_and_slide. Separated so tests can
## drive several frames without a physics world.
func tick(delta: float, floor_contact: bool) -> void:
	on_floor = floor_contact
	if _stand_requested:
		try_stand(_stand_blocked())
	velocity = step_velocity(velocity, on_floor, delta)


func _physics_process(delta: float) -> void:
	tick(delta, is_on_floor())
	move_and_slide()
	queue_redraw()


## True if the standing box would overlap world geometry (excluding self).
func _stand_blocked() -> bool:
	if not is_inside_tree():
		return false
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = _stand_probe
	query.transform = Transform2D(0.0, global_position + Vector2(0, -STAND_SIZE.y * 0.5))
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	return not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func _set_box(crouch: bool) -> void:
	crouching = crouch
	_rect.size = CROUCH_SIZE if crouch else STAND_SIZE
	_place_shape()


func _draw() -> void:
	# Placeholder art: a glowing firefly, body centred on the collision box.
	var center := Vector2(0, -_rect.size.y * 0.5)
	var glow := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 200.0)
	draw_circle(center, 16.0, Color(1.0, 0.9, 0.2, 0.25 * glow))
	draw_circle(center, 8.0, Color(1.0, 0.95, 0.4, 0.9))
	draw_circle(center, 3.0, Color(0.2, 0.15, 0.0))


## Keeps the feet at local y=0 whatever the box height.
func _place_shape() -> void:
	if _shape_node:
		_shape_node.position = Vector2(0, -_rect.size.y * 0.5)
