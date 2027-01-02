# Stage files in stages/: the first 20 (21-23 are played by tests/play), each parses and validates, and no two are alike.
# The clearability and timing-margin checks are in tools/validate_stages.gd (too slow for run_tests).
extends RefCounted

const STAGE_DIR := "res://stages"
const COUNT := 20
const MINIGAMES := ["hold_voice", "rocket_boss", "balloon_uncle", "angry_statue", "face_off",
	"cow_audition", "face_photo", "mikoshi_festival", "lullaby_monster"]


func _path(i: int) -> String:
	return "%s/stage_%02d.json" % [STAGE_DIR, i]


func test_twenty_stage_files_exist() -> String:
	for i in range(1, COUNT + 1):
		if not FileAccess.file_exists(_path(i)):
			return "missing " + _path(i)
	return ""


func test_every_stage_parses_and_validates() -> String:
	for i in range(1, COUNT + 1):
		var sd := StageData.load_file(_path(i))
		if sd == null:
			return "cannot parse " + _path(i)
		var err := sd.validate()
		if err != "":
			return "%s: %s" % [_path(i), err]
	return ""


func test_no_two_stages_alike() -> String:
	var seen := {}
	for i in range(1, COUNT + 1):
		var sd := StageData.load_file(_path(i))
		if sd == null:
			return "cannot parse " + _path(i)
		var key := "\n".join(sd.rows)
		if seen.has(key):
			return "%s is identical to stage_%02d" % [_path(i), seen[key]]
		seen[key] = i
	return ""


func test_minigames_are_known_and_every_one_is_used() -> String:
	var used := {}
	var gap_ok := true
	var last := 0
	for i in range(1, COUNT + 1):
		var sd := StageData.load_file(_path(i))
		if sd == null:
			return "cannot parse " + _path(i)
		if sd.minigame == "":
			continue
		if not MINIGAMES.has(sd.minigame):
			return "%s has unknown minigame '%s'" % [_path(i), sd.minigame]
		used[sd.minigame] = true
		if last != 0 and i - last > 2:
			gap_ok = false
		last = i
	for m in MINIGAMES:
		if not used.has(m):
			return "minigame %s is never used" % m
	return "" if gap_ok else "minigame stages should come about every other stage"
