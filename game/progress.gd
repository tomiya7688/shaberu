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
	_store("progress", "cleared", done)


## The chosen look of the player character.
static func skin() -> StringName:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return &"girl"
	var s := StringName(str(cfg.get_value("player", "skin", "girl")))
	return s if Player.SKINS.has(s) else &"robo"


static func set_skin(s: StringName) -> void:
	_store("player", "skin", String(s))


## Writes one value and keeps the others.
static func _store(section: String, key: String, value) -> void:
	var cfg := ConfigFile.new()
	cfg.load(path)  # a missing or broken file starts empty
	cfg.set_value(section, key, value)
	var err := cfg.save(path)
	if err != OK:
		push_warning("could not save progress: %d" % err)
