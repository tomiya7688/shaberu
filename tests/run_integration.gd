# Integration tests: runs the real main scene with real physics frames. Voice commands are emitted on
# VoiceInput.command or pushed as vowel frames (push_frame) so the real state machine runs; touch uses
# real InputEventScreenTouch events on the on-screen pads.
# Usage: godot --headless -s tests/run_integration.gd   (exit 0 = pass, 1 = failure)
extends SceneTree

const MAIN_SCENE := "res://game/main.tscn"
const FIXTURES := "res://tests/fixtures"
## Vowel label the voice classifier reports for the crouch voice (お). Tests push frames with it.
const CROUCH_LABEL := &"o"
const STAGE1_PIT_X := 528.0
const STAGE1_TUNNEL_IN := 895.0
const STAGE1_TUNNEL_OUT := 1150.0
const STAGE1_TAIL_X := 1300.0
const STAGE1_KEY_SPAWN_X := 340.0
const STOP_AT_X := 340.0
const TOUCH_INDEX := 3

var _failed := 0


func _initialize() -> void:
	await _run_all()
	print("integration failed=%d" % _failed)
	quit(1 if _failed > 0 else 0)


func _check(label: String, ok: bool, detail := "") -> void:
	print("%s %s%s" % ["PASS" if ok else "FAIL", label, ("  (" + detail + ")") if detail != "" else ""])
	if not ok:
		_failed += 1


func _run_all() -> void:
	await _scenario_full_flow()
	await _scenario_held_crouch_at_clear()
	await _scenario_respawn_releases_held_state()
	await _scenario_spike_kills_and_respawns()
	await _scenario_touch_jump_and_touch_minigame()
	await _scenario_early_release_under_ceiling()
	await _scenario_mic_panel_returns_to_title()
	await _scenario_mic_retry_finds_new_microphone()
	await _scenario_test_play_from_editor()
	await _scenario_sound_indicator()
	await _scenario_back_and_focus()


# ---- helpers ----

func _new_main() -> Node:
	GameMain.stage_dir = FIXTURES
	GameMain.force_touch_controls = true
	GameMain.test_stage = null
	# The integration tests have no player voice: skip the first-play calibration and the saved file.
	Progress.path = "user://test_progress_integration.cfg"
	DirAccess.remove_absolute(Progress.path)
	GameMain.require_calibration = false
	GameMain.use_saved_calibration = false
	var m: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(m)
	await process_frame
	return m


func _end(m: Node) -> void:
	m.queue_free()
	await process_frame


## Waits up to max_frames physics frames for cond to be true.
func _wait(cond: Callable, max_frames: int) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await physics_frame
	return cond.call()


func _counter(sig: Signal) -> Array:
	var box := [0]
	sig.connect(func() -> void: box[0] += 1)
	return box


## Crouch by voice: pushes enough vowel frames for the classifier state machine to change state.
## The headless mic feeds silence frames that would release a held vowel, so the test stops mic
## processing and drives the classifier state machine with pushed frames only.
func _crouch(m: Node, on: bool) -> void:
	var v = m.get_voice()
	v.set_process(false)
	var label: StringName = CROUCH_LABEL if on else &""
	for i in 4:
		v.push_frame(label)


func _touch(m: Node, id: StringName, pressed: bool) -> void:
	var pad: TouchPad = m.get_pad(id)
	var ev := InputEventScreenTouch.new()
	ev.index = TOUCH_INDEX
	ev.pressed = pressed
	ev.position = pad.get_global_rect().get_center()
	root.push_input(ev, true)


func _start(m: Node, no: int) -> void:
	m.get_title().stage_chosen.emit(no)


func _state(m: Node) -> int:
	return m.get_state()


func _is_result(m: Node) -> bool:
	return m.get_state() == GameMain.State.RESULT


