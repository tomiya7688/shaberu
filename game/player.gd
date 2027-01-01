class_name Player
extends CharacterBody2D
## The player (radio robot, or the firefly). Auto-runs forward; voice commands turn, jump and crouch.

## Emitted when a jump actually starts (not when a press is dropped in the air). Used for the jump effect only.
signal jumped

const SPEED := 220.0
## Seconds the turn flourish stays on after turn().
const TURN_FLASH_SECONDS := 0.35
## The drawing is scaled up about the feet so the character reads at a glance. Collision boxes are not scaled.
const VISUAL_SCALE := 1.3
const JUMP_SMALL := -420.0  ## あ
const JUMP_BIG := -620.0    ## ん
const GRAVITY := 1400.0
const STAND_SIZE := Vector2(40, 60)
const CROUCH_SIZE := Vector2(40, 30)
const SKINS := {&"girl": "女の子", &"robo": "ロボ", &"firefly": "ほたる"}
## 64x64 pixel art drawn at 1x; the feet are on the bottom edge of row 61.
const ROBO_RECT := Rect2(-32, -62, 64, 64)
const ROBO := {
	&"idle": preload("res://game/sprites/robo/idle.png"),
	&"run1": preload("res://game/sprites/robo/run1.png"),
	&"run2": preload("res://game/sprites/robo/run2.png"),
	&"jump": preload("res://game/sprites/robo/jump.png"),
	&"crouch": preload("res://game/sprites/robo/crouch.png"),
	&"stop": preload("res://game/sprites/robo/stop.png"),
}
const GIRL := {
	&"idle": preload("res://game/sprites/girl/idle.png"),
	&"run1": preload("res://game/sprites/girl/run1.png"),
	&"run2": preload("res://game/sprites/girl/run2.png"),
	&"jump": preload("res://game/sprites/girl/jump.png"),
	&"crouch": preload("res://game/sprites/girl/crouch.png"),
	&"stop": preload("res://game/sprites/girl/stop.png"),
}

## 1 = right, -1 = left.
var direction: int = 1
var crouching: bool = false
## Which look to draw (a key of SKINS). Drawing only.
var skin: StringName = &"girl"
## True while "ん" (stop) is held: no horizontal movement. Gravity still applies.
var stopped: bool = false
## Set from is_on_floor() each physics frame. Also settable by tests.
var on_floor: bool = false

# Effects set by gimmick characters (game/gimmicks). clear_effects() restores all of them.
var speed_mult := 1.0
var jump_mult := 1.0
var jumps_swapped := false
var gravity_dir := 1.0
var shrunk := false
var held := false   ## a character is carrying the player: no movement of its own
var wind := 0.0     ## extra horizontal speed, set again by the stage every frame
var _launch_vx := 0.0
var _launch_t := 0.0

var _shape_node: CollisionShape2D
var _rect: RectangleShape2D
## True while the player has released crouch but has not yet stood up
## (blocked by a ceiling). Cleared by a new crouch press.
var _stand_requested: bool = false
var _stand_probe: RectangleShape2D
## Drawing only: running-cycle clock and the turn flourish timer. Neither touches the physics.
var _anim_t := 0.0
var _turn_flash := 0.0


func _init() -> void:
	_rect = RectangleShape2D.new()
	_rect.size = STAND_SIZE
	_shape_node = CollisionShape2D.new()
	_shape_node.shape = _rect
	_stand_probe = RectangleShape2D.new()
	_stand_probe.size = STAND_SIZE
	_place_shape()
	add_child(_shape_node)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func get_shape_node() -> CollisionShape2D:
	return _shape_node


func get_shape_rect() -> RectangleShape2D:
	return _rect


## Only from the floor. A press in the air is dropped, not stored.
func jump(strength: float = JUMP_SMALL) -> void:
	if not on_floor or held:
		return
	velocity.y = strength * jump_mult * gravity_dir
	on_floor = false
	jumped.emit()


func turn() -> void:
	direction = -direction
	_turn_flash = TURN_FLASH_SECONDS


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
				jump(JUMP_BIG if jumps_swapped else JUMP_SMALL)
		&"big_jump":
			if pressed:
				jump(JUMP_SMALL if jumps_swapped else JUMP_BIG)
		&"turn":
			if pressed:
				turn()
		&"crouch":
			set_crouch(pressed)
		&"stop":
			stopped = pressed


