# One scenario per gimmick character: the character's own effect, without a physics world.
extends RefCounted

const DT := 1.0 / 60.0

var w: GimmickWorld
var s: Stage
var p: Player
var g: Gimmick
var deaths := 0


func _open(id: String) -> void:
	var d := StageData.new()
	for y in StageData.ROWS:
		d.rows.append("#".repeat(40) if y >= 16 else ".".repeat(40))
	d.rows[15] = "..S" + ".".repeat(35) + "G."
	d.actors = [{"id": id, "x": 10, "y": 15}]
	s = Stage.new()
	s.load_data(d)
	w = GimmickWorld.new()
	w.reset(s)
	g = w.gimmicks[0]
	p = Player.new()
	p.position = Vector2(100, 640)
	p.on_floor = true
	deaths = 0
	s.fell.connect(func() -> void: deaths += 1)


func _run(seconds: float) -> void:
	for i in int(ceil(seconds / DT)):
		s.tick(DT)
		w.update(DT, p)


func _say(cmd: StringName) -> void:
	w.voice(cmd, true)
	p.handle_command(cmd, true)
	w.voice(cmd, false)


## Puts the player on the character's head, falling.
func _stomp() -> void:
	p.position = Vector2(g.position.x, g.rect().position.y + 4)
	p.velocity = Vector2(0, 100)


func _ride(dx := 0.0) -> void:
	p.position = Vector2(g.position.x + dx, g.rect().position.y)
	p.velocity = Vector2.ZERO
	p.on_floor = true


func _at(dx: float, dy := 0.0) -> void:
	p.position = g.position + Vector2(dx, dy)


## Runs one scenario and frees the nodes. Returns "" or what failed.
func _check(id: String, scenario: Callable) -> String:
	_open(id)
	var ok: bool = scenario.call()
	w.free()
	s.free()
	p.free()
	return "" if ok else "%s did not behave" % id


func test_every_character_is_registered_and_runs() -> String:
	if GimmickRegistry.ids().size() != 50:
		return "expected 50"
	for id in GimmickRegistry.ids():
		var err := _check(id, func() -> bool:
			_at(-40)
			for i in 20:
				_say([&"jump", &"big_jump", &"crouch", &"turn", &"stop"][i % 5])
				_run(0.4)
			return g is Gimmick)
		if err != "":
			return err
	return ""


func test_stage_data_keeps_actors_and_rejects_unknown_ones() -> String:
	var d := StageData.new()
	for y in StageData.ROWS:
		d.rows.append(".".repeat(32))
	d.rows[3] = "S" + ".".repeat(30) + "G"
	d.actors = [{"id": "spring_frog", "x": 4, "y": 3}]
	var back := StageData.from_text(d.to_text())
	if back.validate() != "" or back.actors != d.actors:
		return "round trip"
	d.actors = [{"id": "nobody", "x": 4, "y": 3}]
	return "" if d.validate() != "" else "unknown id accepted"


func test_checkpoint_moves_the_restart_point() -> String:
	var d := StageData.new()
	for y in StageData.ROWS:
		d.rows.append("#".repeat(40) if y >= 16 else ".".repeat(40))
	d.rows[15] = "..S" + ".".repeat(16) + "C" + ".".repeat(18) + "G."
	var st := Stage.new()
	st.load_data(d)
	var start := st.spawn_point()
	st.check(StageData.feet(Vector2i(25, 15)))
	st.reset()
	var after := st.spawn_point()
	st.load_data(d)
	var again := st.spawn_point()
	st.free()
	return "" if after == StageData.feet(Vector2i(19, 15)) and again == start else "restart %s" % after


func test_keys_survive_a_fall_after_a_checkpoint() -> String:
	var d := StageData.new()
	for y in StageData.ROWS:
		d.rows.append("#".repeat(40) if y >= 16 else ".".repeat(40))
	d.rows[15] = "..S..K...." + ".".repeat(9) + "C" + "....K" + ".".repeat(13) + "G."
	var st := Stage.new()
	st.load_data(d)
	for x in [5, 19, 24]:
		st.check(StageData.feet(Vector2i(x, 15)))
	st.reset()
	var kept := st.keys_taken()
	st.load_data(d)
	var fresh := st.keys_taken()
	st.free()
	return "" if kept == 1 and fresh == 0 else "kept %d, fresh %d" % [kept, fresh]


func test_far_characters_sleep() -> String:
	return _check("marching_duck", func() -> bool:
		p.position = Vector2(3000, 640); var x := g.position.x; _run(1.0); _say(&"turn")
		return g.position.x == x and g.dir == 1.0)