## Stage 1: turn left for the key, turn back, big-jump the pit, crouch through the tunnel.
## Returns true when the stage cleared and the minigame (or result) is showing.
func _solve_stage1(m: Node, hold_crouch_at_goal: bool) -> bool:
	_start(m, 1)
	if _state(m) != GameMain.State.PLAY:
		return false
	m.get_voice().command.emit(&"turn", true)
	if not await _wait(func() -> bool: return m.get_stage().has_key(), 2400):
		return false
	m.get_voice().command.emit(&"turn", true)
	if not await _wait(func() -> bool: return m.get_player().position.x >= STAGE1_PIT_X, 1200):
		return false
	m.get_voice().command.emit(&"big_jump", true)
	if not await _wait(func() -> bool: return m.get_player().position.x >= STAGE1_TUNNEL_IN, 1200):
		return false
	_crouch(m, true)
	if not await _wait(func() -> bool: return m.get_player().position.x >= STAGE1_TUNNEL_OUT, 1200):
		return false
	_crouch(m, false)
	if hold_crouch_at_goal:
		if not await _wait(func() -> bool: return m.get_player().position.x >= STAGE1_TAIL_X, 1200):
			return false
		_crouch(m, true)
	return await _wait(func() -> bool: return _state(m) != GameMain.State.PLAY, 2400)


## Holds the crouch voice for 3 s in the minigame, then releases. True when the result is shown.
func _play_minigame_by_voice(m: Node) -> bool:
	var mini = m.get_minigame()
	if mini == null:
		return false
	_crouch(m, true)
	if not await _wait(func() -> bool: return mini._press_time >= 0.0, 300):
		return false
	var t0: float = mini._press_time
	if not await _wait(func() -> bool: return mini._elapsed - t0 >= 3.0, 2000):
		return false
	_crouch(m, false)
	return await _wait(func() -> bool: return _is_result(m), 2000)


# ---- scenarios ----

func _scenario_full_flow() -> void:
	print("-- full flow: title -> stage 1 -> minigame -> next -> stage 2 -> next -> stage 3 (fire) -> title")
	var m := await _new_main()
	_check("title is shown at start", _state(m) == GameMain.State.TITLE)
	_check("stage 1 is listed as playable", m.get_title().is_playable(1))
	var ok := await _solve_stage1(m, false)
	_check("stage 1 clears and starts its minigame", ok and _state(m) == GameMain.State.MINIGAME and m.get_minigame() != null)
	if ok and m.get_minigame() != null:
		var won := await _play_minigame_by_voice(m)
		_check("minigame by voice: 3 s hold succeeds, result shown", won and m.get_status_text().contains("成功"),
			m.get_status_text())
		_check("result offers the next stage", m.press_panel_button("次のステージへ"))
		_check("next stage is playing and the player is not frozen",
			_state(m) == GameMain.State.PLAY and m.get_stage_no() == 2 and m.get_player().is_physics_processing())
	# Stage 2: small jump over the spike.
	if m.get_stage_no() == 2:
		await _wait(func() -> bool: return m.get_player().position.x >= 340.0, 1200)
		m.get_voice().command.emit(&"jump", true)
		var cleared2 := await _wait(func() -> bool: return _is_result(m), 1500)
		_check("stage 2: small jump clears over the spike", cleared2)
		_check("result offers stage 3", m.press_panel_button("次のステージへ"))
	# Stage 3: fire pillar. Stop before it, wait for the off window, then pass.
	if m.get_stage_no() == 3:
		var fells := _counter(m.get_stage().fell)
		await _wait(func() -> bool: return m.get_player().position.x >= STOP_AT_X, 1200)
		m.get_voice().command.emit(&"stop", true)
		var waited := await _wait(func() -> bool: return m.get_stage().clock() >= 2.05, 900)
		m.get_voice().command.emit(&"stop", false)
		var cleared3 := await _wait(func() -> bool: return _is_result(m), 1500)
		_check("stage 3: stop, wait for fire off, pass", waited and cleared3 and fells[0] == 0,
			"clock=%.2f fells=%d" % [m.get_stage().clock(), fells[0]])
		_check("result returns to title", m.press_panel_button("タイトルへ") and _state(m) == GameMain.State.TITLE)
	await _end(m)


