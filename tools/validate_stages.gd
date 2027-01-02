# Headless stage validator. Run: godot --headless -s tools/validate_stages.gd
# For every tools/stage_bases/*.json (the openings of the long stages): StageData.validate(), floor markers must stand on solid,
# a BFS over voice-command inputs must find a clearing run, and every input must keep
# clearing across at least 0.2 s of timing (voice latency margin). Exits 1 on any failure.
extends SceneTree

const Sim := preload("res://tools/stage_sim.gd")
const STAGE_DIR := "res://tools/stage_bases"
const MAX_SLOTS := 4000
## One decision slot is 1/30 s, so 6 slots = 0.2 s.
const MIN_WINDOW_SLOTS := 6
const MAX_SHIFT := 8
## Inputs are first moved to the middle of their timing windows (see Sim.centre).
const CENTRE_ROUNDS := 8
const CENTRE_REACH := 40


func _init() -> void:
	var files: Array = []
	# Optional: godot --headless -s tools/validate_stages.gd -- stage_07.json ... checks only those files.
	var only: Array = OS.get_cmdline_user_args()
	for f in DirAccess.get_files_at(STAGE_DIR):
		if f.ends_with(".json") and (only.is_empty() or only.has(f)):
			files.append(f)
	files.sort()
	var failed := 0
	if files.is_empty():
		print("FAIL no stages found in ", STAGE_DIR)
		quit(1)
		return
	for f in files:
		var res := _check("%s/%s" % [STAGE_DIR, f])
		if res.error != "":
			failed += 1
			print("FAIL ", f, ": ", res.error)
		else:
			print("ok   ", f, " ", res.info)
	print("stages=", files.size(), " failed=", failed)
	quit(1 if failed > 0 else 0)


func _check(path: String) -> Dictionary:
	var sd := StageData.load_file(path)
	if sd == null:
		return {"error": "cannot parse", "info": ""}
	var err := sd.validate()
	if err != "":
		return {"error": "validate: " + err, "info": ""}
	var lv := Sim.make_level(sd)
	for ch in ["S", "G", "K"]:
		for cell in sd.cells(ch):
			if not lv.is_solid(cell.x, cell.y + 1):
				return {"error": "%s at %s has no floor under it" % [ch, cell], "info": ""}
	var acts: Array = Sim.solve(lv, MAX_SLOTS)
	if acts.is_empty():
		return {"error": "not clearable within %d decisions" % MAX_SLOTS, "info": ""}
	acts = Sim.centre(lv, acts, CENTRE_ROUNDS, CENTRE_REACH)
	var inputs := 0
	for a in acts:
		if a != Sim.Act.NONE:
			inputs += 1
	var m := Sim.check_margin(lv, acts, MIN_WINDOW_SLOTS, MAX_SHIFT)
	var stops := 0
	for a in acts:
		if a == Sim.Act.STOP_ON:
			stops += 1
	var info := "clears in %.2f s, %d inputs (%d stop), tightest window %.2f s" % [
		acts.size() / 30.0, inputs, stops, m.worst_slots / 30.0]
	if not m.ok:
		var a: int = acts[m.worst_index]
		return {"error": "input #%d (%s at %.2f s) only clears within a %.2f s window (need 0.2 s)" % [
			m.worst_index, Sim.ACT_NAMES[a], m.worst_index / 30.0, m.worst_slots / 30.0], "info": info}
	return {"error": "", "info": info}
