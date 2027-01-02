# Solves the hand-sized openings in tools/stage_bases/ and caches the inputs for the auto-play.
#   godot --headless -s tools/solve_bases.gd
extends SceneTree

const Sim := preload("res://tools/stage_sim.gd")


func _init() -> void:
	var out := {}
	# Optional args "k n": solve every n-th file from the k-th and write a part file (to run in parallel).
	var args := OS.get_cmdline_user_args()
	var files := DirAccess.get_files_at("res://tools/stage_bases")
	var i := -1
	for f in files:
		i += 1
		if args.size() == 2 and i % int(args[1]) != int(args[0]):
			continue
		var lv = Sim.make_level(StageData.load_file("res://tools/stage_bases/" + f))
		var raw: Array = Sim.solve(lv, 4000)
		if raw.is_empty():
			print("FAIL ", f, ": not clearable")
			continue
		out[f] = Sim.centre(lv, raw, 8, 40)
		print("solved ", f)
	var path := "res://tests/play/base_inputs.json" if args.size() != 2 else "res://build/logs/base_%s.json" % args[0]
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(out))
	quit(0)
