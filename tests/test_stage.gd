# Unit tests for game/stage.gd driven by the shared fixtures in tests/fixtures/.
# Positions are the actor's FEET. Stage is never added to the tree; it is freed after each test.
extends RefCounted

const FIX1 := "res://tests/fixtures/stage_01.json"
const FIX2 := "res://tests/fixtures/stage_02.json"
const FIX3 := "res://tests/fixtures/stage_03.json"


func _stage(path: String) -> Stage:
	var s := Stage.new()
	s.load_data(StageData.load_file(path))
	return s


func _counter(sig: Signal) -> Array:
	var box := [0]
	sig.connect(func() -> void: box[0] += 1)
	return box


func test_fixtures_validate() -> String:
	for p in [FIX1, FIX2, FIX3]:
		var d := StageData.load_file(p)
		if d == null:
			return "cannot load " + p
		if d.validate() != "":
			return "%s invalid: %s" % [p, d.validate()]
	return ""


func test_spawn_point_is_feet_on_the_floor_line() -> String:
	var s := _stage(FIX1)
	var sp := s.spawn_point()
	s.free()
	return "" if sp == Vector2(340, 520) else "spawn feet %s, expected (340, 520)" % str(sp)


func test_cell_of_feet_tolerates_a_hair_above_or_below_the_floor() -> String:
	var floor_y := 520.0
	for y in [floor_y - 3.0, floor_y - 0.4, floor_y, floor_y + 0.4]:
		if Stage.cell_of_feet(Vector2(140, y)) != Vector2i(3, 12):
			return "feet y=%s not in the row-12 cell" % y
	if Stage.cell_of_feet(Vector2(140, floor_y + 25.0)) == Vector2i(3, 12):
		return "feet far below the floor line should not stay in row 12"
	return ""


func test_one_collider_per_run_plus_two_walls() -> String:
	var d := StageData.load_file(FIX1)
	var s := Stage.new()
	s.load_data(d)
	var bodies := 0
	for c in s.get_children():
		if c is StaticBody2D:
			bodies += 1
	var want := Stage.solid_runs(d, "#").size() + 2
	s.free()
	return "" if bodies == want else "expected %d bodies, got %d" % [want, bodies]


func test_ceiling_leaves_exactly_one_row_for_the_crouch_tunnel() -> String:
	var d := StageData.load_file(FIX1)
	if d.rows[11][24] != "#" or d.rows[12][24] != "." or d.rows[13][24] != "#":
		return "ceiling / tunnel / floor cells at column 24 are wrong"
	return ""


func test_key_is_taken_on_the_key_cell() -> String:
	var s := _stage(FIX1)
	var taken := _counter(s.key_taken)
	s.check(Vector2(140, 520))  # cell (3, 12) = K
	s.free()
	return "" if taken[0] == 1 else "key signal count %d" % taken[0]


func test_key_pickup_does_not_depend_on_exact_floor_height() -> String:
	var s := _stage(FIX1)
	var taken := _counter(s.key_taken)
	s.check(Vector2(140, 519.0))
	s.free()
	return "" if taken[0] == 1 else "key not taken with feet 1 px above the floor"


func test_key_not_taken_when_airborne_above_it() -> String:
	var s := _stage(FIX1)
	var taken := _counter(s.key_taken)
	s.check(Vector2(140, 440))
	s.free()
	return "" if taken[0] == 0 else "key taken from the air"


func test_goal_requires_every_key() -> String:
	var s := _stage(FIX1)
	var cleared := _counter(s.cleared)
	s.check(Vector2(1780, 520))  # goal cell (44, 12) without the key
	if cleared[0] != 0 or s.is_cleared():
		s.free()
		return "goal cleared without the key"
	s.check(Vector2(140, 520))
	s.check(Vector2(1780, 520))
	var ok: bool = cleared[0] == 1 and s.is_cleared()
	s.free()
	return "" if ok else "goal with key did not clear"


func test_reset_restores_keys_and_clear_state() -> String:
	var s := _stage(FIX1)
	s.check(Vector2(140, 520))
	if not s.has_key():
		s.free()
		return "key not taken"
	s.reset()
	var ok := not s.has_key() and s.keys_taken() == 0 and not s.is_cleared()
	s.free()
	return "" if ok else "reset did not clear keys"


func test_spike_kills() -> String:
	var s := _stage(FIX2)
	var fell := _counter(s.fell)
	s.check(Vector2(420, 520))  # spike cell (10, 12)
	s.free()
	return "" if fell[0] == 1 else "spike did not kill (fell=%d)" % fell[0]


func test_below_the_grid_kills() -> String:
	var s := _stage(FIX2)
	var fell := _counter(s.fell)
	s.check(Vector2(100, 740))
	s.free()
	return "" if fell[0] == 1 else "falling below the grid did not kill"


func test_fire_is_deadly_only_while_on() -> String:
	var s := _stage(FIX3)
	var fell := _counter(s.fell)
	s.reset()
	s.tick(0.5)  # on (0-2 s)
	s.check(Vector2(420, 520))  # fire cell (10, 12)
	var on_kills: int = fell[0]
	s.reset()
	s.tick(2.5)  # off (2-4 s)
	s.check(Vector2(420, 520))
	var off_kills: int = fell[0] - on_kills
	s.free()
	if on_kills != 1:
		return "fire on did not kill"
	if off_kills != 0:
		return "fire off killed"
	return ""


func test_fire_cycle_is_four_seconds_from_level_start_and_respawn() -> String:
	var checks := [[0.0, true], [1.9, true], [2.0, false], [3.9, false], [4.0, true], [6.5, false], [8.1, true]]
	for c in checks:
		if Stage.fire_is_on(c[0]) != c[1]:
			return "fire_is_on(%s) should be %s" % [c[0], c[1]]
	var s := _stage(FIX3)
	s.tick(3.0)
	s.reset()
	var ok := s.clock() == 0.0 and s.fire_is_on_now()
	s.free()
	return "" if ok else "respawn reset did not restart the fire clock"


func test_stage_script_has_no_task_specific_references() -> String:
	var src := FileAccess.get_file_as_string("res://game/stage.gd")
	for bad in ["res://", "Player", "player", "voice", "Voice", "minigame"]:
		if src.contains(bad):
			return "stage.gd mentions '%s'" % bad
	return ""


func test_scripts_parse() -> String:
	for p in ["res://game/main.gd", "res://game/title_menu.gd", "res://game/touch_pad.gd", "res://game/player.gd"]:
		var s := load(p) as GDScript
		if s == null or not s.can_instantiate():
			return p + " does not parse"
	return ""
