class_name GimmickWorld
extends Node2D
## Holds the gimmick characters of the loaded stage and what they hear. Stage itself stays unaware of
## the actor and of the microphone.

const AWAKE := 960.0  ## characters farther than this from the actor do not move

var stage: Stage
var gimmicks: Array[Gimmick] = []
var voice_age := 99.0          ## seconds since the last voice command started
var voice_count := 0           ## voice commands heard since the last reset
var voice_held: Dictionary = {}  ## command -> true while it is held
var dying := false             ## a character killed the actor this frame


## Builds (or rebuilds, on respawn) the characters listed in the stage data.
func reset(s: Stage) -> void:
	stage = s
	for c in get_children():
		remove_child(c)
		c.queue_free()
	gimmicks.clear()
	voice_age = 99.0
	voice_count = 0
	voice_held.clear()
	dying = false
	for a in stage.data.actors:
		var g := GimmickRegistry.create(a["id"])
		if g == null:
			continue
		add_child(g)
		g.setup(self, a["id"], StageData.feet(Vector2i(a["x"], a["y"])))
		gimmicks.append(g)


## A voice command, before the player acts on it.
func voice(cmd: StringName, pressed: bool) -> void:
	if pressed:
		voice_age = 0.0
		voice_count += 1
		voice_held[cmd] = true
	else:
		voice_held.erase(cmd)
	for g in gimmicks:
		if g.awake:
			g.voice(cmd, pressed)


## True while a voice is being made or just was.
func noisy() -> bool:
	return voice_age < 0.6 or not voice_held.is_empty()


## Moves the characters and applies their effects. Call once per physics frame while playing.
func update(delta: float, player: Player) -> void:
	voice_age += delta
	player.wind = 0.0
	for g in gimmicks:
		g.awake = g.always or minf(absf(g.position.x - player.position.x), absf(g.home.x - player.position.x)) <= AWAKE
		if not g.awake:
			continue
		g.t += delta
		g.cooldown = maxf(0.0, g.cooldown - delta)
		g.step(delta, player)
		g.queue_redraw()
	if dying:
		dying = false
		stage.fell.emit()  # may reset this world, so it comes after the loop


## A collider for a character (platform or wall). The character moves or removes it.
func add_solid(r: Rect2, one_way: bool) -> StaticBody2D:
	var shape := RectangleShape2D.new()
	shape.size = r.size
	var cs := CollisionShape2D.new()
	cs.shape = shape
	cs.one_way_collision = one_way
	var body := StaticBody2D.new()
	body.position = r.get_center()
	body.add_child(cs)
	add_child(body)
	return body


func is_solid_at(p: Vector2) -> bool:
	return stage.is_solid_at(p)