func _scenario_held_crouch_at_clear() -> void:
	print("-- crouch held when the goal is reached: no stale press in the minigame")
	var m := await _new_main()
	var ok := await _solve_stage1(m, true)
	var mini = m.get_minigame()
	_check("cleared with crouch still held", ok and mini != null)
	if mini != null:
		_check("minigame starts without a stale press", mini._press_time < 0.0)
		var won := await _play_minigame_by_voice(m)
		_check("crouch works again inside the minigame", won and m.get_status_text().contains("成功"),
			m.get_status_text())
	await _end(m)


func _scenario_respawn_releases_held_state() -> void:
	print("-- respawn: keys reset, held crouch released, voice works afterwards")
	var m := await _new_main()
	_start(m, 1)
	m.get_voice().command.emit(&"turn", true)
	await _wait(func() -> bool: return m.get_stage().has_key(), 2400)
	_check("key taken before the fall", m.get_stage().has_key())
	m.get_voice().command.emit(&"turn", true)
	await _wait(func() -> bool: return m.get_player().position.x >= 300.0, 900)
	_crouch(m, true)
	_check("crouch held before the fall", m.get_player().crouching)
	var fells := _counter(m.get_stage().fell)
	await _wait(func() -> bool: return fells[0] >= 1, 1500)
	_check("falling into the pit respawns", fells[0] >= 1 and m.get_player().position.x < 360.0)
	_check("respawn resets collected keys", m.get_stage().keys_taken() == 0)
	_check("respawn releases the held crouch", not m.get_player().crouching)
	_crouch(m, true)
	_check("crouch works again after respawn", m.get_player().crouching)
	_crouch(m, false)
	await _end(m)


func _scenario_spike_kills_and_respawns() -> void:
	print("-- spike kills; respawn at the spawn point")
	var m := await _new_main()
	_start(m, 2)
	var fells := _counter(m.get_stage().fell)
	await _wait(func() -> bool: return fells[0] >= 1, 1500)
	_check("touching the spike without a jump is fatal", fells[0] >= 1)
	_check("respawned at the spawn point", m.get_player().position.x < 110.0,
		"x=%s" % m.get_player().position.x)
	await _end(m)


func _scenario_touch_jump_and_touch_minigame() -> void:
	print("-- touch: jump pad in play, crouch pad inside the minigame")
	var m := await _new_main()
	_start(m, 1)
	var p = m.get_player()
	await _wait(func() -> bool: return p.on_floor, 120)
	_touch(m, &"jump", true)
	var jumped: bool = p.velocity.y < 0.0
	_touch(m, &"jump", false)
	_check("touch jump pad jumps", jumped, "vy=%s" % p.velocity.y)
	await _end(m)

	m = await _new_main()
	var ok := await _solve_stage1(m, false)
	var mini = m.get_minigame()
	_check("reached the minigame", ok and mini != null)
	if mini != null:
		_touch(m, &"crouch", true)
		var pressed := await _wait(func() -> bool: return mini._press_time >= 0.0, 300)
		_check("touch crouch pad reaches the minigame", pressed)
		var t0: float = mini._press_time
		await _wait(func() -> bool: return mini._elapsed - t0 >= 3.0, 2000)
		_touch(m, &"crouch", false)
		var result := await _wait(func() -> bool: return _is_result(m), 2000)
		_check("minigame won by touch", result and m.get_status_text().contains("成功"), m.get_status_text())
	await _end(m)


