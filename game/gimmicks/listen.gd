extends Gimmick
## 声を聞く

const CHOIR_STEPS := 3

func init() -> void:
	match id:
		"sleeping_dog":
			size = Vector2(50, 30)
		"shy_flower":
			size = Vector2(70, 40)
		"big_ear_owl":
			size = Vector2(36, 44)
			make_door(3)
		"sleeping_sumo":
			size = Vector2(70, 110)
			make_platform()
			body.get_child(0).one_way_collision = false


func voice(cmd: StringName, pressed: bool) -> void:
	if not pressed:
		return
	match id:
		"sleeping_dog":
			count = 1  # heard the start of a voice; step() checks how close it was
		"choir_frog":  # echoes the command: its rhythm boards appear for a while
			timer = 3.0
			state = [&"jump", &"big_jump", &"crouch", &"turn", &"stop"].find(cmd)
			if extra.is_empty():
				for i in CHOIR_STEPS:
					add_step(2 + i * 3, 2 + (i + state) % 2, 2)
		"sleeping_sumo":  # a loud voice ("ん") makes it roll over, out of the way
			if cmd == &"big_jump" and state == 0 and near_any():
				state = 1
				set_platform(false)
				position.x += 3.0 * C


func near_any() -> bool:
	return cooldown == 0.0


func step(delta: float, p: Player) -> void:
	match id:
		"sleeping_dog":  # a voice close by wakes it: it bites
			if count == 1 and absf(p.position.x - position.x) < 2.5 * C:
				state = 1
				timer = 2.0
			count = 0
			timer = maxf(0.0, timer - delta)
			if timer == 0.0:
				state = 0
			size.y = 70.0 if state == 1 else 30.0
			if state == 1 and touches(p, -4.0):
				die()
		"shy_flower":  # opens as a platform after 1.5 s of silence
			# Slow to react: it shuts 1.6 s after a voice (time to jump on), and reopens after 2.5 s of silence.
			if world.voice_age >= 2.5:
				set_platform(true)
			elif world.voice_age >= 1.6:
				set_platform(false)
			state = 1 if body != null else 0
			modulate.a = 1.0 if state == 1 else 0.45
		"choir_frog":
			timer = maxf(0.0, timer - delta)
			if timer == 0.0:
				clear_steps()
		"big_ear_owl":  # counts voices said nearby: every third one toggles its door
			if near(p, 6.0 * C):
				count += world.voice_count - state
			state = world.voice_count
			var open := (count / 3) % 2 == 1
			if open:
				open_door()
			elif door == null and not player_rect(p).intersects(Rect2(home.x + 3 * C - 20, home.y - 4 * C, 40, 4 * C)):
				make_door(3)
