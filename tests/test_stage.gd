# Tests for the first stage (Task 3). Physics numbers come from the first-playable plan.
extends RefCounted

const SPEED := 220.0
const JUMP_VELOCITY := 520.0
const GRAVITY := 1400.0
const HALF_W := 20.0
const STAND_H := 60.0
const CROUCH_H := 30.0
const JUMP_REACH := JUMP_VELOCITY * JUMP_VELOCITY / (2.0 * GRAVITY)
const DT := 1.0 / 60.0


func _floors() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for r in Stage.SOLIDS:
		if is_equal_approx(r.position.y, Stage.GROUND_Y):
			out.append(r)
	out.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
	return out


func test_pit_is_narrower_than_jump_distance() -> String:
	var floors := _floors()
	var max_gap := 0.0
	for i in range(floors.size() - 1):
		max_gap = maxf(max_gap, floors[i + 1].position.x - floors[i].end.x)
	var reach := SPEED * 2.0 * JUMP_VELOCITY / GRAVITY
	if max_gap <= 0.0:
		return "no pit found in the floor"
	if max_gap >= reach:
		return "pit %s px >= jump distance %s px" % [max_gap, reach]
	return ""


func test_low_ceiling_gap_fits_crouch_only() -> String:
	var found := 0
	for r in Stage.SOLIDS:
		if r.end.y < Stage.GROUND_Y:
			found += 1
			var gap := Stage.GROUND_Y - r.end.y
			if gap <= CROUCH_H or gap >= STAND_H:
				return "ceiling gap %s px is not between 30 and 60" % gap
	return "" if found > 0 else "no low ceiling found"


func test_spawn_is_just_above_a_solid() -> String:
	var sp := Stage.SPAWN
	var feet := sp.y + STAND_H / 2.0
	for r in Stage.SOLIDS:
		if sp.x >= r.position.x and sp.x <= r.end.x and feet <= r.position.y:
			if r.position.y - feet <= 40.0:
				return ""
	return "SPAWN is not above a solid"


func test_goal_sits_on_the_floor() -> String:
	var g := Stage.GOAL
	if not is_equal_approx(g.end.y, Stage.GROUND_Y):
		return "GOAL bottom is not on the floor"
	for f in _floors():
		if g.position.x >= f.position.x and g.end.x <= f.end.x:
			return ""
	return "GOAL is not over a floor"


func test_dead_end_wall_is_behind_spawn() -> String:
	for r in Stage.SOLIDS:
		if r.end.x <= Stage.SPAWN.x and r.size.y > JUMP_REACH:
			return ""
	return "no tall wall behind SPAWN"


func test_stage_does_not_reference_other_task_files() -> String:
	var src := FileAccess.get_file_as_string("res://game/stage.gd")
	for bad in ["res://", "player", "Player", "voice", "Voice", "minigame"]:
		if src.contains(bad):
			return "stage.gd mentions '%s'" % bad
	return ""


func test_main_script_still_parses() -> String:
	var s := load("res://game/main.gd") as GDScript
	if s == null or not s.can_instantiate():
		return "game/main.gd does not parse"
	return ""


# --- Simulation: is the stage completable with auto-run + jump + crouch? ---

func _first_hit(c: Vector2, h: float) -> int:
	var box := Rect2(c.x - HALF_W, c.y - h / 2.0, HALF_W * 2.0, h)
	for i in range(Stage.SOLIDS.size()):
		if box.intersects(Stage.SOLIDS[i]):
			return i
	return -1


# policy(x, on_floor) -> Vector2(jump 0/1, crouch 0/1). Returns "cleared", "fell" or "timeout".
func _simulate(policy: Callable) -> String:
	var pos := Stage.SPAWN
	var vel := Vector2.ZERO
	var crouched := false
	var on_floor := false
	for _i in range(int(20.0 / DT)):
		var cmd: Vector2 = policy.call(pos.x, on_floor)
		var want_crouch := cmd.y > 0.5
		if want_crouch and not crouched:
			crouched = true
			pos.y += (STAND_H - CROUCH_H) / 2.0
		elif crouched and not want_crouch:
			var up := pos.y - (STAND_H - CROUCH_H) / 2.0
			if _first_hit(Vector2(pos.x, up), STAND_H) < 0:
				crouched = false
				pos.y = up
		var h := CROUCH_H if crouched else STAND_H
		if cmd.x > 0.5 and on_floor:
			vel.y = -JUMP_VELOCITY
			on_floor = false
		vel.y += GRAVITY * DT
		var nx := pos.x + SPEED * DT
		if _first_hit(Vector2(nx, pos.y), h) < 0:
			pos.x = nx
		var ny := pos.y + vel.y * DT
		var hit := _first_hit(Vector2(pos.x, ny), h)
		if hit < 0:
			pos.y = ny
			on_floor = false
		else:
			var s: Rect2 = Stage.SOLIDS[hit]
			if vel.y > 0.0:
				pos.y = s.position.y - h / 2.0
				on_floor = true
			else:
				pos.y = s.end.y + h / 2.0
			vel.y = 0.0
		if Stage.GOAL.has_point(pos):
			return "cleared"
		if pos.y > Stage.KILL_Y:
			return "fell"
	return "timeout"


func test_route_is_completable_with_jump_and_crouch() -> String:
	var good := func(x: float, f: bool) -> Vector2:
		var jump := f and x >= 700.0 and x <= 760.0
		var crouch := x >= 955.0 and x <= 1400.0
		return Vector2(1.0 if jump else 0.0, 1.0 if crouch else 0.0)
	var r := _simulate(good)
	return "" if r == "cleared" else "expected cleared, got " + r


func test_without_jump_the_pit_is_fatal() -> String:
	var no_jump := func(x: float, _f: bool) -> Vector2:
		var crouch := x >= 955.0 and x <= 1400.0
		return Vector2(0.0, 1.0 if crouch else 0.0)
	var r := _simulate(no_jump)
	return "" if r == "fell" else "expected fell, got " + r


func test_without_crouch_the_ceiling_blocks() -> String:
	var no_crouch := func(x: float, f: bool) -> Vector2:
		var jump := f and x >= 700.0 and x <= 760.0
		return Vector2(1.0 if jump else 0.0, 0.0)
	var r := _simulate(no_crouch)
	return "" if r == "timeout" else "expected blocked (timeout), got " + r