func test_editor_places_and_undoes_actors() -> String:
	var m := EditorModel.blank()
	m.begin_action()
	m.set_actor(5, 5, "spring_frog")
	m.end_action()
	if m.actor_at(5, 5) != "spring_frog" or m.to_stage().actors.size() != 1:
		return "not placed"
	m.undo()
	return "" if m.actor_at(5, 5) == "" else "not undone"


func test_bounce() -> String:
	var e := _check("spring_frog", func() -> bool:
		_stomp(); _run(DT); return p.velocity.y < -600)
	e += _check("balloon_pig", func() -> bool:
		_ride(); var y := g.position.y; _run(1.0); return g.position.y < y - 30)
	e += _check("sneeze_elephant", func() -> bool:
		_at(-60); p.stopped = true; _run(1.1); return p.velocity.y < -400)
	e += _check("seesaw_man", func() -> bool:
		_ride(-40); _run(0.7); return p.velocity.y < -700)
	e += _check("cannon_penguin", func() -> bool:
		_at(0); _run(0.1); var caught := p.held; _say(&"jump"); _run(DT); return caught and not p.held and p.velocity.y < -300)
	return e


func test_ride() -> String:
	var e := _check("slow_turtle", func() -> bool:
		_ride(); var x := p.position.x; _run(1.0); return p.position.x > x + 50)
	e += _check("ferry_whale", func() -> bool:
		var x := g.position.x; _run(2.0); return g.position.x > x + 100)
	e += _check("sleepy_donkey", func() -> bool:
		var x := g.position.x; _run(0.5); var slept := g.position.x == x; _say(&"jump"); _run(0.5); return slept and g.position.x > x + 50)
	e += _check("hanging_bat", func() -> bool:
		_at(0, 20); _run(0.5); var held := p.held; _say(&"crouch"); _run(DT); return held and not p.held)
	e += _check("rolling_armadillo", func() -> bool:
		_say(&"turn"); _ride(); var x := g.position.x; _run(0.5); return g.position.x < x - 50)
	return e


func test_footing() -> String:
	var e := _check("ladder_giraffe", func() -> bool:
		_at(-100); p.stopped = true; _run(1.1); return g.extra.size() == 3)
	e += _check("stacked_daruma", func() -> bool:
		_at(-40); p.set_crouch(true); _run(DT); return g.count == 3 and g.size.y == 90)
	e += _check("bridge_snake", func() -> bool:
		_say(&"jump"); _run(1.0); var long := g.size.x; _run(4.0); return long > 150 and g.size.x == 40)
	e += _check("freeze_goldfish", func() -> bool:
		_run(0.5); var up := g.position.y < g.home.y - 40 and g.body == null; w.voice(&"stop", true); _run(DT); return up and g.body != null)
	e += _check("shy_hedgehog", func() -> bool:
		_ride(); _run(0.1); var safe := deaths == 0; _say(&"jump"); _ride(); _run(DT); return safe and deaths > 0)
	return e


func test_listen() -> String:
	var e := _check("sleeping_dog", func() -> bool:
		_at(-20); _run(0.2); var safe := deaths == 0; _say(&"jump"); _run(DT); return safe and deaths > 0)
	e += _check("shy_flower", func() -> bool:
		_run(0.1); var open := g.body != null; _say(&"jump"); _run(0.8); var still := g.body != null; _run(1.0); var closed := g.body == null; _run(1.5)
		return open and still and closed and g.body != null)
	e += _check("choir_frog", func() -> bool:
		_say(&"jump"); var made := g.extra.size() == 3; _run(3.2); return made and g.extra.is_empty())
	e += _check("big_ear_owl", func() -> bool:
		_at(-100); _run(DT); var shut := g.door != null
		for i in 3:
			_say(&"jump")
		_run(DT)
		return shut and g.door == null)
	e += _check("sleeping_sumo", func() -> bool:
		var x := g.position.x; _say(&"jump"); var stayed := g.position.x == x; _say(&"big_jump"); return stayed and g.position.x > x)
	return e


func test_mimic() -> String:
	var e := _check("mimic_parrot", func() -> bool:
		_say(&"jump"); _run(1.5); var shut := g.door != null; _say(&"big_jump"); _run(1.5); return shut and g.door == null)
	e += _check("contrary_monkey", func() -> bool:
		_say(&"big_jump"); _run(1.5); var shut := g.door != null; _say(&"jump"); _run(1.5); return shut and g.door == null)
	e += _check("shadow_clone", func() -> bool:
		p.position = g.home; _run(3.2); p.position = g.home + Vector2(240, 0); _run(0.1); return g.door == null)
	e += _check("marching_duck", func() -> bool:
		_say(&"turn"); var x := g.position.x; _run(0.5); return g.position.x < x - 30)
	e += _check("daruma_watcher", func() -> bool:
		_at(-150); p.stopped = true; _run(4.0); var safe := deaths == 0; p.stopped = false; _run(4.0); return safe and deaths > 0)
	return e