## Releases every held input: crouch and stop. Called on respawn and on minigame transitions.
func release_held() -> void:
	stopped = false
	set_crouch(false)


## Puts the player back at `pos`, standing, facing right, with nothing held.
func reset_for_respawn(pos: Vector2) -> void:
	position = pos
	velocity = Vector2.ZERO
	direction = 1
	on_floor = false
	stopped = false
	clear_effects()
	_stand_requested = false
	_set_box(false)


## Throws the player: vertical speed at once, and optionally a fixed horizontal speed for `seconds`.
func launch(vy: float, vx: float = 0.0, seconds: float = 0.0) -> void:
	held = false
	velocity.y = vy * gravity_dir
	on_floor = false
	_launch_vx = vx
	_launch_t = seconds


func set_gravity_dir(d: float) -> void:
	gravity_dir = d
	up_direction = Vector2(0, -d)


func set_shrunk(on: bool) -> void:
	shrunk = on
	_set_box(crouching)


func clear_effects() -> void:
	speed_mult = 1.0
	jump_mult = 1.0
	jumps_swapped = false
	held = false
	wind = 0.0
	_launch_t = 0.0
	set_gravity_dir(1.0)
	set_shrunk(false)


## Pure velocity step: forward speed from direction, gravity, floor clamp.
func step_velocity(v: Vector2, floor_contact: bool, delta: float) -> Vector2:
	if held:
		return Vector2.ZERO
	var vx := (0.0 if stopped else direction * SPEED * speed_mult) + wind
	if _launch_t > 0.0:
		vx = _launch_vx
	var out := Vector2(vx, v.y + GRAVITY * gravity_dir * delta)
	if floor_contact and out.y * gravity_dir > 0.0:
		out.y = 0.0
	return out


## One frame of game logic, without move_and_slide. Separated so tests can
## drive several frames without a physics world.
func tick(delta: float, floor_contact: bool) -> void:
	on_floor = floor_contact
	_launch_t = 0.0 if floor_contact and velocity.y * gravity_dir > 0.0 else maxf(0.0, _launch_t - delta)
	if _stand_requested:
		try_stand(_stand_blocked())
	velocity = step_velocity(velocity, on_floor, delta)


func _physics_process(delta: float) -> void:
	tick(delta, is_on_floor())
	move_and_slide()
	_update_visuals(delta)
	queue_redraw()


## Visual clocks only: the run cycle speeds up with the running speed and the flourish fades.
func _update_visuals(delta: float) -> void:
	if on_floor and not stopped and absf(velocity.x) > 1.0:
		_anim_t += delta * 16.0
	else:
		_anim_t += delta * 3.0
	_turn_flash = maxf(0.0, _turn_flash - delta)


## Which pose to draw. Pure, so tests can check the rule. Air beats everything; then crouch, stop, run, idle.
static func pose_for(floor_contact: bool, crouch_on: bool, stop_on: bool, speed_x: float) -> StringName:
	if not floor_contact:
		return &"jump"
	if crouch_on:
		return &"crouch"
	if stop_on:
		return &"stop"
	if absf(speed_x) > 1.0:
		return &"run"
	return &"idle"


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
	_rect.size = (CROUCH_SIZE if crouch else STAND_SIZE) * (0.6 if shrunk else 1.0)
	_place_shape()


## The robot frame for a pose. The run cycle passes through idle between the two strides.
static func robo_frame(pose: StringName, anim_t: float) -> StringName:
	if pose != &"run":
		return pose
	return [&"run1", &"idle", &"run2", &"idle"][int(anim_t / (PI * 0.5)) % 4]


func _draw() -> void:
	if skin == &"firefly":
		_draw_firefly()
	else:
		_draw_robo()


func _draw_robo() -> void:
	var pose := pose_for(on_floor, crouching, stopped, velocity.x)
	var s := 0.6 if shrunk else 1.0
	var at := Vector2(0, -_rect.size.y) if gravity_dir < 0.0 else Vector2.ZERO
	draw_set_transform(at, 0.0, Vector2(direction * s, gravity_dir * s))  # the art faces right
	var frames: Dictionary = GIRL if skin == &"girl" else ROBO
	draw_texture_rect(frames[robo_frame(pose, _anim_t)], ROBO_RECT, false)
	draw_set_transform(Vector2.ZERO)
	if _turn_flash > 0.0:
		var a := _turn_flash / TURN_FLASH_SECONDS
		draw_arc(Vector2(0, -_rect.size.y - 22.0), 9.0, 0.6 * PI, 2.2 * PI, 16, Color(1.0, 0.95, 0.5, a), 2.5)


