# Plays every gimmick character in the real game: real scene and physics, input only through the five
# voice commands. Usage: godot --headless --fixed-fps 60 -s tests/play/play_gimmicks.gd [-- id ...]
# With a display and `-- --shots=DIR`, saves a picture of each result.
extends SceneTree

const J := &"jump"
const B := &"big_jump"
const C := &"crouch"
const T := &"turn"
const S := &"stop"

var main
var p: Player
var g: Gimmick
var deaths := 0
var best_y := 9999.0  ## highest place stood on
var frames := 0
var shots := ""
var o := 0.0        ## left edge of the section being played
var cur := ""       ## id of the character being played
var cleared := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
		else:
			only.append(a)
	GameMain.require_calibration = false
	GameMain.use_saved_calibration = false
	var failed := 0
	for id in GimmickRegistry.ids():
		if not only.is_empty() and not only.has(id):
			continue
		await _start(id)
		var ok: bool = await _play(id)
		if not ok:
			failed += 1
		print("%s %s x=%d y=%d deaths=%d highest=%d" % ["PASS" if ok else "FAIL", id, p.position.x, p.position.y, deaths, best_y])
		if shots != "":
			await process_frame
			await process_frame
			root.get_texture().get_image().save_png("%s/%02d.png" % [shots, GimmickRegistry.index_of(id) + 1])
		main.queue_free()
		await process_frame
		await physics_frame
	var listing: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/play/stage_sections.json"))
	var bases: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/play/base_inputs.json"))
	for no in range(1, GameMain.STAGE_COUNT + 1):
		if not only.is_empty() and not only.has("stage%d" % no):
			continue
		cur = ""
		o = 0.0
		await _start_data(StageData.load_file("res://stages/stage_%02d.json" % no))
		await _play_stage(listing[str(no)], bases.get("stage_%02d.json" % no, []), no)
		var done := cleared and deaths == 0
		if not done:
			failed += 1
		print("%s stage%d x=%d deaths=%d seconds=%.1f" % ["PASS" if done else "FAIL", no, p.position.x, deaths, frames / 60.0])
		main.queue_free()
		await process_frame
		await physics_frame
	print("play failed=", failed)
	quit(1 if failed > 0 else 0)


func _stage_for(id: String) -> StageData:
	var d := StageData.new()
	var rows: Array = []
	for y in StageData.ROWS:
		rows.append(("#" if y >= 16 else ".").repeat(48))
	var put := func(x: int, y: int, ch: String, n := 1) -> void:
		rows[y] = rows[y].substr(0, x) + ch.repeat(n) + rows[y].substr(x + n)
	put.call(2, 15, "S")
	put.call(46, 15, "G")
	match id:
		"bridge_snake":
			put.call(10, 16, ".", 5)
			put.call(10, 17, ".", 5)
		"fire_octopus":
			put.call(14, 15, "F")
		"shrink_doctor":
			put.call(14, 14, "#", 5)
			put.call(14, 13, "#", 5)
			put.call(14, 12, "#", 5)
		"gravity_clown":
			put.call(0, 10, "#", 48)
	for r in rows:
		d.rows.append(r)
	d.actors = [{"id": id, "x": 10, "y": 15}]
	return d


func _start(id: String) -> void:
	await _start_data(_stage_for(id))


