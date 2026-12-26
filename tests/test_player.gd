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
	if absf(p.velocity.y - (-420.0)) > EPS:
		return "small jump gave vy=%s, expected -420" % p.velocity.y
	p.free()
	return ""


func test_jump_not_buffered_in_air() -> String:
	var p = _make()
	# Airborne frames, then a jump press while in the air.
	p.tick(0.016, false)
	p.jump()
	# Land and run several frames with no new press: no jump may fire.
	for i in 10:
		p.tick(0.016, true)
		if p.velocity.y < -EPS:
			return "buffered jump fired on frame %d, vy=%s" % [i, p.velocity.y]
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
	if absf(p.velocity.y - (-420.0)) > EPS:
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


# Ceiling case: floor at y=0, ceiling 45px above the floor. The 60px standing
# box would overlap it; the 30px crouched box would not. Real physics cannot be
# stepped from this runner, so the overlap result is injected via try_stand(blocked).

func test_release_under_ceiling_stays_crouched() -> String:
	var p = _make()
	p.set_crouch(true)
	p.release_crouch()
	p.try_stand(true)  # ceiling overlaps the standing box
	if not p.crouching:
		return "stood up into a ceiling"
	if p.get_shape_rect().size != Vector2(40, 30):
		return "box changed while blocked, got %s" % p.get_shape_rect().size
	p.free()
	return ""


func test_stands_after_leaving_ceiling() -> String:
	var p = _make()
	p.set_crouch(true)
	p.release_crouch()
	p.try_stand(true)
	p.try_stand(true)
	if not p.crouching:
		return "stood while still blocked"
	p.try_stand(false)  # clear of the ceiling now
	if p.crouching:
		return "did not stand once clear"
	if p.get_shape_rect().size != Vector2(40, 60):
		return "standing box not restored, got %s" % p.get_shape_rect().size
	p.free()
	return ""


func test_crouch_press_cancels_pending_standup() -> String:
	var p = _make()
	p.set_crouch(true)
	p.release_crouch()
	p.try_stand(true)  # pending, blocked
	p.set_crouch(true)  # pressed again
	p.try_stand(false)  # would have stood, but the request was cancelled
	if not p.crouching:
		return "pending stand-up not cancelled by crouch press"
	p.free()
	return ""


func test_set_crouch_false_stands_when_clear() -> String:
	var p = _make()
	p.set_crouch(true)
	p.set_crouch(false)  # no tree, so nothing blocks
	if p.crouching or p.get_shape_rect().size != Vector2(40, 60):
		return "set_crouch(false) did not stand when clear"
	p.free()
	return ""


func test_stop_holds_horizontal_speed_zero_but_gravity_applies() -> String:
	var p = _make()
	p.handle_command(&"stop", true)
	var v: Vector2 = p.step_velocity(Vector2.ZERO, false, 0.1)
	if absf(v.x) > EPS:
		return "stop held but vx=%s" % v.x
	if v.y <= 0.0:
		return "gravity did not apply while stopped (vy=%s)" % v.y
	p.handle_command(&"stop", false)
	v = p.step_velocity(Vector2.ZERO, true, 0.016)
	if absf(v.x - 220.0) > EPS:
		return "after release expected vx=220, got %s" % v.x
	p.free()
	return ""


func test_release_held_clears_stop_and_crouch() -> String:
	var p = _make()
	p.handle_command(&"stop", true)
	p.set_crouch(true)
	p.release_held()
	if p.stopped or p.crouching:
		return "release_held left stopped=%s crouching=%s" % [p.stopped, p.crouching]
	p.free()
	return ""


func test_reset_for_respawn_clears_everything() -> String:
	var p = _make()
	p.turn()
	p.handle_command(&"stop", true)
	p.set_crouch(true)
	p.reset_for_respawn(Vector2(100, 500))
	if p.direction != 1 or p.stopped or p.crouching or p.position != Vector2(100, 500):
		return "respawn left direction=%s stopped=%s crouching=%s pos=%s" % [p.direction, p.stopped, p.crouching, p.position]
	p.free()
	return ""


func test_big_jump_command_uses_big_velocity() -> String:
	var p = _make()
	p.on_floor = true
	p.handle_command(&"big_jump", true)
	if absf(p.velocity.y - (-620.0)) > EPS:
		return "big jump gave vy=%s, expected -620" % p.velocity.y
	p.free()
	return ""


func test_pose_rules() -> String:
	var cases := [
		[[true, false, false, 220.0], &"run"],
		[[true, false, false, 0.0], &"idle"],
		[[true, true, false, 0.0], &"crouch"],
		[[true, false, true, 0.0], &"stop"],
		[[true, false, true, 220.0], &"stop"],
		[[false, false, false, 220.0], &"jump"],
		[[false, true, false, 0.0], &"jump"],
	]
	for c in cases:
		var a: Array = c[0]
		var got: StringName = PlayerScript.pose_for(a[0], a[1], a[2], a[3])
		if got != c[1]:
			return "pose_for(%s) = %s, expected %s" % [a, got, c[1]]
	return ""


func test_jump_emits_only_when_it_starts() -> String:
	var p = _make()
	var box := [0]
	p.jumped.connect(func() -> void: box[0] += 1)
	p.on_floor = true
	p.jump()
	p.jump() # in the air now: dropped, no second jump
	p.free()
	if box[0] != 1:
		return "jumped should fire once for one jump, fired %d times" % box[0]
	return ""


func test_jump_signal_does_not_change_the_jump() -> String:
	var p = _make()
	p.on_floor = true
	p.jump(PlayerScript.JUMP_BIG)
	var ok: bool = p.velocity.y == PlayerScript.JUMP_BIG and not p.on_floor
	p.free()
	return "" if ok else "the jump velocity must be unchanged by the new signal"
