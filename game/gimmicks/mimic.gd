extends Gimmick
## まねする・つられる

const DELAY := 3.0

var _vy := 0.0
var _queue: Array = []   # [time, value]
var _switch := Vector2.ZERO


func init() -> void:
	match id:
		"mimic_parrot", "contrary_monkey":
			_switch = home + Vector2(0, -3.0 * C)
			make_door(3)
		"shadow_clone":
			_switch = home + Vector2(6.0 * C, 0)
			make_door(9)
		"marching_duck":
			size = Vector2(90, 30)
			make_platform()
		"daruma_watcher":
			size = Vector2(44, 60)


func voice(cmd: StringName, pressed: bool) -> void:
	if not pressed:
		return
	if (id == "mimic_parrot" or id == "contrary_monkey") and (cmd == &"jump" or cmd == &"big_jump"):
		var big := (cmd == &"big_jump") != (id == "contrary_monkey")
		_queue.append([t + 0.7, Player.JUMP_BIG if big else Player.JUMP_SMALL])
	elif id == "marching_duck" and cmd == &"turn":
		dir = -dir


func step(delta: float, p: Player) -> void:
	match id:
		"mimic_parrot", "contrary_monkey":  # copies (or inverts) your jump; a big one reaches the switch
			if not _queue.is_empty() and t >= _queue[0][0] and position.y >= home.y:
				_vy = _queue.pop_front()[1]
			_vy += Player.GRAVITY * delta
			position.y = minf(home.y, position.y + _vy * delta)
			if position.y <= home.y - 2.4 * C:
				open_door()
		"shadow_clone":  # replays where you were 3 s ago; you and it must be on both switches
			_queue.append([t, p.position])
			while _queue.size() > 1 and _queue[1][0] <= t - DELAY:
				_queue.pop_front()
			if t >= DELAY:
				position = _queue[0][1]
			var first := home
			if t >= DELAY and ((position.distance_to(_switch) < 30 and p.position.distance_to(first) < 30) \
					or (position.distance_to(first) < 30 and p.position.distance_to(_switch) < 30)):
				open_door()
		"marching_duck":  # a line of ducks to ride; "や" turns the whole line
			var next := position.x + dir * 90.0 * delta
			if not world.is_solid_at(Vector2(next + dir * 45.0, position.y - 10.0)):
				move_to(Vector2(next, position.y), p)
		"daruma_watcher":  # looks back every few seconds: you must be standing still
			var phase := fmod(t, 4.0)
			state = 1 if phase >= 2.5 else 0
			dir = -1.0 if state == 1 else 1.0
			if phase >= 3.0 and near(p, 6.0 * C) and not p.stopped:
				die()


func _draw() -> void:
	super()
	if _switch != Vector2.ZERO:
		draw_circle(_switch - position, 9.0, Color.GREEN if door == null else Color.RED)
