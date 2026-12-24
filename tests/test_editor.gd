# Tests for the stage editor's editing logic (editor/editor_model.gd). No UI is involved.
extends RefCounted

const TMP_PATH := "user://test_editor_stage.json"


func test_paint_sets_cell_and_keeps_width() -> String:
	var m := EditorModel.blank(40)
	if not m.set_cell(3, 5, "#"):
		return "set_cell reported no change"
	if m.get_cell(3, 5) != "#":
		return "cell was not painted"
	if m.width() != 40:
		return "width changed to %d" % m.width()
	return ""


func test_paint_out_of_bounds_is_ignored() -> String:
	var m := EditorModel.blank(40)
	if m.set_cell(40, 0, "#") or m.set_cell(-1, 0, "#") or m.set_cell(0, StageData.ROWS, "#"):
		return "out-of-bounds paint was accepted"
	return ""


func test_erase_clears_cell() -> String:
	var m := EditorModel.blank(40)
	m.set_cell(3, 5, "^")
	m.set_cell(3, 5, ".")
	if m.get_cell(3, 5) != ".":
		return "erase left '%s'" % m.get_cell(3, 5)
	return ""


func test_keys_are_not_unique() -> String:
	var m := EditorModel.blank(40)
	m.set_cell(2, 2, "K")
	m.set_cell(4, 2, "K")
	if m.count("K") != 2:
		return "expected 2 keys, got %d" % m.count("K")
	return ""


func test_start_is_unique_and_moves() -> String:
	var m := EditorModel.blank(40)
	m.set_cell(2, 3, "S")
	m.set_cell(5, 4, "S")
	if m.count("S") != 1:
		return "expected 1 start, got %d" % m.count("S")
	if m.get_cell(5, 4) != "S" or m.get_cell(2, 3) != ".":
		return "start did not move to the new cell"
	return ""


func test_goal_is_unique_and_moves() -> String:
	var m := EditorModel.blank(40)
	m.set_cell(30, 1, "G")
	m.set_cell(31, 2, "G")
	if m.count("G") != 1 or m.get_cell(31, 2) != "G":
		return "goal is not unique / did not move"
	return ""


func test_resize_grow_keeps_content() -> String:
	var m := EditorModel.blank(40)
	m.set_cell(10, 2, "#")
	if m.resize(50) != "":
		return "growing was refused"
	if m.width() != 50 or m.get_cell(10, 2) != "#":
		return "grow lost content or width"
	for r in m.rows:
		if r.length() != 50:
			return "row length %d after grow" % r.length()
	return ""


func test_resize_shrink_refused_when_it_cuts_content() -> String:
	var m := EditorModel.blank(40)
	m.set_cell(35, 2, "#")
	if m.resize(32) == "":
		return "shrink that cuts a placed cell was allowed"
	if m.width() != 40:
		return "width changed on refused shrink"
	return ""


func test_resize_shrink_allowed_when_right_side_empty() -> String:
	var m := EditorModel.blank(40)
	m.set_cell(5, 2, "#")
	if m.resize(32) != "" or m.width() != 32:
		return "shrink with empty right side failed"
	return ""


func test_resize_rejects_out_of_range() -> String:
	var m := EditorModel.blank(40)
	if m.resize(StageData.MIN_COLS - 1) == "" or m.resize(EditorModel.MAX_COLS + 1) == "":
		return "out-of-range width accepted"
	if m.width() != 40:
		return "width changed on rejected resize"
	return ""


func test_undo_restores_single_cell() -> String:
	var m := EditorModel.blank(40)
	m.begin_action()
	m.set_cell(1, 1, "#")
	if not m.end_action():
		return "changed action was not kept"
	if not m.undo() or m.get_cell(1, 1) != ".":
		return "undo did not restore the cell"
	return ""


func test_undo_stroke_is_one_step() -> String:
	var m := EditorModel.blank(40)
	m.begin_action()
	m.set_cell(1, 1, "#")
	m.set_cell(2, 1, "#")
	m.set_cell(3, 1, "#")
	m.end_action()
	m.undo()
	if m.get_cell(1, 1) != "." or m.get_cell(2, 1) != "." or m.get_cell(3, 1) != ".":
		return "one undo did not revert the whole stroke"
	if m.can_undo():
		return "stroke left more than one undo step"
	return ""


func test_undo_skips_action_without_change() -> String:
	var m := EditorModel.blank(40)
	m.begin_action()
	if m.end_action() or m.undo():
		return "an unchanged action was recorded"
	return ""


func test_undo_resize() -> String:
	var m := EditorModel.blank(40)
	m.resize(50)
	m.undo()
	if m.width() != 40:
		return "undo did not restore width (now %d)" % m.width()
	return ""


func test_blank_stage_reports_missing_start_and_goal_in_japanese() -> String:
	var p := EditorModel.blank(40).problems()
	if p.is_empty():
		return "blank stage reported no problems"
	var text := "\n".join(p)
	if not text.contains("スタート") or not text.contains("ゴール"):
		return "problems not in Japanese / missing start or goal: " + text
	return ""


