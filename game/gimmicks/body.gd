extends Gimmick
## 体の状態を変える

const SECONDS := 6.0

func init() -> void:
	size = Vector2(36, 44)
	always = true
	if id == "heavy_jizo":
		make_door(5)


func step(delta: float, p: Player) -> void:
	var hit := cooldown == 0.0 and touches(p)
	match id:
		"shrink_doctor":  # small for a while: low passages open up
			_timed(delta, p, hit, func(on: bool) -> void: p.set_shrunk(on))
		"gravity_clown":  # up is down until you touch again or time runs out
			_timed(delta, p, hit, func(on: bool) -> void: p.set_gravity_dir(-1.0 if on else 1.0))
		"hasty_clock":
			_timed(delta, p, hit, func(on: bool) -> void: p.speed_mult = 1.7 if on else 1.0)
		"swap_witch":
			_timed(delta, p, hit, func(on: bool) -> void: p.jumps_swapped = on)
		"heavy_jizo":  # rides on your back: no high jumps, but the scale 5 cells on sinks and opens
			if state == 0 and hit:
				state = 1
				p.jump_mult = 0.6
			elif state == 1:
				position = p.position + Vector2(-p.direction * 14.0, -20.0)
				if p.position.x >= home.x + 4 * C and p.on_floor:
					state = 2
					position = Vector2(home.x + 4 * C, p.position.y)
					p.jump_mult = 1.0
					open_door()


## Turns an effect on at a touch and off after SECONDS.
func _timed(delta: float, p: Player, hit: bool, apply: Callable) -> void:
	if state == 0 and hit:
		state = 1
		timer = SECONDS
		apply.call(true)
	elif state == 1:
		timer -= delta
		if timer <= 0.0:
			# Standing up under a low ceiling would trap the player: wait until there is room.
			if id == "shrink_doctor" and world.is_solid_at(p.position + Vector2(0, -50)):
				return
			state = 0
			cooldown = 2.0
			apply.call(false)
