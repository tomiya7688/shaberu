extends Gimmick
## 追う・追われる

func init() -> void:
	match id:
		"thief_cat":
			size = Vector2(36, 30)
			make_door(8)
		"lost_chick":
			size = Vector2(24, 24)
			make_door(8)
		"pushy_rooster":
			size = Vector2(36, 40)
		"shy_ghost":
			size = Vector2(50, 40)
		"tag_boy":
			size = Vector2(32, 50)
			make_door(5)


func step(delta: float, p: Player) -> void:
	match id:
		"thief_cat":  # flees with its key; meet it head on (turn) to take the key
			timer = maxf(0.0, timer - delta)
			if state == 0 and timer == 0.0:
				var away := signf(position.x - p.position.x)
				if near(p, 4.0 * C):
					position.x = clampf(position.x + away * 180.0 * delta, home.x - 5 * C, home.x + 5 * C)
					dir = away
				if touches(p) and p.direction * dir <= 0.0:
					state = 1
					open_door()
				elif touches(p):
					# Caught from behind: it slips behind you and stands there. Turn round to meet it.
					position.x = p.position.x - p.direction * 150.0
					dir = p.direction
					timer = 3.0
			elif state == 0 and touches(p) and p.direction * dir <= 0.0:
				state = 1
				open_door()
		"lost_chick":  # follows you; bring it to its parent (6 cells right of where you met)
			if state == 0 and touches(p):
				state = 1
			elif state == 1:
				var target := p.position + Vector2(-p.direction * 30.0, 0)
				position = position.move_toward(target, 260.0 * delta)
				if position.x >= home.x + 6 * C:
					state = 2
					open_door()
		"pushy_rooster":  # runs behind you; stopping makes it shove you forward
			if state == 0 and p.position.x > position.x + C:
				state = 1
			if state == 1 and absf(p.position.x - home.x) > 10.0 * C:
				state = 2  # too far from its yard: it stops
			if state == 1:
				position = Vector2(move_toward(position.x, p.position.x - p.direction * 20.0, 190.0 * delta), p.position.y)
				dir = p.direction
				if p.stopped and touches(p, 4.0) and cooldown == 0.0:
					p.stopped = false
					p.launch(-380.0, p.direction * 460.0, 0.7)
					cooldown = 2.0
		"shy_ghost":  # freezes (and can be stood on) while you face it; creeps up when you look away
			var facing := signf(position.x - p.position.x) == float(p.direction)
			state = 0 if facing else 1
			if facing or on_top(p):
				set_platform(true)
			else:
				set_platform(false)
				if near(p, 8.0 * C):
					position = position.move_toward(p.position, 70.0 * delta)
		"tag_boy":  # touch him and it is his turn to chase: the door opens while he does
			timer = maxf(0.0, timer - delta)
			if cooldown == 0.0 and touches(p):
				state = 1 - state
				cooldown = 1.0
				timer = 5.0 if state == 1 else 0.0
			if timer > 0.0:
				open_door()
				position.x = move_toward(position.x, p.position.x, 120.0 * delta)
			else:
				state = 0
				position.x = move_toward(position.x, home.x, 120.0 * delta)
				if door == null and absf(p.position.x - (home.x + 5 * C)) > C:
					make_door(5)