func test_valid_stage_has_no_problems() -> String:
	var m := EditorModel.blank(40)
	m.set_cell(1, 1, "S")
	m.set_cell(38, 1, "G")
	if not m.problems().is_empty():
		return "valid stage reported: " + str(m.problems())
	if m.to_stage().validate() != "":
		return "StageData.validate disagrees"
	return ""


func test_describe_error_translates_known_messages() -> String:
	if not EditorModel.describe_error("rows must be 18").contains("18"):
		return "rows message not translated"
	if not EditorModel.describe_error("unknown char X").contains("X"):
		return "unknown char message lost the character"
	return ""


func test_round_trip_text_keeps_name_minigame_and_cells() -> String:
	var m := EditorModel.blank(40)
	m.name = "テスト"
	m.minigame = "hold_voice"
	m.set_cell(1, 1, "S")
	m.set_cell(38, 1, "G")
	m.set_cell(5, 3, "K")
	m.set_cell(6, 3, "^")
	var text := m.to_text()
	var m2 := EditorModel.from_stage(StageData.from_text(text))
	if m2.to_text() != text:
		return "text changed after round trip"
	if m2.name != "テスト" or m2.minigame != "hold_voice":
		return "name or minigame lost"
	if m2.notice != "" or m2.is_dirty():
		return "clean load is marked repaired or dirty"
	return ""


func test_round_trip_file() -> String:
	var m := EditorModel.blank(40)
	m.set_cell(1, 1, "S")
	m.set_cell(38, 1, "G")
	var text := m.to_text()
	var err := EditorModel.write_text(TMP_PATH, text)
	if err != "":
		return "write failed: " + err
	var sd := StageData.load_file(TMP_PATH)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_PATH))
	if sd == null:
		return "file did not load back"
	if sd.to_text() != text:
		return "file round trip changed the stage"
	return ""


func test_dirty_tracks_edits_and_save() -> String:
	var m := EditorModel.blank(40)
	if m.is_dirty():
		return "fresh stage is dirty"
	m.set_cell(1, 1, "#")
	if not m.is_dirty():
		return "edit not marked dirty"
	m.mark_saved()
	if m.is_dirty():
		return "still dirty after save"
	return ""


func test_short_rows_from_file_are_repaired_and_dirty() -> String:
	var sd := StageData.new()
	sd.rows = PackedStringArray(["..S", "...G"])
	var m := EditorModel.from_stage(sd)
	if m.rows.size() != StageData.ROWS:
		return "rows not padded to %d" % StageData.ROWS
	if m.width() < StageData.MIN_COLS:
		return "width below minimum"
	if m.get_cell(2, 0) != "S":
		return "existing cell lost in repair"
	if m.notice == "" or not m.is_dirty():
		return "repair not reported or not dirty"
	return ""


func test_stage_path_format() -> String:
	if not EditorModel.stage_path(3).ends_with("/stage_03.json"):
		return "stage 3 path is " + EditorModel.stage_path(3)
	if not EditorModel.stage_path(20).ends_with("/stage_20.json"):
		return "stage 20 path is " + EditorModel.stage_path(20)
	return ""


func test_minigame_names_lists_hold_voice() -> String:
	var names := EditorModel.minigame_names()
	if not names.has("hold_voice"):
		return "hold_voice missing from %s" % str(names)
	for n in names:
		if n.ends_with(".gd") or n.ends_with(".uid"):
			return "extension left on name " + n
	return ""


func test_fire_pillar_paints_and_validates() -> String:
	var m := EditorModel.blank(40)
	m.set_cell(9, 9, EditorModel.TOOL_CHARS["fire"])
	m.set_cell(10, 9, EditorModel.TOOL_CHARS["fire"])
	if m.count("F") != 2:
		return "fire pillars are not repeatable (count %d)" % m.count("F")
	m.set_cell(1, 1, "S")
	m.set_cell(38, 1, "G")
	if not m.problems().is_empty():
		return "stage with F reported: " + str(m.problems())
	return ""


func test_load_falls_back_to_project_stages_in_exported_builds() -> String:
	# Exported: the user copy first (what the editor saved), then the stage shipped in res://.
	var exported := EditorModel.read_candidates(3, false)
	if exported.size() != 2 or exported[0] != "user://stages/stage_03.json" or exported[1] != "res://stages/stage_03.json":
		return "exported load candidates are %s" % str(exported)
	# In the editor only the project folder is read.
	var in_editor := EditorModel.read_candidates(3, true)
	if in_editor.size() != 1 or in_editor[0] != "res://stages/stage_03.json":
		return "editor load candidates are %s" % str(in_editor)
	return ""


func test_editor_loads_shipped_stage_when_no_user_copy() -> String:
	var r := EditorModel.read_stage(1)
	if r["error"]:
		return "shipped stage 1 reported as unreadable"
	var m: EditorModel = r["model"]
	if m.count("S") != 1 or m.count("G") != 1:
		return "shipped stage 1 was not loaded (no start and goal)"
	if not String(r["note"]).begins_with("読み込みました"):
		return "note is " + String(r["note"])
	return ""
