# Geometry and wiring tests for the first stage (Task 3). The full play-through lives in
# tests/run_integration.gd, which runs the real main scene with physics frames.
extends RefCounted

const SPEED := 220.0
const JUMP_VELOCITY := 520.0
const GRAVITY := 1400.0
const STAND_H := 60.0
const CROUCH_H := 30.0


func _floors() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for r in Stage.SOLIDS:
		if is_equal_approx(r.position.y, Stage.GROUND_Y):
			out.append(r)
	out.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
	return out


func _on_floor(feet: Vector2) -> bool:
	for f in _floors():
		if feet.x >= f.position.x and feet.x <= f.end.x and is_equal_approx(feet.y, Stage.GROUND_Y):
			return true
	return false


func test_pit_is_narrower_than_jump_distance() -> String:
	var floors := _floors()
	var max_gap := 0.0
	for i in range(floors.size() - 1):
		max_gap = maxf(max_gap, floors[i + 1].position.x - floors[i].end.x)
	var reach := SPEED * 2.0 * JUMP_VELOCITY / GRAVITY
	if max_gap <= 0.0:
		return "no pit found in the floor"
	if max_gap != 100.0:
		return "pit is %s px, expected 100" % max_gap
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


func test_spawn_feet_are_on_or_just_above_the_floor() -> String:
	var sp := Stage.SPAWN
	if sp.y > Stage.GROUND_Y or Stage.GROUND_Y - sp.y > 40.0:
		return "SPAWN feet y %s is not just above the floor" % sp.y
	if not _on_floor(Vector2(sp.x, Stage.GROUND_Y)):
		return "SPAWN is not over a floor"
	return ""


func test_goal_contains_a_feet_point_on_the_floor() -> String:
	var feet := Vector2(Stage.GOAL.get_center().x, Stage.GROUND_Y)
	if not Stage.GOAL.has_point(Vector2(feet.x, Stage.GROUND_Y - 1.0)):
		return "GOAL does not contain a standing feet point"
	if not _on_floor(feet):
		return "GOAL is not over a floor"
	return ""


func test_key_is_left_of_spawn_and_reached_on_the_floor() -> String:
	if Stage.KEY_AREA.end.x > Stage.SPAWN.x:
		return "KEY_AREA is not left of SPAWN"
	if not Stage.KEY_AREA.has_point(Vector2(Stage.KEY_AREA.get_center().x, Stage.GROUND_Y - 1.0)):
		return "KEY_AREA does not contain a standing feet point"
	return ""


func test_dead_end_wall_is_beyond_the_key() -> String:
	for r in Stage.SOLIDS:
		if r.end.x <= Stage.KEY_AREA.position.x and r.size.y > 96.0:
			return ""
	return "no tall dead-end wall left of the key"


func test_colliders_match_solids() -> String:
	var s := Stage.new()
	s._ready()
	var bodies := 0
	for c in s.get_children():
		if c is StaticBody2D and c.get_child_count() == 1 and c.get_child(0) is CollisionShape2D:
			bodies += 1
	s.free()
	if bodies != Stage.SOLIDS.size():
		return "expected %d StaticBody2D colliders, got %d" % [Stage.SOLIDS.size(), bodies]
	return ""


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
