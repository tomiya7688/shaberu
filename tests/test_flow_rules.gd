# Unit tests for the stage-loading, editor-button and microphone rules in game/main.gd.
# The pure helpers are tested directly so the same results hold in debug and release builds.
extends RefCounted

const DIR := "user://flow_test"
const GOOD := "res://tests/fixtures/stage_01.json"


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _cleanup() -> void:
	for n in ["bad_user.json", "bad_res.json"]:
		DirAccess.remove_absolute(DIR + "/" + n)


func test_candidates_put_user_copy_first_only_when_allowed() -> String:
	var with_user := GameMain.stage_candidates(4, "res://stages", "user://stages", true)
	if with_user != ["user://stages/stage_04.json", "res://stages/stage_04.json"]:
		return "user-first order wrong: %s" % str(with_user)
	var res_only := GameMain.stage_candidates(4, "res://stages", "user://stages", false)
	if res_only != ["res://stages/stage_04.json"]:
		return "res-only list wrong: %s" % str(res_only)
	return ""


func test_user_stages_only_for_default_dir_outside_the_editor() -> String:
	if not GameMain.uses_user_stages("res://stages", false):
		return "exported default folder should use user stages"
	if GameMain.uses_user_stages("res://stages", true):
		return "running from the editor must use res:// only"
	if GameMain.uses_user_stages("res://tests/fixtures", false):
		return "a custom stage folder must not use user stages"
	return ""


func test_broken_user_copy_falls_back_to_res() -> String:
	_write(DIR + "/bad_user.json", "{ not json")
	var d := GameMain.first_valid_stage([DIR + "/bad_user.json", GOOD])
	_cleanup()
	if d == null:
		return "should fall back to the res:// stage"
	if d.name != "はじめての鍵":
		return "fell back to the wrong stage: " + d.name
	return ""


func test_missing_user_copy_falls_back_to_res() -> String:
	var d := GameMain.first_valid_stage(["user://flow_test/none.json", GOOD])
	return "" if d != null else "missing user copy should fall back to res"


func test_invalid_user_copy_is_skipped_too() -> String:
	# Valid JSON but a wrong shape: must fail validation and fall back.
	_write(DIR + "/bad_user.json", JSON.stringify({"name": "x", "minigame": "", "rows": ["..."]}))
	var d := GameMain.first_valid_stage([DIR + "/bad_user.json", GOOD])
	_cleanup()
	return "" if d != null and d.validate() == "" else "invalid user copy was not skipped"


func test_both_broken_gives_no_stage_and_title_says_broken() -> String:
	# Folder with only a broken stage_01.json: nothing plays, and the title says 壊れている.
	_write(DIR + "/stage_01.json", "{ broken")
	var saved := GameMain.stage_dir
	GameMain.stage_dir = DIR
	var d := GameMain.load_stage(1)
	var msg := GameMain.missing_stage_message(1)
	GameMain.stage_dir = saved
	DirAccess.remove_absolute(DIR + "/stage_01.json")
	if d != null:
		return "no valid stage should load"
	return "" if msg.find("壊れている") >= 0 else "message should say 壊れている: " + msg


func test_absent_stage_says_not_made_yet() -> String:
	var saved := GameMain.stage_dir
	GameMain.stage_dir = DIR
	var msg := GameMain.missing_stage_message(19)
	GameMain.stage_dir = saved
	return "" if msg.find("まだ作られていません") >= 0 else "expected 未作成 message: " + msg


func test_editor_button_only_in_debug_builds() -> String:
	if GameMain.show_editor_button(false, true):
		return "release builds must not show the editor button"
	if not GameMain.show_editor_button(true, true):
		return "debug build with the editor scene should show it"
	if GameMain.show_editor_button(true, false):
		return "no editor scene, no button"
	return ""


func test_microphone_rules() -> String:
	# Release desktop without a microphone: a clear message.
	if GameMain.mic_problem_text(true, false, true, false, false) == "":
		return "release desktop without a mic must report a problem"
	# Release desktop with a microphone: fine.
	if GameMain.mic_problem_text(true, false, true, false, true) != "":
		return "release desktop with a mic should be fine"
	# Debug builds run without a microphone (development).
	if GameMain.mic_problem_text(true, false, true, true, false) != "":
		return "debug builds must not require a microphone"
	# Android without the permission asks for it; with it, fine.
	if GameMain.mic_problem_text(true, true, false, false, false) == "":
		return "Android without permission must report a problem"
	if GameMain.mic_problem_text(true, true, true, false, false) != "":
		return "Android with permission should be fine (mic starts later)"
	# No voice node at all.
	if GameMain.mic_problem_text(false, false, true, true, true) == "":
		return "missing voice node must report a problem"
	return ""


func test_clearing_stage_20_shows_the_ending() -> String:
	var ending := "全23ステージ クリア！おめでとう！"
	if GameMain.result_body(GameMain.STAGE_COUNT, "") != ending:
		return "stage 20 without a minigame message: " + GameMain.result_body(GameMain.STAGE_COUNT, "")
	var with_msg := GameMain.result_body(GameMain.STAGE_COUNT, "ミニゲーム成功！")
	if not with_msg.ends_with(ending) or not with_msg.begins_with("ミニゲーム成功！"):
		return "stage 20 with a minigame message: " + with_msg
	if GameMain.result_body(19, "ミニゲーム成功！") != "ミニゲーム成功！":
		return "stage 19 must not show the ending"
	if GameMain.result_body(1, "") != "":
		return "stage 1 with no message should have an empty body"
	return ""
