extends Gimmick
## 跳ね・打ち上げ

func init() -> void:
	match id:
		"balloon_pig":
			size = Vector2(60, 40)
			make_platform()
		"sneeze_elephant":
			size = Vector2(80, 60)
		"seesaw_man":
			size = Vector2(120, 20)
			make_platform()
		"cannon_penguin":
			size = Vector2(44, 48)


func voice(cmd: StringName, pressed: bool) -> void:
	if id == "cannon_penguin" and state == 1 and cmd == &"jump" and pressed:
		state = 2


func step(delta: float, p: Player) -> void:
	match id:
		"spring_frog":  # stomp to bounce; "ん" held or just said jumps higher
			if stomped(p):
				var big := world.voice_held.has(&"big_jump") or world.voice_age < 0.6
				p.launch(-900.0 if big else -640.0)
		"balloon_pig":  # rises while ridden, deflating; comes back afterwards
			if on_top(p) and position.y > home.y - 6.0 * C:
				size.x = maxf(30.0, size.x - 6.0 * delta)
				_resize_body()
				move_to(position + Vector2(0, -60.0 * delta), p)
			elif not on_top(p) and position.y < home.y:
				size.x = 60.0
				_resize_body()
				move_to(Vector2(home.x, minf(home.y, position.y + 40.0 * delta)), p)
		"sneeze_elephant":  # stand still in front of it: it sneezes you away
			if near(p, 70.0) and p.stopped and cooldown == 0.0:
				timer += delta
				if timer >= 1.0:
					p.launch(-520.0, 600.0, 1.2)
					p.stopped = false
					timer = 0.0
					cooldown = 2.0
			else:
				timer = 0.0
		"seesaw_man":  # ride one end: a weight drops on the other and throws you
			if on_top(p) and p.position.x < position.x:
				timer += delta
				if timer >= 0.6:
					p.launch(-850.0)
					timer = 0.0
			else:
				timer = 0.0
		"cannon_penguin":  # catches you, the barrel swings, "あ" fires
			var angle := deg_to_rad(45.0 + 30.0 * sin(t * 2.0))
			if state == 0 and cooldown == 0.0 and touches(p):
				state = 1
				p.held = true
			elif state == 1:
				p.position = position + Vector2(0, -6)
			elif state == 2:
				p.launch(-900.0 * sin(angle), 900.0 * cos(angle), 1.0)
				state = 0
				cooldown = 1.5


func _resize_body() -> void:
	(body.get_child(0) as CollisionShape2D).shape.size = size