func test_breaker() -> String:
	var e := _check("charging_boar", func() -> bool:
		_at(-150); _run(0.1); p.position.y -= 200; _run(0.1); p.position = Vector2(20, 300)
		g.dir = 1.0; _run(1.0); return g.door == null and g.state == 2)
	e += _check("digging_mole", func() -> bool:
		var x := g.position.x; _stomp(); _run(1.2); return g.position.x > x + 100 and g.extra.size() == 1)
	e += _check("strong_ant", func() -> bool:
		var a := g.extra[0].position.x; _run(2.6); return g.extra[0].position.x > a)
	e += _check("hungry_goat", func() -> bool:
		_at(120); _run(6.0); return g.door == null)
	e += _check("fire_octopus", func() -> bool:
		var was := s.fire_is_on_now(); _stomp(); _run(DT); return was and not s.fire_is_on_now())
	return e


func test_chase() -> String:
	var e := _check("thief_cat", func() -> bool:
		_at(0); p.direction = -1; g.dir = 1.0; _run(DT); return g.door == null)
	e += _check("lost_chick", func() -> bool:
		_at(0); _run(DT); p.position.x = g.home.x + 300; _run(2.0); return g.door == null)
	e += _check("pushy_rooster", func() -> bool:
		_at(60); _run(0.6); p.stopped = true; _run(0.2); return not p.stopped and p.velocity.y < -300)
	e += _check("shy_ghost", func() -> bool:
		_at(-150); p.direction = 1; _run(0.5); var still := g.position == g.home and g.body != null
		p.direction = -1; _run(0.5); return still and g.position.x < g.home.x)
	e += _check("tag_boy", func() -> bool:
		var shut := g.door != null; _at(0); _run(DT); _at(-100); _run(0.2); var open := g.door == null; _run(5.5)
		return shut and open and g.door != null)
	return e


func test_body() -> String:
	var e := _check("shrink_doctor", func() -> bool:
		_at(0); _run(DT); var small := p.get_shape_rect().size.y < 40; _at(-200); _run(6.2); return small and not p.shrunk)
	e += _check("gravity_clown", func() -> bool:
		_at(0); _run(DT); var v := p.step_velocity(Vector2.ZERO, false, 0.1); return v.y < 0)
	e += _check("hasty_clock", func() -> bool:
		_at(0); _run(DT); return p.step_velocity(Vector2.ZERO, false, DT).x > 300)
	e += _check("heavy_jizo", func() -> bool:
		_at(0); _run(DT); var heavy := p.jump_mult < 1.0; p.position.x = g.home.x + 170; _run(DT)
		return heavy and g.door == null and p.jump_mult == 1.0)
	e += _check("swap_witch", func() -> bool:
		_at(0); _run(DT); p.on_floor = true; _say(&"jump"); return p.velocity.y == Player.JUMP_BIG)
	return e


func test_field() -> String:
	var e := _check("fan_lady", func() -> bool:
		_at(-100); _run(DT); var pushed := p.wind < 0; p.set_crouch(true); _run(DT); return pushed and p.wind == 0)
	e += _check("rain_maker", func() -> bool:
		p.position = Vector2(g.home.x, g.home.y + 160); _run(1.0); p.position.y = g.home.y + 160; _run(DT); return g._water > 20)
	e += _check("electric_eel", func() -> bool:
		_run(DT); var dark: bool = g.extra[0].get_child(0).disabled; _say(&"jump"); _run(DT); return dark and not g.extra[0].get_child(0).disabled)
	e += _check("signal_robot", func() -> bool:
		_at(-100); p.stopped = true; _run(5.0); var safe := deaths == 0; p.stopped = false; _run(4.0); return safe and deaths > 0)
	e += _check("conductor", func() -> bool:
		_run(0.1); var a := g.extra[0].position.x; _run(1.2); return g.extra[0].position.x != a)
	return e


func test_odd() -> String:
	var e := _check("toll_keeper", func() -> bool:
		_at(-80); _run(DT); _say(&"jump"); _say(&"crouch"); var shut := g.door != null; _say(&"big_jump"); return shut and g.door == null)
	e += _check("mail_pigeon", func() -> bool:
		_at(0); _run(DT); p.position.x = g.home.x + 300; _run(DT); return g.door == null)
	e += _check("lying_sign", func() -> bool:
		return (g as Node2D).rotation == (0.0 if g.truthful else 0.12))
	e += _check("photographer", func() -> bool:
		_at(-60); p.set_crouch(true); _run(1.0); return g.extra.size() == 3)
	e += _check("giant_catfish", func() -> bool:
		_at(0); _run(0.2); var eaten := p.held; _run(2.0); return eaten and not p.held and p.position.x > g.home.x + 300)
	return e
