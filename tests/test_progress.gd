extends RefCounted


func _fresh() -> String:
	var old := Progress.path
	Progress.path = "user://test_progress.cfg"
	DirAccess.remove_absolute(Progress.path)
	return old


func test_cleared_stages_persist_without_duplicates() -> String:
	var old := _fresh()
	var before := Progress.cleared()
	Progress.mark_cleared(3)
	Progress.mark_cleared(1)
	Progress.mark_cleared(3)
	Progress.mark_cleared(0)  # an editor test play has no stage number
	var after := Progress.cleared()
	Progress.path = old
	if before.size() != 0 or after != ([1, 3] as Array[int]):
		return "before=%s after=%s" % [before, after]
	return ""


func test_broken_file_means_nothing_cleared() -> String:
	var old := _fresh()
	var f := FileAccess.open(Progress.path, FileAccess.WRITE)
	f.store_string("not a config [[[")
	f.close()
	var got := Progress.cleared()
	Progress.path = old
	return "" if got.is_empty() else "got %s" % [got]
