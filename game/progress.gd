class_name Progress
extends RefCounted
## Which stages the player has cleared, saved across runs.

## Tests point this at a scratch file.
static var path := "user://progress.cfg"


static func cleared() -> Array[int]:
	var cfg := ConfigFile.new()
	var out: Array[int] = []
	if cfg.load(path) != OK:
		return out
	var saved = cfg.get_value("progress", "cleared", [])
	if saved is Array:
		for n in saved:
			if n is int and n >= 1 and not out.has(n):
				out.append(n)
	out.sort()
	return out


static func is_cleared(stage_no: int) -> bool:
	return cleared().has(stage_no)


static func mark_cleared(stage_no: int) -> void:
	if stage_no < 1 or is_cleared(stage_no):
		return
	var done := cleared()
	done.append(stage_no)
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "cleared", done)
	var err := cfg.save(path)
	if err != OK:
		push_warning("could not save progress: %d" % err)
