extends RefCounted


func test_required_notices_are_present() -> String:
	var text := Credits.notice_text()
	for needle in ["Godot Engine", "SIL OPEN FONT LICENSE", "FreeType", "Permission is hereby granted"]:
		if text.findn(needle) < 0:
			return "missing notice: " + needle
	return ""
