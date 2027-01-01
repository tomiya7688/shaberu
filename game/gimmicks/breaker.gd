extends Gimmick
## 壊す・動かす

const BLOCK_SPOTS := 4

func init() -> void:
	match id:
		"charging_boar":
			size = Vector2(60, 40)
			make_door(5)
		"digging_mole":
			size = Vector2(36, 30)
		"strong_ant":
			size = Vector2(40, 24)
			add_step(2, 2, 2)
		"hungry_goat":
			size = Vector2(50, 40)
			make_door(5, 3)
		"fire_octopus":
			size = Vector2(40, 36)


func step(delta: float, p: Player) -> void:
	match id:
		"charging_boar":  # charges at you; turn so it passes under and hits the wall
			if state == 0 and near(p, 4.0 * C) and p.position.x < position.x + 5 * C:
				state = 1
				dir = signf(p.position.x - position.x + 0.001)
			elif state == 1:
				position.x += dir * 300.0 * delta
				if door != null and absf(position.x - door.position.x) < 36.0:
					open_door()
					state = 2
				elif world.is_solid_at(Vector2(position.x + dir * 30.0, position.y - 10.0)) or position.x < 30.0:
					state = 0
					dir = -dir
				if state != 2 and touches(p, -6.0):
					die()
		"digging_mole":  # stomp it: it hides and digs a way (a step) further on
			if state == 0 and stomped(p):
				p.launch(-420.0)
				state = 1
				timer = 0.0
				visible = false
			elif state == 1:
				timer += delta
				if timer >= 1.0:
					state = 2
					position.x += 4.0 * C
					visible = true
					add_step(0, 2, 2)
		"strong_ant":  # carries a block back and forth; "え" makes it stay put
			if not world.voice_held.has(&"stop"):
				timer += delta
				var spot := int(timer / 1.5) % BLOCK_SPOTS
				if spot != count:
					count = spot
					clear_steps()
					add_step(2 + spot * 2, 2, 2)
		"hungry_goat":  # once you pass in front of it, it follows to the grass wall and eats it
			if door != null and state == 0 and p.position.x > position.x and near(p, 8.0 * C):
				state = 1
			if door != null and state == 1:
				var stop_x := door.position.x - 34.0
				position.x = move_toward(position.x, stop_x, 60.0 * delta)
				if position.x >= stop_x:
					timer += delta
					if timer >= 1.0:
						open_door()
		"fire_octopus":  # stomp it: it spits water and the fires go out for a while
			if cooldown == 0.0 and stomped(p):
				p.launch(-460.0)
				world.stage.fire_off_until = world.stage.clock() + 6.0
				cooldown = 1.0
