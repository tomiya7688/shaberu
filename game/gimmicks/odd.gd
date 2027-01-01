extends Gimmick
## やり取り・変わり者

const PASSWORD: Array[StringName] = [&"jump", &"crouch", &"big_jump"]
const NAMES := {&"jump": "あ", &"big_jump": "ん", &"crouch": "お", &"turn": "や", &"stop": "え"}

var truthful := true


func init() -> void:
	size = Vector2(36, 50)
	match id:
		"toll_keeper":
			make_door(2)
		"mail_pigeon":
			size = Vector2(30, 26)
			make_door(9)
		"lying_sign":
			# Half of them lie: decided by the column, and a liar is drawn slightly tilted.
			truthful = int(home.x / C) % 2 == 0
			rotation = 0.0 if truthful else 0.12
		"giant_catfish":
			size = Vector2(90, 60)


func voice(cmd: StringName, pressed: bool) -> void:
	if id != "toll_keeper" or not pressed or door == null or state != 1:
		return
	if cmd == PASSWORD[count]:
		count += 1
	else:
		count = 1 if cmd == PASSWORD[0] else 0
	if count == PASSWORD.size():
		open_door()


func step(delta: float, p: Player) -> void:
	match id:
		"toll_keeper":  # say the sounds in the shown order
			state = 1 if near(p, 4.0 * C) else 0
		"mail_pigeon":  # takes your letter: deliver it 7 cells on, then the key comes back
			if state == 0 and touches(p):
				state = 1
			elif state == 1:
				position = p.position + Vector2(0, -p.get_shape_rect().size.y - 6.0)
				if p.position.x >= home.x + 7 * C:
					state = 2
					position = Vector2(home.x + 7 * C, home.y)
					open_door()
		"photographer":  # strike the pose (crouch, then hold still) and footholds appear
			if state == 0 and near(p, 2.5 * C) and (p.crouching or p.stopped):
				timer += delta
				if timer >= 0.8:
					state = 1
					add_step(2, 1, 1)
					add_step(3, 2, 1)
					add_step(4, 3, 3)
			else:
				timer = 0.0
		"giant_catfish":  # swallows you and lets you out 10 cells on
			if state == 0 and cooldown == 0.0 and touches(p, -8.0):
				state = 1
				timer = 1.5
				p.held = true
			elif state == 1:
				p.position = position
				p.visible = false
				timer -= delta
				if timer <= 0.0:
					p.position = home + Vector2(10 * C, -C)
					p.visible = true
					p.launch(-300.0)
					state = 0
					cooldown = 2.0


func _draw() -> void:
	super()
	var font := ThemeDB.fallback_font
	if id == "toll_keeper" and door != null:
		var text := ""
		for i in PASSWORD.size():
			text += "○" if i < count else NAMES[PASSWORD[i]]
		draw_string(font, Vector2(-40, -size.y - 22), text, HORIZONTAL_ALIGNMENT_CENTER, 80, 18)
	if id == "lying_sign":
		draw_string(font, Vector2(-30, -size.y * 0.25), "→" if truthful else "←", HORIZONTAL_ALIGNMENT_CENTER, 60, 24)