func _scenario_early_release_under_ceiling() -> void:
	print("-- early crouch release under the ceiling: stuck, then recover by crouching again")
	var m := await _new_main()
	_start(m, 1)
	m.get_voice().command.emit(&"turn", true)
	await _wait(func() -> bool: return m.get_stage().has_key(), 2400)
	m.get_voice().command.emit(&"turn", true)
	await _wait(func() -> bool: return m.get_player().position.x >= STAGE1_PIT_X, 1200)
	m.get_voice().command.emit(&"big_jump", true)
	await _wait(func() -> bool: return m.get_player().position.x >= 900.0, 1200)
	_crouch(m, true)
	await _wait(func() -> bool: return m.get_player().position.x >= 936.0, 600)
	_crouch(m, false)
	var max_x := 0.0
	for i in 60:
		await physics_frame
		max_x = maxf(max_x, m.get_player().position.x)
	_check("stuck under the ceiling after standing up early", max_x <= 950.0, "max x=%.1f" % max_x)
	_crouch(m, true)
	var cleared := await _wait(func() -> bool: return _state(m) != GameMain.State.PLAY, 2400)
	_check("crouching again gets through and clears", cleared)
	await _end(m)


func _scenario_mic_panel_returns_to_title() -> void:
	print("-- mic problem panel offers a way back to the title")
	var m := await _new_main()
	_start(m, 1)
	m.call("_show_mic_panel")
	_check("mic panel pauses the game", _state(m) == GameMain.State.PAUSED)
	_check("mic panel has a title button", m.press_panel_button("タイトルへ") and _state(m) == GameMain.State.TITLE)
	await _end(m)


func _scenario_mic_retry_finds_new_microphone() -> void:
	print("-- mic panel retry looks for a microphone connected after launch")
	var m := await _new_main()
	_start(m, 1)
	var v = m.get_voice()
	v.input_device_count = func() -> int: return 0
	m.call("_show_mic_panel")
	v.input_device_count = func() -> int: return 1
	_check("retry resumes play", m.press_panel_button("もう一度試す") and _state(m) == GameMain.State.PLAY)
	_check("retry re-ran the device check and found the microphone", v.mic_available)
	await _end(m)


func _scenario_test_play_from_editor() -> void:
	print("-- test play started by the editor")
	GameMain.stage_dir = FIXTURES
	GameMain.force_touch_controls = true
	GameMain.test_stage = StageData.load_file(FIXTURES + "/stage_02.json")
	var m: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(m)
	await process_frame
	_check("test play is entered and the hook is consumed",
		m.is_test_mode() and GameMain.test_stage == null and _state(m) == GameMain.State.PLAY)
	await _end(m)


## The HUD readout follows the real voice state machine: a sound shows its kana in a stage and in a minigame,
## is hidden on the title, and the jump effect fires when the player jumps.
func _scenario_sound_indicator() -> void:
	print("-- sound indicator and effects: stage play")
	var m := await _new_main()
	var ind: SoundIndicator = m.get_sound_indicator()
	_check("indicator is hidden on the title", not ind.is_visible_in_tree())
	_start(m, 1)
	await process_frame
	var v = m.get_voice()
	v.set_process(false)
	v.push_frame(&"o")
	v.push_frame(&"o")
	_check("indicator shows お while the crouch sound is held", ind.current_label == &"o" and ind.is_sounding
		and ind.is_visible_in_tree(), "label=%s" % ind.current_label)
	for i in 4:
		v.push_frame(&"")
	_check("indicator keeps the last sound after the release", ind.current_label == &"o" and not ind.is_sounding)
	var jumps := _counter(m.get_player().jumped)
	m.get_player().on_floor = true
	m.get_voice().command.emit(&"jump", true)
	_check("jump starts a dust effect", jumps[0] == 1 and m.get_fx().effect_count() > 0,
		"jumps=%d effects=%d" % [jumps[0], m.get_fx().effect_count()])
	await _end(m)


## Android back button and leaving the app: the stage pauses instead of the app closing.
func _scenario_back_and_focus() -> void:
	print("-- back button, focus loss, licence screen")
	var m := await _new_main()
	m._show_credits()
	m.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check("back closes the licence screen", m._credits == null and m.get_state() == GameMain.State.TITLE)
	_start(m, 1)
	await process_frame
	m.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check("leaving the app pauses the stage", m.get_state() == GameMain.State.PAUSED)
	m.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check("back resumes from pause", m.get_state() == GameMain.State.PLAY)
	m.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check("back pauses the stage", m.get_state() == GameMain.State.PAUSED)
	await _end(m)
