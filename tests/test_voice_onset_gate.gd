# Tests for the onset gate of VoiceInput (ONSET_GATE_DB): a sound must stand out from the level just before it.
extends RefCounted

const SILENT_DB := -60.0
const LOUD_DB := -12.0

var _events: Array = []


func _on_command(name: StringName, pressed: bool) -> void:
	_events.append([name, pressed])


## seq: [label, db] pairs. db NAN means "no level known" (the gate is then skipped for that frame).
func _run(seq: Array) -> String:
	_events = []
	var vi := VoiceInput.new()
	vi.command.connect(_on_command)
	for item in seq:
		vi.push_frame(item[0], item[1])
	vi.command.disconnect(_on_command)
	vi.free()
	var parts: Array[String] = []
	for e in _events:
		parts.append("%s%s" % [e[0], "+" if e[1] else "-"])
	return " ".join(parts)


func _frames(label: StringName, db: float, n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append([label, db])
	return out


func test_sound_after_silence_passes() -> String:
	var seq := _frames(&"", SILENT_DB, 10) + _frames(&"a", LOUD_DB, 8)
	var got := _run(seq)
	return "" if got == "jump+" else "expected [jump+] got [%s]" % got


func test_sound_inside_loud_sound_is_gated() -> String:
	# An "a" that starts straight after a loud "o" (as inside running speech) makes no sound and no command.
	var seq := _frames(&"o", LOUD_DB, 8) + _frames(&"a", LOUD_DB, 8)
	var got := _run(seq)
	return "" if got == "crouch+ crouch-" else "expected [crouch+ crouch-] got [%s]" % got


func test_unknown_levels_are_not_gated() -> String:
	# Frames without a level (tests and callers that drive push_frame directly) keep the old behaviour.
	var seq := _frames(&"o", NAN, 8) + _frames(&"a", NAN, 8)
	var got := _run(seq)
	return "" if got == "crouch+ crouch- jump+" else "expected [crouch+ crouch- jump+] got [%s]" % got
