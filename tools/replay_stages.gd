# Headless replay: drives the real game/stage.gd and game/player.gd with the validator's input
# sequence and checks that the real game reaches the goal, while tools/stage_sim.gd is run in
# lock-step to compare positions. Run ONE stage per process (the physics world is not reset):
#   godot --headless -s tools/replay_stages.gd -- stage_11.json
# Exit 0 when the real game clears, does not fall, the simulator clears too, and the feet stay
# within DIFF_PX of the simulator at every decision.
#
# Tick order follows game/main.gd: stage.tick(delta), stage.check(player.position), then the
# player's own physics step (tick + move_and_slide). The player's automatic physics callback is
# turned off so that this script decides exactly when each physics tick runs.
# One decision = two physics ticks (1/30 s); the voice command is applied on the first of them,
# as Sim.slot() does.
extends SceneTree

const Sim := preload("res://tools/stage_sim.gd")
const STAGE_DIR := "res://tools/stage_bases"
# Same search and centring settings as tools/validate_stages.gd.
const MAX_SLOTS := 4000
const CENTRE_ROUNDS := 8
const CENTRE_REACH := 40
const WARMUP_FRAMES := 2
const TAIL_FRAMES := 4
const DIFF_PX := 1.0

var _name := ""
var _lv
var _acts: Array = []
var _sim
var _stage: Stage
var _player: Player
var _phase := 0  # 0 warm-up, 1 replay
var _warm := 0
var _frame := 0
var _real_cleared_frame := -1
var _real_fell_frame := -1
var _sim_dead_slot := -1
var _sim_cleared_slot := -1
var _max_diff := 0.0
var _diverge_slot := -1
var _diverge_info := ""


func _initialize() -> void:
	var args: Array = OS.get_cmdline_user_args()
	if args.size() != 1:
		print("usage: godot --headless -s tools/replay_stages.gd -- stage_NN.json")
		quit(2)
		return
	_name = args[0]
	var sd := StageData.load_file("%s/%s" % [STAGE_DIR, _name])
	if sd == null or sd.validate() != "":
		print("FAIL ", _name, ": cannot load or invalid")
		quit(1)
		return
	_lv = Sim.make_level(sd)
	var raw: Array = Sim.solve(_lv, MAX_SLOTS)
	if raw.is_empty():
		print("FAIL ", _name, ": simulator found no clearing run")
		quit(1)
		return
	_acts = Sim.centre(_lv, raw, CENTRE_ROUNDS, CENTRE_REACH)
	_sim = Sim.spawn_body(_lv)

	_stage = Stage.new()
	root.add_child(_stage)
	_stage.load_data(sd)
	_stage.cleared.connect(_on_cleared)
	_stage.fell.connect(_on_fell)

	_player = Player.new()
	root.add_child(_player)
	_player.set_physics_process(false)
	_player.reset_for_respawn(_stage.spawn_point())


func _physics_process(_delta: float) -> bool:
	# The node turns its own physics callback back on after it enters the tree, so switch it off
	# on every frame, before anything could step the player.
	_player.set_physics_process(false)
	if _phase == 0:
		_warm += 1
		if _warm >= WARMUP_FRAMES:
			_phase = 1
		return false
	_step()
	return false


func _step() -> void:
	var s := _frame / 2
	var sub := _frame % 2
	var replaying := s < _acts.size()
	if replaying and sub == 0:
		var act: int = _acts[s]
		_send(act)
		Sim.slot(_lv, _sim, act)
		if _sim.dead and _sim_dead_slot < 0:
			_sim_dead_slot = s
		if _sim.cleared and _sim_cleared_slot < 0:
			_sim_cleared_slot = s
	_stage.tick(Sim.DT)
	_stage.check(_player.position)
	_player._physics_process(Sim.DT)
	if replaying and sub == 1:
		_compare(s)
	_frame += 1
	var finished := _real_cleared_frame >= 0 or _real_fell_frame >= 0
	if finished or _frame >= 2 * _acts.size() + TAIL_FRAMES:
		_finish()


func _send(act: int) -> void:
	if act == Sim.Act.JUMP_SMALL:
		_player.handle_command(&"jump", true)
	elif act == Sim.Act.JUMP_BIG:
		_player.handle_command(&"big_jump", true)
	elif act == Sim.Act.TURN:
		_player.handle_command(&"turn", true)
	elif act == Sim.Act.CROUCH_ON:
		_player.handle_command(&"crouch", true)
	elif act == Sim.Act.CROUCH_OFF:
		_player.handle_command(&"crouch", false)
	elif act == Sim.Act.STOP_ON:
		_player.handle_command(&"stop", true)
	elif act == Sim.Act.STOP_OFF:
		_player.handle_command(&"stop", false)


func _compare(s: int) -> void:
	# Sim.slot() stops ticking once the goal or a death is reached, but the real game keeps
	# stepping until the next frame's check, so a clear on the first tick of a slot leaves the
	# real body one tick ahead. Only compare while the simulator is still running.
	if _sim.cleared or _sim.dead:
		return
	var p := _player.position
	var d := Vector2(p.x - _sim.fx, p.y - _sim.fy).length()
	_max_diff = maxf(_max_diff, d)
	if d > DIFF_PX and _diverge_slot < 0:
		_diverge_slot = s
		_diverge_info = "real (%.2f, %.2f) vs sim (%.2f, %.2f)" % [p.x, p.y, _sim.fx, _sim.fy]


func _on_cleared() -> void:
	if _real_cleared_frame < 0:
		_real_cleared_frame = _frame


func _on_fell() -> void:
	if _real_fell_frame < 0:
		_real_fell_frame = _frame


func _finish() -> void:
	var inputs := 0
	for a in _acts:
		if a != Sim.Act.NONE:
			inputs += 1
	var real_ok := _real_cleared_frame >= 0 and _real_fell_frame < 0
	var sim_ok := _sim_cleared_slot >= 0 and _sim_dead_slot < 0
	var ok := real_ok and sim_ok and _max_diff <= DIFF_PX
	var line := "%s %s: %d inputs over %.2f s" % ["PASS" if ok else "FAIL", _name, inputs, _acts.size() / 30.0]
	if _real_cleared_frame >= 0:
		line += ", real cleared at frame %d (slot %d)" % [_real_cleared_frame, _real_cleared_frame / 2]
	else:
		line += ", real did not clear"
	if _real_fell_frame >= 0:
		line += ", real fell at frame %d (slot %d)" % [_real_fell_frame, _real_fell_frame / 2]
	line += ", sim cleared slot=%d dead slot=%d" % [_sim_cleared_slot, _sim_dead_slot]
	line += ", max feet diff %.3f px" % _max_diff
	print(line)
	if _diverge_slot >= 0:
		print("     first divergence > %.1f px at slot %d: %s" % [DIFF_PX, _diverge_slot, _diverge_info])
	quit(0 if ok else 1)
