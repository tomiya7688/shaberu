extends Gimmick
## 乗り物・運搬

func init() -> void:
	match id:
		"slow_turtle":
			size = Vector2(80, 40)
			make_platform()
		"ferry_whale":
			size = Vector2(160, 40)
			make_platform()
		"sleepy_donkey":
			size = Vector2(70, 40)
			make_platform()
		"hanging_bat":
			size = Vector2(36, 30)
			position.y -= 2.0 * C
		"rolling_armadillo":
			size = Vector2(44, 44)
			make_platform()


func voice(cmd: StringName, pressed: bool) -> void:
	if not pressed:
		return
	if id == "sleepy_donkey":
		timer = 4.0
	elif id == "hanging_bat" and cmd == &"crouch" and state == 1:
		state = 2
	elif id == "rolling_armadillo" and cmd == &"turn":
		dir = -dir


func step(delta: float, p: Player) -> void:
	match id:
		"slow_turtle":  # walks while someone rides it
			if on_top(p):
				_walk(70.0, delta, p)
		"ferry_whale":  # goes 6 cells and back; the spout throws a rider up
			var phase := fmod(t, 8.0)
			var x := home.x + (phase if phase < 4.0 else 8.0 - phase) * 60.0
			move_to(Vector2(x, home.y), p)
			if on_top(p) and fmod(t, 4.0) < delta:
				p.launch(-700.0)
		"sleepy_donkey":  # a voice wakes it and it runs
			timer = maxf(0.0, timer - delta)
			if timer > 0.0:
				_walk(260.0 if on_top(p) else 150.0, delta, p)
		"hanging_bat":  # grab it and it carries you; "お" lets go
			if state == 0 and cooldown == 0.0 and touches(p, 6.0):
				state = 1
				p.held = true
				timer = 0.0
			elif state == 1:
				timer += delta
				position.x += 140.0 * delta
				p.position = position + Vector2(0, p.get_shape_rect().size.y)
				if timer > 4.0:
					state = 2
			elif state == 2:
				p.launch(0.0)
				state = 0
				position = home + Vector2(0, -2.0 * C)
				cooldown = 1.0
		"rolling_armadillo":  # ball riding: rolls while ridden, "や" turns it too
			if on_top(p):
				_walk(150.0, delta, p)


## Walks in `dir`, turning back at a wall. Characters fly over gaps and spikes.
func _walk(speed: float, delta: float, p: Player) -> void:
	var next := position.x + dir * speed * delta
	if world.is_solid_at(Vector2(next + dir * size.x * 0.5, position.y - 10.0)):
		dir = -dir
		return
	move_to(Vector2(next, position.y), p)
