# Tests for game/player.gd. Each test_* returns "" on pass or a failure message.
extends RefCounted

const PlayerScript := preload("res://game/player.gd")

const EPS := 0.001


func _make():
	return PlayerScript.new()


func test_auto_run_follows_direction() -> String:
	var p = _make()
	var v: Vector2 = p.step_velocity(Vector2.ZERO, true, 0.016)
	if absf(v.x - 220.0) > EPS:
		return "expected vx=220 going right, got %s" % v.x
	p.turn()
	v = p.step_velocity(Vector2.ZERO, true, 0.016)
	if absf(v.x + 220.0) > EPS:
		return "expected vx=-220 going left, got %s" % v.x
	p.free()
	return ""


func test_turn_flips_direction() -> String:
	var p = _make()
	if p.direction != 1:
		return "expected initial direction 1, got %d" % p.direction
	p.turn()
	if p.direction != -1:
		return "expected direction -1 after turn, got %d" % p.direction
	p.turn()
	if p.direction != 1:
		return "expected direction 1 after second turn, got %d" % p.direction
	p.free()
	return ""


func test_jump_only_on_floor() -> String:
	var p = _make()
	p.on_floor = false
	p.jump()
	if absf(p.velocity.y) > EPS:
		return "jump in air changed vy to %s" % p.velocity.y
	p.on_floor = true
	p.jump()
	if absf(p.velocity.y - (-520.0)) > EPS:
		return "jump on floor gave vy=%s, expected -520" % p.velocity.y
	p.free()
	return ""


func test_jump_not_buffered_in_air() -> String:
	var p = _make()
	p.on_floor = false
	p.jump()  # pressed in the air: must be ignored, not stored
	# Landing frame without a new jump press must not launch the player.
	var v: Vector2 = p.step_velocity(p.velocity, true, 0.016)
	if v.y < -EPS:
		return "buffered jump fired on landing, vy=%s" % v.y
	p.free()
	return ""


func test_gravity_accelerates_when_airborne() -> String:
	var p = _make()
	var v: Vector2 = p.step_velocity(Vector2.ZERO, false, 0.1)
	if absf(v.y - 140.0) > EPS:
		return "expected vy=140 after 0.1s gravity, got %s" % v.y
	p.free()
	return ""


func test_floor_stops_downward_velocity() -> String:
	var p = _make()
	var v: Vector2 = p.step_velocity(Vector2(0, 100), true, 0.1)
	if absf(v.y) > EPS:
		return "expected vy=0 on floor, got %s" % v.y
	p.free()
	return ""


func test_crouch_changes_box_and_keeps_feet() -> String:
	var p = _make()
	var rect: RectangleShape2D = p.get_shape_rect()
	var node: CollisionShape2D = p.get_shape_node()
	if rect.size != Vector2(40, 60):
		return "standing box should be 40x60, got %s" % rect.size
	var feet: float = node.position.y + rect.size.y * 0.5
	if absf(feet) > EPS:
		return "standing feet should be at origin, got %s" % feet

	p.set_crouch(true)
	if not p.crouching:
		return "crouching flag not set"
	if rect.size != Vector2(40, 30):
		return "crouched box should be 40x30, got %s" % rect.size
	feet = node.position.y + rect.size.y * 0.5
	if absf(feet) > EPS:
		return "crouched feet moved to %s" % feet

	p.set_crouch(false)
	if p.crouching:
		return "crouching flag not cleared"
	if rect.size != Vector2(40, 60):
		return "standing box not restored, got %s" % rect.size
	p.free()
	return ""


func test_handle_command_jump_and_turn() -> String:
	var p = _make()
	p.on_floor = true
	p.handle_command(&"jump", true)
	if absf(p.velocity.y - (-520.0)) > EPS:
		return "jump command did not jump, vy=%s" % p.velocity.y
	p.velocity = Vector2.ZERO
	p.on_floor = true
	p.handle_command(&"jump", false)
	if absf(p.velocity.y) > EPS:
		return "jump release should not jump, vy=%s" % p.velocity.y
	p.handle_command(&"turn", true)
	if p.direction != -1:
		return "turn command did not flip direction"
	p.handle_command(&"turn", false)
	if p.direction != -1:
		return "turn release should not flip direction"
	p.free()
	return ""


func test_handle_command_crouch_follows_pressed() -> String:
	var p = _make()
	p.handle_command(&"crouch", true)
	if not p.crouching:
		return "crouch pressed did not crouch"
	p.handle_command(&"crouch", false)
	if p.crouching:
		return "crouch released did not stand"
	p.free()
	return ""


func test_unknown_command_is_ignored() -> String:
	var p = _make()
	p.on_floor = true
	p.handle_command(&"dance", true)
	if p.direction != 1 or p.crouching or absf(p.velocity.y) > EPS:
		return "unknown command changed state"
	p.free()
	return ""