func _draw_firefly() -> void:
	# Original firefly-child character, drawn in code. Feet at local (0, 0); the body sits on the collision box.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * VISUAL_SCALE)
	var pose := pose_for(on_floor, crouching, stopped, velocity.x)
	var face := float(direction)
	var h := _rect.size.y
	var crouched := pose == &"crouch"
	var airborne := pose == &"jump"
	var body_c := Vector2(0, -h * 0.6)
	var glow := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 200.0)
	var ink := Color(0.22, 0.14, 0.06)
	var rx := 16.0 if crouched else 12.0
	var ry := 10.0 if crouched else (14.0 if airborne else 13.0)
	var hip := body_c + Vector2(0, ry - 3.0)

	# Glow halo (the firefly part of the character).
	draw_circle(body_c, 26.0, Color(1.0, 0.85, 0.3, 0.12 * glow))
	draw_circle(body_c, 18.0, Color(1.0, 0.9, 0.4, 0.2 * glow))

	# Wings behind the body: folded when crouched, spread and beating fast in the air.
	var flap := sin(_anim_t * (1.4 if airborne else 0.5) * 6.0)
	var wing_ry := 4.0 if crouched else (9.0 if airborne else 6.0 + 2.0 * flap)
	var wing_rx := 6.0 if crouched else (15.0 if airborne else 10.0)
	var wing_y := -4.0 if crouched else (-12.0 if airborne else -7.0)
	draw_colored_polygon(_ellipse(body_c + Vector2(-face * 7.0, wing_y), wing_rx, wing_ry, 14),
		Color(0.92, 0.98, 1.0, 0.75))
	draw_colored_polygon(_ellipse(body_c + Vector2(-face * 2.0, wing_y - 3.0), wing_rx * 0.7, wing_ry * 0.8, 14),
		Color(0.8, 0.95, 1.0, 0.55))

	# Legs: thin, with a foot dot, from the hip down to the ground (or tucked up in the air).
	var leg_col := Color(0.30, 0.20, 0.08)
	var legs: Array = []  # [hip point, foot point]
	match pose:
		&"run":
			var sw := sin(_anim_t) * 6.0
			var lift_a := maxf(0.0, cos(_anim_t)) * 4.0
			var lift_b := maxf(0.0, -cos(_anim_t)) * 4.0
			legs = [[hip + Vector2(-3, 0), Vector2(sw - 2.0, -lift_a)], [hip + Vector2(3, 0), Vector2(-sw + 2.0, -lift_b)]]
		&"jump":
			# Knees tucked forward, feet pulled up under the body.
			legs = [[hip + Vector2(-3, 0), Vector2(face * 5.0, hip.y + 4.0)],
				[hip + Vector2(3, 0), Vector2(face * 9.0, hip.y + 1.0)]]
		&"crouch":
			legs = [[hip + Vector2(-4, 0), Vector2(-9, 0)], [hip + Vector2(4, 0), Vector2(9, 0)]]
		&"stop":
			legs = [[hip + Vector2(-3, 0), Vector2(-7, 0)], [hip + Vector2(3, 0), Vector2(7, 0)]]
		_:
			legs = [[hip + Vector2(-3, 0), Vector2(-3, 0)], [hip + Vector2(3, 0), Vector2(3, 0)]]
	for leg in legs:
		draw_line(leg[0], leg[1], leg_col, 2.5)
		draw_circle(leg[1], 2.6, leg_col)

	# Body: squashed when crouched, stretched in the air.
	draw_colored_polygon(_ellipse(body_c, rx, ry, 20), Color(1.0, 0.92, 0.38))
	draw_colored_polygon(_ellipse(body_c + Vector2(-face * 3.0, -ry * 0.35), rx * 0.45, ry * 0.4, 12),
		Color(1.0, 1.0, 0.75, 0.7))
	var outline := _ellipse(body_c, rx, ry, 20)
	outline.append(outline[0])
	draw_polyline(outline, Color(0.7, 0.55, 0.12), 1.5)

	# Arms: drawn over the body, from the shoulders, with a round hand. Each pose places them differently.
	var sh_f := body_c + Vector2(face * rx * 0.7, 2.0)   # shoulder on the facing side
	var sh_b := body_c + Vector2(-face * rx * 0.7, 2.0)  # shoulder on the back side
	var arms: Array = []    # [shoulder, hand]
	match pose:
		&"jump":
			arms = [[sh_f, sh_f + Vector2(face * 5.0, -15.0)], [sh_b, sh_b + Vector2(-face * 2.0, -14.0)]]
		&"run":
			var arm := sin(_anim_t) * 5.0
			arms = [[sh_f, sh_f + Vector2(face * (3.0 + arm), 9.0 - absf(arm) * 0.3)],
				[sh_b, sh_b + Vector2(-face * (3.0 + arm), 9.0 + absf(arm) * 0.3)]]
		&"crouch":
			arms = [[sh_f, sh_f + Vector2(face * 6.0, 6.0)]]
		&"stop":
			# Palm forward on the facing side, the other hand up by the head.
			arms = [[sh_f, sh_f + Vector2(face * 15.0, -3.0)], [sh_b, sh_b + Vector2(-face * 3.0, -13.0)]]
		_:
			arms = [[sh_f, sh_f + Vector2(face * 2.0, 10.0)], [sh_b, sh_b + Vector2(-face * 2.0, 10.0)]]
	for arm in arms:
		draw_line(arm[0], arm[1], ink, 2.5)
		draw_circle(arm[1], 2.4, Color(1.0, 0.92, 0.38))
		draw_arc(arm[1], 2.4, 0.0, TAU, 8, ink, 1.0)
	if pose == &"stop":
		# A small palm mark in front of the stop hand.
		draw_arc(sh_f + Vector2(face * 19.0, -3.0), 4.0, -PI * 0.5, PI * 0.5, 8, Color(1.0, 0.4, 0.3, 0.9), 1.5)

	# Antenna with a blinking tip.
	var tip := body_c + Vector2(face * 3.0, -ry - 7.0)
	draw_line(body_c + Vector2(0, -ry + 1.0), tip, ink, 1.5)
	draw_circle(tip, 2.5 + glow, Color(1.0, 0.95, 0.4, 0.9))

	# Face: eyes look where the character faces; squint when crouched, open mouth in the air.
	var eye_x := face * 3.5
	var eye_y := -3.0 if not crouched else -1.0
	if crouched:
		draw_line(body_c + Vector2(eye_x - 3.0, eye_y), body_c + Vector2(eye_x + 3.0, eye_y), ink, 2.0)
	else:
		draw_circle(body_c + Vector2(eye_x - 2.5, eye_y), 2.4, ink)
		draw_circle(body_c + Vector2(eye_x + 2.5, eye_y), 2.4, ink)
		draw_circle(body_c + Vector2(eye_x - 2.0, eye_y - 0.8), 0.8, Color.WHITE)
		draw_circle(body_c + Vector2(eye_x + 3.0, eye_y - 0.8), 0.8, Color.WHITE)
	draw_circle(body_c + Vector2(eye_x - 5.0, eye_y + 4.0), 2.0, Color(1.0, 0.5, 0.5, 0.5))
	if airborne:
		draw_circle(body_c + Vector2(eye_x, 4.0), 1.8, ink)
	elif pose == &"stop":
		draw_line(body_c + Vector2(eye_x - 2.0, 4.0), body_c + Vector2(eye_x + 2.0, 4.0), ink, 1.5)
	else:
		draw_arc(body_c + Vector2(eye_x, 2.0), 2.5, 0.25, PI - 0.25, 6, ink, 1.5)

	# Turn flourish: a short curl over the head that fades out.
	if _turn_flash > 0.0:
		var a := _turn_flash / TURN_FLASH_SECONDS
		var centre := body_c + Vector2(0, -ry - 14.0)
		draw_arc(centre, 9.0, 0.6 * PI, 2.2 * PI, 16, Color(1.0, 0.95, 0.5, a), 2.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## A filled ellipse as a polygon, for the character's body and wings.
static func _ellipse(centre: Vector2, rx: float, ry: float, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in steps:
		var t := TAU * float(i) / float(steps)
		pts.append(centre + Vector2(cos(t) * rx, sin(t) * ry))
	return pts


## Keeps the feet at local y=0 whatever the box height.
func _place_shape() -> void:
	if _shape_node:
		_shape_node.position = Vector2(0, -_rect.size.y * 0.5)