func _start_data(data: StageData) -> void:
	GameMain.test_stage = data
	main = load("res://game/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	await physics_frame
	p = main.get_player()
	g = main._gimmicks.gimmicks[0]
	cleared = false
	main.get_stage().fell.disconnect(main._on_fell)
	main.get_stage().cleared.connect(func() -> void: cleared = true)
	deaths = 0
	best_y = 9999.0
	frames = 0
	main.get_stage().fell.connect(func() -> void:
		deaths += 1
		if deaths <= 3:
			print("  died near ", p.position.round(), " at ", frames / 60.0, "s")
		main._on_fell())


# ---- controls ----

func tick() -> void:
	await physics_frame
	frames += 1
	# A respawn rebuilds the characters: follow the new one.
	for c in main._gimmicks.gimmicks:
		if c.id == cur or cur == "":
			g = c
			break
	if p.is_on_floor():
		best_y = minf(best_y, p.position.y)


func wait(seconds: float) -> void:
	for i in int(seconds * 60):
		await tick()


## Waits until the condition holds. False on timeout.
func until(cond: Callable, seconds := 8.0) -> bool:
	for i in int(seconds * 60):
		if cond.call():
			return true
		await tick()
	return false


func press(cmd: StringName) -> void:
	main._on_command(cmd, true)


func release(cmd: StringName) -> void:
	main._on_command(cmd, false)


func say(cmd: StringName) -> void:
	press(cmd)
	await tick()
	release(cmd)


func at(x: float) -> bool:
	return await until(func() -> bool: return p.position.x >= o + x, 20.0)


## Jumps so as to come down at x on something `h` pixels above the floor.
func hop(x: float, h: float, cmd: StringName = J) -> void:
	var v := 420.0 if cmd == J else 620.0
	var air := (v + sqrt(maxf(0.0, v * v - 2.0 * 1400.0 * h))) / 1400.0
	await at(x - 220.0 * air)
	await say(cmd)


## hop() and then hold "え" once over the spot, to stay on it.
func board(x: float, h: float, cmd: StringName = J) -> void:
	await hop(x, h, cmd)
	await at(x - 6.0)
	press(S)


## Small jumps whenever on the floor, until standing at or above `y`.
func climb(y: float, seconds := 5.0) -> bool:
	for i in int(seconds * 60):
		if p.is_on_floor():
			if p.position.y <= y + 1.0:
				return true
			await say(J)
		await tick()
	return false


# ---- one scenario per character ----

func _play(id: String) -> bool:
	match id:
		"spring_frog":
			await hop(420, 30)
			return await until(func() -> bool: return p.position.y < 480, 2.0)
		"balloon_pig":
			await board(420, 40)
			return await until(func() -> bool: return p.position.y < 500 and p.is_on_floor(), 4.0)
		"sneeze_elephant":
			await at(358)
			press(S)
			var ok := await until(func() -> bool: return p.position.y < 590, 3.0)
			release(S)
			return ok and await at(700)
		"seesaw_man":
			await board(385, 20)
			return await until(func() -> bool: return p.position.y < 450, 3.0)
		"cannon_penguin":
			var ok := await until(func() -> bool: return p.held)
			await wait(0.3)
			await say(J)
			return ok and await until(func() -> bool: return p.position.x > o + 650 or p.position.y < 450, 2.0)
		"slow_turtle":
			await board(420, 40)
			await wait(3.0)
			return p.position.x > o + 560 and p.position.y < 610
		"ferry_whale":
			await until(func() -> bool: return g.position.x < o + 450 and fmod(g.t, 8.0) > 7.0, 10.0) if false else await board(450, 40)
			return await until(func() -> bool: return p.position.y < 450, 10.0)
		"sleepy_donkey":
			await board(492, 40)  # the jump wakes it: aim ahead
			await wait(1.5)
			return p.position.x > o + 600 and p.position.y < 610
		"hanging_bat":
			await at(360)
			await say(J)
			var ok := await until(func() -> bool: return p.held, 2.0)
			await wait(1.0)
			await say(C)
			await wait(1.0)
			return ok and not p.held and p.position.x > o + 500 and p.position.y > 630
		"rolling_armadillo":
			await board(420, 44)
			await wait(2.0)
			return p.position.x > o + 600 and p.position.y < 610
		"ladder_giraffe":
			await at(290)
			press(S)
			await wait(1.5)
			release(S)
			return await climb(520)
		"stacked_daruma":
			await at(375)
			press(S)
			for i in 4:
				await say(C)
				await wait(0.7)
			release(S)
			return g.count == 1
		"bridge_snake":
			await at(330)
			for i in 4:
				await say(C)
				await wait(0.6)
			return deaths == 0 and p.position.x > o + 650
		"freeze_goldfish":
			await at(320)
			press(S)
			await until(func() -> bool: return g.position.y > 615, 3.0)
			release(S)
			await hop(420, 25, B)
			await at(412)
			press(S)
			await wait(1.0)
			return p.is_on_floor() and p.position.y < 630
		"shy_hedgehog":
			await hop(400, 40)
			var ok := await until(func() -> bool: return p.is_on_floor() and p.position.y < 610, 2.0)
			await at(550)
			return ok and deaths == 0
		"sleeping_dog":
			await at(298)
			await say(B)
			await at(600)
			return deaths == 0
		"shy_flower":
			await wait(0.0)
			await hop(420, 40)
			return await until(func() -> bool: return p.is_on_floor() and absf(p.position.y - 600) < 3, 2.0)
		"choir_frog":
			await at(250)
			await say(C)
			await hop(510, 80, B)
			return await until(func() -> bool: return p.is_on_floor() and p.position.y < 570, 2.0)
		"big_ear_owl":
			await at(300)
			for i in 3:
				await say(C)
				await wait(0.1)
			return await at(620)
		"sleeping_sumo":
			await at(250)
			await say(B)
			return await at(650)
		"mimic_parrot", "contrary_monkey":
			await at(250)
			await say(B if id == "mimic_parrot" else J)
			return await at(650)
		"shadow_clone":
			await at(656)
			press(S)
			var ok := await until(func() -> bool: return g.door == null, 6.0)
			release(S)
			return ok and await at(850)
		"marching_duck":
			await until(func() -> bool: return p.position.x >= g.position.x + 90.0 * 0.49 - 106.0)
			await say(J)
			await until(func() -> bool: return p.position.x >= g.position.x - 6.0, 2.0)
			press(S)
			await wait(2.0)
			return p.position.x > o + 580 and p.position.y < 620
		"daruma_watcher":
			var holding := false
			for i in 600:
				var look := fmod(g.t, 4.0) >= 2.6
				if look != holding:
					holding = look
					if look:
						press(S)
					else:
						release(S)
				if p.position.x > o + 700:
					break
				await tick()
			return deaths == 0 and p.position.x > o + 700
		"charging_boar":
			await until(func() -> bool: return g.state == 1 and absf(p.position.x - g.position.x) < 190)
			await say(B)
			await at(590)
			await until(func() -> bool: return g.state == 0, 4.0)
			await say(T)
			await until(func() -> bool: return g.state == 1 and absf(p.position.x - g.position.x) < 190)
			await say(B)
			var ok := await until(func() -> bool: return g.door == null, 4.0)
			await say(T)
			return ok and await at(700) and deaths == 0
		"digging_mole":
			await hop(420, 20)
			return await until(func() -> bool: return g.state == 2, 3.0)
		"strong_ant":
			await at(320)
			press(S)
			await until(func() -> bool: return g.count == 0 and fmod(g.timer, 10.0) < 0.1, 12.0)
			release(S)
			await hop(520, 80, B)
			return await until(func() -> bool: return p.is_on_floor() and p.position.y < 570, 2.0)
		"hungry_goat":
			var ok := await until(func() -> bool: return g.door == null, 10.0)
			return ok and await at(700)
		"fire_octopus":
			await hop(420, 30)
			# Cross while the pillar would be burning, so only the octopus's water can save us.
			await at(500)
			press(S)
			await until(func() -> bool: return fmod(main.get_stage().clock(), 4.0) < 0.2, 5.0)
			release(S)
			await at(660)
			return deaths == 0
		"thief_cat":
			var behind := await until(func() -> bool: return g.position.x < p.position.x - 100, 6.0)
			await say(T)
			var ok := await until(func() -> bool: return g.door == null, 4.0)
			await say(T)
			return behind and ok and await at(780)
		"lost_chick":
			return await at(800) and g.door == null
		"pushy_rooster":
			await at(520)
			press(S)
			var ok := await until(func() -> bool: return p.position.y < 600, 3.0)
			release(S)
			return ok and await at(700)
		"shy_ghost":
			await board(420, 40)
			await wait(1.0)
			return p.position.y < 610 and p.is_on_floor()
		"tag_boy":
			return await at(700) and deaths == 0
		"shrink_doctor":
			return await at(800)
		"gravity_clown":
			var up := await until(func() -> bool: return p.is_on_floor() and p.position.y < 520, 4.0)
			var down := await until(func() -> bool: return p.is_on_floor() and p.position.y > 630, 10.0)
			return up and down and deaths == 0
		"hasty_clock":
			await at(440)
			var x := p.position.x
			await wait(1.0)
			return p.position.x - x > 340
		"heavy_jizo":
			return await at(700) and g.door == null
		"swap_witch":
			await at(500)
			await say(J)
			return await until(func() -> bool: return p.position.y < 530, 1.0)
		"fan_lady":
			await at(130)
			press(C)
			var ok := await at(470)
			release(C)
			return ok
		"rain_maker":
			await at(420)
			press(S)
			return await until(func() -> bool: return p.position.y < 560, 6.0)
		"electric_eel", "conductor":
			if id == "conductor":
				await at(350)
				press(S)
				await until(func() -> bool: return fmod(g.t, 2.4) < 0.05, 6.0)
				release(S)
			else:
				await at(250)
				await say(C)
			await hop(515, 80, B)
			return await until(func() -> bool: return p.is_on_floor() and p.position.y < 570, 2.0)
		"signal_robot":
			var holding := false
			for i in 900:
				var red := fmod(g.t, 5.0) >= 3.0
				if red != holding:
					holding = red
					if red:
						press(S)
					else:
						release(S)
				if p.position.x > o + 650:
					break
				await tick()
			return deaths == 0 and p.position.x > o + 650
		"toll_keeper":
			await at(330)
			press(S)
			for cmd in [J, C, B]:
				await say(cmd)
				await wait(0.8)
			release(S)
			return g.door == null and await at(620)
		"mail_pigeon":
			return await at(850) and g.door == null
		"lying_sign":
			return await at(600) and deaths == 0
		"photographer":
			await at(360)
			press(S)
			await wait(1.2)
			release(S)
			return await climb(520)
		"giant_catfish":
			return await until(func() -> bool: return p.position.x > o + 800 and p.is_on_floor(), 6.0) and deaths == 0
	return false

# ---- whole stages ----

## Sections of the long stage that need more than the character's own script.
func _section(id: String) -> void:
	match id:
		"jumps":
			await at(280)
			await say(B)
			await at(690)
			await say(B)
		"blocks":
			await at(240)
			await say(B)
			await at(600)
			await say(B)
		"tunnel":
			await at(280)
			press(C)
			await at(690)
			release(C)
		"slow_turtle":
			await board(420, 40)
			await until(func() -> bool: return p.position.x > o + 815, 20.0)
			release(S)
		"spring_frog":
			await hop(420, 20)
			await until(func() -> bool: return p.position.x > o + 360, 2.0)
			await say(B)
			await until(func() -> bool: return p.position.x > o + 590 and p.is_on_floor(), 4.0)
		"shy_flower":
			await at(200)
			await _hold_until(func() -> bool: return g.body != null and main._gimmicks.voice_age > 2.6)
			await hop(420, 40)
			await until(func() -> bool: return p.is_on_floor() and p.position.y < 601, 2.0)
			await tick()
			await say(B)
			await at(640)
		"ladder_giraffe", "photographer":
			await _play(id)
			await wait(1.5)  # walk up to the wall and stand on the top step against it
			await say(B)
			await until(func() -> bool: return p.position.x > o + 900 and p.is_on_floor(), 4.0)
		"fire_octopus":
			await hop(420, 30)
			await at(1060)
		_:
			await _play(id)


func _hold_until(cond: Callable, seconds := 20.0) -> void:
	press(S)
	await until(cond, seconds)
	release(S)


## The opening: the inputs the solver found, one per 1/30 s, as tools/replay_stages.gd sends them.
func _opening(acts: Array, stage_no: int) -> void:
	var sends := [[], [J, true], [B, true], [T, true], [C, true], [C, false], [S, true], [S, false]]
	main._respawn()
	var trace := OS.has_environment("PLAY_TRACE")
	var Sim = load("res://tools/stage_sim.gd")
	var lv = Sim.make_level(StageData.load_file("res://tools/stage_bases/stage_%02d.json" % stage_no)) if trace else null
	var body = Sim.spawn_body(lv) if trace else null
	var off := false
	for a in acts:
		if trace:
			Sim.slot(lv, body, int(a))
		var send: Array = sends[int(a)]
		if not send.is_empty():
			main._on_command(send[0], send[1])
		await tick()
		await tick()
		if trace and not off and p.position.distance_to(Vector2(body.fx, body.fy)) > 6.0:
			off = true
			print("  opening differs at ", frames / 60.0, "s game=", p.position.round(), " solver=", Vector2(body.fx, body.fy).round(), " clock=", main.get_stage().clock())
	release(C)
	release(S)


## A whole stage: the opening, then section by section. At each new checkpoint the actor falls once on
## purpose, to show the stage can be finished from there.
func _play_stage(parts: Array, opening: Array, stage_no: int) -> void:
	if not opening.is_empty():
		await _opening(opening, stage_no)
		if deaths > 0:
			print("  died in the opening")
			return
	var restart: Vector2 = main.get_stage().spawn_point()
	for part in parts:
		cur = part["id"].trim_suffix("_plain")
		o = part["col"] * 40.0
		await at(40)  # the flag, if any, stands just before the section
		if main.get_stage().spawn_point() != restart:
			restart = main.get_stage().spawn_point()
			main._on_fell()
			await wait(0.1)
		if OS.has_environment("PLAY_TRACE"):
			print("  -> ", part["id"], " x=", int(p.position.x - o), " y=", int(p.position.y), " floor=", p.is_on_floor(), " stopped=", p.stopped, " dir=", p.direction)
		await _section(part["id"])
		release(C)
		release(S)
		if deaths > 0 or p.position.x < o + 200.0:
			print("  died or stuck in section ", part["id"], " x=", int(p.position.x - o))
			return
	await until(func() -> bool: return cleared, 20.0)
