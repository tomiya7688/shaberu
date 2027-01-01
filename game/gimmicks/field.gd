extends Gimmick
## 場を変える

const BEAT := 1.2

var _water := 0.0

func init() -> void:
	match id:
		"fan_lady":
			size = Vector2(36, 50)
			dir = -1.0
		"rain_maker":
			size = Vector2(40, 30)
			position.y -= 4.0 * C
		"electric_eel":
			size = Vector2(60, 16)
			for i in 3:
				add_step(2 + i * 3, 2, 2)
		"signal_robot":
			size = Vector2(36, 60)
		"conductor":
			size = Vector2(32, 56)


func voice(_cmd: StringName, pressed: bool) -> void:
	if id == "electric_eel" and pressed:
		timer = 3.0


func step(delta: float, p: Player) -> void:
	match id:
		"fan_lady":  # wind to the left of her; crouching ducks under it
			var d := position.x - p.position.x
			if d > 0.0 and d < 7.0 * C and not p.crouching and near(p, 7.0 * C):
				p.wind += -320.0
		"rain_maker":  # the water rises 3 cells and you float up with it
			var inside := absf(p.position.x - home.x) < 3.0 * C
			_water = clampf(_water + (25.0 if inside else -40.0) * delta, 0.0, 3.0 * C)
			if inside and p.position.y > home.y - _water:
				p.velocity.y = -140.0
		"electric_eel":  # dark footholds: a voice lights them (and makes them real)
			timer = maxf(0.0, timer - delta)
			for b in extra:
				b.get_child(0).disabled = timer == 0.0
			state = 1 if timer > 0.0 else 0
		"signal_robot":  # moving on red sends you back
			state = 1 if fmod(t, 5.0) >= 3.0 else 0
			color = Color(0.95, 0.25, 0.2) if state == 1 else Color(0.25, 0.85, 0.35)
			if state == 1 and fmod(t, 5.0) >= 3.5 and near(p, 4.0 * C) and not p.stopped:
				die()
		"conductor":  # footholds come and go on the beat
			var beat := int(t / BEAT) % 2
			if extra.is_empty() or beat != count:
				count = beat
				clear_steps()
				add_step(2 + beat * 3, 2, 2)
				add_step(8 + beat * 3, 3, 2)


func _draw() -> void:
	super()
	if id == "rain_maker" and _water > 0.0:
		draw_rect(Rect2(-3.0 * C, home.y - position.y - _water, 6.0 * C, _water), Color(0.3, 0.55, 1.0, 0.35))
	if id == "electric_eel" and state == 0:
		for b in extra:
			draw_rect(Rect2(b.position - position - Vector2(40, 6), Vector2(80, 12)), Color(0, 0, 0, 0.8))
