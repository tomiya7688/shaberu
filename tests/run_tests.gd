# Usage: godot --headless -s tests/run_tests.gd
# Each tests/test_*.gd extends RefCounted; every test_* method returns "" on pass or a failure message.
extends SceneTree

func _init() -> void:
	var failed := 0
	var total := 0
	for file in DirAccess.get_files_at("res://tests"):
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		var script: GDScript = load("res://tests/" + file)
		if script == null or not script.can_instantiate():
			print("FAIL ", file, ": does not compile")
			failed += 1
			continue
		var suite = script.new()
		for m in suite.get_method_list():
			if m.name.begins_with("test_"):
				total += 1
				var msg = suite.call(m.name)
				if typeof(msg) != TYPE_STRING or msg != "":
					failed += 1
					print("FAIL ", file, "::", m.name, " ", msg)
	print("tests=", total, " failed=", failed)
	quit(1 if failed > 0 or total == 0 else 0)
