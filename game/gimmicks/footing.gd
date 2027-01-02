extends Gimmick
## 足場になる

const LAYER := 30.0

func init() -> void:
	match id:
		"ladder_giraffe":
			size = Vector2(40, 100)
		"stacked_daruma":
			count = 4
			size = Vector2(40, LAYER * 4)
			make_platform()
		"bridge_snake":
			size = Vector2(40, 16)
			position.y += 16.0
		"freeze_goldfish":
			size = Vector2(50, 20)
		"shy_hedgehog":
			size = Vector2(50, 40)
			make_platform()


func step(delta: float, p: Player) -> void:
	match id:
		"ladder_giraffe":  # wait still: its neck comes down as stairs
			if state == 0 and near(p, 150.0) and p.stopped:
				timer += delta
				if timer >= 1.0:
					state = 1
					for i in 3:  # three cells long each, so one small jump reaches the next
						add_step(i * 3, i + 1, 3)
		"stacked_daruma":  # crouch next to it to knock out the bottom layer
			if count > 1 and cooldown == 0.0 and p.crouching and near(p, 50.0):
				count -= 1
				cooldown = 0.5
				set_platform(false)
				size.y = LAYER * count
				make_platform()
		"bridge_snake":  # a voice stretches it over the gap, silence shrinks it
			var w := clampf(size.x + (160.0 if world.voice_age < 2.5 else -120.0) * delta, 40.0, 240.0)
			if w != size.x:
				set_platform(false)
				size.x = w
				position.x = home.x - C * 0.5 + w * 0.5
				make_platform()
		"freeze_goldfish":  # jumps in the water; frozen (a platform) while "え" is held
			var frozen := world.voice_held.has(&"stop")
			if not frozen:
				set_platform(false)
				timer += delta
				position.y = home.y - absf(sin(timer * 2.5)) * 2.5 * C
			elif body == null:
				make_platform()
		"shy_hedgehog":  # spikes out after a voice; safe to stand on in silence
			# Only the moment of a voice: a jump shouted before it has calmed down by the landing.
			state = 1 if world.voice_age < 0.4 else 0
			set_platform(state == 0)
			if state == 1 and touches(p, 2.0):
				die()


func _draw() -> void:
	super()
	if id == "shy_hedgehog" and state == 1:
		for i in 5:
			var x := -25.0 + i * 12.0
			draw_colored_polygon(PackedVector2Array([Vector2(x, -40), Vector2(x + 6, -54), Vector2(x + 12, -40)]), Color.WHITE)
