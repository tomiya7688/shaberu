# Integration tests: runs the real main scene with real physics frames and scripted voice commands
# (emitted on VoiceInput.command, the same path the microphone uses).
# Usage: godot --headless -s tests/run_integration.gd   (exit 0 = pass, 1 = failure)
extends SceneTree

const MAIN_SCENE := "res://game/main.tscn"
const MAX_FRAMES := 60 * 40  # 40 s of game time per scenario
const PIT_JUMP_MIN := 700.0
const PIT_JUMP_MAX := 760.0
const CROUCH_START := 955.0
const CROUCH_END := 1400.0
const EARLY_RELEASE_X := 962.0

var _failed := 0


func _initialize() -> void:
	await _run_all()
	print("integration failed=%d" % _failed)
	quit(1 if _failed > 0 else 0)


func _run_all() -> void:
	var r: Dictionary
	r = await _scenario({})
	_expect("clears: turn for the key, jump the pit, crouch the tunnel", r, true, false, false)
	r = await _scenario({"jump": false})
	_expect("no jump: the pit is fatal and the stage is not cleared", r, false, true, false)
	r = await _scenario({"turn_for_key": false})
	_expect("no key: reaching the goal without the key does not clear", r, false, false, false)
	r = await _scenario({"early_release": true})
	_expect("early crouch release at the ceiling edge is recoverable", r, true, false, true)


## need_falls: the run must have fallen at least once. need_stuck: the stuck-at-ceiling state must have occurred.
func _expect(label: String, r: Dictionary, want_cleared: bool, need_falls: bool, need_stuck: bool) -> void:
	var ok: bool = r.cleared == want_cleared
	if need_falls and r.falls == 0:
		ok = false
	if need_stuck and not r.get("stuck_seen", false):
		ok = false
	print("%s %s  (cleared=%s falls=%d stuck=%s frames=%d)" % ["PASS" if ok else "FAIL", label,
		r.cleared, r.falls, r.get("stuck_seen", "-"), r.frames])
	if not ok:
		_failed += 1


func _scenario(opts: Dictionary) -> Dictionary:
	var jump: bool = opts.get("jump", true)
	var turn_for_key: bool = opts.get("turn_for_key", true)
	var early: bool = opts.get("early_release", false)

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var stage = main.get_stage()
	var voice = main.get_voice()

	var res := {"cleared": false, "falls": 0, "frames": 0}
	if early:
		res["stuck_seen"] = false
	stage.fell.connect(func() -> void: res.falls += 1)
	stage.cleared.connect(func() -> void: res.cleared = true)

	var st := {"turned_left": false, "turned_back": false, "jumped": false,
		"crouch_on": false, "crouch_off": false, "recrouch": false,
		"key_frame": -1, "last_x": 1e9, "still": 0}
	if turn_for_key:
		voice.command.emit(&"turn", true)  # face left, toward the key
		st.turned_left = true

	for f in range(MAX_FRAMES):
		await physics_frame
		res.frames = f + 1
		if stage.is_cleared():
			break
		var p = main.get_player()
		var x: float = p.position.x
		var on_floor: bool = p.on_floor

		# Turn back to the right once the key is taken and we reach the wall.
		if turn_for_key and st.turned_left and not st.turned_back and stage.has_key():
			if st.key_frame < 0:
				st.key_frame = f
			if x < -170.0 or f - st.key_frame > 120:
				voice.command.emit(&"turn", true)
				st.turned_back = true

		var heading_right: bool = p.direction == 1 and (st.turned_back or not turn_for_key)
		if jump and heading_right and on_floor and not st.jumped and x >= PIT_JUMP_MIN and x <= PIT_JUMP_MAX:
			voice.command.emit(&"jump", true)
			st.jumped = true

		if early:
			# Press crouch under the ceiling entrance, release just before the ceiling (stands up),
			# walk into the ceiling edge, then press crouch again to get through.
			if heading_right and not st.crouch_on and x >= CROUCH_START:
				voice.command.emit(&"crouch", true)
				st.crouch_on = true
			elif st.crouch_on and not st.crouch_off and x >= EARLY_RELEASE_X:
				voice.command.emit(&"crouch", false)
				st.crouch_off = true
			if st.crouch_off and not st.recrouch:
				if absf(x - st.last_x) < 0.5 and x > 970.0 and x < 1000.0:
					st.still += 1
				else:
					st.still = 0
				st.last_x = x
				if st.still >= 60:
					res.stuck_seen = true
					voice.command.emit(&"crouch", true)
					st.recrouch = true
			if st.recrouch and x >= CROUCH_END:
				voice.command.emit(&"crouch", false)
				st.recrouch = false
				st.crouch_on = true  # done; do not repeat
				st.crouch_off = true
		else:
			if heading_right and not st.crouch_on and x >= CROUCH_START:
				voice.command.emit(&"crouch", true)
				st.crouch_on = true
			elif st.crouch_on and not st.crouch_off and x >= CROUCH_END:
				voice.command.emit(&"crouch", false)
				st.crouch_off = true

	main.queue_free()
	await process_frame
	return res
